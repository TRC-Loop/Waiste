-- status board on an advanced monitor: every waiste computer, db load chart, events, clock
-- listens to the status broadcasts the waiste runtime sends from every computer with a modem
local config = require("config")
local clock = require("clock")
local net = require("net")
local pixel = require("pixel")
local update = require("update")

local THEME = {
  bg     = { colour = colours.black,     hex = 0x0D1117 },
  panel  = { colour = colours.grey,      hex = 0x161B22 },
  line   = { colour = colours.brown,     hex = 0x21262D },
  text   = { colour = colours.white,     hex = 0xEDEFF2 },
  dim    = { colour = colours.lightGrey, hex = 0x6E7681 },
  accent = { colour = colours.lime,      hex = 0x8BC34A },
  danger = { colour = colours.red,       hex = 0xF85149 },
  warn   = { colour = colours.orange,    hex = 0xD29922 },
}

local CONFIG = {
  refresh = 1,
  sampleSeconds = 60,
  samples = 60,
  events = 40,
  manifestEvery = 300,
  offlineAfter = 3,       -- status intervals without a broadcast
  bullet = "\7",
  lineBottom = "\143",
}

local monitor, monitorName = require("monitor").get("waiste.status.monitor", "the status board")
if waiste then waiste.info.monitor = monitorName end
local ink = {}
local services = {}
local events = {}
local load = {}           -- db requests per minute, oldest first
local latest              -- newest manifest version on github
local started = clock.nowMs()
local W, H

-- data

local function addEvent(text, kind)
  table.insert(events, 1, { t = clock.date("%H:%M"), text = text, kind = kind })
  while #events > CONFIG.events do table.remove(events) end
end

local function nameOf(p)
  return p.label or p.title or ("#" .. p.id)
end

local function offlineAfterMs()
  return config.get("waiste.statusInterval") * CONFIG.offlineAfter * 1000
end

local function receive(p)
  if type(p) ~= "table" or type(p.id) ~= "number" then return end
  local now = clock.nowMs()
  local known = services[p.id]
  if not known then
    addEvent(nameOf(p) .. " online", "ok")
    if p.state == "error" then addEvent(nameOf(p) .. " crashed: " .. tostring(p.error), "err") end
  else
    if known.offline then addEvent(nameOf(p) .. " back online", "ok") end
    if p.state == "error" and known.packet.state ~= "error" then addEvent(nameOf(p) .. " crashed: " .. tostring(p.error), "err") end
    if p.version and known.packet.version and p.version ~= known.packet.version then addEvent(nameOf(p) .. " updated to " .. p.version, "ok") end
    if p.updateError and not known.packet.updateError then addEvent(nameOf(p) .. " update failed", "warn") end
  end
  services[p.id] = { packet = p, seen = now, offline = false }
end

local function markOffline()
  local now = clock.nowMs()
  for _, s in pairs(services) do
    if not s.offline and now - s.seen > offlineAfterMs() then
      s.offline = true
      addEvent(nameOf(s.packet) .. " offline", "err")
    end
  end
end

local function selfPacket()
  local manifest = update.localManifest()
  return {
    id = os.getComputerID(), label = os.getComputerLabel(), code = config.get("waiste.role") or "STATS",
    title = "Status board", version = manifest and manifest.version, uptime = (clock.nowMs() - started) / 1000,
    state = "ok", summary = ("watching %d computers"):format((function() local n = 0 for _ in pairs(services) do n = n + 1 end return n end)()),
  }
end

local function dbLoad()
  local total, any = 0, false
  for _, s in pairs(services) do
    if not s.offline and s.packet.code == "DBSRV" and type(s.packet.info) == "table" then
      total = total + (tonumber(s.packet.info.perMinute) or 0)
      any = true
    end
  end
  return any and total or nil
end

