-- mail server for one domain: mailboxes like arne@shop.waiste. pockets send to it and read from it
-- through the routers, like websites (protocol waiste_mail, hosted under the domain).
--
--   register { user, auth }                       -> {}   (open to anyone unless waiste.mail.open = false)
--   send     { to, sender, subject, body, at, key, sig }  -> { id }   (anyone can send, like real mail;
--            `from` is taken: it carries the computer id through the routers)
--   list     { user, auth }                       -> { messages = { headers } }
--   read     { user, auth, id }                   -> message
--   delete   { user, auth, id }                   -> {}
--
-- auth is a hash of the address and password that the pocket makes (lib/mail.lua), so the password
-- itself never goes over the air. it can still be replayed by someone who catches it on an ender
-- modem: mailboxes are private among friends, not against a determined snoop. messages signed
-- with a crypto module are checked on the reader's pocket, so a faked sender shows up there.
local config = require("config")
local clock = require("clock")
local net = require("net")
local rpc = require("rpc")

local ROOT = "/mail"
local MAX_MESSAGES = 200
local MAX_BODY = 4000

local domain = config.get("waiste.mail.domain")
if not domain or domain == "" then
  domain = ("mail-%d"):format(os.getComputerID())
  config.set("waiste.mail.domain", domain)
end

local log = {}
local stats = { sent = 0, read = 0 }

local function note(text)
  log[#log + 1] = clock.date("%H:%M ") .. text
  if #log > 200 then table.remove(log, 1) end
  os.queueEvent("mail_log")
end

local function load(path, default)
  if not fs.exists(path) then return default end
  local f = fs.open(path, "r")
  local data = textutils.unserialize(f.readAll())
  f.close()
  return data or default
end

local function save(path, data)
  local f = fs.open(path .. ".new", "w")
  f.write(textutils.serialize(data))
  f.close()
  if fs.exists(path) then fs.delete(path) end
  fs.move(path .. ".new", path)
end

if not fs.exists(ROOT .. "/box") then fs.makeDir(ROOT .. "/box") end
local accounts = load(ROOT .. "/accounts", {})

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

local function validUser(user)
  return type(user) == "string" and user:match("^[%w%-_%.]+$") and #user <= 24
end

local function box(user) return load(ROOT .. "/box/" .. user, {}) end
local function saveBox(user, messages) save(ROOT .. "/box/" .. user, messages) end

local function check(msg)
  local user = type(msg.user) == "string" and msg.user:lower() or nil
  if not validUser(user) then error("no such mailbox", 0) end
  local account = accounts[user]
  if not account or account.auth ~= msg.auth then error("wrong address or password", 0) end
  return user
end

local function text(v, max) return type(v) == "string" and v:sub(1, max) or "" end

local handlers = {}

function handlers.register(msg)
  if config.get("waiste.mail.open") == false then error("this server doesn't take new mailboxes, ask its owner", 0) end
  local user = type(msg.user) == "string" and msg.user:lower() or nil
  if not validUser(user) then error("a name may only have letters, digits, - _ and .", 0) end
  if type(msg.auth) ~= "string" or #msg.auth < 8 then error("no password", 0) end
  if accounts[user] then
    if accounts[user].auth == msg.auth then return {} end   -- the same pocket again: fine
    error(user .. "@" .. domain .. " is taken", 0)
  end
  accounts[user] = { auth = msg.auth, added = clock.date("%Y-%m-%d %H:%M") }
  save(ROOT .. "/accounts", accounts)
  note("new mailbox " .. user)
  return {}
end

function handlers.send(msg)
  local to = type(msg.to) == "string" and msg.to:lower():match("^([^@]+)") or nil
  if not validUser(to) or not accounts[to] then error("no mailbox " .. tostring(msg.to) .. " on " .. domain, 0) end
  local messages = box(to)
  if #messages >= MAX_MESSAGES then error(to .. "@" .. domain .. " is full", 0) end
  local id = ("%d-%d"):format(os.epoch("utc"), math.random(1000, 9999))
  messages[#messages + 1] = {
    id = id, from = text(msg.sender, 64), to = to .. "@" .. domain, subject = text(msg.subject, 80),
    body = text(msg.body, MAX_BODY), at = tonumber(msg.at) or os.epoch("utc"),
    key = type(msg.key) == "string" and msg.key:sub(1, 128) or nil,
    sig = type(msg.sig) == "string" and msg.sig:sub(1, 128) or nil, unread = true,
  }
  saveBox(to, messages)
  stats.sent = stats.sent + 1
  note(("%s -> %s"):format(text(msg.sender, 40), to))
  return { id = id }
end

function handlers.list(msg)
  local user = check(msg)
  local list = {}
  for _, m in ipairs(box(user)) do
    list[#list + 1] = { id = m.id, from = m.from, subject = m.subject, at = m.at, unread = m.unread }
  end
  return { messages = list }
end

function handlers.read(msg)
  local user = check(msg)
  local messages = box(user)
  for _, m in ipairs(messages) do
    if m.id == msg.id then
      if m.unread then
        m.unread = nil
        saveBox(user, messages)
      end
      stats.read = stats.read + 1
      return m
    end
  end
  error("no such message", 0)
end

function handlers.delete(msg)
  local user = check(msg)
  local messages = box(user)
  for i, m in ipairs(messages) do
    if m.id == msg.id then
      table.remove(messages, i)
      saveBox(user, messages)
      return {}
    end
  end
  error("no such message", 0)
end

local function summary()
  if waiste then waiste.info.summary = ("%s, %d mailboxes, %d sent"):format(domain, count(accounts), stats.sent) end
end

local function screen()
  while true do
    local w, h = term.getSize()
    term.setBackgroundColour(colours.black)
    term.clear()
    term.setCursorPos(1, 1)
    term.setBackgroundColour(colours.lime)
    term.setTextColour(colours.black)
    term.clearLine()
    term.write((" MAIL SERVER  %s  #%d"):format(domain, os.getComputerID()):sub(1, w))
    term.setCursorPos(1, 2)
    term.setBackgroundColour(colours.grey)
    term.setTextColour(colours.white)
    term.clearLine()
    term.write((" %d mailboxes, %d sent, %d read"):format(count(accounts), stats.sent, stats.read):sub(1, w))
    term.setBackgroundColour(colours.black)
    term.setTextColour(colours.lightGrey)
    local first = math.max(1, #log - (h - 3) + 1)
    for i = first, #log do
      term.setCursorPos(1, 3 + i - first)
      term.write(log[i]:sub(1, w))
    end
    summary()
    os.pullEvent("mail_log")
  end
end

if not rednet.isOpen() then error("no modem: the mail server needs a wired modem on the base's cable", 0) end
note("serving " .. domain)
parallel.waitForAny(screen, function()
  rpc.serve(net.MAIL, domain, handlers, function(_, msg, ok, err)
    if not ok then note(("%s failed: %s"):format(tostring(msg.op), tostring(err))) end
  end)
end)
