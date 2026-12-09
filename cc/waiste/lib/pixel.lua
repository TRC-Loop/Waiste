-- pixel canvas drawn with teletext characters (2x3 pixels per character) and a 5x7 pixel font
-- pixels hold blit colour characters ("0".."f")
local M = {}

local BIT = { 1, 2, 4, 8, 16 }

-- 5x7 pixel font, each string is one row
M.FONT = {
  A = { "01110", "10001", "10001", "11111", "10001", "10001", "10001" },
  B = { "11110", "10001", "10001", "11110", "10001", "10001", "11110" },
  C = { "01110", "10001", "10000", "10000", "10000", "10001", "01110" },
  D = { "11110", "10001", "10001", "10001", "10001", "10001", "11110" },
  E = { "11111", "10000", "10000", "11110", "10000", "10000", "11111" },
  F = { "11111", "10000", "10000", "11110", "10000", "10000", "10000" },
  G = { "01110", "10001", "10000", "10111", "10001", "10001", "01111" },
  H = { "10001", "10001", "10001", "11111", "10001", "10001", "10001" },
  I = { "01110", "00100", "00100", "00100", "00100", "00100", "01110" },
  J = { "00111", "00010", "00010", "00010", "00010", "10010", "01100" },
  K = { "10001", "10010", "10100", "11000", "10100", "10010", "10001" },
  L = { "10000", "10000", "10000", "10000", "10000", "10000", "11111" },
  M = { "10001", "11011", "10101", "10101", "10001", "10001", "10001" },
  N = { "10001", "10001", "11001", "10101", "10011", "10001", "10001" },
  O = { "01110", "10001", "10001", "10001", "10001", "10001", "01110" },
  P = { "11110", "10001", "10001", "11110", "10000", "10000", "10000" },
  Q = { "01110", "10001", "10001", "10001", "10101", "10010", "01101" },
  R = { "11110", "10001", "10001", "11110", "10100", "10010", "10001" },
  S = { "01111", "10000", "10000", "01110", "00001", "00001", "11110" },
  T = { "11111", "00100", "00100", "00100", "00100", "00100", "00100" },
  U = { "10001", "10001", "10001", "10001", "10001", "10001", "01110" },
  V = { "10001", "10001", "10001", "10001", "10001", "01010", "00100" },
  W = { "10001", "10001", "10001", "10101", "10101", "10101", "01010" },
  X = { "10001", "10001", "01010", "00100", "01010", "10001", "10001" },
  Y = { "10001", "10001", "01010", "00100", "00100", "00100", "00100" },
  Z = { "11111", "00001", "00010", "00100", "01000", "10000", "11111" },
  ["0"] = { "01110", "10001", "10001", "10001", "10001", "10001", "01110" },
  ["1"] = { "00100", "01100", "00100", "00100", "00100", "00100", "01110" },
  ["2"] = { "01110", "10001", "00001", "00010", "00100", "01000", "11111" },
  ["3"] = { "11111", "00010", "00100", "00010", "00001", "10001", "01110" },
  ["4"] = { "00010", "00110", "01010", "10010", "11111", "00010", "00010" },
  ["5"] = { "11111", "10000", "11110", "00001", "00001", "10001", "01110" },
  ["6"] = { "00110", "01000", "10000", "11110", "10001", "10001", "01110" },
  ["7"] = { "11111", "00001", "00010", "00100", "01000", "01000", "01000" },
  ["8"] = { "01110", "10001", "10001", "01110", "10001", "10001", "01110" },
  ["9"] = { "01110", "10001", "10001", "01111", "00001", "00010", "01100" },
  [":"] = { "00", "11", "11", "00", "11", "11", "00" },
  ["."] = { "0", "0", "0", "0", "0", "0", "1" },
  ["-"] = { "000", "000", "000", "111", "000", "000", "000" },
  [" "] = { "000", "000", "000", "000", "000", "000", "000" },
  ["/"] = { "00001", "00010", "00010", "00100", "01000", "01000", "10000" },
  ["%"] = { "11001", "11010", "00010", "00100", "01000", "01011", "10011" },
  ["#"] = { "01010", "11111", "01010", "01010", "01010", "11111", "01010" },
  ["!"] = { "1", "1", "1", "1", "1", "0", "1" },
  -- the euro sign has no character of its own in CC; byte 164 (where ISO 8859-15 keeps it) draws it
  ["\164"] = { "00111", "01000", "11110", "01000", "11110", "01000", "00111" },
  ["$"] = { "00100", "01111", "10100", "01110", "00101", "11110", "00100" },
  ["("] = { "001", "010", "100", "100", "100", "010", "001" },
  [")"] = { "100", "010", "001", "001", "001", "010", "100" },
  ["+"] = { "000", "000", "010", "111", "010", "000", "000" },
  [","] = { "00", "00", "00", "00", "00", "01", "10" },
}
M.FONT_HEIGHT = 7

