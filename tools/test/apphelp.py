"""Runs one pocket store app (cc/apps/<id>.lua) on its own in the emulator, with the `app` API
from waiste/lib/appkit.lua, like the pocket OS would. Use from tests:

    from apphelp import run_app
    pocket = run_app(world, "mines")          # 26x20 advanced pocket, dark theme
    pocket.click(x, y); world.run(0.5); pocket.screen()
    # when the app returns: "APP DONE" (or "APP ERROR ...") is in pocket.logs
"""
import shutil

BOOT = '''package.path = "/waiste/lib/?.lua;" .. package.path
local pui = require("pui")
pui.applyTheme("%(theme)s", "blue")
local ok, err = require("appkit").run("/apps/%(id)s.lua", "%(id)s", {
  user = "Arne",
  notify = function(title, text) print("NOTIFY " .. tostring(title) .. ": " .. tostring(text)) end,
  setWallpaper = function(path) print("WALLPAPER " .. tostring(path)) end,
})
print(ok and "APP DONE" or ("APP ERROR " .. tostring(err)))
'''


def run_app(world, app_id, computer_id=50, width=26, height=20, theme="dark", wait=1):
    comp = world.computer(computer_id, width=width, height=height)
    shutil.copytree(world.github_root, comp.root, dirs_exist_ok=True)
    (comp.root / "prog.lua").write_text(BOOT % {"theme": theme, "id": app_id})
    comp.boot("prog.lua")
    world.run(wait)
    return comp


def find(comp, text, below=1):
    """(x, y) of the first character of text on the screen, 1-based, for comp.click.
    below: skip the rows above it (row 1 is the status bar with the time)."""
    for y, line in enumerate(comp.screen().splitlines(), 1):
        if y < below:
            continue
        x = line.find(text)
        if x >= 0:
            return x + 1, y
    raise AssertionError("%r not on the screen:\n%s" % (text, comp.screen()))


def tap(world, comp, text, dx=0, wait=0.3, below=2):
    x, y = find(comp, text, below)
    comp.click(x + dx, y)
    world.run(wait)
