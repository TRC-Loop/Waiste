"""Tool apps of the pocket store: todo, convert, paint, calc, notes, timer (see apphelp.py)."""
import shutil

import pytest

from test_waiste import REPO, World
from apphelp import run_app, tap, find


@pytest.fixture
def world(tmp_path):
    # apps only need the files, not the manifest (other roles may be half-done meanwhile)
    root = tmp_path / "github"
    shutil.copytree(REPO / "cc", root)
    return World(tmp_path / "world", github_root=root)


def key_at(comp, label):
    """(x, y) of a keypad key: searches the screen from the bottom for ' label '."""
    lines = comp.screen().splitlines()
    for y in range(len(lines), 0, -1):
        x = lines[y - 1].find(" " + label + " ")
        if x >= 0:
            return x + 2, y
    raise AssertionError("%r not on the screen:\n%s" % (label, comp.screen()))


def press(world, comp, *labels, wait=0.2):
    for label in labels:
        x, y = key_at(comp, label)
        comp.click(x, y)
        world.run(wait)


def tap_last(world, comp, text, wait=0.3):
    """taps the lowest text on the screen that matches"""
    lines = comp.screen().splitlines()
    for y in range(len(lines), 0, -1):
        x = lines[y - 1].find(text)
        if x >= 0:
            comp.click(x + 1, y)
            world.run(wait)
            return
    raise AssertionError("%r not on the screen:\n%s" % (text, comp.screen()))


def tap_line(world, comp, text, wait=0.5):
    """taps the first line that is just text (alert buttons)"""
    for y, line in enumerate(comp.screen().splitlines(), 1):
        if line.strip(" \xb7") == text:
            comp.click(line.find(text) + 1, y)
            world.run(wait)
            return
    raise AssertionError("%r not on the screen:\n%s" % (text, comp.screen()))


def close(world, comp):
    tap(world, comp, "Home")
    world.run(0.5)
    assert "APP DONE" in comp.logs, (comp.logs, comp.screen())
    assert not any("APP ERROR" in line for line in comp.logs), comp.logs


def row(comp, label):
    """the screen line that holds label (below the nav bar and tabs)"""
    for line in comp.screen().splitlines()[3:]:
        if label in line:
            return line
    raise AssertionError("%r not on the screen:\n%s" % (label, comp.screen()))


# convert

def test_convert_items_by_taps(world):
    pocket = run_app(world, "convert")
    assert "Convert" in pocket.screen() and "Items" in pocket.screen(), pocket.screen()
    press(world, pocket, "1", "0", "0", "0")
    screen = pocket.screen()
    assert "1000" in screen, screen
    assert "15 + 40" in row(pocket, "Stacks"), screen
    assert "0 +15 st +40" in row(pocket, "Shulkers"), screen
    assert "0 +15 st +40" in row(pocket, "D.chests"), screen
    press(world, pocket, "«")                 # backspace -> 100
    assert "1 + 36" in row(pocket, "Stacks"), pocket.screen()
    # unit: stacks -> 100 stacks = 6400 items = 3 shulkers + 19 stacks
    tap(world, pocket, "items \u0010")
    assert "6400" in row(pocket, "Items"), pocket.screen()
    assert "3 +19 st" in row(pocket, "Shulkers"), pocket.screen()
    assert "1 +46 st" in row(pocket, "D.chests"), pocket.screen()
    # stack of 16
    tap(world, pocket, "stack 64")
    assert "1600" in row(pocket, "Items"), pocket.screen()
    close(world, pocket)


