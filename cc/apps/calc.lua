-- Calc: a calculator. tap the keys or type, enter = result. no load(): its own little parser
local KEYS = {
  { "7", "8", "9", "/" },
  { "4", "5", "6", "*" },
  { "1", "2", "3", "-" },
  { "0", ".", "=", "+" },
  { "(", ")", "C", "<" },
}

-- expr := term {(+|-) term}, term := factor {(*|/) factor}, factor := [-] number | ( expr )
local function evaluate(text)
  local pos = 1
  local function peek() return text:sub(pos, pos) end
  local expr
  local function factor()
    if peek() == "-" then pos = pos + 1 return -factor() end
    if peek() == "(" then
      pos = pos + 1
      local v = expr()
      if peek() ~= ")" then error("missing )", 0) end
      pos = pos + 1
      return v
    end
    local num = text:match("^%d*%.?%d+", pos) or text:match("^%d+%.?", pos)
    if not num then error("bad input", 0) end
    pos = pos + #num
    return tonumber(num)
  end
  local function term()
    local v = factor()
    while peek() == "*" or peek() == "/" do
      local op = peek()
      pos = pos + 1
      local r = factor()
      if op == "/" and r == 0 then error("can't divide by 0", 0) end
      v = op == "*" and v * r or v / r
    end
    return v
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
  local ok, v = pcall(expr)
  if not ok then return nil, v end
  if pos <= #text then return nil, "bad input" end
  if v ~= v or v == math.huge or v == -math.huge then return nil, "too big" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return ("%d"):format(v) end
  return ("%.8g"):format(v)
end

local input, result, err = "", nil, nil
local spots = {}

local function press(k)
  if k == "C" then input, result, err = "", nil, nil
  elseif k == "<" then input = input:sub(1, -2)
  elseif k == "=" then
    if input ~= "" then
      result, err = evaluate(input)
      if result then input = result end
    end
  else
    if result and k:match("[%d%.%(]") then input = "" end
    result, err = nil, nil
    if #input < 40 then input = input .. k end
  end
end

while true do
  term.setBackgroundColour(colours.black)
  term.clear()
  local w, h = app.bar("Calc")
  local shown = input == "" and "0" or input
  if #shown > w - 2 then shown = shown:sub(-(w - 2)) end
  term.setCursorPos(w - #shown, 3)
  term.setTextColour(colours.white)
  term.write(shown)
  if err then
    term.setCursorPos(2, 4)
    term.setTextColour(app.colour(colours.red))
    term.write(err)
  end
  spots = {}
  local kw = math.floor((w - 1) / 4) - 1
  for r, row in ipairs(KEYS) do
    for c, k in ipairs(row) do
      local x, y = 2 + (c - 1) * (kw + 1), 5 + (r - 1) * 3
      local op = not k:match("[%d%.]")
      local bg = k == "=" and app.accent or (op and colours.grey or app.colour(colours.lightGrey))
      local fg = (k == "=" or not op) and colours.black or colours.white
      term.setBackgroundColour(bg)
      term.setTextColour(fg)
      for dy = 0, 1 do
        term.setCursorPos(x, y + dy)
        term.write((" "):rep(kw))
      end
      term.setCursorPos(x + math.floor((kw - 1) / 2), y)
      term.write(k)
      spots[#spots + 1] = { x = x, y = y, w = kw, k = k }
    end
  end
  local event, a, b, c = os.pullEvent()
  if app.isClose(event, a, b, c) then return end
  if event == "char" and a:match("[%d%.%+%-%*/%(%)=]") then press(a)
  elseif event == "char" and (a == "c" or a == "C") then press("C")
  elseif event == "key" and (a == keys.enter or a == keys.numPadEnter) then press("=")
  elseif event == "key" and a == keys.backspace then press("<")
  elseif event == "mouse_click" then
    for _, s in ipairs(spots) do
      if b >= s.x and b < s.x + s.w and c >= s.y and c <= s.y + 1 then press(s.k) end
    end
  end
end
