-- Merge: slide the cards on a 4x4 board, two equal cards become one with double the value.
-- swipe on the board, tap the arrow buttons, or use arrows / WASD. reach 1024 (and keep going)
local C, ui = app.C, app.ui

-- drawing helpers

local function put(x, y, s, fg, bg) ui.put(term.current(), x, y, s, fg, bg) end
local function fill(x, y, w, h, bg) ui.fill(term.current(), x, y, w, h, bg) end
local function centre(y, s, fg, bg, x0, w) ui.centre(term.current(), y, s, fg, bg, x0, w) end
local function frame(n) if ui.animations then sleep(n or 0.05) end end

-- text on an accent: the darker or the lighter of the theme's bg / text slots (ui.on gives the
-- black / white slots, which swap places in the light theme)
local function brightness(c)
  local r, g, b = term.getPaletteColour(c)
  return 0.3 * r + 0.59 * g + 0.11 * b
end
local function onAccent(c)
  local dark, light = C.bg, C.text
  if brightness(dark) > brightness(light) then dark, light = light, dark end
  return ui.on(c) == colours.black and dark or light
end

-- a box with rounded corners (teletext corner pixels in the colour below it)
local function box(x, y, w, h, colour, under)
  fill(x, y, w, h, colour)
  if w < 2 or h < 2 then return end
  put(x, y, "\129", under, colour)
  put(x + w - 1, y, "\130", under, colour)
  put(x, y + h - 1, "\144", under, colour)
  put(x + w - 1, y + h - 1, "\159", colour, under)
end

-- a card in the middle: title, lines ({ text, colour }), buttons ({ label, id, style })
local function card(title, lines, buttons)
  local w, h = term.getSize()
  local cw = math.min(w - 4, 24)
  local ch = 4 + #lines + 2 * #buttons
  local x0 = math.floor((w - cw) / 2) + 1
  local y0 = math.max(3, math.floor((h - ch) / 2) + 1)
  if ui.animations then
    box(x0 + 2, y0 + 2, cw - 4, ch - 4, C.surface, C.bg)
    frame(0.04)
  end
  box(x0, y0, cw, ch, C.surface, C.bg)
  centre(y0 + 1, ui.fit(title, cw - 2), C.text, C.surface, x0, cw)
  for i, line in ipairs(lines) do
    centre(y0 + 2 + i, ui.fit(line[1], cw - 2), line[2] or C.dim, C.surface, x0, cw)
  end
  for i, b in ipairs(buttons) do
    app.button(x0 + 2, y0 + 2 + #lines + 2 * i, b[1],
      { id = b[2], style = b[3] or "plain", bg = C.surface, w = cw - 4 })
  end
end

-- the rules: pure functions on a board (board[r][c] = value or 0)

local N, GOAL = 4, 1024

local function copy(board)
  local out = {}
  for r = 1, N do out[r] = {} for c = 1, N do out[r][c] = board[r][c] end end
  return out
end

-- cell (r, c) of line i, step k when sliding in dir (the first step is the far wall)
local function cellOf(dir, i, k)
  if dir == "left" then return i, k
  elseif dir == "right" then return i, N + 1 - k
  elseif dir == "up" then return k, i
  else return N + 1 - k, i end
end

