-- pocket UI toolkit: themes, off-screen buffers, animations and iOS-style screens (status bar,
-- navigation bar with a large title, inset lists with toggles and chevrons, alerts, banners).
--
-- colours are semantic slots whose palette the theme sets: C.bg, C.surface (cells), C.raised
-- (hover/pressed), C.dim (secondary text), C.text. accents are the normal colour slots, tuned
-- per theme. everything also works on a normal (grey) pocket computer, just without colours.
local M = {}

local C = { bg = colours.black, surface = colours.grey, raised = colours.brown, dim = colours.lightGrey, text = colours.white }
M.C = C

M.THEMES = {
  dark = { name = "Dark", bg = 0x000000, surface = 0x1C1C1E, raised = 0x3A3A3C, dim = 0x8E8E93, text = 0xFFFFFF },
  light = { name = "Light", bg = 0xF2F2F7, surface = 0xFFFFFF, raised = 0xD1D1D6, dim = 0x6C6C70, text = 0x000000 },
  retro = { name = "Retro", bg = 0x061006, surface = 0x0E220E, raised = 0x1C3F1C, dim = 0x3FA03F, text = 0x8CFF8C },
  contrast = { name = "High contrast", bg = 0x000000, surface = 0x141414, raised = 0x505050, dim = 0xE0E0E0, text = 0xFFFFFF },
}
M.THEME_ORDER = { "dark", "light", "retro", "contrast" }

-- accents: tuned versions of the normal colours
local ACCENT_HEX = {
  blue = 0x0A84FF, green = 0x30D158, red = 0xFF453A, orange = 0xFF9F0A, yellow = 0xFFD60A, pink = 0xFF375F,
  purple = 0xBF5AF2, cyan = 0x64D2FF, lime = 0x8BC34A, lightBlue = 0x5AC8FA, magenta = 0xFF2D92,
}
M.ACCENTS = { "blue", "green", "lime", "cyan", "orange", "pink", "purple", "red", "yellow" }

M.colourful = term.isColour()
M.animations = true
M.theme = "dark"
M.accentName = "blue"

function M.col(c)
  if M.colourful then return c end
  if c == colours.black or c == colours.white or c == colours.grey or c == colours.lightGrey then return c end
  if c == colours.brown then return colours.lightGrey end
  return colours.white
end

function M.accent() return M.col(colours[M.accentName] or colours.blue) end

-- text colour that reads on top of a colour
-- black and white are the theme's bg / text slots, so in the light theme they swap: pick the slot
-- that is really dark or really light
function M.on(bg)
  local darkText = bg == colours.yellow or bg == colours.lime or bg == colours.lightBlue or bg == colours.cyan
    or bg == colours.white or bg == colours.orange
  local light = M.theme == "light"
  if darkText then return light and C.text or C.bg end
  return light and C.bg or C.text
end

function M.applyTheme(name, accent, target)
  target = target or term.native()
  M.theme = M.THEMES[name] and name or "dark"
  M.accentName = accent or M.accentName
  if not M.colourful then return end
  local t = M.THEMES[M.theme]
  target.setPaletteColour(C.bg, t.bg)
  target.setPaletteColour(C.surface, t.surface)
  target.setPaletteColour(C.raised, t.raised)
  target.setPaletteColour(C.dim, t.dim)
  target.setPaletteColour(C.text, t.text)
  for nameA, hex in pairs(ACCENT_HEX) do
    if colours[nameA] and colours[nameA] ~= C.bg then target.setPaletteColour(colours[nameA], hex) end
  end
  if M.theme == "retro" then
    for _, a in ipairs({ "lime", "green", "cyan", "blue", "lightBlue" }) do target.setPaletteColour(colours[a], 0x5CFF5C) end
  end
end

function M.restorePalette(target)
  target = target or term.native()
  if not target.nativePaletteColour then return end
  for i = 0, 15 do target.setPaletteColour(2 ^ i, target.nativePaletteColour(2 ^ i)) end
end

