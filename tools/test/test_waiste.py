import json
"""End to end tests for the waiste CC programs, run with: python3 -m pytest tools/test"""
import shutil
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from ccsim import REPO, World  # noqa: E402
from apphelp import find, tap  # noqa: E402
import manifest as manifest_tool  # noqa: E402


@pytest.fixture
def github(tmp_path):
    """A copy of cc/ with a fresh manifest, so tests can change files on 'github'."""
    root = tmp_path / "github"
    shutil.copytree(REPO / "cc", root)
    write_manifest(root)
    return root


def write_manifest(root):
    old = manifest_tool.CC
    manifest_tool.CC = Path(root)
    try:
        (Path(root) / "manifest.json").write_text(manifest_tool.build())
    finally:
        manifest_tool.CC = old


@pytest.fixture
def world(tmp_path, github):
    return World(tmp_path / "world", github_root=github)


def install(world, comp, code, user=None):
    """Runs the one line installer and answers the setup questions."""
    (comp.root / "install.lua").write_bytes((world.github_root / "install.lua").read_bytes())
    comp.boot("install.lua")
    world.run(3)
    assert "WAISTE setup" in comp.screen(), comp.screen()
    comp.type(code + "\n")
    if user is not None:
        world.run(1)
        comp.type(user + "\n")
    world.run(5)


def lua_db(world, cid=50):
    """A computer with the db server handlers loaded, without the network loop."""
    comp = world.computer(cid)
    shutil.copytree(world.github_root, comp.root, dirs_exist_ok=True)
    comp.boot(program=None)
    comp.lua.execute(
        'package.path = "/waiste/lib/?.lua;" .. package.path\n'
        'require("config").define()\n'
        'WAISTE_TEST = true\n'
        'fs.makeDir("/data")\n'
        '__server = assert(loadfile("/waiste/roles/dbserver.lua"))()\n'
    )
    call = comp.lua.eval(
        "function(op, fields) local msg = fields or {} msg.op = op msg.user = 'tester' "
        "local r = __server.handle(msg, 7) return r end"
    )

    def request(op, **fields):
        reply = call(op, comp.lua.table_from(fields, recursive=True))
        return lua_to_py(reply)

    return comp, request


def lua_to_py(v):
    if hasattr(v, "items"):
        d = {k: lua_to_py(x) for k, x in v.items()}
        if d and all(isinstance(k, int) for k in d) and sorted(d) == list(range(1, len(d) + 1)):
            return [d[i] for i in range(1, len(d) + 1)]
        return d
    return v


def ok(reply):
    assert reply["ok"], reply.get("err")
    return reply.get("data")


def err(reply):
    assert not reply["ok"], reply
    return reply["err"]


def cols(*specs):
    return {i + 1: s for i, s in enumerate(specs)}


# manifest and hash


def test_hash_matches_python(world):
    comp = world.computer(60)
    shutil.copytree(world.github_root, comp.root, dirs_exist_ok=True)
    comp.boot(program=None)
    comp.lua.execute('package.path = "/waiste/lib/?.lua;" .. package.path')
    lua_hash = comp.lua.eval('function(p) local f = fs.open(p, "rb") local s = f.readAll() f.close() return require("hash").of(s) end')
    for path in ["waiste/roles/dbserver.lua", "waiste/lib/pixel.lua", "startup.lua"]:
        expected = manifest_tool.content_hash((world.github_root / path).read_bytes())
        assert lua_hash(path) == expected


def test_manifest_builds():
    text = manifest_tool.build()
    assert '"DBSRV"' in text


# install and update


def test_install_picks_role_and_starts(world):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "dbsrv")
    assert srv.on
    assert "waistedb v2 online" in srv.screen()
    files = {str(p.relative_to(srv.root)) for p in srv.root.rglob("*.lua")}
    assert "waiste/roles/dbserver.lua" in files
    assert "waiste/roles/display.lua" not in files
    assert (srv.root / "startup.lua").exists()


def test_files_come_from_the_manifest_commit(world, github, tmp_path):
    """Right after a push the branch has new code but the old manifest. Files are taken from the
    manifest's commit, so the install still works instead of failing with 'old copy'."""
    commit = "ab" * 20
    snapshot = tmp_path / "snapshot"
    shutil.copytree(github, snapshot)
    world.commits[commit] = snapshot
    manifest = json.loads((github / "manifest.json").read_text())
    manifest["commit"] = commit
    text = json.dumps(manifest)
    (github / "manifest.json").write_text(text)
    (snapshot / "manifest.json").write_text(text)
    boot = github / "waiste" / "boot.lua"
    boot.write_text(boot.read_text() + "\n-- pushed, manifest not rebuilt yet\n")
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "dbsrv")
    assert "waistedb v2 online" in srv.screen(), srv.screen()
    assert any(f"/{commit}/cc/waiste/boot.lua" in url for url in world.http_log)
    assert "pushed" not in (srv.root / "waiste" / "boot.lua").read_text()


def test_install_waits_for_github_cache(world, github):
    """The cached manifest is older than the files: the installer retries until it matches."""
    boot = github / "waiste" / "boot.lua"
    good = boot.read_text()
    boot.write_text(good + "\n-- newer than the cached manifest\n")
    comp = world.computer(3)
    (comp.root / "install.lua").write_bytes((world.github_root / "install.lua").read_bytes())
    comp.boot("install.lua")
    world.run(20)
    assert "cache is behind" in comp.screen(), comp.screen()
    assert not (comp.root / "waiste" / "boot.lua").exists()
    boot.write_text(good)          # cache caught up
    world.run(20)
    assert (comp.root / "waiste" / "boot.lua").read_text() == good


def test_manifest_commit_option():
    text = manifest_tool.build("0123456789abcdef0123456789abcdef01234567")
    assert json.loads(text)["commit"] == "0123456789abcdef0123456789abcdef01234567"


def test_old_startup_is_kept(world):
    comp = world.computer(2)
    comp.attach("top", "modem")
    (comp.root).mkdir(parents=True, exist_ok=True)
    (comp.root / "startup.lua").write_text("print('old')")
    install(world, comp, "DBSRV")
    assert (comp.root / "startup.old.lua").read_text() == "print('old')"


def test_unknown_code_is_asked_again(world):
    comp = world.computer(3)
    (comp.root / "install.lua").write_bytes((world.github_root / "install.lua").read_bytes())
    comp.boot("install.lua")
    world.run(3)
    comp.type("NOPE1\n")
    world.run(1)
    assert "nothing matches" in comp.screen()
    assert "WAISTE setup" in comp.screen()


def test_update_all_installs_new_version(world, github):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    other = world.computer(2)
    other.attach("top", "modem")
    install(world, other, "BEEPS")
    other.attach("left", "speaker", {"playNote": lambda *a: True})
    other.boot()
    world.run(3)
    boots = srv.boots

    role = github / "waiste" / "roles" / "dbserver.lua"
    role.write_text(role.read_text().replace('waistedb v%d online', 'waistedb v%d ready'))
    write_manifest(github)

    other.boot("waiste/bin/waiste.lua", ("update", "all"))
    world.run(15)
    assert srv.boots > boots
    assert "ready" in srv.screen()


def test_stale_github_copy_is_not_installed(world, github):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    role = github / "waiste" / "roles" / "dbserver.lua"
    write_manifest_with = role.read_text()
    role.write_text(write_manifest_with + "\n-- new\n")
    write_manifest(github)
    role.write_text(write_manifest_with)   # github cache still serves the old file
    before = (srv.root / "waiste/roles/dbserver.lua").read_text()
    world.run(400)                          # one auto update check
    assert (srv.root / "waiste/roles/dbserver.lua").read_text() == before
    assert any("old copy" in line for line in srv.logs)


def test_code_change_removes_old_files(world):
    comp = world.computer(4)
    comp.attach("top", "modem")
    comp.attach("right", "monitor", (60, 30))
    install(world, comp, "STATS")
    assert (comp.root / "waiste/roles/status.lua").exists()
    comp.boot("waiste/bin/waiste.lua", ("code",))
    world.run(3)
    comp.type("DBSRV\n")
    world.run(5)
    assert not (comp.root / "waiste/roles/status.lua").exists()
    assert not (comp.root / "waiste/lib/pixel.lua").exists()
    assert (comp.root / "waiste/roles/dbserver.lua").exists()


def test_crash_is_restarted(world):
    comp = world.computer(5)
    install(world, comp, "SIREN")    # no speaker attached -> error
    world.run(1)
    assert "no speaker attached" in comp.screen()
    assert "restarting" in comp.screen()
    boots = comp.boots
    world.run(12)
    assert comp.on and comp.boots == boots


# db server


def test_db_types_required_unique(world):
    _, q = lua_db(world)
    ok(q("createDb", db="w"))
    ok(q("createTable", db="w", table="t", columns=world_cols(world, "name!*,employees:number,active:bool")))
    row = ok(q("insert", db="w", table="t", values={"name": "Acme", "employees": "12", "active": "yes"}))
    assert row["employees"] == 12 and row["active"] is True and row["id"] == 1
    assert "must be a number" in err(q("insert", db="w", table="t", values={"name": "B", "employees": "lots"}))
    assert "is required" in err(q("insert", db="w", table="t", values={"employees": 3}))
    assert "unique" in err(q("insert", db="w", table="t", values={"name": "Acme"}))
    assert "unknown column" in err(q("insert", db="w", table="t", values={"name": "C", "nope": 1}))
    # emptying a value removes it, required can not be emptied
    assert "is required" in err(q("update", db="w", table="t", id=1, values={"name": ""}))
    assert "employees" not in ok(q("update", db="w", table="t", id=1, values={"employees": ""}))


