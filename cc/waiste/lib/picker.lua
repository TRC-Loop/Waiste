-- full screen list picker with a scrollbar, for any terminal (colour or not)
--
--   local value = picker.choose({
--     title = "Pick a code",
--     subtitle = "type to filter",          -- optional
--     items = { { label = "DBSRV", detail = "WaisteDB server", value = "DBSRV", colour = colours.lime } },
--     cancel = true,                        -- backspace on an empty filter returns nil
--     accent = colours.cyan,                -- optional, else picker.accent, else lime
--   })
--
-- subtitle and items can also be functions: they are called on every redraw, so the list stays
-- live (redraw happens on any event, e.g. os.queueEvent("picker_refresh"))
--
-- arrow keys, page up/down, home/end, mouse wheel, click, drag the scrollbar, enter.
-- typing filters the list by label and detail.
local M = {}

local function palette(accent)
  if term.isColour() then
    accent = accent or colours.lime
    return { head = accent, headText = colours.black, text = colours.white, dim = colours.lightGrey,
      pick = accent, pickText = colours.black, track = colours.grey, thumb = accent, bg = colours.black }
  end
  return { head = colours.white, headText = colours.black, text = colours.white, dim = colours.lightGrey,
    pick = colours.white, pickText = colours.black, track = colours.grey, thumb = colours.white, bg = colours.black }
end

local function fit(text, width)
  text = tostring(text or "")
  if width <= 0 then return "" end
  if #text > width then return text:sub(1, math.max(0, width - 1)) .. "~" end
  return text .. (" "):rep(width - #text)
end

local function matches(item, filter)
  if filter == "" then return true end
  local f = filter:lower()
  return tostring(item.label):lower():find(f, 1, true) ~= nil
    or (item.detail and tostring(item.detail):lower():find(f, 1, true) ~= nil)
end

function M.choose(opts)
  local p = palette(opts.accent or M.accent)
  local function current(v) if type(v) == "function" then return v() end return v end
  local items = current(opts.items)
  local filter, selected, scroll = "", 1, 0
  local shown = items

  local function layout()
    local w, h = term.getSize()
    local top = opts.subtitle ~= nil and 3 or 2
    local bottom = h - 1
    return w, h, top, bottom, bottom - top + 1
  end

  local function refilter()
    shown = {}
    for _, item in ipairs(items) do
      if matches(item, filter) then shown[#shown + 1] = item end
    end
    selected = math.max(1, math.min(selected, #shown))
  end

  local function keepVisible()
    local _, _, _, _, rows = layout()
    if selected <= scroll then scroll = selected - 1 end
    if selected > scroll + rows then scroll = selected - rows end
    scroll = math.max(0, math.min(scroll, math.max(0, #shown - rows)))
  end

  local function thumb(rows)
    if #shown <= rows then return nil end
    local size = math.max(1, math.floor(rows * rows / #shown))
    local pos = math.floor((rows - size) * scroll / (#shown - rows) + 0.5)
    return pos, size
  end

  local function draw()
    if type(opts.items) == "function" then
      items = opts.items()
      local before = selected
      shown = {}
      for _, item in ipairs(items) do
        if matches(item, filter) then shown[#shown + 1] = item end
      end
      selected = math.max(1, math.min(before, #shown))
    end
    local w, h, top, bottom, rows = layout()
    term.setCursorBlink(false)
    term.setBackgroundColour(p.head)
    term.setTextColour(p.headText)
    term.setCursorPos(1, 1)
    term.write(fit(" " .. opts.title, w))
    if opts.subtitle then
      term.setBackgroundColour(p.bg)
      term.setTextColour(p.dim)
      term.setCursorPos(1, 2)
      term.write(fit(" " .. tostring(current(opts.subtitle)), w))
    end
    local pos, size = thumb(rows)
    for row = 1, rows do
      local y = top + row - 1
      local index = scroll + row
      local item = shown[index]
      local listW = pos and (w - 1) or w
      term.setCursorPos(1, y)
      if item then
        local picked = index == selected
        local bg = picked and p.pick or p.bg
        term.setBackgroundColour(bg)
        local label = " " .. tostring(item.label)
        term.setTextColour(picked and p.pickText or (item.colour or p.text))
        term.write(fit(label, math.min(#label + 1, listW)))
        local rest = listW - math.min(#label + 1, listW)
        term.setTextColour(picked and p.pickText or p.dim)
        term.write(fit(item.detail or "", rest))
      else
        term.setBackgroundColour(p.bg)
        term.write((" "):rep(listW))
        if index == 1 then
          term.setCursorPos(2, y)
          term.setTextColour(p.dim)
          term.write(fit(opts.empty or "nothing matches", listW - 2))
        end
      end
      if pos then
        term.setCursorPos(w, y)
        term.setBackgroundColour((row - 1 >= pos and row - 1 < pos + size) and p.thumb or p.track)
        term.write(" ")
      end
    end
    term.setBackgroundColour(p.bg)
    term.setCursorPos(1, h)
    if filter ~= "" then
      term.setTextColour(p.text)
      term.write(fit(" filter: " .. filter, w))
    else
      term.setTextColour(p.dim)
      term.write(fit(" " .. (opts.hint or "click or enter to pick, type to filter"), w))
    end
    return w, top, bottom, rows
  end

  refilter()
  while true do
    local w, top, bottom, rows = draw()
    local event, a, b, c = os.pullEvent()
    if event == "key" then
      if a == keys.up then selected = math.max(1, selected - 1)
      elseif a == keys.down then selected = math.min(#shown, selected + 1)
      elseif a == keys.pageUp then selected = math.max(1, selected - rows)
      elseif a == keys.pageDown then selected = math.min(#shown, selected + rows)
      elseif a == keys.home then selected = 1
      elseif a == keys["end"] then selected = #shown
      elseif a == keys.enter or a == keys.numPadEnter then
        if shown[selected] then return shown[selected].value end
      elseif a == keys.backspace then
        if filter == "" and opts.cancel then return nil end
        filter = filter:sub(1, -2)
        refilter()
      end
      keepVisible()
    elseif event == "char" then
      filter = filter .. a
      selected = 1
      refilter()
      keepVisible()
    elseif event == "mouse_scroll" then
      scroll = math.max(0, math.min(math.max(0, #shown - rows), scroll + a))
    elseif event == "mouse_click" or event == "mouse_drag" then
      local x, y = b, c
      if thumb(rows) and x == w and y >= top and y <= bottom then
        -- scrollbar: jump there
        local ratio = (y - top) / math.max(1, rows - 1)
        scroll = math.floor(ratio * math.max(0, #shown - rows) + 0.5)
      elseif event == "mouse_click" and y >= top and y <= bottom then
        local index = scroll + y - top + 1
        if shown[index] then return shown[index].value end
      end
    end
  end
end

-- yes/no question on the last line
function M.confirm(question)
  local _, h = term.getSize()
  term.setCursorPos(1, h)
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clearLine()
  term.write(question .. " (y/n) ")
  while true do
    local _, ch = os.pullEvent("char")
    if ch == "y" or ch == "Y" then return true end
    if ch == "n" or ch == "N" then return false end
  end
end

return M
