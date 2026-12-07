-- Photos: the pictures from the repo's images/ folder, in full colour on the pixel screen of an
-- Infra Pocket/Tablet. tap the left/right half of the picture for the previous/next one, or the
-- buttons on the text screen
local pui = require("pui")
local update = require("update")
local wimg = require("wimg")

local C = pui.C
local M = {}

function M.open(sys)
  local screen = sys.handScreen
  local w, h = term.native().getSize()
  local function card(text, sub)
    local t = term.current()
    t.setBackgroundColour(C.bg)
    t.clear()
    pui.clearButtons()
    pui.statusBar(t)
    pui.button(t, 1, 2, "\171Home", { style = "plain", id = "close", w = 6 })
    pui.centre(t, 2, "Photos", C.text, C.bg)
    pui.centre(t, 7, pui.fit(text, w - 2), C.text, C.bg)
    if sub then pui.centre(t, 9, pui.fit(sub, w - 2), C.dim, C.bg) end
  end
  if not screen then
    card("Photos needs a pixel screen", "an Infra Pocket or Infra Tablet")
    repeat local e, a, b, c = os.pullEvent() until pui.hit(e, a, b, c) == "close" or (e == "key" and a == keys.tab)
    return
  end
  card("loading pictures...")
  local manifest = update.fetchManifest() or update.localManifest()
  local body, err = manifest and update.fetchFile(manifest, "images/index.json")
  local index = body and textutils.unserializeJSON(body)
  if type(index) ~= "table" or #index == 0 then
    pui.alert("Photos", "no pictures: " .. tostring(err or "upload some to images/ in the repo"), { "OK" })
    return
  end
  local i = 1
  while true do
    card(index[i].name, ("%d of %d"):format(i, #index))
    pui.button(term.current(), 3, h - 2, "\171 Back", { w = math.floor((w - 5) / 2), id = "prev" })
    pui.button(term.current(), w - math.floor((w - 5) / 2) - 1, h - 2, "Next \187", { w = math.floor((w - 5) / 2), id = "next" })
    local data, loadErr = update.fetchFile(manifest, "images/" .. index[i].file)
    local pic, parseErr = data and wimg.parse(data)
    if not pic then
      pui.alert("Photos", tostring(loadErr or parseErr), { "OK" })
      return
    end
    wimg.drawRGB(screen, pic)
    screen.setGraphicsMode(true)
    local step
    repeat
      local event, a, b, c = os.pullEvent()
      local id = pui.hit(event, a, b, c)
      if event == "screen_touch" then
        local sw = screen.getSize()
        step = b <= sw / 2 and -1 or 1
      elseif event == "key" and (a == keys.left or a == keys.right) then
        step = a == keys.left and -1 or 1
      elseif (event == "key" and (a == keys.tab or a == keys.backspace)) or id == "close" then
        step = 0
      elseif id == "prev" then step = -1
      elseif id == "next" then step = 1
      end
    until step
    screen.setGraphicsMode(false)
    if step == 0 then return end
    i = (i - 1 + step) % #index + 1
  end
end

return M
