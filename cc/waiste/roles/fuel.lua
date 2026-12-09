-- fuel price sign, like the tall price pylon at a gas station: Diesel, Gasoline and Crude Oil in
-- LED digits, a new price every Minecraft hour, date and time in the footer. made for a 4 wide,
-- 6 tall advanced monitor, works on any size (and on CC: Infrastructure full-res screens).
--
-- the prices come from the in-game hour alone (no network, no random numbers): every sign in the
-- same world shows the same prices at the same time, also without a modem. two signs can differ
-- for up to a second right when the hour turns.
--
-- settings: waiste.fuel.quality = high (text scale 0.5, the default) or normal (scale 1),
-- waiste.fuel.currency (default $), waiste.fuel.monitor
local config = require("config")
local clock = require("clock")
local infra = require("infra")
local pixel = require("pixel")

local THEME = {
  bg     = { colour = colours.black,     hex = 0x0B0D10 },
  panel  = { colour = colours.grey,      hex = 0x1B2027 },
  text   = { colour = colours.white,     hex = 0xF4F4F4 },
  dim    = { colour = colours.lightGrey, hex = 0x8A929C },
  brand  = { colour = colours.red,       hex = 0xD32F2F },
  stripe = { colour = colours.yellow,    hex = 0xFFC107 },
  led    = { colour = colours.orange,    hex = 0xFFA000 },
  ledOff = { colour = colours.brown,     hex = 0x241F1C },
  green  = { colour = colours.green,     hex = 0x2E9E4F },
  crude  = { colour = colours.purple,    hex = 0x5D4630 },
}

local FUELS = {
  { name = "DIESEL", base = 1.749, swing = 0.09, label = "stripe", labelText = "bg", unit = "/L", decimals = 3 },
  { name = "GASOLINE", base = 1.829, swing = 0.09, label = "green", labelText = "text", unit = "/L", decimals = 3 },
  { name = "CRUDE OIL", base = 78.40, swing = 0.14, label = "crude", labelText = "text", unit = "/BBL", decimals = 2 },
}

local H = pixel.FONT_HEIGHT

-- prices

-- the in-game hour since the world began: tick 0 of day 0 is 06:00
local function worldHour()
  local day, time = os.day("ingame"), os.time("ingame")
  return day * 24 + (math.floor(time) - 6) % 24, math.floor(time), day
end

-- a number from 0 to 1 that only depends on n and salt: the same on every computer
local function noise(n, salt)
  local x = (n * 7919 + salt * 104729 + 12345) % 2147483647
  for _ = 1, 3 do x = (x * 48271) % 2147483647 end
  return x / 2147483647
end

-- the market moves slowly (6 hour trend), each fuel jitters every hour on top
local function trend(hour)
  local block, f = math.floor(hour / 6), (hour % 6) / 6
  return (noise(block, 0) * (1 - f) + noise(block + 1, 0) * f) * 2 - 1
end

local function priceOf(i, hour)
  local fuel = FUELS[i]
  local p = fuel.base * (1 + fuel.swing * (0.65 * trend(hour) + 0.35 * (noise(hour, i) * 2 - 1)))
  if fuel.decimals == 3 then
    return math.floor(p * 100) / 100 + 0.009      -- gas stations end on 9 tenths of a cent
  end
  return math.floor(p * 100 + 0.5) / 100
end

-- drawing

local monitor, monitorName, monitorKind = require("monitor").get("waiste.fuel.monitor", "the fuel prices", { fullres = true })
local fullres = monitorKind == "fullres"
local palette, ink = {}, {}
local width, height, contentRows, footerRows, footerText
if waiste then waiste.info.monitor = monitorName end

-- largest scale (1..40) with size(scale) inside w x h; 0 if not even 1 fits
local function fit(w, h, size)
  local scale = 0
  while scale < 40 do
    local sw, sh = size(scale + 1)
    if sw > w or sh > h then break end
    scale = scale + 1
  end
  return scale
