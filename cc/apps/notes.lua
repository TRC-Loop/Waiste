-- Notes: short notes, kept on this pocket. a list of notes, tap one to edit it: type, tap in the
-- text to move the cursor, Done saves. New and Delete are buttons
local ui, C = app.ui, app.C

local folder = app.data("notes")
if not fs.exists(folder) then fs.makeDir(folder) end

local function read(path)
  if not fs.exists(path) then return "" end
  local f = fs.open(path, "r")
  local text = f.readAll() or ""
  f.close()
  return text
end

local function write(path, text)
  local f = fs.open(path, "w")
  f.write(text)
  f.close()
end

local function clean(name)
  return ((name or ""):gsub("[^%w%-_ ]", ""):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 20))
end

-- dialogs draw from their own buffers: make them redraw everything. alerts over a screen that
-- was not drawn from a buffer can't slide in cleanly, so they just appear
local function dialog(fn, ...)
  ui.forget()
  local anim = ui.animations
  if fn == app.confirm then ui.animations = false end
  local r = table.pack(pcall(fn, ...))
  ui.animations = anim
  ui.last = nil
  ui.forget()
  if not r[1] then error(r[2], 0) end
  return table.unpack(r, 2, r.n)
end

local function newNote()
  local name = dialog(app.ask, "New note", "Name", "", "letters, digits, - and _")
  name = clean(name)
  if name == "" then return nil end
  local path = fs.combine(folder, name)
  if not fs.exists(path) then write(path, "") end
  return name
end

