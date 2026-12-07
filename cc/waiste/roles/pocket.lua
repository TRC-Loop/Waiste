-- Waiste pocket OS: welcome wizard, app grid, browser, chat, people, store, settings, lock.
-- best on an advanced pocket computer (colour, touch) with an ender modem (works everywhere).
-- a wireless modem reaches about 64 blocks. CC can't tell the two apart, so the wizard asks.
-- everything sent over a modem is public: don't chat secrets.
--
-- with the CC: Infrastructure mod: on an Infra Pocket or Infra Tablet (built-in ender modem, pixel
-- screen) it skips the modem question, uses the tablet's room and adds Photos in full colour. a
-- crypto module (pocket upgrade) signs chat messages, so others can tell when a name is faked.
--
-- apps are lua files in /apps. the store installs the ones in the Waiste repo (roles.json "apps"),
-- and you can write your own there too. an app is normal code with full access to the pocket,
-- so the store only offers apps from the repo, never from websites.
local browser = require("browser")
local clock = require("clock")
local config = require("config")
local hash = require("hash")
local net = require("net")
local picker = require("picker")
local update = require("update")
local infra = require("infra")
local wimg = require("wimg")

local myId = os.getComputerID()
local colourful = term.isColour()
local chat = {}           -- { at, from, text, mine }
local unread = 0
local inChat = false
local online = {}         -- id -> { packet, at }
local APPS = "/apps"
local DATA = "/appdata"
local handScreen, device = infra.handheld()   -- pixel screen of an Infra Pocket/Tablet, or nil
local crypto = peripheral.find("crypto")      -- crypto module upgrade, or nil

local ACCENTS = { "lime", "cyan", "orange", "pink", "purple", "yellow", "lightBlue", "red" }

-- helpers

local function col(c)
  -- normal pocket computers only show greys
  if colourful then return c end
  if c == colours.black or c == colours.white or c == colours.grey or c == colours.lightGrey then return c end
  return colours.white
end

local function accent()
  local c = col(colours[config.get("waiste.pocket.accent") or "lime"] or colours.lime)
  picker.accent = c   -- lists in the pocket OS use the same colour
  return c
end

local function name()
  return config.get("waiste.user") or os.getComputerLabel() or ("pocket-" .. myId)
end

local function modemKind()
  if handScreen then return "ender" end   -- built into Infra handhelds
  return config.get("waiste.pocket.modem") or "wireless"
end

-- signed chat. trust on first use: the first key seen for a name is remembered, a message with
-- that name and another key is marked. replays within 2 minutes aren't caught
local pinned
local function hex(s) return (s:gsub(".", function(ch) return ("%02x"):format(ch:byte()) end)) end

local function pinnedKeys()
  if pinned then return pinned end
  pinned = {}
  local f = fs.open(DATA .. "/chat-keys", "r")
  if f then
    pinned = textutils.unserialize(f.readAll()) or {}
    f.close()
  end
  return pinned
end

local function savePinned()
  if not fs.exists(DATA) then fs.makeDir(DATA) end
  local f = fs.open(DATA .. "/chat-keys", "w")
  f.write(textutils.serialize(pinned))
  f.close()
end

local function chatPayload(m)
  return "waiste-chat\0" .. tostring(m.from) .. "\0" .. tostring(m.text) .. "\0" .. tostring(m.at)
end

-- ok, new (first time this name), changed (another key than before), forged, unsigned, unchecked
local function trust(msg)
  if type(msg.key) ~= "string" or type(msg.sig) ~= "string" then return "unsigned" end
  if not crypto then return "unchecked" end
  if type(msg.at) ~= "number" or math.abs(os.epoch("utc") - msg.at) > 120000 then return "forged" end
  local ok, valid = pcall(crypto.verify, msg.key, chatPayload(msg), msg.sig)
  if not (ok and valid) then return "forged" end
  local keys, k = pinnedKeys(), hex(msg.key)
  if not keys[msg.from] then
    keys[msg.from] = k
    savePinned()
    return "new"
  end
  return keys[msg.from] == k and "ok" or "changed"
end

