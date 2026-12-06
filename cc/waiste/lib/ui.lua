-- small screen stack ui for terminals and pocket computers
--
-- a screen is a table with:
--   title                   header text (string or function(self))
--   load(self)              optional, runs when the screen is shown or reloaded, may error
--   lines(self)             list of { text, right, fg, bg, bullet, action(y) }, bullet colours the first character
--   buttons(self)           list of { label, key, danger, action }
-- buttons that do not fit the footer go into a "..." menu, their keys work either way
local M = {}

M.THEME = {
  bg     = { colour = colours.black,     hex = 0x0D1117 },
  panel  = { colour = colours.grey,      hex = 0x161B22 },
  field  = { colour = colours.brown,     hex = 0x21262D },
  text   = { colour = colours.white,     hex = 0xEDEFF2 },
  dim    = { colour = colours.lightGrey, hex = 0x6E7681 },
  accent = { colour = colours.lime,      hex = 0x8BC34A },
  danger = { colour = colours.red,       hex = 0xF85149 },
  warn   = { colour = colours.orange,    hex = 0xD29922 },
}

local C = {}
for name, entry in pairs(M.THEME) do C[name] = entry.colour end
M.C = C

M.appName = "WAISTE"
M.notice = nil  -- optional function returning a text shown when the status line is empty

local app = { stack = {}, scroll = 0, selected = 1, status = "", statusColour = C.dim, running = false }

-- state

function M.setStatus(text, kind)
  local colour = C.dim
  if kind == "ok" then colour = C.accent elseif kind == "err" then colour = C.danger end
  app.status, app.statusColour = text or "", colour
end