end

-- seven segment digits
local SEGMENTS = {
  ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abged", ["3"] = "abgcd", ["4"] = "fgbc",
  ["5"] = "afgcd", ["6"] = "afgedc", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcdfg",
}

local function segDigit(c, x, y, dw, t, h2, digit, on, off)
  local lit = SEGMENTS[digit] or ""
  local parts = {
    a = { x + t, y, dw - 2 * t, t },
    b = { x + dw - t, y + t, t, h2 },
    c = { x + dw - t, y + 2 * t + h2, t, h2 },
    d = { x + t, y + 2 * t + 2 * h2, dw - 2 * t, t },
    e = { x, y + 2 * t + h2, t, h2 },
    f = { x, y + t, t, h2 },
    g = { x + t, y + t + h2, dw - 2 * t, t },
  }
  for name, r in pairs(parts) do
    local colour = lit:find(name, 1, true) and on or off
    if colour then pixel.rect(c, r[1], r[2], r[3], r[4], colour) end
  end
end

-- LED geometry for a digit height: digit width, thickness, half height
local function geometry(dh)
  local t = math.max(1, math.floor(dh / 9))
  local h2 = math.floor((dh - 3 * t) / 2)
  local dw = math.max(3, math.floor(dh * 0.55))
  return dw, t, h2, 3 * t + 2 * h2
end

-- width of an LED number: digits, dot, and the small superscript digit
local function ledWidth(main, sup, dh)
  local dw, t = geometry(dh)
  local gap = math.max(1, t)
  local w = 0
  for i = 1, #main do
    local ch = main:sub(i, i)
    w = w + (ch == "." and 2 * t or dw) + gap
  end
  if sup then
    local sdw = geometry(math.floor(dh * 0.5))
    w = w + sdw + gap
  end
  return w - gap
end

local function drawLed(c, x, y, main, sup, dh, on, off)
  local dw, t, h2, realH = geometry(dh)
  local gap = math.max(1, t)
  for i = 1, #main do
    local ch = main:sub(i, i)
    if ch == "." then
      pixel.rect(c, x, y + realH - t, 2 * t, t, on or off)
      x = x + 2 * t + gap
    else
      segDigit(c, x, y, dw, t, h2, ch, on, off)
      x = x + dw + gap
    end
  end
  if sup then
    local sdw, st, sh2 = geometry(math.floor(dh * 0.5))
    segDigit(c, x, y, sdw, st, sh2, sup, on, off)
  end
end

-- small triangle: up (red) or down (green), a dash when the price stayed
local function drawTrend(c, x, y, size, dir)
  if dir == 0 then
    pixel.rect(c, x, y + math.floor(size / 2), size, math.max(1, math.floor(size / 5)), ink.dim)
    return
  end
  local colour = dir > 0 and ink.brand or ink.green
  local rows = math.ceil(size / 2)
  for r = 0, rows - 1 do
    local yy = dir > 0 and (y + r) or (y + rows - 1 - r)
    pixel.rect(c, x + rows - 1 - r, yy, 2 * r + 1, 1, colour)
  end
end

local function priceText(i, p)
  if FUELS[i].decimals == 3 then
    local s = ("%.3f"):format(p)
    return s:sub(1, -2), s:sub(-1)
  end
  return ("%.2f"):format(p), nil
end

-- on a teletext sign a char cell is 2x3 pixels and holds only two colours, so
-- colour edges have to land on cell edges or they smear
local function snapY(v) if fullres then return v end return math.floor(v / 3 + 0.5) * 3 end
local function snapX(v) if fullres then return v end return math.floor(v / 2 + 0.5) * 2 end

