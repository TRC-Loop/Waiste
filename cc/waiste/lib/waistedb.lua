-- WaisteDB client library
--
--   local waistedb = require("waistedb")
--   local db = assert(waistedb.connect())
--   local companies = db:table("waiste", "companies")
--   companies:ensure("name!,owner,employees:number,active:bool")
--   local row = assert(companies:insert({ name = "Acme", employees = 12 }))
--   local page = companies:list({ search = "acme", sort = "name", limit = 10 })
--   for _, r in ipairs(page.rows) do print(r.id, r.name) end
--
-- every call returns data, or nil and an error text
local M = { PROTOCOL = "waistedb", HOST = "waistedb" }

local Client = {}
Client.__index = Client

local Table = {}
Table.__index = Table

local function openModems()
  peripheral.find("modem", function(name)
    if not rednet.isOpen(name) then rednet.open(name) end
    return true
  end)
  return rednet.isOpen()
end

-- opts: timeout, token, user, name (all default to the waiste settings).
-- name: a DNS name, e.g. "shop.waiste", for a DB in another base (through its router)
function M.connect(opts)
  opts = opts or {}
  if not openModems() then return nil, "no modem attached" end
  return setmetatable({
    timeout = opts.timeout or settings.get("waiste.db.timeout") or 3,
    token = opts.token or settings.get("waiste.db.token") or "",
    user = opts.user or settings.get("waiste.user") or os.getComputerLabel() or ("#" .. os.getComputerID()),
    name = opts.name or (settings.get("waiste.db.name") ~= "" and settings.get("waiste.db.name")) or nil,
    counter = 0,
    session = os.epoch("utc"),
  }, Client)
end

function Client:findServer()
  if self.name then
    local ok, rpc = pcall(require, "rpc")
    if not ok then return false end
    local data = rpc.call("waiste_dns", "dns", "resolve", { name = self.name })
    self.server = data and data.id
  else
    self.server = rednet.lookup(M.PROTOCOL, M.HOST)
  end
  return self.server ~= nil
end

function Client:send(msg)
  rednet.send(self.server, msg, M.PROTOCOL)
  local timer = os.startTimer(self.timeout)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "rednet_message" and a == self.server and c == M.PROTOCOL
      and type(b) == "table" and b.reqId == msg.reqId then
      os.cancelTimer(timer)
      if b.ok then return b.data end
      return nil, b.err
    elseif event == "timer" and a == timer then
      return nil, "server timeout"
    end
  end
end

-- raw request, see README.md for ops and fields. retries once with a fresh lookup
function Client:request(op, fields)
  if not self.server and not self:findServer() then return nil, "db server not found" end
  self.counter = self.counter + 1
  local msg = {}
  for k, v in pairs(fields or {}) do msg[k] = v end
  msg.op, msg.token, msg.user = op, self.token, self.user
  msg.reqId = ("%d-%d-%d"):format(os.getComputerID(), self.session, self.counter)
  local data, err = self:send(msg)
  if err == "server timeout" and self:findServer() then data, err = self:send(msg) end
  return data, err
end

function Client:ping() return self:request("ping") end
function Client:stats() return self:request("stats") end
function Client:listDbs() return self:request("listDbs") end
function Client:createDb(db) return self:request("createDb", { db = db }) end
function Client:dropDb(db) return self:request("dropDb", { db = db }) end
function Client:renameDb(db, to) return self:request("renameDb", { db = db, to = to }) end
function Client:listTables(db) return self:request("listTables", { db = db }) end

function Client:table(db, name)
  return setmetatable({ client = self, db = db, name = name }, Table)
end

function Table:request(op, fields)
  fields = fields or {}
  fields.db, fields.table = self.db, self.name
  return self.client:request(op, fields)
end

-- creates the database and table if needed and adds missing columns
function Table:ensure(columns)
  if type(columns) == "string" then columns = M.parseColumns(columns) end
  local _, err = self.client:createDb(self.db)
  if err then return nil, err end
  return self:request("createTable", { columns = columns })
end

function Table:describe() return self:request("describe") end
function Table:drop() return self:request("dropTable") end
function Table:rename(to) return self:request("renameTable", { to = to }) end
-- query: search, where = { { col, op, value } }, sort, desc, offset, limit. ops: = != < > <= >= ~
function Table:list(query) return self:request("list", query) end
function Table:get(id) return self:request("get", { id = id }) end
function Table:insert(values) return self:request("insert", { values = values }) end
function Table:update(id, values) return self:request("update", { id = id, values = values }) end
function Table:delete(id) return self:request("delete", { id = id }) end
function Table:history(offset, limit) return self:request("history", { offset = offset, limit = limit }) end
function Table:undo() return self:request("undo") end
function Table:addColumn(spec)
  if type(spec) == "string" then spec = M.parseColumns(spec)[1] end
  return self:request("addColumn", { column = spec })
end
function Table:renameColumn(column, to) return self:request("renameColumn", { column = column, to = to }) end
function Table:dropColumn(column) return self:request("dropColumn", { column = column }) end
-- changes: type, required, unique
function Table:alterColumn(column, changes)
  local fields = { column = column }
  for k, v in pairs(changes or {}) do fields[k] = v end
  return self:request("alterColumn", fields)
end

-- every row matching the query, page by page
function Table:all(query)
  local rows, offset = {}, 0
  while true do
    local q = {}
    for k, v in pairs(query or {}) do q[k] = v end
    q.offset, q.limit = offset, 200
    local page, err = self:list(q)
    if not page then return nil, err end
    for _, row in ipairs(page.rows) do rows[#rows + 1] = row end
    offset = offset + #page.rows
    if #page.rows == 0 or offset >= page.total then return rows end
  end
end

-- "name!,email*,employees:number,active:bool"
--   ! required, * unique, :text :number :bool type (text if left out)
function M.parseColumns(text)
  local columns = {}
  for part in tostring(text or ""):gmatch("[^,]+") do
    part = part:gsub("^%s+", ""):gsub("%s+$", "")
    local flags = part:match("[!*]+$") or ""
    part = part:sub(1, #part - #flags)
    local name, kind = part:match("^([^:]+):?(.*)$")
    if name and name ~= "" then
      columns[#columns + 1] = {
        name = name,
        type = kind ~= "" and kind or "text",
        required = flags:find("!", 1, true) ~= nil,
        unique = flags:find("*", 1, true) ~= nil,
      }
    end
  end
  return columns
end

-- the column spec back as text, for showing it
function M.columnText(col)
  return col.name .. (col.type ~= "text" and (":" .. col.type) or "") .. (col.required and "!" or "") .. (col.unique and "*" or "")
end

function M.format(value)
  if value == nil then return "" end
  if value == true then return "yes" end
  if value == false then return "no" end
  return tostring(value)
end

return M
