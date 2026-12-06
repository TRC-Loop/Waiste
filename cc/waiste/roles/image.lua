-- picture frame: shows a picture from the repo's images/ folder on a monitor
-- the computer's own screen lists the pictures, click one to show it
local config = require("config")
local hash = require("hash")
local picker = require("picker")
local pixel = require("pixel")
local update = require("update")

local REFRESH = 300   -- seconds between checks for a changed picture
local YIELD_ROWS = 20

local monitor, monitorName = require("monitor").get("waiste.image.monitor", "the picture frame")
if waiste then waiste.info.monitor = monitorName end

-- pictures

-- pictures come from the commit in the manifest, like the program files
local manifest

local function fetch(path)
  manifest = update.fetchManifest() or manifest or update.localManifest()
  return update.fetchFile(manifest, path)
end

local function loadIndex()
  local body, err = fetch("images/index.json")
  if not body then return nil, err end
  local index = textutils.unserializeJSON(body)
  if type(index) ~= "table" then return nil, "picture list is broken" end
  return index
end

-- always downloaded fresh, nothing is stored on the computer
local function loadPicture(entry)
  local body, err = update.fetchFile(manifest, "images/" .. entry.file)
  if not body then return nil, err end
  if hash.of(body) ~= entry.hash then return nil, "github sent an old copy, try again in a few minutes" end
  return body
end

-- WIMG 2: run length encoded rows, letters g..v are palette indexes 0..15 (see tools/images.py)
local LETTERS = "ghijklmnopqrstuv"
local HEX = "0123456789abcdef"
local LETTER_HEX = {}
for i = 1, 16 do LETTER_HEX[LETTERS:sub(i, i)] = HEX:sub(i, i) end

