-- Waiste pocket OS 2: an iOS-like home screen with widgets, a dock and pages, notification and
-- control centres, a lock screen, and apps: chat (public, groups, direct), mail, contacts, files,
-- calendar with alarms, maps, browser, remote terminal, database, store, settings.
-- everything works by tapping. the keyboard is only for typing text.
--
-- best on an advanced pocket computer (colour, touch) with an ender modem. with CC: Infrastructure:
-- an Infra Pocket/Tablet has a built-in ender modem and a pixel screen (Photos), a crypto module
-- signs chat and mail and encrypts direct messages.
--
-- pockets from the first pocket OS wipe their pocket data once and run the setup again.
local browser = require("browser")
local config = require("config")
local net = require("net")
local pui = require("pui")
local sys = assert(loadfile("/waiste/pocket/sys.lua", nil, _ENV))()

local C = pui.C

-- wipe a pocket from the first pocket OS (or a half set up one) once
local function wipeOld()
  if config.get("waiste.pocket.os") == sys.VERSION then return end
  for _, dir in ipairs({ "/appdata", "/apps" }) do
    if fs.exists(dir) then fs.delete(dir) end
  end
  for _, key in ipairs({ "setup", "pin", "accent", "modem", "theme", "wallpaper", "widgets", "dnd",
    "animations", "sounds", "share", "mail" }) do
    config.set("waiste.pocket." .. key, nil)
  end
  config.set("waiste.apps", nil)
  config.set("waiste.user", nil)
  config.set("waiste.pocket.os", sys.VERSION)
end

