-- Mail: a mailbox like arne@shop.waiste on a mail server (role MAILS) that hosts that domain.
-- the pocket finds the server by DNS, like a website, and sends mail straight to the recipient's
-- domain. the password never leaves the pocket: the server only sees a hash of it (which can still
-- be replayed by someone listening on an ender modem: fine among friends, not for secrets).
-- with a crypto module mail is signed, and the reader sees whether the sender is who they say.
local domain = require("domain")
local hash = require("hash")
local net = require("net")
local pui = require("pui")

local C = pui.C
local M = {}

local function account(sys)
  local address = sys.get("mail")
  if not address then return nil end
  local user, host = address:match("^([^@]+)@(.+)$")
  local auth = sys.load("mail-auth")
  if not user or not auth then return nil end
  return { address = address, user = user, host = host, auth = auth }
end

local function authFor(address, password)
  return hash.of("waiste-mail|" .. address:lower() .. "|" .. password)
end

local function payload(m)
  return "waiste-mail\0" .. tostring(m.from) .. "\0" .. tostring(m.to) .. "\0" .. tostring(m.subject)
    .. "\0" .. tostring(m.body) .. "\0" .. tostring(m.at)
end

local function call(acc, op, fields)
  fields = fields or {}
  fields.user, fields.auth = acc.user, acc.auth
  return domain.call(net.MAIL, acc.host, op, fields, 8)
end

-- background check (the OS calls it every minute): notifies new mail
function M.check(sys)
  local acc = account(sys)
  if not acc or not rednet.isOpen() then return end
  local r = call(acc, "list")
  if not r then return end
  local seen = sys.load("mail-seen", {})
  local unread, changed = 0, false
  for _, m in ipairs(r.messages or {}) do
    if m.unread then unread = unread + 1 end
    if m.unread and not seen[m.id] then
      seen[m.id] = true
      changed = true
      sys.notify(tostring(m.from), tostring(m.subject ~= "" and m.subject or "(no subject)"), "mail")
    end
  end
  if changed then sys.save("mail-seen", seen) end
  sys.badges.mail = unread > 0 and unread or nil
end

local function busy(text)
  local w, h = term.native().getSize()
  local t = term.native()
  pui.fill(t, 1, h, w, 1, C.surface)
  pui.centre(t, h, text, C.dim, C.surface)
  pui.forget()
end

-- sign in or make a mailbox
local function setup(sys)
  local choice = pui.list({
    title = "Mail", back = true, backLabel = "Home", enter = "push",
    sections = {
      { rows = {
        { id = "signin", label = "Sign in", chevron = true },
        { id = "create", label = "Make a mailbox", chevron = true },
      }, footer = "a mailbox lives on a mail server for a domain, like you@shop.waiste. ask whoever runs the domain, or run one yourself (Mail server in the setup list)." },
    },
  })
  if choice ~= "signin" and choice ~= "create" then return false end
  local address = pui.prompt(choice == "create" and "New mailbox" or "Sign in", "address", sys.name():lower():gsub("[^%w%-_%.]", "") .. "@", false, "name@domain")
  if not address or not address:match("^[%w%-_%.]+@[%w%-_%.]+$") then
    if address then pui.alert("Mail", "an address looks like name@domain", { "OK" }) end
    return false
  end
  address = address:lower()
  local password = pui.prompt("Password", "password for " .. address, "", true, "not sent anywhere, only a hash of it")
  if not password or password == "" then return false end
  local acc = { address = address, auth = authFor(address, password) }
  acc.user, acc.host = address:match("^([^@]+)@(.+)$")
  busy("talking to " .. acc.host .. "...")
  local r, err
  if choice == "create" then r, err = call(acc, "register") else r, err = call(acc, "list") end
  if not r then
    pui.alert("Mail", tostring(err), { "OK" })
    return false
  end
  sys.set("mail", address)
  sys.save("mail-auth", acc.auth)
  return true
end

-- write (or reply). returns true when sent
local function compose(sys, acc, to, subject, body)
  local draft = { to = to or "", subject = subject or "", body = body or "" }
  local enter = "push"
  while true do
    local choice = pui.list({
      title = "New mail", back = true, backLabel = "Cancel", action = "Send", enter = enter,
      sections = {
        { rows = {
          { id = "to", label = "To", detail = draft.to ~= "" and draft.to or "name@domain", chevron = true },
          { id = "subject", label = "Subject", detail = draft.subject, chevron = true },
        } },
        { title = "message", rows = { { id = "body", label = draft.body ~= "" and draft.body or "tap to write", dim = draft.body == "", chevron = true } } },
      },
    })
    enter = nil
    if choice == "back" then return false end
    if choice == "to" then draft.to = (pui.prompt("To", "address", draft.to, false, "name@domain") or draft.to):lower()
    elseif choice == "subject" then draft.subject = pui.prompt("Subject", "subject", draft.subject) or draft.subject
    elseif choice == "body" then draft.body = pui.prompt("Message", "message", draft.body, false, "one paragraph, it wraps by itself") or draft.body
    elseif choice == "action" then
      local user, host = draft.to:match("^([^@]+)@(.+)$")
      if not user then
        pui.alert("Mail", "who is it for? an address looks like name@domain", { "OK" })
      else
        local m = { to = draft.to, from = acc.address, subject = draft.subject:sub(1, 80), body = draft.body:sub(1, 4000), at = os.epoch("utc") }
        sys.sign(m, payload(m))
        busy("sending...")
        local request = { to = m.to, sender = m.from, subject = m.subject, body = m.body, at = m.at, key = m.key, sig = m.sig }
        local r, err = domain.call(net.MAIL, host, "send", request, 8)
        if r then
          pui.toast("Sent")
          return true
        end
        pui.alert("Not sent", tostring(err), { "OK" })
      end
    end
  end
