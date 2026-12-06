-- router and firewall: the wired modems are the LAN, the ender (or wireless) modem is the internet.
--
-- the LAN side uses rednet as usual. the internet side is never opened for rednet: CC's rednet
-- turns everything arriving on an open modem into rednet messages, so anyone in the world could
-- talk to this computer's programs. instead the router listens on the repeat channel (65533),
-- which every rednet send also goes out on, and decides itself what gets in:
--
--   waiste.router.expose = "waistedb"          services the internet may use (protocol[=hostname])
--
-- for an exposed service the router answers lookups from the internet with its own id, passes
-- requests to the LAN computer hosting it and sends the answers back. everything else is dropped.
-- requests must carry a reqId (waistedb does), that's how answers find their way back.
--
-- no ender modem on the router itself? it uses a wireless router (code WLESS) on the cable
-- instead, so the ender modem can sit somewhere else. that computer only passes frames along,
-- every decision is made here.
local clock = require("clock")
local config = require("config")
local net = require("net")

local REPEAT, BROADCAST = 65533, 65535
local UPLINK = "waiste_uplink"
local PENDING_SECONDS = 30
local RESOLVE_EVERY = 30
local LOG_SIZE = 200
local LOG_FILE = "/waiste/router.log"

local myId = os.getComputerID()

-- modems

