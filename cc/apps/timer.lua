-- Timer: stopwatch, and a countdown that flashes the screen when it ends
local mode = "stopwatch"
local running, startedAt, elapsed = false, 0, 0     -- stopwatch, seconds
local countdown, endsAt, done = 60, nil, false        -- countdown, seconds
local spots = {}

local function now() return os.epoch("utc") / 1000 end

local function fmt(s)
  s = math.max(0, s)
  return ("%02d:%02d.%d"):format(math.floor(s / 60), math.floor(s % 60), math.floor(s * 10) % 10)
end

local function button(x, y, w, label, bg, id)
  term.setBackgroundColour(bg)
  term.setTextColour((bg == app.accent or bg == colours.white) and colours.black or colours.white)
  term.setCursorPos(x, y)
  term.write((" "):rep(w))
  term.setCursorPos(x + math.floor((w - #label) / 2), y)
  term.write(label)
  spots[#spots + 1] = { x = x, y = y, w = w, id = id }
end

local timer = os.startTimer(0.1)
while true do
  local flash = done and math.floor(now() * 2) % 2 == 0
  term.setBackgroundColour(flash and app.accent or colours.black)
  term.clear()
  local w = app.bar("Timer")
  spots = {}
  button(2, 3, 11, "stopwatch", mode == "stopwatch" and colours.white or colours.grey, "mode_s")
  button(w - 11, 3, 11, "countdown", mode == "countdown" and colours.white or colours.grey, "mode_c")
  local shown
  if mode == "stopwatch" then
    shown = fmt(elapsed + (running and now() - startedAt or 0))
  else
    shown = fmt(endsAt and (endsAt - now()) or countdown)
  end
  term.setBackgroundColour(flash and app.accent or colours.black)
  app.centre(8, shown, colours.white)
  if mode == "stopwatch" then
    button(2, 12, 11, running and "stop" or "start", app.accent, "go")
    button(w - 11, 12, 11, "reset", colours.grey, "reset")
  else
    if not endsAt then
      button(2, 11, 5, "-1m", colours.grey, "m-")
      button(8, 11, 5, "-10s", colours.grey, "s-")
      button(w - 11, 11, 5, "+10s", colours.grey, "s+")
      button(w - 5, 11, 5, "+1m", colours.grey, "m+")
    end
    button(2, 14, 11, (endsAt or done) and "stop" or "start", app.accent, "go")
    button(w - 11, 14, 11, "reset", colours.grey, "reset")
  end
  local event, a, b, c = os.pullEvent()
  if app.isClose(event, a, b, c) then return end
  local id
  if event == "timer" and a == timer then
    timer = os.startTimer(0.1)
    if endsAt and now() >= endsAt then endsAt, done = nil, true end
  elseif event == "key" and a == keys.space then id = "go"
  elseif event == "mouse_click" then
    for _, s in ipairs(spots) do
      if c == s.y and b >= s.x and b < s.x + s.w then id = s.id end
    end
  end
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
  elseif id == "reset" and mode == "stopwatch" then running, elapsed = false, 0
  elseif id == "reset" then endsAt, done = nil, false
  end
end
