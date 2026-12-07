-- Worm: eat the dots, grow, don't hit the wall or yourself. tap the arrow buttons, or tap the
-- field on the side you want to turn to (arrows / WASD extra). best score is kept on this pocket
local C, ui = app.C, app.ui

-- drawing helpers

local function put(x, y, s, fg, bg) ui.put(term.current(), x, y, s, fg, bg) end
local function fill(x, y, w, h, bg) ui.fill(term.current(), x, y, w, h, bg) end
local function centre(y, s, fg, bg, x0, w) ui.centre(term.current(), y, s, fg, bg, x0, w) end
local function frame(n) if ui.animations then sleep(n or 0.05) end end

-- a box with rounded corners (teletext corner pixels in the colour below it)
local function box(x, y, w, h, colour, under)
  fill(x, y, w, h, colour)
  if w < 2 or h < 2 then return end
  put(x, y, "\129", under, colour)
  put(x + w - 1, y, "\130", under, colour)
  put(x, y + h - 1, "\144", under, colour)
  put(x + w - 1, y + h - 1, "\159", colour, under)
end

-- a card in the middle: title, lines ({ text, colour }), buttons ({ label, id, style }). a dark
-- card on the grey field
local function card(title, lines, buttons)
  local w, h = term.getSize()
  local bg, under = C.bg, C.surface
  local cw = math.min(w - 4, 24)
  local ch = 4 + #lines + 2 * #buttons
  local x0 = math.floor((w - cw) / 2) + 1
  local y0 = math.max(3, math.floor((h - ch) / 2) + 1)
  if ui.animations then
    box(x0 + 2, y0 + 2, cw - 4, ch - 4, bg, under)
    frame(0.04)
  end
  box(x0, y0, cw, ch, bg, under)
  centre(y0 + 1, ui.fit(title, cw - 2), C.text, bg, x0, cw)
  for i, line in ipairs(lines) do
    centre(y0 + 2 + i, ui.fit(line[1], cw - 2), line[2] or C.dim, bg, x0, cw)
  end
  for i, b in ipairs(buttons) do
    app.button(x0 + 2, y0 + 2 + #lines + 2 * i, b[1],
      { id = b[2], style = b[3] or "plain", bg = bg, w = cw - 4 })
  end
end

-- the field: columns left .. right, rows top .. bottom
local w, h = term.getSize()
local left, right, top, bottom = 2, w - 1, 4, h - 3
local DIRS = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
local BODY, HEAD, FOOD = ui.col(colours.green), ui.col(colours.lime), ui.col(colours.red)

local saved = app.load("worm", {})
local best = saved.best or 0
if fs.exists(app.data("worm.best")) then       -- the file older versions kept
  local f = fs.open(app.data("worm.best"), "r")
  best = math.max(best, tonumber(f.readAll()) or 0)
  f.close()
end

local worm, dir, nextDir, food, score, state, tick, due

local function occupied(x, y)
  for _, p in ipairs(worm) do if p[1] == x and p[2] == y then return true end end
  return false
end

local function placeFood()
  repeat food = { math.random(left, right), math.random(top, bottom) } until not occupied(food[1], food[2])
end

local function reset()
  local cx, cy = math.floor((left + right) / 2), math.floor((top + bottom) / 2)
  worm = { { cx, cy }, { cx - 1, cy }, { cx - 2, cy } }
  dir, nextDir, score, state = "right", "right", 0, "play"
  placeFood()
end

local function speed() return math.max(0.08, 0.2 - score * 0.005) end
local function schedule() due = os.clock() + speed() tick = os.startTimer(speed()) end
local function rearm() tick = os.startTimer(math.max(0, (due or 0) - os.clock())) end

-- drawing

local function cell(x, y, colour, text, fg) put(x, y, text or " ", fg or C.text, colour) end