def world_cols(world, text):
    comp = world.computers.get(99) or world.computer(99)
    if not comp.on:
        shutil.copytree(world.github_root, comp.root, dirs_exist_ok=True)
        comp.boot(program=None)
        comp.lua.execute('package.path = "/waiste/lib/?.lua;" .. package.path')
    parse = comp.lua.eval('function(t) return require("waistedb").parseColumns(t) end')
    return [lua_to_py(c) for c in lua_to_py(parse(text))]


def seed(q, world):
    ok(q("createDb", db="w"))
    ok(q("createTable", db="w", table="c", columns=world_cols(world, "name!,city,size:number")))
    for name, city, size in [("Acme", "Berlin", 10), ("bolt", "Hamburg", 3), ("Crane", "Berlin", 25), ("Dyn", None, 7)]:
        values = {"name": name, "size": size}
        if city:
            values["city"] = city
        ok(q("insert", db="w", table="c", values=values))


def test_db_query(world):
    _, q = lua_db(world)
    seed(q, world)
    names = lambda page: [r["name"] for r in page["rows"]]  # noqa: E731
    assert names(ok(q("list", db="w", table="c", search="ber"))) == ["Acme", "Crane"]
    assert names(ok(q("list", db="w", table="c", sort="name"))) == ["Acme", "bolt", "Crane", "Dyn"]
    assert names(ok(q("list", db="w", table="c", sort="size", desc=True))) == ["Crane", "Acme", "Dyn", "bolt"]
    assert names(ok(q("list", db="w", table="c", sort="city"))) == ["Acme", "Crane", "bolt", "Dyn"]
    where = {1: {1: "size", 2: ">=", 3: "7"}, 2: {1: "city", 2: "=", 3: "Berlin"}}
    assert names(ok(q("list", db="w", table="c", where=where))) == ["Acme", "Crane"]
    page = ok(q("list", db="w", table="c", offset=1, limit=2))
    assert names(page) == ["bolt", "Crane"] and page["total"] == 4
    assert "unknown column" in err(q("list", db="w", table="c", sort="nope"))


def test_db_history_and_undo(world):
    _, q = lua_db(world)
    seed(q, world)
    ok(q("update", db="w", table="c", id=1, values={"city": "Paris"}))
    ok(q("delete", db="w", table="c", id=2))
    hist = ok(q("history", db="w", table="c"))
    assert [e["op"] for e in hist["entries"]][:3] == ["delete", "update", "insert"]
    assert hist["entries"][0]["by"] == "tester"
    ok(q("undo", db="w", table="c"))   # brings back #2
    assert ok(q("get", db="w", table="c", id=2))["name"] == "bolt"
    ok(q("undo", db="w", table="c"))   # city back to Berlin
    assert ok(q("get", db="w", table="c", id=1))["city"] == "Berlin"
    ok(q("undo", db="w", table="c"))   # removes Dyn (#4)
    assert "row not found" in err(q("get", db="w", table="c", id=4))
    ok(q("addColumn", db="w", table="c", column={"name": "notes"}))
    ok(q("update", db="w", table="c", id=1, values={"notes": "x"}))
    ok(q("undo", db="w", table="c"))
    assert "schema change" in err(q("undo", db="w", table="c"))


def test_db_schema_changes(world):
    _, q = lua_db(world)
    seed(q, world)
    ok(q("renameColumn", db="w", table="c", column="city", to="town"))
    assert ok(q("get", db="w", table="c", id=1))["town"] == "Berlin"
    # size -> text -> number round trip
    ok(q("alterColumn", db="w", table="c", column="size", type="text"))
    assert ok(q("get", db="w", table="c", id=1))["size"] == "10"
    ok(q("alterColumn", db="w", table="c", column="size", type="number"))
    assert ok(q("get", db="w", table="c", id=1))["size"] == 10
    # failing conversions change nothing
    assert "must be a number" in err(q("alterColumn", db="w", table="c", column="name", type="number"))
    assert "has no town" in err(q("alterColumn", db="w", table="c", column="town", required=True))
    assert "share a town" in err(q("alterColumn", db="w", table="c", column="town", unique=True))
    ok(q("alterColumn", db="w", table="c", column="name", unique=True))
    assert "unique" in err(q("insert", db="w", table="c", values={"name": "Acme"}))
    ok(q("dropColumn", db="w", table="c", column="town"))
    assert "town" not in ok(q("get", db="w", table="c", id=1))
    assert "required while rows exist" in err(q("addColumn", db="w", table="c", column={"name": "x", "required": True}))
    ok(q("renameTable", db="w", table="c", to="companies"))
    assert [t["name"] for t in ok(q("listTables", db="w"))] == ["companies"]
    ok(q("renameDb", db="w", to="waiste"))
    assert ok(q("listDbs")) == ["waiste"]
    ok(q("dropTable", db="waiste", table="companies"))
    assert ok(q("listTables", db="waiste")) in ({}, [])
    ok(q("dropDb", db="waiste"))
    assert ok(q("listDbs")) in ({}, [])
    assert "invalid" in err(q("createDb", db="../etc"))


def test_db_reads_version_1_tables(world):
    comp, q = lua_db(world)
    (comp.root / "data/waiste").mkdir(parents=True)
    (comp.root / "data/waiste/companies.tbl").write_text(
        '{columns={"name","owner"},nextId=3,rows={[1]={id=1,name="Acme",owner="Arne"},[2]={id=2,name="Bolt"}}}'
    )
    desc = ok(q("describe", db="waiste", table="companies"))
    assert desc["columns"][0] == {"name": "name", "type": "text", "required": False, "unique": False}
    assert desc["count"] == 2
    ok(q("update", db="waiste", table="companies", id=2, values={"owner": "Steve"}))
    assert ok(q("undo", db="waiste", table="companies"))["undone"]["op"] == "update"


def test_db_recovers_interrupted_save(world):
    comp, q = lua_db(world)
    seed(q, world)
    path = comp.root / "data/w/c.tbl"
    good = path.read_text()
    # crash after the old file became .bak and before .tmp was moved in
    path.rename(str(path) + ".bak")
    (comp.root / "data/w/c.tbl.tmp").write_text(good.replace("Acme", "Acme2"))
    comp2, q2 = lua_db(world, cid=51)
    shutil.rmtree(comp2.root / "data")
    shutil.copytree(comp.root / "data", comp2.root / "data")
    assert ok(q2("get", db="w", table="c", id=1))["name"] == "Acme2"
    assert not (comp2.root / "data/w/c.tbl.tmp").exists()
    assert not (comp2.root / "data/w/c.tbl.bak").exists()
    # half written .tmp next to a good file is ignored
    (comp2.root / "data/w/c.tbl.tmp").write_text("{rows={")
    comp3, q3 = lua_db(world, cid=52)
    shutil.rmtree(comp3.root / "data")
    shutil.copytree(comp2.root / "data", comp3.root / "data")
    assert ok(q3("get", db="w", table="c", id=1))["name"] == "Acme2"


def test_db_disk_full_keeps_old_data(world):
    comp, q = lua_db(world)
    seed(q, world)
    comp.fail_writes = True
    assert "disk full" in err(q("insert", db="w", table="c", values={"name": "E"}))
    comp.fail_writes = False
    assert ok(q("list", db="w", table="c"))["total"] == 4


def test_db_token(world):
    comp, q = lua_db(world)
    comp.lua.execute('settings.set("waiste.db.token", "secret")')
    assert err(q("listDbs")) == "unauthorized"
    assert ok(q("listDbs", token="secret")) in ({}, [])


# app over rednet


def test_app_end_to_end(world):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    pocket = world.computer(2, width=26, height=20)
    pocket.attach("back", "modem")
    install(world, pocket, "COMPS", user="Arne")
    world.run(2)
    screen = pocket.screen()
    assert "companies (0)" in screen and "no entries yet" in screen, screen

    def fill_form(*values):
        pocket.key("n")
        world.run(1)
        for v in values:
            pocket.key("enter")
            world.run(0.5)
            pocket.type(v + "\n")
            world.run(0.5)
            pocket.key("down")
        pocket.key("s")
        world.run(2)

    fill_form("Acme Diesel", "Arne")
    fill_form("Bolt Mining", "Steve")
    assert "saved #2" in pocket.screen()
    assert "companies (2)" in pocket.screen()

    pocket.key("f")
    world.run(0.5)
    pocket.type("bolt\n")
    world.run(2)
    screen = pocket.screen()
    assert "Bolt Mining" in screen and "Acme Diesel" not in screen, screen

    data = srv.root / "data/waiste/companies.tbl"
    assert "Steve" in data.read_text() and 'by="Arne"' in data.read_text()

    # open row, delete, undo from the ... menu
    pocket.key("enter")
    world.run(1)
    pocket.key("d")
    world.run(0.5)
    pocket.key("y")
    world.run(2)
    assert "deleted #2" in pocket.screen()
    pocket.key("u")
    world.run(0.5)
    pocket.key("y")
    world.run(2)
    assert "undid delete #2" in pocket.screen(), pocket.screen()
    assert "Bolt Mining" in pocket.screen()


