-- waistedb app: browse databases and create, view, edit and delete rows
-- usage: dbapp                         browse everything
--        dbapp <db> <table> [col,col]  open one table, creates it with those columns if missing
local CONFIG = {
  protocol = "waistedb",
  hostname = "waistedb",
  token = "change-me",
  timeout = 3,
  appName = "WaisteDB",
  untitled = "(untitled)",
  columnSeparator = ",",
}

local THEME = {
  bg     = { colour = colours.black,     hex = 0x0D1117 },
  panel  = { colour = colours.grey,      hex = 0x161B22 },
  field  = { colour = colours.brown,     hex = 0x21262D },
  text   = { colour = colours.white,     hex = 0xEDEFF2 },
  dim    = { colour = colours.lightGrey, hex = 0x6E7681 },
  accent = { colour = colours.lime,      hex = 0x8BC34A },
  danger = { colour = colours.red,       hex = 0xF85149 },
}

local C = {}
for name, entry in pairs(THEME) do C[name] = entry.colour end

local args = { ... }
local pinned = args[1] and args[2] and { db = args[1], table = args[2], columns = args[3] } or nil

local serverId
local requestCounter = 0
local app = { stack = {}, scroll = 0, selected = 1, status = "", statusColour = C.dim, running = true }

-- network

local function openModems()
  local modems = { peripheral.find("modem", function(name)
    rednet.open(name)
    return true
  end) }
  if #modems == 0 then error("no modem attached", 0) end
end

local function findServer()
  serverId = rednet.lookup(CONFIG.protocol, CONFIG.hostname)
  return serverId ~= nil
end

local function sendAndWait(msg)
  rednet.send(serverId, msg, CONFIG.protocol)
  local deadline = os.clock() + CONFIG.timeout
  while true do
    local left = deadline - os.clock()
    if left <= 0 then return nil, "server timeout" end
    local sender, reply = rednet.receive(CONFIG.protocol, left)
    if sender == serverId and type(reply) == "table" and reply.reqId == msg.reqId then
      if reply.ok then return reply.data end
      return nil, reply.err
    end
  end
end

-- one retry with a fresh lookup in case the server restarted
local function request(op, fields)
  if not serverId and not findServer() then return nil, "db server not found" end
  requestCounter = requestCounter + 1
  local msg = fields or {}
  msg.op, msg.token = op, CONFIG.token
  msg.reqId = ("%d-%d"):format(os.getComputerID(), requestCounter)
  local data, err = sendAndWait(msg)
  if err == "server timeout" and findServer() then data, err = sendAndWait(msg) end
  return data, err
end

-- app state

local function setStatus(text, colour)
  app.status, app.statusColour = text or "", colour or C.dim
end

