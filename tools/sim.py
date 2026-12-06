# runs startup.lua against stubbed cc apis and renders the monitor to a png
import os, sys
from lupa import LuaRuntime
from PIL import Image, ImageDraw, ImageFont

os.chdir(sys.argv[1])
lua = LuaRuntime(unpack_returned_tuples=True, encoding=None)
W, H = 164, 81
fb = [[(" ", "0", "f") for _ in range(W)] for _ in range(H)]
palette = {}
cur = [1, 1]

def set_pos(x, y): cur[0], cur[1] = int(x), int(y)
def blit(t, f, b):
    t, f, b = bytes(t), f.decode() if isinstance(f, bytes) else f, b.decode() if isinstance(b, bytes) else b
    assert len(t) == len(f) == len(b), (len(t), len(f), len(b))
    x, y = cur
    for i in range(len(t)):
        if 1 <= x + i <= W and 1 <= y <= H:
            fb[y-1][x+i-1] = (t[i], f[i], b[i])
    cur[0] += len(t)
def set_pal(c, h, *rest):
    import math
    palette[int(math.log2(c))] = int(h)
def clear():
    for y in range(H):
        for x in range(W): fb[y][x] = (32, "0", "f")

g = lua.globals()
g.py_blit, g.py_pos, g.py_pal, g.py_clear = blit, set_pos, set_pal, clear
g.py_isdir = lambda d: os.path.isdir(d)
g.py_list = lambda d: lua.table_from(sorted(os.listdir(d)))
lua.execute(rb'''
colours = { white=1, orange=2, magenta=4, lightBlue=8, yellow=16, lime=32, pink=64, grey=128, lightGrey=256, cyan=512, purple=1024, blue=2048, brown=4096, green=8192, red=16384, black=32768 }
function colours.toBlit(c) local i = 0 while c > 1 do c = c // 2 i = i + 1 end return string.format("%x", i) end
local mon = { setTextScale=function() end, getSize=function() return 164, 81 end,
  setPaletteColour=function(c, h) py_pal(c, h) end, setBackgroundColour=function() end,
  clear=function() py_clear() end, setCursorPos=function(x, y) py_pos(x, y) end,
  blit=function(t, f, b) py_blit(t, f, b) end }
played = 0
local spk = { playAudio=function(buf, v) played = played + 1 return played % 3 ~= 0 end }
peripheral = { find=function(n)
  if n == "monitor" then return mon end
  if WITH_SENSORS and n == "environmentDetector" then return { isThunder=function() return false end, isRaining=function() return true end } end
  if WITH_SENSORS and n == "playerDetector" then return { getOnlinePlayers=function() return {"a","b","c","d","e","f","g"} end } end
end }
fs = { isDir=function(d) return py_isdir(d) end,
  list=function(d) return py_list(d) end,
  combine=function(a, b) return a .. "/" .. b end,
  open=function(p) local f = io.open(p, "rb") return { readAll=function() return f:read("a") end, close=function() f:close() end } end }
textutils = { unserialize=function(s) return load("return " .. s, "x", "t", {})() end }
SIM_NOW = 0
os.epoch = function() return math.floor(SIM_NOW * 1000) end
function sleep(t) coroutine.yield("sleep", t or 0) end
os.pullEvent = function(e) return coroutine.yield("event", e) end
package.preload["cc.audio.dfpwm"] = function() return { make_decoder=function() return function(c) return { #c } end end } end
parallel = { waitForAny=function(...) return parallel.waitForAll(...) end, waitForAll=function(...)
  local cos = {} for i, f in ipairs({...}) do cos[i] = { co=coroutine.create(f), wake=0 } end
  local now = 0
  while now < SIM_SECONDS do
    for _, c in ipairs(cos) do
      if coroutine.status(c.co) ~= "dead" and c.wake <= now then
        local ok, kind, arg = coroutine.resume(c.co)
        if not ok then error(kind) end
        c.wake = now + (kind == "sleep" and math.max(arg, 0.05) or 0.05)
      end
    end
    now = now + 0.05
    SIM_NOW = now
  end
end }
''')
g.SIM_SECONDS = float(sys.argv[2])
g.WITH_SENSORS = len(sys.argv) > 4
src = open("startup.lua", "rb").read()
lua.execute(src)
print("ok")

# render preview
font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 15)
CW, CH = 12, 18
img = Image.new("RGB", (W * CW, H * CH))
d = ImageDraw.Draw(img)
def col(c): h = palette.get(int(c, 16), 0); return ((h >> 16) & 255, (h >> 8) & 255, h & 255)
special = {7: "•", 30: "▲", 31: "▼"}
for y in range(H):
    for x in range(W):
        ch, f, b = fb[y][x]
        ch = ch if isinstance(ch, int) else ord(ch)
        fc, bc = col(f), col(b)
        x0, y0 = x * CW, y * CH
        d.rectangle([x0, y0, x0 + CW - 1, y0 + CH - 1], fill=bc)
        if 128 <= ch <= 159:
            bits = ch - 128
            for k in range(5):
                if bits >> k & 1:
                    sx, sy = x0 + (k % 2) * 6, y0 + (k // 2) * 6
                    d.rectangle([sx, sy, sx + 5, sy + 5], fill=fc)
        elif ch != 32:
            d.text((x0 + 1, y0), special.get(ch, chr(ch)), font=font, fill=fc)
img.save(sys.argv[3])