function M.canvas(w, h)
  local c = { w = w, h = h, px = {} }
  return c
end

function M.clear(c, colour)
  local px = c.px
  for i = 1, c.w * c.h do px[i] = colour end
end

function M.rect(c, x, y, w, h, colour)
  local x0, x1 = math.max(0, math.floor(x)), math.min(c.w - 1, math.floor(x + w - 1))
  local y0, y1 = math.max(0, math.floor(y)), math.min(c.h - 1, math.floor(y + h - 1))
  for yy = y0, y1 do
    local row = yy * c.w + 1
    for xx = x0, x1 do c.px[row + xx] = colour end
  end
end

local function glyph(ch)
  return M.FONT[ch:upper()] or M.FONT[" "]
end

function M.textWidth(s, scale, spacing)
  if #s == 0 then return 0 end
  local w = 0
  for i = 1, #s do w = w + #glyph(s:sub(i, i))[1] end
  return (w + (#s - 1) * spacing) * scale
end

-- returns the x after the text
function M.text(c, s, x, y, scale, spacing, colour)
  for i = 1, #s do
    local g = glyph(s:sub(i, i))
    for gy, row in ipairs(g) do
      for gx = 1, #row do
        if row:sub(gx, gx) == "1" then
          M.rect(c, x + (gx - 1) * scale, y + (gy - 1) * scale, scale, scale, colour)
        end
      end
    end
    x = x + (#g[1] + spacing) * scale
  end
  return x
end

function M.textCentered(c, s, cx, y, scale, spacing, colour)
  return M.text(c, s, math.floor(cx - M.textWidth(s, scale, spacing) / 2), y, scale, spacing, colour)
end

-- one character row as blit strings
function M.encodeRow(c, cy)
  local text, fg, bg = {}, {}, {}
  local w, px = c.w, c.px
  for cx = 0, c.w / 2 - 1 do
    local base = cy * 3 * w + cx * 2 + 1
    local p = { px[base], px[base + 1], px[base + w], px[base + w + 1], px[base + 2 * w], px[base + 2 * w + 1] }
    local back, front, bits = p[6], p[6], 0
    for k = 1, 5 do
      if p[k] ~= back then
        bits = bits + BIT[k]
        if front == back then front = p[k] end
      end
    end
    text[#text + 1] = string.char(128 + bits)
    fg[#fg + 1] = front
    bg[#bg + 1] = back
  end
  return table.concat(text), table.concat(fg), table.concat(bg)
end

-- draws the canvas at a character row, skipping rows that did not change since the last call
-- onRow(index) runs after each row, e.g. to sleep for a wipe effect
function M.present(target, c, firstRow, cache, onRow)
  for cy = 0, c.h / 3 - 1 do
    local t, f, b = M.encodeRow(c, cy)
    local key = t .. f .. b
    if cache[cy] ~= key then
      cache[cy] = key
      target.setCursorPos(1, firstRow + cy)
      target.blit(t, f, b)
    end
    if onRow then onRow(cy) end
  end
end

return M
