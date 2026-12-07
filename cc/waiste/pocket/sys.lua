-- the pocket OS core that every built-in app shares: settings, notifications and badges,
-- contacts, signed (and for direct messages, encrypted) chat, apps, and launching them.
-- loaded once by roles/pocket.lua and handed to the built-in apps as `sys`.
local appkit = require("appkit")
local clock = require("clock")
local config = require("config")
local hash = require("hash")
local infra = require("infra")
local pui = require("pui")
local update = require("update")

local sys = {}

sys.VERSION = 2                    -- waiste.pocket.os: older pockets wipe themselves once
sys.myId = os.getComputerID()
sys.handScreen, sys.device = infra.handheld()
sys.crypto = peripheral.find("crypto")
sys.online = {}                    -- id -> { packet, at }
sys.badges = {}                    -- app id -> count
sys.screen = nil                   -- the tee apps draw on (set by the OS)
local DATA = "/appdata/os"

-- settings

function sys.get(key, default)
  local v = config.get("waiste.pocket." .. key)
  if v == nil then return default end
  return v
end

function sys.set(key, value) config.set("waiste.pocket." .. key, value) end

function sys.name()
  return config.get("waiste.user") or os.getComputerLabel() or ("pocket-" .. sys.myId)
end

function sys.modemKind()
  if sys.handScreen then return "ender" end
  return sys.get("modem", "wireless")
end

-- files in /appdata/os
function sys.load(file, default)
  local path = fs.combine(DATA, file)
  if not fs.exists(path) then return default end
  local f = fs.open(path, "r")
  local value = textutils.unserialize(f.readAll())
  f.close()
  if value == nil then return default end
  return value
end

function sys.save(file, value)
  if not fs.exists(DATA) then fs.makeDir(DATA) end
  local path = fs.combine(DATA, file)
  local f = fs.open(path .. ".new", "w")
  f.write(textutils.serialize(value, { compact = true }))
  f.close()
  if fs.exists(path) then fs.delete(path) end
  fs.move(path .. ".new", path)
end

-- look

function sys.applyTheme()
  pui.animations = sys.get("animations", true) ~= false
  pui.applyTheme(sys.get("theme", "dark"), sys.get("accent", "blue"))
end

-- old programs (browser, terminal, database, shell) expect CC's normal colours
function sys.classic(fn, ...)
  pui.restorePalette()
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
  local ok, err = pcall(fn, ...)
  term.setCursorBlink(false)
  sys.applyTheme()
  pui.forget()
  if not ok and err ~= "Terminated" then sys.alert("Something broke", tostring(err)) end
end

function sys.alert(title, text, buttons)
  return pui.alert(title, text, buttons)
end

-- notifications: kept in /appdata/os/notifications, newest last
local notes
function sys.notifications()
  if not notes then notes = sys.load("notifications", {}) end
  return notes
end

-- title, text, app (id of the app it belongs to). shows a banner unless do not disturb is on
function sys.notify(title, text, app)
  local list = sys.notifications()
  list[#list + 1] = { title = tostring(title), text = tostring(text or ""), app = app, at = os.epoch("utc") }
  while #list > 50 do table.remove(list, 1) end
  sys.save("notifications", list)
  if app then sys.badges[app] = (sys.badges[app] or 0) + 1 end
  os.queueEvent("pocket_notify", title, text, app)
end

function sys.clearNotifications()
  notes = {}
  sys.save("notifications", notes)
  os.queueEvent("pocket_redraw")
end

function sys.clearBadge(app)
  if sys.badges[app] then
    sys.badges[app] = nil
    os.queueEvent("pocket_redraw")
  end
end

-- "5m", "2h", "Mon"
function sys.ago(at)
  local s = math.floor((os.epoch("utc") - (at or 0)) / 1000)
  if s < 60 then return "now" end
  if s < 3600 then return math.floor(s / 60) .. "m" end
  if s < 86400 then return math.floor(s / 3600) .. "h" end
  return math.floor(s / 86400) .. "d"
end

-- sound: a short chime on any speaker (CC speaker or Infra advanced speaker)
function sys.chime(kind)
  if sys.get("sounds", true) == false then return end
  local speaker = infra.speaker and infra.speaker()
  if not speaker or not speaker.playNote then return end
  local notes_ = kind == "alarm" and { 18, 22, 18, 22 } or { 16, 21 }
  for _, n in ipairs(notes_) do pcall(speaker.playNote, "chime", 1, n) end
end

-- crypto: signing and encryption with a crypto module (CC: Infrastructure)

local function hex(s) return (s:gsub(".", function(ch) return ("%02x"):format(ch:byte()) end)) end
local function unhex(s) return (s:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)) end
sys.hex, sys.unhex = hex, unhex

