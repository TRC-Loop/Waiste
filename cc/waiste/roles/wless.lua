-- wireless router: the ender modem of a router (code ROUTR) that sits somewhere else on the cable.
-- it passes internet frames for its router along the cable and sends what the router tells it to.
-- it decides nothing itself: the firewall is the router.
--
-- the ender modem is never opened for rednet (see router.lua), only the repeat channel.
local config = require("config")
local clock = require("clock")

local REPEAT, BROADCAST = 65533, 65535
local UPLINK = "waiste_uplink"
local myId = os.getComputerID()

local net = require("net")
local lanNames, wireless = net.modems()
local wanName = wireless[1]
local wan = wanName and peripheral.wrap(wanName)
if not wan then
  error("no ender modem: the wireless router (WLESS) is the computer that holds the router's ender modem. if this computer is the router, run 'waiste code' and pick ROUTR. " .. "an ender modem must sit directly on a side of this computer, not on a cable or a wired modem block. this computer sees: " .. net.describePeripherals(), 0)
end
if #lanNames == 0 then
  error("no wired modem: the wireless router needs a cable to its router. this computer sees: " .. net.describePeripherals(), 0)
end

rednet.close(wanName)
wan.closeAll()
wan.open(REPEAT)
for _, name in ipairs(lanNames) do
  if not rednet.isOpen(name) then rednet.open(name) end
end
rednet.host(UPLINK, "uplink-" .. myId)

local routerId = config.get("waiste.uplink.router")
local stats = { toRouter = 0, toInternet = 0 }
local seen, seenOrder = {}, {}
local lastEvent = "waiting for a router"

local function draw()
  local w = term.getSize()
  term.setBackgroundColour(colours.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setBackgroundColour(colours.lightBlue)
  term.setTextColour(colours.black)
  term.clearLine()
  term.write((" WIRELESS ROUTER #%d %s"):format(myId, os.getComputerLabel() or ""):sub(1, w))
  term.setBackgroundColour(colours.black)
  local lines = {
    { "ender modem   " .. wanName, colours.white },
    { "router        " .. (routerId and ("#" .. routerId) or "none yet, needs a ROUTR"), routerId and colours.lime or colours.orange },
    { ("to router     %d frames"):format(stats.toRouter), colours.white },
    { ("to internet   %d frames"):format(stats.toInternet), colours.white },
    { "", colours.white },
    { clock.date("%H:%M:%S") .. " " .. lastEvent, colours.lightGrey },
  }
  if waiste and waiste.duplicate then lines[#lines + 1] = { waiste.duplicate, colours.red } end
  local y = 3
  for _, l in ipairs(lines) do
    term.setTextColour(l[2])
    local text = l[1]
    repeat                                   -- long lines wrap
      term.setCursorPos(2, y)
      term.write(text:sub(1, w - 2))
      text, y = text:sub(w - 1), y + 1
    until text == ""
  end
  if waiste then
    waiste.info.summary = routerId and ("for router #%d, %d in, %d out"):format(routerId, stats.toRouter, stats.toInternet) or "no router"
  end
end

local function remember(id)
  if seen[id] then return false end
  seen[id] = true
  seenOrder[#seenOrder + 1] = id
  if #seenOrder > 500 then seen[table.remove(seenOrder, 1)] = nil end
  return true
end

draw()
local tick = os.startTimer(1)
while true do
  local event, a, b, c, d = os.pullEvent()
  if event == "modem_message" and a == wanName and b == REPEAT then
    local frame = d
    if routerId and type(frame) == "table" and frame.nMessageID and remember(frame.nMessageID)
      and (frame.nRecipient == routerId or frame.nRecipient == BROADCAST) then
      rednet.send(routerId, { cmd = "frame", frame = frame, reply = c }, UPLINK)
      stats.toRouter = stats.toRouter + 1
    end
  elseif event == "rednet_message" and c == UPLINK and type(b) == "table" then
    if b.cmd == "claim" and routerId ~= a then
      -- the first router owns this wireless router. another one takes over only after
      -- "set waiste.uplink.router" is cleared here, so a stray router can't steal it
      if not routerId then
        routerId = a
        config.set("waiste.uplink.router", a)
        lastEvent = "now the ender modem of router #" .. a
      else
        lastEvent = ("router #%d asked, but this belongs to #%d"):format(a, routerId)
      end
      draw()
    elseif b.cmd == "transmit" and a == routerId and type(b.frame) == "table" then
      wan.transmit(b.channel, b.reply, b.frame)
      wan.transmit(REPEAT, b.reply, b.frame)
      remember(b.frame.nMessageID)
      stats.toInternet = stats.toInternet + 1
    end
  elseif event == "timer" and a == tick then
    draw()
    tick = os.startTimer(1)
  end
end
