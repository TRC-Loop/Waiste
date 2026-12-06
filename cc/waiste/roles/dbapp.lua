-- WaisteDB app: browse, search, edit, change tables and undo
-- args: none to browse everything, or <db> <table> [columns] to open one table (created if missing)
local ui = require("ui")
local waistedb = require("waistedb")
local C = ui.C

local args = { ... }
local pinned = args[1] and args[2] and { db = args[1], table = args[2], columns = args[3] } or nil

local PAGE = 50
local TYPE_SHORT = { text = "", number = "num", bool = "y/n" }
local TYPE_OPTIONS = {
  { label = "text", value = "text" },
  { label = "number", value = "number" },
  { label = "yes/no", value = "bool" },
}

local db = ui.must(waistedb.connect())
local fmt = waistedb.format
local screens = {}

ui.appName = "WaisteDB"
ui.notice = function()
  if waiste and waiste.updateReady then return "update ready, quit to install" end
end

local function back() ui.pop() end

local function rowTitle(row, columns)
  for _, col in ipairs(columns) do
    local value = row[col.name]
    if value ~= nil and value ~= "" then return fmt(value) end
  end
  return "(empty)"
end

local function columnFlags(col)
  local parts = {}
  if TYPE_SHORT[col.type] ~= "" then parts[#parts + 1] = TYPE_SHORT[col.type] end
  if col.required then parts[#parts + 1] = "req" end
  if col.unique then parts[#parts + 1] = "uniq" end
  return table.concat(parts, " ")
end

local function time(ms)
  return os.date("%d.%m %H:%M", math.floor(ms / 1000))
end

-- one row: value lines wrapped to the width

local function valueLines(lines, label, value, w)
  lines[#lines + 1] = { text = label, fg = C.dim }
  local text = fmt(value)
  if text == "" then
    lines[#lines + 1] = { text = "-", fg = C.dim }
  else
    for _, part in ipairs(ui.wrap(text, w - 3)) do lines[#lines + 1] = { text = part } end
  end
end

function screens.form(t, columns, row)
  local values = {}
  for _, col in ipairs(columns) do values[col.name] = row and fmt(row[col.name]) or "" end
  local screen = { title = row and ("Edit #" .. row.id) or ("New in " .. t.name) }

  function screen:lines()
    local lines = {}
    for _, col in ipairs(columns) do
      lines[#lines + 1] = { text = col.name, right = columnFlags(col), fg = C.dim }
      local value = values[col.name]
      lines[#lines + 1] = {
        text = value ~= "" and value or (col.type == "bool" and "click to pick" or "click to edit"),
        fg = value ~= "" and C.text or C.dim,
        bg = C.field,
        action = function(y)
          if col.type == "bool" then
            values[col.name] = (value == "yes" and "no") or (value == "no" and "") or "yes"
          else
            values[col.name] = ui.editField(y, value)
          end
        end,
      }
    end
    return lines
  end

  local function save()
    local data, err
    if row then data, err = t:update(row.id, values) else data, err = t:insert(values) end
    if err then return ui.setStatus(err, "err") end
    ui.setStatus("saved #" .. data.id, "ok")
    back()
  end

  function screen:buttons()
    return {
      { label = "Save", key = keys.s, action = save },
      { label = "Cancel", key = keys.c, action = function() ui.setStatus() ui.pop(1, true) end },
    }
  end
  return screen
end

function screens.row(t, columns, id)
  local screen = { title = t.name .. " #" .. id }

  function screen:load()
    self.row = ui.must(t:get(id))
  end

  function screen:lines()
    local lines = {}
    if not self.row then return lines end
    local w = term.getSize()
    for _, col in ipairs(columns) do valueLines(lines, col.name, self.row[col.name], w) end
    return lines
  end

  local function delete(row)
    ui.confirm("Delete #" .. row.id .. "?", rowTitle(row, columns) .. " (undo works until the table changes)", "Delete", function()
      local _, err = t:delete(row.id)
      if err then return ui.setStatus(err, "err") end
      ui.setStatus("deleted #" .. row.id, "ok")
      back()
    end)
  end

  function screen:buttons()
    if not self.row then return { { label = "Back", key = keys.b, action = back } } end
    return {
      { label = "Edit", key = keys.e, action = function() ui.push(screens.form(t, columns, self.row)) end },
      { label = "Delete", key = keys.d, danger = true, action = function() delete(self.row) end },
      { label = "Back", key = keys.b, action = back },
    }
  end
  return screen
end

function screens.historyEntry(entry, columns)
  local screen = { title = ("%s #%s"):format(entry.op, tostring(entry.id or "")) }

  function screen:lines()
    local w = term.getSize()
    local lines = {
      { text = "by " .. tostring(entry.by), fg = C.dim },
      { text = time(entry.t), fg = C.dim },
      { text = "" },
    }
    if entry.schema then
      lines[#lines + 1] = { text = "columns: " .. table.concat(entry.columns or {}, ", ") }
      return lines
    end
    for _, col in ipairs(columns) do
      local before = entry.before and fmt(entry.before[col.name]) or ""
      local after = entry.after and fmt(entry.after[col.name]) or ""
      if before ~= after then
        lines[#lines + 1] = { text = col.name, fg = C.dim }
        if entry.before then
          for _, part in ipairs(ui.wrap("- " .. (before ~= "" and before or "(empty)"), w - 3)) do lines[#lines + 1] = { text = part, fg = C.danger } end
        end
        if entry.after then
          for _, part in ipairs(ui.wrap("+ " .. (after ~= "" and after or "(empty)"), w - 3)) do lines[#lines + 1] = { text = part, fg = C.accent } end
        end
      end
    end
    return lines
  end

  function screen:buttons()
    return { { label = "Back", key = keys.b, action = function() ui.pop(1, true) end } }
  end
  return screen
end

local function undo(t, after)
  ui.confirm("Undo?", "Reverts the newest change in " .. t.name .. ".", "Undo", function()
    local data, err = t:undo()
    if err then return ui.setStatus(err, "err") end
    ui.setStatus(("undid %s #%s"):format(data.undone.op, tostring(data.undone.id)), "ok")
    if after then after() end
  end)
end

function screens.history(t)
  local screen = { title = "History " .. t.name, entries = {}, columns = {} }

  function screen:load()
    self.columns = ui.must(t:describe()).columns
    local data = ui.must(t:history(0, 100))
    self.entries, self.total = data.entries, data.total
  end

  function screen:lines()
    local lines = {}
    for _, entry in ipairs(self.entries) do
      lines[#lines + 1] = {
        text = ("%s %s"):format(entry.op, entry.id and ("#" .. entry.id) or ""),
        right = tostring(entry.by),
        action = function() ui.push(screens.historyEntry(entry, self.columns)) end,
      }
    end
    if #lines == 0 then lines[1] = { text = "no changes yet", fg = C.dim } end
    return lines
  end

  function screen:buttons()
    return {
      { label = "Undo", key = keys.u, danger = true, action = function() undo(t, function() ui.reload() end) end },
      { label = "Back", key = keys.b, action = back },
    }
  end
  return screen
end

-- schema

local function columnMenu(t, col)
  local function alter(changes)
    local _, err = t:alterColumn(col.name, changes)
    if err then return ui.setStatus(err, "err") end
    ui.setStatus("changed " .. col.name, "ok")
    ui.reload()
  end
  ui.menu("Column " .. col.name, {
    { label = "Rename", action = function()
      local to = ui.ask("new name:", col.name)
      if not to or to == col.name then return end
      local _, err = t:renameColumn(col.name, to)
      if err then return ui.setStatus(err, "err") end
      ui.setStatus("renamed to " .. to, "ok")
      ui.reload()
    end },
    { label = "Type: " .. col.type, action = function()
      ui.choose("Type of " .. col.name, TYPE_OPTIONS, function(kind) alter({ type = kind }) end)
    end },
    { label = col.required and "Required: on" or "Required: off", action = function() alter({ required = not col.required }) end },
    { label = col.unique and "Unique: on" or "Unique: off", action = function() alter({ unique = not col.unique }) end },
    { label = "Drop column", danger = true, action = function()
      ui.confirm("Drop " .. col.name .. "?", "Removes the column and its values from every row.", "Drop", function()
        local _, err = t:dropColumn(col.name)
        if err then return ui.setStatus(err, "err") end
        ui.setStatus("dropped " .. col.name, "ok")
        ui.reload()
      end)
    end },
  })
end

function screens.schema(t, onRenamed, onDropped)
  local screen = { title = function() return "Columns of " .. t.name end, columns = {} }

  function screen:load()
    self.columns = ui.must(t:describe()).columns
  end

  function screen:lines()
    local lines = {}
    for _, col in ipairs(self.columns) do
      lines[#lines + 1] = { text = col.name, right = columnFlags(col), action = function() columnMenu(t, col) end }
    end
    return lines
  end

  local function add()
    local name = ui.ask("column (name!*:type):")
    if not name then return end
    local _, err = t:addColumn(name)
    if err then return ui.setStatus(err, "err") end
    ui.setStatus("added " .. name, "ok")
    ui.reload()
  end

  local function rename()
    local to = ui.ask("new table name:", t.name)
    if not to or to == t.name then return end
    local _, err = t:rename(to)
    if err then return ui.setStatus(err, "err") end
    t.name = to
    if onRenamed then onRenamed(to) end
    ui.setStatus("renamed to " .. to, "ok")
  end

  local function drop()
    ui.confirm("Drop " .. t.name .. "?", "Deletes the table with all rows and history.", "Drop", function()
      local _, err = t:drop()
      if err then return ui.setStatus(err, "err") end
      ui.setStatus("dropped " .. t.name, "ok")
      if onDropped then onDropped() end
    end)
  end

  function screen:buttons()
    local buttons = { { label = "Add", key = keys.a, action = add } }
    if not pinned then
      buttons[#buttons + 1] = { label = "Rename table", key = keys.r, action = rename }
      buttons[#buttons + 1] = { label = "Drop table", key = keys.x, danger = true, action = drop }
    end
    buttons[#buttons + 1] = { label = "Back", key = keys.b, action = back }
    return buttons
  end
  return screen
end

-- rows with search, filter, sort and pages

local OP_OPTIONS = {
  { label = "contains", value = "~" }, { label = "=", value = "=" }, { label = "not =", value = "!=" },
  { label = "<", value = "<" }, { label = ">", value = ">" }, { label = "<=", value = "<=" }, { label = ">=", value = ">=" },
}

function screens.rows(dbName, tblName)
  local t = db:table(dbName, tblName)
  local screen = { rows = {}, columns = {}, total = 0, query = { offset = 0, limit = PAGE, where = {} } }

  function screen.title()
    local q = screen.query
    local text = t.name
    if screen.total > PAGE then text = ("%s %d-%d/%d"):format(text, q.offset + 1, math.min(screen.total, q.offset + PAGE), screen.total)
    else text = ("%s (%d)"):format(text, screen.total) end
    if q.search then text = text .. " ?" .. q.search end
    if #q.where > 0 then text = text .. " +" .. #q.where .. " filter" end
    return text
  end

  function screen:load()
    self.columns = ui.must(t:describe()).columns
    local page = ui.must(t:list(self.query))
    self.rows, self.total = page.rows, page.total
  end

  function screen:lines()
    local lines = {}
    for _, row in ipairs(self.rows) do
      lines[#lines + 1] = {
        text = rowTitle(row, self.columns),
        right = "#" .. row.id,
        action = function() ui.push(screens.row(t, self.columns, row.id)) end,
      }
    end
    if #lines == 0 then
      local filtered = self.query.search or #self.query.where > 0
      lines[1] = { text = filtered and "nothing matches" or "no entries yet", fg = C.dim }
    end
    return lines
  end

  local function page(step)
    local q = screen.query
    q.offset = math.max(0, q.offset + step * PAGE)
    ui.reload(true)
  end

  local function find()
    screen.query.search = ui.ask("search:", screen.query.search)
    screen.query.offset = 0
    ui.reload(true)
  end

  local function sortMenu()
    local options = { { label = "id (oldest first)", value = { "id", false } }, { label = "id (newest first)", value = { "id", true } } }
    for _, col in ipairs(screen.columns) do
      options[#options + 1] = { label = col.name .. " a-z", value = { col.name, false } }
      options[#options + 1] = { label = col.name .. " z-a", value = { col.name, true } }
    end
    ui.choose("Sort by", options, function(choice)
      screen.query.sort, screen.query.desc, screen.query.offset = choice[1], choice[2], 0
      ui.reload(true)
    end)
  end

  local function filterMenu()
    local options = {}
    for _, col in ipairs(screen.columns) do options[#options + 1] = { label = col.name, value = col.name } end
    ui.choose("Filter column", options, function(colName)
      ui.choose(colName .. " ...", OP_OPTIONS, function(op)
        local value = ui.ask(colName .. " " .. op)
        if not value then return end
        table.insert(screen.query.where, { colName, op, value })
        screen.query.offset = 0
        ui.reload(true)
      end)
    end)
  end

  local function clear()
    screen.query = { offset = 0, limit = PAGE, where = {} }
    ui.setStatus("filters cleared")
    ui.reload(true)
  end

  local function leave()
    if pinned then ui.quit() else back() end
  end

  function screen:buttons()
    local q = self.query
    local buttons = { { label = "New", key = keys.n, action = function() ui.push(screens.form(t, self.columns, nil)) end } }
    if q.offset > 0 then buttons[#buttons + 1] = { label = "<", key = keys.left, action = function() page(-1) end } end
    if q.offset + PAGE < self.total then buttons[#buttons + 1] = { label = ">", key = keys.right, action = function() page(1) end } end
    local rest = {
      { label = "Find", key = keys.f, action = find },
      { label = "Sort", key = keys.o, action = sortMenu },
      { label = "Filter", key = keys.l, action = filterMenu },
    }
    if q.search or #q.where > 0 or q.sort then rest[#rest + 1] = { label = "Clear filters", key = keys.k, action = clear } end
    rest[#rest + 1] = { label = "History", key = keys.h, action = function() ui.push(screens.history(t)) end }
    rest[#rest + 1] = { label = "Undo last change", key = keys.u, danger = true, action = function() undo(t, function() ui.reload() end) end }
    rest[#rest + 1] = { label = "Columns", key = keys.c, action = function()
      ui.push(screens.schema(t, nil, function() if pinned then ui.quit() else ui.pop(2) end end))
    end }
    rest[#rest + 1] = { label = "Refresh", key = keys.r, action = function() ui.reload() end }
    rest[#rest + 1] = { label = pinned and "Quit" or "Back", key = pinned and keys.q or keys.b, action = leave }
    for _, b in ipairs(rest) do buttons[#buttons + 1] = b end
    return buttons
  end
  return screen
end

function screens.tables(dbName)
  local screen = { title = function() return dbName end, items = {} }

  function screen:load()
    self.items = ui.must(db:listTables(dbName))
  end

  function screen:lines()
    local lines = {}
    for _, item in ipairs(self.items) do
      lines[#lines + 1] = { text = item.name, right = tostring(item.rows), action = function() ui.push(screens.rows(dbName, item.name)) end }
    end
    if #lines == 0 then lines[1] = { text = "no tables", fg = C.dim } end
    return lines
  end

  local function newTable()
    local name = ui.ask("table name:")
    if not name then return end
    local columns = ui.ask("columns (a!,b:number):")
    if not columns then return end
    local _, err = db:table(dbName, name):ensure(columns)
    if err then return ui.setStatus(err, "err") end
    ui.setStatus("created " .. name, "ok")
    ui.reload()
  end

  local function renameDb()
    local to = ui.ask("new database name:", dbName)
    if not to or to == dbName then return end
    local _, err = db:renameDb(dbName, to)
    if err then return ui.setStatus(err, "err") end
    dbName = to
    ui.setStatus("renamed to " .. to, "ok")
    ui.reload()
  end

  local function dropDb()
    ui.confirm("Drop " .. dbName .. "?", "Deletes the database with every table in it.", "Drop", function()
      local _, err = db:dropDb(dbName)
      if err then return ui.setStatus(err, "err") end
      ui.setStatus("dropped " .. dbName, "ok")
      back()
    end)
  end

  function screen:buttons()
    return {
      { label = "New", key = keys.n, action = newTable },
      { label = "Back", key = keys.b, action = back },
      { label = "Refresh", key = keys.r, action = function() ui.reload() end },
      { label = "Rename database", key = keys.m, action = renameDb },
      { label = "Drop database", key = keys.x, danger = true, action = dropDb },
    }
  end
  return screen
end

function screens.databases()
  local screen = { title = "Databases", items = {} }

  function screen:load()
    self.items = ui.must(db:listDbs())
  end

  function screen:lines()
    local lines = {}
    for _, name in ipairs(self.items) do
      lines[#lines + 1] = { text = name, action = function() ui.push(screens.tables(name)) end }
    end
    if #lines == 0 then lines[1] = { text = "no databases", fg = C.dim } end
    return lines
  end

  local function newDb()
    local name = ui.ask("database name:")
    if not name then return end
    local _, err = db:createDb(name)
    if err then return ui.setStatus(err, "err") end
    ui.setStatus("created " .. name, "ok")
    ui.reload()
  end

  function screen:buttons()
    return {
      { label = "New", key = keys.n, action = newDb },
      { label = "Refresh", key = keys.r, action = function() ui.reload() end },
      { label = "Quit", key = keys.q, action = ui.quit },
    }
  end
  return screen
end

-- start

if pinned then
  local first = screens.rows(pinned.db, pinned.table)
  if pinned.columns then
    local _, err = db:table(pinned.db, pinned.table):ensure(pinned.columns)
    if err then ui.setStatus(err, "err") end
  end
  if waiste then waiste.info.summary = pinned.db .. "/" .. pinned.table end
  ui.run(first)
else
  if waiste then waiste.info.summary = "browsing" end
  ui.run(screens.databases())
end
