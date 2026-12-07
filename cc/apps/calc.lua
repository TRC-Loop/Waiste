-- Calc: big keys, a Sci page (roots, powers, trig in degrees, logs) and a Craft page (how many
-- crafts for N items). tap the keys or type, enter = result. no load(): its own little parser
local ui, C = app.ui, app.C

-- the parser. expr := term {(+|-) term}, term := unary {(*|/|implicit) unary},
-- unary := (-|+) unary | power, power := postfix [^ unary], postfix := primary {%},
-- primary := number | ( expr ) | function unary | pi | e
local FUNCS = {
  sqrt = function(v)
    if v < 0 then error("no root of < 0", 0) end
    return math.sqrt(v)
  end,
  sin = function(v) return math.sin(math.rad(v)) end,
  cos = function(v) return math.cos(math.rad(v)) end,
  tan = function(v) return math.tan(math.rad(v)) end,
  log = function(v)
    if v <= 0 then error("log needs > 0", 0) end
    return math.log(v) / math.log(10)
  end,
  ln = function(v)
    if v <= 0 then error("ln needs > 0", 0) end
    return math.log(v)
  end,
}
local NAMES = { "sqrt", "sin", "cos", "tan", "log", "ln", "pi", "e" }

-- close open brackets, like a pocket calculator does
local function closed(text)
  local open = select(2, text:gsub("%(", "")) - select(2, text:gsub("%)", ""))
  if open > 0 then text = text .. (")"):rep(open) end
  return text
end

