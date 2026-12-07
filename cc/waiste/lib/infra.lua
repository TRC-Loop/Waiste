-- optional hardware from the CC: Infrastructure mod (ccinfra). every function works without the
-- mod and then returns nil or an empty result, so programs keep running on plain CC: Tweaked
local M = {}

local function names(kind)
  local list = {}
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == kind then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end
M.names = names

-- the pixel screen of an Infra Pocket or Infra Tablet (always on "top", with setGraphicsMode)
function M.handheld()
  if peripheral.getType("top") ~= "fullres_screen" then return nil end
  local screen = peripheral.wrap("top")
  if type(screen.setGraphicsMode) ~= "function" then return nil end
  local w = term.getSize()
  return screen, (w > 30 and "Infra Tablet" or "Infra Pocket")
end

-- full-res screens and LED panels that are blocks (not a handheld's own screen)
function M.screens()
  local list = {}
  for _, kind in ipairs({ "fullres_screen", "led_panel" }) do
    for _, name in ipairs(names(kind)) do
      if type(peripheral.wrap(name).setGraphicsMode) ~= "function" then list[#list + 1] = name end
    end
  end
  return list
end

-- the advanced speaker if there is one (same playAudio as CC's), else CC's speaker
function M.speaker()
  return peripheral.find("advanced_speaker") or peripheral.find("speaker")
end

-- one line for the status board and TRMNL: which ccinfra hardware this computer uses
function M.hardware()
  local parts = {}
  local _, device = M.handheld()
  if device then parts[#parts + 1] = device end
  if peripheral.find("crypto") then parts[#parts + 1] = "crypto" end
  if peripheral.find("player_id") then parts[#parts + 1] = "player id" end
  local screens = #M.screens()
  if screens > 0 then parts[#parts + 1] = screens .. " full-res" end
  if peripheral.find("advanced_speaker") then parts[#parts + 1] = "adv. speaker" end
  if peripheral.find("inventory_bridge") then parts[#parts + 1] = "storage" end
  if peripheral.find("network_switch") then parts[#parts + 1] = "switch" end
  if peripheral.find("fibre_server") then parts[#parts + 1] = "fibre" end
  local loader = peripheral.find("chunk_loader")
  if loader then
    local ok, active = pcall(loader.isActive)
    parts[#parts + 1] = (ok and active) and "chunks loaded" or "chunk loader off"
  end
  if power and type(power.getStatus) == "function" then
    local ok, status = pcall(power.getStatus)
    if ok and type(status) == "table" then
      parts[#parts + 1] = status.powered and (math.floor(status.watts or 0) .. " W") or "NO POWER"
    end
  end
  return #parts > 0 and table.concat(parts, ", ") or nil
end

-- draws a pixel canvas (lib/pixel: one blit colour character per pixel) on a full-res screen in
-- true colour. palette maps the characters "0".."f" to 0xRRGGBB. scale = screen pixels per canvas
-- pixel. cache (a table) skips rows that didn't change since the last call
function M.blitCanvas(screen, c, palette, x0, y0, scale, cache)
  scale = scale or 1
  local rgb = {}
  for ch, v in pairs(palette) do
    rgb[ch] = string.char(math.floor(v / 65536) % 256, math.floor(v / 256) % 256, v % 256)
  end
  local black = string.char(0, 0, 0)
  for y = 0, c.h - 1 do
    local parts = {}
    local base = y * c.w
    for x = 1, c.w do
      local px = rgb[c.px[base + x]] or black
      parts[#parts + 1] = scale == 1 and px or px:rep(scale)
    end
    local row = table.concat(parts)
    if not cache or cache[y] ~= row then
      if cache then cache[y] = row end
      local data = scale == 1 and row or row:rep(scale)
      screen.blit(x0, y0 + y * scale, c.w * scale, data)
    end
  end
end

return M
