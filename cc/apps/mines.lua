-- Mines: open every safe cell of the field. numbers tell how many mines touch a cell.
-- tap = dig (or flag, switch with the Dig / Flag buttons), right click = flag. the first dig is
-- never a mine. best times per size are kept on this pocket
local C, ui = app.C, app.ui

-- drawing helpers

local function put(x, y, s, fg, bg) ui.put(term.current(), x, y, s, fg, bg) end
local function fill(x, y, w, h, bg) ui.fill(term.current(), x, y, w, h, bg) end
local function centre(y, s, fg, bg, x0, w) ui.centre(term.current(), y, s, fg, bg, x0, w) end
local function frame(n) if ui.animations then sleep(n or 0.05) end end
local function clock(s) s = math.floor(s or 0) return ("%d:%02d"):format(math.floor(s / 60), s % 60) end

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

-- the game

local NUMBER = { colours.blue, colours.green, colours.red, colours.purple, colours.orange, colours.cyan,
  colours.magenta, colours.pink }
local SIZES = { "small", "medium", "large" }
local LABEL = { small = "Small", medium = "Medium", large = "Large" }

local saved = app.load("mines", {})
saved.best = saved.best or {}
local size = saved.size or "small"

local w, h = term.getSize()
local function sizeOf(name)
  local maxC = math.min(30, math.floor((w - 2) / 2))
  local maxR = h - 6
  if name == "small" then return math.min(8, maxC), math.min(8, maxR), 10 end
  if name == "medium" then return math.min(10, maxC), math.min(11, maxR), 16 end
  return maxC, maxR, math.floor(maxC * maxR * 0.17)
end

local cols, rows, mineCount
local cells          -- cells[r][c] = { mine, n, open, flag }
local placed, over, mode
local started, stopped
local opened, flags
local bx, by, cw     -- board position and cell width
local hover
local tick

local function new()
  cols, rows, mineCount = sizeOf(size)
  cells = {}
  for r = 1, rows do
    cells[r] = {}
    for c = 1, cols do cells[r][c] = { mine = false, n = 0, open = false, flag = false } end
  end
  placed, over, mode = false, nil, "dig"
  started, stopped = nil, nil
  opened, flags = 0, 0
  cw = cols * 2 <= w - 2 and 2 or 1
  bx = math.floor((w - cols * cw) / 2) + 1
  by = 4 + math.max(0, math.floor((h - 6 - rows) / 2))
end

local function around(r, c, fn)
  for dr = -1, 1 do
    for dc = -1, 1 do
      local rr, cc = r + dr, c + dc
      if (dr ~= 0 or dc ~= 0) and cells[rr] and cells[rr][cc] then fn(rr, cc, cells[rr][cc]) end
    end
  end
end

