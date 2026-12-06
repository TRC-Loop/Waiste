-- Worm: eat the dots, grow, don't hit the wall or yourself. arrows/WASD, or tap the side of the
-- screen you want to turn to. best score is kept on this pocket
local best = 0
local bestFile = app.data("worm.best")
if fs.exists(bestFile) then
  local f = fs.open(bestFile, "r")
  best = tonumber(f.readAll()) or 0
  f.close()
end

local w, h = term.getSize()
local top, bottom = 3, h
local worm, dir, nextDir, food, score, alive
local DIRS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }

local function occupied(x, y)
  for _, p in ipairs(worm) do if p[1] == x and p[2] == y then return true end end
  return false
end

local function placeFood()
  repeat food = { math.random(1, w), math.random(top, bottom) } until not occupied(food[1], food[2])
end

local function reset()
  local cx, cy = math.floor(w / 2), math.floor((top + bottom) / 2)
  worm = { { cx, cy }, { cx - 1, cy }, { cx - 2, cy } }
  dir, nextDir, score, alive = "right", "right", 0, true
  placeFood()
end

local function draw()
  term.setBackgroundColour(colours.black)
  term.clear()
  app.bar(("Worm  %d  best %d"):format(score, best))
  term.setCursorPos(food[1], food[2])
  term.setBackgroundColour(app.colour(colours.red))
  term.write(" ")
  term.setBackgroundColour(app.accent)
  for _, p in ipairs(worm) do
    term.setCursorPos(p[1], p[2])
    term.write(" ")
  end
  if not alive then
    term.setBackgroundColour(colours.black)
    app.centre(math.floor(h / 2), " game over: " .. score .. " ", colours.white, colours.grey)
    app.centre(math.floor(h / 2) + 2, " enter or tap = again ", colours.black, colours.white)
  end
end

local function step()
  dir = nextDir
  local head = worm[1]
  local x, y = head[1] + DIRS[dir][1], head[2] + DIRS[dir][2]
  local eats = x == food[1] and y == food[2]
  if not eats then table.remove(worm) end
  if x < 1 or x > w or y < top or y > bottom or occupied(x, y) then
    alive = false
    if score > best then
      best = score
      local f = fs.open(bestFile, "w")
      f.write(tostring(best))
      f.close()
    end
    if not eats then worm[#worm + 1] = worm[#worm] end
    return
  end
  table.insert(worm, 1, { x, y })
  if eats then
    score = score + 1
    placeFood()
  end
end

local function turn(d)
  if d and d ~= OPPOSITE[dir] then nextDir = d end
end

reset()
local timer = os.startTimer(0.2)
while true do
  draw()
  local event, a, b, c = os.pullEvent()
  if app.isClose(event, a, b, c) then return end
  if event == "timer" and a == timer then
    if alive then step() end
    timer = os.startTimer(math.max(0.08, 0.2 - score * 0.005))
  elseif event == "key" then
    if not alive and (a == keys.enter or a == keys.space) then reset()
    elseif a == keys.up or a == keys.w then turn("up")
    elseif a == keys.down or a == keys.s then turn("down")
    elseif a == keys.left or a == keys.a then turn("left")
    elseif a == keys.right or a == keys.d then turn("right") end
  elseif event == "mouse_click" then
    if not alive then reset()
    else
      -- tap relative to the head: the bigger distance picks the direction
      local head = worm[1]
      local dx, dy = b - head[1], c - head[2]
      if math.abs(dx) > math.abs(dy) then turn(dx > 0 and "right" or "left") else turn(dy > 0 and "down" or "up") end
    end
  end
end