def test_convert_nether_time_distance(world):
    pocket = run_app(world, "convert")
    tap(world, pocket, "Nether")
    pocket.type("100")
    world.run(0.3)
    assert "12.5" in row(pocket, "Nether "), pocket.screen()
    assert "12" in row(pocket, "Nether block"), pocket.screen()
    press(world, pocket, "±")                 # -100 -> block -13
    assert "-13" in row(pocket, "Nether block"), pocket.screen()
    tap(world, pocket, "overworld")               # from nether: -100 * 8
    assert "-800" in row(pocket, "Overworld"), pocket.screen()

    tap(world, pocket, "Time")
    press(world, pocket, "C")
    pocket.type("24000")
    world.run(0.3)
    assert "20m 0s" in row(pocket, "Real time"), pocket.screen()
    assert "06:00" in row(pocket, "Time of day"), pocket.screen()
    press(world, pocket, "C")
    pocket.type("18000")
    world.run(0.3)
    assert "00:00" in row(pocket, "Time of day"), pocket.screen()
    assert "15m 0s" in row(pocket, "Real time"), pocket.screen()

    tap(world, pocket, "Dist")
    press(world, pocket, "C")
    pocket.type("1000")
    world.run(0.3)
    assert "62.5" in row(pocket, "Chunks"), pocket.screen()
    assert "1.95" in row(pocket, "Regions"), pocket.screen()
    assert "62" in row(pocket, "Chunk coord"), pocket.screen()
    close(world, pocket)


def test_convert_on_a_tablet(world):
    pocket = run_app(world, "convert", width=51, height=26)
    press(world, pocket, "5", "4")
    assert "54" in row(pocket, "Items"), pocket.screen()
    close(world, pocket)


# calc

def test_calc_typing_and_divide_by_zero(world):
    pocket = run_app(world, "calc")
    assert "Calc" in pocket.screen() and "Basic" in pocket.screen(), pocket.screen()
    pocket.type("2+3*4\n")
    world.run(0.3)
    assert "14" in pocket.screen(), pocket.screen()
    pocket.type("/0\n")
    world.run(0.3)
    assert "can't divide by 0" in pocket.screen(), pocket.screen()
    close(world, pocket)


def test_calc_by_taps(world):
    pocket = run_app(world, "calc")
    # (7 + 8) x 2 = 30 ; then ± and %
    press(world, pocket, "(", "7", "+", "8", ")", "×", "2", "=")
    assert row(pocket, "30").strip().endswith("30"), pocket.screen()
    assert "(7+8)×2 =" in pocket.screen(), pocket.screen()
    press(world, pocket, "±")
    assert "-30" in pocket.screen(), pocket.screen()
    press(world, pocket, "AC", "5", "0", "%", "×", "8", "=")
    assert row(pocket, "4").strip() == "4", pocket.screen()
    # 1 . 5 + 1 = 2.5, backspace
    press(world, pocket, "AC", "1", ".", "5", "+", "1", "9", "«", "=")
    assert "2.5" in pocket.screen(), pocket.screen()
    # sci page: sqrt 81 = 9, 2^10, sin 30
    tap(world, pocket, "Sci")
    press(world, pocket, "AC", "sqrt")
    tap(world, pocket, "Basic")
    press(world, pocket, "8", "1", "=")
    assert row(pocket, "sqrt(81) =") and row(pocket, "9").strip() == "9", pocket.screen()
    pocket.type("2^10\n")
    world.run(0.3)
    assert "1024" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Sci")
    press(world, pocket, "AC", "sin")
    pocket.type("30\n")
    world.run(0.3)
    assert "0.5" in pocket.screen(), pocket.screen()
    pocket.type("2pi\n")
    world.run(0.3)
    assert "6.28318" in pocket.screen(), pocket.screen()
    pocket.type("(2+3\n")                 # open bracket closes itself
    world.run(0.3)
    assert row(pocket, "5").strip() == "5", pocket.screen()
    close(world, pocket)


