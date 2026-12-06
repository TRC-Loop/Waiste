-- WaisteDB server: databases are folders, tables are files, served over rednet
-- protocol and ops: see README.md
local config = require("config")
local net = require("net")
local clock = require("clock")

local VERSION = 2
local NAME_PATTERN = "^[%w_%-]+$"
local MAX_VALUE = 256
local MAX_LIMIT = 200
local DEFAULT_LIMIT = 50
local TYPES = { text = true, number = true, bool = true }
local STATS_EVERY = 15

local dataDir = config.get("waiste.db.dataDir")
local historySize = config.get("waiste.db.history")
local cache = {}
local stats = { requests = 0, errors = 0, perMinute = 0, minuteStart = os.clock(), minuteCount = 0 }

-- paths

local function validName(name)
  return type(name) == "string" and #name <= 32 and name:match(NAME_PATTERN) ~= nil
end

local function dbPath(db) return fs.combine(dataDir, db) end
local function tablePath(db, tbl) return fs.combine(dbPath(db), tbl .. ".tbl") end

local function fail(text) error(text, 0) end

-- storage: write .tmp, keep the old file as .bak until the new one is in place.
-- on load the first of file, .tmp, .bak that parses wins, so a crash at any point loses at most the last write

local function readTableFile(path)
  if not fs.exists(path) then return nil end
  local file = fs.open(path, "r")
  local text = file.readAll()
  file.close()
  local data = textutils.unserialize(text)
  if type(data) == "table" and type(data.rows) == "table" and type(data.columns) == "table" then return data end
  return nil
end

