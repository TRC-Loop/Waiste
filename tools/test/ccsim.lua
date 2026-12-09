-- just enough of the CC: Tweaked apis to run the waiste programs headless
-- python (ccsim.py) provides the `py` table: files, timers, rednet, http and events
local py = ...

-- colours and keys

colours = {
  white = 1, orange = 2, magenta = 4, lightBlue = 8, yellow = 16, lime = 32, pink = 64, grey = 128,
  lightGrey = 256, cyan = 512, purple = 1024, blue = 2048, brown = 4096, green = 8192, red = 16384, black = 32768,
}
function colours.toBlit(c)
  local i = 0
  while c > 1 do c = c / 2 i = i + 1 end
  return ("0123456789abcdef"):sub(i + 1, i + 1)
end
colors = colours

local NATIVE = { 0xF0F0F0, 0xF2B233, 0xE57FD8, 0x99B2F2, 0xDEDE6C, 0x7FCC19, 0xF2B2CC, 0x4C4C4C,
  0x999999, 0x4C99B2, 0xB266E5, 0x3366CC, 0x7F664C, 0x57A64E, 0xCC4C4C, 0x111111 }

keys = {
  enter = 28, backspace = 14, tab = 15, space = 57, numPadEnter = 156, home = 199, ["end"] = 207, up = 200, down = 208, left = 203, right = 205, pageUp = 201, pageDown = 209,
  a = 30, b = 48, c = 46, d = 32, e = 18, f = 33, g = 34, h = 35, i = 23, j = 36, k = 37, l = 38, m = 50,
  n = 49, o = 24, p = 25, q = 16, r = 19, s = 31, t = 20, u = 22, v = 47, w = 17, x = 45, y = 21, z = 44,
}
function keys.getName(code)
  for name, value in pairs(keys) do
    if value == code and type(value) == "number" then return name end
  end
end

-- screens: the terminal and monitors share this framebuffer

