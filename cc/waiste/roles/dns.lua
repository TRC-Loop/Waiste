-- DNS server: names for addresses. domains are added on this computer's screen and nowhere
-- else; anyone, inside or outside, can read them.
--
--   resolve { name = "shop.waiste" }   -> { name, address = "100.2.0.1", id = 22 }
--   reverse { address = "100.2.0.1" }  -> { names = { "shop.waiste" } }
--   list {}                            -> { domains = { { name, address, note } } }
--
-- id is the CC computer to send to: for 100.N.0.1 the router of base N (it forwards to the
-- service on its LAN), for 10.N.0.H the computer itself (only reachable on that LAN).
-- stored in WaisteDB, database "network", table "domains", on the DB server on this cable.
-- the addresses come from the DHCP server's tables in the same database.
local clock = require("clock")
local net = require("net")
local picker = require("picker")
local rpc = require("rpc")
local waistedb = require("waistedb")

local DB = "network"
local DOMAINS = "name!*,address!,note,added"
local RELOAD_EVERY = 30

local client, domainsTable
local domains, byName = {}, {}
local routers, computers = {}, {}   -- base n -> router id, address -> computer id
local dbError = "not loaded yet"
local events = {}
local stats = { resolved = 0, unknown = 0 }

local function note(text)
  events[#events + 1] = clock.date("%H:%M:%S") .. " " .. text
  if #events > 50 then table.remove(events, 1) end
  if waiste then
    waiste.info.summary = ("%d domains, %d lookups"):format(#domains, stats.resolved + stats.unknown)
  end
  os.queueEvent("dns_changed")   -- redraws the screen
end

local function index()
  byName = {}
  for _, d in ipairs(domains) do byName[d.name] = d end
end

local function connect()
  if domainsTable then return true end
  if not client then
    local c, err = waistedb.connect()
    if not c then return nil, err end
    client = c
  end
  local t = client:table(DB, "domains")
  local ok, err = t:ensure(DOMAINS)
  if not ok then return nil, err end
  domainsTable = t
  return true
end

local function reload()
  local ok, err = connect()
  if ok then
    local d, h, b
    d, err = domainsTable:all()
    if d then
      domains = d
      index()
      -- addresses from the DHCP server, missing tables just mean no computers yet
      b = client:table(DB, "bases"):all() or {}
      h = client:table(DB, "hosts"):all() or {}
      routers, computers = {}, {}
      for _, base in ipairs(b) do routers[base.n] = base.router end
      for _, host in ipairs(h) do computers[host.address] = host.computer end
      if dbError then note("domains loaded") end
      dbError = nil
      return true
    end
  end
  domainsTable = nil
  if dbError ~= tostring(err) then note("database: " .. tostring(err)) end
  dbError = tostring(err)
  return nil, err
end

-- the computer to send to for an address
local function idOf(address)
  local a, b, c, d = rpc.parseAddress(address)
  if a == 100 and c == 0 and d == 1 then return routers[b] end
  if a == 10 and c == 0 and d == 1 then return routers[b] end
  if a == 10 then return computers[address] end
end

-- requests

local handlers = {}

function handlers.resolve(msg)
  local name = tostring(msg.name or ""):lower()
  local d = byName[name]
  if not d then
    if rpc.parseAddress(name) then return { name = name, address = name, id = idOf(name) } end
    stats.unknown = stats.unknown + 1
    return nil, "unknown domain " .. name
  end
  stats.resolved = stats.resolved + 1
  return { name = d.name, address = d.address, id = idOf(d.address), note = d.note }
end

function handlers.reverse(msg)
  local names = {}
  for _, d in ipairs(domains) do
    if d.address == msg.address then names[#names + 1] = d.name end
  end
  return { names = names }
end

function handlers.list()
  local list = {}
  for _, d in ipairs(domains) do list[#list + 1] = { name = d.name, address = d.address, note = d.note } end
  table.sort(list, function(a, b) return a.name < b.name end)
  return { domains = list }
end

-- screen

local function ask(title, prompt, check)
  while true do
    term.setBackgroundColour(colours.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColour(colours.lime)
    print(title)
    term.setTextColour(colours.white)
    write(prompt)
    local text = (read() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local value, err = check(text)
    if value then return value end
    term.setTextColour(colours.red)
    print(err)
    term.setTextColour(colours.white)
    sleep(2)
  end
end

local function checkName(text)
  text = text:lower()
  if not text:match("^[a-z0-9][a-z0-9%-%.]*[a-z0-9]$") or text:find("..", 1, true) or rpc.parseAddress(text) then
    return nil, "letters, digits, - and . only, e.g. shop.waiste"
  end
  if byName[text] then return nil, text .. " is taken, it points to " .. byName[text].address end
  return text
end

local function checkAddress(text)
  if not rpc.parseAddress(text) then return nil, "an address like 100.2.0.1 or 10.2.0.5" end
  return text
end

local function insert(row)
  local ok, err = connect()
  if not ok then return nil, err end
  local saved
  saved, err = domainsTable:insert(row)
  if not saved then return nil, err end
  domains[#domains + 1] = saved
  index()
  return saved
end

local function addDomain()
  local name = ask("Add a domain", "domain (empty to cancel): ", checkName)
  if not name then return end
  local address = ask("Add a domain: " .. name,
    "address, e.g. 100.2.0.1 for the router of base 2 (empty to cancel): ", checkAddress)
  if not address then return end
  local saved, err = insert({ name = name, address = address, added = clock.date("%Y-%m-%d %H:%M") })
  note(saved and ("added %s -> %s"):format(name, address) or ("could not add %s: %s"):format(name, tostring(err)))
end

local function menu()
  local function items()
    local list = { { label = "+ add a domain", value = "add", colour = colours.lime } }
    table.sort(domains, function(a, b) return a.name < b.name end)
    for _, d in ipairs(domains) do
      local id = idOf(d.address)
      list[#list + 1] = { label = d.name, detail = d.address .. (id and (" (#" .. id .. ")") or ""), value = d }
    end
    list[#list + 1] = { label = "log", detail = events[#events] or "", value = "log", colour = colours.lightGrey }
    return list
  end
  while true do
    local choice = picker.choose({
      title = "DNS  #" .. os.getComputerID(),
      subtitle = function()
        return dbError and ("database: " .. dbError) or ("%d domains, %d lookups, anyone can read them"):format(#domains, stats.resolved + stats.unknown)
      end,
      items = items,
    })
    if choice == "add" then
      addDomain()
    elseif choice == "log" then
      local lines = {}
      for i = #events, 1, -1 do lines[#lines + 1] = { label = events[i], value = "back" } end
      lines[#lines + 1] = { label = "< back", value = "back" }
      picker.choose({ title = "Log", items = lines })
    else
      local action = picker.choose({ title = choice.name .. " -> " .. choice.address, items = {
        { label = "Delete", value = "delete", colour = colours.red }, { label = "Back", value = "back" } } })
      if action == "delete" and picker.confirm("delete " .. choice.name .. "?") then
        local _, err = domainsTable and domainsTable:delete(choice.id)
        if domainsTable and not err then
          for i, d in ipairs(domains) do
            if d.id == choice.id then table.remove(domains, i) break end
          end
          index()
          note("deleted " .. choice.name)
        else
          note("could not delete " .. choice.name .. ": " .. tostring(err or dbError))
        end
      end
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
  rpc.serve(net.DNS, "dns", handlers)
end

if not rednet.isOpen() then error("no modem: the DNS server needs a wired modem to the central router and the DB", 0) end
parallel.waitForAny(serve, reloadLoop, menu)
