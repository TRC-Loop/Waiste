-- finds the monitor a program draws on. the choice is saved in a setting.
-- with several monitors and nothing saved yet, it asks: every free monitor shows its name in big letters
-- and the list says which monitors other waiste computers already use
local config = require("config")
local net = require("net")
local pixel = require("pixel")

local M = {}

local ASK_SECONDS = 2   -- how long to wait for other computers to say which monitor they use

local function monitorNames()
  local names = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "monitor" then names[#names + 1] = name end
  end
  table.sort(names)
  return names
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
  m.setBackgroundColour(colours.black)
  m.clear()
end

local function ask(setting, title, names)
  local used = monitorsInUse()
  for _, name in ipairs(names) do
    if not used[name] then pcall(label, name, name) end
  end
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
  print("Which monitor should " .. title .. " use?")
  print("free monitors show their name now")
  print("")
  for i, name in ipairs(names) do
    term.setTextColour(used[name] and colours.orange or colours.lime)
    write(("%2d  "):format(i))
    term.setTextColour(colours.white)
    write(name)
    term.setTextColour(colours.lightGrey)
    print(used[name] and ("  used by " .. used[name]) or "  free")
  end
  term.setTextColour(colours.white)
  print("")
  local choice
  while not choice do
    write("number: ")
    local n = tonumber(read())
    local name = n and names[n]
    if not name then
      printError("pick a number from the list")
    elseif used[name] then
      print(("%s is used by %s"):format(name, used[name]))
      write("use it anyway? (y/n) ")
      if (read() or ""):lower() == "y" then choice = name end
    else
      choice = name
    end
  end
  for _, name in ipairs(names) do
    if name ~= choice and not used[name] then pcall(clearMonitor, name) end
  end
  config.set(setting, choice)
  print("saved, change it later with: waiste monitor")
  return choice
end

-- returns the monitor and its name
function M.get(setting, title)
  local name = config.get(setting)
  if name then
    if peripheral.getType(name) == "monitor" then return peripheral.wrap(name), name end
    local seen = peripheral.getNames()
    table.sort(seen)
    error(("monitor %s is gone, this computer sees: %s. pick another with: waiste monitor"):format(
      name, #seen > 0 and table.concat(seen, ", ") or "nothing"), 0)
  end
  local names = monitorNames()
  if #names == 0 then
    local seen = peripheral.getNames()
    table.sort(seen)
    error("no monitor found, this computer sees: " .. (#seen > 0 and table.concat(seen, ", ") or "nothing")
      .. ". wired modems must be turned on (right click)", 0)
  end
  if #names == 1 then
    config.set(setting, names[1])
    return peripheral.wrap(names[1]), names[1]
  end
  name = ask(setting, title, names)
  return peripheral.wrap(name), name
end

return M
