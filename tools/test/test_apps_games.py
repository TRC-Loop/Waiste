"""The game apps on their own (see apphelp.py): Mines, Merge, Drop, Paddle, Worm."""
import re

import pytest

from test_waiste import world, github  # noqa: F401  (fixtures)
from apphelp import run_app, tap, find

SURFACE, RAISED, BG = "7", "c", "f"     # blit colours of the theme slots grey, brown, black


def cells(comp):
    """rows of (text, fg, bg) blit strings of the screen."""
    rows, _ = comp.lua.globals()["__screenCells"](comp.native)
    return [tuple(rows[i + 1][j + 1] for j in range(3)) for i in range(len(rows))]


def no_error(comp):
    assert not any("APP ERROR" in line or "CRASH" in line for line in comp.logs), (comp.logs, comp.screen())


def closes(world, comp):
    tap(world, comp, "Home")
    world.run(0.5)
    assert "APP DONE" in comp.logs, (comp.logs, comp.screen())
    no_error(comp)


def line(comp, y):
    return comp.screen().split("\n")[y - 1]


# mines: Small is 8x8 cells of 2 characters, centred on the 26x20 pocket

MX, MY = 6, 7    # first column / row of the Small board


def mines_hidden(comp):
    """(x, y) of the hidden (not flagged) cells of the Small board."""
    out = []
    rows = cells(comp)
    for r in range(8):
        text, _, bg = rows[MY + r - 1]
        for c in range(8):
            x = MX + 2 * c
            if bg[x - 1] in (SURFACE, RAISED) and text[x - 1:x + 1] == "  ":
                out.append((x, MY + r))
    return out


def start_mines(world):
    pocket = run_app(world, "mines")
    screen = pocket.screen()
    assert "Mines" in screen and "Play" in screen and "Small" in screen and "Large" in screen, screen
    tap(world, pocket, "Play")
    assert "8x8" in pocket.screen() and "\x04 10" in pocket.screen(), pocket.screen()
    return pocket


def test_mines_first_dig_is_safe_and_opens_cells(world):
    pocket = start_mines(world)
    assert len(mines_hidden(pocket)) == 64
    pocket.click(MX + 8, MY + 4)
    world.run(2)
    screen = pocket.screen()
    assert "Boom" not in screen, screen
    # the first dig keeps its neighbours free of mines too, so at least 9 cells open
    assert len(mines_hidden(pocket)) <= 64 - 9, screen
    no_error(pocket)
    closes(world, pocket)


def test_mines_flags_count_down(world):
    pocket = start_mines(world)
    tap(world, pocket, "Flag")
    pocket.click(MX, MY)
    world.run(0.3)
    assert "\x04 9" in pocket.screen(), pocket.screen()
    pocket.click(MX, MY)                         # again: the flag goes
    world.run(0.3)
    assert "\x04 10" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Dig")
    pocket.push("mouse_click", 2, MX + 2, MY)    # right click flags in Dig mode too
    world.run(0.3)
    assert "\x04 9" in pocket.screen(), pocket.screen()
    pocket.click(MX + 2, MY)                     # digging a flagged cell does nothing
    world.run(0.3)
    assert "Boom" not in pocket.screen() and "\x04 9" in pocket.screen()
    no_error(pocket)