-- slides the board. returns the new board, the points, whether anything moved, the moves
-- ({ from r, c, to r, c, value }) and the cells where two cards merged
local function slide(board, dir)
  local out, points, moved, moves, merged = {}, 0, false, {}, {}
  for r = 1, N do out[r] = {} for c = 1, N do out[r][c] = 0 end end
  for i = 1, N do
    local k, last = 0, nil    -- k: cells filled in this line, last: the value that can still merge
    for j = 1, N do
      local r, c = cellOf(dir, i, j)
      local v = board[r][c]
      if v ~= 0 then
        local tr, tc
        if last == v then
          tr, tc = cellOf(dir, i, k)
          out[tr][tc] = v * 2
          points = points + v * 2
          merged[#merged + 1] = { tr, tc }
          last = nil
        else
          k = k + 1
          tr, tc = cellOf(dir, i, k)
          out[tr][tc] = v
          last = v
        end
        if tr ~= r or tc ~= c then moved = true end
        moves[#moves + 1] = { r, c, tr, tc, v }
      end
    end
  end
  return out, points, moved, moves, merged
end

local function empties(board)
  local list = {}
  for r = 1, N do for c = 1, N do if board[r][c] == 0 then list[#list + 1] = { r, c } end end end
  return list
end

local function canMove(board)
  if #empties(board) > 0 then return true end
  for r = 1, N do for c = 1, N do
    local v = board[r][c]
    if (c < N and board[r][c + 1] == v) or (r < N and board[r + 1][c] == v) then return true end
  end end
  return false
end

local function addTile(board)
  local list = empties(board)
  if #list == 0 then return nil end
  local spot = list[math.random(#list)]
  board[spot[1]][spot[2]] = math.random() < 0.9 and 2 or 4
  return spot
end

-- the screen

local COLOURS = { colours.lightBlue, colours.cyan, colours.green, colours.lime, colours.yellow, colours.orange,
  colours.red, colours.pink, colours.magenta, colours.purple, colours.blue }
local function colourOf(v)
  local i = 0
  while v > 1 do v = v / 2 i = i + 1 end
  return ui.col(COLOURS[math.min(i, #COLOURS)] or colours.blue)
end

local w, h = term.getSize()
local tw = math.max(5, math.min(9, math.floor((w - 2) / 4) - 1))
local th = h >= 24 and 3 or 2
local bw, bh = N * tw + (N - 1), N * th + (N - 1)
local bx = math.floor((w - bw) / 2) + 1
local by = 5

local saved = app.load("merge", {})
local best = saved.best or 0
local board, score, undo, won, keepGoing, over

local function tileXY(r, c) return bx + (c - 1) * (tw + 1), by + (r - 1) * (th + 1) end

local function drawTile(x, y, v, small)
  if v == 0 then box(x, y, tw, th, C.surface, C.bg) return end
  local col = colourOf(v)
  if small then
    -- popping in: a small card first
    fill(x, y, tw, th, C.surface)
    put(x + math.floor((tw - 1) / 2), y + math.floor((th - 1) / 2), " ", nil, col)
    return
  end
  box(x, y, tw, th, col, C.bg)
  local text = tostring(v)
  local ty = y + math.floor((th - 1) / 2)
  if #text > tw - 2 then
    -- a long number covers the corners of its row
    fill(x, ty, tw, 1, col)
  end
  local s = ui.fit(text, tw)
  put(x + math.floor((tw - #s) / 2), ty, s, onAccent(col), col)
end

local function drawBoard(b, skip)
  fill(bx, by, bw, bh, C.bg)
  for r = 1, N do for c = 1, N do
    local x, y = tileXY(r, c)
    drawTile(x, y, (skip and skip[r .. "," .. c]) and 0 or b[r][c])
  end end
end

local function drawScore()
  fill(1, 3, w, 1, C.bg)
  put(2, 3, "Score ", C.dim, C.bg)
  put(8, 3, tostring(score), C.text, C.bg)
  local s = tostring(best)
  put(w - #s, 3, s, C.text, C.bg)
  put(w - #s - 5, 3, "Best ", C.dim, C.bg)
end

local ay = by + bh + 1
local function drawControls()
  -- four arrows under the board, then Undo and New
  local aw = math.floor((bw - 3) / 4)
  local labels = { { "\17", "left" }, { "\24", "up" }, { "\25", "down" }, { "\16", "right" } }
  for i, l in ipairs(labels) do
    app.button(bx + (i - 1) * (aw + 1), ay, l[1], { id = l[2], w = aw, h = h - ay >= 4 and 2 or 1, style = "key" })
  end
  local cy = math.min(h, ay + (h - ay >= 4 and 3 or 2))
  local half = math.floor((bw - 1) / 2)
  app.button(bx, cy, "Undo", { id = "undo", w = half, disabled = not undo })
  app.button(bx + bw - half, cy, "New", { id = "new", w = half })
end

local cardShown
local function drawCard()
  if cardShown == "won" then
    card("You made " .. GOAL .. "!", { { "score " .. score, C.text } },
      { { "Keep going", "keep", "filled" }, { "New game", "new" } })
  elseif cardShown == "over" then
    card("No moves left", { { "score " .. score, C.text }, { score >= best and score > 0 and "new best!" or "best " .. best } },
      { { "New game", "new", "filled" }, { "Undo", "undo" } })
  end
end

local function draw()
  app.header("Merge")
  drawScore()
  drawBoard(board)
  drawControls()
  drawCard()
end

local function save() app.save("merge", { best = best }) end

local function newGame()
  board = {}
  for r = 1, N do board[r] = {} for c = 1, N do board[r][c] = 0 end end
  addTile(board)
  addTile(board)
  score, undo, won, keepGoing, over, cardShown = 0, nil, false, false, false, nil
end

-- the moving cards: 2 in-between frames, then merged cards, then the new one pops in
local function animate(moves, merged, after, spot)
  if ui.animations then
    for _, f in ipairs({ 0.4, 0.8 }) do
      fill(bx, by, bw, bh, C.bg)
      for r = 1, N do for c = 1, N do local x, y = tileXY(r, c) drawTile(x, y, 0) end end
      for _, m in ipairs(moves) do
        local x1, y1 = tileXY(m[1], m[2])
        local x2, y2 = tileXY(m[3], m[4])
        drawTile(math.floor(x1 + (x2 - x1) * f + 0.5), math.floor(y1 + (y2 - y1) * f + 0.5), m[5])
      end
      sleep(0.04)
    end
  end
  local skip = spot and { [spot[1] .. "," .. spot[2]] = true } or nil
  drawBoard(after, skip)
  if ui.animations and spot then
    local x, y = tileXY(spot[1], spot[2])
    sleep(0.04)
    drawTile(x, y, after[spot[1]][spot[2]], true)
    sleep(0.04)
  end
  if spot then
    local x, y = tileXY(spot[1], spot[2])
    drawTile(x, y, after[spot[1]][spot[2]])
  end
end

local function move(dir)
  if cardShown then return end
  local after, points, moved, moves, merged = slide(board, dir)
  if not moved then return end
  undo = { board = board, score = score }
  local spot = addTile(after)
  animate(moves, merged, after, spot)
  board = after
  score = score + points
  if score > best then best = score save() end
  draw()
  for r = 1, N do for c = 1, N do
    if board[r][c] >= GOAL and not won then won = true end
  end end
  if won and not keepGoing then
    cardShown = "won"
    draw()
  elseif not canMove(board) then
    over = true
    cardShown = "over"
    frame(0.3)
    draw()
  end
end

-- the start screen
local function startScreen()
  app.header("Merge")
  local demo = { 2, 4, 8, 16 }
  local x = math.floor((w - (4 * 6 - 1)) / 2) + 1
  local keep = { tw, th }
  tw, th = 5, 2
  for i, v in ipairs(demo) do drawTile(x + (i - 1) * 6, 4, v) end
  tw, th = keep[1], keep[2]
  local y = 7
  for _, line in ipairs(ui.wrap("Swipe or tap the arrows. Two equal cards merge into one. Get to " .. GOAL .. ".", w - 4)) do
    centre(y, line, C.dim, C.bg)
    y = y + 1
  end
  centre(y + 1, "best " .. best, C.text, C.bg)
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
local KEYS = { [keys.left] = "left", [keys.a] = "left", [keys.right] = "right", [keys.d] = "right",
  [keys.up] = "up", [keys.w] = "up", [keys.down] = "down", [keys.s] = "down" }
local swipe   -- where a drag started, until it made a move
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then save() return end
  if event == "key" and KEYS[a] then id = KEYS[a] end
  if id == "left" or id == "right" or id == "up" or id == "down" then
    move(id)
  elseif id == "undo" then
    if undo then
      board, score, undo, cardShown, over = undo.board, undo.score, nil, nil, false
      draw()
    end
  elseif id == "new" then
    newGame()
    draw()
  elseif id == "keep" then
    keepGoing, cardShown = true, nil
    draw()
  elseif event == "mouse_click" and not id then
    swipe = { b, c }
  elseif event == "mouse_drag" and swipe then
    local dx, dy = b - swipe[1], c - swipe[2]
    if math.abs(dx) >= 3 or math.abs(dy) >= 2 then
      swipe = nil
      -- characters are about 1.5 times taller than wide
      if math.abs(dx) > math.abs(dy) * 1.5 then move(dx > 0 and "right" or "left")
      else move(dy > 0 and "down" or "up") end
    end
  elseif event == "mouse_up" then
    swipe = nil
  end
end