-- the status bar on every screen: time left; mail/chat dots, DND, modem right
local function statusInfo()
  local left = { { sys.date("%H:%M"), C.text } }
  local right = {}
  local unread = 0
  for _, n in pairs(sys.badges) do unread = unread + n end
  if unread > 0 then right[#right + 1] = { "\7" .. unread, pui.col(colours.red) } end
  if sys.get("dnd") then right[#right + 1] = { "DND", pui.col(colours.purple) } end
  if sys.get("share") then right[#right + 1] = { "\16", pui.col(colours.blue) } end
  if rednet.isOpen() then
    right[#right + 1] = { sys.modemKind() == "ender" and "ender" or "wifi", C.text }
  else
    right[#right + 1] = { "offline", C.dim }
  end
  return left, right
end
pui.statusInfo = statusInfo

-- apps on the home screen

local BUILTIN = {
  { id = "chat", title = "Chat", icon = "\"\"", colour = colours.green, module = "chat" },
  { id = "mail", title = "Mail", icon = "\\/", colour = colours.blue, module = "mail" },
  { id = "browser", title = "Browser", icon = "</>", colour = colours.cyan },
  { id = "contacts", title = "Contacts", icon = "o", colour = colours.orange, module = "contacts" },
  { id = "maps", title = "Maps", icon = "/\\", colour = colours.lime, module = "maps" },
  { id = "calendar", title = "Calendar", icon = "31", colour = colours.red, module = "calendar" },
  { id = "files", title = "Files", icon = "[]", colour = colours.lightBlue, module = "files" },
  { id = "database", title = "Database", icon = "db", colour = colours.magenta },
  { id = "remote", title = "Remote", icon = ">_", colour = colours.purple },
  { id = "photos", title = "Photos", icon = "*", colour = colours.pink, module = "photos", handheld = true },
  { id = "store", title = "Store", icon = "A", colour = colours.blue, module = "store" },
  { id = "settings", title = "Settings", icon = "*", colour = colours.lightBlue, module = "settings" },
  { id = "shell", title = "Shell", icon = ">", colour = colours.purple },
}

local DOCK = { chat = true, mail = true, browser = true, settings = true }

local function storeApps()
  local list, known = {}, sys.catalogue()
  if not fs.isDir("/apps") then return list end
  local files = fs.list("/apps")
  table.sort(files)
  for _, file in ipairs(files) do
    local id = file:match("^(.+)%.lua$")
    if id and not fs.isDir(fs.combine("/apps", file)) then
      local info = known[id] or {}
      list[#list + 1] = {
        id = id, title = info.title or id, icon = info.icon or id:sub(1, 3),
        colour = colours[info.colour or ""] or colours.blue, path = fs.combine("/apps", file),
      }
    end
  end
  return list
end

-- every app: home grid apps (in order) and dock apps
local function allApps()
  local grid, dock = {}, {}
  for _, a in ipairs(BUILTIN) do
    if not a.handheld or sys.handScreen then
      if DOCK[a.id] then dock[#dock + 1] = a else grid[#grid + 1] = a end
    end
  end
  for _, a in ipairs(storeApps()) do grid[#grid + 1] = a end
  return grid, dock
end

local function findApp(id)
  local grid, dock = allApps()
  for _, a in ipairs(grid) do if a.id == id then return a end end
  for _, a in ipairs(dock) do if a.id == id then return a end end
end

-- opening apps

local function launch(a, rect)
  if rect then pui.zoom(rect.x, rect.y, rect.w, rect.h, pui.col(a.colour)) end
  sys.clearBadge(a.id)
  local screen = sys.screen
  local old = term.redirect(screen)
  screen.setBackgroundColour(C.bg)
  screen.clear()
  if a.path then
    sys.runStoreApp(a.path, a.title, a.id)
  elseif a.module then
    local ok, err = pcall(function() sys.module(a.module).open(sys) end)
    if not ok and err ~= "Terminated" then sys.alert(a.title .. " crashed", tostring(err)) end
  elseif a.id == "browser" then
    sys.classic(browser.run, "home")
  elseif a.id == "remote" then
    sys.classic(function() os.run({ shell = shell, waiste = waiste, require = require }, "/waiste/roles/trmnl.lua") end)
  elseif a.id == "database" then
    sys.classic(function() os.run({ shell = shell, waiste = waiste, require = require }, "/waiste/roles/dbapp.lua") end)
  elseif a.id == "shell" then
    sys.classic(function()
      print("Shell. Type exit to go back to the home screen.")
      os.run({ shell = shell }, "/rom/programs/shell.lua")
    end)
  end
  term.redirect(old)
  term.setCursorBlink(false)
  pui.clearButtons()
  pui.hovered = nil
  pui.forget()
  pui.last = nil
end
sys.launch = function(id, ...)
  local a = findApp(id)
  if a then launch(a) end
end

-- wallpaper: plain, glow (colour bands at the top), dots, or a Paint picture (.nfp)

local function drawWallpaper(t, w, h)
  local kind = sys.get("wallpaper", "plain")
  t.setBackgroundColour(C.bg)
  t.clear()
  if kind == "glow" and pui.colourful then
    -- a soft horizon behind the dock: the accent fades into the background
    for i, c in ipairs({ C.surface, C.raised, pui.accent() }) do pui.fill(t, 1, h - 6 + i, w, 1, c) end
  elseif kind == "dots" then
    for y = 2, h, 2 do
      t.setCursorPos(1, y)
      t.setTextColour(C.surface)
      t.setBackgroundColour(C.bg)
      t.write(("\7 "):rep(math.ceil(w / 2)):sub(1, w))
    end
  elseif type(kind) == "string" and kind:match("^paint:") then
    local path = kind:sub(7)
    if fs.exists(path) then
      local f = fs.open(path, "r")
      local y = 1
      local line = f.readLine()
      while line and y <= h do
        local bg = {}
        for x = 1, w do
          local ch = line:sub(x, x)
          bg[x] = (ch ~= "" and ch ~= " " and ch:match("%x")) and ch or colours.toBlit(C.bg)
        end
        t.setCursorPos(1, y)
        t.blit((" "):rep(w), ("0"):rep(w), table.concat(bg))
        y = y + 1
        line = f.readLine()
      end
      f.close()
    end
  end
end

-- next alarm, for the widget and the lock screen
local function nextAlarm()
  local alarms = sys.load("alarms", {})
  local now = sys.date("%H:%M")
  local best
  for _, al in ipairs(alarms) do
    if al.on then
      local later = al.time > now
      local key = (later and "0" or "1") .. al.time
      if not best or key < best.key then best = { key = key, time = al.time } end
    end
  end
  return best and best.time
end

-- home screen

local ICON_W, CELL_W, CELL_H, DOCK_W = 6, 8, 4, 4

local function drawIcon(t, x, y, a, hot, label, iw)
  iw = iw or ICON_W
  local bg = pui.col(a.colour)
  if hot then bg = C.text end
  local fg = hot and C.bg or pui.on(a.colour)
  pui.fill(t, x, y, iw, 2, bg)
  local icon = pui.fit(a.icon or "", iw)
  pui.put(t, x + math.floor((iw - #icon) / 2), y + (iw > 4 and 0 or 0), icon, fg, bg)
  local badge = sys.badges[a.id]
  if badge and badge > 0 then
    local text = badge > 9 and "9+" or tostring(badge)
    pui.put(t, x + iw - #text, y, text, pui.on(colours.red), pui.col(colours.red))
  end
  if label then
    local text = pui.fit(a.title, CELL_W)
    t.setCursorPos(x + math.floor((iw - #text) / 2), y + 2)
    t.writeOver(text, hot and pui.accent() or C.text)
  end
end

-- the clock widget: big digits on a tall screen, a card on a pocket. returns the next free row
local function drawWidget(buf, w, h)
  local now = sys.date("%H:%M")
  local info = sys.date("%a %d %b")
  local alarm = nextAlarm()
  local unread = 0
  for _, n in pairs(sys.badges) do unread = unread + n end
  if h >= 24 then
    pui.bigText(buf, math.floor((w - pui.bigWidth(now)) / 2) + 1, 3, now, C.text)
    if alarm then info = info .. "  \14 " .. alarm end
    buf.setCursorPos(math.floor((w - #info) / 2) + 1, 9)
    buf.writeOver(info, C.dim)
    return 11
  end
  pui.fill(buf, 2, 3, w - 2, 3, C.surface)
  pui.put(buf, 3, 3, now, C.text, C.surface)
  pui.put(buf, 3, 4, pui.fit(info, w - 4), C.dim, C.surface)
  local right = alarm and ("\14 " .. alarm) or ""
  pui.put(buf, w - #right - 1, 3, right, C.dim, C.surface)
  local line = unread > 0 and (unread .. " new") or (#sys.onlineList() .. " around")
  pui.put(buf, w - #line - 1, 4, line, unread > 0 and pui.accent() or C.dim, C.surface)
  return 7
end

local function home()
  local w, h = term.native().getSize()
  local page, hover = 1, nil
  local first = true
  local spots, dragX = {}, nil

  while true do
    local grid, dock = allApps()
    local cols = math.max(3, math.floor(w / CELL_W))
    local margin = math.floor((w - cols * CELL_W) / 2) + 1
    local widgets = sys.get("widgets", true) ~= false
    local dockTop = h - 2
    local dotsY = dockTop - 1
    local widgetTop = widgets and (h >= 24 and 11 or 7) or 3
    -- how many apps fit on the first page and on the others
    local function rowsFrom(top) return math.max(1, math.floor((dotsY - top + 1) / CELL_H)) end
    local firstPage = rowsFrom(widgetTop) * cols
    local perPage = rowsFrom(3) * cols
    local pages = 1 + math.max(0, math.ceil((#grid - firstPage) / perPage))
    page = math.max(1, math.min(page, pages))

    local buf = pui.buffer(w, h)
    drawWallpaper(buf, w, h)
    pui.statusBar(buf, nil)
    spots = {}
    local top = 3
    local from, to
    if page == 1 then
      if widgets then top = drawWidget(buf, w, h) end
      from, to = 1, math.min(#grid, firstPage)
    else
      from = firstPage + (page - 2) * perPage + 1
      to = math.min(#grid, from + perPage - 1)
    end
    for i = from, to do
      local slot = i - from
      local x = margin + (slot % cols) * CELL_W + 1
      local y = top + math.floor(slot / cols) * CELL_H
      local a = grid[i]
      drawIcon(buf, x, y, a, hover == a.id, true)
      spots[#spots + 1] = { x = x, y = y, w = ICON_W, h = 3, app = a }
    end
    -- page dots
    if pages > 1 then
      local dots = ""
      for p = 1, pages do dots = dots .. (p == page and "\7" or "\186") .. " " end
      dots = dots:sub(1, -2)
      local dx = math.floor((w - #dots) / 2) + 1
      buf.setCursorPos(dx, dotsY)
      buf.writeOver(dots, C.text)
      spots[#spots + 1] = { x = 1, y = dotsY, w = dx - 1, h = 1, page = -1 }
      spots[#spots + 1] = { x = dx + #dots, y = dotsY, w = w - dx - #dots + 1, h = 1, page = 1 }
      spots[#spots + 1] = { x = dx, y = dotsY, w = #dots, h = 1, page = 0 }
    end
    -- dock
    pui.fill(buf, 1, dockTop, w, 3, C.surface)
    local dockGap = math.floor((w - #dock * DOCK_W) / (#dock + 1))
    for i, a in ipairs(dock) do
      local x = dockGap + (i - 1) * (DOCK_W + dockGap) + 1
      drawIcon(buf, x, dockTop, a, hover == a.id, false, DOCK_W)
      spots[#spots + 1] = { x = x, y = dockTop, w = DOCK_W, h = 2, app = a, dock = true }
    end
    pui.centre(buf, h, ("\140"):rep(6), C.dim, C.surface)
    -- update ready: a pill above the dock
    if waiste and waiste.updateReady then
      local text = " Update ready \187 "
      pui.put(buf, math.floor((w - #text) / 2) + 1, dotsY, text, pui.on(colours.green), pui.col(colours.green))
      spots[#spots + 1] = { x = 1, y = dotsY, w = w, h = 1, update = true }
    end
    if first then pui.fade(false) first = false end
    buf.present()

    local event, a, b, c = os.pullEvent()
    local function spotAt(x, y)
      for i = #spots, 1, -1 do
        local s = spots[i]
        if x >= s.x and x < s.x + s.w and y >= s.y and y < s.y + s.h then return s end
      end
    end
    if event == "mouse_click" then
      dragX = b
      if c == 1 then
        if b <= w / 2 then sys.module("centres").notifications(sys) else sys.module("centres").control(sys) end
      else
        local s = spotAt(b, c)
        if s and s.update then os.reboot()
        elseif s and s.app then
          hover = s.app.id
          buf.present()
          local rect = { x = s.x, y = s.y, w = s.w, h = 2 }
          drawIcon(term.native(), s.x, s.y, s.app, true, false, s.w)
          pui.frame(pui.animations and 0.05 or 0)
          hover = nil
          launch(s.app, rect)
        elseif s and s.page then
          if s.page == 0 then page = page % pages + 1 else page = page + s.page end
        end
      end
    elseif event == "mouse_drag" and dragX then
      if b - dragX <= -4 and page < pages then page = page + 1 dragX = nil
      elseif b - dragX >= 4 and page > 1 then page = page - 1 dragX = nil end
    elseif event == "mouse_up" then
      dragX = nil
    elseif event == "mouse_scroll" then
      page = math.max(1, math.min(pages, page + a))
    elseif event == "mouse_move" then
      local x, y = pui.moveXY(a, b, c)
      local s = x and spotAt(x, y)
      hover = s and s.app and s.app.id or nil
    elseif event == "key" then
      if a == keys.right or a == keys.pageDown then page = math.min(pages, page + 1)
      elseif a == keys.left or a == keys.pageUp then page = math.max(1, page - 1) end
    elseif event == "pocket_lock" then
      sys.module("lock").lock(sys)
      first = true
    end
  end
end

-- background: messages, status packets, mail, alarms, location, banners

local function listen()
  while true do
    local sender, msg, protocol = rednet.receive()
    if protocol == net.STATUS and type(msg) == "table" then
      sys.online[sender] = { packet = msg, at = os.clock() }
    elseif (protocol == net.CHAT or protocol == "waiste_where") and type(msg) == "table" then
      local ok, err = pcall(sys.module("chat").receive, sys, sender, msg, protocol)
      if not ok then print(err) end
    end
  end
end

local function services()
  local lastMinute, lastMail, lastShare = nil, -1000, -1000
  while true do
    -- alarms: once a minute
    local minute = sys.date("%H:%M")
    if minute ~= lastMinute then
      lastMinute = minute
      local ok, err = pcall(sys.module("calendar").tick, sys, minute)
      if not ok then print(err) end
    end
    -- mail: every minute when there is an account
    if os.clock() - lastMail > 60 and sys.get("mail") then
      lastMail = os.clock()
      pcall(sys.module("mail").check, sys)
    end
    -- shared location: every 30s
    if os.clock() - lastShare > 30 and sys.get("share") then
      lastShare = os.clock()
      pcall(sys.module("maps").share, sys)
    end
    sleep(5)
  end
end

local function banners()
  while true do
    local _, title, text, app = os.pullEvent("pocket_notify")
    if not sys.get("dnd") and not sys.locked then
      local a = app and findApp(app)
      sys.chime(app == "calendar" and "alarm" or "note")
      pui.banner(tostring(title), tostring(text or ""), a and a.icon, a and a.colour)
      local timer = os.startTimer(2.5)
      repeat local _, id = os.pullEvent("timer") until id == timer
      pui.unbanner()
    end
    os.queueEvent("pocket_redraw")
  end
end

local function ticker()
  while true do
    sleep(10)
    os.queueEvent("pocket_tick")
  end
end

local function main()
  wipeOld()
  sys.applyTheme()
  sys.screen = pui.tee(term.native())
  if not config.get("waiste.pocket.setup") then sys.module("setup").wizard(sys) end
  sys.module("lock").boot(sys)
  home()
end

if not rednet.isOpen() then
  print("No modem: put an ender modem (works everywhere) or a wireless modem in this pocket computer.")
end
local ok, err = pcall(parallel.waitForAny, main, listen, services, banners, ticker)
pui.restorePalette()
if not ok then error(err, 0) end