def test_calc_history_and_craft(world):
    pocket = run_app(world, "calc")
    pocket.type("6*7\n")
    world.run(0.3)
    press(world, pocket, "AC")
    assert "42" not in row(pocket, "AC"), pocket.screen()
    tap(world, pocket, "History")
    world.run(0.5)
    assert "6×7" in pocket.screen() and "= 42" in pocket.screen(), pocket.screen()
    tap(world, pocket, "6×7")
    world.run(0.3)
    assert "42" in pocket.screen() and "Basic" in pocket.screen(), pocket.screen()
    # the history is kept
    assert "42" in (pocket.root / "appdata" / "calc").read_text()

    tap(world, pocket, "Craft")
    # 64 needed, 4 per craft -> 16 crafts; 1000 needed with 9 per craft -> 112 crafts (1008, +8)
    assert "16" in row(pocket, "Crafts"), pocket.screen()
    press(world, pocket, "C", "1", "0", "0", "0")
    tap(world, pocket, "Made per craft")
    press(world, pocket, "C", "9")
    assert "112" in row(pocket, "Crafts"), pocket.screen()
    assert "1008 (+8)" in row(pocket, "You get"), pocket.screen()
    tap(world, pocket, "Uses per craft")
    press(world, pocket, "C", "2")
    assert "224" in row(pocket, "Ingredients"), pocket.screen()
    assert "3 st + 32" in row(pocket, "In stacks"), pocket.screen()
    close(world, pocket)


# timer

def test_timer_stopwatch_space_and_taps(world):
    pocket = run_app(world, "timer")
    assert "Stopwatch" in pocket.screen() and "00:00.0" in pocket.screen(), pocket.screen()
    pocket.key("space")
    world.run(3.05)
    assert "00:03" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Lap")
    assert "Lap 1" in pocket.screen(), pocket.screen()
    tap_last(world, pocket, "Stop")
    world.run(1)
    shown = pocket.screen()
    world.run(1)
    assert pocket.screen() == shown, "stopped"
    tap(world, pocket, "Reset")
    assert "00:00.0" in pocket.screen() and "Lap 1" not in pocket.screen(), pocket.screen()
    close(world, pocket)


def test_timer_countdown_notifies(world):
    pocket = run_app(world, "timer")
    tap(world, pocket, "Countdown")
    assert "01:00.0" in pocket.screen(), pocket.screen()
    tap(world, pocket, "-1m")                      # min 10 s
    assert "00:10.0" in pocket.screen(), pocket.screen()
    tap(world, pocket, "+10s")
    assert "00:20.0" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Start")
    world.run(5)
    assert "00:15" in pocket.screen() or "00:14" in pocket.screen(), pocket.screen()
    world.run(16)
    assert "time's up" in pocket.screen(), pocket.screen()
    assert any("NOTIFY Timer: time's up" in line for line in pocket.logs), pocket.logs
    tap_last(world, pocket, "Stop")
    assert "time's up" not in pocket.screen(), pocket.screen()
    close(world, pocket)


# notes

def test_notes_new_edit_delete(world):
    pocket = run_app(world, "notes")
    assert "Notes" in pocket.screen() and "New note" in pocket.screen(), pocket.screen()
    tap(world, pocket, "+ New note", wait=0.5)
    assert "Name" in pocket.screen().upper() or "NAME" in pocket.screen(), pocket.screen()
    pocket.type("shop\n")
    world.run(0.5)
    assert "shop" in pocket.screen() and "Delete" in pocket.screen(), pocket.screen()
    pocket.type("milk\neggs")
    world.run(0.3)
    assert "milk" in pocket.screen() and "eggs" in pocket.screen(), pocket.screen()
    # tap behind "milk": the cursor goes there, typing adds to that line
    x, y = find(pocket, "milk")
    pocket.click(x + 10, y)
    world.run(0.2)
    pocket.type("!")
    world.run(0.2)
    assert "milk!" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Done", wait=0.6)
    note = pocket.root / "appdata" / "notes" / "shop"
    assert note.read_text() == "milk!\neggs"
    assert "shop" in pocket.screen() and "milk!" in pocket.screen() and "1 note" in pocket.screen(), pocket.screen()
    # open again, delete
    tap(world, pocket, "shop", wait=0.5)
    assert "eggs" in pocket.screen(), pocket.screen()
    tap_last(world, pocket, "Delete", wait=0.6)
    tap_line(world, pocket, "Delete")
    assert not note.exists()
    assert "0 notes" in pocket.screen(), pocket.screen()
    close(world, pocket)


