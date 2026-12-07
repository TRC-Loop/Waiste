-- requests to a server by its domain (web servers, mail servers): DNS turns the domain into the
-- router of the server's base, and the request goes there.
--   pocket with an ender or wireless modem: straight to that router over the internet
--   computer on a LAN: a server in its own base directly on the cable, any other through its router
local net = require("net")
local rpc = require("rpc")

local M = {}

-- a modem straight to the internet: rednet open on an ender / wireless modem
function M.onInternet()
  local _, wireless = net.modems()
  for _, name in ipairs(wireless) do
    if rednet.isOpen(name) then return true end
  end
  return false
end

local function myBase()
  local _, n = rpc.parseAddress(settings.get("waiste.address"))
  return n
end

-- host: a domain, or "#12" for a computer id. returns data, or nil and an error
function M.call(protocol, host, op, fields, timeout)
  if not rednet.isOpen() then return nil, "no modem" end
  timeout = timeout or 8
  local target, address = tonumber(host:match("^#(%d+)$")), nil
  if not target then
    local r, err = rpc.call(net.DNS, "dns", "resolve", { name = host }, 6)
    if not r then return nil, "DNS: " .. tostring(err) end
    target, address = r.id, r.address
    if not target then return nil, host .. " points to " .. tostring(r.address) .. ", nobody has that address" end
  end
  local request = {}
  for k, v in pairs(fields or {}) do request[k] = v end
  request.host, request.from = host, os.getComputerID()
  if M.onInternet() then return rpc.callId(target, protocol, op, request, timeout) end
  local a, n, _, d = rpc.parseAddress(address)
  local base = myBase()
  local here = base and n == base and (a == 10 or (a == 100 and d == 1))
  if here or not address then
    -- in this base: the server is on our cable, found by its domain
    local server = (a == 10 and d ~= 1) and target or rednet.lookup(protocol, host)
    if not server then return nil, "no server for " .. host .. " on this network" end
    return rpc.callId(server, protocol, op, request, timeout)
  end
  local router = rednet.lookup(net.ROUTER)
  if not router then return nil, "no router on this network, the internet is out of reach" end
  request.to = target
  return rpc.callId(router, protocol, op, request, timeout + 4)
end

return M
