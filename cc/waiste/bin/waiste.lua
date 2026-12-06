-- waiste command line
--   waiste                 show code, version and update state
--   waiste update [all]    check for updates now, "all" asks every computer
--   waiste reboot all      reboot every computer
--   waiste code            pick a different code (reboots)
--   waiste monitor         pick a different monitor (reboots)
--   waiste url <link>      run the script behind a link instead (reboots)
--   waiste setup           run the setup again: code, name, monitor (reboots)
--   waiste refresh         download every file again, repairs a broken install (reboots)
--   waiste uninstall       remove waiste from this computer
package.path = "/waiste/lib/?.lua;" .. package.path
local config = require("config")
local update = require("update")
config.define()

local args = { ... }
local cmd, scope = args[1], args[2]

local function broadcast(command)
  local net = require("net")   -- loaded here so "waiste refresh" works even when net.lua is broken
  if not net.open() then error("no modem attached", 0) end
  rednet.broadcast({ cmd = command }, net.CONTROL)
  print("sent " .. command .. " to every computer")
end

if cmd == nil then
  local manifest = update.localManifest()
  local code = config.get("waiste.role")
  print(("code     %s"):format(code or "-"))
  local title = code == update.URL_CODE and config.get("waiste.url") or (manifest and code and manifest.roles[code] and manifest.roles[code].title)
  print(("program  %s"):format(title or "-"))
  print(("version  %s"):format(manifest and manifest.version or "-"))
  print(("id       #%d   address %s"):format(os.getComputerID(), config.get("waiste.address") or "-"))
  print(("updates  %s from %s/%s"):format(config.get("waiste.autoUpdate") and "auto" or "off", config.get("waiste.repo"), config.get("waiste.ref")))
elseif cmd == "update" then
  if scope == "all" then broadcast("update") end
  local changed, result = update.sync(config.get("waiste.role"))
  if changed == nil then error(result, 0) end
  print(changed == 0 and "up to date" or ("installed " .. changed .. " changes, rebooting"))
  if changed > 0 then sleep(1) os.reboot() end
elseif cmd == "reboot" and scope == "all" then
  broadcast("reboot")
  sleep(0.5)
  os.reboot()
elseif cmd == "code" then
  config.set("waiste.role", nil)
  os.reboot()
elseif cmd == "monitor" then
  local manifest = update.localManifest()
  local code = config.get("waiste.role")
  local role = manifest and code and manifest.roles[code]
  if not role or not role.monitor then error("this program does not use a monitor", 0) end
  config.set(role.monitor, nil)
  os.reboot()
elseif cmd == "url" and scope then
  local url = update.normalizeUrl(scope)
  local _, err = update.fetchUrl(url)
  if err then error(err, 0) end
  config.set("waiste.url", url)
  config.set("waiste.role", update.URL_CODE)
  print("runs " .. url .. " after the reboot")
  sleep(1)
  os.reboot()
elseif cmd == "setup" then
  config.set("waiste.role", nil)
  config.set("waiste.user", nil)
  for name in pairs(config.DEFS) do
    if name:match("%.monitor$") then config.set(name, nil) end
  end
  print("setup starts after the reboot")
  sleep(1)
  os.reboot()
elseif cmd == "refresh" then
  if fs.exists(update.STATE) then fs.delete(update.STATE) end
  local changed, result = update.sync(config.get("waiste.role"))
  if changed == nil then error(result, 0) end
  print(("downloaded %d files, rebooting"):format(changed))
  sleep(1)
  os.reboot()
elseif cmd == "uninstall" then
  write("remove waiste from this computer? data in /data stays. (y/n) ")
  if read() ~= "y" then return end
  fs.delete("/waiste")
  fs.delete("/startup.lua")
  for name in pairs(config.DEFS) do settings.unset(name) end
  settings.save()
  print("removed")
else
  print("usage: waiste [update [all] | reboot all | code | monitor | url <link> | setup | refresh | uninstall]")
end
