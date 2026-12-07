-- rednet protocols and modem setup shared by all programs
local M = {
  STATUS = "waiste_status",   -- every computer broadcasts its status here
  CONTROL = "waiste_ctl",     -- update / reboot commands
  DB = "waistedb",            -- db requests, server hosts as "waistedb"
  DB_HOST = "waistedb",
  DHCP = "waiste_dhcp",       -- central address server, hosts as "dhcp", routers relay it
  DNS = "waiste_dns",         -- central DNS server, hosts as "dns", routers relay it
  HTTP = "waiste_http",       -- web servers, host as their domain. routers forward and relay it
  MAIL = "waiste_mail",       -- mail servers, host as their domain. routers forward and relay it
  CHAT = "waiste_chat",       -- pocket chat, broadcast
  ROUTER = "waiste_router",   -- a router hosts this on its LAN, so computers can find it
}

-- opens every attached modem, returns true if rednet is usable.
-- routers open only their wired (LAN) modems, the ender modem is handled by the router itself
function M.open()
  local role = settings.get("waiste.role")
  local router = role == "ROUTR" or role == "WLESS"
  peripheral.find("modem", function(name, modem)
    if router and modem.isWireless() then return false end
    if not rednet.isOpen(name) then rednet.open(name) end
    return true
  end)
  return rednet.isOpen()
end

-- the modems attached to this computer: wired (LAN) and wireless/ender, sorted by name
function M.modems()
  local wired, wireless = {}, {}
  local names = peripheral.getNames()
  table.sort(names)
  for _, name in ipairs(names) do
    if peripheral.getType(name) == "modem" then
      local m = peripheral.wrap(name)
      if m.isWireless and m.isWireless() then wireless[#wireless + 1] = name else wired[#wired + 1] = name end
    end
  end
  return wired, wireless
end

-- what this computer sees, for error messages: its sides, then what's on the cables summed up
-- "#12 sees: back: wired modem, top: computer, on the cables: 6 computers, 1 monitor"
function M.describePeripherals()
  local names = peripheral.getNames()
  table.sort(names)
  local sides, remote, order = {}, {}, {}
  local SIDES = { top = true, bottom = true, left = true, right = true, front = true, back = true }
  for _, name in ipairs(names) do
    local kind = peripheral.getType(name) or "?"
    if kind == "modem" then
      local m = peripheral.wrap(name)
      kind = (m.isWireless and m.isWireless()) and "ender/wireless modem" or "wired modem"
    end
    if SIDES[name] then
      sides[#sides + 1] = name .. ": " .. kind
    else
      if not remote[kind] then remote[kind] = 0 order[#order + 1] = kind end
      remote[kind] = remote[kind] + 1
    end
  end
  local text = ("#%d sees: %s"):format(os.getComputerID(), #sides > 0 and table.concat(sides, ", ") or "nothing on its sides")
  if #order > 0 then
    local parts = {}
    for _, kind in ipairs(order) do parts[#parts + 1] = ("%d %s%s"):format(remote[kind], kind, remote[kind] == 1 and "" or "s") end
    text = text .. ", on the cables: " .. table.concat(parts, ", ")
  end
  return text
end

return M
