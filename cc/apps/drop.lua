-- Drop: pieces of 3 and 4 blocks fall into a narrow well. fill a row to clear it; every few rows
-- it gets faster. tap the buttons (or the left / right half of the well), arrows / space extra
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

-- pieces: cells { x, y } in an n x n box. three-block pieces too
local PIECES = {
  { n = 3, colour = colours.cyan, cells = { { 0, 1 }, { 1, 1 }, { 2, 1 } } },             -- bar of 3
  { n = 2, colour = colours.lime, cells = { { 0, 0 }, { 0, 1 }, { 1, 1 } } },             -- corner
  { n = 4, colour = colours.lightBlue, cells = { { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } } }, -- bar of 4
  { n = 2, colour = colours.yellow, cells = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } },  -- square
  { n = 3, colour = colours.purple, cells = { { 0, 1 }, { 1, 1 }, { 2, 1 }, { 1, 0 } } },  -- bump
  { n = 3, colour = colours.green, cells = { { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 } } },   -- step up
  { n = 3, colour = colours.red, cells = { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 } } },     -- step down
  { n = 3, colour = colours.orange, cells = { { 2, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } } },  -- hook right
  { n = 3, colour = colours.pink, cells = { { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } } },    -- hook left
}

-- the screen layout
local w, h = term.getSize()
local WW = 8                         -- well width in blocks (2 characters each)
local WH = h - 5                     -- well height: rows 3 .. h - 3
local ox = math.max(0, math.floor((w - 26) / 2))
local wx = ox + 2                    -- first column inside the well
local px = wx + WW * 2 + 2           -- the panel on the right
local floorY = h - 2

-- the game state
local saved = app.load("drop", {})
local best = saved.best or 0
local grid, piece, nextKind, bag
local score, lines, level, state   -- state: "play", "pause", "over"
local tick, due

local function speed() return math.max(0.08, 0.7 - (level - 1) * 0.07) end
local function schedule(dt) due = os.clock() + dt tick = os.startTimer(dt) end
local function rearm() tick = os.startTimer(math.max(0, (due or 0) - os.clock())) end

local function pick()
  if not bag or #bag == 0 then
    bag = {}
    for i = 1, #PIECES do bag[i] = i end
    for i = #bag, 2, -1 do local j = math.random(i) bag[i], bag[j] = bag[j], bag[i] end
  end
  return table.remove(bag)
end

local function shape(kind)
  local cells = {}
  for i, c in ipairs(PIECES[kind].cells) do cells[i] = { c[1], c[2] } end
  return cells
end

local function fits(cells, x, y)
  for _, c in ipairs(cells) do
    local cx, cy = x + c[1], y + c[2]
    if cx < 1 or cx > WW or cy > WH then return false end
    if cy >= 1 and grid[cy][cx] then return false end
  end
  return true
end

local function spawn(kind)
  kind = kind or nextKind or pick()
  nextKind = pick()
  local cells = shape(kind)
  local minY = 9
  for _, c in ipairs(cells) do minY = math.min(minY, c[2]) end
  piece = { kind = kind, cells = cells, n = PIECES[kind].n, x = math.floor((WW - PIECES[kind].n) / 2) + 1, y = 1 - minY }
  return fits(piece.cells, piece.x, piece.y)
end

local function newGame()
  grid = {}
  for y = 1, WH do grid[y] = {} end
  bag, nextKind = nil, nil
  score, lines, level, state = 0, 0, 1, "play"
  spawn()
end

-- a game left with Home is kept, and the start screen offers to resume it
local GAME = "drop.game"
local function saveGame()
  if state == "over" then
    if fs.exists(app.data(GAME)) then fs.delete(app.data(GAME)) end
    return
  end
  app.save(GAME, { wh = WH, grid = grid, kind = piece.kind, next = nextKind, score = score, lines = lines })
end

local function savedGame()
  local g = app.load(GAME)
  if type(g) == "table" and g.wh == WH and PIECES[g.kind] and type(g.grid) == "table" then return g end
end

local function resume(g)
  grid = {}
  for y = 1, WH do
    grid[y] = {}
    for x = 1, WW do
      local v = g.grid[y] and g.grid[y][x]
      if type(v) == "number" then grid[y][x] = v end
    end
  end
  bag = nil
  score, lines, state = tonumber(g.score) or 0, tonumber(g.lines) or 0, "play"
  level = math.floor(lines / 6) + 1
  nextKind = PIECES[g.next] and g.next or nil
  local keep = nextKind
  spawn(g.kind)
  nextKind = keep or nextKind
