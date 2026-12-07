-- router and firewall: the wired modems are the LAN, the ender (or wireless) modem is the internet.
--
-- the LAN side uses rednet as usual. the internet side is never opened for rednet: CC's rednet
-- turns everything arriving on an open modem into rednet messages, so anyone in the world could
-- talk to this computer's programs. instead the router listens on the repeat channel (65533),
-- which every rednet send also goes out on, and decides itself what gets in:
--
--   waiste.router.expose = "auto"      (default) every service a LAN computer hosts
--   waiste.router.expose = "waistedb"  only these (comma separated protocol[=hostname])
--   waiste.router.block  = ""          never these, on top of waiste's own control traffic
--
-- waiste's control and status traffic (reboot all, update all, ...) never gets in.
-- for an open service the router answers lookups from the internet with its own id, passes
-- requests to the LAN computer hosting it and sends the answers back. everything else is dropped.
-- requests must carry a reqId (waistedb does), that's how answers find their way back.
--
-- addresses: the router asks the central DHCP server for its base number N and is then
-- 100.N.0.1 (internet) and 10.N.0.1 (LAN). it relays DHCP and DNS requests from its LAN to the
-- central servers. answers from the internet only get in when they answer a request it sent.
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
local LOOKUP_SECONDS = 3     -- how long a lookup on the LAN may take
local FRESH_SECONDS = 60     -- a known LAN host is looked up again after this
local RESOLVE_EVERY = 30
local LOG_SIZE = 200
local LOG_FILE = "/waiste/router.log"

local myId = os.getComputerID()
local RELAYED = { [net.DHCP] = "dhcp", [net.DNS] = "dns", [net.HTTP] = "web", [net.MAIL] = "mail" }   -- protocol -> central server's hostname
local BY_DOMAIN = { [net.HTTP] = true, [net.MAIL] = true }   -- servers host these under their domain
local base = config.get("waiste.router.base")

-- modems

local lanNames, wireless = net.modems()
local wanName = wireless[1]
local wan = wanName and peripheral.wrap(wanName)
if #lanNames == 0 then
  error("no wired modem: the router needs one for the LAN side. computer " .. net.describePeripherals(), 0)
