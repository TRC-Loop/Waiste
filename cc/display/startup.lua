-- waiste industries display: brand and big clock slides, footer clock
local CONFIG = {
  textScale = 0.5,
  slideSeconds = 6,
  wipeRowsPerTick = 4,
  clockRefresh = 0.25,
  footerRefresh = 0.5,
  blinkMs = 500,
  brandTitle = "WAISTE",
  brandSubtitle = "INDUSTRIES",
  timeFormat = "%H:%M:%S",
  dateFormat = "%d.%m.%Y",
  weekdayFormat = "%A",
}

-- palette slots get remapped to these colours
local THEME = {
  text   = { colour = colours.white,     hex = 0xEDEFF2 },
  accent = { colour = colours.lime,      hex = 0x8BC34A },
  panel  = { colour = colours.grey,      hex = 0x161B22 },
  dim    = { colour = colours.lightGrey, hex = 0x6E7681 },
  bg     = { colour = colours.black,     hex = 0x0D1117 },
}

-- sizes in teletext pixels (2x3 per character)
local STYLE = {
  brandScale = 8,
  brandSubScale = 3,
  brandGap = 14,
  clockScale = 10,
  clockBar = 3,
  clockGap = 12,
  dateScale = 3,
  footerRows = 6,
  footerScale = 2,
  footerPad = 6,
  footerDot = 4,
}

local GLYPH = { lineBottom = "\143" }
local BIT = { 1, 2, 4, 8, 16 }

-- 5x7 pixel font, each string is one row
local FONT = {
  A = { "01110", "10001", "10001", "11111", "10001", "10001", "10001" },
  B = { "11110", "10001", "10001", "11110", "10001", "10001", "11110" },
  C = { "01110", "10001", "10000", "10000", "10000", "10001", "01110" },
  D = { "11110", "10001", "10001", "10001", "10001", "10001", "11110" },
  E = { "11111", "10000", "10000", "11110", "10000", "10000", "11111" },
  F = { "11111", "10000", "10000", "11110", "10000", "10000", "10000" },
  G = { "01110", "10001", "10000", "10111", "10001", "10001", "01111" },
  H = { "10001", "10001", "10001", "11111", "10001", "10001", "10001" },
  I = { "01110", "00100", "00100", "00100", "00100", "00100", "01110" },
  J = { "00111", "00010", "00010", "00010", "00010", "10010", "01100" },
  K = { "10001", "10010", "10100", "11000", "10100", "10010", "10001" },
  L = { "10000", "10000", "10000", "10000", "10000", "10000", "11111" },
  M = { "10001", "11011", "10101", "10101", "10001", "10001", "10001" },
  N = { "10001", "10001", "11001", "10101", "10011", "10001", "10001" },
  O = { "01110", "10001", "10001", "10001", "10001", "10001", "01110" },
  P = { "11110", "10001", "10001", "11110", "10000", "10000", "10000" },
  Q = { "01110", "10001", "10001", "10001", "10101", "10010", "01101" },
  R = { "11110", "10001", "10001", "11110", "10100", "10010", "10001" },
  S = { "01111", "10000", "10000", "01110", "00001", "00001", "11110" },
  T = { "11111", "00100", "00100", "00100", "00100", "00100", "00100" },
  U = { "10001", "10001", "10001", "10001", "10001", "10001", "01110" },
  V = { "10001", "10001", "10001", "10001", "10001", "01010", "00100" },
  W = { "10001", "10001", "10001", "10101", "10101", "10101", "01010" },
  X = { "10001", "10001", "01010", "00100", "01010", "10001", "10001" },
  Y = { "10001", "10001", "01010", "00100", "00100", "00100", "00100" },
  Z = { "11111", "00001", "00010", "00100", "01000", "10000", "11111" },
  ["0"] = { "01110", "10001", "10001", "10001", "10001", "10001", "01110" },
  ["1"] = { "00100", "01100", "00100", "00100", "00100", "00100", "01110" },
  ["2"] = { "01110", "10001", "00001", "00010", "00100", "01000", "11111" },
  ["3"] = { "11111", "00010", "00100", "00010", "00001", "10001", "01110" },
  ["4"] = { "00010", "00110", "01010", "10010", "11111", "00010", "00010" },
  ["5"] = { "11111", "10000", "11110", "00001", "00001", "10001", "01110" },
  ["6"] = { "00110", "01000", "10000", "11110", "10001", "10001", "01110" },
  ["7"] = { "11111", "00001", "00010", "00100", "01000", "01000", "01000" },
  ["8"] = { "01110", "10001", "10001", "01110", "10001", "10001", "01110" },
  ["9"] = { "01110", "10001", "10001", "01111", "00001", "00010", "01100" },
  [":"] = { "00", "11", "11", "00", "11", "11", "00" },
  ["."] = { "0", "0", "0", "0", "0", "0", "1" },
  ["-"] = { "000", "000", "000", "111", "000", "000", "000" },
  [" "] = { "000", "000", "000", "000", "000", "000", "000" },
}
local FONT_HEIGHT = 7