-- mines go anywhere but the first cell (and its neighbours, if there is room)
local function place(r0, c0)
  local spots, near = {}, {}
  for r = 1, rows do
    for c = 1, cols do
      local close = math.abs(r - r0) <= 1 and math.abs(c - c0) <= 1
      if not close then spots[#spots + 1] = { r, c }
      elseif r ~= r0 or c ~= c0 then near[#near + 1] = { r, c } end
    end
  end
  if #spots < mineCount then for _, s in ipairs(near) do spots[#spots + 1] = s end end
  for i = 1, math.min(mineCount, #spots) do
    local j = math.random(i, #spots)
    spots[i], spots[j] = spots[j], spots[i]
    cells[spots[i][1]][spots[i][2]].mine = true
  end
  for r = 1, rows do
    for c = 1, cols do
      local n = 0
      around(r, c, function(_, _, cell) if cell.mine then n = n + 1 end end)
      cells[r][c].n = n
    end
  end
  placed = true
  started = os.clock()
end

local function elapsed()
  if not started then return 0 end
  return (stopped or os.clock()) - started
end

-- drawing

local function drawCell(r, c)
  local cell = cells[r][c]
  local x, y = bx + (c - 1) * cw, by + r - 1
  local hidden = (r + c) % 2 == 0 and C.surface or C.raised
  if hover and hover[1] == r and hover[2] == c and not cell.open and not over then hidden = C.dim end
  local text, fg, bg = "", C.text, hidden
  if cell.open then
    bg = C.bg
    if cell.mine then text, bg, fg = "*", ui.col(colours.red), ui.on(colours.red)
    elseif cell.n > 0 then text, fg = tostring(cell.n), ui.col(NUMBER[cell.n]) end
  elseif over and cell.mine and not cell.flag then
    text, fg = "*", over == "win" and ui.col(colours.green) or ui.col(colours.red)
  elseif cell.flag then
    text, fg = "\16", ui.col(colours.red)
    if over == "lose" and not cell.mine then text, fg = "x", C.dim end
  end
  if cw == 2 then text = (" " .. text .. " "):sub(1, 2) end
  if text == "" then text = " " end
  put(x, y, text, fg, bg)
end

local function drawBoard()
  for r = 1, rows do for c = 1, cols do drawCell(r, c) end end
end

local function drawInfo()
  fill(1, 3, w, 1, C.bg)
  put(2, 3, "\4 " .. (mineCount - flags), ui.col(colours.red), C.bg)
  local s = clock(elapsed())
  put(w - #s, 3, s, C.dim, C.bg)
  local label = ("%dx%d"):format(cols, rows)
  centre(3, label, C.dim, C.bg)
end

local function drawButtons()
  app.button(2, h - 1, "Dig", { id = "dig", w = 6, selected = mode == "dig" })
  app.button(8, h - 1, "Flag", { id = "flag", w = 6, selected = mode == "flag", colour = colours.red })
  app.button(w - 6, h - 1, "New", { id = "new", w = 6 })
end

local function endCard()
  local secs = math.floor(elapsed())
  local best = saved.best[size]
  local lines = { { "time " .. clock(secs), C.text } }
  if over == "win" then
    if best == secs and saved.fresh then lines[#lines + 1] = { "new best!", ui.col(colours.green) }
    elseif best then lines[#lines + 1] = { "best " .. clock(best) } end
  else
    lines[#lines + 1] = { best and ("best " .. clock(best)) or "no best yet" }
  end
  card(over == "win" and "Field cleared" or "Boom!", lines,
    { { "New game", "again", "filled" }, { "Look", "look" } })
end

local showCard = false
local function draw()
  app.header("Mines")
  drawInfo()
  drawBoard()
  drawButtons()
  if showCard then endCard() end
end

local function rearm() tick = os.startTimer(1) end

-- moves

local function finish(result)
  over, stopped = result, os.clock()
  saved.fresh = false
  if result == "win" then
    for r = 1, rows do for c = 1, cols do
      if cells[r][c].mine and not cells[r][c].flag then cells[r][c].flag = true flags = flags + 1 end
    end end
    local secs = math.floor(elapsed())
    if not saved.best[size] or secs < saved.best[size] then
      saved.best[size] = secs
      saved.fresh = true
    end
    app.save("mines", { size = size, best = saved.best })
  else
    -- show the mines one after another, quickly
    local shown = 0
    for r = 1, rows do for c = 1, cols do
      if cells[r][c].mine then
        drawCell(r, c)
        shown = shown + 1
        if shown % 4 == 0 then frame(0.02) end
      end
    end end
  end
  drawBoard()
  drawInfo()
  frame(0.3)
  showCard = true
  draw()
end

-- opens cells from (r, c) outwards, ring by ring
local function flood(r, c)
  local ring = { { r, c } }
  cells[r][c].open = true
  opened = opened + 1
  local rings = 0
  while #ring > 0 do
    for _, p in ipairs(ring) do drawCell(p[1], p[2]) end
    rings = rings + 1
    if rings <= 12 then frame(0.03) end
    local nextRing = {}
    for _, p in ipairs(ring) do
      if cells[p[1]][p[2]].n == 0 then
        around(p[1], p[2], function(rr, cc, cell)
          if not cell.open and not cell.flag and not cell.mine then
            cell.open = true
            opened = opened + 1
            nextRing[#nextRing + 1] = { rr, cc }
          end
        end)
      end
    end
    ring = nextRing
  end
end

local function checkWin()
  if not over and opened == rows * cols - mineCount then finish("win") end
end

local function dig(r, c)
  local cell = cells[r][c]
  if cell.flag then return end
  if not placed then place(r, c) end
  if cell.open then
    -- tapping a number whose mines are all flagged opens the rest around it
    if cell.n == 0 then return end
    local f = 0
    around(r, c, function(_, _, n) if n.flag then f = f + 1 end end)
    if f ~= cell.n then return end
    local boom = false
    around(r, c, function(rr, cc, n)
      if not n.open and not n.flag and not boom then
        if n.mine then n.open = true boom = true else flood(rr, cc) end
      end
    end)
    if boom then finish("lose") return end
    checkWin()
    return
  end
  if cell.mine then
    cell.open = true
    finish("lose")
    return
  end
  flood(r, c)
  checkWin()
end

local function flag(r, c)
  local cell = cells[r][c]
  if cell.open then return end
  cell.flag = not cell.flag
  flags = flags + (cell.flag and 1 or -1)
  drawCell(r, c)
  drawInfo()
end

local function cellAt(x, y)
  if x < bx or y < by then return nil end
  local c, r = math.floor((x - bx) / cw) + 1, y - by + 1
  if c >= 1 and c <= cols and r >= 1 and r <= rows then return r, c end
end

-- the start screen: pick a size, Play

local function startScreen()
  while true do
    app.header("Mines")
    -- a little picture of the game
    local art = { { C.surface, "" }, { C.bg, "1", colours.blue }, { C.bg, "2", colours.green },
      { C.raised, "\16", colours.red }, { C.surface, "" } }
    local ax = math.floor((w - #art * 2) / 2) + 1
    for i, a in ipairs(art) do
      put(ax + (i - 1) * 2, 4, (" " .. a[2] .. " "):sub(1, 2), a[3] and ui.col(a[3]) or C.text, a[1])
    end
    local y = 6
    for _, line in ipairs(ui.wrap("Open every safe cell. A number tells how many mines touch it.", w - 4)) do
      centre(y, line, C.dim, C.bg)
      y = y + 1
    end
    y = y + 1
    centre(y, "Size", C.text, C.bg)
    y = y + 1
    local widths = { 7, 8, 7 }
    local total = widths[1] + widths[2] + widths[3] + 2
    local x = math.floor((w - total) / 2) + 1
    for i, name in ipairs(SIZES) do
      app.button(x, y, LABEL[name], { id = name, w = widths[i], selected = size == name })
      x = x + widths[i] + 1
    end
    local c0, r0, m0 = sizeOf(size)
    centre(y + 1, ("%dx%d, %d mines"):format(c0, r0, m0), C.dim, C.bg)
    local best = saved.best[size]
    centre(y + 3, best and ("best " .. clock(best)) or "no best yet", C.dim, C.bg)
    app.button(4, h - 2, "Play", { id = "play", style = "filled", w = w - 6 })
    while true do
      local event, a, b, c = os.pullEvent()
      local id = app.event(event, a, b, c)
      if id == "close" then return false end
      if id == "play" or (event == "key" and (a == keys.enter or a == keys.space)) then
        saved.size = size
        app.save("mines", { size = size, best = saved.best })
        return true
      end
      if LABEL[id] then size = id break end
    end
  end
end

-- main loop

if not startScreen() then return end
new()
showCard = false
draw()
rearm()
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  if id == "close" then return end
  if event == "key" and a == keys.f then id = mode == "dig" and "flag" or "dig" end
  if event == "key" and a == keys.n then id = "new" end
  if id == "dig" or id == "flag" then
    mode = id
    drawButtons()
  elseif id == "new" or id == "again" then
    if not startScreen() then return end
    new()
    showCard = false
    draw()
  elseif id == "look" then
    showCard = false
    draw()
  elseif event == "timer" and a == tick then
    if started and not over and not showCard then drawInfo() end
  elseif event == "mouse_move" and not showCard then
    local x, y = ui.moveXY(a, b, c)
    local r, col = cellAt(x or 0, y or 0)
    local old = hover
    hover = r and { r, col } or nil
    if old and cells[old[1]] then drawCell(old[1], old[2]) end
    if hover then drawCell(r, col) end
  elseif event == "mouse_click" and not id and not over and not showCard then
    local r, col = cellAt(b, c)
    if r then
      if a == 2 or mode == "flag" then flag(r, col) else dig(r, col) end
      if not over then drawInfo() end
    end
  end
  if id or event == "mouse_click" or (event == "timer" and a == tick) then rearm() end
end