end

local VERDICT = {
  ok = { "signed by " , colours.green }, new = { "signed (first mail from them) by ", colours.cyan },
  changed = { "SIGNED BY ANOTHER KEY than before: maybe not ", colours.red },
  forged = { "FORGED: not really from ", colours.red },
  unsigned = { "not signed: anyone could be ", colours.orange },
  unchecked = { "signed, but no crypto module here to check ", colours.orange },
}

local function read(sys, acc, id)
  busy("loading...")
  local m, err = call(acc, "read", { id = id })
  if not m then
    pui.alert("Mail", tostring(err), { "OK" })
    return
  end
  local trust = sys.trust(m.from, m.key, m.sig, payload({ from = m.from, to = m.to, subject = m.subject, body = m.body, at = m.at }), false)
  local w, h = term.native().getSize()
  local scroll, enter = 0, true
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Inbox", { style = "plain", id = "back", w = 7 })
    pui.button(buf, w - 5, 2, "Delete", { style = "plain", id = "delete", w = 6, colour = colours.red })
    local lines = {}
    lines[#lines + 1] = { pui.fit(m.subject ~= "" and m.subject or "(no subject)", w - 2), C.text }
    lines[#lines + 1] = { pui.fit("from " .. tostring(m.from), w - 2), C.dim }
    local v = VERDICT[trust] or VERDICT.unsigned
    for _, l in ipairs(pui.wrap(v[1] .. tostring(m.from), w - 2)) do lines[#lines + 1] = { l, pui.col(v[2]) } end
    lines[#lines + 1] = { "", C.text }
    for _, l in ipairs(pui.wrap(m.body or "", w - 2)) do lines[#lines + 1] = { l, C.text } end
    local room = h - 5
    scroll = math.max(0, math.min(scroll, #lines - room))
    for i = 1, room do
      local l = lines[i + scroll]
      if l then pui.put(buf, 2, 3 + i, l[1], l[2], C.bg) end
    end
    pui.button(buf, 3, h - 1, "Reply", { style = "filled", w = w - 4, id = "reply" })
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local idb = pui.hit(event, a, b, c)
    if event == "mouse_scroll" then scroll = scroll + a end
    if event == "key" and a == keys.tab then idb = "back" end
    if idb == "back" then return end
    if idb == "delete" then
      if pui.alert("Delete this mail?", nil, { "Delete", "Cancel" }) == 1 then
        call(acc, "delete", { id = id })
        return
      end
    elseif idb == "reply" then
      local subject = m.subject or ""
      if not subject:match("^Re:") then subject = "Re: " .. subject end
      compose(sys, acc, m.from, subject, "")
    end
  end
end

function M.open(sys)
  if not account(sys) and not setup(sys) then return end
  local acc = account(sys)
  local enter = "push"
  while true do
    busy("checking " .. acc.host .. "...")
    local r, err = call(acc, "list")
    local rows = {}
    local unread = 0
    if r then
      local list = r.messages or {}
      for i = #list, 1, -1 do
        local m = list[i]
        if m.unread then unread = unread + 1 end
        rows[#rows + 1] = { id = m.id, label = (m.unread and "\7 " or "") .. tostring(m.from), detail = sys.ago(m.at) }
        rows[#rows + 1] = { id = m.id, label = m.subject ~= "" and m.subject or "(no subject)", dim = not m.unread }
      end
    end
    sys.badges.mail = unread > 0 and unread or nil
    local choice = pui.list({
      title = "Inbox", subtitle = acc.address, back = true, backLabel = "Home", action = "Write", enter = enter,
      empty = r and "no mail" or ("can't reach " .. acc.host .. ": " .. tostring(err)),
      sections = { { rows = rows }, { rows = { { id = "__signout", label = "Sign out", centre = true, colour = colours.red } } } },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then compose(sys, acc)
    elseif choice == "__signout" then
      if pui.alert("Sign out?", "the mail stays on the server", { "Sign out", "Cancel" }) == 1 then
        sys.set("mail", nil)
        sys.badges.mail = nil
        return
      end
    elseif choice then read(sys, acc, choice) end
  end
end

-- for Contacts: write to someone
function M.write(sys, to)
  local acc = account(sys)
  if not acc then
    pui.alert("Mail", "set up your mailbox in Mail first", { "OK" })
    return
  end
  compose(sys, acc, to)
end

return M
