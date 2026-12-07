-- Chat: the public channel, groups (by name) and direct messages to contacts.
-- everything sent over a modem is public: public and group messages can be read by anyone in
-- range. with a crypto module every message is signed (a faked name shows up with a red "!"),
-- and direct messages are encrypted when the other pocket has a crypto module too.
local clock = require("clock")
local net = require("net")
local pui = require("pui")

local C = pui.C
local M = {}

local chats            -- cid -> { title, kind = public|group|dm, peer, peerId, messages, unread, at }
local viewing          -- cid of the conversation on screen
local MAX = 100

local function load(sys)
  if not chats then
    chats = sys.load("chats", {})
    chats.public = chats.public or { title = "Public", kind = "public", messages = {}, unread = 0, at = 0 }
  end
  return chats
end

local function save(sys) sys.save("chats", chats) end

local function payload(from, text, at, group, dm)
  local p = "waiste-chat\0" .. tostring(from) .. "\0" .. tostring(text) .. "\0" .. tostring(at)
  if group then p = p .. "\0g:" .. group end
  if dm then p = p .. "\0dm" end
  return p
end

local function add(sys, cid, entry)
  local chat = load(sys)[cid]
  chat.messages[#chat.messages + 1] = entry
  while #chat.messages > MAX do table.remove(chat.messages, 1) end
  chat.at = os.epoch("utc")
  if viewing ~= cid and not entry.mine then chat.unread = (chat.unread or 0) + 1 end
  save(sys)
end

function M.unread(sys)
  local n = 0
  for _, chat in pairs(load(sys)) do n = n + (chat.unread or 0) end
  return n
end

-- background: a message came in (from the OS listener)
function M.receive(sys, sender, msg, protocol)
  if protocol == "waiste_where" then
    sys.module("maps").receive(sys, sender, msg)
    return
  end
  load(sys)
  local from = tostring(msg.from or ("#" .. sender)):sub(1, 16)
  local text = msg.text
  local dm = msg.dm == true
  if dm and type(msg.box) == "string" then
    if not sys.crypto then return end
    local ok, plain = pcall(sys.crypto.decrypt, msg.box)
    if not ok or type(plain) ~= "string" then return end
    text = plain
  end
  if type(text) ~= "string" then return end
  text = text:sub(1, 300)
  local group = type(msg.group) == "string" and msg.group:sub(1, 24) or nil
  local cid
  if dm then
    cid = "d:" .. from
    if not chats[cid] then chats[cid] = { title = from, kind = "dm", peer = from, messages = {}, unread = 0 } end
    chats[cid].peerId = sender
  elseif group then
    cid = "g:" .. group
    if not chats[cid] then return end    -- not in that group
  else
    cid = "public"
  end
  local trust = sys.trust(from, msg.key, msg.sig, payload(from, text, msg.at, group, dm), msg.at)
  add(sys, cid, { at = clock.date("%H:%M"), from = from, text = text, trust = trust, locked = msg.box ~= nil })
  if viewing ~= cid then
    if cid == "public" then
      sys.badges.chat = (sys.badges.chat or 0) + 1
      os.queueEvent("pocket_redraw")
    else
      local bad = (trust == "forged" or trust == "changed") and "!" or ""
      sys.notify(group and (bad .. from .. " in " .. group) or (bad .. from), text, "chat")
    end
  end
  os.queueEvent("pocket_chat", cid)
end

local function send(sys, cid, text)
  if not rednet.isOpen() then return false, "no modem" end
  local chat = load(sys)[cid]
  local msg = { from = sys.name():sub(1, 16), at = os.epoch("utc") }
  local group = chat.kind == "group" and chat.title or nil
  local dm = chat.kind == "dm"
  msg.group = group
  msg.dm = dm or nil
  sys.sign(msg, payload(msg.from, text, msg.at, group, dm))
  local locked = false
  if dm then
    local contact = sys.contact(chat.peer)
    local id = chat.peerId or (contact and contact.id)
    if not id then return false, "no computer id for " .. chat.peer .. ", add it in Contacts" end
    local key = sys.keyOf(chat.peer)
    if key and sys.crypto then
      local ok, box = pcall(sys.crypto.encrypt, key, text)
      if ok and box then msg.box, locked = box, true end
    end
    if not locked then msg.text = text end
    rednet.send(id, msg, net.CHAT)
  else
    msg.text = text
    rednet.broadcast(msg, net.CHAT)
  end
  add(sys, cid, { at = clock.date("%H:%M"), from = sys.name(), text = text, mine = true, locked = locked })
  return true
end

-- the conversation screen: bubbles, newest at the bottom, a text bar with Send
local INK = { new = colours.cyan, changed = colours.red, forged = colours.red }

local function conversation(sys, cid)
  local w, h = term.native().getSize()
  local chat = load(sys)[cid]
  viewing = cid
  chat.unread = 0
  if cid == "public" then sys.clearBadge("chat") end
  save(sys)
  local draft, scroll, dragY = "", 0, nil
  local enter = true
  local note
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Chats", { style = "plain", id = "back", w = 7 })
    local head = chat.kind == "group" and ("# " .. chat.title) or chat.title
    pui.centre(buf, 2, pui.fit(head, w - 16), C.text, C.bg)
    if chat.kind ~= "public" then pui.button(buf, w - 5, 2, "Leave", { style = "plain", id = "leave", w = 5, colour = colours.red }) end
    local sub = chat.kind == "public" and (sys.crypto and "public, signed" or "public: anyone can read")
      or chat.kind == "group" and "group: anyone who joins can read"
      or (sys.keyOf(chat.peer) and sys.crypto and "encrypted" or "not encrypted")
    pui.centre(buf, 3, sub, C.dim, C.bg)

    -- lines of every bubble
    local lines = {}
    local bw = math.max(10, math.floor(w * 0.75))
    for _, m in ipairs(chat.messages) do
      local bad = m.trust == "changed" or m.trust == "forged"
      if not m.mine and chat.kind ~= "dm" then
        lines[#lines + 1] = { text = (bad and "!" or "") .. m.from .. "  " .. m.at, x = 2, fg = pui.col(INK[m.trust] or C.dim) }
      end
      local wrapped = pui.wrap(m.text, bw - 2)
      local width = 0
      for _, l in ipairs(wrapped) do width = math.max(width, #l) end
      for i, l in ipairs(wrapped) do
        local text = " " .. l .. (" "):rep(width - #l) .. " "
        if m.mine then
          lines[#lines + 1] = { text = text, x = w - #text, fg = pui.on(colours[pui.accentName] or colours.blue), bg = pui.accent() }
        else
          lines[#lines + 1] = { text = text, x = 2, fg = bad and pui.col(colours.red) or C.text, bg = C.surface }
        end
      end
      if m.mine then lines[#lines + 1] = { text = (m.locked and "\4 " or "") .. m.at, x = w - #m.at - (m.locked and 3 or 1), fg = C.dim } end
      lines[#lines + 1] = { text = "" }
    end
    local top, bottom = 5, h - 2
    local room = bottom - top + 1
    local maxScroll = math.max(0, #lines - room)
    scroll = math.max(0, math.min(scroll, maxScroll))
    local first = math.max(1, #lines - room + 1 - scroll)
    for i = first, math.min(#lines, first + room - 1) do
      local l = lines[i]
      local y = top + i - first
      if l.text ~= "" then pui.put(buf, l.x, y, l.text, l.fg, l.bg or C.bg) end
    end
    if #chat.messages == 0 then pui.centre(buf, 8, "no messages yet", C.dim, C.bg) end
    if note then pui.centre(buf, bottom, note, pui.col(colours.red), C.bg) end
    -- text bar
    pui.fill(buf, 1, h, w, 1, C.surface)
    local shown = draft == "" and "Message" or draft
    if #shown > w - 9 then shown = shown:sub(-(w - 9)) end
    pui.put(buf, 2, h, shown, draft == "" and C.dim or C.text, C.surface)
    pui.button(buf, w - 5, h, "Send", { style = "filled", w = 6, id = "send", disabled = draft == "" })
    if enter then pui.slide(buf, 1) enter = false else buf.present() end

    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if event == "char" then draft = (draft .. a):sub(1, 300) note = nil
    elseif event == "paste" then draft = (draft .. a):sub(1, 300)
    elseif event == "key" and a == keys.backspace then draft = draft:sub(1, -2)
    elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then id = draft ~= "" and "send" or id
    elseif event == "key" and a == keys.tab then id = "back"
    elseif event == "mouse_scroll" then scroll = scroll - a * 2
    elseif event == "mouse_click" then dragY = c
    elseif event == "mouse_drag" and dragY then scroll = scroll + (c - dragY) dragY = c
    elseif event == "pocket_chat" and a == cid then chat.unread = 0
    end
    if id == "back" then break
    elseif id == "send" and draft ~= "" then
      local ok, err = send(sys, cid, draft)
      if ok then draft, scroll, note = "", 0, nil else note = err end
    elseif id == "leave" then
      if pui.alert("Leave " .. chat.title .. "?", "the messages on this pocket go too", { "Leave", "Cancel" }) == 1 then
        chats[cid] = nil
        save(sys)
        break
      end
    end
  end
  viewing = nil
  sys.clearBadge("chat")
end
M.conversation = conversation

-- opens (or starts) a direct chat with a contact
function M.direct(sys, name, id)
  local list = load(sys)
  local cid = "d:" .. name
  if not list[cid] then list[cid] = { title = name, kind = "dm", peer = name, peerId = id, messages = {}, unread = 0, at = os.epoch("utc") } end
  if id then list[cid].peerId = id end
  save(sys)
  conversation(sys, cid)
end

function M.open(sys)
  local enter = "push"
  while true do
    local list = load(sys)
    local ids = {}
    for cid in pairs(list) do ids[#ids + 1] = cid end
    table.sort(ids, function(a, b)
      if a == "public" or b == "public" then return a == "public" end
      return (list[a].at or 0) > (list[b].at or 0)
    end)
    local rows = {}
    for _, cid in ipairs(ids) do
      local chat = list[cid]
      local last = chat.messages[#chat.messages]
      local icon = chat.kind == "dm" and "@" or "#"
      rows[#rows + 1] = {
        id = cid, label = chat.title, chevron = true, icon = icon,
        iconColour = chat.kind == "dm" and colours.orange or chat.kind == "group" and colours.purple or colours.green,
        detail = (chat.unread or 0) > 0 and ("\7 " .. chat.unread) or (last and last.at) or "",
      }
    end
    local choice = pui.list({
      title = "Chat", subtitle = sys.crypto and "signed with your crypto module" or nil,
      back = true, backLabel = "Home", action = "New", enter = enter,
      sections = { { rows = rows } },
      onEvent = function(event) if event == "pocket_chat" then return "refresh" end end,
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then
      local what = pui.list({ title = "New chat", back = true, backLabel = "Chats", enter = "push", sections = { { rows = {
        { id = "group", label = "Join a group", chevron = true, icon = "#", iconColour = colours.purple },
        { id = "dm", label = "Message a contact", chevron = true, icon = "@", iconColour = colours.orange },
      }, footer = "a group is just a name: everyone who joins the same name is in it" } } })
      if what == "group" then
        local name = pui.prompt("Group", "name", "", false, "letters and digits, like base-crew")
        if name and name:match("%S") then
          name = name:gsub("[^%w%-_ ]", ""):sub(1, 24)
          list["g:" .. name] = list["g:" .. name] or { title = name, kind = "group", messages = {}, unread = 0, at = os.epoch("utc") }
          save(sys)
          conversation(sys, "g:" .. name)
        end
      elseif what == "dm" then
        local rows_ = {}
        for _, ct in ipairs(sys.contacts()) do
          if ct.id then rows_[#rows_ + 1] = { id = ct.name, label = ct.name, detail = "#" .. ct.id } end
        end
        local who = pui.list({ title = "To", back = true, backLabel = "Cancel", enter = "push", empty = "no contacts with a computer id",
          sections = { { rows = rows_, footer = "add people in Contacts (Nearby shows who is around)" } } })
        local ct = who ~= "back" and sys.contact(who)
        if ct then M.direct(sys, ct.name, ct.id) end
      end
    elseif choice ~= "refresh" and list[choice] then
      conversation(sys, choice)
    end
  end
end

return M
