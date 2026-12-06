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

-- the monitor named in a setting, or the first one found. the error lists what the computer can see
function M.monitor(setting)
  local name = require("config").get(setting)
  local monitor
  if name then
    monitor = peripheral.wrap(name)
    if monitor and peripheral.getType(name) ~= "monitor" then monitor = nil end
  else
    monitor = peripheral.find("monitor")
  end
  if monitor then return monitor end
  local seen = peripheral.getNames()
  table.sort(seen)
  local found = #seen > 0 and table.concat(seen, ", ") or "nothing"
  if name then error(("monitor %s not found (set %s), this computer sees: %s"):format(name, setting, found), 0) end
  error("no monitor found, this computer sees: " .. found .. ". wired modems must be turned on (right click)", 0)
end

return M