local function newScreen(w, h, isMonitor)
  local s = { w = w, h = h, x = 1, y = 1, fg = "0", bg = "f", rows = {}, palette = {}, scale = 1 }
  for i = 1, 16 do s.palette[i] = NATIVE[i] end
  local function blank()
    return { text = (" "):rep(s.w), fg = ("0"):rep(s.w), bg = s.bg:rep(s.w) }
  end
  for y = 1, h do s.rows[y] = blank() end
  local t = {}
  local function put(text, fg, bg)
    local row = s.rows[s.y]
    if not row then s.x = s.x + #text return end
    for i = 1, #text do
      local x = s.x + i - 1
      if x >= 1 and x <= s.w then
        row.text = row.text:sub(1, x - 1) .. text:sub(i, i) .. row.text:sub(x + 1)
        row.fg = row.fg:sub(1, x - 1) .. fg:sub(i, i) .. row.fg:sub(x + 1)
        row.bg = row.bg:sub(1, x - 1) .. bg:sub(i, i) .. row.bg:sub(x + 1)
      end
    end
    s.x = s.x + #text
  end
  function t.write(text)
    text = tostring(text)
    put(text, s.fg:rep(#text), s.bg:rep(#text))
  end
  function t.blit(text, fg, bg)
    assert(#text == #fg and #fg == #bg, "blit arguments must be the same length")
    put(text, fg, bg)
  end
  function t.clear() for y = 1, s.h do s.rows[y] = blank() end end
  function t.clearLine() if s.rows[s.y] then s.rows[s.y] = blank() end end
  function t.setCursorPos(x, y) s.x, s.y = math.floor(x), math.floor(y) end
  function t.getCursorPos() return s.x, s.y end
  function t.getSize() return s.w, s.h end
  function t.scroll(n)
    for _ = 1, n do
      table.remove(s.rows, 1)
      s.rows[s.h] = blank()
    end
  end
  function t.setTextColour(c) s.fg = colours.toBlit(c) end
  function t.setBackgroundColour(c) s.bg = colours.toBlit(c) end
  function t.getTextColour() return 2 ^ tonumber(s.fg, 16) end
  function t.getBackgroundColour() return 2 ^ tonumber(s.bg, 16) end
  function t.setCursorBlink() end
  function t.isColour() return true end
  -- like CC: set takes a hex number or r, g, b (0-1); get and native give r, g, b
  local function rgb(hex) return math.floor(hex / 65536) % 256 / 255, math.floor(hex / 256) % 256 / 255, hex % 256 / 255 end
  function t.setPaletteColour(c, r, g, b)
    local hex = r
    if g then hex = math.floor(r * 255 + 0.5) * 65536 + math.floor(g * 255 + 0.5) * 256 + math.floor(b * 255 + 0.5) end
    s.palette[tonumber(colours.toBlit(c), 16) + 1] = hex
  end
  function t.getPaletteColour(c) return rgb(s.palette[tonumber(colours.toBlit(c), 16) + 1]) end
  function t.nativePaletteColour(c) return rgb(NATIVE[tonumber(colours.toBlit(c), 16) + 1]) end
  if isMonitor then
    function t.setTextScale(scale) s.scale = scale end
  end
  t.setTextColor, t.setBackgroundColor, t.isColor, t.setPaletteColor = t.setTextColour, t.setBackgroundColour, t.isColour, t.setPaletteColour
  t.__screen = s
  return t
end

local native = newScreen(py.term_width, py.term_height, false)
local current = native
term = setmetatable({}, { __index = function(_, k) return current[k] end })
function term.native() return native end
function term.redirect(target) local old = current current = target return old end
function term.current() return current end

-- dump helpers for python
function __screenText(screen)
  local out = {}
  for y = 1, screen.__screen.h do out[y] = screen.__screen.rows[y].text end
  return table.concat(out, "\n")
end
function __screenCells(screen)
  local s = screen.__screen
  local rows = {}
  for y = 1, s.h do rows[y] = { s.rows[y].text, s.rows[y].fg, s.rows[y].bg } end
  return rows, s.palette
end
__native = native

-- events

function os.pullEventRaw(filter) return coroutine.yield(filter) end
function os.pullEvent(filter)
  local event = table.pack(os.pullEventRaw(filter))
  if event[1] == "terminate" then error("Terminated", 0) end
  return table.unpack(event, 1, event.n)
end
function os.queueEvent(...) py.queue(...) end
function os.startTimer(t) return py.start_timer(t) end
function os.cancelTimer(id) py.cancel_timer(id) end
function os.clock() return py.clock() end
function os.epoch() return py.epoch() end
-- dates follow the virtual clock too (CC's os.date uses the real time of the server)
local realDate = os.date
function os.date(format, time) return realDate(format, time or math.floor(py.epoch() / 1000)) end
-- minecraft time: a day is 20 minutes, the world starts at 06:00 of day 0 (tests can set
-- __worldTicks to start elsewhere)
__worldTicks = 0
local realTime = os.time
local function dayTime() return __worldTicks + math.floor(py.clock() * 20) end
function os.time(arg)
  if type(arg) == "table" then return realTime(arg) end
  if arg == "utc" or arg == "local" then return math.floor(py.epoch() / 1000) end
  return ((dayTime() + 6000) % 24000) / 1000
end
function os.day(arg)
  if arg == "utc" or arg == "local" then return math.floor(py.epoch() / 86400000) end
  return math.floor(dayTime() / 24000)
end
function os.getComputerID() return py.id end
function os.getComputerLabel() return py.get_label() end
function os.setComputerLabel(label) py.set_label(label) end
function os.reboot() py.reboot() while true do coroutine.yield("__rebooting") end end
function os.shutdown() py.shutdown() while true do coroutine.yield("__rebooting") end end

function sleep(t)
  local timer = os.startTimer(t or 0)
  repeat local _, id = os.pullEvent("timer") until id == timer
end

-- printing

-- like CC's write: wraps at word boundaries, scrolls at the bottom
function write(text)
  text = tostring(text)
  local w, h = term.getSize()
  local function newLine()
    local _, y = term.getCursorPos()
    if y >= h then term.scroll(1) term.setCursorPos(1, h) else term.setCursorPos(1, y + 1) end
  end
  while #text > 0 do
    local spaces = text:match("^[ \t]+")
    local nl = text:match("^\n")
    local word = text:match("^[^ \t\n]+")
    if nl then
      newLine()
      text = text:sub(2)
    elseif spaces then
      term.write(spaces)
      text = text:sub(#spaces + 1)
    else
      local x = term.getCursorPos()
      if x + #word - 1 > w and x > 1 then newLine() end
      while #word > w do   -- a word longer than the screen is cut into lines
        term.write(word:sub(1, w))
        word = word:sub(w + 1)
        text = text:sub(w + 1)
        newLine()
      end
      term.write(word)
      text = text:sub(#word + 1)
    end
  end
end
function print(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring(select(i, ...)) end
  write(table.concat(parts, "\t") .. "\n")
  py.log(table.concat(parts, "\t"))
end
function printError(...)
  py.log("ERROR " .. table.concat({ ... }, " "))
  print(...)
end

function read(_, _, _, default)
  local text = default or ""
  term.write(text)
  while true do
    local event, a = os.pullEvent()
    if event == "char" then
      text = text .. a
      term.write(a)
    elseif event == "key" and a == keys.enter then
      write("\n")
      return text
    elseif event == "key" and a == keys.backspace then
      text = text:sub(1, -2)
    end
  end
end

-- parallel

local function run(fns, limit)
  local routines, filters = {}, {}
  for i, fn in ipairs(fns) do routines[i] = coroutine.create(fn) end
  local living = #routines
  local event = { n = 0 }
  while true do
    for i = 1, #fns do
      local r = routines[i]
      if r and (filters[r] == nil or filters[r] == event[1] or event[1] == "terminate") then
        local ok, param = coroutine.resume(r, table.unpack(event, 1, event.n))
        if not ok then error(param, 0) end
        filters[r] = param
        if coroutine.status(r) == "dead" then
          routines[i] = nil
          living = living - 1
          if living <= limit then return i end
        end
      end
    end
    event = table.pack(os.pullEventRaw())
  end
end
parallel = {
  waitForAny = function(...) return run({ ... }, #{ ... } - 1) end,
  waitForAll = function(...) return run({ ... }, 0) end,
}

-- files

fs = {}
function fs.combine(a, ...)
  local path = a
  for _, part in ipairs({ ... }) do path = path .. "/" .. part end
  path = path:gsub("/+", "/"):gsub("^/", ""):gsub("/$", "")
  return path
end
function fs.exists(p) return py.fs_exists(p) end
function fs.isDir(p) return py.fs_isdir(p) end
function fs.makeDir(p) py.fs_makedir(p) end
function fs.list(p)
  local list = py.fs_list(p)
  local out = {}
  for i = 1, #list do out[i] = list[i] end
  return out
end
function fs.delete(p) py.fs_delete(p) end
function fs.move(a, b)
  if py.fs_exists(b) then error("/" .. b .. ": File exists", 0) end
  py.fs_move(a, b)
end
function fs.copy(a, b)
  if py.fs_exists(b) then error("/" .. b .. ": File exists", 0) end
  py.fs_copy(a, b)
end
function fs.getFreeSpace() return py.free_space end
function fs.getName(p) return p:match("([^/]+)/?$") or "" end
function fs.open(path, mode)
  local m = mode:sub(1, 1)
  if m == "r" then
    local text = py.fs_read(path)
    if text == nil then return nil, "/" .. path .. ": No such file" end
    local pos = 1
    return {
      readAll = function() local rest = text:sub(pos) pos = #text + 1 return rest end,
      readLine = function()
        if pos > #text then return nil end
        local line = text:match("([^\n]*)\n?", pos)
        pos = pos + #line + 1
        return line
      end,
      close = function() end,
    }
  end
  if py.fail_writes() then return nil, "Out of space" end
  local parts = {}
  if m == "a" then parts[1] = py.fs_read(path) or "" end
  return {
    write = function(s) parts[#parts + 1] = tostring(s) end,
    writeLine = function(s) parts[#parts + 1] = tostring(s) .. "\n" end,
    flush = function() end,
    close = function() py.fs_write(path, table.concat(parts)) end,
  }
end

function loadfile(path, mode, env)
  local text = py.fs_read(path)
  if text == nil then return nil, "File not found" end
  return load(text, "@/" .. fs.combine(path), mode or "t", env or _G)
end

-- textutils

textutils = {}
local function serializeValue(v, compact, indent)
  local t = type(v)
  if t == "table" then
    local nl, pad, inner = compact and "" or "\n", compact and "" or indent .. "  ", compact and "" or indent
    local parts = {}
    local n = #v
    for i = 1, n do parts[#parts + 1] = pad .. serializeValue(v[i], compact, pad) end
    local keys_ = {}
    for k in pairs(v) do
      if not (type(k) == "number" and k >= 1 and k <= n and k % 1 == 0) then keys_[#keys_ + 1] = k end
    end
    table.sort(keys_, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys_) do
      local key
      if type(k) == "string" and k:match("^[%a_][%w_]*$") then key = k else key = "[" .. serializeValue(k, true, "") .. "]" end
      parts[#parts + 1] = pad .. key .. (compact and "=" or " = ") .. serializeValue(v[k], compact, pad)
    end
    if #parts == 0 then return "{}" end
    return "{" .. nl .. table.concat(parts, "," .. nl) .. nl .. inner .. "}"
  elseif t == "string" then
    return ("%q"):format(v)
  elseif t == "number" then
    if v % 1 == 0 and math.abs(v) < 2 ^ 53 then return ("%d"):format(v) end
    return tostring(v)
  elseif t == "boolean" or t == "nil" then
    return tostring(v)
  end
  error("can not serialize a " .. t, 0)
end
function textutils.serialize(v, opts) return serializeValue(v, opts and opts.compact, "") end
textutils.serialise = textutils.serialize
function textutils.unserialize(s)
  local fn = load("return " .. tostring(s), "unserialize", "t", {})
  if not fn then return nil end
  local ok, v = pcall(fn)
  if ok then return v end
  return nil
end
textutils.unserialise = textutils.unserialize
function textutils.unserializeJSON(s) return py.json_decode(s) end

-- settings

local SETTINGS_FILE = ".settings"
local defs, values = {}, {}
settings = {}
function settings.define(name, def) defs[name] = def end
function settings.get(name, default)
  local v = values[name]
  if v ~= nil then return v end
  if default ~= nil then return default end
  return defs[name] and defs[name].default
end
function settings.set(name, value) values[name] = value end
function settings.unset(name) values[name] = nil end
function settings.save()
  local f = fs.open(SETTINGS_FILE, "w")
  f.write(textutils.serialize(values))
  f.close()
end
function settings.load()
  local f = fs.open(SETTINGS_FILE, "r")
  if not f then return false end
  values = textutils.unserialize(f.readAll()) or {}
  f.close()
  return true
end
settings.load()

-- peripherals

local attached = {}
peripheral = {}
function peripheral.attach(name, kind, object)
  object.__kind = kind
  attached[name] = object
end
function peripheral.find(kind, filter)
  local found = {}
  local names = {}
  for name in pairs(attached) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local p = attached[name]
    if p.__kind == kind and (not filter or filter(name, p)) then found[#found + 1] = p end
  end
  return table.unpack(found)
end
function peripheral.wrap(name) return attached[name] end
function peripheral.getType(name) return attached[name] and attached[name].__kind end
function peripheral.getNames()
  local names = {}
  for name in pairs(attached) do names[#names + 1] = name end
  return names
end
-- fake CC: Infrastructure peripherals (only what waiste uses)
local function rgbAt(data, i)
  local r, g, b = data:byte(i * 3 + 1, i * 3 + 3)
  return r * 65536 + g * 256 + b
end

function __fake_fullres_screen(name, opts)
  local w, h = opts.w or 256, opts.h or 192
  local s = { px = {}, blits = 0, graphics = false }
  function s.getSize() return w, h end
  function s.clear(c) s.px = {} s.bg = c or 0 end
  function s.setPixel(x, y, c) s.px[(y - 1) * w + x] = c end
  function s.getPixel(x, y) return s.px[(y - 1) * w + x] or s.bg or 0 end
  function s.fillRect(x, y, fw, fh, c)
    for yy = y, y + fh - 1 do for xx = x, x + fw - 1 do
      if xx >= 1 and xx <= w and yy >= 1 and yy <= h then s.px[(yy - 1) * w + xx] = c end
    end end
  end
  function s.blit(x, y, bw, data)
    assert(type(data) == "string" and #data % 3 == 0, "pixel string length must be a multiple of 3")
    s.blits = s.blits + 1
    local n = #data / 3
    for i = 0, n - 1 do
      local xx, yy = x + i % bw, y + math.floor(i / bw)
      if xx >= 1 and xx <= w and yy >= 1 and yy <= h then s.px[(yy - 1) * w + xx] = rgbAt(data, i) end
    end
  end
  function s.count()   -- pixels that are not black
    local n = 0
    for _, v in pairs(s.px) do if v ~= 0 then n = n + 1 end end
    return n
  end
  if opts.handheld then
    function s.setGraphicsMode(on) s.graphics = on end
    function s.isGraphicsMode() return s.graphics end
  end
  peripheral.attach(name, opts.kind or "fullres_screen", s)
end

function __fake_led_panel(name, opts)
  opts.kind = "led_panel"
  __fake_fullres_screen(name, opts)
end

function __fake_crypto(name, opts)
  local key
  local c = {}
  local function h(data)   -- stand-in for a real hash: deterministic, binary
    local x = 0
    for i = 1, #data do x = (x * 31 + data:byte(i)) % 2147483647 end
    return ("H%010d"):format(x)
  end
  function c.hasKey() return key ~= nil end
  function c.generateKey() key = "PUB" .. tostring(opts.seed or py.id) .. ("\0"):rep(4) return key end
  function c.getPublicKey() return key end
  function c.sign(data) return "SIG" .. h(key .. "|" .. data) end
  function c.verify(pub, data, sig) return sig == "SIG" .. h(pub .. "|" .. data) end
  function c.hash(data) return h(data) end
  function c.random(n) local out = {} for i = 1, n do out[i] = string.char(math.random(0, 255)) end return table.concat(out) end
  -- stand-in: the message names the key it is for, only that key's owner opens it
  function c.encrypt(pub, data) return "ENC" .. #pub .. ":" .. pub .. data end
  function c.decrypt(msg)
    local n, rest = msg:match("^ENC(%d+):(.*)$")
    if not n then return nil, "not a message" end
    n = tonumber(n)
    if rest:sub(1, n) ~= key then return nil, "not for this key" end
    return rest:sub(n + 1)
  end
  peripheral.attach(name, "crypto", c)
end

function __fake_smart_light(name, opts)
  local l = { colour = 0, brightness = 0, group = opts.group }
  function l.setColour(c) l.colour = c end
  function l.getColour() return l.colour end
  function l.setBrightness(b) l.brightness = b end
  function l.getGroup() return l.group end
  function l.setGroup(g) l.group = g end
  peripheral.attach(name, "smart_light", l)
end

function __fake_chunk_loader(name, opts)
  local c = { active = false }
  function c.isActive() return c.active, c.active and "active" or "inactive" end
  function c.setActive(on) c.active = on return true end
  peripheral.attach(name, "chunk_loader", c)
end

function __attachMonitor(name, w, h)
  local m = newScreen(w, h, true)
  peripheral.attach(name, "monitor", m)
  return m
end

redstone = { getInput = function() return false end }

-- modems: python delivers transmissions to every modem on the same network
-- (a wired cable, or "air" for wireless and ender modems). rednet is built on top like CC's.

local function newModem(name, wireless)
  local channels = {}
  local m = {}
  function m.open(ch) channels[ch] = true end
  function m.close(ch) channels[ch] = nil end
  function m.closeAll() channels = {} end
  function m.isOpen(ch) return channels[ch] == true end
  function m.isWireless() return wireless end
  function m.transmit(ch, reply, msg) py.modem_transmit(name, ch, reply, textutils.serialize(msg)) end
  return m
end

function __attachModem(name, wireless)
  peripheral.attach(name, "modem", newModem(name, wireless))
end

local CHANNEL_BROADCAST, CHANNEL_REPEAT = 65535, 65533
local myId = os.getComputerID()
local seen, hosted = {}, {}

rednet = { CHANNEL_BROADCAST = CHANNEL_BROADCAST, CHANNEL_REPEAT = CHANNEL_REPEAT }

-- like CC: a modem is open for rednet when both its id channel and the broadcast channel are open
local function modemOpen(name)
  local m = peripheral.wrap(name)
  return m and m.__kind == "modem" and m.isOpen(myId) and m.isOpen(CHANNEL_BROADCAST)
end

function rednet.open(name)
  local m = peripheral.wrap(name)
  if not m or m.__kind ~= "modem" then error("No such modem: " .. tostring(name), 0) end
  m.open(myId)
  m.open(CHANNEL_BROADCAST)
end
function rednet.close(name)
  for _, n in ipairs(name and { name } or peripheral.getNames()) do
    local m = peripheral.wrap(n)
    if m and m.__kind == "modem" then m.close(myId) m.close(CHANNEL_BROADCAST) end
  end
end
function rednet.isOpen(name)
  if name then return modemOpen(name) == true end
  for _, n in ipairs(peripheral.getNames()) do
    if modemOpen(n) then return true end
  end
  return false
end

function rednet.send(id, msg, protocol)
  local frame = { nMessageID = math.random(1, 2147483647), nRecipient = id, nSender = myId, message = msg, sProtocol = protocol }
  seen[frame.nMessageID] = true
  if id == myId then
    os.queueEvent("rednet_message", myId, msg, protocol)
    return true
  end
  local sent = false
  local names = peripheral.getNames()
  table.sort(names)
  for _, n in ipairs(names) do
    if modemOpen(n) then
      local m = peripheral.wrap(n)
      m.transmit(id, myId, frame)
      m.transmit(CHANNEL_REPEAT, myId, frame)
      sent = true
    end
  end
  if not sent then error("No open sides", 0) end
  return sent
end
function rednet.broadcast(msg, protocol) return rednet.send(CHANNEL_BROADCAST, msg, protocol) end

function rednet.receive(protocol, timeout)
  local timer = timeout and os.startTimer(timeout)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "rednet_message" and (protocol == nil or protocol == c) then
      if timer then os.cancelTimer(timer) end
      return a, b, c
    elseif event == "timer" and a == timer then
      return nil
    end
  end
end

function rednet.host(protocol, host) hosted[protocol] = host end
function rednet.unhost(protocol) hosted[protocol] = nil end
function rednet.lookup(protocol, host)
  if host and hosted[protocol] == host then return myId end
  local results = {}
  rednet.broadcast({ sType = "lookup", sProtocol = protocol, sHostname = host }, "dns")
  local timer = os.startTimer(2)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "rednet_message" and c == "dns" and type(b) == "table" and b.sType == "lookup response"
      and b.sProtocol == protocol and (host == nil or b.sHostname == host) then
      if host then os.cancelTimer(timer) return a end
      results[#results + 1] = a
    elseif event == "timer" and a == timer then
      break
    end
  end
  if host then return nil end
  return table.unpack(results)
end

-- the modem part of CC's rednet daemon
function __modemDeliver(name, channel, reply, text)
  local m = peripheral.wrap(name)
  if not m or not m.isOpen(channel) then return end
  local msg = textutils.unserialize(text)
  os.queueEvent("modem_message", name, channel, reply, msg, 0)
  if modemOpen(name) and (channel == myId or channel == CHANNEL_BROADCAST) and type(msg) == "table"
    and msg.nMessageID and not seen[msg.nMessageID] then
    seen[msg.nMessageID] = true
    local sender = msg.nSender or reply
    if msg.sProtocol == "dns" and type(msg.message) == "table" and msg.message.sType == "lookup" then
      local want = msg.message
      local mine = hosted[want.sProtocol]
      if mine and (want.sHostname == nil or want.sHostname == mine) then
        rednet.send(sender, { sType = "lookup response", sProtocol = want.sProtocol, sHostname = mine }, "dns")
      end
    end
    os.queueEvent("rednet_message", sender, msg.message, msg.sProtocol)
  end
end

-- http

http = {}
function http.get(url, headers, binary)
  local body, err = py.http_get(url)
  if not body then return nil, err end
  return { readAll = function() return body end, close = function() end, getResponseCode = function() return 200 end }
end

-- shell and require

package = { path = "?;?.lua;?/init.lua", loaded = {} }
function require(name)
  if package.loaded[name] ~= nil then return package.loaded[name] end
  for pattern in package.path:gmatch("[^;]+") do
    local path = pattern:gsub("%?", (name:gsub("%.", "/")))
    if py.fs_exists(path) and not py.fs_isdir(path) then
      local fn = assert(loadfile(path, nil, _G))
      local result = fn(name)
      if result == nil then result = true end
      package.loaded[name] = result
      return result
    end
  end
  error("module '" .. name .. "' not found", 2)
end

local path = ".:/rom/programs"
shell = {}
function shell.path() return path end
function shell.setPath(p) path = p end
function shell.run(program, ...)
  local fn, err = loadfile(program, nil, setmetatable({ shell = shell }, { __index = _G }))
  if not fn then printError(err) return false end
  local ok, runErr = pcall(fn, ...)
  if not ok then printError(runErr) return false end
  return true
end
