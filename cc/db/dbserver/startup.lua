-- waistedb server: keeps databases and tables on disk and serves them over rednet
local CONFIG = {
  protocol = "waistedb",
  hostname = "waistedb",
  token = "change-me",
  dataDir = "/data",
  tableExt = ".tbl",
  tmpExt = ".tmp",
  namePattern = "^[%w_%-]+$",
  maxValueLength = 256,
  version = 1,
}

local cache = {}

-- helpers

local function openModems()
  local modems = { peripheral.find("modem", function(name)
    rednet.open(name)
    return true
  end) }
  if #modems == 0 then error("no modem attached", 0) end
end

local function validName(name)
  return type(name) == "string" and name:match(CONFIG.namePattern) ~= nil
end

local function dbPath(db)
  return fs.combine(CONFIG.dataDir, db)
end

local function tablePath(db, tbl)
  return fs.combine(dbPath(db), tbl .. CONFIG.tableExt)
end

local function log(sender, msg, err)
  local target = (msg.db or "-") .. "/" .. (msg.table or "-")
  local result = err and ("error: " .. err) or "ok"
  print(("%s #%d %s %s %s"):format(os.date("%H:%M:%S"), sender, tostring(msg.op), target, result))
end

-- storage

local function loadTable(db, tbl)
  cache[db] = cache[db] or {}
  if cache[db][tbl] then return cache[db][tbl] end
  local path = tablePath(db, tbl)
  if not fs.exists(path) then return nil end
  local file = fs.open(path, "r")
  local data = textutils.unserialize(file.readAll())
  file.close()
  if type(data) ~= "table" then error("corrupt table file: " .. path, 0) end
  cache[db][tbl] = data
  return data
end

-- writes to a temp file first so a full disk never leaves a half written table
local function saveTable(db, tbl, data)
  local path = tablePath(db, tbl)
  local tmp = path .. CONFIG.tmpExt
  local ok, err = pcall(function()
    local file = assert(fs.open(tmp, "w"))
    file.write(textutils.serialize(data, { compact = true }))
    file.close()
  end)
  if not ok then
    if fs.exists(tmp) then fs.delete(tmp) end
    error("save failed: " .. tostring(err), 0)
  end
  if fs.exists(path) then fs.delete(path) end
  fs.move(tmp, path)
  cache[db] = cache[db] or {}
  cache[db][tbl] = data
end

local function requireDb(db)
  if not validName(db) then error("invalid database name", 0) end
  if not fs.isDir(dbPath(db)) then error("database not found: " .. db, 0) end
end

local function requireTable(db, tbl)
  requireDb(db)
  if not validName(tbl) then error("invalid table name", 0) end
  local data = loadTable(db, tbl)
  if not data then error("table not found: " .. tbl, 0) end
  return data
end

-- only known columns, values become trimmed strings
local function cleanValues(data, values)
  if type(values) ~= "table" then error("values must be a table", 0) end
  local known = {}
  for _, col in ipairs(data.columns) do known[col] = true end
  local clean = {}
  for col, value in pairs(values) do
    if not known[col] then error("unknown column: " .. tostring(col), 0) end
    local text = tostring(value)
    if #text > CONFIG.maxValueLength then error("value too long: " .. col, 0) end
    clean[col] = text
  end
  return clean
end

local function sortedRows(data)
  local rows = {}
  for _, row in pairs(data.rows) do table.insert(rows, row) end
  table.sort(rows, function(a, b) return a.id < b.id end)
  return rows
end

local function rowCount(data)
  local n = 0
  for _ in pairs(data.rows) do n = n + 1 end
  return n
end

-- request handlers

local handlers = {}

function handlers.ping()
  return { version = CONFIG.version }
end

function handlers.listDbs()
  local dbs = {}
  if fs.isDir(CONFIG.dataDir) then
    for _, name in ipairs(fs.list(CONFIG.dataDir)) do
      if fs.isDir(dbPath(name)) then table.insert(dbs, name) end
    end
  end
  table.sort(dbs)
  return dbs