def test_app_browse_and_create_table(world):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    app = world.computer(3)
    app.attach("back", "modem")
    install(world, app, "DBAPP", user="Steve")
    world.run(2)
    assert "no databases" in app.screen()
    app.key("n")
    world.run(0.5)
    app.type("shop\n")
    world.run(2)
    assert "created shop" in app.screen()
    app.key("enter")
    world.run(1)
    app.key("n")
    world.run(0.5)
    app.type("items\n")
    world.run(0.5)
    app.type("name!,price:number,stock:number\n")
    world.run(2)
    assert "created items" in app.screen(), app.screen()
    app.key("enter")
    world.run(1)
    app.key("c")
    world.run(1)
    screen = app.screen()
    assert "price" in screen and "num" in screen, screen


def test_client_library_pages(world):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    client = world.computer(9)
    client.attach("back", "modem")
    shutil.copytree(world.github_root, client.root, dirs_exist_ok=True)
    (client.root / "prog.lua").write_text(
        'package.path = "/waiste/lib/?.lua;" .. package.path\n'
        'local db = assert(require("waistedb").connect())\n'
        'local t = db:table("big", "rows")\n'
        'assert(t:ensure("n:number"))\n'
        'for i = 1, 230 do assert(t:insert({ n = i })) end\n'
        'local all = assert(t:all({ where = { { "n", ">", 5 } } }))\n'
        'print("count " .. #all)\n'
    )
    client.boot("prog.lua")
    world.run(120, until=lambda: not client.on)
    assert "count 225" in client.logs, client.logs[-5:]


# monitors


def test_status_board_and_display_render(world, tmp_path):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    disp = world.computer(2)
    disp.attach("top", "modem")
    disp.attach("monitor_0", "monitor", (164, 81))
    install(world, disp, "DSPLY")
    board = world.computer(3)
    board.attach("top", "modem")
    board.attach("monitor_0", "monitor", (164, 81))
    install(world, board, "STATS")
    siren = world.computer(4)
    siren.attach("top", "modem")
    install(world, siren, "SIREN")          # no speaker: shows up as an error
    client = world.computer(5)
    client.attach("back", "modem")
    shutil.copytree(world.github_root, client.root, dirs_exist_ok=True)
    (client.root / "load.lua").write_text(
        'package.path = "/waiste/lib/?.lua;" .. package.path\n'
        'local t = assert(require("waistedb").connect()):table("waiste", "companies")\n'
        'assert(t:ensure("name!,owner"))\n'
        'for i = 1, 400 do t:insert({ name = "c" .. i }) sleep(0.4 + (i % 7) / 10) end\n'
    )
    client.boot("load.lua")
    world.run(240)
    for comp in (srv, disp, board):
        assert comp.on, comp.logs[-5:]
        assert not any(line.startswith("ERROR") for line in comp.logs), comp.logs
    text = "\n".join(row[0] for row in board.monitor_cells()[0])
    assert "SERVICES" in text and "3/4 online" not in text and "4/4 online" in text
    assert "no speaker attached" in text
    assert "dbserver-1" in text and "display-2" in text
    out = Path(__file__).resolve().parent / "out"
    out.mkdir(exist_ok=True)
    render_png(board, out / "status.png")
    render_png(disp, out / "display.png")


def render_png(comp, path):
    from render import render_monitor
    cells, palette = comp.monitor_cells()
    render_monitor(cells, palette, path)


def test_monitor_picker(world):
    disp = world.computer(6)
    disp.attach("top", "modem")
    disp.attach("monitor_0", "monitor", (164, 81))
    install(world, disp, "DSPLY")              # one monitor: taken without asking
    world.run(3)
    assert disp.on and "waiste.display.monitor" in (disp.root / ".settings").read_text()

    board = world.computer(7)
    board.attach("top", "modem")
    install(world, board, "STATS")
    world.run(1)
    assert "no monitor found, this computer sees: top" in board.screen(), board.screen()

    board.attach("monitor_0", "monitor", (60, 20))
    board.attach("monitor_1", "monitor", (164, 81))
    board.boot()
    world.run(4)
    screen = board.screen()
    assert "Monitor for the status board" in screen, screen
    assert "monitor_0 used by display-6 (#6 DSPLY)" in screen, screen
    assert "monitor_1 free" in screen
    big_name = "".join(row[0] for row in board.monitor_cells("monitor_1")[0])
    assert any(ord(ch) > 128 for ch in big_name)   # free monitor shows its name
    board.key("enter")
    world.run(1)
    assert "take it anyway" in board.screen()
    board.type("n")
    world.run(1)
    board.key("down")
    board.key("enter")
    world.run(5)
    text = "\n".join(row[0] for row in board.monitor_cells("monitor_1")[0])
    assert "SERVICES" in text, board.screen()

    # saved: no question after a reboot, and a missing monitor gives a clear error
    board.boot()
    world.run(4)
    assert "Monitor for" not in board.screen()
    board.lua.execute('settings.set("waiste.status.monitor", "monitor_9") settings.save()')
    board.boot()
    world.run(2)
    assert "monitor monitor_9 is gone" in board.screen()


# picture frame and picker


def make_pictures(github, count):
    import images
    from PIL import Image
    src = github.parent / "pictures"
    src.mkdir(exist_ok=True)
    for i in range(count):
        Image.new("RGB", (64 + i, 48), ((i * 40) % 256, 120, 200)).save(src / f"pic{i:02d}.png")
    images.build(src, github / "images")


def test_picture_frame(world, github):
    make_pictures(github, 30)
    frame = world.computer(8, width=26, height=20)
    frame.attach("top", "modem")
    frame.attach("monitor_0", "monitor", (164, 81))
    install(world, frame, "IMAGE")
    world.run(2)
    screen = frame.screen()
    assert "Pictures for monitor_0" in screen and "30 pictures" in screen, screen
    assert "pic00" in screen and "pic29" not in screen          # list scrolls
    frame.push("mouse_scroll", 20, 2, 5)
    world.run(0.5)
    assert "pic29" in frame.screen() or "pic2" in frame.screen()
    frame.type("pic07\n")                                       # filter, then enter
    world.run(0.5)
    assert "Show on monitor_0" in frame.screen(), frame.screen()
    frame.key("enter")
    world.run(5)
    cells, palette = frame.monitor_cells()
    assert any(ord(ch) >= 128 for row in cells for ch in row[0])
    assert ((7 * 40) % 256, 120, 200) in [((p >> 16) & 255, (p >> 8) & 255, p & 255) for p in palette]
    assert "waiste.image.name" in (frame.root / ".settings").read_text()
    # after a reboot the saved picture comes back without asking
    frame.boot()
    world.run(5)
    cells2, _ = frame.monitor_cells()
    assert cells2 == cells
    assert not list(frame.root.rglob("*.wimg"))             # nothing stored, always downloaded


def test_picture_made_for_a_monitor_is_drawn_pixel_for_pixel(world, github):
    """A 542x285 picture with few colours on a 13x7 monitor (text scale 0.5) is not resampled."""
    import images
    from PIL import Image
    src = github.parent / "pictures"
    src.mkdir(exist_ok=True)
    pic = Image.open(REPO / "images" / "waiste-zug.png").convert("RGB")
    pic.save(src / "waiste-zug.png")
    images.build(src, github / "images")
    frame = world.computer(8, width=26, height=20)
    frame.attach("top", "modem")
    frame.attach("monitor_0", "monitor", (271, 95))
    install(world, frame, "IMAGE")
    world.run(2)
    frame.key("enter")
    world.run(0.5)
    frame.key("enter")
    world.run(8)
    cells, palette = frame.monitor_cells()
    assert not any(line.startswith("ERROR") for line in frame.logs), frame.logs
    # decode the teletext cells back to pixels and compare with the picture
    rgb = lambda i: ((palette[i] >> 16) & 255, (palette[i] >> 8) & 255, palette[i] & 255)
    hexes = "0123456789abcdef"
    src_px = pic.load()
    wrong = 0
    for cy, (text, fg, bg) in enumerate(cells):
        for cx, ch in enumerate(text):
            code = ord(ch)
            bits = code - 128 if 128 <= code < 160 else 0
            for k in range(6):
                on = k < 5 and bool(bits & (1 << k))     # the 6th pixel is always the background
                colour = rgb(hexes.index(fg[cx])) if on else rgb(hexes.index(bg[cx]))
                x, y = cx * 2 + k % 2, cy * 3 + k // 2
                if src_px[x, y] != colour:
                    wrong += 1
    total = 271 * 95 * 6
    assert wrong < total * 0.01, (wrong, total)
    render_png(frame, Path(__file__).resolve().parent / "out" / "waiste-zug-13x7.png")


def test_setup_list_scrolls_on_pocket(world):
    pocket = world.computer(9, width=26, height=8)
    (pocket.root / "install.lua").write_bytes((world.github_root / "install.lua").read_bytes())
    pocket.boot("install.lua")
    world.run(3)
    screen = pocket.screen()
    assert "BEEPS" in screen and "STATS" not in screen, screen
    for _ in range(20):
        pocket.key("down")
    world.run(0.5)
    assert "STATS" in pocket.screen() or "SIREN" in pocket.screen()


# TRMNL


