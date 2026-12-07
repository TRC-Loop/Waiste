-- Convert: minecraft numbers. items <-> stacks / shulkers / double chests, overworld <-> nether,
-- ticks <-> real time, blocks <-> chunks / regions. a number pad on the screen, typing works too
local ui, C = app.ui, app.C

local CATS = {
  { id = "items", label = "Items", units = { "items", "stacks", "shulkers", "dbl chests" } },
  { id = "nether", label = "Nether", units = { "overworld", "nether" } },
  { id = "time", label = "Time", units = { "ticks", "real min", "MC days" } },
  { id = "dist", label = "Dist", units = { "blocks", "chunks", "regions" } },
}

local saved = app.load("convert", {})
local cat = tonumber(saved.cat) or 1
local units = type(saved.units) == "table" and saved.units or {}
local stack = saved.stack == 16 and 16 or 64
local value = type(saved.value) == "string" and saved.value or ""

local function number()
  local n = tonumber(value)
  return n or 0
end

-- 12 / 12.5 / 1.95 (two decimals at most)
local function fmt(x)
  if x ~= x or x == math.huge or x == -math.huge then return "?" end
  if math.abs(x - math.floor(x + 0.5)) < 1e-9 then return ("%.0f"):format(math.floor(x + 0.5)) end
  local s = ("%.2f"):format(x):gsub("0+$", ""):gsub("%.$", "")
  return s
end

-- 1000 items in boxes of `size` stacks: "0 +15 st +40"
local function boxes(total, size)
  local perBox = size * stack
  local n = math.floor(total / perBox)
  local rest = total - n * perBox
  local st = math.floor(rest / stack)
  local items = rest - st * stack
  local s = fmt(n)
  if st > 0 then s = s .. " +" .. fmt(st) .. " st" end
  if items > 0 then s = s .. " +" .. fmt(items) end
  return s
end

local function duration(seconds)
  if seconds < 60 then return fmt(seconds) .. "s" end
  local hours = math.floor(seconds / 3600)
  local mins = math.floor((seconds % 3600) / 60)
  local secs = seconds % 60
  if hours > 0 then return ("%dh %dm %ss"):format(hours, mins, fmt(secs)) end
  return ("%dm %ss"):format(mins, fmt(secs))
end

-- all results for the value: { { label, value }, ... }, and a footer line
local function results(catId, unit, n)
  if catId == "items" then
    local mult = ({ items = 1, stacks = stack, shulkers = 27 * stack, ["dbl chests"] = 54 * stack })[unit]
    local total = math.floor(math.abs(n) * mult + 1e-9)
    local st = math.floor(total / stack)
    local rest = total - st * stack
    return {
      { "Items", fmt(total) },
      { "Stacks", fmt(st) .. (rest > 0 and (" + " .. fmt(rest)) or "") },
      { "Shulkers", boxes(total, 27) },
      { "D.chests", boxes(total, 54) },
    }, "shulker 27 stacks, double chest 54"
  elseif catId == "nether" then
    if unit == "overworld" then
      return {
        { "Overworld", fmt(n) },
        { "Nether", fmt(n / 8) },
        { "Nether block", fmt(math.floor(n / 8)) },
      }, "same for x and z"
    end
    return {
      { "Nether", fmt(n) },
      { "Overworld", fmt(n * 8) },
    }, "same for x and z"
  elseif catId == "time" then
    local mult = ({ ticks = 1, ["real min"] = 1200, ["MC days"] = 24000 })[unit]
    local ticks = math.floor(math.abs(n) * mult + 0.5)
    local tod = ticks % 24000
    local hour = (math.floor(tod / 1000) + 6) % 24
    local minute = math.floor((tod % 1000) * 60 / 1000)
    return {
      { "Ticks", fmt(ticks) },
      { "Real time", duration(ticks / 20) },
      { "MC days", fmt(ticks / 24000) },
      { "Time of day", ("%02d:%02d"):format(hour, minute) },
    }, "20 ticks = 1 s, day = 20 min"
  else
    local mult = ({ blocks = 1, chunks = 16, regions = 512 })[unit]
    local blocks = n * mult
    return {
      { "Blocks", fmt(blocks) },
      { "Chunks", fmt(blocks / 16) },
      { "Regions", fmt(blocks / 512) },
      { "Chunk coord", fmt(math.floor(blocks / 16)) },
      { "Region coord", fmt(math.floor(blocks / 512)) },
    }, "chunk 16, region 512 blocks"
  end
end

local function save()
  app.save("convert", { cat = cat, units = units, stack = stack, value = value })
end