local monitor = peripheral.find("monitor") or error("no monitor attached", 0)

local width, height, contentRows
local ink = {}
local lastRows = {}
local state = { slide = 1, slideCount = 0 }

-- helpers

local function nowMs()
  return os.epoch("utc")
end

local function blinkOn()
  return math.floor(nowMs() / CONFIG.blinkMs) % 2 == 0
end

-- canvas, one blit colour char per pixel

local function newCanvas(w, h)
  return { w = w, h = h, px = {} }
end

local function clearCanvas(c, colour)
  local px = c.px
  for i = 1, c.w * c.h do px[i] = colour end
end

local function fillRect(c, x, y, w, h, colour)
  local x0, x1 = math.max(0, math.floor(x)), math.min(c.w - 1, math.floor(x + w - 1))
  local y0, y1 = math.max(0, math.floor(y)), math.min(c.h - 1, math.floor(y + h - 1))
  for yy = y0, y1 do
    local row = yy * c.w + 1
    for xx = x0, x1 do c.px[row + xx] = colour end
  end
end

-- text

local function glyphOf(ch)
  return FONT[ch] or FONT[" "]
end

local function textWidth(s, scale, spacing)
  if #s == 0 then return 0 end
  local w = 0
  for i = 1, #s do w = w + #glyphOf(s:sub(i, i))[1] end
  return (w + (#s - 1) * spacing) * scale
end

local function drawText(c, s, x, y, scale, spacing, colour)
  for i = 1, #s do
    local glyph = glyphOf(s:sub(i, i))
    for gy, row in ipairs(glyph) do
      for gx = 1, #row do
        if row:sub(gx, gx) == "1" then
          fillRect(c, x + (gx - 1) * scale, y + (gy - 1) * scale, scale, scale, colour)
        end
      end
    end
    x = x + (#glyph[1] + spacing) * scale
  end
  return x
end

local function drawTextCentered(c, s, cx, y, scale, spacing, colour)
  local x = math.floor(cx - textWidth(s, scale, spacing) / 2)
  return drawText(c, s, x, y, scale, spacing, colour)
end

-- teletext output, 2x3 pixels per character, unchanged rows are skipped

local function encodeRow(c, cy)
  local text, fg, bg = {}, {}, {}
  local w, px = c.w, c.px
  for cx = 0, c.w / 2 - 1 do
    local base = cy * 3 * w + cx * 2 + 1
    local p = { px[base], px[base + 1], px[base + w], px[base + w + 1], px[base + 2 * w], px[base + 2 * w + 1] }
    local back, front, bits = p[6], p[6], 0
    for k = 1, 5 do
      if p[k] ~= back then
        bits = bits + BIT[k]
        if front == back then front = p[k] end
      end
    end
    text[#text + 1] = string.char(128 + bits)
    fg[#fg + 1] = front
    bg[#bg + 1] = back
  end
  return table.concat(text), table.concat(fg), table.concat(bg)
end

local function present(c, firstRow, cache, wipe)
  for cy = 0, c.h / 3 - 1 do
    local t, f, b = encodeRow(c, cy)
    local key = t .. f .. b
    if cache[cy] ~= key then
      cache[cy] = key
      monitor.setCursorPos(1, firstRow + cy)
      monitor.blit(t, f, b)
    end
    if wipe and (cy + 1) % CONFIG.wipeRowsPerTick == 0 then sleep(0) end
  end
end

-- slides

local function drawBrand(c)
  local title, sub = CONFIG.brandTitle, CONFIG.brandSubtitle
  local ts, ss = STYLE.brandScale, STYLE.brandSubScale
  local subWidth = textWidth(sub, ss, 2)
  local total = FONT_HEIGHT * ts + STYLE.brandGap + ss + STYLE.brandGap + FONT_HEIGHT * ss
  local y = math.floor((c.h - total) / 2)
  drawTextCentered(c, title, c.w / 2, y, ts, 1, ink.text)
  y = y + FONT_HEIGHT * ts + STYLE.brandGap
  fillRect(c, math.floor((c.w - subWidth) / 2), y, subWidth, ss, ink.accent)
  y = y + ss + STYLE.brandGap
  drawTextCentered(c, sub, c.w / 2, y, ss, 2, ink.accent)
end

local function drawClock(c)
  local now = os.date("*t")
  local hours, minutes = string.format("%02d", now.hour), string.format("%02d", now.min)
  local s, ds = STYLE.clockScale, STYLE.dateScale
  local full = hours .. ":" .. minutes
  local w = textWidth(full, s, 1)
  local total = FONT_HEIGHT * s + STYLE.clockGap + STYLE.clockBar + STYLE.clockGap * 2 + FONT_HEIGHT * ds * 2 + STYLE.clockGap
  local x = math.floor((c.w - w) / 2)
  local y = math.floor((c.h - total) / 2)

  x = drawText(c, hours, x, y, s, 1, ink.text)
  x = drawText(c, ":", x, y, s, 1, blinkOn() and ink.accent or ink.bg)
  drawText(c, minutes, x, y, s, 1, ink.text)

  -- seconds progress bar under the time
  y = y + FONT_HEIGHT * s + STYLE.clockGap
  local barX = math.floor((c.w - w) / 2)
  fillRect(c, barX, y, w, STYLE.clockBar, ink.panel)
  fillRect(c, barX, y, math.floor(w * now.sec / 59), STYLE.clockBar, ink.accent)

  y = y + STYLE.clockBar + STYLE.clockGap * 2
  drawTextCentered(c, os.date(CONFIG.weekdayFormat):upper(), c.w / 2, y, ds, 1, ink.accent)
  y = y + FONT_HEIGHT * ds + STYLE.clockGap
  drawTextCentered(c, os.date(CONFIG.dateFormat), c.w / 2, y, ds, 1, ink.text)
end

local SLIDES = {
  { draw = drawBrand },
  { draw = drawClock, refresh = CONFIG.clockRefresh },
}

-- footer: time left, slide dots center, date right, drawn with the pixel font

local function drawFooterLine()
  local line = string.rep(GLYPH.lineBottom, width)
  monitor.setCursorPos(1, contentRows + 1)
  monitor.blit(line, string.rep(ink.bg, width), string.rep(ink.accent, width))
end

local function drawFooter(c)
  clearCanvas(c, ink.panel)
  local scale, pad, dot = STYLE.footerScale, STYLE.footerPad, STYLE.footerDot
  local y = math.floor((c.h - FONT_HEIGHT * scale) / 2)
  drawText(c, os.date(CONFIG.timeFormat), pad, y, scale, 1, ink.text)
  local date = os.date(CONFIG.dateFormat)
  drawText(c, date, c.w - pad - textWidth(date, scale, 1), y, scale, 1, ink.text)
  local dotsWidth = state.slideCount * dot * 2 - dot
  local x = math.floor((c.w - dotsWidth) / 2)
  local dotY = math.floor((c.h - dot) / 2)
  for i = 1, state.slideCount do
    fillRect(c, x + (i - 1) * dot * 2, dotY, dot, dot, i == state.slide and ink.accent or ink.dim)
  end
end

-- loops

local function showSlide(c, slide)
  local deadline = nowMs() + CONFIG.slideSeconds * 1000
  local first = true
  while true do
    clearCanvas(c, ink.bg)
    slide.draw(c)
    present(c, 1, lastRows, first)
    first = false
    local left = (deadline - nowMs()) / 1000
    if left <= 0 then return end
    sleep(slide.refresh and math.min(slide.refresh, left) or left)
  end
end

local function slideshow()
  local c = newCanvas(width * 2, contentRows * 3)
  while true do
    for i, slide in ipairs(SLIDES) do
      state.slide = i
      showSlide(c, slide)
    end
  end
end

local function footerLoop()
  local c = newCanvas(width * 2, STYLE.footerRows * 3)
  local cache = {}
  while true do
    drawFooter(c)
    present(c, contentRows + 2, cache, false)
    sleep(CONFIG.footerRefresh)
  end
end

local function setup()
  monitor.setTextScale(CONFIG.textScale)
  width, height = monitor.getSize()
  contentRows = height - STYLE.footerRows - 1
  for name, entry in pairs(THEME) do
    monitor.setPaletteColour(entry.colour, entry.hex)
    ink[name] = colours.toBlit(entry.colour)
  end
  monitor.setBackgroundColour(THEME.bg.colour)
  monitor.clear()
  drawFooterLine()
  state.slideCount = #SLIDES
end

setup()
parallel.waitForAny(slideshow, footerLoop)
