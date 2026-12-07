-- welcome wizard: name, look, modem, PIN, apps. all by tapping (enter works too)
local config = require("config")
local pui = require("pui")

local C = pui.C
local M = {}

local THEMES = { { "dark", "Dark" }, { "light", "Light" }, { "retro", "Retro" }, { "contrast", "Contrast" } }

-- one wizard page: draw(buf, w, h) adds buttons; returns the id of the button tapped.
-- onEvent(event, a, b, c) may return an id too (typing)
local function page(draw, onEvent, enter)
  local w, h = term.native().getSize()
  local animate = enter
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    draw(buf, w, h)
    if animate then pui.slide(buf, 1) animate = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if not id and onEvent then id = onEvent(event, a, b, c) end
    if id then return id end
  end
end

local function title(buf, w, y, text, sub)
  pui.centre(buf, y, pui.fit(text, w - 2), C.text, C.bg)
  if sub then
    for i, line in ipairs(pui.wrap(sub, w - 4)) do pui.centre(buf, y + 1 + i, line, C.dim, C.bg) end
  end
end

local function steps(buf, w, h, n, total)
  local dots = ""
  for i = 1, total do dots = dots .. (i == n and "\7" or "\186") .. " " end
  pui.centre(buf, h, dots:sub(1, -2), pui.accent(), C.bg)
end

local function continue(buf, w, h, label)
  pui.button(buf, 3, h - 2, label or "Continue", { style = "filled", w = w - 4, id = "next" })
end

local function welcome()
  local w, h = term.native().getSize()
  -- the logo comes in through the accent colours
  if pui.animations and pui.colourful then
    for _, name in ipairs({ "pink", "orange", "yellow", "lime", "cyan", "blue" }) do
      local t = term.native()
      t.setBackgroundColour(C.bg)
      t.clear()
      local c = colours[name]
      pui.fill(t, 1, 5, w, 3, c)
      pui.centre(t, 6, "W A I S T E", pui.on(c), c)
      pui.frame(0.06)
    end
    pui.forget()
  end
  page(function(buf)
    pui.fill(buf, 1, 5, w, 3, pui.accent())
    pui.centre(buf, 6, "W A I S T E", pui.on(colours[pui.accentName] or colours.blue), pui.accent())
    pui.centre(buf, 9, "pocket OS", C.text, C.bg)
    pui.centre(buf, 11, "Let's set it up.", C.dim, C.bg)
    pui.button(buf, 3, h - 3, "Get started", { style = "filled", w = w - 4, id = "next" })
  end, function(event, a)
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "next" end
  end)
end

