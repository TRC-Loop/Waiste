-- Settings: profile, look (theme, colour, wallpaper, widgets, motion), notifications, PIN, modem,
-- mail, chat key, apps, setup again, reset, about
local config = require("config")
local infra = require("infra")
local pui = require("pui")
local update = require("update")

local M = {}

local WALLPAPERS = { { "plain", "Plain" }, { "glow", "Horizon" }, { "dots", "Dots" } }

local function wallpaper(sys)
  local rows = {}
  for _, wp in ipairs(WALLPAPERS) do
    rows[#rows + 1] = { id = wp[1], label = wp[2], detail = sys.get("wallpaper", "plain") == wp[1] and "\7" or "" }
  end
  local paintings = {}
  if fs.isDir("/appdata/paint") then
    for _, f in ipairs(fs.list("/appdata/paint")) do
      if f:match("%.nfp$") then
        local id = "paint:/appdata/paint/" .. f
        paintings[#paintings + 1] = { id = id, label = f:gsub("%.nfp$", ""), detail = sys.get("wallpaper") == id and "\7" or "" }
      end
    end
  end
  local choice = pui.list({ title = "Wallpaper", back = true, backLabel = "Look", enter = "push",
    sections = { { rows = rows }, { title = "your paintings", rows = paintings, footer = "draw one in Paint (Store) and save it" } } })
  if choice ~= "back" then sys.set("wallpaper", choice) end
end

local function look(sys)
  local enter = "push"
  while true do
    local choice = pui.list({
      title = "Look", back = true, backLabel = "Settings", enter = enter,
      sections = {
        { rows = {
          { id = "theme", label = "Theme and colour", detail = (pui.THEMES[sys.get("theme", "dark")] or {}).name, chevron = true },
          { id = "wallpaper", label = "Wallpaper", detail = (sys.get("wallpaper", "plain"):match("^paint:") and "painting") or sys.get("wallpaper", "plain"), chevron = true },
        } },
        { rows = {
          { id = "widgets", label = "Clock widget", toggle = sys.get("widgets", true) ~= false },
          { id = "motion", label = "Animations", toggle = pui.animations },
        }, footer = "animations: apps zoom open, screens slide, the lock screen fades" },
      },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "theme" then sys.module("setup").look(sys)
    elseif choice == "wallpaper" then wallpaper(sys)
    elseif choice == "widgets" then sys.set("widgets", sys.get("widgets", true) == false)
    elseif choice == "motion" then sys.set("animations", not pui.animations) sys.applyTheme() end
  end
end

local function pin(sys)
  if sys.get("pin") then
    local current = pui.keypad({ title = "Current PIN" })
    if not current then return end
    if not sys.pinMatches(current) then return pui.alert("PIN", "wrong PIN", { "OK" }) end
    local what = pui.alert("PIN", nil, { "Change PIN", "Turn off", "Cancel" })
    if what == 1 then sys.module("setup").newPin(sys)
    elseif what == 2 then sys.setPin(nil) pui.toast("PIN off") end
  else
    if sys.module("setup").newPin(sys) then pui.toast("PIN on") end
  end
end

local function about(sys)
  local manifest = update.localManifest() or {}
  pui.list({ title = "About", back = true, backLabel = "Settings", enter = "push", sections = {
    { rows = {
      { id = "-", label = "Name", detail = sys.name() },
      { id = "-", label = "Computer", detail = "#" .. sys.myId },
      { id = "-", label = "Device", detail = sys.device or (pui.colourful and "advanced pocket" or "pocket") },
      { id = "-", label = "Version", detail = tostring(manifest.version or "?") },
      { id = "-", label = "Modem", detail = sys.modemKind() .. (rednet.isOpen() and "" or " (off)") },
      { id = "-", label = "Around", detail = #sys.onlineList() .. " computers" },
      { id = "-", label = "Free space", detail = math.floor(fs.getFreeSpace("/") / 1024) .. " KB" },
    } },
    { title = "hardware", rows = { { id = "-", label = infra.hardware() or "plain CC", dim = true } } },
    { rows = { { id = "-", label = "Waiste pocket OS 2, by TRC-Loop", dim = true } } },
  } })
end

function M.open(sys)
  local enter = "push"
  while true do
    local key = sys.crypto and sys.fingerprint(sys.myKey())
    local choice = pui.list({
      title = "Settings", back = true, backLabel = "Home", enter = enter,
      sections = {
        { rows = { { id = "name", label = sys.name(), detail = "#" .. sys.myId, icon = sys.name():sub(1, 1):upper(), iconColour = colours[pui.accentName], chevron = true } } },
        { rows = {
          { id = "look", label = "Look", icon = "*", iconColour = colours.blue, chevron = true },
          { id = "dnd", label = "Silence banners", icon = "z", iconColour = colours.purple, toggle = sys.get("dnd") == true },
          { id = "sounds", label = "Sounds", icon = "~", iconColour = colours.red, toggle = sys.get("sounds", true) ~= false },
          { id = "pin", label = "PIN", icon = "#", iconColour = colours.green, detail = sys.get("pin") and "on" or "off", chevron = true },
        } },
        { rows = {
          { id = "modem", label = "Modem", icon = ")", iconColour = colours.cyan, detail = sys.handScreen and "built in" or sys.modemKind(), chevron = true },
          { id = "mail", label = "Mail", icon = "@", iconColour = colours.blue, detail = sys.get("mail") or "off", chevron = true },
          { id = "key", label = "Key", icon = "k", iconColour = colours.orange, detail = key or "no crypto module", chevron = true },
        } },
        { rows = {
          { id = "store", label = "Apps", icon = "A", iconColour = colours.blue, chevron = true },
          { id = "about", label = "About", icon = "i", iconColour = colours.lightBlue, chevron = true },
          { id = "wizard", label = "Setup again", chevron = true },
          { id = "code", label = "Use for another program", chevron = true },
        } },
        { rows = { { id = "reset", label = "Reset pocket", centre = true, colour = colours.red } },
          footer = "reset deletes your chats, contacts, mail sign in, apps and settings" },
      },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "name" then
      local name = pui.prompt("Name", "your name", sys.name())
      if name and name:match("%S") then config.set("waiste.user", name:sub(1, 16)) end
    elseif choice == "look" then look(sys)
    elseif choice == "dnd" then sys.set("dnd", not sys.get("dnd") or nil)
    elseif choice == "sounds" then sys.set("sounds", sys.get("sounds", true) == false)
    elseif choice == "pin" then pin(sys)
    elseif choice == "modem" then
      if sys.handScreen then pui.alert("Modem", "the " .. sys.device .. " has a built-in ender modem", { "OK" })
      else sys.module("setup").modem(sys) end
    elseif choice == "mail" then
      if sys.get("mail") then
        if pui.alert("Mail", "signed in as " .. sys.get("mail"), { "Sign out", "Close" }) == 1 then sys.set("mail", nil) end
      else
        sys.launch("mail")
      end
    elseif choice == "key" then
      if sys.crypto then
        pui.alert("Signing key", ("%s\n\nyour messages and mail are signed with it. others remember it the first time they see your name. take the crypto module out and the key goes with it."):format(key or "?"), { "OK" })
      else
        pui.alert("Signing key", "put a crypto module (CC: Infrastructure) in this pocket to sign your messages and get encrypted direct messages. without one, anyone can use your name.", { "OK" })
      end
    elseif choice == "store" then sys.launch("store")
    elseif choice == "about" then about(sys)
    elseif choice == "wizard" then sys.module("setup").wizard(sys)
    elseif choice == "code" then
      if pui.alert("Another program?", "pick another program from the setup list and restart", { "Restart", "Cancel" }) == 1 then
        config.set("waiste.role", nil)
        os.reboot()
      end
    elseif choice == "reset" then
      if pui.alert("Reset pocket?", "deletes your chats, contacts, apps and settings, then runs the setup", { "Wipe", "Cancel" }) == 1 then
        config.set("waiste.pocket.os", nil)
        os.reboot()
      end
    end
  end
end

return M
