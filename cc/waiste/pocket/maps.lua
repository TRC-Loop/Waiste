-- Maps: where you are (GPS), saved places with distance and direction, and friends who share
-- their location. GPS needs gps hosts in range (4 computers running `gps host`), like in plain CC.
-- sharing sends your position to everyone in range every 30s: only switch it on among friends.
local pui = require("pui")

local C = pui.C
local M = {}
local friends = {}     -- name -> { x, y, z, at, dim }

local function locate()
  if not rednet.isOpen() or not gps then return nil end
  local x, y, z = gps.locate(2)
  if not x then return nil end
  return { x = math.floor(x), y = math.floor(y), z = math.floor(z) }
end

function M.share(sys)
  local here = locate()
  if not here then return end
  local msg = { from = sys.name():sub(1, 16), x = here.x, y = here.y, z = here.z, at = os.epoch("utc") }
  sys.sign(msg, ("waiste-where\0%s\0%d\0%d\0%d\0%d"):format(msg.from, msg.x, msg.y, msg.z, msg.at))
  rednet.broadcast(msg, "waiste_where")
end

function M.receive(sys, sender, msg)
  if type(msg.x) ~= "number" or type(msg.z) ~= "number" then return end
  local from = tostring(msg.from or ("#" .. sender)):sub(1, 16)
  local trust = sys.trust(from, msg.key, msg.sig,
    ("waiste-where\0%s\0%d\0%d\0%d\0%d"):format(from, msg.x, msg.y or 0, msg.z, msg.at or 0), msg.at)
  if trust == "forged" or trust == "changed" then return end
  friends[from] = { x = msg.x, y = msg.y or 0, z = msg.z, at = os.epoch("utc") }
end

-- direction from a to b in minecraft terms (north = -z)
local function direction(dx, dz)
  if dx == 0 and dz == 0 then return "here" end
  local angle = math.deg(math.atan2(dx, -dz)) % 360
  local names = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
  return names[math.floor((angle + 22.5) / 45) % 8 + 1]
end

local function distance(a, b)
  return math.floor(math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) + 0.5)
end

-- a small map: you in the middle, places and friends as letters around you
local function mapScreen(sys, here, places)
  local w, h = term.native().getSize()
  local zoom = 8      -- blocks per cell
  local enter = true
  while true do
    local buf = pui.buffer(w, h)
    buf.setBackgroundColour(C.surface)
    buf.clear()
    pui.clearButtons()
    pui.statusBar(buf, C.bg)
    pui.fill(buf, 1, 2, w, 1, C.bg)
    pui.button(buf, 1, 2, "\171Maps", { style = "plain", id = "close", w = 6 })
    pui.centre(buf, 2, zoom .. " blocks/cell", C.dim, C.bg)
    pui.button(buf, w - 6, 2, "-", { w = 3, id = "out", style = "plain" })
    pui.button(buf, w - 2, 2, "+", { w = 3, id = "in", style = "plain" })
    local cx, cy = math.floor(w / 2), math.floor((h + 2) / 2)
    local function plot(p, ch, colour, label)
      local x = cx + math.floor((p.x - here.x) / zoom + 0.5)
      local y = cy + math.floor((p.z - here.z) / (zoom * 1.5) + 0.5)
      if x >= 1 and x <= w and y >= 3 and y <= h - 1 then
        pui.put(buf, x, y, ch, pui.col(colour), C.surface)
        if label and x + 2 <= w then pui.put(buf, x + 1, y, pui.fit(label, w - x), C.dim, C.surface) end
      end
    end
    pui.put(buf, cx, 3, "N", C.dim, C.surface)
    for _, p in ipairs(places) do plot(p, "\7", colours.red, p.name) end
    for name, f in pairs(friends) do plot(f, "\2", colours.blue, name) end
    plot(here, "\4", colours.lime)
    pui.fill(buf, 1, h, w, 1, C.bg)
    pui.centre(buf, h, ("you: %d %d %d"):format(here.x, here.y, here.z), C.dim, C.bg)
    if enter then pui.slide(buf, 1) enter = false else buf.present() end
    local event, a, b, c = os.pullEvent()
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if event == "mouse_scroll" then id = a > 0 and "out" or "in" end
    if event == "key" and a == keys.tab then id = "close" end
    if id == "close" then return
    elseif id == "in" then zoom = math.max(1, math.floor(zoom / 2))
    elseif id == "out" then zoom = math.min(512, zoom * 2) end
  end
end

function M.open(sys)
  local enter = "push"
  local here = locate()
  while true do
    local places = sys.load("places", {})
    local rows = {}
    if here then
      rows[#rows + 1] = { id = "here", label = ("%d  %d  %d"):format(here.x, here.y, here.z), detail = "you", icon = "\4", iconColour = colours.lime }
    else
      rows[#rows + 1] = { id = "here", label = "no GPS", detail = "tap to try again", dim = true }
    end
    local placeRows = {}
    for i, p in ipairs(places) do
      local detail = here and (distance(here, p) .. "m " .. direction(p.x - here.x, p.z - here.z)) or ("%d %d"):format(p.x, p.z)
      placeRows[#placeRows + 1] = { id = i, label = p.name, detail = detail, chevron = true }
    end
    local friendRows = {}
    for name, f in pairs(friends) do
      if os.epoch("utc") - f.at < 120000 then
        local detail = here and (distance(here, f) .. "m " .. direction(f.x - here.x, f.z - here.z)) or ("%d %d"):format(f.x, f.z)
        friendRows[#friendRows + 1] = { id = "f:" .. name, label = name, detail = detail, icon = "\2", iconColour = colours.blue }
      end
    end
    local choice = pui.list({
      title = "Maps", back = true, backLabel = "Home", action = "Save", enter = enter,
      sections = {
        { title = "here", rows = rows },
        { rows = { { id = "map", label = "Show map", chevron = true }, { id = "share", label = "Share my location", toggle = sys.get("share") == true } },
          footer = "sharing sends where you are to everyone in range, every 30s" },
        { title = "places", rows = placeRows },
        { title = "friends", rows = friendRows },
      },
    })
    enter = nil
    if choice == "back" then return end
    if choice == "here" then here = locate()
    elseif choice == "share" then sys.set("share", not sys.get("share") or nil)
    elseif choice == "map" then
      if here then mapScreen(sys, here, places) else pui.alert("Maps", "no GPS here: the map needs your position", { "OK" }) end
    elseif choice == "action" then
      if not here then here = locate() end
      local name = pui.prompt("Save a place", "name", "", false,
        here and ("saves %d %d %d"):format(here.x, here.y, here.z) or "no GPS: type the place as name x y z")
      if name and name:match("%S") then
        local n, x, y, z = name:match("^(.-)%s+(%-?%d+)%s+(%-?%d+)%s+(%-?%d+)$")
        local p
        if n then p = { name = n, x = tonumber(x), y = tonumber(y), z = tonumber(z) }
        elseif here then p = { name = name, x = here.x, y = here.y, z = here.z } end
        if p then
          places[#places + 1] = p
          sys.save("places", places)
        end
      end
    elseif type(choice) == "number" then
      local p = places[choice]
      local what = pui.alert(p.name, ("%d %d %d"):format(p.x, p.y, p.z), { "Close", "Delete" })
      if what == 2 then
        table.remove(places, choice)
        sys.save("places", places)
      end
    end
  end
end

return M
