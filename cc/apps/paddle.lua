-- Paddle: keep the ball in play against the pocket. your paddle is at the bottom: tap or drag
-- where it should go, or use the buttons (arrows / A D extra). first to 5 wins
local C, ui = app.C, app.ui

-- drawing helpers

local function put(x, y, s, fg, bg) ui.put(term.current(), x, y, s, fg, bg) end
local function fill(x, y, w, h, bg) ui.fill(term.current(), x, y, w, h, bg) end
local function centre(y, s, fg, bg, x0, w) ui.centre(term.current(), y, s, fg, bg, x0, w) end
local function frame(n) if ui.animations then sleep(n or 0.05) end end
local function hex(c) return colours.toBlit(c) end

-- a box with rounded corners (teletext corner pixels in the colour below it)
local function box(x, y, w, h, colour, under)
  fill(x, y, w, h, colour)
  if w < 2 or h < 2 then return end
  put(x, y, "\129", under, colour)
  put(x + w - 1, y, "\130", under, colour)
  put(x, y + h - 1, "\144", under, colour)
  put(x + w - 1, y + h - 1, "\159", colour, under)
end

-- a card in the middle: title, lines ({ text, colour }), buttons ({ label, id, style }). on the
-- court it is a dark card on the grey court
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

-- the court: rows top .. bottom, columns left .. right. the pocket plays at the top row, you at
-- the bottom row
local w, h = term.getSize()
local top, bottom = 4, h - 3
local left, right = 2, w - 1
local PW = w >= 40 and 7 or 5
local WIN = 5
local DT = 0.05

local saved = app.load("paddle", {})
local wins, losses = saved.wins or 0, saved.losses or 0

local me, cpu, ball            -- me / cpu: { x (left column), target }, ball: { x, y, vx, vy }
local myScore, cpuScore, state, wait, aim, tick

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function serve(towardMe)
  local cx, cy = (left + right) / 2, (top + bottom) / 2
  ball = { x = cx, y = cy, vx = (math.random() - 0.5) * 0.5, vy = towardMe and 0.3 or -0.3 }
  wait = math.floor(0.8 / DT)         -- a short pause before the ball goes
  aim = (math.random() - 0.5) * 3     -- the pocket doesn't aim perfectly
end

local function newGame()
  local mid = math.floor((left + right - PW) / 2) + 1
  me = { x = mid, target = mid + PW / 2 }
  cpu = { x = mid }
  myScore, cpuScore, state = 0, 0, "play"
  serve(math.random() < 0.5)
end

-- drawing

