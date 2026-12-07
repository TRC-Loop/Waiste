-- what pocket apps get as the global `app`. store apps (cc/apps) and the built-in ones use it.
--
-- the screen: row 1 is the status bar, row 2 the navigation bar ("< Home" left, the title in the
-- middle, an optional action on the right). app.header draws both and returns w, h; the app's
-- own room starts at row 3.
--
-- colours: use app.C for the theme slots (C.bg, C.surface, C.raised, C.dim, C.text) and the normal
-- colours (colours.red ...) for accents. the theme sets the palette, so don't use colours.brown,
-- grey, lightGrey, black or white for anything else than their slot (they are the slots).
--
-- touch first: every action needs a button (app.button) or a tap on the screen. keys are extra.
local pui = require("pui")

local M = {}

-- ctx (from the OS): user, notify(title, text), dataDir
function M.new(title, ctx)
  ctx = ctx or {}
  local app = { title = title, ui = pui, C = pui.C }
  app.user = ctx.user or os.getComputerLabel() or ("#" .. os.getComputerID())
  app.colourful = pui.colourful
  app.colour = pui.col
  app.accent = pui.accent()

  function app.data(file)
    local dir = ctx.dataDir or "/appdata"
    if not fs.exists(dir) then fs.makeDir(dir) end
    return fs.combine(dir, file)
  end

  -- reads / writes a lua table in the app's data folder
  function app.load(file, default)
    local path = app.data(file)
    if not fs.exists(path) then return default end
    local f = fs.open(path, "r")
    local value = textutils.unserialize(f.readAll())
    f.close()
    if value == nil then return default end
    return value
  end

  function app.save(file, value)
    local f = fs.open(app.data(file), "w")
    f.write(textutils.serialize(value, { compact = true }))
    f.close()
  end

  -- status bar + navigation bar on the screen. opts: back (label, default "Home"), action (label),
  -- bg (colour of the whole screen, default C.bg). clears the screen and the buttons
  function app.header(text, opts)
    opts = opts or {}
    local t = term.current()
    local w, h = t.getSize()
    local bg = opts.bg or pui.C.bg
    t.setBackgroundColour(bg)
    t.clear()
    pui.clearButtons()
    pui.statusBar(t, bg)
    local back = "\171" .. (opts.back or "Home")
    pui.button(t, 1, 2, back, { style = "plain", id = "__close", bg = bg, w = #back })
    pui.centre(t, 2, pui.fit(text or title, w - 2 * (#back + 1)), pui.C.text, bg)
    if opts.action then
      pui.button(t, w - #opts.action + 1, 2, opts.action, { style = "plain", id = "__action", bg = bg, w = #opts.action })
    end
    t.setBackgroundColour(bg)
    t.setTextColour(pui.C.text)
    return w, h
  end
  app.bar = function(text) return app.header(text) end   -- apps from before keep working

  -- draws a button and remembers it for app.event. opts: see pui.button (w, h, id, style, colour, selected)
  function app.button(x, y, label, opts)
    return pui.button(term.current(), x, y, label, opts)
  end

  -- turns an event into an id: "close" for "< Home" or tab, "action" for the action, a button's
  -- id, or nil. redraws hovered buttons by itself
  function app.event(event, a, b, c)
    if event == "key" and a == keys.tab then return "close" end
    pui.hover(event, a, b, c)
    local id = pui.hit(event, a, b, c)
    if id == "__close" then return "close" end
    if id == "__action" then return "action" end
    return id
  end

  function app.isClose(event, a, b, c)
    if event == "key" and a == keys.tab then return true end
    local w = term.getSize()
    return event == "mouse_click" and c == 2 and b <= 6 and w > 0
  end

  function app.centre(y, text, fg, bg)
    local t = term.current()
    pui.centre(t, y, text, fg or pui.C.text, bg)
  end

  -- dialogs (all tap: buttons, Done / Cancel)
  function app.message(head, text) pui.alert(head, tostring(text or ""), { "OK" }) end
  function app.confirm(head, text, yes) return pui.alert(head, text, { yes or "OK", "Cancel" }) == 1 end
  function app.ask(head, label, default, hint, hidden) return pui.prompt(head, label, default, hidden, hint) end
  function app.choose(head, items)
    local rows = {}
    for _, item in ipairs(items) do
      rows[#rows + 1] = type(item) == "table" and item or { id = item, label = tostring(item) }
    end
    local id = pui.list({ title = head, back = true, backLabel = "Cancel", sections = { { rows = rows } } })
    if id == "back" then return nil end
    return id
  end
  function app.list(opts) return pui.list(opts) end
  function app.toast(text) pui.toast(text) end
  function app.notify(head, text) if ctx.notify then ctx.notify(head, text, title) end end
  -- a picture file (.nfp, CC paint format) as the home screen wallpaper. false outside the OS
  function app.setWallpaper(path)
    if not ctx.setWallpaper then return false end
    ctx.setWallpaper(path)
    return true
  end

  return app
end

-- runs a store app file with `app` set. returns ok, err
function M.run(path, title, ctx)
  local app = M.new(title, ctx)
  local env = setmetatable({ app = app, waiste = waiste, shell = shell }, { __index = _ENV })
  local fn, err = loadfile(path, nil, env)
  if not fn then return false, err end
  -- the app draws on a tee: dialogs and banners can put its screen back
  local old
  if not term.current().buffer then old = term.redirect(pui.tee(term.current())) end
  local ok, runErr = pcall(fn)
  if old then term.redirect(old) end
  term.setCursorBlink(false)
  pui.clearButtons()
  pui.hovered = nil
  pui.forget()
  if not ok and runErr ~= "Terminated" then return false, runErr end
  return true
end

return M