-- the editor. returns when the note is closed
local function edit(name)
  local path = fs.combine(folder, name)
  local lines = {}
  for l in (read(path) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  if #lines > 1 and lines[#lines] == "" then lines[#lines] = nil end
  if #lines == 0 then lines[1] = "" end
  local cy, cx = #lines, #lines[#lines]      -- cursor: line, chars before it
  local scroll = 0
  local dirty = false
  local w, h, top, tw, rowsShown, visual

  local function layout()
    visual = {}
    for i, l in ipairs(lines) do
      for r = 0, math.floor(#l / tw) do
        visual[#visual + 1] = { line = i, start = r * tw, text = l:sub(r * tw + 1, r * tw + tw) }
      end
    end
  end

  local function cursorRow()
    for v, row in ipairs(visual) do
      if row.line == cy and cx >= row.start and cx < row.start + tw then return v end
    end
    return #visual
  end

  local function draw()
    w, h = app.header(name, { back = "Notes", action = "Done" })
    top, tw = 4, w - 2
    rowsShown = h - 2 - top + 1
    layout()
    local v = cursorRow()
    if v <= scroll then scroll = v - 1 end
    if v > scroll + rowsShown then scroll = v - rowsShown end
    scroll = math.max(0, math.min(scroll, math.max(0, #visual - rowsShown)))
    local info = ("%d lines%s"):format(#lines, dirty and ", edited" or "")
    ui.put(term, 2, 3, ui.fit(info, w - 2), C.dim, C.bg)
    for i = 1, rowsShown do
      local row = visual[scroll + i]
      if row then ui.put(term, 2, top + i - 1, row.text, C.text, C.bg) end
    end
    app.button(2, h, "Delete", { style = "danger", id = "delete", w = 8 })
    if #visual > rowsShown then
      app.button(w - 9, h, "\30", { id = "up", w = 4, disabled = scroll == 0 })
      app.button(w - 4, h, "\31", { id = "down", w = 4, disabled = scroll >= #visual - rowsShown })
    end
    local row = visual[v]
    local sy = top + v - scroll - 1
    term.setTextColour(app.accent)
    term.setCursorPos(2 + cx - row.start, sy)
    term.setCursorBlink(sy >= top and sy < top + rowsShown)
  end

  local function save()
    if dirty then write(path, table.concat(lines, "\n")) end
    dirty = false
  end

  local function moveVertical(d)
    local v = cursorRow()
    local target = visual[v + d]
    if not target then return end
    local col = cx - visual[v].start
    cy = target.line
    cx = math.min(#lines[cy], target.start + col)
  end

  local function insert(text)
    for ch in text:gmatch(".") do
      if ch == "\n" then
        local l = lines[cy]
        lines[cy] = l:sub(1, cx)
        table.insert(lines, cy + 1, l:sub(cx + 1))
        cy, cx = cy + 1, 0
      elseif ch:byte() >= 32 then
        local l = lines[cy]
        lines[cy] = l:sub(1, cx) .. ch .. l:sub(cx + 1)
        cx = cx + 1
      end
    end
    dirty = true
  end

  draw()
  while true do
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if id == "close" or id == "action" then
      term.setCursorBlink(false)
      save()
      return
    elseif id == "delete" then
      term.setCursorBlink(false)
      if dialog(app.confirm, "Delete note", "Delete \"" .. name .. "\"?", "Delete") then
        fs.delete(path)
        return
      end
    elseif id == "up" then scroll = math.max(0, scroll - rowsShown + 1) cy = visual[scroll + 1].line cx = visual[scroll + 1].start
    elseif id == "down" then
      scroll = math.min(#visual - rowsShown, scroll + rowsShown - 1)
      cy, cx = visual[scroll + 1].line, visual[scroll + 1].start
    elseif event == "char" or event == "paste" then insert(a)
    elseif event == "key" then
      if a == keys.enter or a == keys.numPadEnter then insert("\n")
      elseif a == keys.backspace then
        if cx > 0 then
          lines[cy] = lines[cy]:sub(1, cx - 1) .. lines[cy]:sub(cx + 1)
          cx = cx - 1
          dirty = true
        elseif cy > 1 then
          cx = #lines[cy - 1]
          lines[cy - 1] = lines[cy - 1] .. lines[cy]
          table.remove(lines, cy)
          cy = cy - 1
          dirty = true
        end
      elseif a == keys.left then
        if cx > 0 then cx = cx - 1 elseif cy > 1 then cy = cy - 1 cx = #lines[cy] end
      elseif a == keys.right then
        if cx < #lines[cy] then cx = cx + 1 elseif cy < #lines then cy, cx = cy + 1, 0 end
      elseif a == keys.up then moveVertical(-1)
      elseif a == keys.down then moveVertical(1)
      elseif a == keys.home then cx = 0
      elseif a == keys["end"] then cx = #lines[cy]
      end
    elseif event == "mouse_scroll" then
      scroll = math.max(0, math.min(#visual - rowsShown, scroll + a))
      local row = visual[scroll + 1]
      if row and (cursorRow() <= scroll or cursorRow() > scroll + rowsShown) then cy, cx = row.line, row.start end
    elseif event == "mouse_click" and c >= top and c < top + rowsShown then
      -- tap in the text: the cursor goes there (or to the end of the text below it)
      local row = visual[scroll + c - top + 1] or visual[#visual]
      cy = row.line
      cx = math.min(#lines[cy], row.start + math.max(0, b - 2), row.start + #row.text)
    end
    draw()
  end
end

local enter = "push"
while true do
  local files = fs.list(folder)
  table.sort(files)
  local rows = {}
  for _, file in ipairs(files) do
    local first = ""
    for l in (read(fs.combine(folder, file)) .. "\n"):gmatch("([^\n]*)\n") do
      if l:match("%S") then first = l:gsub("^%s+", "") break end
    end
    rows[#rows + 1] = { id = "n:" .. file, label = file, detail = first, chevron = true }
  end
  local id = dialog(app.list, {
    title = "Notes", subtitle = #files == 1 and "1 note" or (#files .. " notes"), back = true, backLabel = "Home", action = "New",
    enter = enter,
    sections = {
      { rows = { { id = "new", label = "+ New note", centre = true } } },
      { rows = rows, footer = #rows > 0 and "tap a note to read or change it" or nil },
    },
  })
  enter = nil
  if id == "back" or id == nil then return end
  local name
  if id == "new" or id == "action" then name = newNote()
  elseif type(id) == "string" and id:sub(1, 2) == "n:" then name = id:sub(3) end
  if name then edit(name) end
end
