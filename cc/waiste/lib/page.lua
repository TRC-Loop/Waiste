-- WML, the waiste page language, and a viewer for it. one line in the file is one block:
--
--   !title My shop                       the page title (shown in the address bar)
--   # Big heading
--   ## Smaller heading
--   any text, wrapped to the screen. [a link](/other) or [a site](shop.waiste/page)
--   {red}coloured{/} words: any CC colour name (red, lime, lightBlue, ...)
--   - a list item
--   > a note (grey)
--   ---                                  a line across the screen
--   [input name: Your name]              a text field
--   [button Send -> /order]              sends every field on the page to /order
--   (empty line)                         space
--
-- no scripts run on the visitor's computer: dynamic pages are lua files run by the web server.
local M = {}

local COLOURS = {}
for name, value in pairs(colours) do
  if type(value) == "number" then COLOURS[name:lower()] = value end
end
COLOURS.grey, COLOURS.lightgrey = colours.grey, colours.lightGrey

M.THEME = {
  bg = colours.black, text = colours.white, dim = colours.lightGrey, heading = colours.lime,
  heading2 = colours.yellow, link = colours.lightBlue, rule = colours.grey,
  field = colours.grey, fieldText = colours.white, focus = colours.lightGrey,
  button = colours.lime, buttonText = colours.black,
}