-- version 1 tables had plain column names and no history
local function migrate(data)
  if (data.version or 1) < 2 then
    local columns = {}
    for _, col in ipairs(data.columns) do
      columns[#columns + 1] = type(col) == "table" and col or { name = col, type = "text", required = false, unique = false }
    end
    data.columns = columns
    data.history = data.history or {}
    data.seq = data.seq or 0
    data.version = 2
  end
  return data
end

local function loadTable(db, tbl)
  cache[db] = cache[db] or {}
  if cache[db][tbl] then return cache[db][tbl] end
  local path = tablePath(db, tbl)
  local data
  for _, candidate in ipairs({ path, path .. ".tmp", path .. ".bak" }) do
    data = readTableFile(candidate)
    if data then
      if candidate ~= path then
        if fs.exists(path) then fs.delete(path) end
        fs.copy(candidate, path)
      end
      break
    end
  end
  for _, extra in ipairs({ path .. ".tmp", path .. ".bak" }) do
    if fs.exists(extra) then fs.delete(extra) end
  end
  if not data then return nil end
  data = migrate(data)
  cache[db][tbl] = data
  return data
end

local function saveTable(db, tbl, data)
  local path = tablePath(db, tbl)
  local tmp, bak = path .. ".tmp", path .. ".bak"
  local ok, err = pcall(function()
    local file = assert(fs.open(tmp, "w"))
    file.write(textutils.serialize(data, { compact = true }))
    file.close()
  end)
  if not ok then
    if fs.exists(tmp) then fs.delete(tmp) end
    cache[db][tbl] = nil  -- drop the change from memory too, reload from disk next time
    fail("save failed, disk full? " .. tostring(err))
  end
  if fs.exists(bak) then fs.delete(bak) end
  if fs.exists(path) then fs.move(path, bak) end
  fs.move(tmp, path)
  if fs.exists(bak) then fs.delete(bak) end
  cache[db] = cache[db] or {}
  cache[db][tbl] = data
end

local function requireDb(db)
  if not validName(db) then fail("invalid database name") end
  if not fs.isDir(dbPath(db)) then fail("database not found: " .. db) end
end

local function requireTable(db, tbl)
  requireDb(db)
  if not validName(tbl) then fail("invalid table name") end
  local data = loadTable(db, tbl)
  if not data then fail("table not found: " .. tbl) end
  return data
end

local function tableNames(db)
  local names = {}
  for _, file in ipairs(fs.list(dbPath(db))) do
    local base = file:match("^(.-)%.tbl$")
    if base then names[#names + 1] = base end
  end
  table.sort(names)
  return names
end

-- columns and values

local function columnIndex(data, name)
  for i, col in ipairs(data.columns) do
    if col.name == name then return i, col end
  end
  return nil
end

local function requireColumn(data, name)
  local i, col = columnIndex(data, name)
  if not i then fail("unknown column: " .. tostring(name)) end
  return i, col
end

local TRUE = { ["true"] = true, yes = true, y = true, on = true, ["1"] = true }
local FALSE = { ["false"] = true, no = true, n = true, off = true, ["0"] = true }

-- converts to the column type, "" and nil mean empty
local function convert(col, value)
  if value == nil or value == "" then return nil end
  if col.type == "number" then
    local n = tonumber(value)
    if not n then fail(col.name .. " must be a number") end
    return n
  elseif col.type == "bool" then
    if type(value) == "boolean" then return value end
    local text = tostring(value):lower()
    if TRUE[text] then return true end
    if FALSE[text] then return false end
    fail(col.name .. " must be yes or no")
  end
  local text = tostring(value)
  if #text > MAX_VALUE then fail(col.name .. " is longer than " .. MAX_VALUE) end
  return text
end

local function normalizeColumn(spec)
  if type(spec) == "string" then spec = { name = spec } end
  if type(spec) ~= "table" then fail("bad column") end
  local col = { name = spec.name, type = spec.type or "text", required = spec.required == true, unique = spec.unique == true }
  if not validName(col.name) or col.name == "id" then fail("invalid column name: " .. tostring(col.name)) end
  if not TYPES[col.type] then fail("unknown type: " .. tostring(col.type)) end
  return col
end

local function checkRow(data, row, ignoreId)
  for _, col in ipairs(data.columns) do
    local value = row[col.name]
    if col.required and value == nil then fail(col.name .. " is required") end
    if col.unique and value ~= nil then
      for id, other in pairs(data.rows) do
        if id ~= ignoreId and other[col.name] == value then fail(col.name .. " must be unique, #" .. id .. " has it") end
      end
    end
  end
end

local function copyRow(row)
  local out = {}
  for k, v in pairs(row) do out[k] = v end
  return out
end

-- history

local function record(data, msg, sender, entry)
  data.seq = data.seq + 1
  entry.seq = data.seq
  entry.t = clock.nowMs()
  entry.by = type(msg.user) == "string" and msg.user:sub(1, 32) or ("#" .. sender)
  table.insert(data.history, entry)
  while #data.history > historySize do table.remove(data.history, 1) end
end

-- queries

local function compare(a, b)
  if a == nil then return false end
  if b == nil then return true end
  if type(a) ~= type(b) then return tostring(a) < tostring(b) end
  if type(a) == "boolean" then return (a and 1 or 0) < (b and 1 or 0) end
  if type(a) == "string" then return a:lower() < b:lower() end
  return a < b
end

local OPS = {
  ["="] = function(a, b) return a == b end,
  ["!="] = function(a, b) return a ~= b end,
  ["<"] = function(a, b) return a ~= nil and b ~= nil and compare(a, b) end,
  [">"] = function(a, b) return a ~= nil and b ~= nil and compare(b, a) end,
  ["<="] = function(a, b) return a ~= nil and b ~= nil and not compare(b, a) end,
  [">="] = function(a, b) return a ~= nil and b ~= nil and not compare(a, b) end,
  ["~"] = function(a, b) return a ~= nil and tostring(a):lower():find(tostring(b):lower(), 1, true) ~= nil end,
}

local function buildFilters(data, where)
  local filters = {}
  for _, cond in ipairs(type(where) == "table" and where or {}) do
    local col, op, value = cond[1], cond[2], cond[3]
    local check = OPS[op]
    if not check then fail("unknown filter: " .. tostring(op)) end
    local column
    if col == "id" then column = { name = "id", type = "number" } else column = select(2, requireColumn(data, col)) end
    local target = op == "~" and value or convert(column, value)
    filters[#filters + 1] = function(row) return check(row[col], target) end
  end
  return filters
end

local function matchesSearch(row, needle)
  for _, value in pairs(row) do
    if tostring(value):lower():find(needle, 1, true) then return true end
  end
  return false
end

local function query(data, msg)
  local filters = buildFilters(data, msg.where)
  local needle = type(msg.search) == "string" and msg.search ~= "" and msg.search:lower() or nil
  local rows = {}
  for _, row in pairs(data.rows) do
    local keep = not needle or matchesSearch(row, needle)
    for i = 1, #filters do
      if not keep then break end
      keep = filters[i](row)
    end
    if keep then rows[#rows + 1] = row end
  end
  local sort = msg.sort or "id"
  if sort ~= "id" then requireColumn(data, sort) end
  local desc = msg.desc == true
  table.sort(rows, function(a, b)
    local x, y = a[sort], b[sort]
    if x == y then return a.id < b.id end
    if desc then
      if x == nil then return false end
      if y == nil then return true end
      return compare(y, x)
    end
    return compare(x, y)
  end)
  local offset = math.max(0, math.floor(tonumber(msg.offset) or 0))
  local limit = math.min(MAX_LIMIT, math.max(0, math.floor(tonumber(msg.limit) or DEFAULT_LIMIT)))
  local page = {}
  for i = offset + 1, math.min(#rows, offset + limit) do page[#page + 1] = rows[i] end
  return { rows = page, total = #rows, offset = offset }
end

local function rowCount(data)
  local n = 0
  for _ in pairs(data.rows) do n = n + 1 end
  return n
end

-- handlers: (msg, sender) -> result, errors with fail()

local H = {}

function H.ping() return { version = VERSION, id = os.getComputerID() } end

function H.stats()
  return { requests = stats.requests, errors = stats.errors, perMinute = stats.perMinute,
    dbs = stats.dbs, tables = stats.tables, rows = stats.rows, free = fs.getFreeSpace(dataDir) }
end

function H.listDbs()
  local dbs = {}
  for _, name in ipairs(fs.list(dataDir)) do
    if fs.isDir(dbPath(name)) then dbs[#dbs + 1] = name end
  end
  table.sort(dbs)
  return dbs
end

function H.createDb(msg)
  if not validName(msg.db) then fail("invalid database name") end
  local created = not fs.isDir(dbPath(msg.db))
  if created then fs.makeDir(dbPath(msg.db)) end
  return { created = created }
end

function H.dropDb(msg)
  requireDb(msg.db)
  fs.delete(dbPath(msg.db))
  cache[msg.db] = nil
  return { dropped = msg.db }
end

function H.renameDb(msg)
  requireDb(msg.db)
  if not validName(msg.to) then fail("invalid database name") end
  if fs.exists(dbPath(msg.to)) then fail("database exists: " .. msg.to) end
  fs.move(dbPath(msg.db), dbPath(msg.to))
  cache[msg.db] = nil
  return { db = msg.to }
end

function H.listTables(msg)
  requireDb(msg.db)
  local out = {}
  for _, name in ipairs(tableNames(msg.db)) do
    local data = loadTable(msg.db, name)
    if data then out[#out + 1] = { name = name, rows = rowCount(data), columns = #data.columns } end
  end
  return out
end

-- creates the table, or adds the columns an existing table is missing
function H.createTable(msg, sender)
  requireDb(msg.db)
  if not validName(msg.table) then fail("invalid table name") end
  if type(msg.columns) ~= "table" or #msg.columns == 0 then fail("columns required") end
  local columns = {}
  for _, spec in ipairs(msg.columns) do columns[#columns + 1] = normalizeColumn(spec) end
  local data = loadTable(msg.db, msg.table)
  local created = data == nil
  data = data or { version = 2, columns = {}, nextId = 1, rows = {}, history = {}, seq = 0 }
  local added = {}
  for _, col in ipairs(columns) do
    if not columnIndex(data, col.name) then
      if col.required and next(data.rows) then col.required = false end
      table.insert(data.columns, col)
      added[#added + 1] = col.name
    end
  end
  if created or #added > 0 then
    record(data, msg, sender, { op = created and "createTable" or "addColumn", schema = true, columns = added })
    saveTable(msg.db, msg.table, data)
  end
  return { created = created, columns = data.columns }
end

function H.dropTable(msg)
  requireTable(msg.db, msg.table)
  local path = tablePath(msg.db, msg.table)
  for _, p in ipairs({ path, path .. ".tmp", path .. ".bak" }) do
    if fs.exists(p) then fs.delete(p) end
  end
  cache[msg.db][msg.table] = nil
  return { dropped = msg.table }
end

function H.renameTable(msg)
  requireTable(msg.db, msg.table)
  if not validName(msg.to) then fail("invalid table name") end
  if fs.exists(tablePath(msg.db, msg.to)) then fail("table exists: " .. msg.to) end
  fs.move(tablePath(msg.db, msg.table), tablePath(msg.db, msg.to))
  cache[msg.db][msg.table] = nil
  return { table = msg.to }
end

function H.describe(msg)
  local data = requireTable(msg.db, msg.table)
  return { columns = data.columns, count = rowCount(data), nextId = data.nextId }
end

function H.addColumn(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local col = normalizeColumn(msg.column)
  if columnIndex(data, col.name) then fail("column exists: " .. col.name) end
  if col.required and next(data.rows) then fail("new column can not be required while rows exist") end
  table.insert(data.columns, col)
  record(data, msg, sender, { op = "addColumn", schema = true, columns = { col.name } })
  saveTable(msg.db, msg.table, data)
  return data.columns
end

function H.renameColumn(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local _, col = requireColumn(data, msg.column)
  if not validName(msg.to) or msg.to == "id" then fail("invalid column name") end
  if columnIndex(data, msg.to) then fail("column exists: " .. msg.to) end
  for _, row in pairs(data.rows) do
    row[msg.to], row[col.name] = row[col.name], nil
  end
  record(data, msg, sender, { op = "renameColumn", schema = true, columns = { col.name, msg.to } })
  col.name = msg.to
  saveTable(msg.db, msg.table, data)
  return data.columns
end

function H.dropColumn(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local i, col = requireColumn(data, msg.column)
  if #data.columns == 1 then fail("a table needs at least one column") end
  table.remove(data.columns, i)
  for _, row in pairs(data.rows) do row[col.name] = nil end
  record(data, msg, sender, { op = "dropColumn", schema = true, columns = { col.name } })
  saveTable(msg.db, msg.table, data)
  return data.columns
end

-- changes type / required / unique, converting every row first so nothing changes if one fails
function H.alterColumn(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local _, col = requireColumn(data, msg.column)
  local want = { name = col.name, type = msg.type or col.type, required = col.required, unique = col.unique }
  if msg.required ~= nil then want.required = msg.required == true end
  if msg.unique ~= nil then want.unique = msg.unique == true end
  if not TYPES[want.type] then fail("unknown type: " .. tostring(want.type)) end
  local converted, seen = {}, {}
  for id, row in pairs(data.rows) do
    local ok, value = pcall(convert, want, row[col.name] ~= nil and tostring(row[col.name]) or nil)
    if not ok then fail(("#%d: %s"):format(id, value)) end
    if want.required and value == nil then fail(("#%d has no %s"):format(id, col.name)) end
    if want.unique and value ~= nil then
      if seen[value] then fail(("#%d and #%d share a %s"):format(seen[value], id, col.name)) end
      seen[value] = id
    end
    converted[id] = value
  end
  for id, row in pairs(data.rows) do row[col.name] = converted[id] end
  col.type, col.required, col.unique = want.type, want.required, want.unique
  record(data, msg, sender, { op = "alterColumn", schema = true, columns = { col.name } })
  saveTable(msg.db, msg.table, data)
  return data.columns
end

function H.list(msg)
  return query(requireTable(msg.db, msg.table), msg)
end

function H.get(msg)
  local data = requireTable(msg.db, msg.table)
  local row = data.rows[tonumber(msg.id)]
  if not row then fail("row not found") end
  return row
end

local function applyValues(data, row, values)
  if type(values) ~= "table" then fail("values must be a table") end
  for name, value in pairs(values) do
    local _, col = requireColumn(data, name)
    row[name] = convert(col, value)
  end
end

function H.insert(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local row = {}
  applyValues(data, row, msg.values)
  checkRow(data, row, nil)
  row.id = data.nextId
  data.rows[row.id] = row
  data.nextId = data.nextId + 1
  record(data, msg, sender, { op = "insert", id = row.id, after = copyRow(row) })
  saveTable(msg.db, msg.table, data)
  return row
end

function H.update(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local id = tonumber(msg.id)
  local old = data.rows[id]
  if not old then fail("row not found") end
  local row = copyRow(old)
  applyValues(data, row, msg.values)
  checkRow(data, row, id)
  data.rows[id] = row
  record(data, msg, sender, { op = "update", id = id, before = copyRow(old), after = copyRow(row) })
  saveTable(msg.db, msg.table, data)
  return row
end

function H.delete(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local id = tonumber(msg.id)
  local old = data.rows[id]
  if not old then fail("row not found") end
  data.rows[id] = nil
  record(data, msg, sender, { op = "delete", id = id, before = copyRow(old) })
  saveTable(msg.db, msg.table, data)
  return { id = id }
end

function H.history(msg)
  local data = requireTable(msg.db, msg.table)
  local offset = math.max(0, math.floor(tonumber(msg.offset) or 0))
  local limit = math.min(MAX_LIMIT, math.max(0, math.floor(tonumber(msg.limit) or DEFAULT_LIMIT)))
  local entries, n = {}, #data.history
  for i = n - offset, math.max(1, n - offset - limit + 1), -1 do entries[#entries + 1] = data.history[i] end
  return { entries = entries, total = n, offset = offset }
end

-- reverts the newest row change. schema changes can not be undone and block undo past them
function H.undo(msg, sender)
  local data = requireTable(msg.db, msg.table)
  local entry = data.history[#data.history]
  if not entry then fail("nothing to undo") end
  if entry.schema then fail("last change was a schema change, can not undo") end
  if entry.op == "insert" then
    data.rows[entry.id] = nil
  else
    local restored = copyRow(entry.before)
    checkRow(data, restored, entry.id)
    data.rows[entry.id] = restored
  end
  table.remove(data.history)
  saveTable(msg.db, msg.table, data)
  return { undone = entry }
end

-- stats for the status board

local function refreshStats()
  local dbs, tables, rows = 0, 0, 0
  for _, db in ipairs(H.listDbs()) do
    dbs = dbs + 1
    for _, t in ipairs(H.listTables({ db = db })) do
      tables = tables + 1
      rows = rows + t.rows
    end
  end
  stats.dbs, stats.tables, stats.rows = dbs, tables, rows
  local info = waiste and waiste.info or {}
  info.requests, info.perMinute, info.errors = stats.requests, stats.perMinute, stats.errors
  info.dbs, info.tables, info.rows, info.free = dbs, tables, rows, fs.getFreeSpace(dataDir)
  info.summary = ("%d req/m, %d rows, %dkB free"):format(stats.perMinute, rows, math.floor(info.free / 1024))
end

local function rollMinute()
  local elapsed = os.clock() - stats.minuteStart
  if elapsed >= 60 then
    stats.perMinute = math.floor(stats.minuteCount * 60 / elapsed + 0.5)
    stats.minuteCount, stats.minuteStart = 0, os.clock()
  end
end

local function countRequest(failed)
  stats.requests = stats.requests + 1
  if failed then stats.errors = stats.errors + 1 end
  stats.minuteCount = stats.minuteCount + 1
  rollMinute()
end

-- request loop

local WRITES = { createDb = true, dropDb = true, renameDb = true, createTable = true, dropTable = true, renameTable = true,
  addColumn = true, renameColumn = true, dropColumn = true, alterColumn = true, insert = true, update = true, delete = true, undo = true }

local function handle(msg, sender)
  if type(msg) ~= "table" then return { ok = false, err = "bad request" } end
  local token = config.get("waiste.db.token")
  if token ~= "" and msg.token ~= token then return { ok = false, err = "unauthorized" } end
  local handler = H[msg.op]
  if not handler then return { ok = false, err = "unknown op: " .. tostring(msg.op) } end
  local ok, result = pcall(handler, msg, sender)
  if not ok then return { ok = false, err = tostring(result) } end
  return { ok = true, data = result }
end

local function log(sender, msg, reply)
  if not waiste or (reply.ok and not WRITES[msg.op]) then return end
  local target = (msg.db or "-") .. "/" .. (msg.table or "-")
  waiste.log(("#%d %s %s %s"):format(sender, tostring(msg.op), target, reply.ok and "ok" or ("error: " .. reply.err)))
end

local function serve()
  while true do
    local sender, msg = rednet.receive(net.DB)
    local reply = handle(msg, sender)
    countRequest(not reply.ok)
    if type(msg) == "table" then
      reply.reqId = msg.reqId
      log(sender, msg, reply)
    end
    rednet.send(sender, reply, net.DB)
  end
end

local function statsLoop()
  while true do
    rollMinute()
    pcall(refreshStats)
    sleep(STATS_EVERY)
  end
end

-- tests load this file with WAISTE_TEST set and call handle directly
if WAISTE_TEST then return { handle = handle, refreshStats = refreshStats } end

if not rednet.isOpen() then error("no modem attached", 0) end
if not fs.isDir(dataDir) then fs.makeDir(dataDir) end
rednet.host(net.DB, net.DB_HOST)
waiste.log(("waistedb v%d online, data in %s"):format(VERSION, dataDir))
parallel.waitForAny(serve, statsLoop)
