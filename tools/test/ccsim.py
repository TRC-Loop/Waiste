"""Tiny CC: Tweaked world for tests: several computers, virtual time, rednet and a fake github.

Each computer is its own Lua 5.2 state (CC is Lua 5.2 based) with the apis from ccsim.lua.
Its disk is a folder, github raw urls are served from a local copy of cc/.
"""
import heapq
import json
import shutil
from pathlib import Path

from lupa import lua52

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
SIM_LUA = (HERE / "ccsim.lua").read_text(encoding="latin-1")
RAW = "https://raw.githubusercontent.com/"


class Reboot(Exception):
    pass


class Computer:
    def __init__(self, world, cid, root, width=51, height=19, label=None):
        self.world, self.id, self.root = world, cid, Path(root)
        self.root.mkdir(parents=True, exist_ok=True)
        self.width, self.height = width, height
        self.label = label
        self.logs = []
        self.peripherals = []   # (name, kind, extra) re-attached on every boot
        self.fail_writes = False
        self.boots = 0
        self.on = False

    # lifecycle

    def boot(self, program="startup.lua", args=()):
        self.boots += 1
        self.queue = []
        self.filter = None
        self.rebooting = False
        self.off = False
        self.hosts = set()
        self.lua = lua52.LuaRuntime(encoding="latin-1", unpack_returned_tuples=True)
        py = self.lua.table_from(self._py_api())
        self.lua.execute(SIM_LUA, py)
        g = self.lua.globals()
        self.monitors = {}
        for name, kind, extra in self.peripherals:
            if kind == "monitor":
                self.monitors[name] = g["__attachMonitor"](name, *extra)
            else:
                if kind == "modem":
                    g["__attachModem"](name, "net" not in (extra or {}))
                elif g["__fake_" + kind] is not None:
                    g["__fake_" + kind](name, self.lua.table_from(extra or {}))
                else:
                    g.peripheral.attach(name, kind, self.lua.table_from(extra or {}))
        self.native = g["__native"]
        if program is None:
            self.co = None
        else:
            runner = self.lua.eval(
                "function(path, ...) local args = table.pack(...) __co = coroutine.create(function()"
                " shell.run(path, table.unpack(args, 1, args.n)) end) end"
            )
            runner(program, *args)
            self.co = True
        self._resume = self.lua.eval("function(...) return coroutine.resume(__co, ...) end")
        self._status = self.lua.eval("function() return coroutine.status(__co) end")
        self.on = True
        self.step(())

    def attach(self, name, kind, extra=None):
        self.peripherals.append((name, kind, extra))

    def _py_api(self):
        w = self.world

        def path(p):
            p = str(p).strip("/")
            full = (self.root / p).resolve()
            assert str(full).startswith(str(self.root.resolve())), p
            return full

        def fs_delete(p):
            f = path(p)
            if f.is_dir():
                shutil.rmtree(f)
            elif f.exists():
                f.unlink()

        def fs_write(p, s):
            f = path(p)
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(s.encode("latin-1"))

        def fs_read(p):
            f = path(p)
            return f.read_bytes().decode("latin-1") if f.is_file() else None

        def fs_move(a, b):
            path(b).parent.mkdir(parents=True, exist_ok=True)
            path(a).rename(path(b))

        def fs_copy(a, b):
            path(b).parent.mkdir(parents=True, exist_ok=True)
            if path(a).is_dir():
                shutil.copytree(path(a), path(b))
            else:
                shutil.copy(path(a), path(b))

        def lua_list(items):
            return self.lua.table_from(items)

        def json_decode(s):
            def conv(v):
                if isinstance(v, dict):
                    return self.lua.table_from({k: conv(x) for k, x in v.items()})
                if isinstance(v, list):
                    return self.lua.table_from([conv(x) for x in v])
                return v
            try:
                return conv(json.loads(s))
            except ValueError:
                return None

        def reboot():
            self.rebooting = True

        def shutdown():
            self.off = True

        def set_label(label):
            self.label = label

        return {
            "id": self.id,
            "term_width": self.width,
            "term_height": self.height,
            "free_space": 1000000,
            "fail_writes": lambda: self.fail_writes,
            "fs_exists": lambda p: path(p).exists(),
            "fs_isdir": lambda p: path(p).is_dir(),
            "fs_makedir": lambda p: path(p).mkdir(parents=True, exist_ok=True),
            "fs_list": lambda p: lua_list(sorted(x.name for x in path(p).iterdir())),
            "fs_delete": fs_delete,
            "fs_move": fs_move,
            "fs_copy": fs_copy,
            "fs_read": fs_read,
            "fs_write": fs_write,
            "json_decode": json_decode,
            "queue": lambda *ev: self.queue.append(ev),
            "start_timer": lambda t: w.start_timer(self, t),
            "cancel_timer": lambda i: w.cancel_timer(i),
            "clock": lambda: w.time,
            "epoch": lambda: int(w.epoch_base + w.time * 1000),
            "get_label": lambda: self.label,
            "set_label": set_label,
            "reboot": reboot,
            "shutdown": shutdown,
            "log": lambda s: self.logs.append(str(s)),
            "modem_transmit": lambda name, ch, reply, text: w.transmit(self, name, ch, reply, text),
            "http_get": w.http_get,
        }

    # events

    def push(self, *event):
        self.queue.append(event)

    def step(self, event):
        """Resumes the program with one event, honouring its filter like CC does."""
        if not self.on or self.co is None:
            return
        if event and self.filter is not None and event[0] != self.filter and event[0] != "terminate":
            return
        result = self._resume(*event)
        if isinstance(result, tuple):
            ok, value = result[0], (result[1] if len(result) > 1 else None)
        else:
            ok, value = result, None
        if not ok:
            self.logs.append(f"CRASH {value}")
            self.on = False
            return
        if self._status() == "dead":
            self.on = False
            return
        self.filter = value
        if self.rebooting:
            self.boot()
        elif self.off:
            self.on = False

    def run_queue(self):
        ran = False
        while self.on and self.queue:
            ev = self.queue.pop(0)
            self.step(ev)
            ran = True
        return ran

    # input helpers

    def type(self, text):
        for ch in text:
            if ch == "\n":
                self.push("key", self.lua.globals()["keys"]["enter"])
            else:
                self.push("char", ch)

    def key(self, name):
        self.push("key", self.lua.globals()["keys"][name])

    def click(self, x, y):
        self.push("mouse_click", 1, x, y)

    # screens

    def screen(self):
        return self.lua.globals()["__screenText"](self.native)

    def peripheral(self, name):
        return self.lua.globals().peripheral.wrap(name)

    def monitor_cells(self, name="monitor_0"):
        rows, palette = self.lua.globals()["__screenCells"](self.monitors[name])
        return [tuple(rows[i + 1][j + 1] for j in range(3)) for i in range(len(rows))], [palette[i + 1] for i in range(16)]