-- "text [link](target) {red}x{/}" -> { { text, fg, link } }
local function inline(text, fg)
  local segs, current, pos = {}, fg, 1
  while pos <= #text do
    local s, e, label, target = text:find("%[([^%]]+)%]%(([^%)]+)%)", pos)
    local cs, ce, colour = text:find("{(%a*)}", pos)
    local nextAt = math.min(s or math.huge, cs or math.huge)
    if nextAt == math.huge then
      segs[#segs + 1] = { text = text:sub(pos), fg = current }
      break
    end
    if nextAt > pos then segs[#segs + 1] = { text = text:sub(pos, nextAt - 1), fg = current } end
    if s and s == nextAt then
      segs[#segs + 1] = { text = label, fg = M.THEME.link, link = target }
      pos = e + 1
    else
      current = colour == "" and fg or COLOURS[colour:lower()] or current
      pos = ce + 1
    end
  end
  return segs
end

-- parses a page into blocks
function M.parse(text)
  local page = { title = nil, blocks = {}, fields = {} }
  for line in (tostring(text or "") .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("\r$", "")
    local title = line:match("^!title%s+(.+)$")
    local name, label = line:match("^%[input%s+([%w_]+):?%s*(.-)%]$")
    local bLabel, bTarget = line:match("^%[button%s+(.-)%s*%->%s*(%S+)%]$")
    if title then
      page.title = title
    elseif name then
      local field = { kind = "input", name = name, label = label ~= "" and label or name, value = "" }
      page.blocks[#page.blocks + 1] = field
      page.fields[#page.fields + 1] = field
    elseif bLabel then
      page.blocks[#page.blocks + 1] = { kind = "button", label = bLabel, target = bTarget }
    elseif line:match("^%-%-%-+%s*$") then
      page.blocks[#page.blocks + 1] = { kind = "rule" }
    elseif line:match("^##%s") then
      page.blocks[#page.blocks + 1] = { kind = "text", segs = inline(line:sub(4), M.THEME.heading2) }
    elseif line:match("^#%s") then
      page.blocks[#page.blocks + 1] = { kind = "text", segs = inline(line:sub(3), M.THEME.heading), heading = true }
    elseif line:match("^%-%s") then
      page.blocks[#page.blocks + 1] = { kind = "text", segs = inline(line:sub(3), M.THEME.text), bullet = true }
    elseif line:match("^>%s?") then
      page.blocks[#page.blocks + 1] = { kind = "text", segs = inline(line:gsub("^>%s?", ""), M.THEME.dim) }
    elseif line == "" then
      page.blocks[#page.blocks + 1] = { kind = "space" }
    else
      page.blocks[#page.blocks + 1] = { kind = "text", segs = inline(line, M.THEME.text) }
    end
  end
  return page
end

-- turns blocks into screen rows for a width. each row: { cells = { { x, text, fg, bg, link } }, widget }
function M.layout(page, width)
  local rows = {}
  for _, block in ipairs(page.blocks) do
    if block.kind == "space" then
      rows[#rows + 1] = { cells = {} }
    elseif block.kind == "rule" then
      rows[#rows + 1] = { cells = { { x = 1, text = ("\140"):rep(width), fg = M.THEME.rule } } }
    elseif block.kind == "input" then
      rows[#rows + 1] = { cells = { { x = 1, text = block.label, fg = M.THEME.dim } } }
      rows[#rows + 1] = { widget = block, cells = {} }
    elseif block.kind == "button" then
      rows[#rows + 1] = { widget = block, cells = {} }
    else
      local indent = block.bullet and 3 or 1
      local row = { cells = {} }
      local x = indent
      if block.bullet then row.cells[1] = { x = 1, text = "\7", fg = M.THEME.dim } end
      local function newRow()
        rows[#rows + 1] = row
        row, x = { cells = {} }, indent
      end
      for _, seg in ipairs(block.segs) do
        local text = block.heading and seg.text:upper() or seg.text
        for word, space in text:gmatch("(%S*)(%s*)") do
          if word ~= "" or space ~= "" then
            if #word > 0 and x + #word - 1 > width and x > indent then newRow() end
            while #word > width - indent + 1 do   -- longer than the screen
              row.cells[#row.cells + 1] = { x = x, text = word:sub(1, width - x + 1), fg = seg.fg, link = seg.link }
              word = word:sub(width - x + 2)
              newRow()
            end
            local piece = word .. space
            if x + #piece - 1 > width then piece = word end
            if #piece > 0 then
              row.cells[#row.cells + 1] = { x = x, text = piece, fg = seg.fg, link = seg.link }
              x = x + #piece
            end
          end
        end
      end
      rows[#rows + 1] = row
    end
  end
  return rows
end

-- draws rows into a window area. returns hit boxes: { y, x1, x2, link | widget }
function M.draw(target, rows, top, height, scroll, focus)
  local w = target.getSize()
  local hits = {}
  for screenRow = 1, height do
    local y = top + screenRow - 1
    local row = rows[scroll + screenRow]
    target.setCursorPos(1, y)
    target.setBackgroundColour(M.THEME.bg)
    target.clearLine()
    if row then
      if row.widget and row.widget.kind == "input" then
        local field = row.widget
        local text = field.value
        local inner = w - 2
        if #text > inner then text = text:sub(-inner) end
        target.setCursorPos(1, y)
        target.setBackgroundColour(focus == field and M.THEME.focus or M.THEME.field)
        target.setTextColour(focus == field and colours.black or M.THEME.fieldText)
        target.write(" " .. text .. (" "):rep(w - 1 - #text))
        hits[#hits + 1] = { y = y, x1 = 1, x2 = w, widget = field }
      elseif row.widget and row.widget.kind == "button" then
        local label = " " .. row.widget.label .. " "
        target.setCursorPos(1, y)
        target.setBackgroundColour(M.THEME.button)
        target.setTextColour(M.THEME.buttonText)
        target.write(label:sub(1, w))
        hits[#hits + 1] = { y = y, x1 = 1, x2 = math.min(w, #label), widget = row.widget }
      else
        for _, cell in ipairs(row.cells) do
          target.setCursorPos(cell.x, y)
          target.setBackgroundColour(cell.bg or M.THEME.bg)
          target.setTextColour(cell.fg or M.THEME.text)
          target.write(cell.text)
          if cell.link then
            hits[#hits + 1] = { y = y, x1 = cell.x, x2 = cell.x + #cell.text - 1, link = cell.link }
          end
        end
      end
    end
  end
  return hits
end

-- every field's value, for a button
function M.form(page)
  local form = {}
  for _, field in ipairs(page.fields) do form[field.name] = field.value end
  return form
end

-- a short page for errors and messages
function M.message(title, text)
  return ("!title %s\n# %s\n\n%s\n"):format(title, title, text)
end

return M
