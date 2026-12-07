-- random noise on every CC: Infrastructure LED panel and full-res screen on this computer's
-- network. keys on this computer change it live (and save it):
--   c / g / b   colour, greyscale, black and white
--   + / -       faster / slower
--   ] / [       bigger / smaller pixels
-- settings: waiste.noise.mode, waiste.noise.interval (seconds), waiste.noise.pixel (screen pixels
-- per noise pixel), waiste.noise.screens ("all" or names like led_panel_0,led_panel_1)
local config = require("config")
local infra = require("infra")

local MODES = { c = "colour", g = "grey", b = "bw" }
local frames = 0

local function settings()
  local mode = config.get("waiste.noise.mode") or "colour"
  if mode ~= "colour" and mode ~= "grey" and mode ~= "bw" then mode = "colour" end
  local interval = math.max(0.05, tonumber(config.get("waiste.noise.interval")) or 0.2)
  local size = math.max(1, math.floor(tonumber(config.get("waiste.noise.pixel")) or 1))
  return mode, interval, size
end

local function targets()
  local wanted = config.get("waiste.noise.screens") or "all"
  if wanted == "all" then return infra.screens() end
  local list = {}
  for name in wanted:gmatch("[^,%s]+") do
    if peripheral.getType(name) == "led_panel" or peripheral.getType(name) == "fullres_screen" then list[#list + 1] = name end
  end
  return list
end

local char, random = string.char, math.random

local function pixel(mode)
  if mode == "colour" then return char(random(0, 255), random(0, 255), random(0, 255)) end
  if mode == "grey" then local v = random(0, 255) return char(v, v, v) end
  local v = random(0, 1) * 255
  return char(v, v, v)
end

local function draw(screen, mode, size)
  local w, h = screen.getSize()
  local cols, rows = math.ceil(w / size), math.ceil(h / size)
  for row = 0, rows - 1 do
    local parts = {}
    for col = 1, cols do parts[col] = pixel(mode):rep(size) end
    local line = table.concat(parts):sub(1, w * 3)
    local height = math.min(size, h - row * size)
    screen.blit(1, row * size + 1, w, line:rep(height))
    if row % 32 == 31 then sleep(0) end
  end
end

local function status(names)
  local mode, interval, size = settings()
  term.setBackgroundColour(colours.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setTextColour(colours.lime)
  print("NOISE")
  term.setTextColour(colours.white)
  print(("mode %s, every %.2fs, pixel size %d"):format(mode, interval, size))
  print(("%d screens, %d frames"):format(#names, frames))
  term.setTextColour(colours.lightGrey)
  if #names == 0 then print("no LED panel or full-res screen found (CC: Infrastructure)") end
  print("")
  print("c/g/b  colour, grey, black+white")
  print("+/-    faster, slower")
  print("]/[    bigger, smaller pixels")
  if waiste then waiste.info.summary = ("noise %s on %d screens"):format(mode, #names) end
end

local function loop()
  while true do
    local mode, interval, size = settings()
    local names = targets()
    for _, name in ipairs(names) do
      local screen = peripheral.wrap(name)
      if screen then pcall(draw, screen, mode, size) end
    end
    frames = frames + 1
    if frames % 10 == 1 then status(names) end
    sleep(interval)
  end
end

local function keysLoop()
  while true do
    local _, ch = os.pullEvent("char")
    local _, interval, size = settings()
    if MODES[ch] then config.set("waiste.noise.mode", MODES[ch])
    elseif ch == "+" or ch == "=" then config.set("waiste.noise.interval", math.max(0.05, interval / 2))
    elseif ch == "-" then config.set("waiste.noise.interval", math.min(60, interval * 2))
    elseif ch == "]" then config.set("waiste.noise.pixel", math.min(64, size * 2))
    elseif ch == "[" then config.set("waiste.noise.pixel", math.max(1, math.floor(size / 2)))
    end
    status(targets())
  end
end

parallel.waitForAny(loop, keysLoop)
