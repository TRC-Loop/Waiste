-- lock screen: clock, date, the latest notifications. with a PIN: the PIN pad. ctrl+t is ignored
-- while it shows
local pui = require("pui")

local C = pui.C
local M = {}

local function face(sys, w, h, hint)
  local buf = pui.buffer(w, h)
  buf.setBackgroundColour(C.bg)
  buf.clear()
  pui.clearButtons()
  pui.statusBar(buf)
  pui.centre(buf, 3, sys.date("%A %d %B"), C.dim, C.bg)
  local now = sys.date("%H:%M")
  pui.bigText(buf, math.floor((w - pui.bigWidth(now)) / 2) + 1, 5, now, C.text)
  pui.centre(buf, 11, sys.name(), pui.accent(), C.bg)
  local notes = sys.notifications()
  local y = 13
  for i = #notes, math.max(1, #notes - 2), -1 do
    if y + 1 >= h - 2 then break end
    local n = notes[i]
    pui.fill(buf, 2, y, w - 2, 2, C.surface)
    pui.put(buf, 3, y, pui.fit(n.title, w - 9), C.text, C.surface)
    local ago = sys.ago(n.at)
    pui.put(buf, w - #ago - 1, y, ago, C.dim, C.surface)
    pui.put(buf, 3, y + 1, pui.fit(n.text, w - 4), C.dim, C.surface)
    y = y + 3
  end
  pui.button(buf, 3, h - 1, hint, { style = "plain", w = w - 4, id = "unlock" })
  return buf
end

function M.lock(sys)
  sys.locked = true
  local pullEvent = os.pullEvent
  os.pullEvent = os.pullEventRaw
  local ok, err = pcall(function()
    local w, h = term.native().getSize()
    pui.fade(true)
    local wrong, msg = 0, nil
    local hasPin = sys.get("pin") ~= nil
    while true do
      local buf = face(sys, w, h, hasPin and "Tap to enter PIN" or "Tap to unlock")
      buf.present()
      local event, a, b, c = os.pullEvent()
      local go = pui.hit(event, a, b, c) or event == "mouse_click"
        or (event == "key" and (a == keys.enter or a == keys.space)) or (event == "char" and a:match("%d"))
      if go then
        if not hasPin then break end
        -- the PIN pad stays until the PIN is right or Cancel
        local first = event == "char" and a or nil
        local unlocked = false
        while true do
          local pin = pui.keypad({ title = "Enter PIN", subtitle = sys.name(), error = msg, value = first })
          first = nil
          pui.last = nil
          if not pin then break end
          if sys.pinMatches(pin) then unlocked = true break end
          wrong = wrong + 1
          msg = "Wrong PIN"
          if wrong % 3 == 0 then
            local t = term.native()
            t.setBackgroundColour(C.bg)
            t.clear()
            pui.centre(t, math.floor(h / 2), "too many tries, wait 10s", pui.col(colours.red), C.bg)
            pui.forget()
            sleep(10)
          end
        end
        msg = nil
        if unlocked then break end
      end
    end
  end)
  os.pullEvent = pullEvent
  sys.locked = false
  pui.forget()
  if not ok then error(err, 0) end
end

function M.boot(sys)
  if sys.get("pin") then M.lock(sys) end
end

return M