local function drawScore()
  fill(1, 3, w, 1, C.bg)
  local s = ("You %d : %d Pocket"):format(myScore, cpuScore)
  local x = math.floor((w - #s) / 2) + 1
  put(x, 3, "You ", C.dim, C.bg)
  put(x + 4, 3, tostring(myScore), ui.col(app.accent), C.bg)
  put(x + 4 + #tostring(myScore), 3, " : ", C.dim, C.bg)
  put(x + 7 + #tostring(myScore), 3, tostring(cpuScore), ui.col(colours.red), C.bg)
  put(x + 7 + #tostring(myScore) + #tostring(cpuScore), 3, " Pocket", C.dim, C.bg)
end

local function drawCourt()
  local cw = right - left + 1
  local surface, dim, text = hex(C.surface), hex(C.raised), hex(C.text)
  local mine, theirs = hex(app.accent), hex(ui.col(colours.red))
  local bx, by = math.floor(ball.x + 0.5), math.floor(ball.y + 0.5)
  local mid = math.floor((top + bottom) / 2)
  local myX, cpuX = math.floor(me.x + 0.5), math.floor(cpu.x + 0.5)
  for y = top, bottom do
    local t, f, b = {}, {}, {}
    for x = left, right do
      local ch, fg, bg = " ", dim, surface
      if y == mid and x % 2 == 0 then ch = "-" end
      if y == bottom and x >= myX and x < myX + PW then bg = mine
      elseif y == top and x >= cpuX and x < cpuX + PW then bg = theirs
      elseif x == bx and y == by then ch, fg = "\7", text end
      t[#t + 1], f[#f + 1], b[#b + 1] = ch, fg, bg
    end
    term.setCursorPos(left, y)
    term.blit(table.concat(t), table.concat(f), table.concat(b))
  end
  if wait > 0 then
    centre(mid + 2, "ready", C.dim, C.surface, left, cw)
  end
end

local function draw()
  app.header("Paddle", { action = state == "play" and "Pause" or nil })
  drawScore()
  drawCourt()
  local half = math.floor((w - 3) / 2)
  app.button(2, h - 1, "\171", { id = "left", w = half, h = 2, style = "key" })
  app.button(w - half, h - 1, "\187", { id = "right", w = half, h = 2, style = "key" })
  if state == "over" then
    local won = myScore >= WIN
    card(won and "You win!" or "The pocket wins", { { ("%d : %d"):format(myScore, cpuScore), C.text },
      { ("games won %d, lost %d"):format(wins, losses) } },
      { { "Rematch", "again", "filled" } })
  elseif state == "pause" then
    card("Paused", { { ("%d : %d"):format(myScore, cpuScore), C.text } },
      { { "Resume", "resume", "filled" }, { "Restart", "again" } })
  end
end

-- one step of the game

local function point(mine)
  if mine then myScore = myScore + 1 else cpuScore = cpuScore + 1 end
  drawScore()
  if myScore >= WIN or cpuScore >= WIN then
    state = "over"
    if myScore >= WIN then wins = wins + 1 else losses = losses + 1 end
    app.save("paddle", { wins = wins, losses = losses })
    frame(0.3)
    draw()
    return
  end
  serve(not mine)
end

-- bounce off a paddle at column px: the further from the middle, the steeper
local function bounce(px)
  local off = (ball.x - (px + (PW - 1) / 2)) / (PW / 2)
  ball.vx = clamp(off * 0.6 + ball.vx * 0.2, -0.75, 0.75)
  local speed = math.min(0.55, math.abs(ball.vy) * 1.05)
  ball.vy = ball.vy > 0 and -speed or speed
end

local function step()
  -- paddles
  local myC = me.x + (PW - 1) / 2
  me.x = clamp(me.x + clamp(me.target - myC, -0.9, 0.9), left, right - PW + 1)
  local goal = ball.vy < 0 and ball.x + aim or (left + right) / 2
  local cpuC = cpu.x + (PW - 1) / 2
  cpu.x = clamp(cpu.x + clamp(goal - cpuC, -0.33, 0.33), left, right - PW + 1)
  if wait > 0 then
    wait = wait - 1
    return
  end
  -- ball
  ball.x, ball.y = ball.x + ball.vx, ball.y + ball.vy
  if ball.x < left then ball.x, ball.vx = 2 * left - ball.x, -ball.vx end
  if ball.x > right then ball.x, ball.vx = 2 * right - ball.x, -ball.vx end
  local col = math.floor(ball.x + 0.5)
  if ball.vy > 0 and ball.y >= bottom - 0.5 then
    local px = math.floor(me.x + 0.5)
    if col >= px - 1 and col <= px + PW and ball.y < bottom + 0.5 then
      ball.y = bottom - 1
      bounce(me.x)
    elseif ball.y > bottom + 0.5 then
      point(false)
    end
  elseif ball.vy < 0 and ball.y <= top + 0.5 then
    local px = math.floor(cpu.x + 0.5)
    if col >= px - 1 and col <= px + PW and ball.y > top - 0.5 then
      ball.y = top + 1
      bounce(cpu.x)
      aim = (math.random() - 0.5) * 3
    elseif ball.y < top - 0.5 then
      point(true)
    end
  end
end

-- the start screen
local function startScreen()
  app.header("Paddle")
  local cx = math.floor(w / 2)
  fill(cx - 2, 5, PW, 1, ui.col(colours.red))
  put(cx + 1, 7, "\7", C.text, C.bg)
  fill(cx - 4, 9, PW, 1, app.accent)
  local y = 11
  for _, line in ipairs(ui.wrap("Tap or drag where your paddle should go. First to " .. WIN .. " wins.", w - 4)) do
    centre(y, line, C.dim, C.bg)
    y = y + 1
  end
  centre(y + 1, ("games won %d, lost %d"):format(wins, losses), C.text, C.bg)
  app.button(4, h - 2, "Play", { id = "play", style = "filled", w = w - 6 })
  while true do
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if id == "close" then return false end
    if id == "play" or (event == "key" and (a == keys.enter or a == keys.space)) then return true end
  end
end

-- main loop

if not startScreen() then return end
newGame()
draw()
tick = os.startTimer(DT)
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then return end
  if event == "key" then
    if a == keys.left or a == keys.a then id = "left"
    elseif a == keys.right or a == keys.d then id = "right"
    elseif a == keys.p or a == keys.space then id = state == "play" and "action" or "resume" end
  end
  if id == "left" then me.target = math.floor(me.x + (PW - 1) / 2) - 4
  elseif id == "right" then me.target = math.floor(me.x + (PW - 1) / 2) + 4
  elseif id == "action" and state == "play" then
    state = "pause"
    draw()
  elseif id == "resume" and state == "pause" then
    state = "play"
    draw()
  elseif id == "again" then
    newGame()
    draw()
  elseif (event == "mouse_click" or event == "mouse_drag") and not id and state == "play"
    and c >= top and c <= bottom + 1 then
    me.target = b
  elseif event == "timer" and a == tick then
    if state == "play" then
      step()
      if state == "play" then drawCourt() end
      tick = os.startTimer(DT)
    end
  end
  if id then tick = os.startTimer(DT) end   -- a button flash may have used up the tick
end
