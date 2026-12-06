-- request / answer over rednet, the same shape WaisteDB uses: { op, reqId, ... } -> { ok, data | err, reqId }.
-- the reqId is what lets routers forward requests through the internet and back.
--
--   local rpc = require("rpc")
--   local data, err = rpc.call(net.DHCP, "dhcp", "lease", { computer = os.getComputerID() })
--   rpc.serve(net.DNS, "dns", { resolve = function(msg, sender) return { address = "..." } end })
--
-- call() finds the server by its hostname. without one on this cable (a base behind a router), it
-- asks any computer hosting the protocol: that's the router, which relays to the central server.
local M = {}

local found = {}      -- protocol -> id
local counter = 0

local function find(protocol, host, fresh)
  if found[protocol] and not fresh then return found[protocol] end
  local id = rednet.lookup(protocol, host)
  if not id then id = rednet.lookup(protocol) end   -- a relay (router)
  found[protocol] = id
  return id
end

-- one request to a known computer. returns data, or nil and an error (and true if it timed out)
function M.callId(id, protocol, op, fields, timeout)
  if not rednet.isOpen() then return nil, "no modem" end
  counter = counter + 1
  local msg = {}
  for k, v in pairs(fields or {}) do msg[k] = v end
  msg.op = op
  msg.reqId = ("%d-%d-%d"):format(os.getComputerID(), os.epoch("utc") % 1000000, counter)
  rednet.send(id, msg, protocol)
  local timer = os.startTimer(timeout or 8)
  while true do
    local event, a, b, c = os.pullEvent()
    -- b.ok: an answer, not our own request (a server asking itself gets that too)
    if event == "rednet_message" and a == id and c == protocol and type(b) == "table" and b.reqId == msg.reqId and b.ok ~= nil then
      os.cancelTimer(timer)
      if b.ok then return b.data end
      return nil, b.err
    elseif event == "timer" and a == timer then
      return nil, "no answer from #" .. id, true
    end
  end
end

function M.call(protocol, host, op, fields, timeout)
  if not rednet.isOpen() then return nil, "no modem" end
  for attempt = 1, 2 do
    local id = find(protocol, host, attempt == 2)
    if not id then return nil, ("no %s server found"):format(host) end
    local data, err, timedOut = M.callId(id, protocol, op, fields, timeout)
    if not timedOut then return data, err end
  end
  found[protocol] = nil
  return nil, ("%s server did not answer"):format(host)
end

-- answers requests forever. handlers[op](msg, sender) returns data, or nil and an error text.
-- onRequest(sender, msg, ok, errOrNil) is called after each answer, e.g. for a log
function M.serve(protocol, host, handlers, onRequest)
  rednet.host(protocol, host)
  while true do
    local sender, msg = rednet.receive(protocol)
    if type(msg) == "table" and msg.reqId ~= nil and msg.ok == nil then
      local handler = handlers[msg.op]
      local ok, data, err
      if handler then
        ok, data, err = pcall(handler, msg, sender)
        if not ok then data, err = nil, tostring(data) end
      else
        err = "unknown op " .. tostring(msg.op)
      end
      local reply = { ok = data ~= nil, reqId = msg.reqId }
      if data ~= nil then reply.data = data else reply.err = err or "failed" end
      rednet.send(sender, reply, protocol)
      if onRequest then onRequest(sender, msg, reply.ok, reply.err) end
    end
  end
end

-- "10.7.0.12" -> 10, 7, 0, 12
function M.parseAddress(text)
  local a, b, c, d = tostring(text or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
  a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
  if not a or a > 255 or b > 255 or c > 255 or d > 255 then return nil end
  return a, b, c, d
end

return M
