-- Contacts: people with their computer id (for direct chat) and mail address. Nearby lists the
-- computers around that aren't contacts yet: tap one to add it
local pui = require("pui")

local M = {}

local function edit(sys, ct)
  local enter = "push"
  while true do
    local key = sys.keyOf(ct.name)
    local rows = {}
    if ct.id then rows[#rows + 1] = { id = "message", label = "Message", icon = "@", iconColour = colours.green, chevron = true } end
    if ct.mail then rows[#rows + 1] = { id = "mail", label = "Mail", icon = "\\/", iconColour = colours.blue, chevron = true } end
    local choice = pui.list({
      title = ct.name, back = true, backLabel = "Contacts", enter = enter,
      sections = {
        { rows = rows },
        { title = "details", rows = {
          { id = "name", label = "Name", detail = ct.name, chevron = true },
          { id = "id", label = "Computer", detail = ct.id and ("#" .. ct.id) or "add", chevron = true },
          { id = "mailaddr", label = "Mail", detail = ct.mail or "add", chevron = true },
        } },
        { title = "key", rows = { { id = "key", label = key and (sys.fingerprint(key) or "remembered") or "none yet", dim = true } },
          footer = "the key that signed their first message. a message with their name and another key shows up in red." },
        { rows = { { id = "delete", label = "Delete contact", centre = true, colour = colours.red } } },
      },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "message" then sys.module("chat").direct(sys, ct.name, ct.id)
    elseif choice == "mail" then sys.module("mail").write(sys, ct.mail)
    elseif choice == "name" then
      local name = pui.prompt("Name", "name", ct.name)
      if name and name:match("%S") then ct.name = name:sub(1, 16) sys.saveContacts() end
    elseif choice == "id" then
      local value = pui.prompt("Computer", "computer id", ct.id and tostring(ct.id) or "", false, "the number of their pocket (Settings > About on a Waiste pocket)")
      if value then ct.id = tonumber((value:gsub("#", ""))) sys.saveContacts() end
    elseif choice == "mailaddr" then
      local value = pui.prompt("Mail", "address", ct.mail or "", false, "name@domain")
      if value then ct.mail = value ~= "" and value:lower() or nil sys.saveContacts() end
    elseif choice == "delete" then
      if pui.alert("Delete " .. ct.name .. "?", nil, { "Delete", "Cancel" }) == 1 then
        local list = sys.contacts()
        for i = #list, 1, -1 do if list[i] == ct then table.remove(list, i) end end
        sys.saveContacts()
        return
      end
    end
  end
end

function M.open(sys)
  local enter = "push"
  while true do
    local list = sys.contacts()
    local known, rows, near = {}, {}, {}
    for i, ct in ipairs(list) do
      known[ct.id or -1] = true
      rows[#rows + 1] = { id = "c" .. i, label = ct.name, detail = ct.mail or (ct.id and ("#" .. ct.id)) or "", chevron = true }
    end
    for _, entry in ipairs(sys.onlineList()) do
      local p = entry.packet
      if not known[entry.id] and entry.id ~= sys.myId then
        near[#near + 1] = { id = "n" .. entry.id, label = tostring(p.user or p.label or ("#" .. entry.id)),
          detail = (p.code or "") .. " #" .. entry.id, icon = "+", iconColour = colours.green }
      end
    end
    local choice = pui.list({
      title = "Contacts", back = true, backLabel = "Home", action = "Add", search = true, enter = enter,
      empty = "no contacts yet",
      sections = { { rows = rows }, { title = "nearby", rows = near, footer = #near > 0 and "tap to add" or nil } },
      onEvent = function(event) if event == "pocket_tick" then return "refresh" end end,
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then
      local name = pui.prompt("New contact", "name")
      if name and name:match("%S") then
        local ct = { name = name:sub(1, 16) }
        list[#list + 1] = ct
        sys.saveContacts()
        edit(sys, ct)
      end
    elseif type(choice) == "string" and choice:match("^c%d+$") then
      edit(sys, list[tonumber(choice:sub(2))])
    elseif type(choice) == "string" and choice:match("^n%d+$") then
      local id = tonumber(choice:sub(2))
      local p = (sys.online[id] or {}).packet or {}
      list[#list + 1] = { name = tostring(p.user or p.label or ("#" .. id)):sub(1, 16), id = id }
      sys.saveContacts()
      pui.toast("Added")
    end
  end
end

return M