def test_trmnl_controls_the_network(world, github):
    srv = world.computer(1)
    srv.attach("top", "modem")
    install(world, srv, "DBSRV")
    played = []
    siren = world.computer(2)
    siren.attach("top", "modem")
    siren.attach("left", "speaker", world.speaker(siren, played))
    install(world, siren, "SIREN")
    frame = world.computer(3)
    frame.attach("top", "modem")
    frame.attach("monitor_0", "monitor", (60, 30))
    install(world, frame, "IMAGE")
    t = world.computer(4, width=26, height=20)
    t.attach("back", "modem")
    install(world, t, "TRMNL", user="Arne")
    world.run(12)
    screen = t.screen()
    assert "TRMNL" in screen and "3/3 online" in screen, screen

    # siren off from the network screen
    t.key("enter")                       # Network
    world.run(1)
    assert "siren-2" in t.screen() and "dbserver-1" in t.screen(), t.screen()
    t.key("down")
    t.key("down")
    t.key("enter")                       # siren-2 (sorted: DBSRV, IMAGE, SIREN)
    world.run(1)
    assert "SIREN" in t.screen(), t.screen()
    t.key("f")                           # Siren off
    world.run(2)
    before = len(played)
    world.run(5)
    assert len(played) == before
    assert '"off"' in (siren.root / ".settings").read_text()
    world.run(11)
    assert "silent" in t.screen(), t.screen()

    # rename it
    t.key("n")
    world.run(0.5)
    for _ in range(20):
        t.key("backspace")
    t.type("alarm\n")
    world.run(12)
    assert siren.label == "alarm"
    assert "alarm" in t.screen()

    # picture on the frame from the home screen
    t.key("b")
    world.run(0.5)
    t.key("b")
    world.run(0.5)
    assert "Browser" in t.screen(), t.screen()
    for _ in range(4):
        t.key("down")
    t.key("enter")                       # Pictures -> only one frame -> picture list
    world.run(2)
    assert "cpg-logo" in t.screen(), t.screen()
    t.key("enter")
    world.run(6)
    assert '"cpg-logo"' in (frame.root / ".settings").read_text()

    # the database app runs inside TRMNL and comes back
    for _ in range(3):
        t.key("up")
    t.key("enter")                       # Database
    world.run(2)
    assert "Databases" in t.screen(), t.screen()
    t.key("q")
    world.run(1)
    assert "Network" in t.screen() and "TRMNL" in t.screen(), t.screen()


def test_setup_and_refresh_commands(world):
    comp = world.computer(11)
    comp.attach("top", "modem")
    install(world, comp, "DBSRV")
    (comp.root / "waiste/lib/net.lua").write_text("broken")
    comp.boot("waiste/bin/waiste.lua", ("refresh",))
    world.run(5)
    assert "rednet protocols" in (comp.root / "waiste/lib/net.lua").read_text()
    assert "waistedb v2 online" in comp.screen()
    comp.boot("waiste/bin/waiste.lua", ("setup",))
    world.run(4)
    assert "WAISTE setup" in comp.screen()


def test_script_from_a_link(world):
    world.urls["https://pastebin.com/raw/AbC123"] = 'print("hello from pastebin") while true do sleep(1) end'
    world.urls["https://example.com/bad.lua"] = "this is not lua ("
    comp = world.computer(12)
    comp.attach("top", "modem")
    (comp.root / "install.lua").write_bytes((world.github_root / "install.lua").read_bytes())
    comp.boot("install.lua")
    world.run(3)
    comp.type("url\n")
    world.run(1)
    assert "Link to a lua script" in comp.screen(), comp.screen()
    comp.type("example.com/bad.lua\n")
    world.run(1)
    assert "not a lua script" in comp.screen()
    comp.type("pastebin.com/AbC123\n")
    world.run(5)
    assert "hello from pastebin" in comp.screen(), comp.screen()
    # a changed script is picked up by the update check
    world.urls["https://pastebin.com/raw/AbC123"] = 'print("version two") while true do sleep(1) end'
    world.run(310)
    assert "version two" in comp.screen(), comp.screen()


# router


def base_with_router(world, expose="", uplink=False):
    """A DB server on a wired LAN, a router (LAN + ender modem), and a friend's computer outside.
    With uplink the ender modem is on a wireless router (WLESS) on the same cable instead."""
    srv = world.computer(1)
    srv.attach("back", "modem", {"net": "lan1"})
    install(world, srv, "DBSRV")
    if uplink:
        antenna = world.computer(3, width=51, height=19)
        antenna.attach("back", "modem", {"net": "lan1"})
        antenna.attach("top", "modem")
        install(world, antenna, "WLESS")
    router = world.computer(2, width=51, height=19)
    router.attach("back", "modem", {"net": "lan1"})
    if not uplink:
        router.attach("top", "modem")                   # ender modem: the internet
    if expose:
        (router.root / ".settings").write_text('{["waiste.router.expose"]="%s",}' % expose)
    install(world, router, "ROUTR")
    world.run(35)                                       # resolver finds the LAN db
    friend = world.computer(9)
    friend.attach("top", "modem")
    shutil.copytree(world.github_root, friend.root, dirs_exist_ok=True)
    return srv, router, friend


def run_client(world, comp, body):
    (comp.root / "prog.lua").write_text('package.path = "/waiste/lib/?.lua;" .. package.path\n' + body)
    comp.boot("prog.lua")
    world.run(60, until=lambda: not comp.on)


def test_router_opens_lan_services_but_never_control(world):
    srv, router, friend = base_with_router(world)                 # default: expose = auto
    run_client(world, friend,
        'rednet.open("top")\n'
        'rednet.broadcast({ cmd = "reboot" }, "waiste_ctl")\n'      # 'waiste reboot all' from outside
        'rednet.send(2, { cmd = "reboot" }, "waiste_ctl")\n'
        'print("db " .. tostring((rednet.lookup("waistedb", "waistedb"))))\n'
        'print("ctl " .. tostring((rednet.lookup("waiste_ctl"))))\n')
    world.run(5)
    assert "db 2" in friend.logs and "ctl nil" in friend.logs, friend.logs
    assert srv.on and router.on
    screen = router.screen()
    assert "open: all LAN services (never waiste control)" in screen, screen
    assert "waistedb is on LAN computer #1" in screen
    assert "waiste_ctl from #9, not open" in screen, screen
    world.run(65)                                                  # broadcasts are summed up once a minute
    assert "1 waiste_ctl broadcasts from 1 comput" in router.screen(), router.screen()
    # the LAN never sees the friend's frames
    assert not any(cid == 9 and name == "back" for cid, name, _, _ in world.transmissions)


def test_router_with_a_list_only_opens_that(world):
    srv, router, friend = base_with_router(world, expose="somethingelse")
    run_client(world, friend, 'rednet.open("top")\nprint("db " .. tostring((rednet.lookup("waistedb", "waistedb"))))\n')
    assert "db nil" in friend.logs, friend.logs
    assert "open: somethingelse" in router.screen()


def test_wireless_router_says_what_it_sees(world):
    antenna = world.computer(3, width=51, height=19)
    antenna.attach("back", "modem", {"net": "lan1"})
    antenna.attach("monitor_0", "monitor", (20, 10))
    install(world, antenna, "WLESS")
    screen = " ".join(antenna.screen().split())
    assert "no ender modem" in screen and "#3 sees: back: wired modem" in screen and "on the cables: 1 monitor" in screen, screen


def test_router_forwards_an_exposed_service(world):
    srv, router, friend = base_with_router(world, expose="waistedb")
    assert "waistedb is on LAN computer #1" in router.screen(), router.screen()
    run_client(world, friend,
        'local db = assert(require("waistedb").connect())\n'
        'local t = db:table("shop", "items")\n'
        'assert(t:ensure("name!"))\n'
        'assert(db.server == 2, "found " .. tostring(db.server))\n'     # the router answers for the LAN server
        'assert(t:insert({ name = "pickaxe" }))\n'
        'print("rows " .. #assert(t:all()))\n'
        'rednet.send(2, { cmd = "reboot", reqId = "x" }, "waiste_ctl")\n')
    assert "rows 1" in friend.logs, friend.logs[-5:]
    world.run(2)
    screen = router.screen()
    assert "open: waistedb" in screen
    assert "#9 waistedb insert -> #1" in screen or "#9 <- waistedb ok" in screen, screen
    assert "waiste_ctl from #9, not open" in screen, screen
    assert router.on and srv.on
    world.run(35)
    assert "#9 looked up waistedb" in (router.root / "waiste" / "router.log").read_text()


def test_router_rate_limit(world):
    srv, router, friend = base_with_router(world, expose="waistedb")
    run_client(world, friend,
        'rednet.open("top")\n'
        'for i = 1, 40 do rednet.send(2, { op = "ping", reqId = "p" .. i }, "waistedb") end\n'
        'sleep(1)\n')
    world.run(2)
    assert "over 30 requests in 10s" in router.screen(), router.screen()


def test_router_through_a_wireless_router(world):
    srv, router, friend = base_with_router(world, expose="waistedb", uplink=True)
    antenna = world.computers[3]
    assert "via wireless router #3" in router.screen(), router.screen()
    assert "router        #2" in antenna.screen(), antenna.screen()
    run_client(world, friend,
        'local db = assert(require("waistedb").connect())\n'
        'local t = db:table("shop", "items")\n'
        'assert(t:ensure("name!"))\n'
        'assert(t:insert({ name = "torch" }))\n'
        'print("rows " .. #assert(t:all()) .. " via " .. db.server)\n'
        'rednet.send(3, { cmd = "transmit", channel = 1, reply = 9, frame = {} }, "waiste_uplink")\n'
        'rednet.send(2, { cmd = "reboot" }, "waiste_ctl")\n')
    assert "rows 1 via 2" in friend.logs, friend.logs[-5:]
    world.run(2)
    assert "waiste_ctl from #9, not open" in router.screen(), router.screen()
    assert router.on and srv.on and antenna.on
    # the friend's fake 'transmit' never reached the antenna: its ender modem isn't open for rednet
    assert "to internet" in antenna.screen()


