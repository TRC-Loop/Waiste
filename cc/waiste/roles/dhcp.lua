-- central address server (DHCP). gives every computer a static address.
--
--   100.N.0.1   router of base N (its internet address)
--   10.N.0.1    the same router on its LAN
--   10.N.0.H    computer H in base N
--
-- base 1 is the central base: the router on this computer's cable. addresses are tied to the
-- computer id and never change. everything is stored in WaisteDB (database "network") on the
-- DB server on this cable, so the DB app can show and fix it. domains live on the DNS server.
local clock = require("clock")
local net = require("net")
local picker = require("picker")
local rpc = require("rpc")
local waistedb = require("waistedb")

local DB = "network"
local SCHEMA = {
  bases = "n:number!*,router:number!*,name!,added",
  hosts = "address!*,computer:number!*,base:number!,label,code,added",
}
local RESERVED = { DHCPS = 2, DNSRV = 3, DBSRV = 4 }   -- tidy addresses for the central servers
local RELOAD_EVERY = 60

-- data, kept in memory, the DB is the source of truth

local client, tables
local data = { bases = {}, hosts = {} }
local byRouter, byBase, byComputer, byAddress = {}, {}, {}, {}
local dbError = "not loaded yet"
local events = {}

local function note(text)
  events[#events + 1] = clock.date("%H:%M:%S") .. " " .. text
  if #events > 50 then table.remove(events, 1) end
  if waiste then
    waiste.info.summary = ("%d bases, %d computers"):format(#data.bases, #data.hosts)
  end
  os.queueEvent("dhcp_changed")
end

local function index()
  byRouter, byBase, byComputer, byAddress = {}, {}, {}, {}
  for _, b in ipairs(data.bases) do byRouter[b.router] = b byBase[b.n] = b end
  for _, h in ipairs(data.hosts) do byComputer[h.computer] = h byAddress[h.address] = h end
end

local function connect()
  if tables then return true end
  if not client then
    local c, err = waistedb.connect()
    if not c then return nil, err end
    client = c
  end
  local t = {}
  for name, spec in pairs(SCHEMA) do
    t[name] = client:table(DB, name)
    local ok, err = t[name]:ensure(spec)
    if not ok then return nil, "address database: " .. tostring(err) end
  end
  tables = t
  return true
end

local function reload()
  local ok, err = connect()
  if ok then
    local fresh = {}
    for name in pairs(SCHEMA) do
      fresh[name], err = tables[name]:all()
      if not fresh[name] then ok = false break end
    end
    if ok then
      data = fresh
      index()
      if dbError then note("address database loaded") end
      dbError = nil
      return true
    end
  end
  tables = nil
  if dbError ~= tostring(err) then note("address database: " .. tostring(err)) end
  dbError = tostring(err)
  return nil, err
end

local function insert(name, row)
  if not tables then
    local ok, err = connect()
    if not ok then return nil, err end
  end
  local saved, err = tables[name]:insert(row)
  if not saved then return nil, err end
  data[name][#data[name] + 1] = saved
  index()
  return saved
end

local function remove(name, row)
  local _, err = tables[name]:delete(row.id)
  if err then return nil, err end
  for i, r in ipairs(data[name]) do
    if r.id == row.id then table.remove(data[name], i) break end
  end
  index()
  return true
end

-- requests

local function baseInfo(b)
  return { n = b.n, name = b.name, public = ("100.%d.0.1"):format(b.n), lan = ("10.%d.0.1"):format(b.n) }
end

local handlers = {}

-- a router asks for its base number. the router on this cable asks for itself: base 1
function handlers.registerBase(msg, sender)
  local router = tonumber(msg.router)
  if not router then return nil, "router id missing" end
  local known = byRouter[router]
  if known then return baseInfo(known) end
  if dbError then return nil, "address database not reachable" end
  local n
  if router == sender and not byBase[1] then
    n = 1
  else
    for i = 2, 254 do
      if not byBase[i] then n = i break end
    end
  end
  if not n then return nil, "no base numbers left" end
  local saved, err = insert("bases", { n = n, router = router, name = n == 1 and "central" or ("base" .. n), added = clock.date("%Y-%m-%d %H:%M") })
  if not saved then return nil, err end
  note(("base %d for router #%d"):format(n, router))
  return baseInfo(saved)
end

-- a computer asks for its address. through a router the router adds its base number
function handlers.lease(msg, sender)
  local computer = tonumber(msg.computer)
  if not computer then return nil, "computer id missing" end
  local base = tonumber(msg.base)
  if not base then
    if sender ~= computer then return nil, "this computer is on the internet without a router, put it behind one" end
    base = 1
  end
  if not byBase[base] then return nil, ("base %d is unknown, its router has to start first"):format(base) end
  local known = byComputer[computer]
  if known and known.base == base then
    if (msg.label and msg.label ~= known.label) or (msg.code and msg.code ~= known.code) then
      local updated = tables and tables.hosts:update(known.id, { label = msg.label, code = msg.code })
      if updated then known.label, known.code = msg.label, msg.code end
    end
    return { address = known.address, base = base }
  end
  if dbError then return nil, "address database not reachable" end
  if known then   -- moved to another base: new address there
    remove("hosts", known)
    note(("#%d moved from base %d to %d"):format(computer, known.base, base))
  end
  local h
  local want = base == 1 and RESERVED[msg.code]
  if want and not byAddress[("10.1.0.%d"):format(want)] then h = want end
  if not h then
    -- in base 1, .2 to .4 are kept for the central servers
    for i = base == 1 and 5 or 2, 254 do
      if not byAddress[("10.%d.0.%d"):format(base, i)] then h = i break end
    end
  end
  if not h then return nil, ("base %d is full"):format(base) end
  local address = ("10.%d.0.%d"):format(base, h)
  local saved, err = insert("hosts", { address = address, computer = computer, base = base, label = msg.label, code = msg.code, added = clock.date("%Y-%m-%d %H:%M") })
  if not saved then return nil, err end
  note(("%s for #%d %s"):format(address, computer, msg.label or ""))
  return { address = address, base = base }
end

-- everything, for anyone who wants to look (TRMNL, other servers)
function handlers.list()
  return { bases = data.bases, hosts = data.hosts }
end

-- screen

local function listScreen(title, rows, labelOf, detailOf)
  local items = {}
  for _, row in ipairs(rows) do items[#items + 1] = { label = labelOf(row), detail = detailOf(row), value = row } end
  items[#items + 1] = { label = "< back", value = "back" }
  picker.choose({ title = title, subtitle = "fix or delete entries with the DB app (database network)", items = items })
end

local function menu()
  while true do
    local choice = picker.choose({
      title = "DHCP  central address server  #" .. os.getComputerID(),
      subtitle = function()
        return dbError and ("address database: " .. dbError) or ("%d bases, %d computers"):format(#data.bases, #data.hosts)
      end,
      items = function()
        return {
          { label = "Computers", detail = #data.hosts .. " addresses", value = "hosts" },
          { label = "Bases", detail = #data.bases .. " routers", value = "bases" },
          { label = "Log", detail = events[#events] or "", value = "log" },
          { label = "Reload", detail = "read everything from the DB again", value = "reload" },
        }
      end,
    })
    if choice == "hosts" then
      table.sort(data.hosts, function(a, b) return a.base ~= b.base and a.base < b.base or a.address < b.address end)
      listScreen("Computers", data.hosts, function(h) return h.address end,
        function(h) return ("#%d %s %s"):format(h.computer, h.label or "", h.code or "") end)
    elseif choice == "bases" then
      table.sort(data.bases, function(a, b) return a.n < b.n end)
      listScreen("Bases", data.bases, function(b) return ("100.%d.0.1"):format(b.n) end,
        function(b) return ("%s, router #%d"):format(b.name, b.router) end)
    elseif choice == "log" then
      local items = {}
      for i = #events, 1, -1 do items[#items + 1] = { label = events[i], value = "back" } end
      items[#items + 1] = { label = "< back", value = "back" }
      picker.choose({ title = "Log", items = items })
    elseif choice == "reload" then
      reload()
    end
  end
end

local function reloadLoop()
  while true do
    reload()
    sleep(dbError and 10 or RELOAD_EVERY)
  end
end

local function serve()
  rpc.serve(net.DHCP, "dhcp", handlers, function(sender, msg, ok, err)
    if not ok then note(("#%d %s: %s"):format(sender, tostring(msg.op), tostring(err))) end
  end)
end

if not rednet.isOpen() then error("no modem: the DHCP server needs a wired modem to the central router and the DB", 0) end
parallel.waitForAny(serve, reloadLoop, menu)