end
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
    print("Put an ender modem directly on this computer, or set up a computer with the code WLESS (wireless router) on the same cable, with an ender modem directly on it.")
    print("")
    term.setTextColour(colours.lightGrey)
    print("Computer " .. net.describePeripherals())
    term.setTextColour(colours.white)
    print("")
    print("Looking again in 10 seconds...")
    sleep(10)
    local _, now = net.modems()
    if #now > 0 then os.reboot() end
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
  if text == "auto" then return nil, {} end
  for item in (text or ""):gmatch("[^,%s]+") do
    local protocol, host = item:match("^([^=]+)=(.+)$")
    protocol = protocol or item
    rules[protocol] = { protocol = protocol, host = host }   -- no hostname: any
    list[#list + 1] = protocol
  end
  return rules, list
end

local rules, ruleList = parseRules(config.get("waiste.router.expose"))   -- rules nil = auto
local rateLimit = config.get("waiste.router.rateLimit")

-- never let in: waiste's own control and status traffic, and the link to the wireless router
local BLOCKED = { [net.CONTROL] = true, [net.STATUS] = true, [UPLINK] = true, dns = true }
for item in (config.get("waiste.router.block") or ""):gmatch("[^,%s]+") do BLOCKED[item] = true end

local function allowed(protocol, hostname)
  if type(protocol) ~= "string" or BLOCKED[protocol] then return false end
  if not rules then return true end
  local rule = rules[protocol]
  return rule ~= nil and (rule.host == nil or hostname == nil or hostname == rule.host)
end

local function openText()
  if not rules then return "all LAN services (never waiste control)" end
  if #ruleList == 0 then return "nothing" end
  return table.concat(ruleList, ", ")
end

-- log

local log = {}
local stats = { inbound = 0, outbound = 0, relayed = 0, dropped = 0, limited = 0, errors = 0 }  -- relayed: LAN requests sent out for the base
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
  line(2, (" %s  via %s  LAN: %d"):format(base and ("100.%d.0.1"):format(base) or "no address yet", wanName, countLan()), colours.lightGrey)
  line(3, " open: " .. openText(), colours.yellow)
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
  waiste.info.summary = ("%d in, %d out, %d relayed, %d dropped"):format(stats.inbound, stats.outbound, stats.relayed, stats.dropped)
  waiste.info.router = { wan = wanName, uplink = uplinkId, lan = #lanNames, open = openText(), dropped = stats.dropped,
    inbound = stats.inbound, outbound = stats.outbound, relayed = stats.relayed }
  waiste.info.address = base and ("10.%d.0.1"):format(base)
  waiste.info.public = base and ("100.%d.0.1"):format(base)
end

-- forwarding

local servers = {}      -- protocol -> { id, host, at }, the LAN computer hosting it
local asking = {}       -- protocol .. hostname -> { at, senders = { internet computers waiting } }
local pending = {}      -- our reqId -> { sender, reqId, protocol, server, at }
local counter = 0
local seen, seenOrder = {}, {}
local buckets = {}      -- sender -> { start, count }
local outbound = {}     -- our reqId -> { server, protocol }: requests this router sent to the internet
local wanLookups = {}   -- protocol -> true while this router looks it up on the internet
local wanServers = {}   -- protocol -> internet computer serving it (the central router)
local relayQueue = {}   -- DHCP / DNS requests from the LAN waiting to be relayed
local held = {}         -- requests from the internet waiting for a LAN lookup
local forward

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

local broadcasts = {}   -- protocol -> { count, from }, dropped broadcasts since the last summary

local function flushBroadcasts()
  for protocol, entry in pairs(broadcasts) do
    local n = 0
    for _ in pairs(entry.from) do n = n + 1 end
    add("drop", ("%d %s broadcasts from %d computer%s"):format(entry.count, protocol, n, n == 1 and "" or "s"))
  end
  broadcasts = {}
end

local function answer(sender, protocol, host)
  wanSend(sender, "dns", { sType = "lookup response", sProtocol = protocol, sHostname = host })
  add("in", ("#%d looked up %s"):format(sender, protocol))
end

-- asks the LAN who hosts a service, the answer arrives in fromLan. sender: an internet computer
-- waiting for the answer, nil to just refresh what we know
local function lookup(protocol, hostname, sender)
  local known = servers[hostname and (protocol .. "@" .. hostname) or protocol]
  if known and (hostname == nil or hostname == known.host) and os.clock() - known.at < FRESH_SECONDS then
    if sender then answer(sender, protocol, known.host) end
    return
  end
  local key = protocol .. "\0" .. (hostname or "")
  local entry = asking[key]
  if not entry then
    entry = { at = os.clock(), protocol = protocol, hostname = hostname, senders = {} }
    asking[key] = entry
    rednet.broadcast({ sType = "lookup", sProtocol = protocol, sHostname = hostname }, "dns")
  end
  if sender then entry.senders[sender] = true end
end

-- passes a request from the internet to the LAN computer serving it
forward = function(sender, protocol, msg, server)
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

local function fromInternet(frame, reply)
  if type(frame) ~= "table" or not frame.nMessageID or not remember(frame.nMessageID) then return end
  local sender = tonumber(frame.nSender) or reply
  local protocol, msg = frame.sProtocol, frame.message
  if frame.nRecipient == BROADCAST then
    if protocol == "dns" and type(msg) == "table" and msg.sType == "lookup" then
      -- lookups for things we don't offer are other people's business, they are not logged
      if allowed(msg.sProtocol, msg.sHostname) then lookup(msg.sProtocol, msg.sHostname, sender) end
      return
    end
    -- other people's broadcasts (status every 10s...) would flood the log: counted, logged once a minute
    stats.dropped = stats.dropped + 1
    local key = tostring(protocol)
    local entry = broadcasts[key] or { count = 0, from = {} }
    entry.count = entry.count + 1
    entry.from[sender] = true
    broadcasts[key] = entry
  elseif frame.nRecipient == myId then
    -- answers to what this router asked itself (stateful: nothing else gets in this way)
    if protocol == "dns" and type(msg) == "table" and msg.sType == "lookup response" then
      if wanLookups[msg.sProtocol] then os.queueEvent("router_wan_lookup", msg.sProtocol, sender) end
      return
    end
    if type(msg) == "table" and type(msg.reqId) == "string" and outbound[msg.reqId] then
      if outbound[msg.reqId].server == sender then os.queueEvent("router_wan_reply", msg.reqId, msg) end
      return
    end
    if not allowed(protocol) then
      return drop(("%s from #%d, not open"):format(tostring(protocol), sender))
    end
    if limited(sender) then
      stats.limited = stats.limited + 1
      return add("drop", ("#%d over %d requests in 10s"):format(sender, rateLimit))
    end
    if type(msg) ~= "table" or msg.reqId == nil then
      return drop(("%s from #%d without reqId"):format(protocol, sender))
    end
    -- web and mail requests name their domain, so one base can have several servers
    local host = BY_DOMAIN[protocol] and type(msg.host) == "string" and msg.host or nil
    local known = servers[host and (protocol .. "@" .. host) or protocol]
    local server = known and known.id
    if not server then
      -- not looked up yet (e.g. the sender got our address from DNS): ask the LAN, forward after
      held[#held + 1] = { sender = sender, protocol = protocol, host = host, msg = msg, at = os.clock() }
      return lookup(protocol, host, nil)
    end
    forward(sender, protocol, msg, server)
  end
  -- frames between other computers pass by on the repeat channel, they are none of our business
end

local function fromLan(sender, msg, protocol)
  if protocol == net.STATUS then lanSeen[sender] = os.clock() return end
  if protocol == "dns" and type(msg) == "table" and msg.sType == "lookup response" and allowed(msg.sProtocol, msg.sHostname) then
    local before = servers[msg.sProtocol]
    servers[msg.sProtocol] = { id = sender, host = msg.sHostname, at = os.clock() }
    if msg.sHostname then servers[msg.sProtocol .. "@" .. msg.sHostname] = servers[msg.sProtocol] end
    if not before or before.id ~= sender then add("info", ("%s is on LAN computer #%d"):format(msg.sProtocol, sender)) end
    for key, entry in pairs(asking) do
      if entry.protocol == msg.sProtocol and (entry.hostname == nil or entry.hostname == msg.sHostname) then
        for waiting in pairs(entry.senders) do answer(waiting, msg.sProtocol, msg.sHostname) end
        asking[key] = nil
      end
    end
    for i = #held, 1, -1 do
      local h = held[i]
      if h.protocol == msg.sProtocol and (h.host == nil or h.host == msg.sHostname) then
        table.remove(held, i)
        forward(h.sender, h.protocol, h.msg, sender)
      end
    end
    return
  end
  if protocol == UPLINK then
    if sender == uplinkId and type(msg) == "table" and msg.cmd == "frame" then fromInternet(msg.frame, msg.reply) end
    return
  end
  if type(msg) ~= "table" or type(msg.reqId) ~= "string" then return end
  if RELAYED[protocol] and msg.ok == nil and msg.op then
    relayQueue[#relayQueue + 1] = { sender = sender, msg = msg, protocol = protocol }
    os.queueEvent("router_relay")
    return
  end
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
  for key, entry in pairs(asking) do
    if now - entry.at > LOOKUP_SECONDS then
      asking[key] = nil
      if next(entry.senders) then
        stats.errors = stats.errors + 1
        add("error", ("lookup for %s: no LAN computer hosts it"):format(entry.protocol))
      end
    end
  end
  for i = #held, 1, -1 do
    local h = held[i]
    if now - h.at > LOOKUP_SECONDS then
      table.remove(held, i)
      stats.errors = stats.errors + 1
      add("error", ("%s from #%d, no LAN computer hosts it"):format(h.protocol, h.sender))
      wanSend(h.sender, h.protocol, { ok = false, err = "service offline", reqId = h.msg.reqId })
    end
  end
  for id, p in pairs(pending) do
    if now - p.at > PENDING_SECONDS then
      pending[id] = nil
      stats.errors = stats.errors + 1
      add("error", ("#%d %s: LAN computer #%d did not answer"):format(p.sender, p.protocol, p.server))
    end
  end
end

-- talking to the central servers

local function copyTable(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

local function waitFor(name, match, timeout)
  local timer = os.startTimer(timeout)
  while true do
    local e = { os.pullEvent() }
    if e[1] == name and match(e) then
      os.cancelTimer(timer)
      return e
    elseif e[1] == "timer" and e[2] == timer then
      return nil
    end
  end
end

local central = {}   -- protocol -> { id or false, at }: the server on this cable (central base only)
local callInternet

-- sends a request to the central DHCP / DNS server: on this cable if it's here, else over the
-- internet to the central router. returns the reply table, or nil and an error
local function callCentral(protocol, fields)
  local host = RELAYED[protocol]
  counter = counter + 1
  local ours = ("o%d-%d"):format(myId, counter)
  local msg = copyTable(fields)
  msg.reqId = ours
  local known = central[protocol]
  if not known or os.clock() - known.at > 60 then
    known = { id = rednet.lookup(protocol, host) or false, at = os.clock() }
    central[protocol] = known
  end
  if known.id then
    rednet.send(known.id, msg, protocol)
    local e = waitFor("rednet_message", function(e)
      return e[2] == known.id and e[4] == protocol and type(e[3]) == "table" and e[3].reqId == ours
    end, 8)
    if not e then central[protocol] = nil return nil, host .. " server did not answer" end
    return e[3]
  end
  return callInternet(protocol, nil, msg)
end

-- a request to a computer on the internet (server nil: find the central server by its hostname)
callInternet = function(protocol, server, msg)
  local host = RELAYED[protocol]
  local ours = msg.reqId
  server = server or wanServers[protocol]
  if not server then
    wanLookups[protocol] = true
    wanSend(BROADCAST, "dns", { sType = "lookup", sProtocol = protocol, sHostname = host })
    local e = waitFor("router_wan_lookup", function(e) return e[2] == protocol end, 4)
    wanLookups[protocol] = nil
    if not e then return nil, "central " .. host .. " server not reachable over the internet" end
    server = e[3]
    wanServers[protocol] = server
  end
  local fixed = msg.to ~= nil
  outbound[ours] = { server = server, protocol = protocol }
  wanSend(server, protocol, msg)
  local e = waitFor("router_wan_reply", function(e) return e[2] == ours end, 8)
  outbound[ours] = nil
  if not e then
    if not fixed then wanServers[protocol] = nil end
    return nil, (fixed and ("#" .. server) or ("central " .. host .. " server")) .. " did not answer"
  end
  return e[3]
end

-- gets this router's base number from the central DHCP server
local function baseLoop()
  while true do
    local reply, err = callCentral(net.DHCP, { op = "registerBase", router = myId, name = os.getComputerLabel() })
    if reply and reply.ok then
      if base ~= reply.data.n then
        add("info", ("base %d: internet %s, LAN %s"):format(reply.data.n, reply.data.public, reply.data.lan))
      end
      base = reply.data.n
      config.set("waiste.router.base", base)
      if central[net.DHCP] and central[net.DHCP].id and not rules then
        add("error", "central router: set waiste.router.expose waiste_dhcp,waiste_dns, auto opens the DNS DB to everyone")
      end
      summary()
      sleep(600)
    else
      stats.errors = stats.errors + 1
      add("error", "no base number yet: " .. tostring(reply and reply.err or err))
      sleep(30)
    end
  end
end

-- DHCP and DNS requests from the LAN, passed to the central servers one at a time
local function relayLoop()
  rednet.host(net.DHCP, "relay-" .. myId)
  rednet.host(net.DNS, "relay-" .. myId)
  rednet.host(net.ROUTER, "router-" .. myId)
  while true do
    while #relayQueue == 0 do os.pullEvent("router_relay") end
    local job = table.remove(relayQueue, 1)
    stats.relayed = stats.relayed + 1
    local fields = copyTable(job.msg)
    local reply, err
    if job.protocol == net.DHCP and fields.op == "lease" then
      fields.base = base
      if not base then err = "the router has no base number yet" end
    end
    if not err then
      if BY_DOMAIN[job.protocol] then
        -- a browser (or mail app) on our LAN reaches a domain in another base
        local to = tonumber(fields.to)
        if not to then
          err = "no target"
        elseif to == myId then
          -- our own public address: the site is on our LAN
          local server = rednet.lookup(job.protocol, fields.host)
          if server then
            counter = counter + 1
            fields.reqId = ("o%d-%d"):format(myId, counter)
            rednet.send(server, fields, job.protocol)
            local e = waitFor("rednet_message", function(e)
              return e[2] == server and e[4] == job.protocol and type(e[3]) == "table" and e[3].reqId == fields.reqId
            end, 8)
            if e then reply = e[3] else err = RELAYED[job.protocol] .. " server did not answer" end
          else
            err = "no " .. RELAYED[job.protocol] .. " server for " .. tostring(fields.host)
          end
        else
          counter = counter + 1
          fields.reqId = ("o%d-%d"):format(myId, counter)
          reply, err = callInternet(job.protocol, to, fields)
        end
      else
        reply, err = callCentral(job.protocol, fields)
      end
    end
    reply = reply and copyTable(reply) or { ok = false, err = err }
    reply.reqId = job.msg.reqId
    rednet.send(job.sender, reply, job.protocol)
    local what = RELAYED[job.protocol] .. " " .. tostring(fields.op)
    if reply.ok then
      local result = type(reply.data) == "table" and (reply.data.address or reply.data.name or (fields.host and (fields.host .. tostring(fields.path or "")))) or "ok"
      add("info", ("#%d %s: %s"):format(job.sender, what, tostring(result)))
    else
      stats.errors = stats.errors + 1
      add("error", ("#%d %s: %s"):format(job.sender, what, tostring(reply.err)))
    end
  end
end

-- loops

-- keeps the explicitly opened services looked up, so the log shows where they are
local function resolver()
  while true do
    for _, protocol in ipairs(ruleList) do lookup(protocol, rules[protocol].host) end
    sleep(RESOLVE_EVERY)
  end
end

local function events()
  local tick = os.startTimer(1)
  local claimAt = os.clock() + 30
  local flushAt = os.clock() + 60
  local warned = false
  local saveAt = os.clock() + 30
  while true do
    local event, a, b, c, d = os.pullEvent()
    if event == "modem_message" and a == wanName and b == REPEAT then
      fromInternet(d, c)
    elseif event == "rednet_message" then
      fromLan(a, b, c)
    elseif event == "timer" and a == tick then
      expire()
      if os.clock() >= flushAt then
        flushBroadcasts()
        flushAt = os.clock() + 60
      end
      if waiste and waiste.duplicate and not warned then
        warned = true
        add("error", waiste.duplicate)
      end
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
add("info", "open to the internet: " .. openText())
summary()
draw()
-- CC: Infrastructure fibre servers on the cable: log when a line between bases goes up or down
local function fibreLoop()
  while true do
    local _, name, port, up = os.pullEvent("fibre_link")
    add(up and "info" or "error", ("fibre %s %s %s"):format(tostring(name), tostring(port), up and "up" or "DOWN"))
  end
end

parallel.waitForAny(events, resolver, baseLoop, relayLoop, fibreLoop)