def test_wireless_router_belongs_to_the_first_router(world):
    srv, router, friend = base_with_router(world, uplink=True)
    other = world.computer(4, width=51, height=19)
    other.attach("back", "modem", {"net": "lan1"})
    install(world, other, "ROUTR")
    world.run(35)
    assert "belongs to #2" in world.computers[3].screen(), world.computers[3].screen()


def test_copied_computer_with_the_same_id_is_reported(world):
    a = world.computer(5)
    a.attach("top", "modem")
    install(world, a, "SIREN")
    copy = world.computer(5, key="copy")       # ctrl + pick block: same id, same disk
    copy.attach("top", "modem")
    copy.boot()
    world.run(25)
    log = "\n".join(a.logs + copy.logs)
    assert "another computer has the same id #5" in log, log[-600:]


# DHCP and DNS


def setting(comp, name):
    import re
    text = (comp.root / ".settings").read_text() if (comp.root / ".settings").exists() else ""
    m = re.search(r'\["%s"\] = "?([^",\n}]+)"?' % re.escape(name), text) or re.search(r'%s"?\]?\s*=\s*"?([^",\n}]+)' % re.escape(name), text)
    return m.group(1) if m else None


def internet(world):
    """Central base: DB, DHCP, DNS, central router. Base 2: router, DB, a siren. A friend outside."""
    db = world.computer(1)
    db.attach("back", "modem", {"net": "core"})
    install(world, db, "DBSRV")
    dhcp = world.computer(2, width=51, height=19)
    dhcp.attach("back", "modem", {"net": "core"})
    install(world, dhcp, "DHCPS")
    dns = world.computer(3, width=51, height=19)
    dns.attach("back", "modem", {"net": "core"})
    install(world, dns, "DNSRV")
    central = world.computer(4, width=51, height=19)
    central.attach("back", "modem", {"net": "core"})
    central.attach("top", "modem")
    (central.root / ".settings").write_text('{["waiste.router.expose"]="waiste_dhcp,waiste_dns",}')
    install(world, central, "ROUTR")
    world.run(20)
    router = world.computer(10, width=51, height=19)
    router.attach("back", "modem", {"net": "b2"})
    router.attach("top", "modem")
    install(world, router, "ROUTR")
    shop = world.computer(12)
    shop.attach("back", "modem", {"net": "b2"})
    install(world, shop, "DBSRV")
    siren = world.computer(11)
    siren.attach("back", "modem", {"net": "b2"})
    install(world, siren, "SIREN")
    world.run(150)
    friend = world.computer(20)
    friend.attach("top", "modem")
    shutil.copytree(world.github_root, friend.root, dirs_exist_ok=True)
    return dict(db=db, dhcp=dhcp, dns=dns, central=central, router=router, shop=shop, siren=siren, friend=friend)


def test_static_addresses_from_the_central_dhcp(world):
    net = internet(world)
    assert setting(net["central"], "waiste.router.base") == "1", (net["central"].root / ".settings").read_text()
    assert setting(net["router"], "waiste.router.base") == "2"
    assert setting(net["dhcp"], "waiste.address") == "10.1.0.2"
    assert setting(net["dns"], "waiste.address") == "10.1.0.3"
    assert setting(net["db"], "waiste.address") == "10.1.0.4"
    shop, siren = setting(net["shop"], "waiste.address"), setting(net["siren"], "waiste.address")
    assert {shop, siren} == {"10.2.0.2", "10.2.0.3"}, (shop, siren)
    assert "100.2.0.1  via top" in net["router"].screen(), net["router"].screen()
    # static: a reboot keeps the address
    net["siren"].boot()
    world.run(30)
    assert setting(net["siren"], "waiste.address") == siren
    # the DB app can see them: they are in WaisteDB on the central DB server
    data = "".join(p.read_text(errors="ignore") for p in (net["db"].root / "data").rglob("*") if p.is_file())
    assert "10.2.0.2" in data and "central" in data


def test_domains_on_the_dns_server(world):
    net = internet(world)
    dns = net["dns"]
    assert "DNS  #3" in dns.screen(), dns.screen()
    dns.key("enter")                      # "+ add a domain"
    world.run(0.5)
    dns.type("shop.waiste\n")
    world.run(0.5)
    dns.type("100.2.0.1\n")
    world.run(3)
    assert "shop.waiste" in dns.screen() and "100.2.0.1 (#10)" in dns.screen(), dns.screen()
    run_client(world, net["friend"],
        'local rpc = require("rpc")\n'
        'rednet.open("top")\n'
        'local r = assert(rpc.call("waiste_dns", "dns", "resolve", { name = "shop.waiste" }))\n'
        'print("resolved " .. r.address .. " #" .. tostring(r.id))\n'
        'local all = assert(rpc.call("waiste_dns", "dns", "list", {}))\n'
        'print("domains " .. #all.domains)\n'
        'local db = assert(require("waistedb").connect({ name = "shop.waiste" }))\n'
        'local t = db:table("shop", "items")\n'
        'assert(t:ensure("name!"))\n'
        'assert(t:insert({ name = "diamond" }))\n'
        'print("shop rows " .. #assert(t:all()) .. " via #" .. db.server)\n')
    logs = net["friend"].logs
    assert "resolved 100.2.0.1 #10" in logs and "domains 1" in logs, logs[-6:]
    assert "shop rows 1 via #10" in logs, logs[-6:]
    # the central DB (with the address list) is not open to the internet
    run_client(world, net["friend"], 'rednet.open("top")\nprint("waistedb " .. tostring((rednet.lookup("waistedb", "waistedb"))))\n')
    assert "waistedb 10" in net["friend"].logs, net["friend"].logs[-3:]   # only the shop's DB answers


def test_computer_on_the_internet_without_router_gets_no_address(world):
    net = internet(world)
    run_client(world, net["friend"],
        'local rpc = require("rpc")\nrednet.open("top")\n'
        'local r, err = rpc.call("waiste_dhcp", "dhcp", "lease", { computer = 20 })\n'
        'print("lease " .. tostring(r) .. " " .. tostring(err))\n')
    assert any("without a router" in line for line in net["friend"].logs), net["friend"].logs[-3:]


def test_two_programs_fetching_at_once_get_their_own_answer(world):
    """http.get matches answers by url: the same url twice at once used to crash with a closed file."""
    comp = world.computer(1)
    shutil.copytree(world.github_root, comp.root, dirs_exist_ok=True)
    (comp.root / "prog.lua").write_text(
        'package.path = "/waiste/lib/?.lua;" .. package.path\n'
        'require("config").define()\nlocal update = require("update")\n'
        'local a, b\n'
        'parallel.waitForAll(function() a = update.fetchManifest() end, function() b = update.fetchManifest() end)\n'
        'print("both " .. tostring(a ~= nil and b ~= nil))\n')
    comp.boot("prog.lua")
    world.run(5, until=lambda: not comp.on)
    assert "both true" in comp.logs, comp.logs[-3:]
    urls = [u for u in world.http_log if "manifest.json" in u]
    assert len(set(urls[-2:])) == 2, urls[-2:]


@pytest.mark.parametrize("size", [(164, 81), (143, 52), (100, 33), (71, 26), (36, 19), (29, 12)])
def test_slideshow_fits_any_monitor(world, size):
    # sizes in characters at text scale 0.5: 8x6, 7x4, 5x3, 4x3, 2x2 and 2x1 blocks
    disp = world.computer(2)
    disp.attach("top", "modem")
    disp.attach("monitor_0", "monitor", size)
    install(world, disp, "DSPLY")
    for _ in range(3):  # brand and clock slide
        world.run(4)
        rows = [row[0] for row in disp.monitor_cells()[0]]
        bgs = [row[2] for row in disp.monitor_cells()[0]]
        assert disp.on and not any(line.startswith("ERROR") for line in disp.logs), disp.logs
        # nothing drawn into the outer columns of the slide area: the big text was not cut off
        h = size[1]
        content = h - 7 if h >= 14 else h
        empty = {" ", "\x80"}
        for i in range(content):
            for j in (0, -1):
                assert rows[i][j] in empty and bgs[i][j] == "f", (size, i, rows[i], bgs[i])
        assert sum(1 for r in rows if r.strip()) > 2, rows
    out = Path(__file__).resolve().parent / "out"
    out.mkdir(exist_ok=True)
    render_png(disp, out / f"display-{size[0]}x{size[1]}.png")


# pocket OS

def pocket_setup(world, pocket, name="Arne", pin="", modem_question=True, untick=None):
    """Installs POCKT and taps through the welcome wizard."""
    install(world, pocket, "POCKT")
    world.run(2)
    assert "W A I S T E" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Get started", wait=0.5)
    assert "What should we call you" in pocket.screen(), pocket.screen()
    pocket.type(name + "\n")
    world.run(0.5)
    assert "Make it yours" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Continue", wait=0.5)
    if modem_question:
        assert "Which modem" in pocket.screen(), pocket.screen()
        tap(world, pocket, "Ender modem", wait=0.5)
    assert "Lock it with a PIN" in pocket.screen(), pocket.screen()
    if pin:
        tap(world, pocket, "Set a PIN", wait=0.5)
        for digit in pin:                                  # the PIN pad, by tapping
            tap(world, pocket, digit, wait=0.1, below=9)
        tap(world, pocket, "OK", wait=0.5, below=9)
        assert "Repeat your PIN" in pocket.screen(), pocket.screen()
        pocket.type(pin + "\n")                            # typing digits works too
        world.run(0.5)
    else:
        tap(world, pocket, "Not now", wait=0.5)
    screen = pocket.screen()
    assert "Calc" in screen and "Worm" in screen, screen    # every app picked by default
    if untick:
        tap(world, pocket, untick, wait=0.3)
    tap(world, pocket, "Next", wait=0.3, below=1)
    world.run(5)
    assert "Welcome, " + name in pocket.screen(), pocket.screen()
    tap(world, pocket, "Start", wait=1)


