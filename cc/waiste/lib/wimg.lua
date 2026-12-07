-- WIMG 2 pictures (made by tools/images.py): parse(text) -> { w, h, palette, rows, exact, background }
-- rows are strings with one hex digit (palette index) per pixel
local M = {}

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

function M.parse(text)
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

-- draws a picture in true colour on a CC: Infrastructure pixel screen (full-res screen, LED panel,
-- or the screen of an Infra Pocket/Tablet), scaled to fit with box averaging
function M.drawRGB(screen, pic)
  local sw, sh = screen.getSize()
  local scale = math.min(sw / pic.w, sh / pic.h)
  local dw, dh = math.max(1, math.floor(pic.w * scale)), math.max(1, math.floor(pic.h * scale))
  local ox, oy = math.floor((sw - dw) / 2), math.floor((sh - dh) / 2)
  local rgb = {}
  for i = 1, 16 do
    local v = pic.palette[i]
    rgb[HEX:sub(i, i)] = { math.floor(v / 65536), math.floor(v / 256) % 256, v % 256 }
  end
  screen.clear(pic.palette[tonumber(pic.background, 16) + 1])
  for y = 0, dh - 1 do
    local y0 = math.floor(y * pic.h / dh)
    local y1 = math.max(y0 + 1, math.floor((y + 1) * pic.h / dh))
    local out = {}
    for x = 0, dw - 1 do
      local x0 = math.floor(x * pic.w / dw)
      local x1 = math.max(x0 + 1, math.floor((x + 1) * pic.w / dw))
      local r, g, b, n = 0, 0, 0, 0
      for sy = y0 + 1, y1 do
        local row = pic.rows[sy]
        for sx = x0 + 1, x1 do
          local c = rgb[row:sub(sx, sx)]
          r, g, b, n = r + c[1], g + c[2], b + c[3], n + 1
        end
      end
      out[#out + 1] = string.char(math.floor(r / n + 0.5), math.floor(g / n + 0.5), math.floor(b / n + 0.5))
    end
    screen.blit(ox + 1, oy + y + 1, dw, table.concat(out))
    if y % 16 == 0 then sleep(0) end
  end
end

return M