local function decodeRow(line)
  local parts = {}
  for letter, count in line:gmatch("([g-v])(%d*)") do
    parts[#parts + 1] = LETTER_HEX[letter]:rep(tonumber(count) or 1)
  end
  return table.concat(parts)
end

local function parse(text)
  local lines = {}
  for line in text:gmatch("[^\n]+") do lines[#lines + 1] = line end
  if lines[1] ~= "WIMG 2" then return nil, "not a picture file (or an old one, update waiste)" end
  local w, h = (lines[2] or ""):match("^(%d+) (%d+)$")
  w, h = tonumber(w), tonumber(h)
  local palette = {}
  for hex in (lines[3] or ""):gmatch("%x%x%x%x%x%x") do palette[#palette + 1] = tonumber(hex, 16) end
  local exact, bg = (lines[4] or ""):match("^([01]) (%x)$")
  if not w or #palette ~= 16 or not exact or #lines < h + 4 then return nil, "picture file is broken" end
  local rows = {}
  for y = 1, h do
    rows[y] = decodeRow(lines[y + 4])
    if #rows[y] ~= w then return nil, "picture file is broken (row " .. y .. ")" end
    if y % 50 == 0 then sleep(0) end
  end
  return { w = w, h = h, palette = palette, rows = rows, exact = exact == "1", background = bg }
end

-- drawing

local BACKGROUND_WEIGHT = 0.5   -- same as tools/images.py: thin lines win over the background

local function distance(a, b)
  local dr = math.floor(a / 65536) - math.floor(b / 65536)
  local dg = math.floor(a / 256) % 256 - math.floor(b / 256) % 256
  local db = a % 256 - b % 256
  return dr * dr + dg * dg + db * db
end

-- each 2x3 block can only show 2 colours: keep the 2 that cover most, map the rest to the nearer
local function fixBlocks(c, pic)
  local near = {}
  for i = 1, 16 do
    near[HEX:sub(i, i)] = {}
    for j = 1, 16 do near[HEX:sub(i, i)][HEX:sub(j, j)] = distance(pic.palette[i], pic.palette[j]) end
  end
  local px, w = c.px, c.w
  for by = 0, c.h - 3, 3 do
    for bx = 0, w - 2, 2 do
      local base = by * w + bx + 1
      local idx = { base, base + 1, base + w, base + w + 1, base + 2 * w, base + 2 * w + 1 }
      local counts, order = {}, {}
      for k = 1, 6 do
        local p = px[idx[k]]
        if not counts[p] then counts[p] = 0 order[#order + 1] = p end
        counts[p] = counts[p] + (p == pic.background and BACKGROUND_WEIGHT or 1)
      end
      if #order > 2 then
        table.sort(order, function(a, b) return counts[a] > counts[b] end)
        local a, b = order[1], order[2]
        for k = 1, 6 do
          local p = px[idx[k]]
          if p ~= a and p ~= b then px[idx[k]] = near[p][a] <= near[p][b] and a or b end
        end
      end
    end
    if (by / 3) % YIELD_ROWS == 0 then sleep(0) end
  end
end

local function nearestColour(pic, r, g, b)
  local best, bestD = 1, math.huge
  for i = 1, 16 do
    local v = pic.palette[i]
    local dr, dg, db = math.floor(v / 65536) - r, math.floor(v / 256) % 256 - g, v % 256 - b
    local d = dr * dr + dg * dg + db * db
    if d < bestD then best, bestD = i, d end
  end
  return HEX:sub(best, best)
end

-- scales the master once, straight to the screen's pixel size, keeping the aspect ratio.
-- logos: each pixel gets the colour covering most of it (the background counts half),
-- so no blurry in-between colours. photos: the covered pixels are averaged.
local function draw(target, pic)
  for i = 1, 16 do target.setPaletteColour(2 ^ (i - 1), pic.palette[i]) end
  local w, h = target.getSize()
  local c = pixel.canvas(w * 2, h * 3)
  pixel.clear(c, pic.background)
  local scale = math.min(c.w / pic.w, c.h / pic.h)
  local dw, dh = math.max(1, math.floor(pic.w * scale)), math.max(1, math.floor(pic.h * scale))
  local ox, oy = math.floor((c.w - dw) / 2), math.floor((c.h - dh) / 2)
  local rgb, weight = {}, {}
  for i = 1, 16 do
    local v, k = pic.palette[i], HEX:sub(i, i)
    rgb[k] = { math.floor(v / 65536), math.floor(v / 256) % 256, v % 256 }
    weight[k] = k == pic.background and BACKGROUND_WEIGHT or 1
  end
  -- source column range of every target column
  local xs = {}
  for x = 0, dw - 1 do
    local x0 = math.floor(x * pic.w / dw)
    xs[x] = { x0 + 1, math.max(x0 + 1, math.floor((x + 1) * pic.w / dw)) }
  end
  for y = 0, dh - 1 do
    local y0 = math.floor(y * pic.h / dh)
    local y1 = math.max(y0 + 1, math.floor((y + 1) * pic.h / dh))
    local line = (oy + y) * c.w + ox + 1
    for x = 0, dw - 1 do
      local x0, x1 = xs[x][1], xs[x][2]
      if x0 == x1 and y1 - y0 == 1 then
        c.px[line + x] = pic.rows[y0 + 1]:sub(x0, x0)
      elseif pic.exact then
        local votes, best, bestV = {}, pic.background, -1
        for sy = y0 + 1, y1 do
          local row = pic.rows[sy]
          for sx = x0, x1 do
            local k = row:sub(sx, sx)
            local v = (votes[k] or 0) + weight[k]
            votes[k] = v
            if v > bestV then best, bestV = k, v end
          end
        end
        c.px[line + x] = best
      else
        local r, g, b, n = 0, 0, 0, 0
        for sy = y0 + 1, y1 do
          local row = pic.rows[sy]
          for sx = x0, x1 do
            local col = rgb[row:sub(sx, sx)]
            r, g, b, n = r + col[1], g + col[2], b + col[3], n + 1
          end
        end
        c.px[line + x] = nearestColour(pic, r / n, g / n, b / n)
      end
    end
    if y % YIELD_ROWS == 0 then sleep(0) end
  end
  fixBlocks(c, pic)
  pixel.present(target, c, 1, {})
end

local function showOnMonitor(entry, pic)
  monitor.setTextScale(config.get("waiste.image.scale"))
  draw(monitor, pic)
  config.set("waiste.image.name", entry.name)
  if waiste then waiste.info.summary = "showing " .. entry.name end
end

-- shows the picture on this computer until a key or click
local function preview(pic)
  draw(term, pic)
  local w, h = term.getSize()
  term.setCursorPos(1, h)
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.write(("press any key"):sub(1, w))
  repeat local event = os.pullEvent() until event == "key" or event == "mouse_click"
  for i = 0, 15 do term.setPaletteColour(2 ^ i, term.nativePaletteColour(2 ^ i)) end
end

local function status(text, colour)
  local _, h = term.getSize()
  term.setCursorPos(1, h)
  term.setBackgroundColour(colours.black)
  term.setTextColour(colour or colours.white)
  term.clearLine()
  term.write(text)
end

local function byName(index, name)
  for _, entry in ipairs(index) do
    if entry.name == name then return entry end
  end
end

local function open(entry)
  status("loading " .. entry.name .. "...")
  local text, err = loadPicture(entry)
  local pic
  if text then pic, err = parse(text) end
  if not pic then
    status(err, colours.red)
    sleep(3)
    return nil
  end
  return pic
end

-- start

local index, err = loadIndex()
local current = config.get("waiste.image.name")
local shownHash

local function showCurrent()
  local entry = index and current and byName(index, current)
  if not entry then return end
  local pic = open(entry)
  if pic then
    showOnMonitor(entry, pic)
    shownHash = entry.hash
  end
end

-- picks up a changed picture or a new list without anyone touching the computer
local function refreshLoop()
  while true do
    sleep(REFRESH)
    local fresh = loadIndex()
    if fresh then
      index = fresh
      local entry = current and byName(index, current)
      if entry and entry.hash ~= shownHash then
        local text = loadPicture(entry)
        local pic = text and parse(text)
        if pic then
          showOnMonitor(entry, pic)
          shownHash = entry.hash
        end
      end
    end
  end
end

-- "showImage" from TRMNL
local function remote()
  if not rednet.isOpen() then os.pullEvent("waiste_never") end
  while true do
    local _, msg = rednet.receive(require("net").CONTROL)
    if type(msg) == "table" and msg.cmd == "showImage" and msg.target == os.getComputerID() and type(msg.name) == "string" then
      local fresh = loadIndex()
      if fresh then index = fresh end
      local entry = index and byName(index, msg.name)
      local text = entry and loadPicture(entry)
      local pic = text and parse(text)
      if pic then
        showOnMonitor(entry, pic)
        current, shownHash = entry.name, entry.hash
        os.queueEvent("image_changed")
      end
    end
  end
end

local function menu()
  while true do
    local items = {}
    for _, entry in ipairs(index or {}) do
      items[#items + 1] = {
        label = entry.name,
        detail = (entry.name == current and "showing  " or "") .. entry.width .. "x" .. entry.height,
        colour = entry.name == current and colours.lime or nil,
        value = entry,
      }
    end
    items[#items + 1] = { label = "(reload list)", detail = "after uploading to images/", value = "reload" }
    local choice = picker.choose({
      title = "Pictures for " .. monitorName,
      subtitle = index and (#index .. " pictures, upload more to images/ in the repo") or ("no list: " .. tostring(err)),
      items = items,
      empty = "no pictures yet",
    })
    if choice == "reload" then
      index, err = loadIndex()
    else
      local options = { { label = "Show on " .. monitorName, value = "monitor" } }
      if term.isColour() then options[#options + 1] = { label = "Preview on this computer", value = "here" } end
      options[#options + 1] = { label = "Back", value = "back" }
      local where = picker.choose({ title = choice.name, items = options })
      if where ~= "back" then
        local pic = open(choice)
        if pic and where == "monitor" then
          showOnMonitor(choice, pic)
          current, shownHash = choice.name, choice.hash
        elseif pic then
          preview(pic)
        end
      end
    end
  end
end

showCurrent()
parallel.waitForAny(menu, refreshLoop, remote)