local function drawPanel(c, x, y, w, h, i, price, before, lit)
  local fuel = FUELS[i]
  local currency = config.get("waiste.fuel.currency") or "$"
  pixel.rect(c, x, y, w, h, ink.panel)
  local pad = math.max(1, math.floor(math.min(w, h) / 16))
  -- label strip: name left, unit right
  local unit = currency .. fuel.unit
  local ls = math.max(1, fit(w - 3 * pad, math.floor(h * 0.3), function(s)
    return pixel.textWidth(fuel.name, s, 1) + pixel.textWidth(unit, s, 1) + 2 * pad * s, H * s + 2 * pad
  end))
  local lh = H * ls + 2 * pad
  if not fullres then lh = math.ceil(lh / 3) * 3 end
  local ty = y + math.floor((lh - H * ls) / 2)
  pixel.rect(c, x, y, w, lh, ink[fuel.label])
  pixel.text(c, fuel.name, x + pad + 1, ty, ls, 1, ink[fuel.labelText])
  if pixel.textWidth(fuel.name, ls, 1) + pixel.textWidth(unit, ls, 1) + 3 * pad + 4 <= w then
    pixel.text(c, unit, x + w - pad - 1 - pixel.textWidth(unit, ls, 1), ty, ls, 1, ink[fuel.labelText])
  end
  -- LED price, as big as fits next to the trend arrow
  local main, sup = priceText(i, price)
  local ah = h - lh - 2 * pad
  local aw = w - 2 * pad
  local dh = 5
  for size = ah, 5, -1 do
    local _, _, _, realH = geometry(size)
    local arrow = math.max(3, math.floor(size * 0.35))
    if realH <= ah and ledWidth(main, sup, size) + arrow + 2 * pad <= aw then dh = size break end
  end
  local _, _, _, realH = geometry(dh)
  local arrow = math.max(3, math.floor(dh * 0.35))
  local total = ledWidth(main, sup, dh) + arrow + 2 * pad
  local lx = x + pad + math.floor((aw - total) / 2)
  local ly = y + lh + pad + math.floor((ah - realH) / 2)
  -- unlit "ghost" segments only where there are pixels enough to keep them apart
  local ghost = (fullres or dh >= 18) and ink.ledOff or nil
  drawLed(c, lx, ly, main, sup, dh, lit and ink.led or nil, ghost)
  local dir = price > before + 1e-9 and 1 or price < before - 1e-9 and -1 or 0
  drawTrend(c, lx + total - arrow, ly + realH - arrow, arrow, dir)
end