local function activate()
  local screen = app.stack[#app.stack]
  app.scroll, app.selected = 0, 1
  if screen.load then
    local ok, err = pcall(screen.load, screen)
    if not ok then setStatus(tostring(err), C.danger) end
  end
end

local function push(screen)
  setStatus()
  table.insert(app.stack, screen)
  activate()
end

local function pop(count)
  for _ = 1, count or 1 do
    if #app.stack <= 1 then
      if not pinned then app.running = false end
      return
    end
    table.remove(app.stack)
  end
  activate()
end

local function must(data, err)
  if err then error(err, 0) end
  return data
end

local function rowTitle(row, columns)
  local title = row[columns[1]]
  if not title or title == "" then return CONFIG.untitled end
  return title
end

-- drawing

local function fill(y, colour)
  term.setCursorPos(1, y)
  term.setBackgroundColour(colour)
  term.clearLine()
end

local function writeAt(x, y, text, fg, bg)
  term.setCursorPos(x, y)
  term.setTextColour(fg)
  if bg then term.setBackgroundColour(bg) end
  term.write(text)
end

local function fit(text, width)
  text = tostring(text)
  if #text > width then return text:sub(1, math.max(0, width - 1)) .. "~" end
  return text
end

local function contentArea()
  local w, h = term.getSize()
  return 3, h - 2, w
end

local function drawHeader(screen)
  local w = term.getSize()
  fill(1, C.accent)
  writeAt(2, 1, fit(CONFIG.appName, w - 2), C.bg)
  fill(2, C.panel)
  writeAt(2, 2, fit(screen.title, w - 2), C.text)
end

local function drawLines(screen, lines)
  local top, bottom, w = contentArea()
  for y = top, bottom do
    local line = lines[app.scroll + y - top + 1]
    local selected = line and line.action and (app.scroll + y - top + 1) == app.selected
    local bg = selected and C.accent or (line and line.bg) or C.bg
    local fg = selected and C.bg or (line and line.fg) or C.text
    fill(y, bg)
    if line then
      local right = line.right or ""
      writeAt(2, y, fit(line.text, w - #right - 3), fg, bg)
      if #right > 0 then writeAt(w - #right, y, right, selected and C.bg or C.dim, bg) end
    end
  end
end

local function buttonLayout(buttons)
  local zones, x = {}, 2
  for _, button in ipairs(buttons) do
    local label = " " .. button.label .. " "
    table.insert(zones, { x1 = x, x2 = x + #label - 1, label = label, button = button })
    x = x + #label + 1
  end
  return zones
end

local function drawFooter(buttons)
  local w, h = term.getSize()
  fill(h - 1, C.bg)
  writeAt(2, h - 1, fit(app.status, w - 2), app.statusColour)
  fill(h, C.panel)
  for _, zone in ipairs(buttonLayout(buttons)) do
    local colour = zone.button.danger and C.danger or C.accent
    writeAt(zone.x1, h, zone.label, C.bg, colour)
  end
end

local function render()
  local screen = app.stack[#app.stack]
  local lines, buttons = screen:lines(), screen:buttons()
  term.setCursorBlink(false)
  drawHeader(screen)
  drawLines(screen, lines)
  drawFooter(buttons)
  return lines, buttons
end

-- input

local function actionable(lines, from, step)
  local i = from + step
  while lines[i] do
    if lines[i].action then return i end
    i = i + step
  end
  return nil
end

local function keepVisible()
  local top, bottom = contentArea()
  local rows = bottom - top + 1
  if app.selected <= app.scroll then app.scroll = app.selected - 1 end
  if app.selected > app.scroll + rows then app.scroll = app.selected - rows end
end

local function runLine(lines, index)
  local top = contentArea()
  local line = lines[index]
  if line and line.action then
    app.selected = index
    line.action(top + index - 1 - app.scroll)
  end
end

local function onKey(key, lines, buttons)
  if key == keys.up or key == keys.down then
    local next = actionable(lines, app.selected, key == keys.up and -1 or 1)
    if next then app.selected = next; keepVisible() end
  elseif key == keys.enter then
    runLine(lines, app.selected)
  else
    for _, button in ipairs(buttons) do
      if button.key == key then return button.action() end
    end
  end
end

local function onClick(x, y, lines, buttons)
  local top, bottom = contentArea()
  local _, h = term.getSize()
  if y == h then
    for _, zone in ipairs(buttonLayout(buttons)) do
      if x >= zone.x1 and x <= zone.x2 then return zone.button.action() end
    end
  elseif y >= top and y <= bottom then
    runLine(lines, app.scroll + y - top + 1)
  end
end

local function onScroll(direction, lines)
  local top, bottom = contentArea()
  local maxScroll = math.max(0, #lines - (bottom - top + 1))
  app.scroll = math.max(0, math.min(maxScroll, app.scroll + direction))
end

-- inline text input on a field line
local function editField(y, current)
  fill(y, C.field)
  term.setTextColour(C.text)
  term.setCursorPos(2, y)
  term.setCursorBlink(true)
  local value = read(nil, nil, nil, current or "")
  term.setCursorBlink(false)
  return value
end

-- screens

local screens = {}

function screens.form(db, tbl, columns, row)
  local values = {}
  for _, col in ipairs(columns) do values[col] = row and row[col] or "" end
  local screen = { title = row and ("Edit #" .. row.id) or ("New in " .. tbl) }

  function screen:lines()
    local lines = {}
    for _, col in ipairs(columns) do
      table.insert(lines, { text = col, fg = C.dim })
      table.insert(lines, {
        text = values[col] ~= "" and values[col] or "click to edit",
        fg = values[col] ~= "" and C.text or C.dim,
        bg = C.field,
        action = function(y) values[col] = editField(y, values[col]) end,
      })
    end
    return lines
  end

  local function save()
    local data, err
    if row then
      data, err = request("update", { db = db, table = tbl, id = row.id, values = values })
    else
      data, err = request("insert", { db = db, table = tbl, values = values })
    end
    if err then return setStatus(err, C.danger) end
    setStatus("saved #" .. data.id, C.accent)
    pop()
  end

  function screen:buttons()
    return {
      { label = "Save", key = keys.s, action = save },
      { label = "Cancel", key = keys.c, action = function() setStatus(); pop() end },
    }
  end
  return screen
end

function screens.confirmDelete(db, tbl, row, columns)
  local screen = { title = "Delete #" .. row.id .. "?" }

  function screen:lines()
    return {
      { text = rowTitle(row, columns) },
      { text = "" },
      { text = "This can not be undone.", fg = C.danger },
    }
  end

  local function confirm()
    local _, err = request("delete", { db = db, table = tbl, id = row.id })
    if err then return setStatus(err, C.danger) end
    setStatus("deleted #" .. row.id, C.accent)
    pop(2)
  end

  function screen:buttons()
    return {
      { label = "Delete", key = keys.y, danger = true, action = confirm },
      { label = "Cancel", key = keys.n, action = function() pop() end },
    }
  end
  return screen
end

function screens.row(db, tbl, columns, id)
  local screen = { title = tbl .. " #" .. id }

  function screen:load()
    self.row = must(request("get", { db = db, table = tbl, id = id }))
  end

  function screen:lines()
    local lines = {}
    if not self.row then return lines end
    for _, col in ipairs(columns) do
      table.insert(lines, { text = col, fg = C.dim })
      table.insert(lines, { text = self.row[col] ~= "" and self.row[col] or "-" })
    end
    return lines
  end

  function screen:buttons()
    if not self.row then return { { label = "Back", key = keys.b, action = function() pop() end } } end
    return {
      { label = "Edit", key = keys.e, action = function() push(screens.form(db, tbl, columns, self.row)) end },
      { label = "Delete", key = keys.d, danger = true, action = function() push(screens.confirmDelete(db, tbl, self.row, columns)) end },
      { label = "Back", key = keys.b, action = function() pop() end },
    }
  end
  return screen
end

function screens.rows(db, tbl)
  local screen = { title = db .. " / " .. tbl, rows = {}, columns = {} }

  function screen:load()
    self.columns = must(request("describe", { db = db, table = tbl })).columns
    self.rows = must(request("list", { db = db, table = tbl }))
  end

  function screen:lines()
    local lines = {}
    for _, row in ipairs(self.rows) do
      table.insert(lines, {
        text = rowTitle(row, self.columns),
        right = "#" .. row.id,
        action = function() push(screens.row(db, tbl, self.columns, row.id)) end,
      })
    end
    if #lines == 0 then lines[1] = { text = "no entries yet", fg = C.dim } end
    return lines
  end

  function screen:buttons()
    local buttons = {
      { label = "New", key = keys.n, action = function() push(screens.form(db, tbl, self.columns, nil)) end },
      { label = "Refresh", key = keys.r, action = activate },
    }
    local exit = pinned and { label = "Quit", key = keys.q, action = function() app.running = false end }
      or { label = "Back", key = keys.b, action = function() pop() end }
    table.insert(buttons, exit)
    return buttons
  end
  return screen
end

function screens.tables(db)
  local screen = { title = db, items = {} }

  function screen:load()
    self.items = must(request("listTables", { db = db }))
  end

  function screen:lines()
    local lines = {}
    for _, name in ipairs(self.items) do
      table.insert(lines, { text = name, action = function() push(screens.rows(db, name)) end })
    end
    if #lines == 0 then lines[1] = { text = "no tables", fg = C.dim } end
    return lines
  end

  function screen:buttons()
    return {
      { label = "Refresh", key = keys.r, action = activate },
      { label = "Back", key = keys.b, action = function() pop() end },
    }
  end
  return screen
end

function screens.databases()
  local screen = { title = "Databases", items = {} }

  function screen:load()
    self.items = must(request("listDbs"))
  end

  function screen:lines()
    local lines = {}
    for _, name in ipairs(self.items) do
      table.insert(lines, { text = name, action = function() push(screens.tables(name)) end })
    end
    if #lines == 0 then lines[1] = { text = "no databases", fg = C.dim } end
    return lines
  end

  function screen:buttons()
    return {
      { label = "Refresh", key = keys.r, action = activate },
      { label = "Quit", key = keys.q, action = function() app.running = false end },
    }
  end
  return screen
end

-- setup

local function splitColumns(text)
  local columns = {}
  for col in (text or ""):gmatch("[^" .. CONFIG.columnSeparator .. "]+") do table.insert(columns, col) end
  return columns
end

-- creates the pinned database and table if columns were given
local function ensurePinned()
  local columns = splitColumns(pinned.columns)
  if #columns == 0 then return end
  must(request("createDb", { db = pinned.db }))
  must(request("createTable", { db = pinned.db, table = pinned.table, columns = columns }))
end

local function applyTheme()
  for _, entry in pairs(THEME) do term.setPaletteColour(entry.colour, entry.hex) end
end

local function resetTheme()
  for _, entry in pairs(THEME) do
    term.setPaletteColour(entry.colour, term.nativePaletteColour(entry.colour))
  end
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
end

-- keeps the highlight on a line that can be clicked
local function normalizeSelection(lines)
  local line = lines[app.selected]
  if line and line.action then return end
  app.selected = actionable(lines, 0, 1) or 1
end

local function loop()
  while app.running do
    normalizeSelection(app.stack[#app.stack]:lines())
    local lines, buttons = render()
    local event, a, b, c = os.pullEvent()
    if event == "key" then
      onKey(a, lines, buttons)
    elseif event == "mouse_click" then
      onClick(b, c, lines, buttons)
    elseif event == "mouse_scroll" then
      onScroll(a, lines)
    end
  end
end

local function main()
  if not term.isColour() then error("needs an advanced computer or advanced pocket computer", 0) end
  openModems()
  applyTheme()
  if pinned then
    local ok, err = pcall(ensurePinned)
    push(screens.rows(pinned.db, pinned.table))
    if not ok then setStatus(tostring(err), C.danger) end
  else
    push(screens.databases())
  end
  local ok, err = pcall(loop)
  resetTheme()
  if not ok and err ~= "Terminated" then printError(err) end
end

main()
