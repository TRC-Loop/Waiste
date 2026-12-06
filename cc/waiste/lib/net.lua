-- rednet protocols and modem setup shared by all programs
local M = {
  STATUS = "waiste_status",   -- every computer broadcasts its status here
  CONTROL = "waiste_ctl",     -- update / reboot commands
  DB = "waistedb",            -- db requests, server hosts as "waistedb"
  DB_HOST = "waistedb",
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

-- what this computer sees, for error messages: "top: ender/wireless modem, back: wired modem"
function M.describePeripherals()
  local names = peripheral.getNames()
  table.sort(names)
  local parts = {}
  for _, name in ipairs(names) do
    local kind = peripheral.getType(name) or "?"
    if kind == "modem" then
      local m = peripheral.wrap(name)
      kind = (m.isWireless and m.isWireless()) and "ender/wireless modem" or "wired modem"
    end
    parts[#parts + 1] = name .. ": " .. kind
  end
  return #parts > 0 and table.concat(parts, ", ") or "nothing"
end

return M