def home_has(pocket, title):
    return any(title in line for line in pocket.screen().splitlines()[2:-4])


def open_app(world, pocket, title, wait=1):
    """Finds an app on the home screen pages (swiping right) and taps it."""
    w, h = len(pocket.screen().splitlines()[0]), len(pocket.screen().splitlines())
    for _ in range(4):                       # back to page 1
        pocket.key("left")
    world.run(0.3)
    for _ in range(8):
        if home_has(pocket, title):
            x, y = find(pocket, title, below=3)
            pocket.click(x + 1, y - 1)       # the icon above the label
            world.run(wait)
            return
        pocket.click(w, h - 3)               # right of the page dots: next page
        world.run(0.3)
    raise AssertionError("no %s on the home screen:\n%s" % (title, pocket.screen()))


def dock(world, pocket, i, wait=1):
    """Taps the i-th dock app (1 Chat, 2 Mail, 3 Browser, 4 Settings)."""
    w, h = len(pocket.screen().splitlines()[0]), len(pocket.screen().splitlines())
    gap = (w - 4 * 4) // 5
    pocket.click(gap + (i - 1) * (4 + gap) + 2, h - 2)
    world.run(wait)


def test_pocket_os_wizard_apps_and_lock(world):
    pocket = world.computer(30, width=26, height=20)
    pocket.attach("back", "modem")
    pocket_setup(world, pocket, pin="4321", untick="Notes")
    # PIN set: the lock screen comes first
    assert "Tap to enter PIN" in pocket.screen(), pocket.screen()
    pocket.type("1111\n")
    world.run(0.5)
    assert "Wrong PIN" in pocket.screen(), pocket.screen()
    pocket.type("4321\n")
    world.run(1)
    screen = pocket.screen()
    assert "Contacts" in screen and "Calendar" in screen, screen
    settings = (pocket.root / ".settings").read_text()
    assert "calc" in settings and "4321" not in settings and "notes" not in settings, settings
    assert (pocket.root / "apps" / "calc.lua").exists() and not (pocket.root / "apps" / "notes.lua").exists()

    open_app(world, pocket, "Calc")
    pocket.type("2+3*4\n")
    world.run(0.3)
    assert "14" in pocket.screen(), pocket.screen()
    pocket.type("/0\n")
    world.run(0.3)
    assert "can't divide by 0" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Home", wait=0.5)
    assert "Contacts" in pocket.screen() or "Store" in pocket.screen(), pocket.screen()

    # store: remove Worm, the updater deletes it
    open_app(world, pocket, "Store")
    tap(world, pocket, "Worm", wait=0.5)
    tap(world, pocket, "Remove", wait=0.5)
    tap(world, pocket, "Remove", wait=4, below=10)         # the alert's button
    assert not (pocket.root / "apps" / "worm.lua").exists(), pocket.screen()
    assert "Get" in pocket.screen(), pocket.screen()
    assert not any(line.startswith("ERROR") for line in pocket.logs), pocket.logs

    # after a reboot: no wizard, just the lock
    pocket.boot()
    world.run(5)
    assert "Tap to enter PIN" in pocket.screen() and "W A I S T E" not in pocket.screen()


def test_old_pocket_os_wipes_itself(world):
    pocket = world.computer(37, width=26, height=20)
    pocket.attach("back", "modem")
    # a pocket from the first pocket OS: set up, an accent, apps, chat keys
    (pocket.root / ".settings").write_text(
        '{["waiste.pocket.setup"]=true,["waiste.pocket.accent"]="lime",["waiste.apps"]="calc",'
        '["waiste.user"]="Old",["waiste.pocket.pin"]="1:abc",}')
    (pocket.root / "appdata").mkdir()
    (pocket.root / "appdata" / "chat-keys").write_text("{}")
    install(world, pocket, "POCKT")
    world.run(3)
    assert "W A I S T E" in pocket.screen(), pocket.screen()          # the wizard again
    assert not (pocket.root / "appdata" / "chat-keys").exists()
    settings = (pocket.root / ".settings").read_text()
    assert "lime" not in settings and "Old" not in settings and "waiste.pocket.os" in settings, settings
    # once set up it stays set up
    tap(world, pocket, "Get started", wait=0.5)
    pocket.type("New\n")
    world.run(0.5)
    pocket.boot()
    world.run(5)
    assert "W A I S T E" in pocket.screen()      # not finished: the wizard comes back, nothing wiped twice
    assert "waiste.pocket.os" in (pocket.root / ".settings").read_text()


def test_pocket_notifications_and_control_centre(world):
    pocket = world.computer(38, width=26, height=20)
    pocket.attach("back", "modem")
    pocket_setup(world, pocket)
    # an alarm in a minute: a banner, then it is in the notification centre
    (pocket.root / "appdata" / "os").mkdir(parents=True, exist_ok=True)
    now = pocket.lua.eval('require and nil') if False else None
    run = pocket.lua.globals()
    pocket.click(24, 1)                                   # control centre
    world.run(1)
    assert "Control Centre" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Silence", wait=0.5)
    assert "DND" in pocket.screen().splitlines()[0], pocket.screen()
    tap(world, pocket, "Silence", wait=0.5)
    tap(world, pocket, "Home", wait=0.5)
    open_app(world, pocket, "Calendar")
    tap(world, pocket, "Alarms", wait=0.5)
    tap(world, pocket, "Add", wait=0.5, below=1)
    hhmm = pocket.screen().splitlines()[0].split()[0]          # the time in the status bar
    h, m = map(int, hhmm.split(":"))
    m += 1
    if m == 60:
        h, m = (h + 1) % 24, 0
    pocket.type("\b" * 0)
    for _ in range(5):
        pocket.key("backspace")
    pocket.type("%02d:%02d\n" % (h, m))
    world.run(0.5)
    tap(world, pocket, "Once", wait=0.5)
    pocket.type("tea\n")
    world.run(0.5)
    assert "%02d:%02d" % (h, m) in pocket.screen() and "tea" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Calendar", wait=0.5, below=1)
    tap(world, pocket, "Home", wait=0.5)
    world.run(70, until=lambda: "tea" in pocket.screen())
    assert "Alarm" in pocket.screen() and "tea" in pocket.screen(), pocket.screen()   # the banner
    world.run(4)
    pocket.click(2, 1)                                    # notification centre
    world.run(1)
    screen = pocket.screen()
    assert "Notifications" in screen and "tea" in screen, screen
    tap(world, pocket, "Clear", wait=0.5, below=1)
    assert not any(line.startswith("ERROR") for line in pocket.logs), pocket.logs


def test_pocket_worm_and_timer_run(world):
    pocket = world.computer(31, width=26, height=20)
    pocket.attach("back", "modem")
    pocket_setup(world, pocket)
    open_app(world, pocket, "Worm")
    assert "Worm" in pocket.screen(), pocket.screen()
    if "Play" in pocket.screen():
        tap(world, pocket, "Play", wait=0.3)
    world.run(15)               # runs into the wall
    assert "game over" in pocket.screen().lower(), pocket.screen()
    tap(world, pocket, "Home", wait=0.5)
    open_app(world, pocket, "Timer")
    pocket.key("space")
    world.run(3.3)
    assert "00:03" in pocket.screen(), pocket.screen()
    tap(world, pocket, "Home", wait=0.5)
    assert pocket.on and not any(line.startswith("ERROR") for line in pocket.logs), pocket.logs


# websites

def test_website_with_lua_page_over_the_internet(world):
    net = internet(world)
    web = world.computer(13, width=51, height=19)
    web.attach("back", "modem", {"net": "b2"})
    (web.root / ".settings").write_text('{["waiste.web.domain"]="shop.waiste",}')
    install(world, web, "WEBSV")
    dns = net["dns"]
    dns.key("enter")                      # "+ add a domain"
    world.run(0.5)
    dns.type("shop.waiste\n")
    world.run(0.5)
    dns.type("100.2.0.1\n")
    world.run(30)
    assert "shop.waiste" in web.screen(), web.screen()
    fetch = (
        'local browser = require("browser")\n'
        'local body, err = browser.fetch("shop.waiste/guestbook", { name = "%s", text = "hi [x]" })\n'
        'print("page " .. tostring(body and body:match("%%- ([^\\n]*hi[^\\n]*)")) .. " " .. tostring(err))\n'
        'local home, err2 = browser.fetch("shop.waiste/")\n'
        'print("home " .. tostring(home and home:match("!title ([^\\n]+)")) .. " " .. tostring(err2))\n'
        'local missing = browser.fetch("shop.waiste/nope")\n'
        'print("missing " .. tostring(missing and missing:match("# ([^\\n]+)")))\n'
    )
    # a friend on the internet (ender/wireless modem, no router)
    run_client(world, net["friend"], 'rednet.open("top")\n' + fetch % "Bob")
    logs = net["friend"].logs
    assert "page Bob: hi (x) nil" in logs, logs[-6:]          # markup from visitors is escaped
    assert "missing Not found" in logs, logs[-6:]
    assert "home shop.waiste nil" in logs, logs[-6:]
    # someone in the central base: through their router and the internet
    lan = world.computer(5)
    lan.attach("back", "modem", {"net": "core"})
    shutil.copytree(world.github_root, lan.root, dirs_exist_ok=True)
    run_client(world, lan, 'rednet.open("back")\n' + fetch % "Cleo")
    assert "page Bob: hi (x) nil" in lan.logs, lan.logs[-6:]   # first guestbook line; Cleo's is counted below
    assert (web.root / "www-data" / "guestbook.txt").read_text().count("hi (x)") == 2
    # someone in the shop's own base: straight over the cable
    neighbour = world.computer(14)
    neighbour.attach("back", "modem", {"net": "b2"})
    shutil.copytree(world.github_root, neighbour.root, dirs_exist_ok=True)
    run_client(world, neighbour, 'rednet.open("back")\n' + fetch % "Dan")
    assert "missing Not found" in neighbour.logs, neighbour.logs[-6:]
    assert (web.root / "www-data" / "guestbook.txt").read_text().count("hi (x)") == 3
    assert "#20 /guestbook 200 (form)" in web.screen(), web.screen()