function M.current()
  return app.stack[#app.stack]
end

-- reloads the current screen, keeps the selection unless reset is true
function M.reload(reset)
  local screen = M.current()
  if reset then app.scroll, app.selected = 0, 1 end
  if screen.load then
    local ok, err = pcall(screen.load, screen)
    if not ok then M.setStatus(tostring(err), "err") end
  end
end

function M.push(screen)
  local below = M.current()
  if below then below.savedScroll, below.savedSelected = app.scroll, app.selected end
  M.setStatus()
  table.insert(app.stack, screen)
  M.reload(true)
end

-- pops count screens (never the last one) and reloads the one below unless keep is true
function M.pop(count, keep)
  for _ = 1, count or 1 do
    if #app.stack <= 1 then break end
    table.remove(app.stack)
  end
  local screen = M.current()
  app.scroll, app.selected = screen.savedScroll or 0, screen.savedSelected or 1
  if not keep then M.reload() end
end

function M.quit()
  app.running = false
end

-- raises the error text, for use in load and actions: local data = ui.must(db:list(...))
function M.must(data, err)
  if err then error(err, 0) end
  return data
end

-- drawing

local function fill(y, colour)
  term.setCursorPos(1, y)
  term.setBackgroundColour(colour)
  term.clearLine()
end

local function writeAt(x, y, text, fg, bg)
  term.setCursorPos(x, y)
  term.setTextColour(fg)
  if bg then term.setBackgroundColour(bg) end
  term.write(text)
end

function M.fit(text, width)
  text = tostring(text)
  if width <= 0 then return "" end
  if #text > width then return text:sub(1, math.max(0, width - 1)) .. "~" end
  return text
end

-- splits text into lines of at most width characters, on spaces where possible
function M.wrap(text, width)
  local out = {}
  text = tostring(text)
  while #text > width do
    local cut = text:sub(1, width + 1):match("^.*() ") or (width + 1)
    if cut <= 1 then cut = width + 1 end
    out[#out + 1] = text:sub(1, cut - 1)
    text = text:sub(cut):gsub("^ ", "")
  end
  out[#out + 1] = text
  return out
end

local function area()
  local w, h = term.getSize()
  return 3, h - 2, w, h
end

local function titleOf(screen)
  if type(screen.title) == "function" then return screen.title(screen) end
  return screen.title or ""
end

local function drawHeader(screen)
  local w = term.getSize()
  fill(1, C.accent)
  writeAt(2, 1, M.fit(M.appName, w - 2), C.bg)
  fill(2, C.panel)
  writeAt(2, 2, M.fit(titleOf(screen), w - 2), C.text)
end

local function drawLines(lines)
  local top, bottom, w = area()
  for y = top, bottom do
    local index = app.scroll + y - top + 1
    local line = lines[index]
    local selected = line and line.action and index == app.selected
    local bg = selected and C.accent or (line and line.bg) or C.bg
    local fg = selected and C.bg or (line and line.fg) or C.text
    fill(y, bg)
    if line then
      local right = line.right or ""
      writeAt(2, y, M.fit(line.text or "", w - #right - 3), fg, bg)
      if line.bullet and not selected then writeAt(2, y, (line.text or " "):sub(1, 1), line.bullet, bg) end
      if #right > 0 then writeAt(w - #right, y, right, selected and C.bg or C.dim, bg) end
    end
  end
end

local MORE = { label = "..." }

-- fits the buttons into the footer, the rest go behind "..."
local function layout(buttons)
  local w = term.getSize()
  local zones, x = {}, 2
  local function width(b) return #b.label + 2 end
  local total = 0
  for _, b in ipairs(buttons) do total = total + width(b) + 1 end
  local shown, hidden = buttons, {}
  if total - 1 > w - 2 then
    shown = {}
    local room = w - 2 - (width(MORE) + 1)
    for i, b in ipairs(buttons) do
      if room >= width(b) + 1 and #hidden == 0 then
        shown[#shown + 1] = b
        room = room - width(b) - 1
      else
        hidden[#hidden + 1] = buttons[i]
      end
    end
  end
  for _, b in ipairs(shown) do
    zones[#zones + 1] = { x1 = x, x2 = x + width(b) - 1, button = b }
    x = x + width(b) + 1
  end
  if #hidden > 0 then
    local more = { label = MORE.label, action = function() M.menu("More", hidden) end }
    zones[#zones + 1] = { x1 = x, x2 = x + width(more) - 1, button = more }
  end
  return zones
end

local function drawFooter(zones)
  local w, h = term.getSize()
  fill(h - 1, C.bg)
  local status, colour = app.status, app.statusColour
  if status == "" and M.notice then status, colour = M.notice() or "", C.warn end
  writeAt(2, h - 1, M.fit(status, w - 2), colour)
  fill(h, C.panel)
  for _, zone in ipairs(zones) do
    local b = zone.button
    writeAt(zone.x1, h, " " .. b.label .. " ", C.bg, b.danger and C.danger or C.accent)
  end
end

-- input

local function nextAction(lines, from, step)
  local i = from + step
  while lines[i] do
    if lines[i].action then return i end
    i = i + step
  end
  return nil
end

local function keepVisible()
  local top, bottom = area()
  local rows = bottom - top + 1
  if app.selected <= app.scroll then app.scroll = app.selected - 1 end
  if app.selected > app.scroll + rows then app.scroll = app.selected - rows end
end

local function runLine(lines, index)
  local top = area()
  local line = lines[index]
  if line and line.action then
    app.selected = index
    line.action(top + index - 1 - app.scroll)
  end
end

local function pressKey(key, lines, buttons)
  if key == keys.up or key == keys.down then
    local nextIndex = nextAction(lines, app.selected, key == keys.up and -1 or 1)
    if nextIndex then
      app.selected = nextIndex
      keepVisible()
    end
  elseif key == keys.pageUp or key == keys.pageDown then
    local top, bottom = area()
    local step = (bottom - top + 1) * (key == keys.pageUp and -1 or 1)
    app.scroll = math.max(0, math.min(math.max(0, #lines - (bottom - top + 1)), app.scroll + step))
  elseif key == keys.enter then
    runLine(lines, app.selected)
  else
    for _, b in ipairs(buttons) do
      if b.key == key then return b.action() end
    end
  end
end

local function click(x, y, lines, zones)
  local top, bottom, _, h = area()
  if y == h then
    for _, zone in ipairs(zones) do
      if x >= zone.x1 and x <= zone.x2 then return zone.button.action() end
    end
  elseif y >= top and y <= bottom then
    runLine(lines, app.scroll + y - top + 1)
  end
end

local function scroll(direction, lines)
  local top, bottom = area()
  local maxScroll = math.max(0, #lines - (bottom - top + 1))
  app.scroll = math.max(0, math.min(maxScroll, app.scroll + direction))
end

-- dialogs

-- drops the char event of the key that opened an input, so it is not typed into it
local function flushInput()
  os.queueEvent("ui_flush")
  repeat local event = os.pullEvent() until event == "ui_flush"
end

-- asks for text on the status line, returns nil when left empty
function M.ask(label, default)
  flushInput()
  local w, h = term.getSize()
  fill(h - 1, C.field)
  writeAt(2, h - 1, label .. " ", C.dim, C.field)
  term.setTextColour(C.text)
  term.setCursorBlink(true)
  local value = read(nil, nil, nil, default or "")
  term.setCursorBlink(false)
  if value == nil or value == "" then return nil end
  return value
end

-- inline text input on a field line
function M.editField(y, current)
  flushInput()
  fill(y, C.field)
  term.setTextColour(C.text)
  term.setCursorPos(2, y)
  term.setCursorBlink(true)
  local value = read(nil, nil, nil, current or "")
  term.setCursorBlink(false)
  return value
end

-- a list of buttons as lines, picking one pops the menu and runs it
function M.menu(title, buttons)
  local screen = { title = title }
  function screen:lines()
    local lines = {}
    for _, b in ipairs(buttons) do
      local keyName = b.key and keys.getName(b.key) or nil
      lines[#lines + 1] = {
        text = b.label,
        right = keyName and ("[" .. keyName .. "]") or nil,
        fg = b.danger and C.danger or nil,
        action = function() M.pop(1, true) b.action() end,
      }
    end
    return lines
  end
  function screen:buttons()
    return { { label = "Back", key = keys.backspace, action = function() M.pop(1, true) end } }
  end
  M.push(screen)
end

-- options: list of { label, value }, onPick(value) runs after the picker closed
function M.choose(title, options, onPick)
  local buttons = {}
  for _, option in ipairs(options) do
    buttons[#buttons + 1] = { label = option.label, action = function() onPick(option.value) end }
  end
  M.menu(title, buttons)
end

function M.confirm(title, text, yesLabel, onYes)
  local screen = { title = title }
  function screen:lines()
    local lines = {}
    local w = term.getSize()
    for _, part in ipairs(M.wrap(text, w - 3)) do lines[#lines + 1] = { text = part } end
    lines[#lines + 1] = { text = "" }
    lines[#lines + 1] = { text = "This can not be undone.", fg = C.danger }
    return lines
  end
  function screen:buttons()
    return {
      { label = yesLabel or "Yes", key = keys.y, danger = true, action = function() M.pop(1, true) onYes() end },
      { label = "Cancel", key = keys.n, action = function() M.pop(1, true) end },
    }
  end
  M.push(screen)
end

-- main loop

local function normalizeSelection(lines)
  local line = lines[app.selected]
  if line and line.action then return end
  app.selected = nextAction(lines, 0, 1) or 1
end

local function applyTheme()
  for _, entry in pairs(M.THEME) do term.setPaletteColour(entry.colour, entry.hex) end
end

local function resetTheme()
  for _, entry in pairs(M.THEME) do term.setPaletteColour(entry.colour, term.nativePaletteColour(entry.colour)) end
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
end

local function loop()
  while app.running do
    local screen = M.current()
    local lines = screen:lines()
    normalizeSelection(lines)
    local buttons = screen:buttons()
    local zones = layout(buttons)
    term.setCursorBlink(false)
    drawHeader(screen)
    drawLines(lines)
    drawFooter(zones)
    local event, a, b, c = os.pullEvent()
    if event == "key" then
      pressKey(a, lines, buttons)
    elseif event == "mouse_click" then
      click(b, c, lines, zones)
    elseif event == "mouse_scroll" then
      scroll(a, lines)
    end
  end
end

-- runs until M.quit(), errors other than ctrl+t are raised after the screen is reset.
-- can be nested: an app started from an action gets its own screens, the caller's come back after
function M.run(first)
  if not term.isColour() then error("needs an advanced computer or advanced pocket computer", 0) end
  local saved = { app = app, appName = M.appName, notice = M.notice }
  app = { stack = {}, scroll = 0, selected = 1, status = "", statusColour = C.dim, running = true }
  applyTheme()
  M.push(first)
  local ok, err = pcall(loop)
  app, M.appName, M.notice = saved.app, saved.appName, saved.notice
  if app.running then applyTheme() else resetTheme() end
  if not ok then error(err, 0) end
end

-- leaves the ui for fn (e.g. a shell), restores it afterwards
function M.suspend(fn)
  resetTheme()
  local ok, err = pcall(fn)
  applyTheme()
  if not ok and err ~= "Terminated" then M.setStatus(tostring(err), "err") end
end

return M