local wanName, wan
local lanNames = {}
local names = peripheral.getNames()
table.sort(names)
for _, name in ipairs(names) do
  if peripheral.getType(name) == "modem" then
    local m = peripheral.wrap(name)
    if m.isWireless() then
      if not wan then wanName, wan = name, m end
    else
      lanNames[#lanNames + 1] = name
    end
  end
end
if #lanNames == 0 then error("no wired modem: the router needs one for the LAN side", 0) end
for _, name in ipairs(lanNames) do
  if not rednet.isOpen(name) then rednet.open(name) end
end

local uplinkId   -- the wireless router's id when the ender modem is on another computer

-- finds the wireless routers on the cable, asks which one when there are several
local function chooseUplink()
  local saved = config.get("waiste.router.uplink")
  while true do
    local found = { rednet.lookup(UPLINK) }
    table.sort(found)
    for _, id in ipairs(found) do
      if id == saved then return id end
    end
    if #found == 1 then return found[1] end
    if #found > 1 then
      local items = {}
      for _, id in ipairs(found) do items[#items + 1] = { label = "wireless router #" .. id, value = id } end
      return require("picker").choose({
        title = "Which wireless router?",
        subtitle = "this router has no ender modem, it talks to the internet through one of these",
        items = items,
      })
    end
    term.setBackgroundColour(colours.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColour(colours.orange)
    print("No ender modem on this router.")
    term.setTextColour(colours.white)
    print("Put an ender modem on it, or set up a computer with the code WLESS (wireless router) on the same cable, with an ender modem.")
    print("")
    print("Looking again in 10 seconds...")
    sleep(10)
    if peripheral.find("modem", function(_, m) return m.isWireless() end) then os.reboot() end
  end
end

if wan then
  rednet.close(wanName)
  wan.closeAll()
  wan.open(REPEAT)
else
  uplinkId = chooseUplink()
  config.set("waiste.router.uplink", uplinkId)
  rednet.send(uplinkId, { cmd = "claim" }, UPLINK)
  wanName = "wireless router #" .. uplinkId
end

-- rules

local function parseRules(text)
  local rules, list = {}, {}
  for item in (text or ""):gmatch("[^,%s]+") do
    local protocol, host = item:match("^([^=]+)=(.+)$")
    protocol = protocol or item
    rules[protocol] = { protocol = protocol, host = host or protocol }
    list[#list + 1] = protocol
  end
  return rules, list
end

local rules, ruleList = parseRules(config.get("waiste.router.expose"))
local rateLimit = config.get("waiste.router.rateLimit")

-- log

local log = {}
local stats = { inbound = 0, outbound = 0, dropped = 0, limited = 0, errors = 0 }
local COLOURS = { ["in"] = colours.lime, out = colours.lightBlue, drop = colours.red, info = colours.lightGrey, error = colours.orange }

local function saveLog()
  local file = fs.open(LOG_FILE, "w")
  if not file then return end
  for _, entry in ipairs(log) do
    file.writeLine(("%s %-5s %s%s"):format(entry.time, entry.kind, entry.text, entry.count > 1 and (" (x%d)"):format(entry.count) or ""))
  end
  file.close()
end

local dirty = false
local function add(kind, text)
  local last = log[#log]
  if last and last.kind == kind and last.text == text then
    last.count = last.count + 1
    last.time = clock.date("%H:%M:%S")
  else
    log[#log + 1] = { time = clock.date("%H:%M:%S"), kind = kind, text = text, count = 1 }
    if #log > LOG_SIZE then table.remove(log, 1) end
  end
  dirty = true
  os.queueEvent("router_log")
end

-- screen

local lanSeen = {}

local function countLan()
  local now, n = os.clock(), 0
  for _, t in pairs(lanSeen) do
    if now - t < 35 then n = n + 1 end
  end
  return n
end

local function draw()
  local w, h = term.getSize()
  term.setBackgroundColour(colours.black)
  term.clear()
  local function line(y, text, fg, bg)
    term.setCursorPos(1, y)
    term.setBackgroundColour(bg or colours.black)
    term.setTextColour(fg or colours.white)
    term.clearLine()
    term.write(text:sub(1, w))
  end
  line(1, (" ROUTER #%d %s"):format(myId, os.getComputerLabel() or ""), colours.black, colours.lime)
  term.setCursorPos(math.max(1, w - 8), 1)
  term.write(clock.date("%H:%M:%S"))
  line(2, (" internet: %s   LAN: %d computers"):format(wanName, countLan()), colours.lightGrey)
  line(3, " open: " .. (#ruleList > 0 and table.concat(ruleList, ", ") or "nothing (set waiste.router.expose)"),
    #ruleList > 0 and colours.yellow or colours.lightGrey)
  line(4, (" in %d  out %d  dropped %d  limited %d  errors %d"):format(stats.inbound, stats.outbound, stats.dropped, stats.limited, stats.errors), colours.white, colours.grey)
  local first = math.max(1, #log - (h - 5) + 1)
  local y = 5
  for i = first, #log do
    local e = log[i]
    local text = ("%s %-4s %s%s"):format(e.time, e.kind, e.text, e.count > 1 and (" x%d"):format(e.count) or "")
    line(y, text, COLOURS[e.kind] or colours.white)
    y = y + 1
  end
end

local function summary()
  if not waiste then return end
  waiste.info.summary = ("%d in, %d out, %d dropped"):format(stats.inbound, stats.outbound, stats.dropped)
  waiste.info.router = { wan = wanName, uplink = uplinkId, lan = #lanNames, open = ruleList, dropped = stats.dropped }
end

-- forwarding

local servers = {}      -- protocol -> LAN computer id
local pending = {}      -- our reqId -> { sender, reqId, protocol, server, at }
local counter = 0
local seen, seenOrder = {}, {}
local buckets = {}      -- sender -> { start, count }

local function wanSend(target, protocol, message)
  local frame = { nMessageID = math.random(1, 2147483647), nRecipient = target, nSender = myId, message = message, sProtocol = protocol }
  if wan then
    wan.transmit(target, myId, frame)
    wan.transmit(REPEAT, myId, frame)
  else
    rednet.send(uplinkId, { cmd = "transmit", channel = target, reply = myId, frame = frame }, UPLINK)
  end
end

local function remember(id)
  if seen[id] then return false end
  seen[id] = true
  seenOrder[#seenOrder + 1] = id
  if #seenOrder > 500 then seen[table.remove(seenOrder, 1)] = nil end
  return true
end

local function limited(sender)
  local now = os.clock()
  local b = buckets[sender]
  if not b or now - b.start >= 10 then
    b = { start = now, count = 0 }
    buckets[sender] = b
  end
  b.count = b.count + 1
  return b.count > rateLimit
end

local function drop(text)
  stats.dropped = stats.dropped + 1
  add("drop", text)
end

local function fromInternet(frame, reply)
  if type(frame) ~= "table" or not frame.nMessageID or not remember(frame.nMessageID) then return end
  local sender = tonumber(frame.nSender) or reply
  local protocol, msg = frame.sProtocol, frame.message
  if frame.nRecipient == BROADCAST then
    if protocol == "dns" and type(msg) == "table" and msg.sType == "lookup" then
      local rule = rules[msg.sProtocol]
      if rule and (msg.sHostname == nil or msg.sHostname == rule.host) then
        if servers[rule.protocol] then
          wanSend(sender, "dns", { sType = "lookup response", sProtocol = rule.protocol, sHostname = rule.host })
          add("in", ("#%d looked up %s"):format(sender, rule.protocol))
        else
          add("error", ("#%d looked up %s, no LAN computer hosts it"):format(sender, rule.protocol))
        end
      end
      return   -- lookups for things we don't offer are other people's business
    end
    drop(("broadcast %s from #%d"):format(tostring(protocol), sender))
  elseif frame.nRecipient == myId then
    local rule = rules[protocol]
    if not rule then
      return drop(("%s from #%d, not open"):format(tostring(protocol), sender))
    end
    if limited(sender) then
      stats.limited = stats.limited + 1
      return add("drop", ("#%d over %d requests in 10s"):format(sender, rateLimit))
    end
    if type(msg) ~= "table" or msg.reqId == nil then
      return drop(("%s from #%d without reqId"):format(protocol, sender))
    end
    local server = servers[protocol]
    if not server then
      stats.errors = stats.errors + 1
      add("error", ("%s from #%d, no LAN computer hosts it"):format(protocol, sender))
      return wanSend(sender, protocol, { ok = false, err = "service offline", reqId = msg.reqId })
    end
    counter = counter + 1
    local ours = ("r%d-%d"):format(myId, counter)
    pending[ours] = { sender = sender, reqId = msg.reqId, protocol = protocol, server = server, at = os.clock() }
    local copy = {}
    for k, v in pairs(msg) do copy[k] = v end
    copy.reqId = ours
    rednet.send(server, copy, protocol)
    stats.inbound = stats.inbound + 1
    add("in", ("#%d %s %s -> #%d"):format(sender, protocol, tostring(msg.op or msg.cmd or ""), server))
  end
  -- frames between other computers pass by on the repeat channel, they are none of our business
end

local function fromLan(sender, msg, protocol)
  if protocol == net.STATUS then lanSeen[sender] = os.clock() return end
  if protocol == UPLINK then
    if sender == uplinkId and type(msg) == "table" and msg.cmd == "frame" then fromInternet(msg.frame, msg.reply) end
    return
  end
  if type(msg) ~= "table" or type(msg.reqId) ~= "string" then return end
  local p = pending[msg.reqId]
  if not p or p.server ~= sender or p.protocol ~= protocol then return end
  pending[msg.reqId] = nil
  local copy = {}
  for k, v in pairs(msg) do copy[k] = v end
  copy.reqId = p.reqId
  wanSend(p.sender, protocol, copy)
  stats.outbound = stats.outbound + 1
  add("out", ("#%d <- %s %s"):format(p.sender, protocol, msg.ok == false and ("error: " .. tostring(msg.err)) or "ok"))
end

local function expire()
  local now = os.clock()
  for id, p in pairs(pending) do
    if now - p.at > PENDING_SECONDS then
      pending[id] = nil
      stats.errors = stats.errors + 1
      add("error", ("#%d %s: LAN computer #%d did not answer"):format(p.sender, p.protocol, p.server))
    end
  end
end

-- loops

local function resolver()
  while true do
    for _, protocol in ipairs(ruleList) do
      local id = rednet.lookup(protocol, rules[protocol].host)
      if id ~= servers[protocol] then
        add(id and "info" or "error", id and ("%s is on LAN computer #%d"):format(protocol, id) or (protocol .. ": no LAN computer hosts it"))
      end
      servers[protocol] = id
    end
    sleep(RESOLVE_EVERY)
  end
end

local function events()
  local tick = os.startTimer(1)
  local claimAt = os.clock() + 30
  local saveAt = os.clock() + 30
  while true do
    local event, a, b, c, d = os.pullEvent()
    if event == "modem_message" and a == wanName and b == REPEAT then
      fromInternet(d, c)
    elseif event == "rednet_message" then
      fromLan(a, b, c)
    elseif event == "timer" and a == tick then
      expire()
      if uplinkId and os.clock() >= claimAt then   -- in case the wireless router restarted
        rednet.send(uplinkId, { cmd = "claim" }, UPLINK)
        claimAt = os.clock() + 30
      end
      if dirty and os.clock() >= saveAt then
        saveLog()
        dirty, saveAt = false, os.clock() + 30
      end
      draw()
      tick = os.startTimer(1)
    elseif event == "router_log" then
      summary()
      draw()
    elseif event == "char" and a == "c" then
      log = {}
      draw()
    end
  end
end

add("info", ("router up: internet on %s, LAN on %s"):format(wanName, table.concat(lanNames, ", ")))
if #ruleList == 0 then add("info", "nothing is open to the internet, set waiste.router.expose") end
summary()
draw()
parallel.waitForAny(events, resolver)
