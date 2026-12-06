# runs dbserver handlers and dbapp in one lua state with stubbed cc apis
import os, sys, shutil
from lupa import LuaRuntime
root = "/home/claude/simdb/data_root"
shutil.rmtree(root, ignore_errors=True); os.makedirs(root)
lua = LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
W, H = 26, 20
buf = [[" "] * W for _ in range(H)]
cur = [1, 1]
def tpos(x, y): cur[0], cur[1] = int(x), int(y)
def twrite(s):
    s = str(s)
    for i, ch in enumerate(s):
        x = cur[0] + i
        if 1 <= x <= W and 1 <= cur[1] <= H: buf[cur[1]-1][x-1] = ch
    cur[0] += len(s)
def tclearline():
    if 1 <= cur[1] <= H: buf[cur[1]-1] = [" "] * W
def dump(label):
    print("----", label)
    for row in buf: print("|" + "".join(row) + "|")
g.py_pos, g.py_write, g.py_clearline, g.py_dump = tpos, twrite, tclearline, dump
P = lambda p: os.path.join(root, p.lstrip("/"))
g.py_exists = lambda p: os.path.exists(P(p))
g.py_isdir = lambda p: os.path.isdir(P(p))
g.py_mkdir = lambda p: os.makedirs(P(p), exist_ok=True)
g.py_list = lambda p: lua.table_from(sorted(os.listdir(P(p))))
g.py_read = lambda p: open(P(p)).read()
g.py_writefile = lambda p, s: open(P(p), "w").write(s)
g.py_delete = lambda p: os.remove(P(p))
g.py_move = lambda a, b: os.rename(P(a), P(b))
lua.execute(r'''
colours = { white=1, orange=2, magenta=4, lightBlue=8, yellow=16, lime=32, pink=64, grey=128, lightGrey=256, cyan=512, purple=1024, blue=2048, brown=4096, green=8192, red=16384, black=32768 }
keys = { up=200, down=208, enter=28, s=31, c=46, n=49, y=21, e=18, d=32, b=48, r=19, q=16 }
term = { getSize=function() return 26, 20 end, setCursorPos=function(x,y) py_pos(x,y) end, write=function(s) py_write(s) end,
  clearLine=function() py_clearline() end, clear=function() end, setBackgroundColour=function() end, setTextColour=function() end,
  setCursorBlink=function() end, isColour=function() return true end, setPaletteColour=function() end, nativePaletteColour=function() return 0 end }
fs = { exists=py_exists, isDir=py_isdir, makeDir=py_mkdir, list=py_list, delete=py_delete, move=py_move,
  combine=function(a,b) return (a:gsub("/$","")) .. "/" .. b end,
  open=function(p, mode)
    if mode == "r" then local s = py_read(p) return { readAll=function() return s end, close=function() end } end
    local parts = {} return { write=function(s) parts[#parts+1]=s end, close=function() py_writefile(p, table.concat(parts)) end }
  end }
local function ser(v)
  if type(v) == "table" then local out = {} for k, x in pairs(v) do out[#out+1] = "[" .. ser(k) .. "]=" .. ser(x) end return "{" .. table.concat(out, ",") .. "}" end
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end
textutils = { serialize=function(v) return ser(v) end, unserialize=function(s) return load("return " .. s)() end }
local function copy(v) return textutils.unserialize(textutils.serialize(v)) end
peripheral = { find=function(kind, fn) if fn then fn("top") end return {} end }
local queue = {}
rednet = { open=function() end, host=function() end, lookup=function() return 1 end,
  send=function(id, msg) local reply = SERVER_HANDLE(copy(msg)); reply.reqId = msg.reqId; queue[#queue+1] = copy(reply) end,
  receive=function() return 1, table.remove(queue, 1) end }
os.getComputerID = function() return 7 end
function printError(e) print("ERR", e) end
''')
srv = open("dbserver.lua").read().replace("\nmain()\n", "\nreturn handle\n")
g.SERVER_HANDLE = lua.execute(srv)
lua.execute(r'''
EVENTS = {
  {"key", keys.n}, {"key", keys.enter}, {"key", keys.down}, {"key", keys.down}, {"key", keys.enter}, {"key", keys.s},
  {"key", keys.enter}, {"key", keys.e}, {"key", keys.down}, {"key", keys.down}, {"key", keys.enter}, {"key", keys.s},
  {"key", keys.b}, {"key", keys.enter}, {"key", keys.d}, {"key", keys.y}, {"key", keys.q},
}
INPUTS = { "Acme Diesel", "Arne", "Steve" }
local step = 0
os.pullEvent = function()
  step = step + 1
  py_dump("before event " .. step)
  local ev = table.remove(EVENTS, 1)
  if not ev then error("Terminated", 0) end
  return table.unpack(ev)
end
read = function(_, _, _, default) return table.remove(INPUTS, 1) end
''')
app = open("dbapp.lua").read()
f = lua.eval("function(src) return load(src, 'dbapp') end")(app)
f("waiste", "companies", "name,owner,industry,location,contact,notes")
print(open(os.path.join(root, "data/waiste/companies.tbl")).read())
