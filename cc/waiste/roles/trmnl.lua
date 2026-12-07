-- TRMNL: the network terminal. every waiste computer, its status and actions, the apps and a shell
local ui = require("ui")
local net = require("net")
local clock = require("clock")
local config = require("config")
local update = require("update")
local C = ui.C

local OFFLINE_AFTER = 3   -- status intervals without a broadcast

local computers = {}      -- id -> { packet, seen }
local latest              -- newest version on github

local function nameOf(p) return p.label or p.title or ("#" .. p.id) end

local function offline(entry)
  return clock.nowMs() - entry.seen > config.get("waiste.statusInterval") * OFFLINE_AFTER * 1000
end

local function stateOf(entry)
  local p = entry.packet
  if offline(entry) then return C.dim, "offline " .. clock.duration((clock.nowMs() - entry.seen) / 1000) end
  if p.state == "error" then return C.danger, "error" end
  if p.updateError then return C.warn, "update failed" end
  if latest and p.version and p.version ~= latest then return C.warn, "outdated" end
  return C.accent, p.summary or p.state or "ok"
end

local function sorted(code)
  local list = {}
  for _, entry in pairs(computers) do
    if not code or entry.packet.code == code then list[#list + 1] = entry end
  end
  table.sort(list, function(a, b)
    if a.packet.code ~= b.packet.code then return tostring(a.packet.code) < tostring(b.packet.code) end
    return a.packet.id < b.packet.id
  end)
  return list
end

local function onlineCount()
  local n, total = 0, 0
  for _, entry in pairs(computers) do
    total = total + 1
    if not offline(entry) then n = n + 1 end
  end
  return n, total
end

local function send(id, msg)
  if not rednet.isOpen() then return ui.setStatus("no modem attached", "err") end
  msg.target = id
  if id then rednet.send(id, msg, net.CONTROL) else rednet.broadcast(msg, net.CONTROL) end
end

-- runs another app (a role file) inside TRMNL and comes back when it quits
local function launch(file, ...)
  local env = setmetatable({}, { __index = _ENV })
  local fn, err = loadfile("/waiste/roles/" .. file, nil, env)
  if not fn then return ui.setStatus(err, "err") end
  local appName, notice = ui.appName, ui.notice
  local ok, runErr = pcall(fn, ...)
  ui.appName, ui.notice = appName, notice
  if waiste then waiste.info.summary = "terminal" end
  if not ok and runErr ~= "Terminated" then ui.setStatus(tostring(runErr), "err") end
end

local screens = {}

-- pictures on a frame

local function fetchPictures()
  local body, err = update.fetchFile(update.fetchManifest() or update.localManifest(), "images/index.json")
  if not body then return nil, err end
  local index = textutils.unserializeJSON(body)
  if type(index) ~= "table" then return nil, "picture list is broken" end
  return index
end

local function pickPicture(entry)
  local index = ui.must(fetchPictures())
  local options = {}
  for _, pic in ipairs(index) do options[#options + 1] = { label = pic.name, value = pic.name } end
  if #options == 0 then return ui.setStatus("no pictures, upload to images/ in the repo", "err") end
  ui.choose("Picture for " .. nameOf(entry.packet), options, function(name)
    send(entry.packet.id, { cmd = "showImage", name = name })
    ui.setStatus("sent " .. name .. ", shows in a few seconds", "ok")
  end)
end

-- one computer

function screens.computer(id)
  local screen = {}

  function screen.title()
    local entry = computers[id]
    return entry and nameOf(entry.packet) or ("#" .. id)
  end

  function screen:lines()
    local entry = computers[id]
    if not entry then return { { text = "gone", fg = C.dim } } end
    local p = entry.packet
    local colour, state = stateOf(entry)
    local w = term.getSize()
    local lines = {
      { text = state, fg = colour },
      { text = ("%s  %s"):format(p.code or "?", p.title or ""), fg = C.dim },
      { text = ("#%d  up %s"):format(p.id, clock.duration(p.uptime or 0)) },
      { text = "address " .. (p.address or (p.info and p.info.address) or "none yet") .. (p.info and p.info.public and ("  internet " .. p.info.public) or "") },
      { text = "hardware " .. (p.hardware or "plain CC") },
      { text = ("version %s%s"):format(p.version or "?", latest and p.version ~= latest and " (old)" or ""), fg = latest and p.version ~= latest and C.warn or nil },
      { text = ("disk %dkB free"):format(math.floor((p.free or 0) / 1024)) },
    }
    if p.error then
      for _, part in ipairs(ui.wrap("error: " .. p.error, w - 3)) do lines[#lines + 1] = { text = part, fg = C.danger } end
    end
    if p.updateError then
      for _, part in ipairs(ui.wrap("update: " .. p.updateError, w - 3)) do lines[#lines + 1] = { text = part, fg = C.warn } end
    end
    if type(p.info) == "table" then
      local keys_ = {}
      for k, v in pairs(p.info) do
        if k ~= "summary" and type(v) ~= "table" then keys_[#keys_ + 1] = k end
      end
      table.sort(keys_)
      if #keys_ > 0 then lines[#lines + 1] = { text = "" } end
      for _, k in ipairs(keys_) do lines[#lines + 1] = { text = k, right = tostring(p.info[k]), fg = C.dim } end
    end
    return lines
  end

  function screen:buttons()
    local entry = computers[id]
    local buttons = { { label = "Back", key = keys.b, action = function() ui.pop(1, true) end } }
    if not entry then return buttons end
    local code = entry.packet.code
    if code == "SIREN" then
      buttons[#buttons + 1] = { label = "Siren on", key = keys.o, danger = true, action = function()
        send(id, { cmd = "siren", mode = "on" }) ui.setStatus("siren on", "ok") end }
      buttons[#buttons + 1] = { label = "Siren off", key = keys.f, action = function()
        send(id, { cmd = "siren", mode = "off" }) ui.setStatus("siren off", "ok") end }
      buttons[#buttons + 1] = { label = "Siren auto (redstone)", key = keys.a, action = function()
        send(id, { cmd = "siren", mode = "auto" }) ui.setStatus("siren follows redstone", "ok") end }
    elseif code == "BEEPS" then
      buttons[#buttons + 1] = { label = "Beep", key = keys.p, action = function()
        send(id, { cmd = "beep" }) ui.setStatus("beep", "ok") end }
    elseif code == "IMAGE" then
      buttons[#buttons + 1] = { label = "Picture", key = keys.p, action = function() pickPicture(entry) end }
    elseif code == "DBSRV" then
      buttons[#buttons + 1] = { label = "Browse", key = keys.o, action = function() launch("dbapp.lua") end }
    end
    buttons[#buttons + 1] = { label = "Update", key = keys.u, action = function()
      send(id, { cmd = "update" }) ui.setStatus("asked to update", "ok") end }
    buttons[#buttons + 1] = { label = "Rename", key = keys.n, action = function()
      local name = ui.ask("new name:", entry.packet.label)
      if name then send(id, { cmd = "label", label = name }) ui.setStatus("renamed, shows after the next status", "ok") end
    end }
    buttons[#buttons + 1] = { label = "Reboot", key = keys.r, danger = true, action = function()
      ui.confirm("Reboot " .. nameOf(entry.packet) .. "?", "The program restarts, nothing is lost.", "Reboot", function()
        send(id, { cmd = "reboot" }) ui.setStatus("rebooting", "ok") end)
    end }
    return buttons
  end
  return screen
end

-- every computer

function screens.network(code, title)
  local screen = { title = function()
    local n, total = onlineCount()
    return title or ("Network %d/%d online"):format(n, total)
  end }

  function screen:lines()
    local lines = {}
    for _, entry in ipairs(sorted(code)) do
      local colour, state = stateOf(entry)
      lines[#lines + 1] = {
        text = "\7 " .. nameOf(entry.packet),
        right = code and state or entry.packet.code,
        fg = offline(entry) and C.dim or nil,
        bullet = colour,
        action = function() ui.push(screens.computer(entry.packet.id)) end,
      }
    end
    if #lines == 0 then
      lines[1] = { text = "waiting for status broadcasts", fg = C.dim }
      lines[2] = { text = "(every 10 seconds)", fg = C.dim }
    end
    return lines
  end

  function screen:buttons()
    return {
      { label = "Back", key = keys.b, action = function() ui.pop(1, true) end },
      { label = "Update all", key = keys.u, action = function()
        send(nil, { cmd = "update" }) ui.setStatus("asked every computer to update", "ok") end },
      { label = "Reboot all", key = keys.r, danger = true, action = function()
        ui.confirm("Reboot every computer?", "All programs restart, this one too.", "Reboot", function()
          send(nil, { cmd = "reboot" })
          sleep(0.5)
          os.reboot()
        end)
      end },
    }
  end
  return screen
end

-- this computer

function screens.settings()
  local screen = { title = "This computer" }
  local editable = {
    { "waiste.user", "your name" },
    { "waiste.utcOffset", "UTC offset (hours)" },
    { "waiste.autoUpdate", "auto update" },
  }

  function screen:lines()
    local lines = {
      { text = ("#%d %s"):format(os.getComputerID(), os.getComputerLabel() or ""), fg = C.dim },
      { text = "" },
    }
    for _, item in ipairs(editable) do
      local value = config.get(item[1])
      lines[#lines + 1] = {
        text = item[2],
        right = value == nil and "-" or tostring(value),
        action = function()
          local def = config.DEFS[item[1]]
          if def.type == "boolean" then
            config.set(item[1], not value)
          else
            local text = ui.ask(item[2] .. ":", value ~= nil and tostring(value) or nil)
            if def.type == "number" then
              local n = tonumber(text)
              if text and not n then return ui.setStatus("not a number", "err") end
              config.set(item[1], n)
            else
              config.set(item[1], text)
            end
          end
          ui.setStatus("saved", "ok")
        end,
      }
    end
    lines[#lines + 1] = { text = "rename this computer", action = function()
      local name = ui.ask("name:", os.getComputerLabel())
      if name then os.setComputerLabel(name) ui.setStatus("renamed", "ok") end
    end }
    lines[#lines + 1] = { text = "check for updates now", action = function()
      local changed, err = update.sync(config.get("waiste.role"))
      if changed == nil then return ui.setStatus(err, "err") end
      if changed == 0 then return ui.setStatus("up to date", "ok") end
      os.reboot()
    end }
    return lines
  end

  function screen:buttons()
    return { { label = "Back", key = keys.b, action = function() ui.pop(1, true) end } }
  end
  return screen
end

-- home

function screens.home()
  local screen = { title = function()
    local n, total = onlineCount()
    return ("%s  %d/%d online"):format(clock.date("%H:%M"), n, total)
  end }

  local function frames()
    local list = sorted("IMAGE")
    if #list == 0 then return ui.setStatus("no picture frame online", "err") end
    if #list == 1 then return pickPicture(list[1]) end
    ui.push(screens.network("IMAGE", "Picture frames"))
  end

  function screen:lines()
    local function count(code)
      local n = 0
      for _, entry in pairs(computers) do
        if entry.packet.code == code and not offline(entry) then n = n + 1 end
      end
      return n
    end
    local n, total = onlineCount()
    return {
      { text = "Network", right = n .. "/" .. total, action = function() ui.push(screens.network()) end },
      { text = "Database", right = count("DBSRV") > 0 and "online" or "offline", action = function() launch("dbapp.lua") end },
      { text = "Companies", action = function() launch("dbapp.lua", "waiste", "companies", "name!,owner,industry,location,contact,notes") end },
      { text = "Browser", right = "websites", action = function() ui.suspend(function() require("browser").run("home") end) end },
      { text = "Pictures", right = tostring(count("IMAGE")), action = frames },
      { text = "Sirens", right = tostring(count("SIREN")), action = function() ui.push(screens.network("SIREN", "Sirens")) end },
      { text = "Shell", right = "exit returns", action = function()
        ui.suspend(function()
          print("CraftOS shell, type exit to go back to TRMNL")
          shell.run("shell")
        end)
      end },
      { text = "This computer", action = function() ui.push(screens.settings()) end },
    }
  end

  function screen:buttons()
    return {
      { label = "Update all", key = keys.u, action = function()
        send(nil, { cmd = "update" }) ui.setStatus("asked every computer to update", "ok") end },
    }
  end
  return screen
end

-- background: status broadcasts and the newest version

local function listen()
  while true do
    local _, p = rednet.receive(net.STATUS)
    if type(p) == "table" and type(p.id) == "number" then
      computers[p.id] = { packet = p, seen = clock.nowMs() }
    end
  end
end

local function versionLoop()
  while true do
    local manifest = update.fetchManifest()
    if manifest then latest = manifest.version end
    sleep(300)
  end
end

-- redraws once a second so states and the clock stay current
local function tick()
  while true do
    sleep(1)
    os.queueEvent("trmnl_tick")
  end
end

if not rednet.isOpen() then error("no modem attached", 0) end
ui.appName = "TRMNL"
ui.notice = function()
  if waiste and waiste.updateReady then return "update ready, reboot to install" end
end
if waiste then waiste.info.summary = "terminal" end
parallel.waitForAny(function() ui.run(screens.home()) end, listen, versionLoop, tick)
