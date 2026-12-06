-- slideshow on an advanced monitor (any size, looks best from about 4x3): brand, big clock,
-- footer with time and date. every size is worked out from the monitor it runs on
local config = require("config")
local clock = require("clock")
local pixel = require("pixel")

local CONFIG = {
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

local THEME = {
  text   = { colour = colours.white,     hex = 0xEDEFF2 },
  accent = { colour = colours.lime,      hex = 0x8BC34A },
  panel  = { colour = colours.grey,      hex = 0x161B22 },
  dim    = { colour = colours.lightGrey, hex = 0x6E7681 },
  bg     = { colour = colours.black,     hex = 0x0D1117 },
}

-- sizes in teletext pixels (2x3 per character). the big text scales are picked to fit, these
-- are the proportions around them
local STYLE = {
  fill = 0.85,          -- share of the width/height the big text may take
  footerRows = 6, footerPad = 6, footerDot = 4,
}

local LINE_BOTTOM = "\143"
local H = pixel.FONT_HEIGHT

local monitor, monitorName = require("monitor").get("waiste.display.monitor", "the slideshow")
if waiste then waiste.info.monitor = monitorName end
local width, height, contentRows, footerRows
local ink = {}
local lastRows = {}
local state = { slide = 1 }

local function blinkOn()
  return math.floor(clock.nowMs() / CONFIG.blinkMs) % 2 == 0
end

-- slides

-- largest scale (at least 1) for which size(scale) still fits into w x h
local function fit(w, h, size)
  local scale = 1
  while scale < 40 do
    local sw, sh = size(scale + 1)
    if sw > w or sh > h then break end
    scale = scale + 1
  end
  return scale
end

local function brandLayout(scale)
  local sub = math.max(1, math.floor(scale * 3 / 8))
  local gap = math.max(1, math.floor(scale * 7 / 4))
  local width = math.max(pixel.textWidth(CONFIG.brandTitle, scale, 1), pixel.textWidth(CONFIG.brandSubtitle, sub, 2))
  return width, H * scale + gap + sub + gap + H * sub, sub, gap
end

local function drawBrand(c)
  local ts = fit(c.w * STYLE.fill, c.h * STYLE.fill, brandLayout)
  local width, total, ss, gap = brandLayout(ts)
  local sub = CONFIG.brandSubtitle
  if width > c.w or total > c.h then
    -- tiny monitor: only the title
    pixel.textCentered(c, CONFIG.brandTitle, c.w / 2, math.floor((c.h - H) / 2), 1, 1, ink.text)
    return
  end
  local subWidth = pixel.textWidth(sub, ss, 2)
  local y = math.floor((c.h - total) / 2)
  pixel.textCentered(c, CONFIG.brandTitle, c.w / 2, y, ts, 1, ink.text)
  y = y + H * ts + gap
  pixel.rect(c, math.floor((c.w - subWidth) / 2), y, subWidth, ss, ink.accent)
  y = y + ss + gap
  pixel.textCentered(c, sub, c.w / 2, y, ss, 2, ink.accent)
end

local function clockLayout(scale)
  local date = math.max(1, math.floor(scale * 3 / 10))
  local gap = math.max(1, math.floor(scale * 6 / 5))
  local bar = math.max(1, math.floor(scale * 3 / 10))
  local width = math.max(pixel.textWidth("00:00", scale, 1), pixel.textWidth("WEDNESDAY", date, 1))
  return width, H * scale + gap + bar + gap * 2 + H * date * 2 + gap, date, gap, bar
end

local function drawClock(c)
  local now = clock.date("*t")
  local hours, minutes = ("%02d"):format(now.hour), ("%02d"):format(now.min)
  local s = fit(c.w * STYLE.fill, c.h * STYLE.fill, clockLayout)
  local width, total, ds, gap, barHeight = clockLayout(s)
  local w = pixel.textWidth(hours .. ":" .. minutes, s, 1)
  local x = math.floor((c.w - w) / 2)
  local small = width > c.w or total > c.h   -- tiny monitor: only the time
  local y = math.floor((c.h - (small and H * s or total)) / 2)

  x = pixel.text(c, hours, x, y, s, 1, ink.text)
  x = pixel.text(c, ":", x, y, s, 1, blinkOn() and ink.accent or ink.bg)
  pixel.text(c, minutes, x, y, s, 1, ink.text)
  if small then return end

  -- seconds progress bar under the time
  y = y + H * s + gap
  local barX = math.floor((c.w - w) / 2)
  pixel.rect(c, barX, y, w, barHeight, ink.panel)
  pixel.rect(c, barX, y, math.floor(w * now.sec / 59), barHeight, ink.accent)

  y = y + barHeight + gap * 2
  pixel.textCentered(c, clock.date(CONFIG.weekdayFormat):upper(), c.w / 2, y, ds, 1, ink.accent)
  y = y + H * ds + gap
  pixel.textCentered(c, clock.date(CONFIG.dateFormat), c.w / 2, y, ds, 1, ink.text)
end

local SLIDES = {
  { name = "brand", draw = drawBrand },
  { name = "clock", draw = drawClock, refresh = CONFIG.clockRefresh },
}

-- footer: time left, slide dots center, date right

local function drawFooterLine()
  local line = string.rep(LINE_BOTTOM, width)
  monitor.setCursorPos(1, contentRows + 1)
  monitor.blit(line, string.rep(ink.bg, width), string.rep(ink.accent, width))
end

local function drawFooter(c)
  pixel.clear(c, ink.panel)
  local pad, dot = STYLE.footerPad, STYLE.footerDot
  local time, date = clock.date(CONFIG.timeFormat), clock.date(CONFIG.dateFormat)
  local dotsWidth = #SLIDES * dot * 2 - dot
  -- scale 2 if time, dots and date fit next to each other, else 1, else only the time
  local scale = 2
  local function fits(sc)
    return pad * 2 + pixel.textWidth(time, sc, 1) + pixel.textWidth(date, sc, 1) + dotsWidth + dot * 4 <= c.w
  end
  if not fits(2) then scale = 1 end
  local showRest = fits(scale)
  local y = math.floor((c.h - H * scale) / 2)
  if showRest then
    pixel.text(c, time, pad, y, scale, 1, ink.text)
    pixel.text(c, date, c.w - pad - pixel.textWidth(date, scale, 1), y, scale, 1, ink.text)
    local x = math.floor((c.w - dotsWidth) / 2)
    local dotY = math.floor((c.h - dot) / 2)
    for i = 1, #SLIDES do
      pixel.rect(c, x + (i - 1) * dot * 2, dotY, dot, dot, i == state.slide and ink.accent or ink.dim)
    end
  else
    pixel.textCentered(c, time, c.w / 2, y, scale, 1, ink.text)
  end
end

-- loops

local function wipe(cy)
  if (cy + 1) % CONFIG.wipeRowsPerTick == 0 then sleep(0) end
end

local function showSlide(c, slide)
  local deadline = clock.nowMs() + config.get("waiste.display.slideSeconds") * 1000
  local first = true
  while true do
    pixel.clear(c, ink.bg)
    slide.draw(c)
    pixel.present(monitor, c, 1, lastRows, first and wipe or nil)
    first = false
    local left = (deadline - clock.nowMs()) / 1000
    if left <= 0 then return end
    sleep(slide.refresh and math.min(slide.refresh, left) or left)
  end
end

local function slideshow()
  local c = pixel.canvas(width * 2, contentRows * 3)
  while true do
    for i, slide in ipairs(SLIDES) do
      state.slide = i
      if waiste then waiste.info.summary = ("slide %d/%d %s"):format(i, #SLIDES, slide.name) end
      showSlide(c, slide)
    end
  end
end

local function footerLoop()
  if footerRows == 0 then return os.pullEvent("display_never") end
  local c = pixel.canvas(width * 2, footerRows * 3)
  local cache = {}
  while true do
    drawFooter(c)
    pixel.present(monitor, c, contentRows + 2, cache)
    sleep(CONFIG.footerRefresh)
  end
end

local function setup()
  monitor.setTextScale(config.get("waiste.display.scale"))
  width, height = monitor.getSize()
  -- small monitors (or a big text scale) get no footer, so the slides keep enough room
  footerRows = height >= 14 and STYLE.footerRows or 0
  contentRows = footerRows > 0 and height - footerRows - 1 or height
  for name, entry in pairs(THEME) do
    monitor.setPaletteColour(entry.colour, entry.hex)
    ink[name] = colours.toBlit(entry.colour)
  end
  monitor.setBackgroundColour(THEME.bg.colour)
  monitor.clear()
  if footerRows > 0 then drawFooterLine() end
end

setup()
if waiste then waiste.log(("slideshow on a %dx%d monitor"):format(width, height)) end
parallel.waitForAny(slideshow, footerLoop)