def test_pocket_browser_shows_a_site(world):
    net = internet(world)
    web = world.computer(13, width=51, height=19)
    web.attach("back", "modem", {"net": "b2"})
    (web.root / ".settings").write_text('{["waiste.web.domain"]="shop.waiste",}')
    install(world, web, "WEBSV")
    net["dns"].key("enter")
    world.run(0.5)
    net["dns"].type("shop.waiste\n")
    world.run(0.5)
    net["dns"].type("100.2.0.1\n")
    world.run(30)
    pocket = world.computer(32, width=26, height=20)
    pocket.attach("back", "modem")            # ender modem: on the internet
    pocket_setup(world, pocket)
    dock(world, pocket, 3, wait=8)            # Browser in the dock
    assert "shop.waiste" in pocket.screen(), pocket.screen()   # home page lists the domains
    pocket.key("l")
    world.run(0.3)
    pocket.type("shop.waiste/guestbook\n")
    world.run(8)
    screen = pocket.screen()
    assert "Guestbook" in screen and "nobody signed yet" in screen and "Sign" in screen, screen
    out = Path(__file__).resolve().parent / "out"
    out.mkdir(exist_ok=True)
    rows, pal = pocket.lua.globals()["__screenCells"](pocket.native)
    from render import render_monitor
    render_monitor([tuple(rows[i + 1][j + 1] for j in range(3)) for i in range(len(rows))], [pal[i + 1] for i in range(16)], out / "pocket-browser.png")


def test_mail_between_pockets_through_a_domain(world):
    net = internet(world)
    mail = world.computer(13, width=51, height=19)
    mail.attach("back", "modem", {"net": "b2"})
    (mail.root / ".settings").write_text('{["waiste.mail.domain"]="shop.waiste",}')
    install(world, mail, "MAILS")
    net["dns"].key("enter")
    world.run(0.5)
    net["dns"].type("shop.waiste\n")
    world.run(0.5)
    net["dns"].type("100.2.0.1\n")
    world.run(30)
    assert "shop.waiste" in mail.screen(), mail.screen()

    def make_mailbox(pocket, password):
        dock(world, pocket, 2)                                         # Mail
        tap(world, pocket, "Make a mailbox", wait=0.5)
        pocket.type("shop.waiste\n")                                  # after the "name@" it suggests
        world.run(0.5)
        pocket.type(password + "\n")
        world.run(6)
        assert "Inbox" in pocket.screen(), pocket.screen()

    bob = world.computer(42, width=26, height=20)
    bob.attach("back", "modem")
    bob.attach("left", "crypto")
    pocket_setup(world, bob, name="Bob")
    make_mailbox(bob, "hunter2")
    tap(world, bob, "Home", wait=0.5, below=1)
    alice = world.computer(43, width=26, height=20)
    alice.attach("back", "modem")
    alice.attach("left", "crypto")
    pocket_setup(world, alice, name="Arne")
    make_mailbox(alice, "s3cret")
    tap(world, alice, "Write", wait=0.5, below=1)
    tap(world, alice, "To", wait=0.5)
    alice.type("bob@shop.waiste\n")
    world.run(0.5)
    tap(world, alice, "Subject", wait=0.5)
    alice.type("Diamonds\n")
    world.run(0.5)
    tap(world, alice, "tap to write", wait=0.5)
    alice.type("found 12 at y=-54\n")
    world.run(0.5)
    tap(world, alice, "Send", wait=8, below=1)
    assert "Inbox" in alice.screen(), alice.screen()
    # Bob's pocket checks every minute: a notification, then the mail
    world.run(70)
    notes = (bob.root / "appdata" / "os" / "notifications").read_text()
    assert "Diamonds" in notes and "arne@shop.waiste" in notes, notes
    dock(world, bob, 2, wait=6)
    assert "arne@shop.waiste" in bob.screen() and "Diamonds" in bob.screen(), bob.screen()
    tap(world, bob, "Diamonds", wait=6)
    screen = bob.screen()
    assert "found 12" in screen and "signed" in screen and "FORGED" not in screen, screen
    # passwords never reach the server, only hashes
    accounts = (mail.root / "mail" / "accounts").read_text()
    assert "hunter2" not in accounts and "s3cret" not in accounts and "bob" in accounts
    assert not any(line.startswith("ERROR") for line in alice.logs + bob.logs + mail.logs)


def test_status_board_shows_the_network(world):
    net = internet(world)
    board = world.computer(15)
    board.attach("back", "modem", {"net": "b2"})
    board.attach("monitor_0", "monitor", (164, 81))
    install(world, board, "STATS")
    # some traffic through the router: a friend asks DNS (via the central router) a few times
    run_client(world, net["friend"],
        'local rpc = require("rpc")\nrednet.open("top")\n'
        'for i = 1, 5 do rpc.call("waiste_dns", "dns", "list", {}) sleep(20) end\n')
    world.run(200)
    assert board.on and not any(line.startswith("ERROR") for line in board.logs), board.logs
    text = "\n".join(row[0] for row in board.monitor_cells()[0])
    for word in ("BASES", "DHCP", "DNS", "PACKETS/MIN", "DROPPED/MIN"):
        assert word in text, word
    out = Path(__file__).resolve().parent / "out"
    out.mkdir(exist_ok=True)
    render_png(board, out / "status-network.png")
    # DNS goes away: the tile turns DOWN and an event says so
    net["dns"].on = False
    world.run(150)
    text = "\n".join(row[0] for row in board.monitor_cells()[0])
    assert "DNS doesn't answer" in text, text
    assert "relayed" in text and " 0 relayed" not in text, text   # the board's own checks went through the router
    render_png(board, out / "status-network-dns-down.png")


# CC: Infrastructure hardware (fake peripherals in the emulator)

def test_infra_tablet_skips_modem_question_and_shows_photos(world):
    tablet = world.computer(33, width=51, height=26)
    tablet.attach("back", "modem")                                   # built-in ender modem
    tablet.attach("top", "fullres_screen", {"w": 306, "h": 234, "handheld": True})
    pocket_setup(world, tablet, modem_question=False)
    screen = tablet.screen()
    assert "Photos" in screen and "Infra Tablet" not in screen, screen
    # 6 apps in a row on a tablet
    first_row = next(line for line in screen.splitlines() if "Contacts" in line)
    assert "Maps" in first_row and "Remote" in first_row, first_row
    assert "ender" in screen.splitlines()[0]                          # status bar: built-in ender modem
    open_app(world, tablet, "Photos", wait=8)
    shot = tablet.peripheral("top")
    assert shot.graphics, tablet.screen()
    assert shot.count() > 20000, shot.count()                         # a picture in true colour
    first = shot.blits
    tap(world, tablet, "Next", wait=8)                                # next picture, by tapping
    assert shot.blits > first and shot.graphics
    tap(world, tablet, "Home", wait=0.5)
    assert not shot.graphics and "Contacts" in tablet.screen()
    assert not any(line.startswith("ERROR") for line in tablet.logs), tablet.logs


def test_signed_chat_marks_a_faked_name(world):
    alice = world.computer(34, width=26, height=20)
    alice.attach("back", "modem")
    alice.attach("left", "crypto")
    pocket_setup(world, alice, name="Arne")
    bob = world.computer(35, width=26, height=20)
    bob.attach("back", "modem")
    bob.attach("left", "crypto")
    pocket_setup(world, bob, name="Bob")
    dock(world, bob, 1)                                                # Chat
    tap(world, bob, "Public", wait=0.5)
    assert "public, signed" in bob.screen(), bob.screen()
    dock(world, alice, 1)
    tap(world, alice, "Public", wait=0.5)
    alice.type("hello\n")
    world.run(1)
    screen = bob.screen()
    assert "Arne" in screen and "hello" in screen, screen
    assert "hello" in alice.screen()
    # someone else with their own crypto module claims to be Arne
    mallory = world.computer(36)
    mallory.attach("top", "modem")
    mallory.attach("left", "crypto", {"seed": 999})
    shutil.copytree(world.github_root, mallory.root, dirs_exist_ok=True)
    run_client(world, mallory,
        'rednet.open("top")\n'
        'local c = peripheral.wrap("left")\nc.generateKey()\n'
        'local m = { from = "Arne", text = "send diamonds", at = os.epoch("utc") }\n'
        'm.key = c.getPublicKey()\n'
        'm.sig = c.sign("waiste-chat\\0" .. m.from .. "\\0" .. m.text .. "\\0" .. tostring(m.at))\n'
        'rednet.broadcast(m, "waiste_chat")\n'
        'rednet.broadcast({ from = "Arne", text = "unsigned one" }, "waiste_chat")\n')
    world.run(1)
    screen = bob.screen()
    assert "!Arne" in screen and "send diamonds" in screen, screen
    assert "unsigned one" in screen, screen
    lines = screen.splitlines()
    unsigned = next(i for i, line in enumerate(lines) if "unsigned one" in line)
    assert "!Arne" not in lines[unsigned - 1], screen                 # unsigned: not marked as faked


