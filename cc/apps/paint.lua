-- Paint: pixel pictures, one screen cell per pixel. tap or drag to draw; pen, fill bucket, eraser,
-- brush size 1 or 2, undo. pictures are .nfp files (CC's paint format, the `paint` program opens
-- them too) and can be the home screen wallpaper. uses the real 16 colours while it runs
local ui, C = app.ui, app.C

local folder = app.data("paint")
local HEX = "0123456789abcdef"

local function col(ch) return 2 ^ (HEX:find(ch, 1, true) - 1) end

local function clean(name)
  return ((name or ""):gsub("[^%w%-_]", ""):sub(1, 20))
end

-- dialogs draw from their own buffers: make them redraw everything. alerts over a screen that was
-- not drawn from a buffer can't slide in cleanly, so they just appear
local function dialog(fn, ...)
  ui.forget()
  local anim = ui.animations
  if fn == app.confirm or fn == app.message then ui.animations = false end
  local r = table.pack(pcall(fn, ...))
  ui.animations = anim
  ui.last = nil
  ui.forget()
  if not r[1] then error(r[2], 0) end
  return table.unpack(r, 2, r.n)
end

local function main()
  local w, h = term.getSize()
  local top = 4                              -- canvas: rows top .. h - 1
  local cw, ch = w, h - top
  local img, imgW, imgH = {}, cw, ch         -- img[y][x] = hex digit or " "
  local name, dirty = nil, false
  local tool, size, colour = "pen", 1, "f"   -- colour: hex digit
  local undo, stroke = {}, nil
  local lastX, lastY

  local function blank()
    img, imgW, imgH = {}, cw, ch
    for y = 1, imgH do
      img[y] = {}
      for x = 1, imgW do img[y][x] = " " end
    end
  end
  blank()

  local function get(x, y) return img[y] and img[y][x] end

  local function drawPixel(x, y)
    if x < 1 or y < 1 or x > cw or y > ch then return end
    local v = get(x, y) or " "
    term.setCursorPos(x, top + y - 1)
    if v == " " then
      term.setBackgroundColour(colours.black)
      term.setTextColour(colours.grey)
      term.write("\183")
    else
      term.setBackgroundColour(col(v))
      term.write(" ")
    end
  end

  local function drawCanvas()
    for y = 1, ch do
      local text, fg, bg = {}, {}, {}
      for x = 1, cw do
        local v = get(x, y) or " "
        if v == " " then text[x], fg[x], bg[x] = "\183", "7", "f"
        else text[x], fg[x], bg[x] = " ", "0", v end
      end
      term.setCursorPos(1, top + y - 1)
      term.blit(table.concat(text), table.concat(fg), table.concat(bg))
    end
  end

  local function paletteWidth() return math.max(1, math.min(3, math.floor((w - 5) / 16))) end

  local function drawPalette()
    local pw = paletteWidth()
    term.setCursorPos(1, h)
    term.setBackgroundColour(colours.black)
    term.clearLine()
    for i = 1, 16 do
      local c = HEX:sub(i, i)
      local x = (i - 1) * pw + 1
      term.setCursorPos(x, h)
      term.setBackgroundColour(col(c))
      term.setTextColour(c == "0" and colours.black or colours.white)
      term.write(((c == colour and tool ~= "eraser") and "\7" or " ") .. (" "):rep(pw - 1))
    end
    -- what draws now
    local x = 16 * pw + 2
    if x + 2 <= w then
      term.setCursorPos(x, h)
      if tool == "eraser" then
        term.setBackgroundColour(colours.black)
        term.setTextColour(colours.grey)
        term.write("\183\183\183")
      else
        term.setBackgroundColour(col(colour))
        term.write("   ")
      end
    end
  end

  local TOOLS = { { "pen", "Pen" }, { "fill", "Fill" }, { "eraser", w >= 40 and "Eraser" or "Rub" } }

  local function draw()
    w, h = app.header(ui.fit((name or "Paint") .. (dirty and "*" or ""), w - 14), { action = "File" })
    local x = 1
    for _, t in ipairs(TOOLS) do
      app.button(x, 3, t[2], { id = "t:" .. t[1], w = #t[2] + 1 + (w >= 40 and 1 or 0), selected = tool == t[1] })
      x = x + #t[2] + 2 + (w >= 40 and 2 or 0)
    end
    local sz = "x" .. size
    app.button(x, 3, sz, { id = "size", w = #sz + 1 })
    x = x + #sz + 2
    app.button(w - 4, 3, "Undo", { id = "undo", w = 5, style = "plain", disabled = #undo == 0 })
    drawCanvas()
    drawPalette()
  end

  local function set(x, y, v)
    if x < 1 or y < 1 or x > imgW or y > imgH then return end
    local old = img[y][x]
    if old == v then return end
    local key = x .. "," .. y
    if stroke and stroke[key] == nil then stroke[key] = old end
    img[y][x] = v
    dirty = true
    drawPixel(x, y)
  end

  local function beginStroke()
    stroke = {}
    undo[#undo + 1] = stroke
    while #undo > 10 do table.remove(undo, 1) end
  end

  local function dab(x, y)
    local v = tool == "eraser" and " " or colour
    for dy = 0, size - 1 do
      for dx = 0, size - 1 do set(x + dx, y + dy, v) end
    end
  end

  -- a line of dabs, so fast drags leave no gaps
  local function line(x0, y0, x1, y1)
    local steps = math.max(math.abs(x1 - x0), math.abs(y1 - y0))
    for i = 0, steps do
      local t = steps == 0 and 0 or i / steps
      dab(math.floor(x0 + (x1 - x0) * t + 0.5), math.floor(y0 + (y1 - y0) * t + 0.5))
    end
  end

  local function fill(x, y)
    local target = get(x, y)
    local v = colour
    if target == nil or target == v then return end
    local todo = { { x, y } }
    while #todo > 0 do
      local p = table.remove(todo)
      local px, py = p[1], p[2]
      if get(px, py) == target then
        set(px, py, v)
        todo[#todo + 1] = { px + 1, py }
        todo[#todo + 1] = { px - 1, py }
        todo[#todo + 1] = { px, py + 1 }
        todo[#todo + 1] = { px, py - 1 }
      end
    end
  end

  local function undoLast()
    local s = table.remove(undo)
    if not s then return end
    for key, old in pairs(s) do
      local x, y = key:match("(%d+),(%d+)")
      img[tonumber(y)][tonumber(x)] = old
    end
    dirty = true
  end

  -- files: one hex digit per pixel, " " = transparent, a line per row (trailing blanks cut)
  local function pathOf(n) return "/" .. fs.combine(folder, n .. ".nfp") end

  local function save(n)
    if not fs.exists(folder) then fs.makeDir(folder) end
    local lines = {}
    for y = 1, imgH do lines[y] = (table.concat(img[y]):gsub("%s+$", "")) end
    while #lines > 0 and lines[#lines] == "" do lines[#lines] = nil end
    local f = fs.open(pathOf(n), "w")
    f.write(table.concat(lines, "\n") .. "\n")
    f.close()
    name, dirty = n, false
  end

  local function open(n)
    local f = fs.open(pathOf(n), "r")
    if not f then return false end
    local text = f.readAll() or ""
    f.close()
    local rows = {}
    for l in (text .. "\n"):gmatch("([^\n]*)\n") do rows[#rows + 1] = l:gsub("\r", "") end
    while #rows > 0 and rows[#rows] == "" do rows[#rows] = nil end
    imgW, imgH = cw, math.max(ch, #rows)
    for _, l in ipairs(rows) do imgW = math.max(imgW, #l) end
    img = {}
    for y = 1, imgH do
      img[y] = {}
      local l = rows[y] or ""
      for x = 1, imgW do
        local c = l:sub(x, x):lower()
        img[y][x] = (c ~= "" and HEX:find(c, 1, true)) and c or " "
      end
    end
    name, dirty, undo = n, false, {}
    return true
  end

  local function askName(head)
    local n = clean(dialog(app.ask, head, "Name", name or "", "letters, digits, - and _"))
    if n == "" then return nil end
    return n
  end

  local function saveFirst()
    local n = name or askName("Save picture")
    if not n then return nil end
    save(n)
    return n
  end

  local function fileMenu()
    local id = dialog(app.choose, "File", {
      { id = "new", label = "New picture" },
      { id = "open", label = "Open...", chevron = true },
      { id = "save", label = "Save" },
      { id = "saveas", label = "Save as..." },
      { id = "wall", label = "Set as wallpaper", colour = colours.purple },
    })
    if id == "new" then
      if not dirty or dialog(app.confirm, "New picture", "Throw away the changes?", "New") then
        blank()
        name, dirty, undo = nil, false, {}
      end
    elseif id == "open" then
      local files = fs.exists(folder) and fs.list(folder) or {}
      local items = {}
      table.sort(files)
      for _, f in ipairs(files) do
        if f:match("%.nfp$") then items[#items + 1] = { id = f:sub(1, -5), label = f:sub(1, -5) } end
      end
      if #items == 0 then dialog(app.message, "Open", "no pictures saved yet")
      else
        local n = dialog(app.choose, "Open", items)
        if n and (not dirty or dialog(app.confirm, "Open " .. n, "Throw away the changes?", "Open")) then open(n) end
      end
    elseif id == "save" then
      if saveFirst() then dialog(app.toast, "Saved") end
    elseif id == "saveas" then
      local n = askName("Save as")
      if n then save(n) dialog(app.toast, "Saved") end
    elseif id == "wall" then
      local n = saveFirst()
      if n then
        if app.setWallpaper(pathOf(n)) then dialog(app.toast, "Wallpaper set")
        else dialog(app.message, "Wallpaper", "only in the pocket OS") end
      end
    end
  end

  draw()
  while true do
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if id == "close" then
      if not dirty or dialog(app.confirm, "Close Paint", "The picture is not saved.", "Close") then return end
      draw()
    elseif id == "action" then
      fileMenu()
      draw()
    elseif id and id:sub(1, 2) == "t:" then
      tool = id:sub(3)
      draw()
    elseif id == "size" then
      size = size == 1 and 2 or 1
      draw()
    elseif id == "undo" then
      undoLast()
      draw()
    elseif event == "char" and (a == "u" or a == "z") then
      undoLast()
      draw()
    elseif event == "mouse_click" and not id and c == h then
      -- the colours at the bottom
      local i = math.floor((b - 1) / paletteWidth()) + 1
      if i <= 16 then
        colour = HEX:sub(i, i)
        if tool == "eraser" then tool = "pen" end
        draw()
      end
    elseif (event == "mouse_click" or event == "mouse_drag") and not id then
      local x, y = b, c - top + 1
      if y >= 1 and y <= ch then
        if event == "mouse_click" then
          local before = #undo
          beginStroke()
          if tool == "fill" then fill(x, y)
          elseif a == 2 then
            local t = tool
            tool = "eraser"
            dab(x, y)
            tool = t
          else dab(x, y) end
          if next(stroke) == nil then table.remove(undo) end
          lastX, lastY = x, y
          if before == 0 and #undo > 0 then draw() end   -- Undo becomes active
        elseif tool ~= "fill" and lastX and stroke then
          line(lastX, lastY, x, y)
          if next(stroke) ~= nil and undo[#undo] ~= stroke then undo[#undo + 1] = stroke end
          lastX, lastY = x, y
        end
      end
    elseif event == "mouse_up" then
      lastX, lastY = nil, nil
    end
  end
end

ui.restorePalette()
local ok, err = pcall(main)
ui.applyTheme(ui.theme)
ui.forget()
if not ok then error(err, 0) end