end

-- drawing

local function landing()
  local y = piece.y
  while fits(piece.cells, piece.x, y + 1) do y = y + 1 end
  return y
end

local function drawWell(flash)
  local here, ghost = {}, {}
  if piece and state ~= "over" then
    local gy = landing()
    for _, c in ipairs(piece.cells) do
      here[(piece.y + c[2]) * 100 + piece.x + c[1]] = true
      ghost[(gy + c[2]) * 100 + piece.x + c[1]] = true
    end
  end
  local colour = PIECES[piece.kind].colour
  local bgDot, fgDot = hex(C.bg), hex(C.raised)
  for y = 1, WH do
    local text, fg, bg = {}, {}, {}
    for x = 1, WW do
      local cell = grid[y][x]
      local t, f, b = "  ", fgDot .. fgDot, bgDot .. bgDot
      if flash and flash[y] then
        t, b = "  ", hex(C.text):rep(2)
      elseif here[y * 100 + x] then
        b = hex(ui.col(colour)):rep(2)
      elseif cell then
        b = hex(ui.col(cell)):rep(2)
      elseif ghost[y * 100 + x] then
        b = hex(C.surface):rep(2)      -- where it will land
      elseif x % 2 == 0 then
        t = " \7"
      end
      text[#text + 1], fg[#fg + 1], bg[#bg + 1] = t, f, b
    end
    term.setCursorPos(wx, y + 2)
    term.blit(table.concat(text), table.concat(fg), table.concat(bg))
  end
end

local function drawPanel()
  local pw = w - px + 1
  fill(px, 3, pw, floorY - 2, C.bg)
  put(px, 3, "Next", C.dim, C.bg)
  local np = PIECES[nextKind]
  for _, c in ipairs(np.cells) do put(px + c[1], 4 + c[2] - (np.n == 4 and 1 or 0), " ", nil, ui.col(np.colour)) end
  local rows = { { "Score", score }, { "Lines", lines }, { "Level", level }, { "Best", best } }
  for i, r in ipairs(rows) do
    local y = 4 + i * 3
    if y + 1 < floorY then
      put(px, y, r[1], C.dim, C.bg)
      put(px, y + 1, ui.fit(tostring(r[2]), pw), C.text, C.bg)
    end
  end
end

local function drawFrame()
  -- walls and floor of the well
  fill(wx - 1, 3, 1, WH, C.surface)
  fill(wx + WW * 2, 3, 1, WH, C.surface)
  fill(wx - 1, floorY, WW * 2 + 2, 1, C.surface)
  local bw = math.floor((w - 5) / 4)
  local bx = math.floor((w - (bw * 4 + 3)) / 2) + 1
  local labels = { { "\171", "left" }, { "\187", "right" }, { "Turn", "turn" }, { "Drop", "drop" } }
  for i, l in ipairs(labels) do
    app.button(bx + (i - 1) * (bw + 1), h - 1, l[1],
      { id = l[2], w = bw, h = 2, style = l[2] == "drop" and "filled" or "key" })
  end
end

local function endCard()
  card("game over", { { "score " .. score, C.text },
    { score > 0 and score >= best and "new best!" or ("best " .. best) } },
    { { "Again", "again", "filled" } })
end

local function pauseCard()
  card("Paused", { { "score " .. score, C.text } },
    { { "Resume", "resume", "filled" }, { "New game", "new" } })
end

local function draw()
  app.header("Drop", { action = state == "play" and "Pause" or nil })
  drawFrame()
  drawWell()
  drawPanel()
  if state == "over" then endCard() elseif state == "pause" then pauseCard() end
end

-- moves

local function shift(dx)
  if fits(piece.cells, piece.x + dx, piece.y) then piece.x = piece.x + dx drawWell() end
end

local function turn()
  local n = piece.n
  local cells = {}
  for i, c in ipairs(piece.cells) do cells[i] = { n - 1 - c[2], c[1] } end
  for _, dx in ipairs({ 0, -1, 1, -2, 2 }) do
    if fits(cells, piece.x + dx, piece.y) then
      piece.cells, piece.x = cells, piece.x + dx
      drawWell()
      return
    end
  end
end

-- the piece stays where it is: full rows flash and go, the next piece comes
local function lock()
  local colour = PIECES[piece.kind].colour
  for _, c in ipairs(piece.cells) do
    local cy = piece.y + c[2]
    if cy >= 1 then grid[cy][piece.x + c[1]] = colour end
  end
  local full, count = {}, 0
  for y = 1, WH do
    local n = 0
    for x = 1, WW do if grid[y][x] then n = n + 1 end end
    if n == WW then full[y] = true count = count + 1 end
  end
  if count > 0 then
    if ui.animations then
      for i = 1, 3 do
        drawWell(i % 2 == 1 and full or nil)
        sleep(0.06)
      end
    end
    local kept = {}
    for y = 1, WH do if not full[y] then kept[#kept + 1] = grid[y] end end
    grid = {}
    for _ = 1, count do grid[#grid + 1] = {} end
    for _, row in ipairs(kept) do grid[#grid + 1] = row end
    lines = lines + count
    score = score + ({ 10, 30, 60, 100 })[math.min(count, 4)] * level
    level = math.floor(lines / 6) + 1
  end
  if not spawn() then
    state = "over"
    if score > best then best = score end
    app.save("drop", { best = best })
    saveGame()
    drawWell()
    frame(0.3)
    draw()
    return
  end
  if score > best then best = score end
  drawWell()
  drawPanel()
  schedule(speed())
end

local function fall()
  if fits(piece.cells, piece.x, piece.y + 1) then
    piece.y = piece.y + 1
    drawWell()
    return true
  end
  lock()
  return false
end

local function hardDrop()
  local y = landing()
  score = score + 2 * (y - piece.y)
  piece.y = y
  drawWell()
  frame(0.03)
  lock()
end

-- the start screen
local function startScreen()
  app.header("Drop")
  local demo = { 1, 5, 2 }
  local x = math.floor((w - 20) / 2) + 1
  for i, d in ipairs(demo) do
    local p = PIECES[d]
    for _, c in ipairs(p.cells) do put(x + (i - 1) * 8 + c[1] * 2, 4 + c[2], "  ", nil, ui.col(p.colour)) end
  end
  local y = 8
  for _, line in ipairs(ui.wrap("Pieces of 3 and 4 blocks fall into the well. Fill a row to clear it.", w - 4)) do
    centre(y, line, C.dim, C.bg)
    y = y + 1
  end
  centre(y + 1, "best " .. best, C.text, C.bg)
  local g = savedGame()
  if g then
    app.button(4, h - 4, "Resume", { id = "resume", style = "filled", w = w - 6 })
    app.button(4, h - 2, "New game", { id = "play", w = w - 6 })
  else
    app.button(4, h - 2, "Play", { id = "play", style = "filled", w = w - 6 })
  end
  while true do
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if id == "close" then return false end
    if event == "key" and (a == keys.enter or a == keys.space) then id = g and "resume" or "play" end
    if id == "resume" then resume(g) return true end
    if id == "play" then newGame() return true end
  end
end

-- main loop

if not startScreen() then return end
draw()
schedule(speed())
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then
    if score > best then best = score end
    app.save("drop", { best = best })
    saveGame()
    return
  end
  if event == "key" and state == "play" then
    if a == keys.left or a == keys.a then id = "left"
    elseif a == keys.right or a == keys.d then id = "right"
    elseif a == keys.up or a == keys.w then id = "turn"
    elseif a == keys.space then id = "drop"
    elseif a == keys.p then id = "action"
    elseif a == keys.down or a == keys.s then
      if fall() then score = score + 1 drawPanel() end
    end
  elseif event == "key" and state == "pause" and (a == keys.p or a == keys.enter) then id = "resume"
  end
  if state == "play" then
    if id == "left" then shift(-1)
    elseif id == "right" then shift(1)
    elseif id == "turn" then turn()
    elseif id == "drop" then hardDrop()
    elseif id == "action" then
      state = "pause"
      draw()
    elseif event == "timer" and a == tick then
      if fall() then schedule(speed()) end
    elseif event == "mouse_click" and not id and c >= 3 and c < 3 + WH and b >= wx and b < wx + WW * 2 then
      -- a tap in the well: left half moves left, right half right
      shift(b < wx + WW and -1 or 1)
    end
    if state == "play" and (id or event == "mouse_click") then rearm() end
  elseif id == "resume" then
    state = "play"
    draw()
    schedule(speed())
  elseif id == "new" or id == "again" then
    newGame()
    draw()
    schedule(speed())
  end
end