function sys.myKey()
  local c = sys.crypto
  if not c then return nil end
  local ok, has = pcall(c.hasKey)
  if ok and not has then pcall(c.generateKey) end
  local okKey, key = pcall(c.getPublicKey)
  return okKey and key or nil
end

function sys.fingerprint(key)
  if not key or not sys.crypto then return nil end
  return hex(sys.crypto.hash(key)):sub(1, 12)
end

-- signs a message table in place (key, sig) over payload. returns the table
function sys.sign(msg, payload)
  local key = sys.myKey()
  if key then
    local ok, sig = pcall(sys.crypto.sign, payload)
    if ok then msg.key, msg.sig = key, sig end
  end
  return msg
end

-- trust on first use: the first key seen for a name is remembered (and kept in contacts).
-- ok, new, changed (another key than before), forged, unsigned, unchecked (no crypto module here)
local pinned
local function pinnedKeys()
  if not pinned then pinned = sys.load("keys", {}) end
  return pinned
end

function sys.trust(from, key, sig, payload, at)
  if type(key) ~= "string" or type(sig) ~= "string" then return "unsigned" end
  if not sys.crypto then return "unchecked" end
  -- at == false: no freshness check (mail is read hours later)
  if at ~= false and (type(at) ~= "number" or math.abs(os.epoch("utc") - at) > 120000) then return "forged" end
  local ok, valid = pcall(sys.crypto.verify, key, payload, sig)
  if not (ok and valid) then return "forged" end
  local keys, k = pinnedKeys(), hex(key)
  if not keys[from] then
    keys[from] = k
    sys.save("keys", keys)
    return "new"
  end
  return keys[from] == k and "ok" or "changed"
end

function sys.keyOf(name)
  local k = pinnedKeys()[name]
  return k and unhex(k) or nil
end

-- contacts: { name, id (computer), mail }
local contacts
function sys.contacts()
  if not contacts then contacts = sys.load("contacts", {}) end
  table.sort(contacts, function(a, b) return a.name:lower() < b.name:lower() end)
  return contacts
end

function sys.saveContacts() sys.save("contacts", contacts or {}) end

function sys.contact(name)
  for _, c in ipairs(sys.contacts()) do if c.name == name then return c end end
end

function sys.onlineList()
  local list = {}
  for id, entry in pairs(sys.online) do
    if os.clock() - entry.at < 40 then list[#list + 1] = { id = id, packet = entry.packet } end
  end
  table.sort(list, function(a, b) return a.id < b.id end)
  return list
end

-- PIN: a salted hash. keeps a friend out, not an admin (CC has no real security on the computer)
function sys.pinHash(pin, salt)
  return salt .. ":" .. hash.of(salt .. "|" .. pin .. "|" .. sys.myId)
end

function sys.pinMatches(pin)
  local stored = sys.get("pin")
  if not stored then return true end
  local salt = stored:match("^(.-):")
  return salt ~= nil and sys.pinHash(pin, salt) == stored
end

function sys.setPin(pin)
  if not pin then return sys.set("pin", nil) end
  sys.set("pin", sys.pinHash(pin, tostring(math.random(100000, 999999))))
end

-- apps

function sys.catalogue()
  local manifest = update.localManifest()
  return manifest and manifest.apps or {}
end

function sys.installedApps()
  local list = {}
  for id in (config.get("waiste.apps") or ""):gmatch("[^,%s]+") do list[#list + 1] = id end
  return list
end

-- installs / removes store apps with the normal updater. returns ok, err
function sys.setApps(list)
  config.set("waiste.apps", #list > 0 and table.concat(list, ",") or nil)
  if not (waiste and waiste.installApps) then return false, "only works inside Waiste" end
  local changed, err = waiste.installApps()
  if changed == nil then return false, err end
  return true
end

-- an appkit `app` for built-in apps and store apps
function sys.app(title, id)
  return appkit.new(title, {
    user = sys.name(),
    dataDir = "/appdata",
    notify = function(head, text) sys.notify(head, text, id) end,
    setWallpaper = function(path) sys.set("wallpaper", "paint:" .. path) end,
  })
end

function sys.runStoreApp(path, title, id)
  local ok, err = appkit.run(path, title, {
    user = sys.name(),
    dataDir = "/appdata",
    notify = function(head, text) sys.notify(head, text, id) end,
    setWallpaper = function(path_) sys.set("wallpaper", "paint:" .. path_) end,
  })
  if not ok then sys.alert(title .. " crashed", tostring(err)) end
end

-- built-in apps are files in /waiste/pocket that return function(sys, ...)
local modules = {}
function sys.module(name)
  if not modules[name] then
    local fn, err = loadfile("/waiste/pocket/" .. name .. ".lua", nil, _ENV)
    if not fn then error(err, 0) end
    modules[name] = fn()
  end
  return modules[name]
end

function sys.date(fmt) return clock.date(fmt) end

return sys