local function evaluate(text)
  text = closed(text)
  local pos = 1
  local function peek() return text:sub(pos, pos) end
  local function name()
    for _, n in ipairs(NAMES) do
      if text:sub(pos, pos + #n - 1) == n then return n end
    end
  end
  local expr, unary
  local function primary()
    local c = peek()
    if c == "(" then
      pos = pos + 1
      local v = expr()
      if peek() ~= ")" then error("missing )", 0) end
      pos = pos + 1
      return v
    end
    local n = name()
    if n then
      pos = pos + #n
      if n == "pi" then return math.pi end
      if n == "e" then return math.exp(1) end
      return FUNCS[n](unary())
    end
    local num = text:match("^%d*%.?%d+[eE][%+%-]?%d+", pos) or text:match("^%d*%.?%d+", pos) or text:match("^%d+%.?", pos)
    if not num then error("bad input", 0) end
    pos = pos + #num
    return tonumber(num)
  end
  local function postfix()
    local v = primary()
    while peek() == "%" do pos = pos + 1 v = v / 100 end
    return v
  end
  local function power()
    local v = postfix()
    if peek() == "^" then
      pos = pos + 1
      v = v ^ unary()
    end
    return v
  end
  function unary()
    if peek() == "-" then pos = pos + 1 return -unary() end
    if peek() == "+" then pos = pos + 1 return unary() end
    return power()
  end
  local function term()
    local v = unary()
    while true do
      local op = peek()
      if op == "*" or op == "/" then
        pos = pos + 1
        local r = unary()
        if op == "/" and r == 0 then error("can't divide by 0", 0) end
        v = op == "*" and v * r or v / r
      elseif op == "(" or op:match("[%d%.]") or name() then
        v = v * unary()       -- 2pi, 3(4+1)
      else
        return v
      end
    end
  end
  function expr()
    local v = term()
    while peek() == "+" or peek() == "-" do
      local op = peek()
      pos = pos + 1
      v = op == "+" and v + term() or v - term()
    end
    return v
  end
  if text == "" then return nil, "bad input" end
  local ok, v = pcall(expr)
  if not ok then return nil, v end
  if pos <= #text then return nil, "bad input" end
  if v ~= v then return nil, "not a number" end
  if v == math.huge or v == -math.huge or math.abs(v) >= 1e15 then return nil, "too big" end
  if math.abs(v) < 1e-12 then v = 0 end
  if v == math.floor(v) then return ("%d"):format(v) end
  local s = ("%.10f"):format(v):gsub("0+$", ""):gsub("%.$", "")
  if s == "0" or s == "-0" then s = ("%.10g"):format(v) end
  return s
end

local function pretty(s)
  return (s:gsub("%*", "\215"):gsub("/", "\247"))
end

-- state
local saved = app.load("calc", {})
local history = type(saved.history) == "table" and saved.history or {}
local craft = type(saved.craft) == "table" and saved.craft or {}
craft.need, craft.makes, craft.uses = craft.need or "64", craft.makes or "4", craft.uses or "1"
local field = "need"
local page = saved.page or "basic"
local input, isResult, err, lastExpr, ans = "", false, nil, nil, nil

local function save()
  app.save("calc", { history = history, craft = craft, page = page })
end

local function evalNow()
  if input == "" then return end
  local r, e = evaluate(input)
  if r then
    input = closed(input)
    table.insert(history, 1, { expr = input, result = r })
    while #history > 20 do table.remove(history) end
    save()
    lastExpr = pretty(input) .. " ="
    input, isResult, err, ans = r, true, nil, r
  else
    err = e
  end
end

local function insert(token, operator)
  if isResult and not operator then input = "" end
  isResult, err = false, nil
  if #input + #token <= 60 then input = input .. token end
end

local function negate()
  isResult, err = false, nil
  if input == "" then input = "-" return end
  if input:match("^%-?[%d%.]+$") then
    input = input:sub(1, 1) == "-" and input:sub(2) or "-" .. input
    return
  end
  local s = input:find("[%d%.]+$")
  if not s then input = input .. "(-" return end
  if input:sub(s - 2, s - 1) == "(-" then input = input:sub(1, s - 3) .. input:sub(s)
  else input = input:sub(1, s - 1) .. "(-" .. input:sub(s) end
end

local function backspace()
  isResult, err = false, nil
  for _, n in ipairs(NAMES) do
    local with = n .. "("
    if input:sub(-#with) == with then input = input:sub(1, -#with - 1) return end
  end
  for _, n in ipairs({ "pi" }) do
    if input:sub(-#n) == n then input = input:sub(1, -#n - 1) return end
  end
  input = input:sub(1, -2)
end

local function press(k)
  if k == "AC" then
    if input == "" then lastExpr = nil end
    input, isResult, err = "", false, nil
  elseif k == "back" then backspace()
  elseif k == "=" then evalNow()
  elseif k == "neg" then negate()
  elseif k == "ans" then
    if ans then insert(ans:sub(1, 1) == "-" and "(" .. ans .. ")" or ans) end
  elseif k == "^2" or k == "%" then insert(k, true)
  elseif k:match("^[%+%-%*/%^]$") then insert(k, true)
  else insert(k) end
end

-- craft page numbers
local function num(s) return tonumber(s) or 0 end
local function craftResults()
  local need, makes, uses = num(craft.need), math.max(1, num(craft.makes)), num(craft.uses)
  local crafts = math.ceil(need / makes)
  local got = crafts * makes
  local ingredients = crafts * uses
  local st = math.floor(ingredients / 64)
  local rest = ingredients - st * 64
  local stacks = st .. " st" .. (rest > 0 and (" + " .. rest) or "")
  return {
    { "Crafts", tostring(crafts) },
    { "You get", got .. (got > need and (" (+" .. (got - need) .. ")") or "") },
    { "Ingredients", tostring(ingredients) },
    { "In stacks", stacks },
  }
end

-- keys: { id, label, style, span }
local BASIC = {
  { { "AC", "AC", "danger" }, { "(", "(", "tinted" }, { ")", ")", "tinted" }, { "%", "%", "tinted" }, { "/", "\247", "op" } },
  { { "7" }, { "8" }, { "9" }, { "back", "\171", "tinted" }, { "*", "\215", "op" } },
  { { "4" }, { "5" }, { "6" }, { "neg", "\177", "tinted" }, { "-", "-", "op" } },
  { { "1" }, { "2" }, { "3" }, { "ans", "ans", "tinted" }, { "+", "+", "op" } },
  { { "0", "0", "key", 2 }, { ".", "." }, { "=", "=", "eq", 2 } },
}
local SCI = {
  { { "sqrt(", "sqrt", "tinted" }, { "^2", "x\178", "tinted" }, { "^", "x^y", "op" }, { "(", "(", "tinted" } },
  { { "sin(", "sin", "tinted" }, { "cos(", "cos", "tinted" }, { "tan(", "tan", "tinted" }, { ")", ")", "tinted" } },
  { { "log(", "log", "tinted" }, { "ln(", "ln", "tinted" }, { "pi", "pi", "tinted" }, { "e", "e", "tinted" } },
  { { "back", "\171", "tinted" }, { "AC", "AC", "danger" }, { "ans", "ans", "tinted" }, { "=", "=", "eq" } },
}
local CRAFT = {
  { { "7" }, { "8" }, { "9" }, { "back", "\171", "tinted" } },
  { { "4" }, { "5" }, { "6" }, { "AC", "C", "danger" } },
  { { "1" }, { "2" }, { "3" }, { "0" } },
}

local function keypad(rows, top, w, h)
  local cols = 0
  for _, k in ipairs(rows[1]) do cols = cols + (k[4] or 1) end
  local kh = math.max(1, math.floor((h - top + 2) / #rows) - 1)
  local kw = math.max(3, math.min(9, math.floor((w - 1 - cols) / cols)))
  local x0 = math.floor((w - (cols * kw + cols - 1)) / 2) + 1
  for r, row in ipairs(rows) do
    local col = 0
    for _, k in ipairs(row) do
      local span = k[4] or 1
      local style, colour = k[3] or "key", nil
      if style == "op" then style, colour = "filled", app.colour(colours.orange)
      elseif style == "eq" then style = "filled" end
      app.button(x0 + col * (kw + 1), top + (r - 1) * (kh + 1), k[2] or k[1], {
        id = "k:" .. k[1], w = span * kw + span - 1, h = kh, style = style, colour = colour })
      col = col + span
    end
  end
end

local function segmented(y, labels, ids, current, w)
  local total = 0
  for _, l in ipairs(labels) do total = total + #l end
  local room = w - 2
  local pad = math.max(0, math.floor((room - total) / #labels))
  local x = 2
  for i, l in ipairs(labels) do
    local bw = i == #labels and (room + 2 - x) or (#l + pad)
    app.button(x, y, l, { w = bw, id = "tab:" .. ids[i], selected = ids[i] == current })
    x = x + bw
  end
end

local function draw()
  local w, h = app.header("Calc", { action = "History" })
  segmented(3, { "Basic", "Sci", "Craft" }, { "basic", "sci", "craft" }, page, w)
  if page == "craft" then
    local fields = { { "need", "Items needed" }, { "makes", "Made per craft" }, { "uses", "Uses per craft" } }
    for i, f in ipairs(fields) do
      local v = craft[f[1]] == "" and "0" or craft[f[1]]
      local label = ui.fit(f[2], w - 6 - #v)
      local text = " " .. label .. (" "):rep(math.max(1, w - 4 - #label - #v)) .. v .. " "
      app.button(2, 4 + i, text, { w = w - 2, id = "field:" .. f[1], style = "key", selected = field == f[1] })
    end
    local y = 9
    for _, r in ipairs(craftResults()) do
      ui.fill(term, 2, y, w - 2, 1, C.surface)
      ui.put(term, 3, y, r[1], C.dim, C.surface)
      local v = ui.fit(r[2], w - 5 - #r[1])
      ui.put(term, w - 1 - #v, y, v, C.text, C.surface)
      y = y + 1
    end
    keypad(CRAFT, math.max(y + 1, h - 5), w, h)
    return
  end
  -- display: last sum (or the error) small, the number big below
  local small = err or lastExpr or (page == "sci" and "angles in degrees" or "")
  small = ui.fit(small, w - 2)
  ui.put(term, w - #small, 4, small, err and app.colour(colours.red) or C.dim, C.bg)
  local shown = input == "" and "0" or pretty(input)
  if #shown > w - 2 then shown = "\171" .. shown:sub(-(w - 3)) end
  ui.put(term, w - #shown, 5, shown, C.text, C.bg)
  keypad(page == "sci" and SCI or BASIC, 7, w, h)
end

local function showHistory()
  local rows = {}
  for i, entry in ipairs(history) do
    rows[#rows + 1] = { id = i, label = pretty(entry.expr), detail = "= " .. entry.result }
  end
  ui.forget()
  local id = app.list({ title = "History", back = true, backLabel = "Calc", action = #history > 0 and "Clear" or nil,
    sections = { { rows = rows, footer = #rows > 0 and "tap to use the result" or nil } }, empty = "no sums yet" })
  ui.last = nil
  ui.forget()
  if id == "action" then
    history = {}
    save()
  elseif type(id) == "number" and history[id] then
    input, isResult, err, ans = history[id].result, true, nil, history[id].result
    lastExpr = pretty(history[id].expr) .. " ="
  end
end

local function craftKey(k)
  local v = craft[field]
  if k == "back" then v = v:sub(1, -2)
  elseif k == "AC" then v = ""
  elseif k:match("^%d$") and #v < 7 then
    if v == "0" then v = "" end
    v = v .. k
  end
  craft[field] = v
end

local FIELDS = { "need", "makes", "uses" }

draw()
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  local redraw = true
  if id == "close" then save() return
  elseif id == "action" then showHistory()
  elseif id and id:sub(1, 4) == "tab:" then page = id:sub(5)
  elseif id and id:sub(1, 6) == "field:" then field = id:sub(7)
  elseif id and id:sub(1, 2) == "k:" then
    if page == "craft" then craftKey(id:sub(3)) else press(id:sub(3)) end
  elseif event == "char" and page == "craft" then
    if a:match("%d") then craftKey(a) else redraw = false end
  elseif event == "char" then
    if a:match("[%d%.%+%-%*/%(%)%^%%]") then press(a)
    elseif a == "=" then press("=")
    elseif a == "x" then press("*")
    elseif a:match("%a") then insert(a:lower())     -- sin, pi ... typed
    else redraw = false end
  elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then
    if page == "craft" then
      for i, f in ipairs(FIELDS) do if f == field then field = FIELDS[i % #FIELDS + 1] break end end
    else press("=") end
  elseif event == "key" and a == keys.delete then
    if page == "craft" then craftKey("AC") else press("AC") end
  elseif event == "key" and a == keys.backspace then
    if page == "craft" then craftKey("back") else press("back") end
  else
    redraw = false
  end
  if redraw then draw() end
end