local function drawScore()
  fill(1, 3, w, 1, C.bg)
  put(2, 3, "Score ", C.dim, C.bg)
  put(8, 3, tostring(score), C.text, C.bg)
  local s = tostring(best)
  put(w - #s, 3, s, C.text, C.bg)
  put(w - #s - 5, 3, "Best ", C.dim, C.bg)
end

local function drawField()
  fill(left, top, right - left + 1, bottom - top + 1, C.surface)
  cell(food[1], food[2], C.surface, "\7", FOOD)
  for i, p in ipairs(worm) do cell(p[1], p[2], i == 1 and HEAD or BODY) end
end

local function draw()
  app.header("Worm", { action = state == "play" and "Pause" or nil })
  drawScore()
  drawField()
  local bw = math.floor((w - 5) / 4)
  local bx = math.floor((w - (bw * 4 + 3)) / 2) + 1
  local labels = { { "\17", "left" }, { "\24", "up" }, { "\25", "down" }, { "\16", "right" } }
  for i, l in ipairs(labels) do
    app.button(bx + (i - 1) * (bw + 1), h - 1, l[1], { id = l[2], w = bw, h = 2, style = "key" })
  end
  if state == "over" then
    card("Bonk!", { { "game over: " .. score .. (score == 1 and " dot" or " dots"), C.text },
      { score > 0 and score >= best and "new best!" or ("best " .. best) } },
      { { "Again", "again", "filled" } })
  elseif state == "pause" then
    card("Paused", { { "score " .. score, C.text } },
      { { "Resume", "resume", "filled" }, { "Restart", "again" } })
  end
end

-- one step: the head moves on, the tail follows unless the worm just ate
local function step()
  dir = nextDir
  local head = worm[1]
  local x, y = head[1] + DIRS[dir][1], head[2] + DIRS[dir][2]
  local eats = x == food[1] and y == food[2]
  local tail = worm[#worm]
  if not eats then table.remove(worm) end
  if x < left or x > right or y < top or y > bottom or occupied(x, y) then
    if not eats then worm[#worm + 1] = tail end
    state = "over"
    if score > best then best = score end
    app.save("worm", { best = best })
    -- a short blink of the worm
    for i = 1, ui.animations and 4 or 0 do
      for _, p in ipairs(worm) do cell(p[1], p[2], i % 2 == 1 and FOOD or BODY) end
      sleep(0.06)
    end
    draw()
    return
  end
  table.insert(worm, 1, { x, y })
  cell(head[1], head[2], BODY)
  cell(x, y, HEAD)
  if not eats then cell(tail[1], tail[2], C.surface)
  else
    score = score + 1
    placeFood()
    cell(food[1], food[2], C.surface, "\7", FOOD)
    drawScore()
  end
end

local function turn(d)
  if d and d ~= OPPOSITE[dir] then nextDir = d end
end

-- the start screen: Play, or it starts by itself after a moment
local function startScreen()
  app.header("Worm")
  local cx = math.floor(w / 2) - 3
  for i = 0, 4 do put(cx + i, 5, " ", nil, i == 4 and HEAD or BODY) end
  put(cx + 7, 5, "\7", FOOD, C.bg)
  local y = 7
  for _, line in ipairs(ui.wrap("Eat the dots and grow. Don't hit the wall or yourself. Tap a side of the field or the arrows to turn.", w - 4)) do
    centre(y, line, C.dim, C.bg)
    y = y + 1
  end
  centre(y + 1, "best " .. best, C.text, C.bg)
  app.button(4, h - 3, "Play", { id = "play", style = "filled", w = w - 6 })
  local count = 3
  local timer = os.startTimer(1)
  while true do
    centre(h - 1, " starts in " .. count .. " ", C.dim, C.bg)
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if id == "close" then return false end
    if id == "play" or (event == "key" and (a == keys.enter or a == keys.space)) then return true end
    if event == "timer" and a == timer then
      count = count - 1
      if count <= 0 then return true end
      timer = os.startTimer(1)
    end
  end
end

-- main loop

if not startScreen() then return end
reset()
draw()
schedule()
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then return end
  if event == "key" then
    if a == keys.up or a == keys.w then id = "up"
    elseif a == keys.down or a == keys.s then id = "down"
    elseif a == keys.left or a == keys.a then id = "left"
    elseif a == keys.right or a == keys.d then id = "right"
    elseif a == keys.p then id = state == "play" and "action" or "resume"
    elseif (a == keys.enter or a == keys.space) and state ~= "play" then id = state == "over" and "again" or "resume" end
  end
  if state == "play" then
    if DIRS[id] then turn(id)
    elseif id == "action" then
      state = "pause"
      draw()
    elseif event == "timer" and a == tick then
      step()
      if state == "play" then schedule() end
    elseif event == "mouse_click" and not id and c >= top and c <= bottom then
      -- tap relative to the head: the bigger distance picks the direction
      local head = worm[1]
      local dx, dy = b - head[1], c - head[2]
      if math.abs(dx) > math.abs(dy) then turn(dx > 0 and "right" or "left") else turn(dy > 0 and "down" or "up") end
    end
    if state == "play" and id then rearm() end
  elseif id == "resume" and state == "pause" then
    state = "play"
    draw()
    schedule()
  elseif id == "again" then
    reset()
    draw()
    schedule()
  end
end
