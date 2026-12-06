-- web server: serves WML pages (see lib/page.lua) from /www on this computer.
--
--   /www/index.wml         the page "/"
--   /www/about.wml         "/about"
--   /www/shop/index.wml    "/shop"
--   /www/order.lua         "/order": runs on this server for every visit and returns the page
--
-- a .lua page gets: request (path, form, host, from), form (the fields a button sent), db() (a
-- WaisteDB client for the DB on this network), escape(text), and returns the page text. it runs
-- here, never on the visitor's computer. edit pages with "edit /www/index.wml" (ctrl+t first).
--
-- the domain comes from waiste.web.domain. add it on the DNS server, pointing to this base's
-- router (100.N.0.1), so the world can reach it.
local clock = require("clock")
local config = require("config")
local net = require("net")
local rpc = require("rpc")

local ROOT = config.get("waiste.web.root")
local domain = config.get("waiste.web.domain")
if not domain or domain == "" then
  domain = ("site-%d"):format(os.getComputerID())
  config.set("waiste.web.domain", domain)
end

local visits, errors = 0, 0
local recent = {}

local function note(text)
  recent[#recent + 1] = clock.date("%H:%M:%S") .. " " .. text
  if #recent > 100 then table.remove(recent, 1) end
  if waiste then waiste.info.summary = ("%s, %d visits"):format(domain, visits) end
  os.queueEvent("web_log")
end

-- example site on the first start
local function write(path, text)
  local f = fs.open(path, "w")
  f.write(text)
  f.close()
end

if not fs.exists(ROOT) then
  fs.makeDir(ROOT)
  write(fs.combine(ROOT, "index.wml"), ([[
!title %s
# %s
Welcome! This page is /www/index.wml on web server #%d.

## Pages
- [About](/about)
- [Guestbook](/guestbook), a page made by lua on the server

---
> edit the pages with: edit /www/index.wml
]]):format(domain, domain, os.getComputerID()))
  write(fs.combine(ROOT, "about.wml"), [[
!title About
# About
Pages are written in WML: headings, text, {lime}colours{/}, links, fields and buttons.

[Back home](/)
]])
  write(fs.combine(ROOT, "guestbook.lua"), [[
-- runs on the web server for every visit. form has the fields a button sent
local file = "/www-data/guestbook.txt"
if form and form.name and form.name ~= "" then
  local f = fs.open(file, "a")
  f.writeLine(("%s: %s"):format(escape(form.name), escape(form.text or "")))
  f.close()
end

local lines = { "!title Guestbook", "# Guestbook", "" }
if fs.exists(file) then
  local f = fs.open(file, "r")
  for line in f.readAll():gmatch("[^\n]+") do lines[#lines + 1] = "- " .. line end
  f.close()
else
  lines[#lines + 1] = "> nobody signed yet"
end
lines[#lines + 1] = ""
lines[#lines + 1] = "[input name: Your name]"
lines[#lines + 1] = "[input text: Message]"
lines[#lines + 1] = "[button Sign -> /guestbook]"
lines[#lines + 1] = ""
lines[#lines + 1] = "[Back home](/)"
return table.concat(lines, "\n")
]])
  if not fs.exists("/www-data") then fs.makeDir("/www-data") end
end

-- pages

-- markup characters in visitor text would become links or colours: escape them
local function escape(text)
  return (tostring(text or ""):gsub("[%[%]{}]", { ["["] = "(", ["]"] = ")", ["{"] = "(", ["}"] = ")" }):gsub("\n", " "))
end

local dbClient
local function db()
  if not dbClient then dbClient = assert(require("waistedb").connect()) end
  return dbClient
end

local function readFile(path)
  local f = fs.open(path, "r")
  local text = f.readAll()
  f.close()
  return text
end

-- "/shop/x" -> the file serving it
local function find(path)
  path = path:gsub("%?.*$", "")
  if path:find("..", 1, true) then return nil end
  local clean = fs.combine(ROOT, path)
  for _, candidate in ipairs({ clean .. ".wml", clean .. ".lua", fs.combine(clean, "index.wml"), fs.combine(clean, "index.lua") }) do
    if fs.exists(candidate) and not fs.isDir(candidate) then return candidate end
  end
end

local function render(request)
  local path = request.path or "/"
  local file = find(path)
  if not file then
    return { status = 404, body = ("!title Not found\n# Not found\n%s has no page %s\n\n[Home](/)"):format(domain, escape(path)) }
  end
  if file:sub(-4) == ".wml" then return { status = 200, body = readFile(file) } end
  local env = setmetatable({
    request = request, form = request.form or {}, db = db, escape = escape, clock = clock,
  }, { __index = _ENV })
  local fn, err = loadfile(file, nil, env)
  if not fn then return { status = 500, body = "!title Error\n# Page error\n" .. escape(err) } end
  local ok, body = pcall(fn)
  if not ok then
    errors = errors + 1
    note("error in " .. path .. ": " .. tostring(body))
    return { status = 500, body = "!title Error\n# Page error\n" .. escape(body) }
  end
  return { status = 200, body = tostring(body or "") }
end

-- screen

local function draw()
  local w, h = term.getSize()
  term.setBackgroundColour(colours.black)
  term.clear()
  term.setCursorPos(1, 1)
  term.setBackgroundColour(colours.lightBlue)
  term.setTextColour(colours.black)
  term.clearLine()
  term.write((" WEB SERVER  %s  #%d"):format(domain, os.getComputerID()):sub(1, w))
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.lightGrey)
  term.setCursorPos(1, 2)
  term.write((" %d visits, %d errors, pages in %s"):format(visits, errors, ROOT):sub(1, w))
  term.setCursorPos(1, 3)
  term.write((" DNS: add %s -> this base's router"):format(domain):sub(1, w))
  local first = math.max(1, #recent - (h - 5) + 1)
  local y = 5
  for i = first, #recent do
    term.setCursorPos(1, y)
    term.setTextColour(recent[i]:find("error", 1, true) and colours.orange or colours.white)
    term.write(recent[i]:sub(1, w))
    y = y + 1
  end
end

local function screen()
  draw()
  while true do
    local event = os.pullEvent()
    if event == "web_log" or event == "term_resize" then draw() end
  end
end

local function serve()
  rpc.serve(net.HTTP, domain, {
    get = function(msg)
      visits = visits + 1
      local result = render(msg)
      note(("#%s %s %s%s"):format(tostring(msg.from or "?"), tostring(msg.path), result.status,
        msg.form and " (form)" or ""))
      return result
    end,
  })
end

if not rednet.isOpen() then error("no modem: the web server needs a wired modem on the base's cable", 0) end
note("serving " .. domain .. " from " .. ROOT)
parallel.waitForAny(serve, screen)