# todo

def test_todo_lists_items_tick_and_edit(world):
    pocket = run_app(world, "todo")
    screen = pocket.screen()
    assert "Todo" in screen and "Today" in screen and "Shopping" in screen, screen
    tap(world, pocket, "Shopping", wait=0.5)
    assert "nothing to do" in pocket.screen(), pocket.screen()
    for thing in ("milk", "bread", "eggs"):
        tap(world, pocket, "+ Add item", wait=0.5)
        pocket.type(thing + "\n")
        world.run(0.5)
    screen = pocket.screen()
    assert "3 open, 0 done" in screen, screen
    lines = [line.strip() for line in screen.splitlines()]
    assert lines.index("o milk") < lines.index("o bread") < lines.index("o eggs"), screen
    # tick milk: it moves to the bottom
    tap(world, pocket, "milk", wait=0.5)
    lines = [line.strip() for line in pocket.screen().splitlines()]
    assert "2 open, 1 done" in pocket.screen(), pocket.screen()
    assert lines.index("o bread") < lines.index("o eggs") < lines.index("\x07 milk"), pocket.screen()
    # untick: back up above the done ones (it is the last open one)
    tap(world, pocket, "milk", wait=0.5)
    assert "3 open, 0 done" in pocket.screen(), pocket.screen()
    # edit: delete bread, rename eggs
    tap(world, pocket, "Edit", wait=0.4)
    x, y = find(pocket, "bread")
    line = pocket.screen().splitlines()[y - 1]
    pocket.click(line.index("Delete") + 2, y)
    world.run(0.4)
    assert "bread" not in pocket.screen(), pocket.screen()
    tap(world, pocket, "eggs", wait=0.5)
    pocket.type(" x6\n")                           # the field starts with the old text
    world.run(0.5)
    assert "eggs x6" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Done", wait=0.4)
    # back to the lists: count badge
    tap(world, pocket, "Lists", wait=0.6)
    assert "2" in row(pocket, "Shopping"), pocket.screen()
    data = (pocket.root / "appdata" / "todo").read_text()
    assert "milk" in data and "bread" not in data
    close(world, pocket)


def test_todo_new_rename_delete_list(world):
    pocket = run_app(world, "todo")
    tap(world, pocket, "+ New list", wait=0.5)
    pocket.type("Base\n")
    world.run(0.6)
    assert "Base" in pocket.screen() and "+ Add item" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Edit", wait=0.4)
    tap(world, pocket, "Rename", wait=0.5)
    pocket.type("2\n")
    world.run(0.5)
    assert "Base2" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Delete list", wait=0.5)
    tap_line(world, pocket, "Delete")
    world.run(0.5)
    assert "Base2" not in pocket.screen() and "Today" in pocket.screen(), pocket.screen()
    close(world, pocket)


# paint

def cells(comp):
    rows, palette = comp.lua.globals()["__screenCells"](comp.native)
    return [rows[i + 1][3] for i in range(len(rows))], [palette[i + 1] for i in range(16)]


