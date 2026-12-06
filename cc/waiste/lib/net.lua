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

return M