end

function handlers.createDb(msg)
  if not validName(msg.db) then error("invalid database name", 0) end
  local created = not fs.isDir(dbPath(msg.db))
  if created then fs.makeDir(dbPath(msg.db)) end
  return { created = created }
end

function handlers.listTables(msg)
  requireDb(msg.db)
  local tables = {}
  for _, name in ipairs(fs.list(dbPath(msg.db))) do
    local base = name:match("^(.-)" .. CONFIG.tableExt:gsub("%.", "%%.") .. "$")
    if base then table.insert(tables, base) end
  end
  table.sort(tables)
  return tables
end

-- creates the table, or adds any missing columns to an existing one
function handlers.createTable(msg)
  requireDb(msg.db)
  if not validName(msg.table) then error("invalid table name", 0) end
  if type(msg.columns) ~= "table" or #msg.columns == 0 then error("columns required", 0) end
  for _, col in ipairs(msg.columns) do
    if not validName(col) or col == "id" then error("invalid column name: " .. tostring(col), 0) end
  end
  local data = loadTable(msg.db, msg.table)
  local created = data == nil
  data = data or { columns = {}, nextId = 1, rows = {} }
  local known = {}
  for _, col in ipairs(data.columns) do known[col] = true end
  for _, col in ipairs(msg.columns) do
    if not known[col] then table.insert(data.columns, col) end
  end
  saveTable(msg.db, msg.table, data)
  return { created = created, columns = data.columns }
end

function handlers.describe(msg)
  local data = requireTable(msg.db, msg.table)
  return { columns = data.columns, count = rowCount(data) }
end

function handlers.list(msg)
  return sortedRows(requireTable(msg.db, msg.table))
end

function handlers.get(msg)
  local data = requireTable(msg.db, msg.table)
  local row = data.rows[tonumber(msg.id)]
  if not row then error("row not found", 0) end
  return row
end

function handlers.insert(msg)
  local data = requireTable(msg.db, msg.table)
  local row = cleanValues(data, msg.values)
  row.id = data.nextId
  data.rows[row.id] = row
  data.nextId = data.nextId + 1
  saveTable(msg.db, msg.table, data)
  return row
end

function handlers.update(msg)
  local data = requireTable(msg.db, msg.table)
  local row = data.rows[tonumber(msg.id)]
  if not row then error("row not found", 0) end
  for col, value in pairs(cleanValues(data, msg.values)) do row[col] = value end
  saveTable(msg.db, msg.table, data)
  return row
end

function handlers.delete(msg)
  local data = requireTable(msg.db, msg.table)
  local id = tonumber(msg.id)
  if not data.rows[id] then error("row not found", 0) end
  data.rows[id] = nil
  saveTable(msg.db, msg.table, data)
  return { id = id }
end

-- request loop

local function handle(msg)
  if type(msg) ~= "table" then return { ok = false, err = "bad request" } end
  if msg.token ~= CONFIG.token then return { ok = false, err = "unauthorized" } end
  local handler = handlers[msg.op]
  if not handler then return { ok = false, err = "unknown op: " .. tostring(msg.op) } end
  local ok, result = pcall(handler, msg)
  if not ok then return { ok = false, err = tostring(result) } end
  return { ok = true, data = result }
end

local function main()
  openModems()
  if not fs.isDir(CONFIG.dataDir) then fs.makeDir(CONFIG.dataDir) end
  rednet.host(CONFIG.protocol, CONFIG.hostname)
  term.clear()
  term.setCursorPos(1, 1)
  print(("waistedb #%d online as %s"):format(os.getComputerID(), CONFIG.hostname))
  while true do
    local sender, msg = rednet.receive(CONFIG.protocol)
    local reply = handle(msg)
    if type(msg) == "table" then
      reply.reqId = msg.reqId
      log(sender, msg, reply.err)
    end
    rednet.send(sender, reply, CONFIG.protocol)
  end
end

main()
