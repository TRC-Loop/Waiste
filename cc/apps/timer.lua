-- Timer: a stopwatch with laps, and a countdown that flashes and sends a notification when it
-- ends. space = start / stop
local ui, C = app.ui, app.C

local mode = "stopwatch"
local running, startedAt, elapsed, laps = false, 0, 0, {}  -- stopwatch, seconds
local saved = app.load("timer", {})
local countdown = tonumber(saved.countdown) or 60           -- countdown, seconds
local endsAt, done = nil, false

local function now() return os.epoch("utc") / 1000 end

local function fmt(s)
  s = math.max(0, s)
  return ("%02d:%02d.%d"):format(math.floor(s / 60), math.floor(s % 60), math.floor(s * 10) % 10)
end

local function stopwatchTime() return elapsed + (running and now() - startedAt or 0) end

local function shownTime()
  if mode == "stopwatch" then return fmt(stopwatchTime()) end
  return fmt(endsAt and (endsAt - now()) or (done and 0 or countdown))
end

local W, H, timeY = 26, 20, 7

-- the big time, in a card in the middle
local function drawTime()
  local flash = done and math.floor(now() * 2) % 2 == 0
  local bg = flash and app.colour(colours.red) or C.surface
  local fg = flash and ui.on(colours.red) or C.text
  ui.fill(term, 3, timeY - 1, W - 4, 3, bg)
  local text = shownTime()
  ui.centre(term, timeY, text, fg, bg)
  if mode == "countdown" and done then ui.centre(term, timeY + 1, "time's up", fg, bg) end
end

local function draw()
  W, H = app.header("Timer")
  local half = math.floor((W - 2) / 2)
  app.button(2, 3, "Stopwatch", { w = half, id = "mode_s", selected = mode == "stopwatch" })
  app.button(2 + half, 3, "Countdown", { w = W - 2 - half, id = "mode_c", selected = mode == "countdown" })
  timeY = 7
  drawTime()
  local bw = math.floor((W - 5) / 2)
  local by = 11
  if mode == "stopwatch" then
    app.button(2, by, running and "Stop" or "Start", { w = bw, h = 2, style = "filled", id = "go",
      colour = running and colours.red or colours.green })
    if running then
      app.button(W - bw, by, "Lap", { w = bw, h = 2, id = "lap" })
    else
      app.button(W - bw, by, "Reset", { w = bw, h = 2, id = "reset", disabled = elapsed == 0 })
    end
    local y = by + 3
    for i = #laps, math.max(1, #laps - (H - y)), -1 do
      if y > H then break end
      ui.put(term, 3, y, "Lap " .. i, C.dim, C.bg)
      local t = fmt(laps[i])
      ui.put(term, W - 1 - #t, y, t, C.text, C.bg)
      y = y + 1
    end
  else
    if not endsAt and not done then
      local sw = math.floor((W - 5) / 4)
      local labels = { { "-1m", "m-" }, { "-10s", "s-" }, { "+10s", "s+" }, { "+1m", "m+" } }
      for i, l in ipairs(labels) do
        app.button(2 + (i - 1) * (sw + 1), 10, l[1], { w = sw, id = l[2] })
      end
      by = 12
    end
    app.button(2, by + 1, (endsAt or done) and "Stop" or "Start", { w = bw, h = 2, style = "filled", id = "go",
      colour = (endsAt or done) and colours.red or colours.green })
    app.button(W - bw, by + 1, "Reset", { w = bw, h = 2, id = "reset", disabled = not endsAt and not done })
  end
end

local function act(id)
  if id == "mode_s" then mode = "stopwatch"
  elseif id == "mode_c" then mode = "countdown"
  elseif id == "m-" then countdown = math.max(10, countdown - 60)
  elseif id == "s-" then countdown = math.max(10, countdown - 10)
  elseif id == "s+" then countdown = math.min(5940, countdown + 10)
  elseif id == "m+" then countdown = math.min(5940, countdown + 60)
  elseif id == "go" and mode == "stopwatch" then
    if running then elapsed = elapsed + now() - startedAt else startedAt = now() end
    running = not running
  elseif id == "go" then
    if endsAt or done then endsAt, done = nil, false else endsAt = now() + countdown end
  elseif id == "lap" and running then laps[#laps + 1] = stopwatchTime()
  elseif id == "reset" and mode == "stopwatch" then running, elapsed, laps = false, 0, {}
  elseif id == "reset" then endsAt, done = nil, false
  else return false end
  app.save("timer", { countdown = countdown })
  return true
end

draw()
local timer = os.startTimer(0.1)
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then return end
  -- a tapped button flashes with sleep(), which eats our tick: start a new one
  if id then timer = os.startTimer(0.1) end
  if event == "timer" and a == timer then
    timer = os.startTimer(0.1)
    if endsAt and now() >= endsAt then
      endsAt, done = nil, true
      app.notify("Timer", "time's up")
      draw()
    elseif running or endsAt or done then
      drawTime()
    end
  elseif event == "key" and a == keys.space then
    act("go")
    draw()
  elseif id and act(id) then
    draw()
  end
end
