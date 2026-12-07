-- notification centre (tap the time) and control centre (tap the right of the status bar)
local pui = require("pui")

local C = pui.C
local M = {}

function M.notifications(sys)
  local enter = "push"
  while true do
    local notes = sys.notifications()
    local rows = {}
    for i = #notes, 1, -1 do
      local n = notes[i]
      rows[#rows + 1] = { id = i, label = n.title, detail = sys.ago(n.at) }
      if n.text ~= "" then rows[#rows + 1] = { id = i, label = n.text, dim = true } end
    end
    local choice = pui.list({
      title = "Notifications", back = true, backLabel = "Home", action = #notes > 0 and "Clear" or nil,
      enter = enter, empty = "no notifications",
      sections = { { rows = rows } },
      onEvent = function(event) if event == "pocket_notify" then return "refresh" end end,
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then sys.clearNotifications() return end
    local n = type(choice) == "number" and notes[choice]
    if n and n.app then
      sys.launch(n.app)
      return
    end
  end
end

-- a tile: label, state line, on (accent) or off
local function tile(buf, x, y, w, label, state, on, id)
  pui.button(buf, x, y, label, { w = w, h = 3, id = id, sub = state, selected = on and true or false })
end

function M.control(sys)
  local w, h = term.native().getSize()
  local enter = true
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Home", { style = "plain", id = "close", w = 6 })
    pui.centre(buf, 2, "Control Centre", C.text, C.bg)
    local tw = math.floor((w - 3) / 2)
    local x1, x2 = 2, 3 + tw
    local modem = rednet.isOpen()
    local around = #sys.onlineList()
    tile(buf, x1, 4, tw, "Modem", modem and sys.modemKind() or "off", modem, "modem")
    tile(buf, x2, 4, tw, "Silence", sys.get("dnd") and "on" or "off", sys.get("dnd"), "dnd")
    tile(buf, x1, 8, tw, "Location", sys.get("share") and "shared" or "private", sys.get("share"), "share")
    local dark = sys.get("theme", "dark") ~= "light"
    tile(buf, x2, 8, tw, "Theme", dark and "dark" or "light", false, "theme")
    tile(buf, x1, 12, tw, "Motion", pui.animations and "on" or "off", pui.animations, "motion")
    tile(buf, x2, 12, tw, "Sounds", sys.get("sounds", true) and "on" or "off", sys.get("sounds", true), "sounds")
    pui.button(buf, x1, 16, "Lock", { w = tw, id = "lock", style = "tinted" })
    pui.button(buf, x2, 16, "Settings", { w = tw, id = "settings", style = "tinted" })
    if h >= 19 then pui.centre(buf, h, around .. " computers around", C.dim, C.bg) end
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if event == "key" and (a == keys.tab or a == keys.backspace) then id = "close" end
    if id == "close" then return
    elseif id == "modem" then
      if modem then rednet.close() else
        for _, side in ipairs(peripheral.getNames()) do
          if peripheral.getType(side) == "modem" then pcall(rednet.open, side) end
        end
      end
    elseif id == "dnd" then sys.set("dnd", not sys.get("dnd") or nil)
    elseif id == "share" then sys.set("share", not sys.get("share") or nil)
    elseif id == "theme" then
      sys.set("theme", dark and "light" or "dark")
      sys.applyTheme()
    elseif id == "motion" then
      sys.set("animations", not pui.animations)
      sys.applyTheme()
    elseif id == "sounds" then sys.set("sounds", not sys.get("sounds", true))
    elseif id == "lock" then
      sys.module("lock").lock(sys)
      return
    elseif id == "settings" then
      sys.launch("settings")
      return
    end
  end
end

return M