class World:
    def __init__(self, tmp, github_root=None):
        self.tmp = Path(tmp)
        self.time = 0.0
        self.epoch_base = 1765000000000
        self.timers = []
        self.timer_owner = {}
        self.next_timer = 1
        self.computers = {}
        self.github_root = Path(github_root or REPO / "cc")
        self.commits = {}   # commit id -> folder with cc/ as it was in that commit
        self.http_log = []
        self.urls = {}   # other links: url -> body
        self.transmissions = []   # (computer id, modem, channel, text) of everything sent

    def computer(self, cid, key=None, **kw):
        """key: a second computer with the same id (a copy) shares the disk, like in CC."""
        c = Computer(self, cid, self.tmp / f"computer{cid}", **kw)
        self.computers[key if key is not None else cid] = c
        return c

    def start_timer(self, comp, seconds):
        tid = self.next_timer
        self.next_timer += 1
        heapq.heappush(self.timers, (self.time + max(0.05, float(seconds or 0)), tid))
        self.timer_owner[tid] = comp
        return tid

    def later(self, comp, seconds, *event):
        """Queues an event for a computer after some virtual time (e.g. speaker_audio_empty)."""
        tid = self.next_timer
        self.next_timer += 1
        heapq.heappush(self.timers, (self.time + seconds, tid))
        self.timer_owner[tid] = (comp, event)

    def speaker(self, comp, played):
        """A speaker like CC's: takes a buffer, is full for its play time, then sends speaker_audio_empty."""
        state = {"busy_until": 0.0}

        def play_audio(buffer, volume=None):
            if self.time < state["busy_until"]:
                return False
            n = len(buffer)
            state["busy_until"] = self.time + n / 48000
            played.append(n)
            self.later(comp, n / 48000, "speaker_audio_empty", "left")
            return True

        return {"playAudio": play_audio, "playNote": lambda *a: True, "stop": lambda *a: True}

    def cancel_timer(self, tid):
        self.timer_owner.pop(tid, None)

    @staticmethod
    def modem_network(extra):
        """attach(name, "modem") is wireless, {"net": "lan1"} is a wired modem on cable lan1."""
        net = (extra or {}).get("net")
        return ("wire", net) if net else ("air", None)

    def transmit(self, sender, name, channel, reply, text):
        net = None
        for n, kind, extra in sender.peripherals:
            if n == name and kind == "modem":
                net = self.modem_network(extra)
        self.transmissions.append((sender.id, name, channel, text))
        for c in list(self.computers.values()):
            if not c.on:
                continue
            for n, kind, extra in c.peripherals:
                if kind == "modem" and self.modem_network(extra) == net and not (c is sender and n == name):
                    c.lua.globals()["__modemDeliver"](n, channel, reply, text)

    def http_get(self, url):
        self.http_log.append(url)
        plain = url.split("?n=")[0].split("&n=")[0]   # the per-request part waiste adds
        if plain in self.urls:
            return self.urls[plain], None
        if not url.startswith(RAW):
            return None, "blocked"
        rest = url[len(RAW):].split("?")[0]
        parts = rest.split("/", 3)   # owner, repo, ref, path
        if len(parts) < 4 or not parts[3].startswith("cc/"):
            return None, "Not Found"
        root = self.commits.get(parts[2], self.github_root)   # a commit id, else the branch
        f = root / parts[3][3:]
        if not f.is_file():
            return None, "Not Found"
        return f.read_bytes().decode("latin-1"), None

    def run(self, seconds, until=None):
        """Runs every computer until `seconds` of virtual time passed or until() is true."""
        end = self.time + seconds
        while True:
            busy = True
            while busy:
                busy = False
                for c in list(self.computers.values()):
                    busy = c.run_queue() or busy
                if until and until():
                    return True
            if not self.timers or self.timers[0][0] > end:
                self.time = end
                return False
            t, tid = heapq.heappop(self.timers)
            self.time = max(self.time, t)
            owner = self.timer_owner.pop(tid, None)
            if isinstance(owner, tuple):
                comp, event = owner
                if comp.on:
                    comp.push(*event)
            elif owner and owner.on:
                owner.push("timer", tid)