def test_direct_messages_are_encrypted_and_groups_work(world):
    alice = world.computer(39, width=26, height=20)
    alice.attach("back", "modem")
    alice.attach("left", "crypto")
    pocket_setup(world, alice, name="Arne")
    bob = world.computer(40, width=26, height=20)
    bob.attach("back", "modem")
    bob.attach("left", "crypto")
    pocket_setup(world, bob, name="Bob")
    # Bob says hi in public, so Alice knows Bob's key; they add each other from Nearby later
    dock(world, bob, 1)
    tap(world, bob, "Public", wait=0.5)
    bob.type("hi all\n")
    world.run(1)
    tap(world, bob, "Chats", wait=0.5, below=1)
    tap(world, bob, "Home", wait=0.5, below=1)
    # Alice adds Bob as a contact with his computer id and messages him
    open_app(world, alice, "Contacts")
    tap(world, alice, "Add", wait=0.5, below=1)
    alice.type("Bob\n")
    world.run(0.5)
    tap(world, alice, "Computer", wait=0.5)
    alice.type("40\n")
    world.run(0.5)
    tap(world, alice, "Message", wait=0.5)
    assert "encrypted" in alice.screen(), alice.screen()
    # someone listening on the air
    eve = world.computer(41)
    eve.attach("top", "modem")
    shutil.copytree(world.github_root, eve.root, dirs_exist_ok=True)
    (eve.root / "prog.lua").write_text(
        'rednet.open("top")\n'
        'while true do local _, m = rednet.receive("waiste_chat")\n'
        'print("EVE text=" .. tostring(m.text) .. " box=" .. tostring(m.box ~= nil)) end\n')
    eve.boot("prog.lua")
    world.run(0.5)
    alice.type("secret base at 100 64 200\n")
    world.run(1)
    # the banner on Bob's pocket, and the message in his chat list
    world.run(3)
    dock(world, bob, 1)
    screen = bob.screen()
    assert "Arne" in screen, screen
    tap(world, bob, "Arne", wait=0.5)
    assert "secret base" in bob.screen(), bob.screen()
    # on the air it was encrypted: Bob's saved chat has it, nobody else got the text
    chats = (bob.root / "appdata" / "os" / "chats").read_text()
    assert "secret base" in chats
    assert not any("secret" in line for line in eve.logs), eve.logs
    # a group: both join "crew", Alice writes, Bob gets it
    tap(world, bob, "Chats", wait=0.5, below=1)
    tap(world, bob, "New", wait=0.5, below=1)
    tap(world, bob, "Join a group", wait=0.5)
    bob.type("crew\n")
    world.run(1)
    tap(world, alice, "Chats", wait=0.5, below=1)          # back to Bob's contact card
    tap(world, alice, "Contacts", wait=0.5, below=1)
    tap(world, alice, "Home", wait=0.5, below=1)
    dock(world, alice, 1)
    tap(world, alice, "New", wait=0.5, below=1)
    tap(world, alice, "Join a group", wait=0.5)
    alice.type("crew\n")
    world.run(1)
    alice.type("meet at spawn\n")
    world.run(1)
    assert "meet at spawn" in bob.screen(), bob.screen()
    assert not any(line.startswith("ERROR") for line in alice.logs + bob.logs)


def test_picture_frame_and_slideshow_on_fullres_screens(world, github):
    frame = world.computer(8, width=51, height=19)
    frame.attach("top", "modem")
    frame.attach("fullres_screen_0", "fullres_screen", {"w": 256, "h": 192})
    install(world, frame, "IMAGE")
    world.run(3)
    assert "Pictures for fullres_screen_0" in frame.screen(), frame.screen()
    frame.key("enter")
    world.run(1)
    frame.key("enter")                                                # show on the screen
    world.run(8)
    screen = frame.peripheral("fullres_screen_0")
    assert screen.count() > 5000, screen.count()
    assert not any(line.startswith("ERROR") for line in frame.logs), frame.logs

    disp = world.computer(9)
    disp.attach("top", "modem")
    disp.attach("fullres_screen_0", "fullres_screen", {"w": 256, "h": 192})
    install(world, disp, "DSPLY")
    world.run(15)
    screen = disp.peripheral("fullres_screen_0")
    assert disp.on and not any(line.startswith("ERROR") for line in disp.logs), disp.logs
    colours = set(v for v in screen.px.values())
    assert 0xEDEFF2 in colours and 0x8BC34A in colours, colours      # theme colours, not CC's 16


def test_fuel_signs_show_the_same_prices_everywhere(world):
    out = Path(__file__).resolve().parent / "out"
    out.mkdir(exist_ok=True)
    # a 4x6 sign in high quality (text scale 0.5) with a modem, one in normal quality without
    high = world.computer(44)
    high.attach("top", "modem")
    high.attach("monitor_0", "monitor", (79, 81))
    install(world, high, "FUELS")
    normal = world.computer(45)
    normal.attach("monitor_0", "monitor", (39, 40))
    (normal.root / ".settings").write_text('{["waiste.fuel.quality"]="normal",}')
    install(world, normal, "FUELS")
    tablet = world.computer(46)
    tablet.attach("fullres_screen_0", "fullres_screen", {"w": 128, "h": 192})
    install(world, tablet, "FUELS")
    world.run(5)

    def prices(comp):
        lines = comp.screen().splitlines()
        return [line.split()[1] for line in lines if line.startswith(("DIESEL", "GASOLINE", "CRUDE"))]

    first = prices(high)
    assert len(first) == 3 and first == prices(normal) == prices(tablet), (high.screen(), normal.screen())
    assert first[0].endswith("9") and first[1].endswith("9"), first      # x.xx9 like at a gas station
    for comp in (high, normal, tablet):
        assert comp.on and not any(line.startswith("ERROR") for line in comp.logs), comp.logs
    render_png(high, out / "fuel-high.png")
    render_png(normal, out / "fuel-normal.png")
    text = "\n".join(row[0] for row in high.monitor_cells()[0])
    assert text.strip(), "nothing on the sign"
    assert tablet.peripheral("fullres_screen_0").count() > 5000
    # a minecraft hour later (50 seconds): new prices, still the same on every sign
    changed = False
    for _ in range(4):
        world.run(50)
        now = prices(high)
        assert now == prices(normal) == prices(tablet), (now, prices(normal))
        changed = changed or now != first
    assert changed, first


def test_status_lights_and_chunk_loader(world):
    srv = world.computer(1)
    srv.attach("top", "modem")
    srv.attach("chunk_loader_0", "chunk_loader")
    install(world, srv, "DBSRV")
    board = world.computer(3)
    board.attach("top", "modem")
    board.attach("monitor_0", "monitor", (164, 81))
    board.attach("smart_light_0", "smart_light")
    board.attach("smart_light_1", "smart_light", {"group": "decor"})
    install(world, board, "STATS")
    world.run(30)
    assert srv.peripheral("chunk_loader_0").active
    light = board.peripheral("smart_light_0")
    assert light.colour == 0x22CC44 and light.brightness == 15, hex(light.colour)
    siren = world.computer(4)
    siren.attach("top", "modem")
    install(world, siren, "SIREN")                                    # no speaker: crashes
    world.run(40)
    assert light.colour == 0xFF2222, hex(light.colour)
    text = "\n".join(row[0] for row in board.monitor_cells()[0])
    assert "chunks loaded" not in text                               # hardware is in TRMNL, not the list
    # TRMNL-style detail: the status packet says what the server has
    run_client(world, board, 'rednet.open("top")\nlocal _, p = rednet.receive("waiste_status", 30)\nwhile p.id ~= 1 do _, p = rednet.receive("waiste_status", 30) end\nprint("hw " .. tostring(p.hardware))\n')
    assert "hw chunks loaded" in board.logs, board.logs[-3:]


def test_noise_on_led_panels(world):
    comp = world.computer(40)
    comp.attach("led_panel_0", "led_panel", {"w": 32, "h": 24})
    comp.attach("fullres_screen_0", "fullres_screen", {"w": 128, "h": 96})
    (comp.root / ".settings").write_text('{["waiste.noise.mode"]="bw",["waiste.noise.pixel"]=4,}')
    install(world, comp, "NOISE")
    world.run(3)
    panel, screen = comp.peripheral("led_panel_0"), comp.peripheral("fullres_screen_0")
    assert panel.blits > 5 and screen.blits > 5, (panel.blits, screen.blits)
    values = set(screen.px.values())
    assert values <= {0, 0xFFFFFF} and len(values) == 2, values      # black and white only
    # 4x4 blocks: each block is one colour
    for bx in range(0, 128, 4):
        block = {screen.getPixel(bx + dx + 1, dy + 1) for dx in range(4) for dy in range(4)}
        assert len(block) == 1, block
    comp.click(9, 5)                                                  # the Colour button
    world.run(2)
    assert len(set(screen.px.values())) > 50
    assert "mode colour" in comp.screen() and "2 screens" in comp.screen(), comp.screen()
    comp.click(8, 9)                                                  # pixel size - : 4 -> 2
    world.run(1)
    assert "size 2" in comp.screen(), comp.screen()
    assert not any(line.startswith("ERROR") for line in comp.logs), comp.logs