local function drawContent(c, hour, mcHour, day, lit)
  pixel.clear(c, ink.bg)
  local W, Hh = c.w, c.h
  local m = math.max(2, math.floor(math.min(W, Hh) / 40))
  local columns = W > Hh * 1.3
  -- header: red band with the brand, a yellow stripe below
  local hh = snapY(math.max(H + 4, math.floor(Hh * (columns and 0.2 or 0.14))))
  pixel.rect(c, 0, 0, W, hh, ink.brand)
  local stripe = fullres and math.max(1, math.floor(hh / 10)) or 3
  pixel.rect(c, 0, hh, W, stripe, ink.stripe)
  local ts = math.max(1, fit(W - 4 * m, hh - 2, function(s) return pixel.textWidth("WAISTE", s, 1), H * s end))
  local sub = "FUEL"
  local ss = math.max(1, math.floor(ts / 2))
  local both = H * ts + H * ss + ss * 2 <= hh - 2
  if both then
    local y = math.floor((hh - H * ts - H * ss - ss * 2) / 2)
    pixel.textCentered(c, "WAISTE", W / 2, y, ts, 1, ink.text)
    pixel.textCentered(c, sub, W / 2, y + H * ts + ss * 2, ss, 2, ink.stripe)
  else
    ts = math.max(1, fit(W - 4 * m, hh - 2, function(s) return pixel.textWidth("WAISTE " .. sub, s, 1), H * s end))
    pixel.textCentered(c, "WAISTE " .. sub, W / 2, math.floor((hh - H * ts) / 2), ts, 1, ink.text)
  end
  local y = snapY(hh + stripe + m)
  -- which hour the prices are for
  local info = ("PRICES %02d:00  DAY %d"):format(mcHour, day)
  if pixel.textWidth(info, 1, 1) + 2 * m <= W and Hh - y > 40 then
    pixel.textCentered(c, info, W / 2, y, 1, 1, ink.dim)
    y = snapY(y + H + m)
  end
  -- the three price panels
  local areaH = Hh - y - m
  for i = 1, #FUELS do
    local p, before = priceOf(i, hour), priceOf(i, hour - 1)
    if columns then
      local x0 = snapX(m + (i - 1) * (W - m) / #FUELS)
      local x1 = snapX(m + i * (W - m) / #FUELS) - m
      drawPanel(c, x0, y, x1 - x0, areaH, i, p, before, lit)
    else
      local y0 = snapY(y + (i - 1) * (areaH + m) / #FUELS)
      local y1 = snapY(y + i * (areaH + m) / #FUELS) - (fullres and m or 3)
      local mx = snapX(m)
      drawPanel(c, mx, y0, W - 2 * mx, y1 - y0, i, p, before, lit)
    end
  end
end

-- footer: date and time, (c) Waiste Industries
local function footerLines()
  local now = clock.date("%d.%m.%Y  %H:%M:%S")
  local copy = "(C) WAISTE INDUSTRIES"
  return now, copy
end

local function drawFooter(c)
  pixel.clear(c, ink.panel)
  pixel.rect(c, 0, 0, c.w, 1, ink.brand)
  local now, copy = footerLines()
  local pad = 3
  local oneLine = now .. "   " .. copy
  if pixel.textWidth(oneLine, 1, 1) + 2 * pad <= c.w and c.h < 2 * H + 3 * pad then
    pixel.text(c, now, pad, math.floor((c.h - H) / 2) + 1, 1, 1, ink.text)
    pixel.text(c, copy, c.w - pad - pixel.textWidth(copy, 1, 1), math.floor((c.h - H) / 2) + 1, 1, 1, ink.dim)
    return
  end
  local s = math.max(1, fit(c.w - 2 * pad, math.floor((c.h - 3 * pad) / 2), function(sc)
    return math.max(pixel.textWidth(now, sc, 1), pixel.textWidth(copy, sc, 1)), H * sc
  end))
  local gap = math.floor((c.h - 2 * H * s) / 3)
  pixel.textCentered(c, now, c.w / 2, gap + 1, s, 1, ink.text)
  pixel.textCentered(c, copy, c.w / 2, 2 * gap + H * s, s, 1, ink.dim)
end

local function present(c, firstRow, cache)
  if fullres then
    infra.blitCanvas(monitor, c, palette, 1, (firstRow - 1) * 3 + 1, 1, cache)
  else
    pixel.present(monitor, c, firstRow, cache)
  end
end

local function setup()
  if fullres then
    local sw, sh = monitor.getSize()
    width, height = math.floor(sw / 2), math.floor(sh / 3)
  else
    monitor.setTextScale(config.get("waiste.fuel.quality") == "normal" and 1 or 0.5)
    width, height = monitor.getSize()
  end
  -- the footer: two lines of text (one on a wide, low sign), none on a tiny one
  local wide = pixel.textWidth("00.00.0000  00:00:00   (C) WAISTE INDUSTRIES", 1, 1) + 6 <= width * 2
  footerRows = height >= 20 and (wide and 4 or 8) or 0
  -- two lines of pixel text need about 22 font cells across; narrower signs
  -- (normal quality) get a plain-text footer instead
  local twoLines = pixel.textWidth("(C) WAISTE INDUSTRIES", 1, 1) + 6 <= width * 2
  footerText = not fullres and not wide and not twoLines
  if footerText then footerRows = height >= 12 and 3 or 0 end
  contentRows = height - footerRows
  for name, entry in pairs(THEME) do
    if not fullres then monitor.setPaletteColour(entry.colour, entry.hex) end
    palette[colours.toBlit(entry.colour)] = entry.hex
    ink[name] = colours.toBlit(entry.colour)
  end
  if fullres then monitor.clear(THEME.bg.hex) else
    monitor.setBackgroundColour(THEME.bg.colour)
    monitor.clear()
  end
end

local function summary(hour)
  local parts = {}
  for i, fuel in ipairs(FUELS) do
    parts[#parts + 1] = fuel.name:lower() .. " " .. table.concat({ priceText(i, priceOf(i, hour)) })
  end
  local text = table.concat(parts, ", ")
  if waiste then waiste.info.summary = text end
  return text
end

local function signLoop()
  local c = pixel.canvas(width * 2, contentRows * 3)
  local cache = {}
  local shown
  while true do
    local hour, mcHour, day = worldHour()
    if hour ~= shown then
      -- new prices: the LEDs flicker a few times, like a sign being set
      if shown then
        for k = 1, 6 do
          drawContent(c, hour, mcHour, day, k % 2 == 0)
          present(c, 1, cache)
          sleep(0.15)
        end
      end
      drawContent(c, hour, mcHour, day, true)
      present(c, 1, cache)
      shown = hour
      local text = summary(hour)
      if waiste and waiste.log then waiste.log("prices: " .. text) end
    end
    sleep(1)
  end
end

local function textFooter()
  -- normal quality: the pixel font is too wide, so the footer is real text
  local now, copy = footerLines()
  local function line(y, text, fg)
    if #text > width then text = text:sub(1, width) end
    local left = math.floor((width - #text) / 2)
    text = (" "):rep(left) .. text .. (" "):rep(width - #text - left)
    monitor.setCursorPos(1, y)
    monitor.blit(text, (fg):rep(width), (ink.panel):rep(width))
  end
  monitor.setCursorPos(1, contentRows + 1)
  -- a thin red line along the top (teletext char: top two pixels)
  monitor.blit(("\131"):rep(width), (ink.brand):rep(width), (ink.panel):rep(width))
  line(contentRows + 2, now, ink.text)
  line(contentRows + 3, copy:gsub("WAISTE INDUSTRIES", width >= 22 and "Waiste Industries" or "Waiste"), ink.dim)
end

local function footerLoop()
  if footerRows == 0 then return os.pullEvent("fuel_never") end
  if footerText then
    while true do textFooter() sleep(1) end
  end
  local c = pixel.canvas(width * 2, footerRows * 3)
  local cache = {}
  while true do
    drawFooter(c)
    present(c, contentRows + 1, cache)
    sleep(1)
  end
end

local function screenLoop()
  -- what this computer's own screen shows
  while true do
    local w = term.getSize()
    term.setBackgroundColour(colours.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setTextColour(colours.orange)
    print("FUEL PRICES")
    term.setTextColour(colours.white)
    print(("on %s, %dx%d, %s quality"):format(monitorName or "?", width, height,
      fullres and "true colour" or (config.get("waiste.fuel.quality") == "normal" and "normal" or "high")))
    local hour, mcHour, day = worldHour()
    print(("hour %02d:00, day %d"):format(mcHour, day))
    print("")
    for i, fuel in ipairs(FUELS) do
      local main, sup = priceText(i, priceOf(i, hour))
      print(("%-10s %s%s %s%s"):format(fuel.name, main, sup or "", config.get("waiste.fuel.currency") or "$", fuel.unit))
    end
    print("")
    term.setTextColour(colours.lightGrey)
    for _, line in ipairs({ "same prices on every sign in this", "world, a new price every hour.",
      "set waiste.fuel.quality normal", "for text scale 1" }) do print(line:sub(1, w)) end
    sleep(5)
  end
end

setup()
if waiste then waiste.log(("fuel prices on a %dx%d monitor"):format(width, height)) end
parallel.waitForAny(signLoop, footerLoop, screenLoop)