-- segmented control: labels side by side on one surface strip
local function segmented(y, labels, current, prefix, w)
  local total = 0
  for _, l in ipairs(labels) do total = total + #l end
  local room = w - 2
  local pad = math.max(0, math.floor((room - total) / #labels))
  local x = 2
  for i, l in ipairs(labels) do
    local bw = #l + pad
    if i == #labels then bw = room + 2 - x end
    app.button(x, y, l, { w = bw, id = prefix .. i, selected = i == current, style = "tinted" })
    x = x + bw
  end
end

local PAD = {
  { "7", "8", "9", "\171" },
  { "4", "5", "6", "C" },
  { "1", "2", "3", "\177" },
  { "0", "", ".", "00" },
}

local function draw()
  local w, h = app.header("Convert")
  local c = CATS[cat]
  local labels = {}
  for i, k in ipairs(CATS) do labels[i] = k.label end
  segmented(3, labels, cat, "cat", w)

  -- input card: unit (tap to change) + the value
  local unit = c.units[units[cat] or 1] or c.units[1]
  ui.fill(term, 2, 5, w - 2, 1, C.surface)
  local ul = unit .. " \16"
  app.button(2, 5, ul, { id = "unit", w = #ul + 2 })
  local shown = value == "" and "0" or value
  shown = ui.fit(shown, w - #ul - 6)
  ui.put(term, w - 1 - #shown, 5, shown, C.text, C.surface)
  if c.id == "items" then
    app.button(w - 9, 6, "stack " .. stack, { style = "plain", id = "stack", w = 9 })
  end

  local list, footer = results(c.id, unit, number())
  local y = 8
  for _, r in ipairs(list) do
    ui.fill(term, 2, y, w - 2, 1, C.surface)
    local label = ui.fit(r[1], w - 4)
    ui.put(term, 3, y, label, C.dim, C.surface)
    local v = ui.fit(r[2], math.max(1, w - 5 - #label))
    ui.put(term, w - 1 - #v, y, v, C.text, C.surface)
    y = y + 1
  end
  if footer and y < h - 8 then ui.put(term, 3, y, ui.fit(footer, w - 4), C.dim, C.bg) y = y + 1 end

  -- number pad at the bottom
  local top = math.max(y + 1, h - 7)
  local kh = math.max(1, math.floor((h - top + 2) / 4) - 1)
  local kw = math.min(9, math.floor((w - 5) / 4))
  local x0 = math.floor((w - (4 * kw + 3)) / 2) + 1
  for r, row in ipairs(PAD) do
    for col, k in ipairs(row) do
      if k ~= "" then
        local bw = kw
        if k == "0" then bw = 2 * kw + 1 end
        local style = (k:match("%d") and "key") or "tinted"
        app.button(x0 + (col - 1) * (kw + 1), top + (r - 1) * (kh + 1), k, { w = bw, h = kh, id = "k" .. k, style = style })
      end
    end
  end
  if top + 3 * (kh + 1) > h then
    -- tiny screens: no room for the pad, typing still works
  end
end

local function press(k)
  if k == "\171" then value = value:sub(1, -2)
  elseif k == "C" then value = ""
  elseif k == "\177" then
    if value:sub(1, 1) == "-" then value = value:sub(2) elseif value ~= "" then value = "-" .. value end
  elseif k == "." then
    if not value:find(".", 1, true) and #value < 12 then value = (value == "" and "0" or value) .. "." end
  elseif k:match("^%d+$") then
    if value == "0" then value = "" end
    if #value + #k <= 12 then value = value .. k end
  end
end

draw()
while true do
  local event, a, b, c = os.pullEvent()
  local id = app.event(event, a, b, c)
  local changed = false
  if id == "close" then save() return end
  if id and id:match("^cat%d$") then
    cat = tonumber(id:sub(4))
    changed = true
  elseif id == "unit" then
    local list = CATS[cat].units
    units[cat] = ((units[cat] or 1) % #list) + 1
    changed = true
  elseif id == "stack" then
    stack = stack == 64 and 16 or 64
    changed = true
  elseif id and id:sub(1, 1) == "k" then
    press(id:sub(2))
    changed = true
  elseif event == "char" then
    if a:match("%d") or a == "." then press(a) changed = true
    elseif a == "-" then press("\177") changed = true end
  elseif event == "key" then
    if a == keys.backspace then press("\171") changed = true
    elseif a == keys.delete then press("C") changed = true
    elseif a == keys.left or a == keys.right then
      cat = (cat + (a == keys.left and -2 or 0)) % #CATS + 1
      changed = true
    end
  end
  if changed then draw() end
end