local function myKey()
  if not crypto then return nil end
  local ok, has = pcall(crypto.hasKey)
  if ok and not has then pcall(crypto.generateKey) end
  local okKey, key = pcall(crypto.getPublicKey)
  return okKey and key or nil
end

local function fingerprint(key)
  return key and hex(crypto.hash(key)):sub(1, 12) or nil
end

local function fill(bg)
  term.setBackgroundColour(bg or colours.black)
  term.clear()
end

local function put(x, y, text, fg, bg)
  term.setCursorPos(x, y)
  if bg then term.setBackgroundColour(bg) end
  if fg then term.setTextColour(fg) end
  term.write(text)
end

local function centre(y, text, fg, bg)
  local w = term.getSize()
  put(math.max(1, math.floor((w - #text) / 2) + 1), y, text, fg, bg)
end

local function wrapLines(text, width)
  local lines = {}
  for para in (text .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      if #line + #word + 1 > width and line ~= "" then
        lines[#lines + 1] = line
        line = word
      else
        line = line == "" and word or (line .. " " .. word)
      end
    end
    lines[#lines + 1] = line
  end
  return lines
end

-- top bar with a title and a close "x". returns the size
local function bar(title, close)
  local w, h = term.getSize()
  term.setCursorPos(1, 1)
  term.setBackgroundColour(accent())
  term.setTextColour(colours.black)
  term.clearLine()
  term.write(" " .. title)
  if close then put(w - 2, 1, " x ", colours.white, col(colours.red)) end
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  return w, h
end

local function isClose(event, a, b, c)
  local w = term.getSize()
  return (event == "mouse_click" and c == 1 and b >= w - 2) or (event == "key" and a == keys.tab)
end

local function message(title, text)
  fill()
  local w = bar(title)
  for i, line in ipairs(wrapLines(tostring(text), w - 2)) do put(2, 2 + i, line, colours.white) end
  local _, h = term.getSize()
  centre(h, "press any key", col(colours.lightGrey))
  os.pullEvent("key")
end

-- text field on one line: returns the text, or nil on tab
local function field(x, y, width, value, hidden)
  value = value or ""
  term.setCursorBlink(true)
  while true do
    local shown = hidden and ("*"):rep(#value) or value
    if #shown > width - 1 then shown = shown:sub(-(width - 1)) end
    put(x, y, shown .. (" "):rep(width - #shown), colours.white, colours.grey)
    term.setCursorPos(x + #shown, y)
    local event, a = os.pullEvent()
    if event == "char" then value = value .. a
    elseif event == "paste" then value = value .. a
    elseif event == "key" and a == keys.backspace then value = value:sub(1, -2)
    elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then break
    elseif event == "key" and a == keys.tab then value = nil break
    end
  end
  term.setCursorBlink(false)
  term.setBackgroundColour(colours.black)
  return value
end

-- pin: a salted hash. this keeps a friend out of your pocket, not an admin or someone with ctrl+t
-- while it boots: CC has no real security on the computer itself
local function pinHash(pin, salt)
  return salt .. ":" .. hash.of(salt .. "|" .. pin .. "|" .. myId)
end

local function pinMatches(pin)
  local stored = config.get("waiste.pocket.pin")
  if not stored then return true end
  local salt = stored:match("^(.-):")
  return salt ~= nil and pinHash(pin, salt) == stored
end

-- apps

local function catalogue()
  local manifest = update.localManifest()
  return manifest and manifest.apps or {}
end

local function installedApps()
  local list = {}
  for appName in (config.get("waiste.apps") or ""):gmatch("[^,%s]+") do list[#list + 1] = appName end
  return list
end

local function setInstalled(list)
  config.set("waiste.apps", #list > 0 and table.concat(list, ",") or nil)
end

-- every app in /apps: the store's with their title and colour, your own with the file name
local function localApps()
  local apps, known = {}, catalogue()
  if not fs.isDir(APPS) then return apps end
  local files = fs.list(APPS)
  table.sort(files)
  for _, file in ipairs(files) do
    local id = file:match("^(.+)%.lua$")
    if id and not fs.isDir(fs.combine(APPS, file)) then
      local info = known[id] or {}
      apps[#apps + 1] = {
        id = id, title = info.title or id, icon = info.icon or (id:sub(1, 3)),
        colour = colours[info.colour or ""] or colours.grey, path = fs.combine(APPS, file), own = known[id] == nil,
      }
    end
  end
  return apps
end

-- what apps get as the global `app`
local function appApi(title)
  return {
    user = name(),
    accent = accent(),
    colourful = colourful,
    colour = col,
    bar = function(text) return bar(text or title, true) end,
    isClose = isClose,
    message = message,
    centre = centre,
    data = function(file)
      if not fs.exists(DATA) then fs.makeDir(DATA) end
      return fs.combine(DATA, file)
    end,
  }
end

local function runApp(path, title)
  local env = setmetatable({ app = appApi(title), waiste = waiste, shell = shell }, { __index = _ENV })
  local fn, err = loadfile(path, nil, env)
  if not fn then return message(title .. " is broken", err) end
  local ok, runErr = pcall(fn)
  term.setCursorBlink(false)
  term.setTextColour(colours.white)
  if not ok and runErr ~= "Terminated" then message(title .. " crashed", runErr) end
end

-- installs/removes store apps with the normal updater
local function applyApps(list)
  setInstalled(list)
  if not (waiste and waiste.installApps) then return false, "only works inside Waiste" end
  fill()
  bar("Store")
  centre(8, "installing...", colours.white)
  local changed, err = waiste.installApps()
  if changed == nil then return false, err end
  return true
end

-- background: chat and who's online

local function listen()
  while true do
    local sender, msg, protocol = rednet.receive()
    if protocol == net.CHAT and type(msg) == "table" and type(msg.text) == "string" then
      msg.from = tostring(msg.from or ("#" .. sender)):sub(1, 16)
      chat[#chat + 1] = { at = clock.date("%H:%M"), from = msg.from, text = msg.text:sub(1, 200), trust = trust(msg) }
      if #chat > 100 then table.remove(chat, 1) end
      if not inChat then unread = unread + 1 end
      os.queueEvent("pocket_chat")
    elseif protocol == net.STATUS and type(msg) == "table" then
      online[sender] = { packet = msg, at = os.clock() }
    end
  end
end

local function onlineCount()
  local n = 0
  for _, entry in pairs(online) do
    if os.clock() - entry.at < 40 then n = n + 1 end
  end
  return n
end

-- built-in apps

local function chatApp()
  inChat, unread = true, 0
  local text = ""
  while true do
    fill()
    local w, h = bar(crypto and "Chat  (public, signed)" or "Chat  (public)", true)
    -- newest messages at the bottom, wrapped. faked names in red with a !, unsigned ones grey
    local INK = { ok = colours.white, new = col(colours.cyan), unsigned = col(colours.lightGrey),
      unchecked = col(colours.lightGrey), changed = col(colours.red), forged = col(colours.red) }
    local lines = {}
    for _, m in ipairs(chat) do
      local bad = m.trust == "changed" or m.trust == "forged"
      local ink = m.mine and accent() or INK[m.trust] or colours.white
      for _, line in ipairs(wrapLines(m.at .. " " .. (bad and "!" or "") .. m.from .. ": " .. m.text, w)) do
        lines[#lines + 1] = { text = line, ink = ink }
      end
    end
    local first = math.max(1, #lines - (h - 3) + 1)
    for i = first, #lines do
      put(1, 2 + i - first, lines[i].text, lines[i].ink, colours.black)
    end
    if #lines == 0 then put(1, 3, "no messages yet", col(colours.lightGrey)) end
    term.setCursorPos(1, h)
    term.setBackgroundColour(colours.grey)
    term.setTextColour(colours.white)
    term.clearLine()
    local shown = text
    if #shown > w - 3 then shown = shown:sub(-(w - 3)) end
    term.write("> " .. shown)
    term.setCursorBlink(true)
    local event, a, b, c = os.pullEvent()
    if event == "char" then
      text = text .. a
    elseif event == "key" and a == keys.backspace then
      text = text:sub(1, -2)
    elseif event == "key" and a == keys.enter and text ~= "" then
      if rednet.isOpen() then
        local msg = { from = name():sub(1, 16), text = text, at = os.epoch("utc") }
        local key = myKey()
        if key then
          local ok, sig = pcall(crypto.sign, chatPayload(msg))
          if ok then msg.key, msg.sig = key, sig end
        end
        rednet.broadcast(msg, net.CHAT)
        chat[#chat + 1] = { at = clock.date("%H:%M"), from = name(), text = text, mine = true }
      end
      text = ""
    elseif isClose(event, a, b, c) then
      break
    end
  end
  term.setCursorBlink(false)
  inChat = false
end

local function peopleApp()
  local items, ids = {}, {}
  for id, entry in pairs(online) do
    if os.clock() - entry.at < 40 then ids[#ids + 1] = id end
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local p = online[id].packet
    items[#items + 1] = {
      label = (p.label or ("#" .. id)),
      detail = (p.code or "?") .. " " .. (p.address or "") .. (p.error and "  ERROR" or ""),
      colour = p.error and colours.red or nil, value = "back",
    }
  end
  items[#items + 1] = { label = "< back", value = "back" }
  picker.choose({ title = "People", subtitle = #ids .. " computers in range", items = items, empty = "nobody in range", cancel = true })
end

local function storeApp()
  while true do
    local apps, installed = catalogue(), {}
    for _, appName in ipairs(installedApps()) do installed[appName] = true end
    local ids = {}
    for id in pairs(apps) do ids[#ids + 1] = id end
    table.sort(ids)
    local items = {}
    for _, id in ipairs(ids) do
      local a = apps[id]
      items[#items + 1] = {
        label = (installed[id] and "[x] " or "[ ] ") .. a.title,
        detail = a.detail or "", value = id, colour = installed[id] and accent() or nil,
      }
    end
    items[#items + 1] = { label = "< back", value = "back" }
    local choice = picker.choose({ title = "Store", subtitle = "pick an app to get or remove it", items = items, empty = "no apps", cancel = true })
    if choice == nil or choice == "back" then return end
    local list = installedApps()
    if installed[choice] then
      for i = #list, 1, -1 do if list[i] == choice then table.remove(list, i) end end
    else
      list[#list + 1] = choice
    end
    local ok, err = applyApps(list)
    if not ok then message("Store", "couldn't change the apps: " .. tostring(err)) end
  end
end

-- Photos: the pictures from the repo's images/ folder, in full colour on the pixel screen of an
-- Infra Pocket/Tablet. tap the left/right half (or the arrow keys) for the previous/next one
local function photosApp()
  fill()
  bar("Photos", true)
  centre(8, "loading pictures...", colours.white)
  local manifest = update.fetchManifest() or update.localManifest()
  local body, err = manifest and update.fetchFile(manifest, "images/index.json")
  local index = body and textutils.unserializeJSON(body)
  if type(index) ~= "table" or #index == 0 then
    return message("Photos", "no pictures: " .. tostring(err or "upload some to images/ in the repo"))
  end
  local i = 1
  while true do
    fill()
    bar("Photos", true)
    centre(8, index[i].name, colours.white)
    centre(10, ("%d / %d"):format(i, #index), col(colours.lightGrey))
    local data, loadErr = update.fetchFile(manifest, "images/" .. index[i].file)
    local pic, parseErr = data and wimg.parse(data)
    if not pic then return message("Photos", tostring(loadErr or parseErr)) end
    wimg.drawRGB(handScreen, pic)
    handScreen.setGraphicsMode(true)
    local step
    repeat
      local event, a, b = os.pullEvent()
      if event == "screen_touch" then
        local sw = handScreen.getSize()
        step = b <= sw / 2 and -1 or 1
      elseif event == "key" and (a == keys.left or a == keys.right) then
        step = a == keys.left and -1 or 1
      elseif event == "key" and (a == keys.tab or a == keys.q or a == keys.backspace) then
        step = 0
      end
    until step
    handScreen.setGraphicsMode(false)
    if step == 0 then return end
    i = (i - 1 + step) % #index + 1
  end
end

local function shellApp()
  fill()
  term.setTextColour(colours.white)
  term.setCursorPos(1, 1)
  print("Shell. Type exit to go back.")
  os.run({ shell = shell }, "/rom/programs/shell.lua")
end

-- lock screen. ctrl+t is ignored while it shows

local function lockScreen()
  if not config.get("waiste.pocket.pin") then return end
  local pullEvent = os.pullEvent
  os.pullEvent = os.pullEventRaw
  local wrong = 0
  local ok, err = pcall(function()
    while true do
      fill()
      local w, h = term.getSize()
      put(1, 1, (" "):rep(w), nil, accent())
      centre(5, clock.date("%H:%M"), colours.white, colours.black)
      centre(7, name(), accent())
      centre(10, "enter your PIN", col(colours.lightGrey))
      if wrong > 0 then centre(14, "wrong PIN", col(colours.red)) end
      local pin = field(math.floor(w / 2) - 4, 12, 9, "", true)
      if pin and pinMatches(pin) then return end
      if pin then
        wrong = wrong + 1
        if wrong % 3 == 0 then
          centre(14, "too many tries, wait 10s", col(colours.red))
          sleep(10)
        end
      end
    end
  end)
  os.pullEvent = pullEvent
  if not ok then error(err, 0) end
end

-- choosing things in the wizard and settings

local function chooseAccent(title)
  if not colourful then return end
  local current = 1
  for i, a in ipairs(ACCENTS) do if a == config.get("waiste.pocket.accent") then current = i end end
  while true do
    config.set("waiste.pocket.accent", ACCENTS[current])
    fill()
    local w = bar(title)
    put(2, 3, "pick a colour", colours.white)
    local spots = {}
    for i, a in ipairs(ACCENTS) do
      local x = 2 + ((i - 1) % 4) * 6
      local y = 5 + math.floor((i - 1) / 4) * 4
      for dy = 0, 1 do put(x, y + dy, (i == current and "[  ]" or "    "), colours.white, colours[a]) end
      spots[i] = { x = x, y = y }
    end
    put(2, 14, ACCENTS[current], accent(), colours.black)
    put(2, 16, "arrows or tap, enter = ok", col(colours.lightGrey))
    local event, a, b, c = os.pullEvent()
    if event == "key" then
      if a == keys.left then current = (current - 2) % #ACCENTS + 1
      elseif a == keys.right then current = current % #ACCENTS + 1
      elseif a == keys.up or a == keys.down then current = (current + 3) % #ACCENTS + 1
      elseif a == keys.enter then return end
    elseif event == "mouse_click" then
      for i, s in ipairs(spots) do
        if b >= s.x and b < s.x + 4 and c >= s.y and c <= s.y + 1 then
          if i == current then return end
          current = i
        end
      end
    end
  end
end

local function chooseModem()
  local kind = picker.choose({ title = "Modem  4/6", subtitle = rednet.isOpen() and "which modem is in it?" or "no modem found yet!", items = {
    { label = "ender modem", detail = "any distance, any dimension", value = "ender" },
    { label = "wireless modem", detail = "about 64 blocks", value = "wireless" } } })
  config.set("waiste.pocket.modem", kind)
end

local function choosePin()
  fill()
  local w = bar("PIN  5/6")
  put(2, 3, "lock it with a PIN?", colours.white)
  for i, line in ipairs(wrapLines("keeps friends out. not admins, and not someone who holds ctrl+t while it boots.", w - 2)) do
    put(2, 4 + i, line, col(colours.lightGrey))
  end
  put(2, 10, "PIN (empty = no PIN)", colours.white)
  local pin = field(2, 11, 12, "", true)
  if not pin or pin == "" then
    config.set("waiste.pocket.pin", nil)
    return
  end
  put(2, 13, "again", colours.white, colours.black)
  local again = field(2, 14, 12, "", true)
  if again ~= pin then
    message("PIN", "the two PINs were different, no PIN set")
    return
  end
  local salt = tostring(math.random(100000, 999999))
  config.set("waiste.pocket.pin", pinHash(pin, salt))
end

local function chooseName(title)
  fill()
  bar(title)
  put(2, 4, "what should we call you?", colours.white)
  put(2, 8, "shown in chat and on the", col(colours.lightGrey))
  put(2, 9, "status board", col(colours.lightGrey))
  local typed = field(2, 6, 20, config.get("waiste.user") or "")
  if typed then
    typed = typed:gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 16)
    if typed ~= "" then
      config.set("waiste.user", typed)
      if not os.getComputerLabel() then os.setComputerLabel((typed .. "s-pocket"):gsub("[^%w%-_]", "")) end
    end
  end
end

-- welcome wizard, on the first start (and again from Settings)

local function dots(step, total)
  local _, h = term.getSize()
  local text = ""
  for i = 1, total do text = text .. (i == step and "o " or ". ") end
  centre(h, text, accent(), colours.black)
end

local function wizard()
  local total = 6
  -- 1 welcome
  local w, h = term.getSize()
  for frame = 1, #ACCENTS do
    fill()
    local c = colourful and colours[ACCENTS[frame]] or colours.white
    for y = 4, 8 do put(1, y, (" "):rep(w), nil, c) end
    centre(6, "W A I S T E", colours.black, c)
    sleep(0.08)
  end
  fill()
  for y = 4, 8 do put(1, y, (" "):rep(w), nil, accent()) end
  centre(6, "W A I S T E", colours.black, accent())
  centre(10, "pocket OS", colours.white, colours.black)
  centre(13, "let's set it up", col(colours.lightGrey))
  centre(15, "[ start ]", accent())
  dots(1, total)
  repeat local e, k = os.pullEvent() until e == "mouse_click" or (e == "key" and k == keys.enter)

  -- 2 name, 3 colour, 4 modem, 5 PIN
  chooseName("Welcome  2/" .. total)
  chooseAccent("Your colour  3/" .. total)
  if handScreen then config.set("waiste.pocket.modem", "ender") else chooseModem() end
  myKey()   -- a crypto module gets its key now, so chat is signed from the first message
  choosePin()

  -- 6 apps
  local apps, ids, picked = catalogue(), {}, {}
  for id in pairs(apps) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(installedApps()) do picked[id] = true end
  if #ids > 0 and waiste and waiste.installApps then
    local default = next(picked) == nil
    while true do
      local items = {}
      for _, id in ipairs(ids) do
        if default then picked[id] = true end
        items[#items + 1] = { label = (picked[id] and "[x] " or "[ ] ") .. apps[id].title, detail = apps[id].detail, value = id }
      end
      default = false
      items[#items + 1] = { label = "done >", value = "done", colour = accent() }
      local choice = picker.choose({ title = "Apps  6/" .. total, subtitle = "pick the apps you want", items = items })
      if choice == "done" or choice == nil then break end
      picked[choice] = not picked[choice] or nil
    end
    local list = {}
    for _, id in ipairs(ids) do if picked[id] then list[#list + 1] = id end end
    local ok, err = applyApps(list)
    if not ok then message("Apps", "couldn't install the apps now, try the Store later: " .. tostring(err)) end
  end

  -- done
  config.set("waiste.pocket.setup", true)
  fill()
  w, h = term.getSize()
  for y = 4, 8 do put(1, y, (" "):rep(w), nil, accent()) end
  centre(6, "all set, " .. name() .. "!", colours.black, accent())
  local tips = "tap an app to open it, or use the arrows and enter. tab or the x closes an app. Settings changes everything from this setup."
  if crypto then tips = tips .. " your chat messages are signed by your crypto module." end
  if handScreen then tips = tips .. " this " .. device .. " has a built-in ender modem and Photos in full colour." end
  for i, line in ipairs(wrapLines(tips, w - 2)) do put(2, 9 + i, line, colours.white, colours.black) end
  centre(h, "press any key", col(colours.lightGrey))
  os.pullEvent("key")
end

local function settingsApp()
  while true do
    local choice = picker.choose({
      title = "Settings",
      cancel = true,
      items = {
        { label = "Name", detail = name(), value = "name" },
        { label = "Colour", detail = config.get("waiste.pocket.accent") or "lime", value = "colour" },
        { label = "Modem", detail = handScreen and "ender (built in)" or modemKind(), value = "modem" },
        { label = "Chat key", detail = crypto and (fingerprint(myKey()) or "none") or "no crypto module", value = "key" },
        { label = "PIN", detail = config.get("waiste.pocket.pin") and "on" or "off", value = "pin" },
        { label = "Welcome wizard", detail = "run the setup again", value = "wizard" },
        { label = "About", detail = ("#%d  version %s"):format(myId, (update.localManifest() or {}).version or "?"), value = "about" },
        { label = "Code", detail = "use this pocket for another program", value = "code" },
        { label = "< back", value = "back" },
      },
    })
    if choice == nil or choice == "back" then return end
    if choice == "name" then chooseName("Name")
    elseif choice == "colour" then chooseAccent("Colour")
    elseif choice == "modem" then
      if handScreen then message("Modem", "the " .. device .. " has a built-in ender modem") else chooseModem() end
    elseif choice == "key" then
      if crypto then
        message("Chat key", ("your chat messages are signed with this key:\n\n%s\n\nothers remember it the first time they see your name. if another key uses your name later, they see it in red.\n\nthe key stays in the crypto module: take the module out and it goes with it."):format(fingerprint(myKey()) or "?"))
      else
        message("Chat key", "put a crypto module (CC: Infrastructure) in this pocket computer to sign your chat messages. without one, anyone can chat with your name.")
      end
    elseif choice == "pin" then
      fill()
      bar("PIN")
      if config.get("waiste.pocket.pin") then
        put(2, 3, "current PIN", colours.white)
        if pinMatches(field(2, 4, 12, "", true) or "") then choosePin() else message("PIN", "wrong PIN") end
      else
        choosePin()
      end
    elseif choice == "wizard" then wizard()
    elseif choice == "about" then
      message("About", ("Waiste pocket OS\n\n%s #%d\nversion %s\nmodem: %s (%s)\nhardware: %s\n%d computers in range\n\nby TRC-Loop"):format(
        device or "computer", myId, (update.localManifest() or {}).version or "?", modemKind(), rednet.isOpen() and "on" or "off",
        infra.hardware() or "plain CC", onlineCount()))
    elseif choice == "code" then
      if picker.confirm("pick another program and reboot?") then
        config.set("waiste.role", nil)
        os.reboot()
      end
    end
  end
end

-- home: a grid of app tiles

local function tiles()
  local list = {
    { title = "Browser", icon = "</>", colour = colours.blue, run = function() browser.run("home") end },
    { title = unread > 0 and ("Chat " .. unread) or "Chat", icon = unread > 0 and "(!)" or "...", colour = colours.lime, run = chatApp },
    { title = "People", icon = "o o", colour = colours.purple, run = peopleApp },
  }
  if handScreen then
    list[#list + 1] = { title = "Photos", icon = "[*]", colour = colours.cyan, run = photosApp }
  end
  for _, a in ipairs(localApps()) do
    list[#list + 1] = { title = a.title, icon = a.icon, colour = a.colour, run = function() runApp(a.path, a.title) end }
  end
  list[#list + 1] = { title = "Store", icon = "+", colour = colours.magenta, run = storeApp }
  list[#list + 1] = { title = "Settings", icon = "*", colour = colours.grey, run = settingsApp }
  list[#list + 1] = { title = "Shell", icon = ">_", colour = colours.black, run = shellApp }
  if config.get("waiste.pocket.pin") then
    list[#list + 1] = { title = "Lock", icon = "#", colour = colours.red, run = lockScreen }
  end
  return list
end

local TILE_W, TILE_H, TOP = 8, 3, 5

local function home()
  local selected, page = 1, 1
  while true do
    local list = tiles()
    local w, h = term.getSize()
    local COLS = math.max(3, math.floor((w - 1) / (TILE_W + 1)))   -- 3 on a pocket, 5 on a tablet
    local rows = math.max(1, math.floor((h - TOP - 1) / (TILE_H + 1)))
    local perPage = rows * COLS
    local pages = math.max(1, math.ceil(#list / perPage))
    selected = math.max(1, math.min(selected, #list))
    page = math.floor((selected - 1) / perPage) + 1

    fill()
    -- status bar: time, people around, modem
    term.setCursorPos(1, 1)
    term.setBackgroundColour(accent())
    term.setTextColour(colours.black)
    term.clearLine()
    term.write(" " .. clock.date("%H:%M"))
    local right = (rednet.isOpen() and modemKind() or "no modem") .. " "
    put(w - #right + 1, 1, right)
    local hour = tonumber(clock.date("%H")) or 12
    local greeting = hour < 5 and "good night" or hour < 12 and "good morning" or hour < 18 and "hi" or "good evening"
    put(2, 3, greeting .. ", " .. name(), colours.white, colours.black)
    put(2, 4, onlineCount() .. " computers around", col(colours.lightGrey))

    local spots = {}
    local gap = math.max(1, math.floor((w - COLS * TILE_W) / (COLS + 1)))
    for i = (page - 1) * perPage + 1, math.min(#list, page * perPage) do
      local slot = i - (page - 1) * perPage - 1
      local x = gap + (slot % COLS) * (TILE_W + gap)
      local y = TOP + 1 + math.floor(slot / COLS) * (TILE_H + 1)
      local t = list[i]
      local bg = col(t.colour)
      if t.colour == colours.black then bg = colours.grey end
      local fg = (bg == colours.white or bg == colours.yellow or bg == colours.lime or bg == colours.lightGrey) and colours.black or colours.white
      if i == selected then bg, fg = colours.white, colours.black end
      local label = t.title
      if #label > TILE_W then label = label:sub(1, TILE_W) end
      for dy = 0, TILE_H - 1 do put(x, y + dy, (" "):rep(TILE_W), fg, bg) end
      put(x + math.floor((TILE_W - #t.icon) / 2), y, t.icon, fg, bg)
      put(x + math.floor((TILE_W - #label) / 2), y + 1, label, fg, bg)
      spots[#spots + 1] = { x = x, y = y, i = i }
    end

    -- bottom line: update or page dots
    term.setBackgroundColour(colours.black)
    if waiste and waiste.updateReady then
      centre(h, " update ready, tap here ", colours.black, col(colours.lime))
    elseif pages > 1 then
      local text = ""
      for p = 1, pages do text = text .. (p == page and "o " or ". ") end
      centre(h, text, accent(), colours.black)
    end

    local event, a, b, c = os.pullEvent()
    local open
    if event == "key" then
      if a == keys.right then selected = selected % #list + 1
      elseif a == keys.left then selected = (selected - 2) % #list + 1
      elseif a == keys.down then selected = math.min(#list, selected + COLS)
      elseif a == keys.up then selected = math.max(1, selected - COLS)
      elseif a == keys.pageDown then selected = math.min(#list, selected + perPage)
      elseif a == keys.pageUp then selected = math.max(1, selected - perPage)
      elseif a == keys.enter then open = selected end
    elseif event == "mouse_scroll" then
      selected = math.max(1, math.min(#list, selected + a * perPage))
    elseif event == "mouse_click" then
      if c == h and waiste and waiste.updateReady then os.reboot() end
      for _, s in ipairs(spots) do
        if b >= s.x and b < s.x + TILE_W and c >= s.y and c < s.y + TILE_H then open = s.i end
      end
    end
    if open then
      selected = open
      list[open].run()
    end
  end
end

-- the clock on the home screen and new chat messages redraw it
local function ticker()
  while true do
    sleep(15)
    os.queueEvent("pocket_tick")
  end
end

local function main()
  if not config.get("waiste.pocket.setup") then wizard() end
  lockScreen()
  home()
end

if not rednet.isOpen() then
  print("No modem: put an ender modem (works everywhere) or a wireless modem in this pocket computer.")
end
parallel.waitForAny(main, listen, ticker)