def test_mines_digging_everything_ends_with_a_card(world):
    pocket = start_mines(world)
    for _ in range(64):
        hidden = mines_hidden(pocket)
        if not hidden or "New game" in pocket.screen():
            break
        pocket.click(*hidden[len(hidden) // 2])
        world.run(1)
    screen = pocket.screen()
    assert ("Boom!" in screen or "Field cleared" in screen) and "time 0:" in screen, screen
    tap(world, pocket, "Look")                   # the card goes, the board stays
    assert "New game" not in pocket.screen() and "8x8" in pocket.screen()
    tap(world, pocket, "New")                    # back to the sizes
    tap(world, pocket, "Medium")
    assert "10x11, 16 mines" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Play")
    assert "10x11" in pocket.screen() and "\x04 16" in pocket.screen(), pocket.screen()
    closes(world, pocket)
    assert "medium" in (pocket.root / "appdata" / "mines").read_text()


# merge: 4x4 board on rows 5..15

def merge_board(comp):
    """the numbers on the board, row by row (rows 5..15 of the screen)."""
    lines = comp.screen().split("\n")[4:15]
    return [int(n) for l in lines for n in re.findall(r"\d+", l)]


def merge_score(comp):
    return int(re.search(r"Score (\d+)", comp.screen()).group(1))


def start_merge(world):
    pocket = run_app(world, "merge")
    assert "Merge" in pocket.screen() and "Play" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Play")
    return pocket


def test_merge_starts_with_two_cards_and_moves_keep_the_sum(world):
    pocket = start_merge(world)
    board = merge_board(pocket)
    assert len(board) == 2 and all(v in (2, 4) for v in board), pocket.screen()
    assert merge_score(pocket) == 0
    arrows = ["\x11", "\x18", "\x19", "\x10"]
    moved = 0
    for i in range(24):
        before, score = merge_board(pocket), merge_score(pocket)
        tap(world, pocket, arrows[i % 4], wait=0.5)
        after, new_score = merge_board(pocket), merge_score(pocket)
        if after == before and new_score == score:
            continue        # nothing could move that way
        moved += 1
        # the cards keep their sum, plus the new 2 or 4
        assert sum(after) - sum(before) in (2, 4), (before, after)
        # merging shows in the score: the points are the values of the new cards
        merges = len(before) + 1 - len(after)
        assert (new_score > score) == (merges > 0), (before, after, score, new_score)
        assert new_score >= score
        if "No moves" in pocket.screen():
            break
    assert moved >= 4
    no_error(pocket)
    closes(world, pocket)


def test_merge_undo_and_swipe(world):
    pocket = start_merge(world)
    start_screen = pocket.screen().split("\n")[4:15]
    # a swipe on the board: click, then drag far enough
    for (dx, dy) in [(8, 0), (-8, 0), (0, 4), (0, -4)]:
        pocket.click(13, 10)
        pocket.push("mouse_drag", 1, 13 + dx, 10 + dy)
        pocket.push("mouse_up", 1, 13 + dx, 10 + dy)
        world.run(0.5)
        if pocket.screen().split("\n")[4:15] != start_screen:
            break
    assert pocket.screen().split("\n")[4:15] != start_screen, pocket.screen()
    assert len(merge_board(pocket)) >= 2
    tap(world, pocket, "Undo")
    assert pocket.screen().split("\n")[4:15] == start_screen, pocket.screen()
    tap(world, pocket, "New")
    assert len(merge_board(pocket)) == 2 and merge_score(pocket) == 0
    no_error(pocket)


# drop: an 8 wide well (2 characters a block) on rows 3..17, buttons on rows 19..20

def start_drop(world, game=None):
    pocket = run_app(world, "drop")
    if game:
        (pocket.root / "appdata").mkdir(exist_ok=True)
        (pocket.root / "appdata" / "drop.game").write_text(game)
        tap(world, pocket, "Home")              # leave and come back: the start screen reads it
        world.run(0.5)
        pocket.logs.clear()
        pocket.boot("prog.lua")
        world.run(1)
        assert "Resume" in pocket.screen(), pocket.screen()
        tap(world, pocket, "Resume")
    else:
        assert "Drop" in pocket.screen() and "Play" in pocket.screen(), pocket.screen()
        tap(world, pocket, "Play")
    assert "Next" in pocket.screen() and "Score" in pocket.screen(), pocket.screen()
    return pocket


def drop_value(comp, label):
    lines = comp.screen().split("\n")
    for i, l in enumerate(lines):
        if l.rstrip().endswith(label):
            return int(lines[i + 1].split()[-1])
    raise AssertionError(comp.screen())


def test_drop_pieces_fall_and_stack_until_the_well_is_full(world):
    pocket = start_drop(world)
    well = [row[2][1:17] for row in cells(pocket)[2:17]]
    world.run(2)
    assert [row[2][1:17] for row in cells(pocket)[2:17]] != well     # the piece fell
    tap(world, pocket, "Pause")
    assert "Paused" in pocket.screen()
    frozen = pocket.screen()
    world.run(2)
    assert pocket.screen() == frozen
    tap(world, pocket, "Resume")
    for _ in range(40):
        if "game over" in pocket.screen():
            break
        pocket.click(23, 19)                     # Drop
        world.run(0.3)
    screen = pocket.screen()
    assert "game over" in screen and "Again" in screen, screen
    assert int(re.search(r"score (\d+)", screen).group(1)) > 0, screen
    tap(world, pocket, "Again")
    assert "game over" not in pocket.screen() and drop_value(pocket, "Score") == 0
    no_error(pocket)
    closes(world, pocket)


def test_drop_full_row_clears(world):
    # the bottom row is full but for columns 3..5, where the next piece (a bar of 3) lands
    row = ",".join("[%d]=2048" % x for x in (1, 2, 6, 7, 8))
    game = "{wh=15,grid={[14]={[1]=16},[15]={%s}},kind=1,next=4,score=0,lines=0}" % row
    pocket = start_drop(world, game)
    assert drop_value(pocket, "Lines") == 0
    pocket.click(23, 19)                         # Drop
    world.run(1)
    assert drop_value(pocket, "Lines") == 1, pocket.screen()
    assert drop_value(pocket, "Score") >= 10
    # the row above came down: its (yellow) block is on the bottom row now
    bottom = cells(pocket)[16][2][1:17]
    assert bottom[:2] == "44" and bottom.count(BG) + bottom.count(SURFACE) >= 12, bottom
    no_error(pocket)


def test_drop_buttons_move_and_turn(world):
    pocket = start_drop(world)
    tap(world, pocket, "Pause")
    tap(world, pocket, "Resume")

    def piece():
        rows = cells(pocket)[2:17]
        return {(x, y) for y, r in enumerate(rows) for x, ch in enumerate(r[2][1:17])
                if ch not in (BG, SURFACE)}
    before = piece()
    pocket.click(4, 19)                          # «
    world.run(0.1)
    after = piece()
    assert after and min(x for x, _ in after) < min(x for x, _ in before), (before, after)
    tap(world, pocket, "Turn", wait=0.1)
    no_error(pocket)
    closes(world, pocket)
    assert (pocket.root / "appdata" / "drop.game").exists()   # kept for Resume


# paddle

def test_paddle_plays_to_five(world):
    pocket = run_app(world, "paddle")
    assert "Paddle" in pocket.screen() and "Play" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Play")
    assert "You 0 : 0 Pocket" in pocket.screen(), pocket.screen()

    def my_paddle():
        bg = cells(pocket)[16][2]                # bottom row of the court
        return [x for x, ch in enumerate(bg) if ch == "b"]
    start = my_paddle()
    assert len(start) == 5, start
    pocket.click(3, 15)                          # tap on the left: the paddle follows
    world.run(1)
    assert min(my_paddle()) < min(start), (start, my_paddle())
    pocket.click(20, 19)                         # the » button
    world.run(1)
    tap(world, pocket, "Pause")
    assert "Paused" in pocket.screen()
    tap(world, pocket, "Resume")
    world.run(180, until=lambda: "Rematch" in pocket.screen())
    screen = pocket.screen()
    assert "Rematch" in screen and ("You win!" in screen or "The pocket wins" in screen), screen
    assert re.search(r"5 : \d|\d : 5", screen), screen
    tap(world, pocket, "Rematch")
    assert "You 0 : 0 Pocket" in pocket.screen()
    no_error(pocket)
    closes(world, pocket)


# worm

def worm_head(comp):
    for y, (_, _, bg) in enumerate(cells(comp), 1):
        if "5" in bg[1:25] and 4 <= y <= 17:
            return bg.index("5") + 1, y


def test_worm_starts_by_itself_and_runs_into_the_wall(world):
    pocket = run_app(world, "worm")
    assert "Worm" in pocket.screen() and "Play" in pocket.screen(), pocket.screen()
    world.run(10)
    screen = pocket.screen()
    assert "game over" in screen and "Again" in screen, screen
    tap(world, pocket, "Again")
    assert "game over" not in pocket.screen() and "Score 0" in pocket.screen()
    no_error(pocket)
    closes(world, pocket)


def test_worm_turns_with_buttons_and_taps(world):
    pocket = run_app(world, "worm")
    tap(world, pocket, "Play", wait=0.1)
    x, y = worm_head(pocket)
    tap(world, pocket, "\x18", wait=0.5)         # up
    x2, y2 = worm_head(pocket)
    assert y2 < y, (x, y, x2, y2)
    pocket.click(2, y2)                          # a tap left of the head: turn left
    world.run(0.5)
    x3, _ = worm_head(pocket)
    assert x3 < x2, (x2, x3)
    tap(world, pocket, "Pause")
    assert "Paused" in pocket.screen()
    tap(world, pocket, "Restart")
    assert "Paused" not in pocket.screen() and "Score 0" in pocket.screen()
    no_error(pocket)


# every game on a tablet sized screen

@pytest.mark.parametrize("app_id", ["mines", "merge", "drop", "paddle", "worm"])
def test_games_fit_a_big_screen(world, app_id):
    pocket = run_app(world, app_id, width=51, height=26)
    tap(world, pocket, "Play")
    world.run(2)
    for line_ in pocket.screen().split("\n"):
        assert len(line_) == 51
    assert "Home" in pocket.screen()
    no_error(pocket)
    closes(world, pocket)