local function sortedServices()
  local list = { { packet = selfPacket(), seen = clock.nowMs(), offline = false } }
  for _, s in pairs(services) do list[#list + 1] = s end
  table.sort(list, function(a, b)
    if a.packet.code ~= b.packet.code then return tostring(a.packet.code) < tostring(b.packet.code) end
    return a.packet.id < b.packet.id
  end)
  return list
end

-- frame: a character buffer that only sends changed rows to the monitor

local frame = { rows = {}, cache = {} }

local function frameReset()
  for y = 1, H do
    frame.rows[y] = { text = {}, fg = {}, bg = {} }
    local r = frame.rows[y]
    for x = 1, W do r.text[x], r.fg[x], r.bg[x] = " ", ink.text, ink.bg end
  end
end

local function put(x, y, text, fg, bg)
  local r = frame.rows[y]
  if not r then return end
  text = tostring(text)
  for i = 1, #text do
    local xx = x + i - 1
    if xx >= 1 and xx <= W then
      r.text[xx] = text:sub(i, i)
      if fg then r.fg[xx] = fg end
      if bg then r.bg[xx] = bg end
    end
  end
end

local function fillRect(x, y, w, h, bg)
  for yy = y, y + h - 1 do put(x, yy, string.rep(" ", w), ink.text, bg) end
end

local function putRaw(x, y, t, f, b)
  local r = frame.rows[y]
  if not r then return end
  for i = 1, #t do
    local xx = x + i - 1
    if xx >= 1 and xx <= W then r.text[xx], r.fg[xx], r.bg[xx] = t:sub(i, i), f:sub(i, i), b:sub(i, i) end
  end
end

local function putCanvas(c, x, y)
  for cy = 0, c.h / 3 - 1 do
    local t, f, b = pixel.encodeRow(c, cy)
    putRaw(x, y + cy, t, f, b)
  end
end

local function flush()
  for y = 1, H do
    local r = frame.rows[y]
    local t, f, b = table.concat(r.text), table.concat(r.fg), table.concat(r.bg)
    local key = t .. f .. b
    if frame.cache[y] ~= key then
      frame.cache[y] = key
      monitor.setCursorPos(1, y)
      monitor.blit(t, f, b)
    end
  end
end

local function fit(text, width)
  text = tostring(text or "")
  if width <= 0 then return "" end
  if #text > width then return text:sub(1, math.max(0, width - 1)) .. "~" end
  return text .. string.rep(" ", width - #text)
end

-- sections

local function drawHeader(rows, scale)
  local c = pixel.canvas(W * 2, rows * 3)
  pixel.clear(c, ink.panel)
  local fontH = pixel.FONT_HEIGHT * scale
  local y = math.floor((c.h - fontH) / 2)
  local pad = 4 * scale
  local time = clock.date("%H:%M:%S")
  local timeW = pixel.textWidth(time, scale, 1)
  local room = c.w - timeW - pad * 3
  local x = pad
  if pixel.textWidth("WAISTE INDUSTRIES", scale, 1) <= room then
    x = pixel.text(c, "WAISTE ", x, y, scale, 1, ink.text)
    pixel.text(c, "INDUSTRIES", x, y, scale, 1, ink.accent)
  elseif pixel.textWidth("WAISTE", scale, 1) <= room then
    pixel.text(c, "WAISTE", x, y, scale, 1, ink.text)
  end
  pixel.text(c, time, c.w - pad - timeW, y, scale, 1, ink.text)
  putCanvas(c, 1, 1)
  putRaw(1, rows + 1, string.rep(CONFIG.lineBottom, W), string.rep(ink.panel, W), string.rep(ink.accent, W))
end

local function sectionTitle(x, y, w, title, right)
  put(x, y, fit(title, w), ink.accent, ink.bg)
  if right then put(x + w - #right, y, right, ink.dim, ink.bg) end
end

local function stateOf(s)
  local p = s.packet
  if s.offline then return ink.dim, "offline for " .. clock.duration((clock.nowMs() - s.seen) / 1000) end
  if p.state == "error" then return ink.danger, "error: " .. tostring(p.error) end
  if p.updateError then return ink.warn, "update failed: " .. tostring(p.updateError) end
  if p.updateReady then return ink.warn, "update ready, restart to install" end
  if latest and p.version and p.version ~= latest then return ink.warn, (p.summary or p.state or "") .. " (outdated)" end
  return ink.accent, p.summary or p.state or ""
end

local function drawServices(x, y, w, h, list)
  local online = 0
  for _, s in ipairs(list) do if not s.offline then online = online + 1 end end
  sectionTitle(x, y, w, "SERVICES", ("%d/%d online"):format(online, #list))
  local wide = w >= 60
  local cols = { { "", 2 }, { "NAME", 0 }, { "CODE", 6 }, { "ID", 5 } }
  if wide then
    cols[#cols + 1] = { "UPTIME", 8 }
    cols[#cols + 1] = { "VERSION", 9 }
  end
  cols[#cols + 1] = { "STATUS", 0 }
  local fixed = 0
  for _, col in ipairs(cols) do fixed = fixed + col[2] end
  local flex = math.max(0, w - fixed)
  local nameW = math.max(8, math.floor(flex * 0.4))
  cols[2][2] = nameW
  cols[#cols][2] = math.max(0, w - fixed - nameW)

  local cx = x
  for _, col in ipairs(cols) do
    put(cx, y + 1, fit(col[1], col[2]), ink.dim, ink.bg)
    cx = cx + col[2]
  end
  for i, s in ipairs(list) do
    local row = y + 1 + i
    if i > h - 2 then
      put(x, y + h - 1, fit(("+ %d more"):format(#list - i + 1), w), ink.dim, ink.bg)
      break
    end
    local p = s.packet
    local colour, status = stateOf(s)
    local bg = i % 2 == 0 and ink.panel or ink.bg
    local values = { CONFIG.bullet, nameOf(p), p.code or "?", "#" .. p.id }
    if wide then
      values[#values + 1] = s.offline and "-" or clock.duration(p.uptime or 0)
      values[#values + 1] = p.version and p.version:sub(1, 8) or "-"
    end
    values[#values + 1] = status
    cx = x
    for c, col in ipairs(cols) do
      local fg = ink.text
      if c == 1 then fg = colour elseif c == #cols then fg = colour == ink.accent and ink.text or colour
      elseif s.offline then fg = ink.dim end
      put(cx, row, fit(values[c], col[2]), fg, bg)
      cx = cx + col[2]
    end
  end
end

-- general numbers in big digits
local function dbTotals()
  local t = { rows = 0, tables = 0, free = nil, perMinute = 0, any = false }
  for _, s in pairs(services) do
    local info = s.packet.info
    if not s.offline and s.packet.code == "DBSRV" and type(info) == "table" then
      t.any = true
      t.rows = t.rows + (tonumber(info.rows) or 0)
      t.tables = t.tables + (tonumber(info.tables) or 0)
      t.perMinute = t.perMinute + (tonumber(info.perMinute) or 0)
      t.free = (t.free or 0) + (tonumber(info.free) or 0)
    end
  end
  return t
end

local function drawTiles(y, list, scale)
  local online, errors = 0, 0
  for _, s in ipairs(list) do
    if not s.offline then online = online + 1 end
    if not s.offline and s.packet.state == "error" then errors = errors + 1 end
  end
  local db = dbTotals()
  local dash = "-"
  local tiles = {
    { "ONLINE", ("%d/%d"):format(online, #list), online == #list and ink.accent or ink.warn },
    { "DB ROWS", db.any and tostring(db.rows) or dash, ink.text },
    { "REQUESTS/MIN", db.any and tostring(db.perMinute) or dash, ink.text },
    { "TABLES", db.any and tostring(db.tables) or dash, ink.text },
    { "DB FREE", db.free and (math.floor(db.free / 1024) .. "K") or dash, ink.text },
    { "ERRORS", tostring(errors), errors > 0 and ink.danger or ink.accent },
  }
  local valueRows = scale == 2 and 5 or 3
  local h = valueRows + 2
  local gap = 2
  local count = #tiles
  while count > 1 and (W - 2 - (count - 1) * gap) / count < 14 do count = count - 1 end
  local tileW = math.floor((W - 2 - (count - 1) * gap) / count)
  for i = 1, count do
    local tile = tiles[i]
    local x = 2 + (i - 1) * (tileW + gap)
    fillRect(x, y, tileW, h, ink.panel)
    put(x + 1, y, tile[1], ink.dim, ink.panel)
    local c = pixel.canvas(tileW * 2, valueRows * 3)
    pixel.clear(c, ink.panel)
    local s = scale
    while s > 1 and pixel.textWidth(tile[2], s, 1) > c.w - 4 do s = s - 1 end
    pixel.text(c, tile[2], 2, math.floor((c.h - pixel.FONT_HEIGHT * s) / 2), s, 1, tile[3])
    putCanvas(c, x, y + 1)
  end
  return h
end

local function drawChart(x, y, w, h)
  local now = load[#load]
  local max = 0
  for _, v in ipairs(load) do if v > max then max = v end end
  local right = "no data yet, one bar per minute"
  if now then right = ("now %d  max %d"):format(now, max) end
  sectionTitle(x, y, w, "DB REQUESTS / MIN", right)
  max = math.max(max, 1)
  local rows = h - 1
  if rows < 1 then return end
  local c = pixel.canvas(w * 2, rows * 3)
  pixel.clear(c, ink.bg)
  local barW = math.max(1, math.floor(c.w / CONFIG.samples))
  local count = math.min(#load, math.floor(c.w / barW))
  for i = 1, count do
    local value = load[#load - count + i]
    local barH = math.floor(value / max * (c.h - 1) + 0.5)
    local bx = c.w - (count - i + 1) * barW
    pixel.rect(c, bx, c.h - 1 - barH, math.max(1, barW - (barW > 2 and 1 or 0)), barH, ink.accent)
  end
  pixel.rect(c, 0, c.h - 1, c.w, 1, ink.line)
  putCanvas(c, x, y + 1)
  if h >= 4 then
    local span = math.min(CONFIG.samples, math.floor(c.w / barW)) .. "m ago"
    put(x, y + h, span, ink.dim, ink.bg)
    put(x + w - 3, y + h, "now", ink.dim, ink.bg)
  end
end

local function drawEvents(x, y, w, h)
  sectionTitle(x, y, w, "EVENTS")
  local colours_ = { ok = ink.text, err = ink.danger, warn = ink.warn }
  for i = 1, h - 1 do
    local e = events[i]
    if not e then
      if i == 1 then put(x, y + 1, fit("nothing yet", w), ink.dim, ink.bg) end
      break
    end
    put(x, y + i, e.t .. " ", ink.dim, ink.bg)
    put(x + #e.t + 1, y + i, fit(e.text, w - #e.t - 1), colours_[e.kind] or ink.text, ink.bg)
  end
end

local function drawFooter(list)
  fillRect(1, H, W, 1, ink.panel)
  local online = 0
  for _, s in ipairs(list) do if not s.offline then online = online + 1 end end
  local left = clock.date("%A %d.%m.%Y")
  local mid = ("%d/%d online"):format(online, #list)
  local right = latest and ("latest " .. latest:sub(1, 8)) or "github unreachable"
  put(2, H, left, ink.text, ink.panel)
  put(math.floor((W - #mid) / 2) + 1, H, mid, online == #list and ink.accent or ink.warn, ink.panel)
  put(W - #right, H, right, ink.dim, ink.panel)
end

local function render()
  frameReset()
  local scale = W >= 120 and 2 or 1
  local headerRows = scale == 2 and 6 or 4
  drawHeader(headerRows, scale)
  local list = sortedServices()
  local top = headerRows + 3
  if H >= 30 then top = top + drawTiles(top, list, scale) + 1 end
  local bottom = H - 2
  local bodyH = bottom - top + 1
  if W >= 100 then
    local leftW = math.floor(W * 0.58)
    local rightX, rightW = leftW + 7, W - leftW - 8
    drawServices(3, top, leftW, bodyH, list)
    local chartH = math.max(4, math.floor(bodyH * 0.5))
    drawChart(rightX, top, rightW, chartH - 1)
    drawEvents(rightX, top + chartH + 1, rightW, bodyH - chartH - 1)
  else
    local servicesH = math.max(4, math.floor(bodyH * 0.5))
    local chartH = math.max(3, math.floor((bodyH - servicesH) * 0.5))
    drawServices(2, top, W - 2, servicesH, list)
    drawChart(2, top + servicesH + 1, W - 2, chartH - 1)
    drawEvents(2, top + servicesH + chartH + 1, W - 2, bodyH - servicesH - chartH - 1)
  end
  drawFooter(list)
  flush()
end

-- loops

local function listen()
  while true do
    local _, p = rednet.receive(net.STATUS)
    receive(p)
  end
end

local function sampler()
  while true do
    sleep(CONFIG.sampleSeconds)
    local value = dbLoad()
    if value then
      load[#load + 1] = value
      while #load > CONFIG.samples do table.remove(load, 1) end
    end
  end
end

local function manifestLoop()
  while true do
    local manifest = update.fetchManifest()
    if manifest then latest = manifest.version end
    sleep(CONFIG.manifestEvery)
  end
end

local function drawLoop()
  while true do
    markOffline()
    render()
    if waiste then waiste.info.summary = selfPacket().summary end
    sleep(CONFIG.refresh)
  end
end

local function resize()
  monitor.setTextScale(config.get("waiste.status.scale"))
  W, H = monitor.getSize()
  frame.cache = {}
end

local function resizeLoop()
  while true do
    os.pullEvent("monitor_resize")
    resize()
  end
end

if not rednet.isOpen() then error("no modem attached", 0) end
for name, entry in pairs(THEME) do
  monitor.setPaletteColour(entry.colour, entry.hex)
  ink[name] = colours.toBlit(entry.colour)
end
resize()
monitor.setBackgroundColour(THEME.bg.colour)
monitor.clear()
addEvent("status board started", "ok")
if waiste then waiste.log(("status board on a %dx%d monitor"):format(W, H)) end
parallel.waitForAny(listen, sampler, manifestLoop, drawLoop, resizeLoop)