-- off-screen buffer: a term-like object. present() draws it, only rows that changed
local HEX = "0123456789abcdef"
function M.buffer(w, h)
  local b = { w = w, h = h, x = 1, y = 1, fg = "0", bg = "f", rows = {} }
  local function blank(bgc) return { (" "):rep(w), ("0"):rep(w), (bgc or b.bg):rep(w) } end
  for y = 1, h do b.rows[y] = blank() end
  local function put(text, fg, bg)
    local row = b.rows[b.y]
    local x = b.x
    b.x = b.x + #text
    if not row or x > w or x + #text <= 1 then return end
    local from, to = math.max(1, 2 - x), math.min(#text, w - x + 1)
    text, fg, bg = text:sub(from, to), fg:sub(from, to), bg:sub(from, to)
    local s = math.max(1, x)
    local e = s + #text - 1
    row[1] = row[1]:sub(1, s - 1) .. text .. row[1]:sub(e + 1)
    row[2] = row[2]:sub(1, s - 1) .. fg .. row[2]:sub(e + 1)
    row[3] = row[3]:sub(1, s - 1) .. bg .. row[3]:sub(e + 1)
  end
  function b.write(text) text = tostring(text) put(text, b.fg:rep(#text), b.bg:rep(#text)) end
  function b.blit(text, fg, bg) put(text, fg, bg) end
  -- writes text but keeps the background that is already there (labels on wallpapers)
  function b.writeOver(text, fg)
    local row = b.rows[b.y]
    if not row then return end
    local bgs = row[3]:sub(b.x, b.x + #text - 1)
    put(text, colours.toBlit(fg):rep(#text), bgs .. b.bg:rep(#text - #bgs))
  end
  function b.clear() for y = 1, h do b.rows[y] = blank() end end
  function b.clearLine() if b.rows[b.y] then b.rows[b.y] = blank() end end
  function b.setCursorPos(x, y) b.x, b.y = math.floor(x), math.floor(y) end
  function b.getCursorPos() return b.x, b.y end
  function b.getSize() return w, h end
  function b.scroll(n)
    for _ = 1, n do table.remove(b.rows, 1) b.rows[h] = blank() end
  end
  function b.setTextColour(c) b.fg = colours.toBlit(c) end
  function b.setBackgroundColour(c) b.bg = colours.toBlit(c) end
  function b.getTextColour() return 2 ^ tonumber(b.fg, 16) end
  function b.getBackgroundColour() return 2 ^ tonumber(b.bg, 16) end
  function b.setCursorBlink() end
  function b.isColour() return M.colourful end
  function b.getPaletteColour(c) return term.native().getPaletteColour(c) end
  function b.setPaletteColour() end
  b.setTextColor, b.setBackgroundColor, b.isColor = b.setTextColour, b.setBackgroundColour, b.isColour
  b.cache = {}
  function b.present(target)
    target = target or term.native()
    if M.dirty then M.shown = {} M.dirty = false end
    for y = 1, h do
      local r = b.rows[y]
      local key = r[1] .. r[2] .. r[3]
      if M.shown[y] ~= key then
        target.setCursorPos(1, y)
        target.blit(r[1], r[2], r[3])
        M.shown[y] = key
      end
    end
    M.last = b
  end
  function b.cell(x, y)
    local r = b.rows[y]
    return r and r[3]:sub(x, x) or b.bg
  end
  return b
end

M.shown = {}       -- what the real screen shows now, row by row
M.last = nil       -- the buffer shown last
function M.forget() M.shown = {} end

-- a screen that draws on the real one and keeps a copy: apps run on it, so a banner over an app
-- can put the app back afterwards
function M.tee(native)
  native = native or term.native()
  local w, h = native.getSize()
  local buf = M.buffer(w, h)
  local t = {}
  for k, v in pairs(native) do t[k] = v end
  for _, name in ipairs({ "write", "blit", "clear", "clearLine", "setCursorPos", "scroll", "setTextColour",
    "setBackgroundColour", "setTextColor", "setBackgroundColor" }) do
    local copy, real = buf[name], native[name]
    t[name] = function(...)
      M.last, M.dirty = buf, true
      copy(...)
      return real(...)
    end
  end
  t.buffer = buf
  return t
end

-- one animation frame. taps and keys that come in meanwhile are kept and replayed afterwards,
-- so nothing typed during an animation gets lost (other events reach the other coroutines anyway)
-- timers too: an app's own tick timer must not get lost during a button flash (a copy that reaches
-- another coroutine is harmless, timer ids are unique)
local INPUT = { char = true, key = true, key_up = true, paste = true, mouse_click = true, mouse_up = true,
  mouse_drag = true, mouse_scroll = true, monitor_touch = true, screen_touch = true, timer = true, alarm = true }
local function frame(seconds)
  local timer = os.startTimer(seconds or 0.05)
  local held = {}
  while true do
    local e = table.pack(os.pullEventRaw())
    if e[1] == "timer" and e[2] == timer then break end
    if e[1] == "terminate" then held[#held + 1] = e break end
    if INPUT[e[1]] then held[#held + 1] = e end
  end
  for _, e in ipairs(held) do os.queueEvent(table.unpack(e, 1, e.n)) end
end
M.frame = frame

-- slide from the buffer on screen to `new`: dir 1 = push (new comes from the right), -1 = back
function M.slide(new, dir)
  local old = M.last
  if not M.animations or not old or old.w ~= new.w or old.h ~= new.h then return new.present() end
  local w, h = new.w, new.h
  local target = term.native()
  for _, f in ipairs({ 0.3, 0.6, 0.85 }) do
    local shift = math.floor(w * f)
    for y = 1, h do
      local o, n = old.rows[y], new.rows[y]
      local r = {}
      for i = 1, 3 do
        if dir >= 0 then r[i] = o[i]:sub(shift + 1) .. n[i]:sub(1, shift)
        else r[i] = n[i]:sub(w - shift + 1) .. o[i]:sub(1, w - shift) end
      end
      -- the status bar stays where it is
      if y == 1 then r = n end
      target.setCursorPos(1, y)
      target.blit(r[1], r[2], r[3])
    end
    M.shown = {}
    frame()
  end
  new.present()
end

-- a coloured card grows from a rectangle (an app icon) to the whole screen: opening an app
function M.zoom(x, y, w, h, colour)
  if not M.animations then return end
  local sw, sh = term.native().getSize()
  local target = term.native()
  for _, f in ipairs({ 0.25, 0.55, 0.85, 1 }) do
    local x0 = math.floor(x + (1 - x) * f + 0.5)
    local y0 = math.floor(y + (1 - y) * f + 0.5)
    local x1 = math.floor((x + w - 1) + (sw - (x + w - 1)) * f + 0.5)
    local y1 = math.floor((y + h - 1) + (sh - (y + h - 1)) * f + 0.5)
    target.setBackgroundColour(colour)
    for yy = y0, y1 do
      target.setCursorPos(x0, yy)
      target.write((" "):rep(x1 - x0 + 1))
    end
    frame()
  end
  M.shown = {}
end

-- fades the whole palette to the background colour and back (lock, unlock)
function M.fade(out)
  if not M.animations or not M.colourful then return end
  local target = term.native()
  local saved = {}
  for i = 0, 15 do saved[i] = { target.getPaletteColour(2 ^ i) } end
  local br, bgc, bb = target.getPaletteColour(C.bg)
  local steps = out and { 0.35, 0.7, 1 } or { 0.7, 0.35, 0 }
  for _, f in ipairs(steps) do
    for i = 0, 15 do
      local s = saved[i]
      target.setPaletteColour(2 ^ i, s[1] + (br - s[1]) * f, s[2] + (bgc - s[2]) * f, s[3] + (bb - s[3]) * f)
    end
    frame()
  end
  for i = 0, 15 do target.setPaletteColour(2 ^ i, saved[i][1], saved[i][2], saved[i][3]) end
end

-- drawing helpers on any term-like target

function M.put(t, x, y, text, fg, bg)
  t.setCursorPos(x, y)
  if bg then t.setBackgroundColour(bg) end
  if fg then t.setTextColour(fg) end
  t.write(text)
end

function M.fill(t, x, y, w, h, bg)
  t.setBackgroundColour(bg)
  for yy = y, y + h - 1 do
    t.setCursorPos(x, yy)
    t.write((" "):rep(w))
  end
end

function M.centre(t, y, text, fg, bg, x0, width)
  local w = width or (t.getSize())
  x0 = x0 or 1
  M.put(t, x0 + math.max(0, math.floor((w - #text) / 2)), y, text, fg, bg)
end

function M.fit(text, width)
  text = tostring(text or "")
  if width <= 0 then return "" end
  if #text > width then return text:sub(1, math.max(0, width - 1)) .. "\187" end
  return text
end

function M.wrap(text, width)
  local lines = {}
  for para in (tostring(text) .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for w0 in para:gmatch("%S+") do
      local word = w0
      while #word > width do
        if line ~= "" then lines[#lines + 1] = line line = "" end
        lines[#lines + 1] = word:sub(1, width)
        word = word:sub(width + 1)
      end
      if line == "" then line = word
      elseif #line + 1 + #word <= width then line = line .. " " .. word
      else lines[#lines + 1] = line line = word end
    end
    lines[#lines + 1] = line
  end
  return lines
end

-- status bar: provided by the OS (time, indicators). left/right are { text, colour } lists
M.statusInfo = function() return { { require("clock").date("%H:%M"), C.text } }, {} end

function M.statusBar(t, bg)
  local w = t.getSize()
  M.fill(t, 1, 1, w, 1, bg or C.bg)
  local left, right = M.statusInfo()
  local x = 2
  for _, part in ipairs(left) do M.put(t, x, 1, part[1], part[2] or C.text) x = x + #part[1] + 1 end
  x = w
  for i = #right, 1, -1 do
    local part = right[i]
    x = x - #part[1]
    M.put(t, x, 1, part[1], part[2] or C.text)
    x = x - 1
  end
end

-- mouse_move: event, (button), x, y. hover is the last x, y seen
local function moveXY(a, b, c)
  if type(c) == "number" then return b, c end
  return a, b
end
M.moveXY = moveXY

-- iOS-like list screen. opts:
--   title, subtitle, back (true: "< Back" in the nav bar), backLabel, action (label at the top right)
--   sections = { { title = "...", footer = "...", rows = { row, ... } } } (or a function returning it)
--   row = { id, label, detail, chevron, toggle (true/false), colour (text), icon, iconColour, dim, centre }
--   search = true: typing filters the rows
--   empty = text when there are no rows
--   onEvent(event, a, b, c): return nil to go on, or a value to return from list()
--   enter = "push" / "pop" / nil: slide in from the screen before
-- returns the id of the picked row (and the row), "back", or "action"
local function rowId(row) return row.id ~= nil and row.id or row.label end

function M.list(opts)
  local w, h = term.native().getSize()
  local buf = M.buffer(w, h)
  local scroll, selected, hover = 0, nil, nil   -- selected / hover are row ids
  local filter = ""
  local layout = {}       -- screen y -> row
  local lines = {}        -- every line of the list, also the ones scrolled away
  local contentTop, contentH = 4, h - 3
  local enter = opts.enter
  local dragY

  local function matches(row)
    if filter == "" then return true end
    local f = filter:lower()
    return tostring(row.label):lower():find(f, 1, true) or (row.detail and tostring(row.detail):lower():find(f, 1, true))
  end

  local function build()
    local s = opts.sections
    if type(s) == "function" then s = s() end
    lines = {}
    for _, sec in ipairs(s or {}) do
      local rows = {}
      for _, row in ipairs(sec.rows or {}) do if matches(row) then rows[#rows + 1] = row end end
      if #rows > 0 then
        if sec.title then lines[#lines + 1] = { header = sec.title:upper() } end
        for _, row in ipairs(rows) do lines[#lines + 1] = { row = row } end
        if sec.footer then
          for _, l in ipairs(M.wrap(sec.footer, w - 4)) do lines[#lines + 1] = { footer = l } end
        end
        lines[#lines + 1] = { gap = true }
      end
    end
    if lines[#lines] and lines[#lines].gap then lines[#lines] = nil end
  end

  local function rows()
    local list = {}
    for i, line in ipairs(lines) do if line.row then list[#list + 1] = { row = line.row, line = i } end end
    return list
  end

  local function drawRow(t, sy, row)
    local active = selected == rowId(row) or hover == rowId(row)
    local bg = active and C.raised or C.surface
    M.fill(t, 2, sy, w - 2, 1, bg)
    local x = 3
    if row.icon then
      local ic = M.col(row.iconColour or M.accent())
      M.put(t, x, sy, row.icon, M.on(row.iconColour or M.accent()), ic)
      x = x + #row.icon + 1
    end
    local chevron = row.chevron and 2 or 0
    local rightEdge = w - 2 - chevron
    if row.toggle ~= nil then
      local tx = rightEdge - 2
      if row.toggle then
        M.put(t, tx, sy, "  ", nil, M.col(colours.green))
        M.put(t, tx + 2, sy, " ", nil, C.text)
      else
        M.put(t, tx, sy, " ", nil, C.dim)
        M.put(t, tx + 1, sy, "  ", nil, bg == C.raised and C.bg or C.raised)
      end
      rightEdge = tx - 2
    end
    local detail = row.detail and tostring(row.detail) or ""
    local room = rightEdge - x + 1
    local labelRoom = #detail > 0 and math.max(math.floor(room * 0.55), room - #detail - 1) or room
    local label = M.fit(row.label, math.max(1, labelRoom))
    if row.centre then
      M.centre(t, sy, label, M.col(row.colour or M.accent()), bg, 2, w - 2)
    else
      M.put(t, x, sy, label, row.colour and M.col(row.colour) or (row.dim and C.dim or C.text), bg)
    end
    if #detail > 0 then
      local shown = M.fit(detail, math.max(1, room - #label - 1))
      M.put(t, rightEdge - #shown + 1, sy, shown, C.dim, bg)
    end
    if row.chevron then M.put(t, w - 2, sy, "\187", C.dim, bg) end
  end

  local function draw()
    build()
    local t = buf
    t.setBackgroundColour(C.bg)
    t.clear()
    M.statusBar(t)
    local large = scroll == 0
    if opts.back then M.put(t, 1, 2, "\171" .. (opts.backLabel or "Back"), M.accent(), C.bg) end
    if not large then M.centre(t, 2, M.fit(opts.title or "", w - 14), C.text, C.bg) end
    if opts.action then M.put(t, w - #opts.action, 2, opts.action, M.accent(), C.bg) end
    local y = 3
    if large then
      M.put(t, 2, 3, M.fit(opts.title or "", w - 2), C.text, C.bg)
      y = 4
      if opts.subtitle then M.put(t, 2, 4, M.fit(opts.subtitle, w - 2), C.dim, C.bg) y = 5 end
    end
    if opts.search then
      M.fill(t, 2, y, w - 2, 1, C.surface)
      M.put(t, 3, y, filter == "" and "Search" or M.fit(filter, w - 5), filter == "" and C.dim or C.text, C.surface)
      y = y + 1
    end
    y = y + 1
    contentTop, contentH = y, h - y + 1
    layout = {}
    local maxScroll = math.max(0, #lines - contentH)
    if scroll > maxScroll then scroll = maxScroll end
    for i = scroll + 1, math.min(#lines, scroll + contentH) do
      local line = lines[i]
      local sy = contentTop + i - scroll - 1
      if line.header then M.put(t, 3, sy, M.fit(line.header, w - 4), C.dim, C.bg)
      elseif line.footer then M.put(t, 3, sy, line.footer, C.dim, C.bg)
      elseif line.row then
        layout[sy] = line.row
        drawRow(t, sy, line.row)
      end
    end
    if #lines == 0 then M.centre(t, contentTop + 2, opts.empty or "nothing here", C.dim, C.bg) end
    if maxScroll > 0 then
      local size = math.max(1, math.floor(contentH * contentH / #lines))
      local pos = math.floor((contentH - size) * scroll / maxScroll + 0.5)
      for i = 0, size - 1 do M.put(t, w, contentTop + pos + i, "\149", C.dim, C.bg) end
    end
    return maxScroll
  end

  local function show()
    local maxScroll = draw()
    if enter then
      M.slide(buf, enter == "pop" and -1 or 1)
      enter = nil
    else
      buf.present()
    end
    return maxScroll
  end

  local function pick(row)
    selected = rowId(row)
    show()
    if M.animations then frame() end
    return rowId(row), row
  end

  while true do
    local maxScroll = show()
    local event, a, b, c = os.pullEvent()
    if opts.onEvent then
      local result = opts.onEvent(event, a, b, c)
      if result ~= nil then return result end
    end
    if event == "key" then
      local list = rows()
      local index
      for i, r in ipairs(list) do if rowId(r.row) == selected then index = i end end
      if a == keys.down and #list > 0 then index = math.min(#list, (index or 0) + 1)
      elseif a == keys.up and #list > 0 then index = math.max(1, (index or 2) - 1)
      elseif a == keys.pageDown then scroll = math.min(maxScroll, scroll + contentH - 1)
      elseif a == keys.pageUp then scroll = math.max(0, scroll - contentH + 1)
      elseif (a == keys.enter or a == keys.numPadEnter) and index then return pick(list[index].row)
      elseif a == keys.backspace and opts.search and filter ~= "" then filter = filter:sub(1, -2)
      elseif a == keys.tab or a == keys.backspace then
        if opts.back then return "back" end
      end
      if (a == keys.down or a == keys.up) and index then
        selected = rowId(list[index].row)
        local li = list[index].line
        if li <= scroll then scroll = li - 1
        elseif li > scroll + contentH then scroll = li - contentH end
        if index == 1 then scroll = 0 end
      end
    elseif event == "char" and opts.search then
      filter = filter .. a
      scroll = 0
    elseif event == "mouse_scroll" then
      scroll = math.max(0, math.min(maxScroll, scroll + a * 2))
    elseif event == "mouse_move" then
      local _, y = moveXY(a, b, c)
      local row = y and layout[y]
      hover = row and rowId(row) or nil
    elseif event == "mouse_drag" then
      if dragY then scroll = math.max(0, math.min(maxScroll, scroll + (dragY - c))) end
      dragY = c
    elseif event == "mouse_up" then
      dragY = nil
    elseif event == "mouse_click" then
      dragY = c
      if c == 2 and opts.back and b <= 7 then return "back" end
      if c == 2 and opts.action and b >= w - #opts.action then return "action" end
      local row = layout[c]
      if row and b >= 2 and b <= w - 1 then return pick(row) end
    end
  end
end

-- big clock digits (3x5)
local DIGITS = {
  ["0"] = { "###", "# #", "# #", "# #", "###" }, ["1"] = { " # ", "## ", " # ", " # ", "###" },
  ["2"] = { "###", "  #", "###", "#  ", "###" }, ["3"] = { "###", "  #", " ##", "  #", "###" },
  ["4"] = { "# #", "# #", "###", "  #", "  #" }, ["5"] = { "###", "#  ", "###", "  #", "###" },
  ["6"] = { "###", "#  ", "###", "# #", "###" }, ["7"] = { "###", "  #", " # ", " # ", " # " },
  ["8"] = { "###", "# #", "###", "# #", "###" }, ["9"] = { "###", "# #", "###", "  #", "###" },
  [":"] = { " ", "#", " ", "#", " " },
}

function M.bigText(t, x, y, text, colour)
  for i = 1, #text do
    local glyph = DIGITS[text:sub(i, i)]
    if glyph then
      for row = 1, 5 do
        local line = glyph[row]
        for col = 1, #line do
          if line:sub(col, col) == "#" then M.fill(t, x + col - 1, y + row - 1, 1, 1, colour) end
        end
      end
      x = x + #glyph[1] + 1
    end
  end
end

function M.bigWidth(text)
  local n = 0
  for i = 1, #text do
    local glyph = DIGITS[text:sub(i, i)]
    if glyph then n = n + #glyph[1] + 1 end
  end
  return n - 1
end

-- buttons. every control is a button you can tap; keys are only an extra.
-- styles: "filled" (accent background), "tinted" (cell with accent text, the default),
-- "plain" (accent text on the background), "danger" (cell with red text), "key" (keypad key)
-- M.button registers the button; M.hit turns a click into its id (with a short pressed flash) and
-- M.hover redraws the buttons under the mouse (mouse_move: CraftOS-PC and mods that send it)
local registry = {}
M.hovered, M.pressed = nil, nil

function M.clearButtons() registry = {} end

local function drawButton(b)
  local t, x, y, w, h, label, o = b.t, b.x, b.y, b.w, b.h, b.label, b.opts
  local hot = M.hovered == b.id
  local down = M.pressed == b.id
  local style = o.style or "tinted"
  local bg, fg
  if style == "filled" then
    bg, fg = M.col(o.colour or M.accent()), M.on(o.colour or M.accent())
    if hot then bg, fg = C.text, C.bg end
  elseif style == "plain" then
    bg, fg = o.bg or C.bg, M.col(o.colour or M.accent())
    if hot then bg = C.surface end
  elseif style == "danger" then
    bg, fg = C.surface, M.col(colours.red)
    if hot then bg = C.raised end
  elseif style == "key" then
    bg, fg = C.surface, C.text
    if hot then bg = C.raised end
  else
    bg, fg = C.surface, M.col(o.colour or M.accent())
    if hot then bg = C.raised end
  end
  if o.selected then bg, fg = M.col(o.colour or M.accent()), M.on(o.colour or M.accent()) end
  if down then bg, fg = C.text, C.bg end
  if o.disabled then fg = C.dim end
  M.fill(t, x, y, w, h, bg)
  if o.sub then
    -- a tile: label and a second line, left aligned
    M.put(t, x + 1, y, M.fit(label, w - 2), fg, bg)
    M.put(t, x + 1, y + 1, M.fit(o.sub, w - 2), (o.selected or down) and fg or C.dim, bg)
    return
  end
  local text = M.fit(label, w)
  M.put(t, x + math.floor((w - #text) / 2), y + math.floor((h - 1) / 2), text, fg, bg)
end

-- opts: w, h, id, style, colour, selected, disabled, bg (plain). returns the button
function M.button(t, x, y, label, opts)
  opts = opts or {}
  local b = { t = t, x = x, y = y, w = opts.w or (#label + 2), h = opts.h or 1, label = label, opts = opts,
    id = opts.id or label }
  registry[#registry + 1] = b
  drawButton(b)
  return b
end

local function under(x, y)
  for i = #registry, 1, -1 do
    local b = registry[i]
    if x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h and not b.opts.disabled then return b end
  end
end

local function showButton(b)
  drawButton(b)
  if b.t.present then b.t.present() end
end

-- the id of the button that was clicked/touched, or nil
function M.hit(event, a, b, c)
  if event ~= "mouse_click" and event ~= "monitor_touch" then return nil end
  local btn = under(b, c)
  if not btn then return nil end
  if M.animations then
    M.pressed = btn.id
    showButton(btn)
    frame()
    M.pressed = nil
    showButton(btn)
  end
  return btn.id
end

-- mouse_move: redraws the button the mouse left and the one it is on. true if something changed
function M.hover(event, a, b, c)
  if event ~= "mouse_move" then return false end
  local x, y = moveXY(a, b, c)
  local btn = x and under(x, y)
  local id = btn and btn.id or nil
  if id == M.hovered then return false end
  local old = M.hovered
  M.hovered = id
  for _, r in ipairs(registry) do
    if r.id == old or r.id == id then showButton(r) end
  end
  return true
end

-- PIN pad: big keys, tap only. returns the digits, or nil for Cancel
-- opts: title, subtitle, cancel (false: no Cancel), length (max), error (red text)
function M.keypad(opts)
  opts = opts or {}
  local w, h = term.native().getSize()
  local value = opts.value or ""
  local err = opts.error
  local first = true
  while true do
    local buf = M.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    M.clearButtons()
    M.statusBar(buf)
    local kh = h >= 20 and 2 or 1
    local keysTop = h - (4 * kh + 3) + 1
    local textTop = math.max(2, math.floor((keysTop - 5) / 2) + 1)
    M.centre(buf, textTop, M.fit(opts.title or "Enter PIN", w - 2), C.text, C.bg)
    if opts.subtitle then M.centre(buf, textTop + 1, M.fit(opts.subtitle, w - 2), C.dim, C.bg) end
    local dots = ""
    for i = 1, math.max(4, #value) do dots = dots .. (i <= #value and "\7" or "\186") .. " " end
    M.centre(buf, textTop + 3, dots, M.accent(), C.bg)
    if err then M.centre(buf, textTop + 4, M.fit(err, w - 2), M.col(colours.red), C.bg) end
    local kw = math.min(7, math.floor((w - 4) / 3))
    local x0 = math.floor((w - (kw * 3 + 2)) / 2) + 1
    if opts.cancel ~= false then M.button(buf, 1, 2, "\171Cancel", { style = "plain", id = "Cancel", w = 8 }) end
    local labels = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "\171", "0", "OK" }
    for i, label in ipairs(labels) do
      local col_, row = (i - 1) % 3, math.floor((i - 1) / 3)
      local x, y = x0 + col_ * (kw + 1), keysTop + row * (kh + 1)
      local style = label == "OK" and "filled" or label == "\171" and "plain" or "key"
      M.button(buf, x, y, label, { w = kw, h = kh, style = style, id = label, disabled = label == "OK" and #value == 0 })
    end
    if first then M.slide(buf, 1) first = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    local id = M.hit(event, a, b, c)
    M.hover(event, a, b, c)
    if event == "char" and a:match("%d") then id = a end
    if event == "key" and a == keys.backspace then id = "\171" end
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) and #value > 0 then return value end
    if id == "Cancel" then return nil end
    if id == "\171" then value = value:sub(1, -2) err = nil
    elseif id and id:match("^%d$") and #value < (opts.length or 8) then
      value = value .. id
      err = nil
      if opts.length and #value == opts.length then return value end
    end
    if id == "OK" and #value > 0 then return value end
  end
end

-- a small text that pops up at the bottom for a moment ("Saved")
function M.toast(text)
  local w, h = term.native().getSize()
  local t = term.native()
  local width = math.min(w - 2, #text + 4)
  local x = math.floor((w - width) / 2) + 1
  M.fill(t, x, h - 1, width, 1, C.raised)
  M.centre(t, h - 1, M.fit(text, width - 2), C.text, C.raised, x, width)
  frame(M.animations and 0.6 or 0.2)
  M.shown = {}
  if M.last then M.last.present() end
end

-- modal alert: a card in the middle that slides up. returns the index of the button
function M.alert(title, text, buttons)
  buttons = buttons or { "OK" }
  local w, h = term.native().getSize()
  local cw = math.min(w - 4, 30)
  local lines = M.wrap(text or "", cw - 2)
  local ch = 3 + #lines + #buttons
  local x0 = math.floor((w - cw) / 2) + 1
  local y0 = math.floor((h - ch) / 2) + 1
  local under = M.last
  local hoverB
  local function draw(dy)
    if under then M.shown = {} under.present() end
    local t = term.native()
    local y = y0 + dy
    M.fill(t, x0, y, cw, ch, C.surface)
    M.centre(t, y + 1, M.fit(title, cw - 2), C.text, C.surface, x0, cw)
    for i, l in ipairs(lines) do M.centre(t, y + 1 + i, l, C.dim, C.surface, x0, cw) end
    for i, label in ipairs(buttons) do
      local by = y + 2 + #lines + i - 1
      M.fill(t, x0, by, cw, 1, hoverB == i and C.raised or C.surface)
      local danger = label:match("^Delete") or label:match("^Remove") or label:match("^Wipe")
      M.centre(t, by, label, danger and M.col(colours.red) or M.accent(), hoverB == i and C.raised or C.surface, x0, cw)
    end
  end
  -- slides up over the screen below; without a copy of it there is nothing to slide over
  if M.animations and under then
    for _, dy in ipairs({ 6, 3, 1 }) do draw(dy) frame() end
  end
  while true do
    draw(0)
    local event, a, b, c = os.pullEvent()
    if event == "key" then
      if a == keys.enter or a == keys.numPadEnter then M.shown = {} if under then under.present() end return 1 end
      if a == keys.tab or a == keys.backspace then M.shown = {} if under then under.present() end return #buttons end
    elseif event == "mouse_move" then
      local x, y = moveXY(a, b, c)
      hoverB = nil
      if x and x >= x0 and x < x0 + cw then
        local i = y - (y0 + 2 + #lines) + 1
        if buttons[i] then hoverB = i end
      end
    elseif event == "mouse_click" then
      local i = c - (y0 + 2 + #lines) + 1
      if b >= x0 and b < x0 + cw and buttons[i] then
        M.shown = {}
        if under then under.present() end
        return i
      end
    end
  end
end

-- one line text field; returns the text, or nil on tab
function M.field(t, x, y, width, value, hidden, bg)
  value = value or ""
  t.setCursorBlink(true)
  while true do
    local shown = hidden and ("*"):rep(#value) or value
    if #shown > width - 1 then shown = shown:sub(-(width - 1)) end
    M.put(t, x, y, shown .. (" "):rep(width - #shown), C.text, bg or C.surface)
    t.setCursorPos(x + #shown, y)
    local event, a = os.pullEvent()
    if event == "char" or event == "paste" then value = value .. a
    elseif event == "key" and a == keys.backspace then value = value:sub(1, -2)
    elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then break
    elseif event == "key" and a == keys.tab then value = nil break
    end
  end
  t.setCursorBlink(false)
  M.shown = {}
  return value
end

-- full screen question with a text field (iOS-like form). returns the text or nil
function M.prompt(title, label, default, hidden, hint)
  local w, h = term.native().getSize()
  local buf = M.buffer(w, h)
  buf.setBackgroundColour(C.bg)
  buf.clear()
  M.statusBar(buf)
  M.put(buf, 1, 2, "\171Cancel", M.accent(), C.bg)
  M.put(buf, w - 3, 2, "Done", M.accent(), C.bg)
  M.put(buf, 2, 3, M.fit(title, w - 2), C.text, C.bg)
  M.put(buf, 3, 5, M.fit((label or ""):upper(), w - 4), C.dim, C.bg)
  M.fill(buf, 2, 6, w - 2, 1, C.surface)
  if hint then
    for i, l in ipairs(M.wrap(hint, w - 4)) do M.put(buf, 3, 7 + i, l, C.dim, C.bg) end
  end
  M.slide(buf, 1)
  local t = term.native()
  -- clicks on Cancel / Done while typing
  local result
  local value = default or ""
  t.setCursorBlink(true)
  while true do
    local shown = hidden and ("*"):rep(#value) or value
    if #shown > w - 5 then shown = shown:sub(-(w - 5)) end
    M.put(t, 3, 6, shown .. (" "):rep(w - 4 - #shown), C.text, C.surface)
    t.setCursorPos(3 + #shown, 6)
    local event, a, b, c = os.pullEvent()
    if event == "char" or event == "paste" then value = value .. a
    elseif event == "key" and a == keys.backspace then value = value:sub(1, -2)
    elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then result = value break
    elseif event == "key" and a == keys.tab then break
    elseif event == "mouse_click" and c == 2 and b <= 7 then break
    elseif event == "mouse_click" and c == 2 and b >= w - 4 then result = value break
    end
  end
  t.setCursorBlink(false)
  M.shown = {}
  M.last = buf
  return result
end

-- banner from the top (notifications). draws over the screen, then restores it
function M.banner(title, text, icon, iconColour)
  local w = term.native().getSize()
  local t = term.native()
  local under = M.last
  local function draw(rows)
    if under then M.shown = {} under.present() end
    if rows <= 0 then return end
    local top = 4 - rows
    for i = 0, 2 do
      local y = top + i
      if y >= 1 then
        M.fill(t, 2, y, w - 2, 1, C.raised)
        if i == 0 then
          if icon then M.put(t, 3, y, icon, M.on(iconColour or M.accent()), M.col(iconColour or M.accent())) end
          M.put(t, icon and (4 + #icon) or 3, y, M.fit(title, w - 8), C.text, C.raised)
        elseif i == 1 then
          M.put(t, 3, y, M.fit(text or "", w - 5), C.dim, C.raised)
        end
      end
    end
  end
  if M.animations then
    for _, r in ipairs({ 1, 2, 3 }) do draw(r) frame() end
  end
  draw(3)
  M.shown = {}
end

function M.unbanner()
  if M.last then M.shown = {} M.last.present() end
end

return M
