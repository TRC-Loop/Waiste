-- Calendar: a month view with events, and alarms that ring (banner + sound) even when another app
-- is open. dates are real-world dates (the server's clock), not Minecraft days
local clock = require("clock")
local pui = require("pui")

local C = pui.C
local M = {}

-- the OS calls this once a minute with "HH:MM"
function M.tick(sys, minute)
  local alarms = sys.load("alarms", {})
  local today = clock.date("%Y-%m-%d")
  local weekday = tonumber(clock.date("%w"))   -- 0 = sunday
  local changed = false
  for _, al in ipairs(alarms) do
    if al.on and al.time == minute and al.last ~= today then
      local days = al.days or "daily"
      if days == "daily" or (days == "weekdays" and weekday >= 1 and weekday <= 5) or (days == "once") then
        al.last = today
        if days == "once" then al.on = false end
        changed = true
        sys.notify("Alarm " .. al.time, al.label ~= "" and al.label or "it's time", "calendar")
      end
    end
  end
  if changed then sys.save("alarms", alarms) end
  -- events today at this minute
  for _, ev in ipairs(sys.load("events", {})) do
    if ev.date == today and ev.time == minute then sys.notify(ev.title, "now", "calendar") end
  end
end

local function daysIn(year, month)
  return tonumber(os.date("*t", os.time({ year = year, month = month + 1, day = 0, hour = 12 })).day)
end

local function weekdayOf(year, month, day)   -- 1 = monday
  local wd = os.date("*t", os.time({ year = year, month = month, day = day, hour = 12 })).wday   -- 1 = sunday
  return (wd + 5) % 7 + 1
end

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }

local function alarmsScreen(sys)
  local enter = "push"
  while true do
    local alarms = sys.load("alarms", {})
    table.sort(alarms, function(a, b) return a.time < b.time end)
    local rows = {}
    for i, al in ipairs(alarms) do
      rows[#rows + 1] = { id = i, label = al.time .. "  " .. (al.label or ""), detail = al.days or "daily", toggle = al.on == true }
    end
    local choice = pui.list({
      title = "Alarms", back = true, backLabel = "Calendar", action = "Add", enter = enter, empty = "no alarms",
      sections = { { rows = rows, footer = #rows > 0 and "tap to switch on/off" or nil },
        #rows > 0 and { rows = { { id = "edit", label = "Delete an alarm", centre = true, colour = colours.red } } } or nil },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then
      local time = pui.prompt("New alarm", "time", "07:00", false, "24 hours, like 07:30")
      local h, m = (time or ""):match("^(%d%d?):(%d%d)$")
      if h and tonumber(h) < 24 and tonumber(m) < 60 then
        local days = pui.list({ title = "Repeat", back = true, backLabel = "Cancel", enter = "push", sections = { { rows = {
          { id = "once", label = "Once" }, { id = "daily", label = "Every day" }, { id = "weekdays", label = "Weekdays" } } } } })
        if days ~= "back" then
          local label = pui.prompt("Label", "label", "", false, "shown when it rings") or ""
          alarms[#alarms + 1] = { time = ("%02d:%s"):format(tonumber(h), m), days = days, label = label:sub(1, 20), on = true }
          sys.save("alarms", alarms)
        end
      elseif time then
        pui.alert("Alarm", "a time looks like 07:30", { "OK" })
      end
    elseif choice == "edit" then
      local list = {}
      for i, al in ipairs(alarms) do list[#list + 1] = { id = i, label = al.time .. " " .. (al.label or ""), colour = colours.red } end
      local which = pui.list({ title = "Delete", back = true, backLabel = "Cancel", enter = "push", sections = { { rows = list } } })
      if type(which) == "number" then
        table.remove(alarms, which)
        sys.save("alarms", alarms)
      end
    elseif type(choice) == "number" then
      alarms[choice].on = not alarms[choice].on
      sys.save("alarms", alarms)
    end
  end
end

local function dayScreen(sys, date)
  local enter = "push"
  while true do
    local events = sys.load("events", {})
    local rows = {}
    for i, ev in ipairs(events) do
      if ev.date == date then rows[#rows + 1] = { id = i, label = ev.title, detail = ev.time or "all day" } end
    end
    local choice = pui.list({
      title = date, back = true, backLabel = "Month", action = "Add", enter = enter, empty = "nothing planned",
      sections = { { rows = rows, footer = #rows > 0 and "tap an event to delete it" or nil } },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "action" then
      local title = pui.prompt("New event", "what")
      if title and title:match("%S") then
        local time = pui.prompt("Time", "time (empty = all day)", "", false, "like 18:00")
        local h, m = (time or ""):match("^(%d%d?):(%d%d)$")
        events[#events + 1] = { date = date, title = title:sub(1, 30), time = h and ("%02d:%s"):format(tonumber(h), m) or nil }
        sys.save("events", events)
      end
    elseif type(choice) == "number" then
      if pui.alert("Delete " .. events[choice].title .. "?", nil, { "Delete", "Cancel" }) == 1 then
        table.remove(events, choice)
        sys.save("events", events)
      end
    end
  end
end

function M.open(sys)
  local w, h = term.native().getSize()
  local year, month = tonumber(clock.date("%Y")), tonumber(clock.date("%m"))
  local enter = true
  while true do
    local today = clock.date("%Y-%m-%d")
    local events = sys.load("events", {})
    local busy = {}
    for _, ev in ipairs(events) do busy[ev.date] = true end
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.bg)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf)
    pui.button(buf, 1, 2, "\171Home", { style = "plain", id = "close", w = 6 })
    pui.button(buf, w - 5, 2, "Alarms", { style = "plain", id = "alarms", w = 6 })
    pui.put(buf, 2, 3, MONTHS[month] .. " " .. year, C.text, C.bg)
    pui.button(buf, w - 6, 3, "\171", { style = "plain", id = "prev", w = 3 })
    pui.button(buf, w - 3, 3, "\187", { style = "plain", id = "next", w = 3 })
    local cw = math.max(3, math.floor((w - 2) / 7))
    local x0 = math.floor((w - cw * 7) / 2) + 1
    for i, d in ipairs({ "M", "T", "W", "T", "F", "S", "S" }) do
      pui.put(buf, x0 + (i - 1) * cw + math.floor((cw - 1) / 2), 5, d, C.dim, C.bg)
    end
    local first = weekdayOf(year, month, 1)
    local rowH = h >= 20 and 2 or 1
    for day = 1, daysIn(year, month) do
      local slot = first - 1 + day - 1
      local x = x0 + (slot % 7) * cw
      local y = 6 + math.floor(slot / 7) * rowH
      local date = ("%04d-%02d-%02d"):format(year, month, day)
      local isToday = date == today
      pui.button(buf, x, y, tostring(day), { w = cw, style = isToday and "filled" or "plain", id = "d" .. date, colour = isToday and nil or nil })
      if busy[date] and rowH > 1 then pui.put(buf, x + math.floor((cw - 1) / 2), y + 1, "\7", pui.accent(), C.bg) end
    end
    -- next alarm
    local alarms = sys.load("alarms", {})
    local on = 0
    for _, al in ipairs(alarms) do if al.on then on = on + 1 end end
    pui.centre(buf, h, on .. " alarm" .. (on == 1 and "" or "s") .. " on", C.dim, C.bg)
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if event == "key" and a == keys.tab then id = "close" end
    if event == "key" and a == keys.left then id = "prev" end
    if event == "key" and a == keys.right then id = "next" end
    if id == "close" then return
    elseif id == "alarms" then alarmsScreen(sys)
    elseif id == "prev" then month = month - 1 if month < 1 then month, year = 12, year - 1 end
    elseif id == "next" then month = month + 1 if month > 12 then month, year = 1, year + 1 end
    elseif id and id:match("^d") then dayScreen(sys, id:sub(2)) end
  end
end

return M
