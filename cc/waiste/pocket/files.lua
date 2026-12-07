-- Files: browse the pocket's disk (and disks in a drive), read text files, rename, copy, delete,
-- make folders, run programs. /rom is read only, and the Waiste system files are marked
local pui = require("pui")

local C = pui.C
local M = {}

local SYSTEM = { ["waiste"] = true, ["startup.lua"] = true, [".settings"] = true, ["rom"] = true }

local function size(n)
  if n >= 1024 * 1024 then return ("%.1f MB"):format(n / 1048576) end
  if n >= 1024 then return ("%.1f KB"):format(n / 1024) end
  return n .. " B"
end

local function viewer(sys, path)
  local w, h = term.native().getSize()
  local f = fs.open(path, "r")
  if not f then return pui.alert("Files", "can't open " .. path, { "OK" }) end
  local text = f.readAll() or ""
  f.close()
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do
    line = line:gsub("\t", "  ")
    if #line == 0 then lines[#lines + 1] = "" end
    while #line > 0 do lines[#lines + 1] = line:sub(1, w - 1) line = line:sub(w) end
  end
  local scroll, enter, dragY = 0, true, nil
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Back", { style = "plain", id = "back", w = 6 })
    pui.centre(buf, 2, pui.fit(fs.getName(path), w - 16), C.text, C.bg)
    local room = h - 4
    scroll = math.max(0, math.min(scroll, #lines - room))
    for i = 1, room do
      local l = lines[i + scroll]
      if l then pui.put(buf, 1, 3 + i, l, C.text, C.bg) end
    end
    pui.fill(buf, 1, h, w, 1, C.surface)
    pui.button(buf, 2, h, "\24", { w = 4, id = "up", style = "tinted" })
    pui.button(buf, 7, h, "\25", { w = 4, id = "down", style = "tinted" })
    pui.put(buf, w - 9, h, pui.fit(("%d/%d"):format(math.min(#lines, scroll + room), #lines), 9), C.dim, C.surface)
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if event == "mouse_scroll" then scroll = scroll + a * 3 end
    if event == "mouse_click" then dragY = c end
    if event == "mouse_drag" and dragY then scroll = scroll + (dragY - c) dragY = c end
    if event == "key" and a == keys.down then scroll = scroll + 1 end
    if event == "key" and a == keys.up then scroll = scroll - 1 end
    if event == "key" and a == keys.tab then id = "back" end
    if id == "back" then return end
    if id == "up" then scroll = scroll - (room - 1) end
    if id == "down" then scroll = scroll + (room - 1) end
  end
end

local function fileScreen(sys, path)
  local enter = "push"
  while true do
    if not fs.exists(path) then return end
    local readOnly = fs.isReadOnly(path)
    local rows = {
      { id = "view", label = "Open as text", chevron = true },
    }
    if path:match("%.lua$") then rows[#rows + 1] = { id = "run", label = "Run", chevron = true } end
    local edit = {}
    if not readOnly then
      edit[#edit + 1] = { id = "rename", label = "Rename", chevron = true }
      edit[#edit + 1] = { id = "copy", label = "Copy", chevron = true }
    end
    local name = fs.getName(path)
    local choice = pui.list({
      title = name, back = true, backLabel = "Folder", enter = enter,
      sections = {
        { title = "info", rows = {
          { id = "-", label = "Size", detail = size(fs.getSize(path)) },
          { id = "-", label = "Where", detail = fs.getDir(path) == "" and "/" or ("/" .. fs.getDir(path)) },
        } },
        { rows = rows },
        { rows = edit },
        not readOnly and { rows = { { id = "delete", label = "Delete", centre = true, colour = colours.red } },
          footer = SYSTEM[path:match("^/?([^/]+)") or ""] and "this is part of the system: deleting it can break the pocket" or nil } or nil,
      },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "view" then viewer(sys, path)
    elseif choice == "run" then
      sys.classic(function()
        local ok = shell.run(path)
        if not ok then print("") end
        print("")
        print("tap or press a key to go back")
        repeat local e = os.pullEvent() until e == "key" or e == "mouse_click"
      end)
    elseif choice == "rename" then
      local new = pui.prompt("Rename", "name", name)
      if new and new ~= "" and new ~= name then
        local target = fs.combine(fs.getDir(path), new)
        if fs.exists(target) then pui.alert("Rename", new .. " is there already", { "OK" })
        else fs.move(path, target) path = target end
      end
    elseif choice == "copy" then
      local new = pui.prompt("Copy", "name of the copy", name .. ".copy")
      if new and new ~= "" then
        local target = fs.combine(fs.getDir(path), new)
        if fs.exists(target) then pui.alert("Copy", new .. " is there already", { "OK" }) else fs.copy(path, target) pui.toast("Copied") end
      end
    elseif choice == "delete" then
      if pui.alert("Delete " .. name .. "?", "this can't be undone", { "Delete", "Cancel" }) == 1 then
        fs.delete(path)
        return
      end
    end
  end
end

local function folder(sys, dir, enter)
  while true do
    local names = fs.list(dir)
    table.sort(names, function(a, b)
      local da, db = fs.isDir(fs.combine(dir, a)), fs.isDir(fs.combine(dir, b))
      if da ~= db then return da end
      return a:lower() < b:lower()
    end)
    local rows = {}
    for _, name in ipairs(names) do
      local path = fs.combine(dir, name)
      local isDir = fs.isDir(path)
      rows[#rows + 1] = {
        id = name, label = name, chevron = true,
        icon = isDir and "\16" or " ", iconColour = isDir and colours.blue or colours.lightBlue,
        detail = isDir and "" or size(fs.getSize(path)),
        dim = SYSTEM[name] and dir == "" or nil,
      }
    end
    local free = fs.getFreeSpace(dir == "" and "/" or dir)
    local readOnly = fs.isReadOnly(dir == "" and "/" or dir)
    local choice = pui.list({
      title = dir == "" and "Files" or fs.getName(dir), subtitle = "/" .. dir,
      back = true, backLabel = dir == "" and "Home" or "Back", action = not readOnly and "New" or nil,
      search = true, enter = enter, empty = "empty folder",
      sections = { { rows = rows, footer = size(free) .. " free" .. (readOnly and ", read only" or "") } },
    })
    enter = "pop"
    if choice == "back" then return end
    if choice == "action" then
      local what = pui.alert("New", nil, { "Folder", "Text file", "Cancel" })
      if what == 1 or what == 2 then
        local name = pui.prompt(what == 1 and "New folder" or "New file", "name")
        if name and name ~= "" then
          local path = fs.combine(dir, name)
          if fs.exists(path) then pui.alert("New", name .. " is there already", { "OK" })
          elseif what == 1 then fs.makeDir(path)
          else local f = fs.open(path, "w") f.close() end
        end
      end
    elseif choice then
      local path = fs.combine(dir, choice)
      if fs.isDir(path) then folder(sys, path, "push") else fileScreen(sys, path) end
    end
  end
end

function M.open(sys)
  folder(sys, "", "push")
end

return M
