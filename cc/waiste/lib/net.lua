-- rednet protocols and modem setup shared by all programs
local M = {
  STATUS = "waiste_status",   -- every computer broadcasts its status here
  CONTROL = "waiste_ctl",     -- update / reboot commands
  DB = "waistedb",            -- db requests, server hosts as "waistedb"
  DB_HOST = "waistedb",
}

-- opens every attached modem, returns true if rednet is usable
function M.open()
  peripheral.find("modem", function(name)
    if not rednet.isOpen(name) then rednet.open(name) end
    return true
  end)
  return rednet.isOpen()
end

return M
