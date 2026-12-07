-- finds the monitor a program draws on. the choice is saved in a setting.
-- programs that can draw on CC: Infrastructure full-res screens / LED panels pass { fullres = true }:
-- those are offered too, and get() then also returns "fullres" or "monitor"
-- with several monitors and nothing saved yet, it asks: every free monitor shows its name in big letters
-- and the list says which monitors other waiste computers already use
local config = require("config")
local net = require("net")
local pixel = require("pixel")
local picker = require("picker")
local infra = require("infra")

local M = {}

local ASK_SECONDS = 2   -- how long to wait for other computers to say which monitor they use

local function monitorNames(fullres)
  local names = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "monitor" then names[#names + 1] = name end
  end
  if fullres then
    for _, name in ipairs(infra.screens()) do names[#names + 1] = name end
  end
  table.sort(names)
  return names
end

local function kindOf(name)
  local t = peripheral.getType(name)
  if t == "monitor" then return "monitor" end
  if t == "fullres_screen" or t == "led_panel" then return "fullres" end
end

-- asks every waiste computer which monitor it draws on: { [name] = "display-2 (#2 DSPLY)" }
local function monitorsInUse()
  local used = {}
  if not rednet.isOpen() then return used end
  rednet.broadcast({ cmd = "monitors" }, net.CONTROL)
  local timer = os.startTimer(ASK_SECONDS)
  while true do
    local event, a, b, c = os.pullEvent()
    if event == "timer" and a == timer then return used end
    if event == "rednet_message" and c == net.CONTROL and type(b) == "table" and b.cmd == "monitorsReply" and b.monitor then
      used[b.monitor] = ("%s (#%d %s)"):format(b.label or "?", a, b.code or "?")
    end
  end
end

-- big name on the monitor, so you can see which one is which
local function label(name, text)
  local m = peripheral.wrap(name)
  if kindOf(name) == "fullres" then
    local sw, sh = m.getSize()
    local scale = math.max(1, math.min(math.floor(sw / math.max(1, pixel.textWidth(text, 1, 1) + 4)), math.floor(sh / 11)))
    local c = pixel.canvas(math.floor(sw / scale), math.floor(sh / scale))
    pixel.clear(c, "f")
    pixel.textCentered(c, text, c.w / 2, math.floor((c.h - pixel.FONT_HEIGHT) / 2), 1, 1, "5")
    m.clear(0)
    infra.blitCanvas(m, c, { f = 0x000000, ["5"] = 0x8BC34A }, 1, 1, scale)
    return
  end
  m.setTextScale(1)
  local w, h = m.getSize()
  m.setBackgroundColour(colours.black)
  m.clear()
  local c = pixel.canvas(w * 2, h * 3)
  pixel.clear(c, "f")
  local scale = 4
  while scale > 1 and (pixel.textWidth(text, scale, 1) > c.w - 2 or pixel.FONT_HEIGHT * scale > c.h - 2) do scale = scale - 1 end
  if pixel.textWidth(text, scale, 1) <= c.w then
    pixel.textCentered(c, text, c.w / 2, math.floor((c.h - pixel.FONT_HEIGHT * scale) / 2), scale, 1, "5")
    pixel.present(m, c, 1, {})
  else
    m.setTextColour(colours.lime)
    m.setCursorPos(1, 1)
    m.write(text)
  end
end

local function clearMonitor(name)
  local m = peripheral.wrap(name)
  if not m then return end
  if kindOf(name) == "fullres" then return m.clear(0) end
  m.setBackgroundColour(colours.black)
  m.clear()
end

local function ask(setting, title, names)
  local used = monitorsInUse()
  for _, name in ipairs(names) do
    if not used[name] then pcall(label, name, name) end
  end
  local items = {}
  for _, name in ipairs(names) do
    items[#items + 1] = {
      label = name,
      detail = used[name] and ("used by " .. used[name]) or "free",
      colour = used[name] and colours.orange or nil,
      value = name,
    }
  end
  local choice
  while not choice do
    local name = picker.choose({ title = "Monitor for " .. title, subtitle = "free monitors show their name now", items = items })
    if not used[name] or picker.confirm(name .. " is used, take it anyway?") then choice = name end
  end
  for _, name in ipairs(names) do
    if name ~= choice and not used[name] then pcall(clearMonitor, name) end
  end
  config.set(setting, choice)
  term.setBackgroundColour(colours.black)
  term.clear()
  term.setCursorPos(1, 1)
  return choice
end

-- returns the monitor, its name, and "monitor" or "fullres"
function M.get(setting, title, opts)
  local fullres = opts and opts.fullres
  local name = config.get(setting)
  if name then
    local kind = kindOf(name)
    if kind == "monitor" or (kind == "fullres" and fullres) then return peripheral.wrap(name), name, kind end
    local seen = peripheral.getNames()
    table.sort(seen)
    error(("monitor %s is gone, this computer sees: %s. pick another with: waiste monitor"):format(
      name, #seen > 0 and table.concat(seen, ", ") or "nothing"), 0)
  end
  local names = monitorNames(fullres)
  if #names == 0 then
    local seen = peripheral.getNames()
    table.sort(seen)
    error("no monitor found, this computer sees: " .. (#seen > 0 and table.concat(seen, ", ") or "nothing")
      .. ". wired modems must be turned on (right click)", 0)
  end
  if #names == 1 then
    config.set(setting, names[1])
    return peripheral.wrap(names[1]), names[1], kindOf(names[1])
  end
  name = ask(setting, title, names)
  return peripheral.wrap(name), name, kindOf(name)
end

return M
