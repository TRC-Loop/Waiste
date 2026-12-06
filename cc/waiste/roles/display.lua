-- slideshow on an advanced monitor (built for 8x6): brand, big clock, footer with time and date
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

-- sizes in teletext pixels (2x3 per character)
local STYLE = {
  brandScale = 8, brandSubScale = 3, brandGap = 14,
  clockScale = 10, clockBar = 3, clockGap = 12, dateScale = 3,
  footerRows = 6, footerScale = 2, footerPad = 6, footerDot = 4,
}

local LINE_BOTTOM = "\143"
local H = pixel.FONT_HEIGHT

local monitor, monitorName = require("monitor").get("waiste.display.monitor", "the slideshow")
if waiste then waiste.info.monitor = monitorName end
local width, height, contentRows
local ink = {}
local lastRows = {}
local state = { slide = 1 }

local function blinkOn()
  return math.floor(clock.nowMs() / CONFIG.blinkMs) % 2 == 0
end

-- slides

local function drawBrand(c)
  local title, sub = CONFIG.brandTitle, CONFIG.brandSubtitle
  local ts, ss = STYLE.brandScale, STYLE.brandSubScale
  local subWidth = pixel.textWidth(sub, ss, 2)
  local total = H * ts + STYLE.brandGap + ss + STYLE.brandGap + H * ss
  local y = math.floor((c.h - total) / 2)
  pixel.textCentered(c, title, c.w / 2, y, ts, 1, ink.text)
  y = y + H * ts + STYLE.brandGap
  pixel.rect(c, math.floor((c.w - subWidth) / 2), y, subWidth, ss, ink.accent)
  y = y + ss + STYLE.brandGap
  pixel.textCentered(c, sub, c.w / 2, y, ss, 2, ink.accent)
end

local function drawClock(c)
  local now = clock.date("*t")
  local hours, minutes = ("%02d"):format(now.hour), ("%02d"):format(now.min)
  local s, ds = STYLE.clockScale, STYLE.dateScale
  local w = pixel.textWidth(hours .. ":" .. minutes, s, 1)
  local total = H * s + STYLE.clockGap + STYLE.clockBar + STYLE.clockGap * 2 + H * ds * 2 + STYLE.clockGap
  local x = math.floor((c.w - w) / 2)
  local y = math.floor((c.h - total) / 2)

  x = pixel.text(c, hours, x, y, s, 1, ink.text)
  x = pixel.text(c, ":", x, y, s, 1, blinkOn() and ink.accent or ink.bg)
  pixel.text(c, minutes, x, y, s, 1, ink.text)

  -- seconds progress bar under the time
  y = y + H * s + STYLE.clockGap
  local barX = math.floor((c.w - w) / 2)
  pixel.rect(c, barX, y, w, STYLE.clockBar, ink.panel)
  pixel.rect(c, barX, y, math.floor(w * now.sec / 59), STYLE.clockBar, ink.accent)

  y = y + STYLE.clockBar + STYLE.clockGap * 2
  pixel.textCentered(c, clock.date(CONFIG.weekdayFormat):upper(), c.w / 2, y, ds, 1, ink.accent)
  y = y + H * ds + STYLE.clockGap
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
  local scale, pad, dot = STYLE.footerScale, STYLE.footerPad, STYLE.footerDot
  local y = math.floor((c.h - H * scale) / 2)
  pixel.text(c, clock.date(CONFIG.timeFormat), pad, y, scale, 1, ink.text)
  local date = clock.date(CONFIG.dateFormat)
  pixel.text(c, date, c.w - pad - pixel.textWidth(date, scale, 1), y, scale, 1, ink.text)
  local dotsWidth = #SLIDES * dot * 2 - dot
  local x = math.floor((c.w - dotsWidth) / 2)
  local dotY = math.floor((c.h - dot) / 2)
  for i = 1, #SLIDES do
    pixel.rect(c, x + (i - 1) * dot * 2, dotY, dot, dot, i == state.slide and ink.accent or ink.dim)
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
  local c = pixel.canvas(width * 2, STYLE.footerRows * 3)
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
  contentRows = height - STYLE.footerRows - 1
  for name, entry in pairs(THEME) do
    monitor.setPaletteColour(entry.colour, entry.hex)
    ink[name] = colours.toBlit(entry.colour)
  end
  monitor.setBackgroundColour(THEME.bg.colour)
  monitor.clear()
  drawFooterLine()
end

setup()
if waiste then waiste.log(("slideshow on a %dx%d monitor"):format(width, height)) end
parallel.waitForAny(slideshow, footerLoop)