def test_paint_draw_fill_undo_save_wallpaper(world):
    pocket = run_app(world, "paint")
    screen = pocket.screen()
    assert "Paint" in screen and "Pen" in screen and "Fill" in screen and "File" in screen, screen
    bg, palette = cells(pocket)
    assert palette[15] == 0x111111, "the real colours while painting"
    assert bg[19][:16] == "0123456789abcdef", bg[19]
    # red pen: a dot and a dragged line
    pocket.click(15, 20)
    world.run(0.2)
    pocket.click(1, 4)
    world.run(0.1)
    pocket.click(3, 6)
    pocket.push("mouse_drag", 1, 8, 6)
    world.run(0.2)
    bg, _ = cells(pocket)
    assert bg[3][0] == "e" and bg[5][2:8] == "eeeeee", bg[3:6]
    # brush size 2
    tap(world, pocket, "x1")
    pocket.click(20, 10)
    world.run(0.2)
    bg, _ = cells(pocket)
    assert bg[9][19:21] == "ee" and bg[10][19:21] == "ee", bg[9:11]
    # fill blue fills the empty area, not the red pixels
    tap(world, pocket, "Fill")
    pocket.click(12, 20)
    world.run(0.2)
    pocket.click(10, 12)
    world.run(0.3)
    bg, _ = cells(pocket)
    assert bg[3][0] == "e" and bg[3][1] == "b" and bg[18][25] == "b", bg[3:19]
    # undo the fill
    tap(world, pocket, "Undo")
    bg, _ = cells(pocket)
    assert bg[3][1] == "f" and bg[3][0] == "e", bg[3]
    # eraser
    tap(world, pocket, "Rub")
    pocket.click(1, 4)
    world.run(0.2)
    bg, _ = cells(pocket)
    assert bg[3][0] == "f"
    # save as "pic": nfp file, one hex digit a pixel
    tap(world, pocket, "File", wait=0.5)
    tap(world, pocket, "Save as", wait=0.5)
    pocket.type("pic\n")
    world.run(1.5)
    nfp = (pocket.root / "appdata" / "paint" / "pic.nfp").read_text().split("\n")
    assert nfp[0] == "" and nfp[2] == "  eeeeee", nfp
    assert nfp[6] == " " * 19 + "ee" and nfp[7] == " " * 19 + "ee", nfp
    assert "pic" in pocket.screen(), pocket.screen()
    tap(world, pocket, "File", wait=0.5)
    tap(world, pocket, "Set as wallpaper", wait=0.5)
    world.run(1.5)
    assert any("WALLPAPER /appdata/paint/pic.nfp" in line for line in pocket.logs), pocket.logs
    close(world, pocket)
    _, palette = cells(pocket)
    assert palette[15] == 0x000000, "the theme again after Paint"


def test_paint_opens_cc_paint_files(world):
    pocket = run_app(world, "paint")
    folder = pocket.root / "appdata" / "paint"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "flag.nfp").write_text("bbb\n  e\n\n4\n")
    tap(world, pocket, "File", wait=0.5)
    tap(world, pocket, "Open", wait=0.5)
    tap(world, pocket, "flag", wait=0.6)
    bg, _ = cells(pocket)
    assert bg[3][:3] == "bbb" and bg[4][2] == "e" and bg[6][0] == "4", bg[3:7]
    assert "flag" in pocket.screen(), pocket.screen()
    # a change makes it unsaved: closing asks
    pocket.click(10, 10)
    world.run(0.2)
    tap(world, pocket, "Home", wait=0.5)
    tap_line(world, pocket, "Close")
    assert "APP DONE" in pocket.logs, (pocket.logs, pocket.screen())


# every tool app: tablet size and the light theme, a few taps, closes cleanly

@pytest.mark.parametrize("app_id,title,taps", [
    ("todo", "Todo", ["Today"]),
    ("convert", "Convert", ["Time", "Dist"]),
    ("paint", "Paint", ["Fill", "x1"]),
    ("calc", "Calc", ["Sci", "Craft", "Basic"]),
    ("notes", "Notes", []),
    ("timer", "Timer", ["Countdown", "+1m"]),
])
def test_tool_apps_on_a_tablet_in_light_theme(world, app_id, title, taps):
    pocket = run_app(world, app_id, width=51, height=26, theme="light")
    assert title in pocket.screen(), pocket.screen()
    for text in taps:
        tap(world, pocket, text, wait=0.6)
    if app_id == "todo":
        tap(world, pocket, "Lists", wait=0.6)
    tap(world, pocket, "Home", wait=0.6)
    assert "APP DONE" in pocket.logs, (pocket.logs, pocket.screen())
    assert not any("APP ERROR" in line for line in pocket.logs), pocket.logs
