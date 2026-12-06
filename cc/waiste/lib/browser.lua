-- web browser for WML pages (see page.lua). addresses look like:
--   shop.waiste            a domain from the DNS server, its page "/"
--   shop.waiste/order      a page on it
--   100.2.0.1/             an address
--   #12/                   a computer id
--
-- how a page is fetched:
--   pocket with an ender or wireless modem: straight to the computer DNS names (a router)
--   computer on a LAN: a site in its own base directly on the cable, any other through its router
local net = require("net")
local page = require("page")
local rpc = require("rpc")

local M = {}

local function split(url)
  url = (url or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^waiste://", "")
  local host, path = url:match("^([^/]+)(/?.*)$")
  if not host then return nil end
  if path == "" then path = "/" end
  return host:lower(), path
end

-- a modem straight to the internet: rednet open on an ender / wireless modem
local function onInternet()
  local _, wireless = net.modems()
  for _, name in ipairs(wireless) do
    if rednet.isOpen(name) then return true end
  end
  return false
end

local function myBase()
  local address = settings.get("waiste.address")
  local _, n = rpc.parseAddress(address)
  return n
end

-- the start page: every site the DNS server knows
local function homePage()
  local lines = { "!title home", "# Waiste web", "> click the address bar to type an address", "" }
  local list, err = rpc.call(net.DNS, "dns", "list", {}, 6)
  if not list then
    lines[#lines + 1] = "{red}DNS server not reachable:{/} " .. tostring(err)
  elseif #list.domains == 0 then
    lines[#lines + 1] = "No sites yet. Add a domain on the DNS server."
  else
    lines[#lines + 1] = "## Sites"
    for _, d in ipairs(list.domains) do lines[#lines + 1] = ("- [%s](%s/) {grey}%s{/}"):format(d.name, d.name, d.address) end
  end
  return table.concat(lines, "\n")
end

-- returns the page text, or nil and an error
function M.fetch(url, form)
  local host, path = split(url)
  if not host then return nil, "not an address: " .. tostring(url) end
  if not rednet.isOpen() then return nil, "no modem" end
  if host == "home" then return homePage() end
  local target, address = tonumber(host:match("^#(%d+)$")), nil
  if not target then
    local r, err = rpc.call(net.DNS, "dns", "resolve", { name = host }, 6)
    if not r then return nil, "DNS: " .. tostring(err) end
    target, address = r.id, r.address
    if not target then return nil, host .. " points to " .. tostring(r.address) .. ", nobody has that address" end
  end
  local request = { path = path, form = form, host = host, from = os.getComputerID() }
  local data, err
  if onInternet() then
    data, err = rpc.callId(target, net.HTTP, "get", request, 8)
  else
    local a, n, _, d = rpc.parseAddress(address)
    local base = myBase()
    local here = base and n == base and (a == 10 or (a == 100 and d == 1))
    if here or not address then
      -- in this base: the web server is on our cable, found by its domain
      local server = (a == 10 and d ~= 1) and target or rednet.lookup(net.HTTP, host)
      if not server then return nil, "no web server for " .. host .. " on this network" end
      data, err = rpc.callId(server, net.HTTP, "get", request, 8)
    else
      local router = rednet.lookup(net.ROUTER)
      if not router then return nil, "no router on this network, the internet is out of reach" end
      request.to = target
      data, err = rpc.callId(router, net.HTTP, "get", request, 12)
    end
  end
  if not data then return nil, err end
  return data.body or "", nil, data.title
end

-- full screen browser. returns when the X is clicked
function M.run(start)
  local w, h = term.getSize()
  local url = start or "home"
  local history = {}
  local current, rows, hits, scroll, focus = nil, {}, {}, 0, nil
  local status = ""

  local function load(target, form, keep)
    if not keep and url then history[#history + 1] = url end
    url = target
    status = "loading " .. target .. "..."
    M.drawFrame()
    local text, err = M.fetch(target, form)
    current = page.parse(text or page.message("Can't open this page", err))
    if not current.title then current.title = target end
    rows = page.layout(current, w)
    scroll, focus = 0, nil
    status = text and (current.title or "") or "error"
  end

  -- a link relative to this site: "/x" -> "shop.waiste/x"
  local function resolve(link)
    if link:sub(1, 1) == "/" then
      local host = split(url)
      return (host or "") .. link
    end
    return link
  end

  function M.drawFrame()
    term.setCursorBlink(false)
    term.setCursorPos(1, 1)
    term.setBackgroundColour(colours.grey)
    term.setTextColour(colours.white)
    term.clearLine()
    term.write("<")
    term.setBackgroundColour(colours.lightGrey)
    term.setTextColour(colours.black)
    local shown = url or ""
    if #shown > w - 4 then shown = shown:sub(1, w - 5) .. "~" end
    term.setCursorPos(3, 1)
    term.write(shown .. (" "):rep(w - 4 - #shown))
    term.setBackgroundColour(colours.red)
    term.setTextColour(colours.white)
    term.setCursorPos(w, 1)
    term.write("x")
    hits = page.draw(term, rows, 2, h - 2, scroll, focus)
    term.setCursorPos(1, h)
    term.setBackgroundColour(colours.grey)
    term.setTextColour(colours.lightGrey)
    term.clearLine()
    term.write((" " .. status):sub(1, w))
  end

  local function askUrl()
    term.setCursorPos(3, 1)
    term.setBackgroundColour(colours.white)
    term.setTextColour(colours.black)
    term.write((" "):rep(w - 3))
    term.setCursorPos(3, 1)
    local typed = read(nil, nil, nil, "")
    if typed and typed ~= "" then load(typed) end
  end

  local function submit(target)
    load(resolve(target), page.form(current))
  end

  load(url, nil, true)
  while true do
    M.drawFrame()
    local event, a, b, c = os.pullEvent()
    if event == "mouse_click" then
      local x, y = b, c
      if y == 1 and x == w then return
      elseif y == 1 and x <= 2 then
        if #history > 0 then load(table.remove(history), nil, true) end
      elseif y == 1 then askUrl()
      else
        focus = nil
        for _, hit in ipairs(hits) do
          if hit.y == y and x >= hit.x1 and x <= hit.x2 then
            if hit.link then load(resolve(hit.link))
            elseif hit.widget.kind == "input" then focus = hit.widget
            elseif hit.widget.kind == "button" then submit(hit.widget.target) end
            break
          end
        end
      end
    elseif event == "mouse_scroll" then
      scroll = math.max(0, math.min(math.max(0, #rows - (h - 2)), scroll + a))
    elseif event == "char" and focus then
      focus.value = focus.value .. a
    elseif event == "key" and focus then
      -- while typing in a field only these keys do something (letters arrive as char events)
      if a == keys.backspace then focus.value = focus.value:sub(1, -2)
      elseif a == keys.enter or a == keys.tab then
        -- next field, or the first button after the last field
        local fields, nextField = current.fields, nil
        for i, f in ipairs(fields) do
          if f == focus then nextField = fields[i + 1] end
        end
        if nextField then focus = nextField
        else
          focus = nil
          for _, block in ipairs(current.blocks) do
            if block.kind == "button" then submit(block.target) break end
          end
        end
      end
    elseif event == "key" then
      if a == keys.up then scroll = math.max(0, scroll - 1)
      elseif a == keys.down then scroll = math.min(math.max(0, #rows - (h - 2)), scroll + 1)
      elseif a == keys.pageUp then scroll = math.max(0, scroll - (h - 3))
      elseif a == keys.pageDown then scroll = math.min(math.max(0, #rows - (h - 2)), scroll + (h - 3))
      elseif a == keys.backspace and #history > 0 then load(table.remove(history), nil, true)
      elseif a == keys.l or a == keys.f6 then askUrl()
      end
    end
  end
end

return M
