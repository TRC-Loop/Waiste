-- random noise on every CC: Infrastructure LED panel and full-res screen on this computer's
-- network. click the buttons on this computer's screen to change it live (and save it).
-- keys work too, for basic computers: c / g / b mode, + / - speed, ] / [ pixel size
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

local buttons = {}        -- { x1, x2, y, action }

local function button(x, y, label, active, action)
  term.setCursorPos(x, y)
  term.setBackgroundColour(active and colours.lime or colours.grey)
  term.setTextColour(active and colours.black or colours.white)
  term.write(" " .. label .. " ")
  buttons[#buttons + 1] = { x, x + #label + 1, y, action }
  term.setBackgroundColour(colours.black)
  return x + #label + 3
end

local function label(x, y, text, colour)
  term.setCursorPos(x, y)
  term.setTextColour(colour or colours.lightGrey)
  term.write(text)
end

local function status(names)
  local mode, interval, size = settings()
  buttons = {}
  term.setBackgroundColour(colours.black)
  term.clear()
  label(1, 1, "NOISE", colours.lime)
  label(1, 2, ("%d screens, %d frames"):format(#names, frames), colours.white)
  if #names == 0 then label(1, 3, "no LED panel or full-res screen found") end
  label(1, 5, "Mode")
  local x = 8
  x = button(x, 5, "Colour", mode == "colour", function() config.set("waiste.noise.mode", "colour") end)
  x = button(x, 5, "Grey", mode == "grey", function() config.set("waiste.noise.mode", "grey") end)
  button(x, 5, "B+W", mode == "bw", function() config.set("waiste.noise.mode", "bw") end)
  label(1, 7, "Speed")
  x = button(8, 7, "-", false, function() config.set("waiste.noise.interval", math.min(60, interval * 2)) end)
  label(x, 7, ("every %.2fs"):format(interval), colours.white)
  button(x + 13, 7, "+", false, function() config.set("waiste.noise.interval", math.max(0.05, interval / 2)) end)
  label(1, 9, "Pixel")
  x = button(8, 9, "-", false, function() config.set("waiste.noise.pixel", math.max(1, math.floor(size / 2))) end)
  label(x, 9, ("size %d"):format(size), colours.white)
  button(x + 13, 9, "+", false, function() config.set("waiste.noise.pixel", math.min(64, size * 2)) end)
  -- kept in the text for the log / tests
  label(1, 11, ("mode %s"):format(mode), colours.grey)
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

local function inputLoop()
  while true do
    local event, a, x, y = os.pullEvent()
    local _, interval, size = settings()
    local changed = true
    if event == "mouse_click" or event == "monitor_touch" then
      changed = false
      for _, b in ipairs(buttons) do
        if y == b[3] and x >= b[1] and x <= b[2] then b[4]() changed = true end
      end
    elseif event == "char" then
      local ch = a
      if MODES[ch] then config.set("waiste.noise.mode", MODES[ch])
      elseif ch == "+" or ch == "=" then config.set("waiste.noise.interval", math.max(0.05, interval / 2))
      elseif ch == "-" then config.set("waiste.noise.interval", math.min(60, interval * 2))
      elseif ch == "]" then config.set("waiste.noise.pixel", math.min(64, size * 2))
      elseif ch == "[" then config.set("waiste.noise.pixel", math.max(1, math.floor(size / 2)))
      else changed = false end
    else
      changed = false
    end
    if changed then status(targets()) end
  end
end

parallel.waitForAny(loop, inputLoop)
