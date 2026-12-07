-- Todo: lists (Today, Shopping, ...) with items to tick off. tap an item to tick it, done items
-- move down. Edit: rename or delete items, rename or delete the list
local ui, C = app.ui, app.C

local COLOURS = { colours.blue, colours.orange, colours.green, colours.purple, colours.red, colours.cyan, colours.pink, colours.yellow }

local data = app.load("todo", nil)
if type(data) ~= "table" or type(data.lists) ~= "table" then
  data = { lists = {
    { name = "Today", colour = 1, items = {} },
    { name = "Shopping", colour = 2, items = {} },
  } }
end

local function save() app.save("todo", data) end

local function openCount(list)
  local n = 0
  for _, item in ipairs(list.items) do if not item.done then n = n + 1 end end
  return n
end

-- open items first, done ones below, each in the order they had
local function sortItems(list)
  local open, done = {}, {}
  for _, item in ipairs(list.items) do
    if item.done then done[#done + 1] = item else open[#open + 1] = item end
  end
  for _, item in ipairs(done) do open[#open + 1] = item end
  list.items = open
end

local function clean(text) return ((text or ""):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 60)) end

-- dialogs draw from their own buffers: make them redraw everything. alerts over a screen that was
-- not drawn from a buffer can't slide in cleanly, so they just appear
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

local function listColour(list) return COLOURS[list.colour or 1] or colours.blue end

-- one list: returns when going back to the lists
local function showList(list)
  local editing = false
  local scroll, hover = 0, nil
  local w, h, top, rowsShown

  local function drawRow(i)
    local item = list.items[i]
    local y = top + i - scroll - 1
    if not item or y < top or y >= top + rowsShown then return end
    local bg = hover == i and C.raised or C.surface
    ui.fill(term, 2, y, w - 2, 1, bg)
    if item.done then ui.put(term, 3, y, "\7", app.colour(colours.green), bg)
    else ui.put(term, 3, y, "o", app.colour(listColour(list)), bg) end
    local room = w - 6 - (editing and 9 or 0)
    ui.put(term, 5, y, ui.fit(item.text, room), item.done and C.dim or C.text, bg)
    if editing then
      app.button(w - 8, y, "Delete", { style = "filled", colour = colours.red, id = "del:" .. i, w = 8 })
    end
  end

  local function draw()
    w, h = app.header(list.name, { back = "Lists", action = editing and "Done" or "Edit" })
    top = 5
    rowsShown = h - 2 - top
    local open = openCount(list)
    local info = ("%d open, %d done"):format(open, #list.items - open)
    ui.put(term, 3, 3, ui.fit(info, w - 4), C.dim, C.bg)
    scroll = math.max(0, math.min(scroll, #list.items - rowsShown))
    if #list.items == 0 then
      app.centre(top + 2, "nothing to do", C.dim, C.bg)
      app.centre(top + 3, ui.fit("add something below", w - 2), C.dim, C.bg)
    end
    for i = scroll + 1, math.min(#list.items, scroll + rowsShown) do drawRow(i) end
    local scrollable = #list.items > rowsShown
    local right = w - 1
    if scrollable then
      app.button(w - 4, h, "\31", { id = "down", w = 4, disabled = scroll >= #list.items - rowsShown })
      app.button(w - 9, h, "\30", { id = "up", w = 4, disabled = scroll == 0 })
      right = w - 10
    end
    if editing then
      local half = math.floor((right - 2) / 2)
      app.button(2, h, "Rename", { id = "rename", w = half })
      app.button(3 + half, h, "Delete list", { style = "danger", id = "dellist", w = right - 2 - half })
    else
      app.button(2, h, "+ Add item", { style = "filled", id = "add", w = right - 1, colour = listColour(list) })
    end
  end

  draw()
  while true do
    local event, a, b, c = os.pullEvent()
    local id = app.event(event, a, b, c)
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) and not editing then id = "add" end
    if id == "close" then return end
    if id == "action" then
      editing = not editing
      draw()
    elseif id == "add" then
      local text = clean(dialog(app.ask, "New item", list.name, "", "what is there to do?"))
      if text ~= "" then
        -- after the open items
        local at = openCount(list) + 1
        table.insert(list.items, at, { text = text })
        if at > scroll + rowsShown then scroll = at - rowsShown end
        save()
      end
      draw()
    elseif id and id:sub(1, 4) == "del:" then
      table.remove(list.items, tonumber(id:sub(5)))
      save()
      draw()
    elseif id == "rename" then
      local name = clean(dialog(app.ask, "Rename list", "Name", list.name))
      if name ~= "" then list.name = name:sub(1, 20) save() end
      draw()
    elseif id == "dellist" then
      if dialog(app.confirm, "Delete list", "Delete \"" .. list.name .. "\" and its " .. #list.items .. " items?", "Delete") then
        for i, l in ipairs(data.lists) do if l == list then table.remove(data.lists, i) break end end
        save()
        return
      end
      draw()
    elseif id == "up" or id == "down" then
      scroll = scroll + (id == "up" and -(rowsShown - 1) or (rowsShown - 1))
      draw()
    elseif event == "mouse_scroll" then
      scroll = scroll + a
      draw()
    elseif event == "mouse_move" then
      local _, y = ui.moveXY(a, b, c)
      local i = y and y >= top and y < top + rowsShown and scroll + y - top + 1 or nil
      if not list.items[i or 0] then i = nil end
      if i ~= hover then
        local old = hover
        hover = i
        if old then drawRow(old) end
        if i then drawRow(i) end
      end
    elseif event == "mouse_click" and not id and c >= top and c < top + rowsShown and b >= 2 and b <= w - 1 then
      local i = scroll + c - top + 1
      local item = list.items[i]
      if item and editing then
        local text = clean(dialog(app.ask, "Change item", list.name, item.text))
        if text ~= "" then item.text = text save() end
        draw()
      elseif item then
        item.done = not item.done
        -- the tick shows, then the item moves to its place
        hover = i
        drawRow(i)
        if ui.animations then sleep(0.1) end
        hover = nil
        sortItems(list)
        save()
        draw()
      end
    end
  end
end

local enter = "push"
while true do
  local rows = {}
  local total = 0
  for i, list in ipairs(data.lists) do
    local n = openCount(list)
    total = total + n
    rows[#rows + 1] = { id = "l:" .. i, label = list.name, detail = tostring(n), icon = " ", iconColour = listColour(list), chevron = true }
  end
  local id = dialog(app.list, {
    title = "Todo", subtitle = total == 1 and "1 thing to do" or (total .. " things to do"),
    back = true, backLabel = "Home", action = "New", enter = enter,
    sections = {
      { title = "My lists", rows = rows },
      { rows = { { id = "new", label = "+ New list", centre = true } } },
    },
  })
  enter = nil
  if id == "back" or id == nil then save() return end
  if id == "new" or id == "action" then
    local name = clean(dialog(app.ask, "New list", "Name", "", "e.g. Today, Shopping, Base"))
    if name ~= "" then
      local used = {}
      for _, l in ipairs(data.lists) do used[l.colour or 1] = true end
      local colour = #data.lists % #COLOURS + 1
      for i = 1, #COLOURS do if not used[i] then colour = i break end end
      data.lists[#data.lists + 1] = { name = name:sub(1, 20), colour = colour, items = {} }
      save()
      showList(data.lists[#data.lists])
    end
  elseif type(id) == "string" and id:sub(1, 2) == "l:" then
    local list = data.lists[tonumber(id:sub(3))]
    if list then showList(list) end
  end
end
