-- Store: the apps in the Waiste repo (roles.json "apps"). Get installs one with the normal
-- updater, Remove deletes it. apps are normal code with full access to the pocket, so the store
-- only offers apps from the repo, never from websites
local pui = require("pui")

local C = pui.C
local M = {}

local function detail(sys, id, a)
  local w, h = term.native().getSize()
  local enter = true
  while true do
    local installed = false
    for _, x in ipairs(sys.installedApps()) do if x == id then installed = true end end
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Store", { style = "plain", id = "back", w = 7 })
    local colour = colours[a.colour or ""] or colours.blue
    pui.fill(buf, 3, 4, 8, 4, pui.col(colour))
    local icon = pui.fit(a.icon or "", 6)
    pui.put(buf, 3 + math.floor((8 - #icon) / 2), 5, icon, pui.on(colour), pui.col(colour))
    pui.put(buf, 13, 4, pui.fit(a.title, w - 13), C.text, C.bg)
    pui.put(buf, 13, 5, installed and "installed" or "free", C.dim, C.bg)
    if installed then
      pui.button(buf, 13, 7, "Open", { style = "filled", w = 7, id = "open" })
    else
      pui.button(buf, 13, 7, "Get", { style = "filled", w = 7, id = "get" })
    end
    for i, line in ipairs(pui.wrap(a.detail or "", w - 4)) do pui.put(buf, 3, 9 + i, line, C.text, C.bg) end
    if installed then pui.button(buf, 3, h - 1, "Remove", { style = "danger", w = w - 4, id = "remove" }) end
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, b1, b2, b3 = os.pullEvent()
    pui.hover(event, b1, b2, b3)
    local hit = pui.hit(event, b1, b2, b3)
    if event == "key" and b1 == keys.tab then hit = "back" end
    if hit == "back" then return end
    if hit == "open" then sys.launch(id) return end
    if hit == "get" or hit == "remove" then
      local list = sys.installedApps()
      if hit == "get" then list[#list + 1] = id
      else
        if pui.alert("Remove " .. a.title .. "?", "its saved data stays", { "Remove", "Cancel" }) ~= 1 then list = nil
        else for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end end
      end
      if list then
        pui.fill(term.native(), 1, h, w, 1, C.surface)
        pui.centre(term.native(), h, hit == "get" and "installing..." or "removing...", C.dim, C.surface)
        pui.forget()
        local ok, err = sys.setApps(list)
        if not ok then pui.alert("Store", "couldn't change the apps: " .. tostring(err), { "OK" }) end
      end
    end
  end
end

function M.open(sys)
  local enter = "push"
  while true do
    local apps = sys.catalogue()
    local installed = {}
    for _, id in ipairs(sys.installedApps()) do installed[id] = true end
    local ids = {}
    for id in pairs(apps) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return apps[a].title:lower() < apps[b].title:lower() end)
    local mine, more = {}, {}
    for _, id in ipairs(ids) do
      local a = apps[id]
      local row = { id = id, label = a.title, detail = installed[id] and "Open" or "Get", chevron = true,
        icon = pui.fit(a.icon or "", 3), iconColour = colours[a.colour or ""] or colours.blue }
      if installed[id] then mine[#mine + 1] = row else more[#more + 1] = row end
    end
    local choice = pui.list({
      title = "Store", back = true, backLabel = "Home", search = true, enter = enter, empty = "no apps",
      sections = { { title = "get", rows = more }, { title = "installed", rows = mine,
        footer = "store apps come from the Waiste repo. your own apps: put a .lua file in /apps" } },
    })
    enter = nil
    if choice == "back" then return end
    if apps[choice] then detail(sys, choice, apps[choice]) end
  end
end

return M
