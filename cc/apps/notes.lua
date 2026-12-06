-- Notes: short notes, kept on this pocket. opens CC's editor (ctrl, then Save / Exit)
local picker = require("picker")

local folder = app.data("notes")
if not fs.exists(folder) then fs.makeDir(folder) end

local function edit(path)
  os.run({ shell = shell }, "/rom/programs/edit.lua", path)
end

while true do
  local files = fs.list(folder)
  table.sort(files)
  local items = { { label = "+ new note", value = "new", colour = app.accent } }
  for _, file in ipairs(files) do
    local f = fs.open(fs.combine(folder, file), "r")
    local first = f and (f.readLine() or "") or ""
    if f then f.close() end
    items[#items + 1] = { label = file, detail = first, value = file }
  end
  items[#items + 1] = { label = "< back", value = "back" }
  local choice = picker.choose({ title = "Notes", subtitle = #files .. " notes", items = items, cancel = true })
  if choice == nil or choice == "back" then return end
  if choice == "new" then
    term.setBackgroundColour(colours.black)
    term.clear()
    app.bar("New note")
    term.setCursorPos(2, 3)
    term.setTextColour(colours.white)
    term.write("name: ")
    local typed = (read() or ""):gsub("[^%w%-_ ]", ""):sub(1, 20)
    if typed ~= "" then edit(fs.combine(folder, typed)) end
  else
    local action = picker.choose({ title = choice, items = {
      { label = "open", value = "open" },
      { label = "delete", value = "delete", colour = colours.red },
      { label = "< back", value = "back" } }, cancel = true })
    if action == "open" then edit(fs.combine(folder, choice))
    elseif action == "delete" and picker.confirm("delete " .. choice .. "?") then fs.delete(fs.combine(folder, choice)) end
  end
end
