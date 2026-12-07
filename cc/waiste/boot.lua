-- waiste runtime: runs the program picked by the 5 letter code, keeps it updated,
-- restarts it when it crashes and broadcasts its status for the status board
package.path = "/waiste/lib/?.lua;" .. package.path

local config = require("config")
local update = require("update")
local net = require("net")
local infra = require("infra")
local clock = require("clock")
local picker = require("picker")

config.define()

local RESTART_DELAY = 5
local UPDATE_JITTER = 5

local code, role, manifest
local started = clock.nowMs()
local bootToken = math.random(1, 2147483647)   -- tells this computer apart from a copy with the same id

-- what the running program sees as the global `waiste`
local api = {
  info = {},            -- shown on the status board, `summary` is the one line text
  state = "starting",   -- ok, error, idle
  updateReady = false,  -- interactive programs restart themselves when this turns true
}

function api.log(text)
  if role and (role.interactive or role.quiet) then return end
  print(("%s %s"):format(clock.date("%H:%M:%S"), text))
end

-- first start

local function clear()
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
end

local function askCode(roles)
  local codes = {}
  for c in pairs(roles) do codes[#codes + 1] = c end
  table.sort(codes)
  local items = {}
  for _, c in ipairs(codes) do items[#items + 1] = { label = c, detail = roles[c].title, value = c } end
  items[#items + 1] = { label = update.URL_CODE, detail = "run a script from a link", value = update.URL_CODE }
  local code = picker.choose({
    title = "WAISTE setup",
    subtitle = "what should this computer run?",
    items = items,
    hint = "click, or type the code and press enter",
  })
  clear()
  return code
end

local function askUser()
  write("your name (for the db history): ")
  local name = read() or ""
  if name ~= "" then config.set("waiste.user", name) end
end

-- asks for a link until the script behind it downloads and compiles
local function askUrl()
  print("Link to a lua script (pastebin and github")
  print("page links work too):")
  while true do
    write("> ")
    local url = update.normalizeUrl(read())
    print("downloading " .. url)
    local body, err = update.fetchUrl(url)
    if body then
      config.set("waiste.url", url)
      return
    end
    printError(err)
  end
end

local function setup()
  local fresh, err = update.fetchManifest()
  local list = fresh or update.localManifest()
  if not list then error("can not reach github: " .. tostring(err), 0) end
  code = askCode(list.roles)
  if code == update.URL_CODE then
    askUrl()
    config.set("waiste.role", code)
    if not os.getComputerLabel() then os.setComputerLabel("custom-" .. os.getComputerID()) end
    return
  end
  config.set("waiste.role", code)
  -- the pocket OS asks in its own welcome wizard
  if list.roles[code].interactive and not list.roles[code].wizard and not config.get("waiste.user") then askUser() end
  if not os.getComputerLabel() then os.setComputerLabel(("%s-%d"):format(list.roles[code].name, os.getComputerID())) end
end

-- updates

-- waiste files from github, plus the script behind the link for the code URL
local function syncAll()
  local changed, result = update.sync(code)
  if changed == nil or code ~= update.URL_CODE then return changed, result end
  local custom, err = update.syncUrl(config.get("waiste.url"))
  if custom == nil then return nil, "script link: " .. tostring(err) end
  return changed + custom, result
end

local syncing = false

-- installs/removes store apps now (after waiste.apps changed). returns changed files or nil, err
function api.installApps()
  while syncing do sleep(0.5) end
  syncing = true
  local ok, changed, result = pcall(update.sync, code)
  syncing = false
  if not ok then return nil, changed end
  if changed ~= nil then manifest = result end
  return changed, (changed == nil) and result or nil
end

local function checkUpdate()
  if syncing then return end   -- "update all" during the timed check: one at a time
  syncing = true
  local ok, changed, result = pcall(syncAll)
  syncing = false
  if not ok then changed, result = nil, changed end   -- a crash in an update never stops the computer
  if changed == nil then
    api.updateError = result
    api.log("update failed: " .. tostring(result))
    return
  end
  api.updateError = nil
  manifest = result
  if changed > 0 then
    if role.interactive then
      api.updateReady = true
    else
      api.log("update installed, rebooting")
      sleep(1)
      os.reboot()
    end
  end
end

local function updateLoop()
  while true do
    sleep(config.get("waiste.updateInterval"))
    if config.get("waiste.autoUpdate") then checkUpdate() end
  end
end

-- remote control: waiste update all / waiste reboot all

local function controlLoop()
  if not rednet.isOpen() then os.pullEvent("waiste_never") end
  while true do
    local sender, msg = rednet.receive(net.CONTROL)
    if type(msg) == "table" and (msg.target == nil or msg.target == os.getComputerID() or msg.target == code) then
      if msg.cmd == "monitors" then
        -- a computer picking a monitor asks which ones are taken
        if api.info.monitor then
          rednet.send(sender, { cmd = "monitorsReply", monitor = api.info.monitor, label = os.getComputerLabel(), code = code }, net.CONTROL)
        end
      elseif msg.cmd == "update" then
        sleep(math.random() * UPDATE_JITTER)
        checkUpdate()
      elseif msg.cmd == "reboot" then
        os.reboot()
      elseif msg.cmd == "label" and type(msg.label) == "string" and msg.label ~= "" then
        os.setComputerLabel(msg.label:sub(1, 32))
      end
    end
  end
end

-- status broadcast

local function statusPacket()
  return {
    id = os.getComputerID(),
    label = os.getComputerLabel(),
    code = code,
    title = role.title,
    version = manifest and manifest.version,
    uptime = (clock.nowMs() - started) / 1000,
    state = api.state,
    error = api.error or api.duplicate,
    summary = api.info.summary,
    info = api.info,
    free = fs.getFreeSpace("/"),
    updateError = api.updateError,
    updateReady = api.updateReady,
    boot = bootToken,
    duplicate = api.duplicate,
    address = api.info.address,
    hardware = infra.hardware(),   -- CC: Infrastructure devices, nil without the mod
  }
end

-- asks the DHCP server for this computer's address. it's static: the same every time
local function addressLoop()
  if not rednet.isOpen() or code == "ROUTR" then os.pullEvent("waiste_never") end
  api.info.address = config.get("waiste.address")
  local rpc = require("rpc")
  sleep(3)
  while true do
    local data, err = rpc.call(net.DHCP, "dhcp", "lease", { computer = os.getComputerID(), label = os.getComputerLabel(), code = code })
    if data and data.address then
      if data.address ~= config.get("waiste.address") then
        config.set("waiste.address", data.address)
        api.log("address " .. data.address)
      end
      api.info.address = data.address
      api.addressError = nil
      sleep(600)
    else
      api.addressError = err
      sleep(60)
    end
  end
end

local DUPLICATE = "another computer has the same id #%d (copied with ctrl + pick block?). they share one disk and rednet mixes them up. replace one with a new computer"

-- CC: Infrastructure chunk loader on the cable: server programs keep their chunks loaded, so
-- DHCP, DNS and DB servers keep running with nobody around. interactive programs never touch it.
-- waiste.chunkLoader = false turns this off for one computer
local function chunkLoop()
  if role.interactive or config.get("waiste.chunkLoader") == false then os.pullEvent("waiste_never") end
  local said
  while true do
    local loader = peripheral.find("chunk_loader")
    if loader then
      local okActive, active = pcall(loader.isActive)
      if okActive and not active then
        local ok, done, reason = pcall(loader.setActive, true)
        local text = (ok and done) and "chunk loader on" or ("chunk loader refused: " .. tostring(ok and reason or done))
        if text ~= said then api.log(text) said = text end
      end
    end
    sleep(60)
  end
end

local function statusLoop()
  if not rednet.isOpen() then os.pullEvent("waiste_never") end
  local function send()
    while true do
      rednet.broadcast(statusPacket(), net.STATUS)
      sleep(config.get("waiste.statusInterval"))
    end
  end
  -- a computer never receives its own broadcast. a status from our own id is a copy of this computer
  local function listen()
    while true do
      local sender, p = rednet.receive(net.STATUS)
      if sender == os.getComputerID() and type(p) == "table" and p.boot ~= bootToken and not api.duplicate then
        api.duplicate = DUPLICATE:format(sender)
        api.log(api.duplicate)
      end
    end
  end
  parallel.waitForAny(send, listen)
end

-- the program itself

local function resetTerm()
  term.redirect(term.native())
  for i = 0, 15 do term.setPaletteColour(2 ^ i, term.nativePaletteColour(2 ^ i)) end
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
end

local function banner()
  resetTerm()
  term.setTextColour(colours.lime)
  print(("WAISTE %s (%s)"):format(role.title, code))
  term.setTextColour(colours.lightGrey)
  print(("#%d  version %s"):format(os.getComputerID(), manifest and manifest.version or "?"))
  term.setTextColour(colours.white)
end

local function supervisor()
  while true do
    if not role.interactive and not role.quiet then banner() end
    api.state, api.error = "ok", nil
    local env = setmetatable({ waiste = api }, { __index = _ENV })
    local fn, loadErr = loadfile("/" .. role.main, nil, env)
    local ok, err
    if fn then ok, err = pcall(fn, table.unpack(role.args or {})) else ok, err = false, loadErr end
    if api.updateReady then os.reboot() end
    if err == "Terminated" then error("Terminated", 0) end
    if ok and not role.interactive then
      api.state = "idle"
      os.pullEvent("waiste_never")
    elseif not ok then
      api.state, api.error = "error", tostring(err)
      resetTerm()
      printError(err)
      print(("restarting in %ds, ctrl+t for the shell"):format(RESTART_DELAY))
      sleep(RESTART_DELAY)
    end
  end
end

local function main()
  net.open()
  code = config.get("waiste.role")
  if not code then setup() end

  print("checking for updates...")
  local changed, result = syncAll()
  if changed == nil then
    printError("update failed: " .. tostring(result))
    sleep(2)
  elseif changed > 0 then
    print("installed " .. changed .. " changes, rebooting")
    sleep(1)
    os.reboot()
  end

  manifest = update.localManifest()
  role = manifest and manifest.roles[code]
  if code == update.URL_CODE then role = update.urlRole(config.get("waiste.url")) end
  if not role or not fs.exists("/" .. role.main) then
    error(("program for %s is not installed, check http and reboot"):format(code), 0)
  end
  parallel.waitForAny(supervisor, updateLoop, controlLoop, statusLoop, addressLoop, chunkLoop)
end

main()