local function askName(n, total)
  local value = config.get("waiste.user") or ""
  local animate = true
  while true do
    local id = page(function(buf, w, h)
      title(buf, w, 3, "What should we call you?", "shown in chat, mail and on the status board")
      pui.fill(buf, 3, 8, w - 4, 1, C.surface)
      local shown = value == "" and "your name" or pui.fit(value, w - 6)
      pui.put(buf, 4, 8, shown, value == "" and C.dim or C.text, C.surface)
      if value ~= "" then pui.put(buf, 4 + #shown, 8, "_", pui.accent(), C.surface) end
      continue(buf, w, h)
      steps(buf, w, h, n, total)
    end, function(event, a)
      if event == "char" and #value < 16 then value = value .. a return "typed"
      elseif event == "paste" then value = (value .. a):sub(1, 16) return "typed"
      elseif event == "key" and a == keys.backspace then value = value:sub(1, -2) return "typed"
      elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "next" end
    end, animate)
    animate = false
    local name = value:gsub("^%s+", ""):gsub("%s+$", "")
    if id == "next" and name ~= "" then
      config.set("waiste.user", name)
      if not os.getComputerLabel() then os.setComputerLabel((name .. "s-pocket"):gsub("[^%w%-_]", "")) end
      return
    end
  end
end

-- theme and accent; also used by Settings
function M.look(sys, n, total)
  while true do
    local id = page(function(buf, w, h)
      title(buf, w, 3, "Make it yours")
      pui.put(buf, 2, 5, "THEME", C.dim, C.bg)
      local bw = math.floor((w - 3) / 2)
      for i, t in ipairs(THEMES) do
        local x = 2 + ((i - 1) % 2) * (bw + 1)
        local y = 6 + math.floor((i - 1) / 2) * 2
        pui.button(buf, x, y, t[2], { w = bw, id = "theme:" .. t[1], selected = sys.get("theme", "dark") == t[1] })
      end
      pui.put(buf, 2, 10, "COLOUR", C.dim, C.bg)
      if pui.colourful then
        local per = math.max(1, math.floor((w - 2) / 4))
        for i, name in ipairs(pui.ACCENTS) do
          local x = 2 + ((i - 1) % per) * 4
          local y = 11 + math.floor((i - 1) / per) * 2
          local selected = sys.get("accent", "blue") == name
          pui.button(buf, x, y, selected and "\7" or "", { w = 3, style = "filled", colour = colours[name], id = "accent:" .. name })
        end
      else
        pui.put(buf, 2, 11, "colours need an advanced pocket", C.dim, C.bg)
      end
      continue(buf, w, h, n and "Continue" or "Done")
      if n then steps(buf, w, h, n, total) end
    end, function(event, a)
      if event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "next" end
      if event == "key" and a == keys.tab and not n then return "next" end
    end)
    if id == "next" then return end
    local theme = id:match("^theme:(.+)$")
    local accent = id:match("^accent:(.+)$")
    if theme then sys.set("theme", theme) end
    if accent then sys.set("accent", accent) end
    sys.applyTheme()
  end
end

function M.modem(sys, n, total)
  local id = page(function(buf, w, h)
    title(buf, w, 3, "Which modem is in it?", rednet.isOpen() and "CC can't tell them apart" or "no modem found yet!")
    pui.button(buf, 3, 8, "Ender modem", { style = "tinted", w = w - 4, h = 2, id = "ender" })
    pui.put(buf, 4, 10, pui.fit("any distance, any dimension", w - 5), C.dim, C.bg)
    pui.button(buf, 3, 12, "Wireless modem", { style = "tinted", w = w - 4, h = 2, id = "wireless" })
    pui.put(buf, 4, 14, pui.fit("about 64 blocks", w - 5), C.dim, C.bg)
    if n then steps(buf, w, h, n, total) end
  end, function(event, a)
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "ender" end
  end)
  sys.set("modem", id)
end

-- asks for a new PIN twice. returns true when one was set
function M.newPin(sys)
  local err
  while true do
    local pin = pui.keypad({ title = "Choose a PIN", subtitle = "4 or more digits", error = err })
    if not pin then return false end
    if #pin < 4 then
      err = "at least 4 digits"
    else
      local again = pui.keypad({ title = "Repeat your PIN" })
      if not again then return false end
      if again == pin then
        sys.setPin(pin)
        return true
      end
      err = "the PINs were different"
    end
  end
end

local function askPin(sys, n, total)
  local id = page(function(buf, w, h)
    title(buf, w, 3, "Lock it with a PIN?", "keeps friends out of your pocket. not admins, and not someone who holds ctrl+t while it boots.")
    pui.button(buf, 3, h - 5, "Set a PIN", { style = "filled", w = w - 4, id = "pin" })
    pui.button(buf, 3, h - 3, "Not now", { style = "plain", w = w - 4, id = "skip" })
    steps(buf, w, h, n, total)
  end, function(event, a)
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "skip" end
  end)
  if id == "pin" then
    if not M.newPin(sys) then sys.setPin(nil) end
  else
    sys.setPin(nil)
  end
end

local function askApps(sys, n, total)
  local apps = sys.catalogue()
  local ids = {}
  for id in pairs(apps) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) return apps[a].title:lower() < apps[b].title:lower() end)
  if #ids == 0 or not (waiste and waiste.installApps) then return end
  local picked = {}
  local installed = sys.installedApps()
  if #installed == 0 then for _, id in ipairs(ids) do picked[id] = true end end
  for _, id in ipairs(installed) do picked[id] = true end
  local enter = "push"
  while true do
    local rows = {}
    for _, id in ipairs(ids) do
      local a = apps[id]
      rows[#rows + 1] = { id = id, label = a.title, detail = nil, toggle = picked[id] == true,
        icon = pui.fit(a.icon or "", 3), iconColour = colours[a.colour or ""] or colours.blue }
    end
    local choice = pui.list({
      title = "Apps", action = "Next", enter = enter,
      sections = { { title = "from the store", rows = rows, footer = "you can get more or remove them later in the Store" } },
    })
    enter = nil
    if choice == "action" then break end
    if choice and choice ~= "back" then picked[choice] = not picked[choice] or nil end
  end
  local list = {}
  for _, id in ipairs(ids) do if picked[id] then list[#list + 1] = id end end
  local w, h = term.native().getSize()
  local buf = pui.buffer(w, h)
  buf.setBackgroundColour(C.bg)
  buf.clear()
  pui.statusBar(buf)
  title(buf, w, 8, "Installing apps...", #list .. " apps")
  buf.present()
  local ok, err = sys.setApps(list)
  if not ok then pui.alert("Apps", "couldn't install them now, try the Store later: " .. tostring(err), { "OK" }) end
end

function M.wizard(sys)
  local total = sys.handScreen and 5 or 6
  welcome()
  askName(2, total)
  M.look(sys, 3, total)
  local step = 4
  if sys.handScreen then sys.set("modem", "ender") else M.modem(sys, step, total) step = step + 1 end
  sys.myKey()   -- a crypto module gets its key now, so chat is signed from the first message
  askPin(sys, step, total)
  askApps(sys, step + 1, total)
  config.set("waiste.pocket.setup", true)
  page(function(buf, w, h)
    pui.fill(buf, 1, 4, w, 3, pui.accent())
    pui.centre(buf, 5, pui.fit("Welcome, " .. sys.name() .. "!", w - 2), pui.on(colours[pui.accentName] or colours.blue), pui.accent())
    local tips = "Tap an app to open it. \171Home goes back. Swipe or tap the dots for more apps. Tap the clock at the top left for notifications, the right for the control centre."
    if sys.crypto then tips = tips .. " Your crypto module signs your messages." end
    if sys.handScreen then tips = tips .. " This " .. sys.device .. " has a built-in ender modem and Photos in full colour." end
    for i, line in ipairs(pui.wrap(tips, w - 4)) do pui.put(buf, 3, 7 + i, line, C.dim, C.bg) end
    pui.button(buf, 3, h - 2, "Start", { style = "filled", w = w - 4, id = "next" })
  end, function(event, a)
    if event == "key" and (a == keys.enter or a == keys.numPadEnter) then return "next" end
  end, true)
end

return M
