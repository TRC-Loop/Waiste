# Waiste Industries

Minecraft (CC: Tweaked) programs and branding for Waiste Industries, CPG and Proton.

## Setup on a computer

Every computer runs the same small runtime. You install it once, enter a 5 letter code, and from then on it updates itself from this repo.

```
wget run https://raw.githubusercontent.com/TRC-Loop/Waiste/main/cc/install.lua
```

After the reboot it asks for the code. The DB app codes also ask for your name, which shows up in the DB history.

| Code | Program | Needs |
|---|---|---|
| `TRMNL` | network terminal: every computer, actions, apps, shell | advanced (pocket) computer + modem |
| `DBSRV` | WaisteDB server, data in `/data` | computer + wireless/ender modem |
| `DBAPP` | WaisteDB app, browse and edit everything | advanced (pocket) computer + modem |
| `COMPS` | WaisteDB app pinned to `waiste/companies` | advanced (pocket) computer + modem |
| `STATS` | status board: every computer, DB load, network (bases, router traffic, DHCP/DNS), events, clock | advanced computer + advanced monitor (8x6 best) + modem |
| `DSPLY` | slideshow: WAISTE INDUSTRIES, big clock, footer | advanced computer + advanced monitor (any size, 4x3 or bigger looks best) |
| `IMAGE` | picture frame: shows a picture from `images/` | advanced computer + advanced monitor (8x6 best) |
| `ROUTR` | router + firewall between your LAN (cable) and the internet (ender modem), live traffic log | computer + wired modem + ender modem (or a `WLESS`) |
| `WLESS` | wireless router: the ender modem of a router, placed somewhere else on the cable | computer + wired modem + ender modem |
| `DHCPS` | central address server: a static address for every computer, stored in WaisteDB | computer + wired modem (central base) |
| `DNSRV` | DNS server: domains are added on its screen, anyone can look them up | computer + wired modem (central base) |
| `WEBSV` | web server: pages from `/www`, `.lua` pages run on the server (like PHP) | computer + wired modem (in a base) |
| `POCKT` | pocket OS: home screen with widgets, chat, mail, contacts, calendar + alarms, maps, files, browser, store with games and tools, PIN lock. All by tapping | advanced pocket computer + ender modem (or wireless) |
| `MAILS` | mail server for a domain: mailboxes like `you@shop.waiste` for the pocket OS | computer + wired modem (in a base) |
| `NOISE` | random noise on LED panels / full-res screens: colour, grey or black+white, buttons on its screen change it live | computer + CC: Infrastructure LED panels or full-res screens |
| `FUELS` | gas station price sign: diesel, gasoline and crude oil, a new price every Minecraft hour, the same on every sign in the world | advanced computer + advanced monitor (4x6 looks best) or a full-res screen |
| `SIREN` | air raid siren | computer + speaker |
| `BEEPS` | beep on start and on redstone pulses | computer + speaker |

**Scripts from any link:** the last entry in the code list is `URL`. Type a link (pastebin, a GitHub file, any raw `.lua` URL) and the computer runs that script instead of a waiste program. `pastebin.com/abc` and GitHub `blob` links are turned into their raw links. The script is downloaded again at every update check and on boot, so editing the paste updates every computer that uses it. The link must be reachable by the CC http API (public, allowed in the CC config). Inside the script, `waiste.info.summary = "..."` shows a line on the status board.

The modem is optional for `DSPLY`, `IMAGE`, `SIREN` and `BEEPS`. Without one, the computer still updates itself but doesn't show up on the status board and doesn't get `update all`.

Monitors through wired modems: right-click the modem at the monitor to turn it on (chat shows `Peripheral "monitor_0" connected`), and give the computer its own wired modem on the same cable. `peripherals` in the shell lists what the computer sees. With several monitors on one network, the slideshow and the status board ask which one to use on their first start: every free monitor shows its name in big letters, and the list says which ones other waiste computers already use. The choice is saved; `waiste monitor` asks again.

An existing `startup.lua` is moved to `startup.old.lua`. The DB server keeps the existing `/data` and reads tables from the old version.

Requirements: http must be enabled in the CC config (it is by default), and this repo must be public, because the computers download from `raw.githubusercontent.com` without credentials.

### Updates

- Every computer checks for updates every 5 minutes and on every boot. A server-type program installs the update and reboots. The apps (`DBAPP`, `COMPS`) say "update ready" and install it when you quit.
- `waiste update all` on any computer with a modem tells every computer to check now.
- Files are downloaded from the exact commit the manifest was built from (CI writes it into the manifest), so a push never leaves a computer with new files next to an old manifest. GitHub caches the manifest itself for up to 5 minutes, so an update can take that long to show up. Every download is still checked against the manifest hash.

Command line (press ctrl+t to get to the shell):

```
waiste                 code, version, update source
waiste update [all]    check now, "all" asks every computer
waiste reboot all      reboot every computer
waiste code            pick a different code (removes the old program's files)
waiste monitor         pick a different monitor
waiste url <link>      run the script behind a link instead of a code
waiste setup           run the setup again (code, name, monitor)
waiste refresh         download every file again, repairs a broken install
waiste uninstall       remove waiste, /data stays
```

### Settings

Set with `set <name> <value>` in the shell (the CC settings API), and see the descriptions with `set`.

| Setting | Default | |
|---|---|---|
| `waiste.db.name` | | DNS name of the WaisteDB to use, e.g. `shop.waiste` for a friend's DB. Empty: the one on this network |
| `waiste.url` | | link of the script for the `URL` code |
| `waiste.user` | | your name in the DB history |
| `waiste.autoUpdate` | `true` | |
| `waiste.updateInterval` | `300` | seconds |
| `waiste.ref` | `main` | branch to update from, e.g. a test branch |
| `waiste.utcOffset` | | hours added to UTC for all clocks. If unset, the server's clock is used. No automatic summer time |
| `waiste.db.dataDir` | `/data` | e.g. `/disk/data` to store on a disk drive |
| `waiste.db.history` | `100` | changes kept per table for undo |
| `waiste.db.token` | empty | optional shared token, empty turns it off. Must match on server and apps |
| `waiste.display.monitor`, `waiste.status.monitor` | | monitor name, set by the picker on first start |
| `waiste.display.slideSeconds` | `6` | |
| `waiste.display.scale`, `waiste.status.scale` | `0.5` | monitor text scale |
| `waiste.siren.side` | | only sound while this side has redstone |
| `waiste.beep.side` | | beep on each redstone pulse on this side |
| `waiste.beep.mode` | `note` | `note` or `sine` |

## TRMNL

The network terminal, on an advanced (pocket) computer with a modem.

- **Network**: every waiste computer with its live status (online, offline, error, outdated). Tap one for details (version, uptime, disk, errors, program info) and actions:
  - every computer: **Update**, **Rename**, **Reboot**
  - `SIREN`: **Siren on / off / auto**. Auto follows the redstone side, or is always on if no side is set. The mode is saved on the siren.
  - `BEEPS`: **Beep**
  - `IMAGE`: **Picture**, to change what the frame shows
  - `DBSRV`: **Browse** the database
- **Database / Companies**: the full DB app runs inside TRMNL, and quitting it returns to TRMNL.
- **Pictures**: picks a picture for a frame. With several frames, you choose the frame first.
- **Sirens**: every siren, with its state.
- **Shell**: the CraftOS shell, `exit` goes back.
- **This computer**: your name, UTC offset, auto update, rename, check for updates.
- **Update all / Reboot all** for the whole network.

Remote commands go over `waiste_ctl` without a password, like the DB. Anyone on the server with a modem can send them.

## Picture frame

1. Upload a picture (png, jpg, gif, webp, bmp) to the `images/` folder on GitHub (Add file → Upload files).
2. CI converts it within about a minute. The result is `cc/images/<name>.wimg`, scaled to the monitor it is shown on. A picture with up to 16 colours that is at most 656x486 keeps its exact size: make it at the monitor's pixel size and it is drawn pixel for pixel (a 13x7 monitor at text scale 0.5 is 542x285, see `images/waiste-zug.png`).
3. The computer's screen lists the pictures. Click one, then **Show on monitor** or **Preview on this computer**. Use **(reload list)** after uploading. The choice is saved and comes back after a reboot.
4. Pictures are always downloaded fresh and never stored on the computer. When a picture changes on GitHub, the monitor updates within 5 minutes.

The picture shows on the monitor. The computer's screen only shows it as a preview, while you have the computer open, because computer blocks never show anything on their front face.

Quality: a monitor has 16 colours and each 2x3 pixel block holds 2 of them. The highest resolution is 328x243 pixels (8x6 monitor, text scale 0.5), and smaller monitors have fewer pixels: a 5x3 is about 200x114. Pictures with up to 16 colours (logos, pixel art) keep their exact colours without dithering. Photos get their own palette with dithering and come out grainy. Small text in a picture can't be read below a few pixels per letter. To delete a picture, delete it from `images/`.

## Fuel prices (`FUELS`)

A gas station sign with LED prices for **diesel**, **gasoline** (per litre) and **crude oil** (per barrel), with date and time and "(C) Waiste Industries" in the footer. Made for a 4x6 monitor (4 wide, 6 high); other sizes work too, and wide signs put the prices side by side.

- **Same prices everywhere:** prices come only from the Minecraft day and hour, through a fixed formula with no randomness from the computer. Every sign in the world shows the same numbers, with or without a modem or network. They change every Minecraft hour (50 real seconds), and the LEDs flicker when they change. Signs can be up to a second apart right at the change.
- **Quality:** `set waiste.fuel.quality high` (default, text scale 0.5, sharp) or `normal` (text scale 1, bigger pixels, plain-text footer).
- `set waiste.fuel.currency EUR` changes the currency (`$` by default; letters, digits and `$` work, a `€` sign does not exist on CC).
- `set waiste.fuel.monitor <name>` picks the monitor when there are several.

The date and time in the footer are real-world time, like the clock on `DSPLY`.

## Network: LAN, router, internet

Ender modems are public: everyone on the server can read and fake everything sent over them. Keep your computers on **wired modems only** (the LAN), and give one computer the ender modem: the router (`ROUTR`). It never lets in waiste's control traffic (`reboot all` and so on), lets in the services your LAN computers host (like WaisteDB, or only the ones in `waiste.router.expose`), and shows every packet live. The ender modem must sit directly on the computer, not on a cable or a wired modem block. The ender modem can also sit on a separate wireless router (`WLESS`) on the same cable.

Every computer gets a static address from the central address server (`DHCPS`), e.g. `10.2.0.5`, and the DNS server (`DNSRV`) turns names like `shop.waiste` into addresses. `waiste` in the shell shows a computer's address. Setup of the central servers, the address plan and the security notes: [docs/network.md](docs/network.md).

## Pocket OS (`POCKT`)

Put an **ender modem** in an **advanced pocket computer** (craft them together) and install `POCKT`. An ender modem works at any distance and in every dimension. A wireless modem works too, but only reaches about 64 blocks (more when high up). A normal (grey) pocket computer runs it without colours and without touch.

Everything works by **tapping**. The keyboard is only needed to type text (names, messages); arrow keys, enter and tab work as extras.

The first start runs a welcome wizard: your name, theme and colour, which modem it has, an optional PIN (a PIN pad) and the apps you want. Settings can change all of it and run the wizard again. **A pocket from the first pocket OS wipes its pocket data once** (apps, app data, chats, PIN, pocket settings) and runs the wizard again; `Settings > Reset pocket` does the same on purpose.

- **Home:** apps on pages (swipe, or tap the dots), a clock widget with the date and the next alarm, a dock with Chat, Mail, Browser and Settings. Red badges count what's new.
- **Status bar:** tap the time for the **notification centre**, the right side for the **control centre** (modem on/off, silence banners, share location, light/dark, animations, sounds, lock).
- **Chat:** the public channel, **groups** (a group is a name: everyone who joins the same name is in it) and **direct messages** to contacts. Public and group messages can be read by anyone in range.
- **Mail:** a mailbox like `you@shop.waiste` on a mail server (`MAILS`, below). New mail shows up as a notification within a minute.
- **Contacts:** name, computer id and mail address. **Nearby** lists the Waiste computers around: tap one to add it.
- **Calendar:** a month view with events, and **alarms** (once, daily, weekdays) that ring with a banner and a chime in any app.
- **Maps:** your GPS position (needs `gps host` computers, like plain CC), saved places with distance and direction, a small map, and friends who share their location.
- **Files:** browse the disk, read text files, run programs, rename, copy, delete, new folders.
- **Browser** (websites, below), **Remote** (the network terminal), **Database** (the WaisteDB app), **Photos** (Infra handhelds), **Shell**.
- **Store:** Calc (scientific, crafting math, history), Convert (stacks, shulkers, nether coordinates, time), Todo, Notes, Timer, Paint (save pictures, use one as wallpaper), and games: Mines, Merge, Drop, Paddle, Worm.
- **Look:** themes Dark, Light, Retro and High contrast, nine accent colours, wallpapers (plain, horizon, dots or a painting). Apps zoom open, screens slide, the lock screen fades; `Animations` turns it off.
- **Lock:** with a PIN, the pocket starts locked and ctrl+t is ignored on the lock screen. It keeps friends out, not admins or someone who holds ctrl+t while it boots: CC has no real security on the computer itself.

Hover effects need `mouse_move` events. CraftOS-PC sends them; CC: Tweaked in Minecraft doesn't, so in the game buttons light up when they are pressed instead.

**Apps** are lua files in `/apps`. Your own go there too and show up on the home screen. An app gets a global `app` (`cc/waiste/lib/appkit.lua`): `app.header(title)` draws the status and navigation bar ("«Home"), `app.button(x, y, label, opts)` draws a button, `app.event(...)` turns an event into a button id (`"close"` for «Home), `app.ask`, `app.confirm`, `app.message`, `app.list`, `app.load`/`app.save` (data in `/appdata`), `app.notify(title, text)`, and `app.C` for the theme's colours. Store apps live in `cc/apps/` and `apps` in `cc/roles.json`. Apps are code with full access to the pocket, so the store only offers apps from this repo (reviewed by pull request), never from websites.

## Mail (`MAILS`)

A mail server hosts the mailboxes of one domain. Pockets send mail straight to the recipient's domain through DNS and the routers, like websites.

1. Put a computer with a wired modem on a base's cable and run `set waiste.mail.domain shop.waiste` in its shell (the domain you want; without it the server calls itself `mail-<id>`).
2. Install `MAILS` on it.
3. On the DNS server, add the domain and point it at the base router's public address (`100.<base>.0.1`). If the base already has a website under that domain, that entry is already there and serves both.
4. In the central base only: the central router opens just what's listed in `waiste.router.expose`, so add `waiste_mail` there (e.g. `set waiste.router.expose waiste_dhcp,waiste_dns,waiste_http,waiste_mail`). Other bases forward mail by the domain without any setting.
5. On a pocket: **Mail > Make a mailbox**, `you@shop.waiste` and a password.

`set waiste.mail.open false` on the server stops new mailboxes; existing ones keep working. A mailbox holds 200 messages of up to 4000 characters.

The password never leaves the pocket: the server only stores a hash of the address and password, which the pocket sends with each request. Someone listening on an ender modem can catch that hash and replay it, so a mailbox is private among friends, not against a determined snoop. Mail and messages are not encrypted on the way. Direct chat messages between two pockets with crypto modules are.

## CC: Infrastructure (optional)

Everything above runs on plain CC: Tweaked. With the [CC: Infrastructure](https://github.com/PalisadeMC/ccinfra) mod installed, the programs also use its hardware when it's there:

| Program | Uses |
|---|---|
| every computer | reports its ccinfra hardware (crypto, screens, chunk loader, power in watts) in the status broadcast; TRMNL shows it under **hardware** |
| servers (everything not interactive) | switch on a **chunk loader** on their cable, so DHCP, DNS and DB servers keep running with nobody around. `set waiste.chunkLoader false` stops that for one computer |
| `POCKT` | **Infra Pocket / Infra Tablet**: no modem question (ender modem built in), 6 apps per row on the tablet, **Photos** in full colour on the pixel screen. A **crypto module** upgrade on a CC pocket computer signs chat messages, mail and shared locations, and encrypts direct messages (see below) |
| `IMAGE` | **full-res screens and LED panels** next to monitors in the monitor list; pictures there are drawn in true colour |
| `DSPLY` | full-res screens and LED panels: the same slides in the theme's real colours |
| `FUELS` | full-res screens: the price sign in its real colours |
| `STATS` | **smart lights and LED strips** on its cable show the state: green fine, orange warning, red crash. `set waiste.status.lights <group>` drives only one light group, `off` none. Computers without power (PoE) show in red |
| `SIREN`, `BEEPS` | an **advanced speaker** if there is one (it has no note block sounds, so `BEEPS` plays its tone) |
| `ROUTR` | logs when a **fibre** line on its cable goes up or down |

**Signed chat and mail:** with a crypto module, every chat message and mail carries a signature. The first key seen for a name is remembered on each pocket. A later message with that name and another key shows in red with a `!`; a mail says whether it is signed, by a known key, or forged. This is trust on first use: whoever chats first with a name owns it on that pocket, and chat replays within 2 minutes aren't caught. A central certificate authority (the mod's `ccinfra.ca`) would fix both and is the next step.

**Encrypted direct messages:** when both pockets have a crypto module and know each other's key (after the first signed message), direct messages are encrypted for the other pocket's key. Public and group chat can't be: everyone may read them.

A full-res screen has 32 pixels per block by default (`screens.pixelsPerBlock`), so an 8x6 wall is 256x192: true colour, but fewer pixels than a CC monitor's teletext at text scale 0.5. The status board therefore stays on CC monitors. Raise `pixelsPerBlock` on the server for sharper screens.

## Websites (`WEBSV`)

A web server in any base serves pages to every browser: the pocket OS, TRMNL (**Browser**) and anyone on the internet. Pages are not HTML: CC computers can't run a real browser engine, so pages are written in a small text format (WML) and can't contain scripts. A site can't run code on a visitor's computer.

Set it up:

1. On a computer with a wired modem on the base's cable: `set waiste.web.domain shop.waiste`, then install `WEBSV`. The first start creates an example site in `/www` (home, about, a guestbook).
2. On the DNS server: **+ add a domain**, `shop.waiste`, and the base router's public address (`100.N.0.1`, shown on the router's screen).
3. Open `shop.waiste` in a browser. Edit the pages with `edit /www/index.wml`.

WML, one thing per line:

```
!title My shop          tab title
# Big heading
## Small heading
Normal text, with {lime}colours{/} and [links](/about) or [other sites](bank.waiste/).
- a list item
> a quote
---
[input name: Your name]
[button Send -> /order]
```

**Server-side Lua (like PHP):** a page can be a `.lua` file. It runs on the web server for every visit and returns the page as WML text. It gets `request` (path, host, from), `form` (the fields a button sent), `db()` (a WaisteDB connection), `escape(text)` (makes visitor text safe to put into a page) and `clock`. The example `/www/guestbook.lua` writes the form into a file. The visitor only gets text back, so a page can't hurt the visitor. It can still break or fill up the web server, so be careful with what a form can do.

## WaisteDB

The app has these features:

- **Search, filter, sort, pages:** Find searches every column. Filter takes a column, an operator (contains, =, not =, <, >, <=, >=) and a value, and filters stack. Sort works on any column in either direction. Pages hold 50 rows.
- **Columns:** each column has a type (text, number, yes/no) and can be required and/or unique. You can add, rename, retype or drop a column. A type change converts every row first, and if any row fails the conversion nothing changes.
- **Tables and databases:** create, rename and drop them.
- **History and undo:** every row change is logged with who made it, when, and the before and after values. Undo reverts the newest row change. Undo stops at a schema change (a column or table change), because older row snapshots no longer match the columns.

Column syntax, used for new tables, the Add column dialog and the client library: `name!,email*,employees:number,active:bool`. `!` means required, `*` means unique, and the type is `text` if you leave it out.

On disk, a database is a folder and a table is one file. Each write goes to a `.tmp` file first, and the old file is kept as `.bak` until the new one is in place. After a crash, the server loads whichever of the three is intact, so at most the last write is lost. When the disk is full, the write fails and the old data stays.

Limits: the default CC disk is 1 MB per computer (`computer_space_limit` in `serverconfig/computercraft-server.toml`), or use a disk drive via `waiste.db.dataDir`. Values are at most 256 characters, and each table is rewritten in full on every write. That's fine up to a few thousand rows per table. Beyond that, split the data into more tables.

Security: rednet is not encrypted and the server accepts every computer. That's fine on a server with friends. Anyone with a modem and the protocol name can read and change the data. The optional token only stops accidents, because anyone listening on rednet can read it.

### Client library

Other programs on a waiste computer can use the DB through `waiste/lib/waistedb.lua`:

```lua
package.path = "/waiste/lib/?.lua;" .. package.path
local waistedb = require("waistedb")
local db = assert(waistedb.connect())
local companies = db:table("waiste", "companies")
companies:ensure("name!,owner,employees:number")
assert(companies:insert({ name = "Acme", employees = 12 }))
local page = assert(companies:list({ search = "acme", sort = "name", limit = 10 }))
for _, row in ipairs(page.rows) do print(row.id, row.name) end
local all = companies:all({ where = { { "employees", ">", 5 } } })
```

Every call returns the data, or `nil` and an error.

### Protocol

rednet protocol `waistedb`, server hosts as `waistedb`. Request `{ op, reqId, user, token, db, table, ... }`, reply `{ ok, data | err, reqId }`.

| Op | Fields | Returns |
|---|---|---|
| `ping`, `stats` | | version / request and row counts |
| `listDbs`, `createDb`, `dropDb`, `renameDb` | `db`, `to` | |
| `listTables` | `db` | `{ name, rows, columns }` per table |
| `createTable` | `columns` (specs) | also adds missing columns to an existing table |
| `dropTable`, `renameTable`, `describe` | `to` | |
| `addColumn`, `renameColumn`, `dropColumn`, `alterColumn` | `column`, `to`, `type`, `required`, `unique` | columns |
| `list` | `search`, `where = {{col, op, value}}`, `sort`, `desc`, `offset`, `limit` (max 200) | `{ rows, total, offset }` |
| `get`, `insert`, `update`, `delete` | `id`, `values` | row |
| `history`, `undo` | `offset`, `limit` | `{ entries, total }` / `{ undone }` |

Every computer also broadcasts its status on `waiste_status` every 10 s, and listens on `waiste_ctl` for `{ cmd = "update" | "reboot" | "label" | "monitors", target = id | code | nil }`. Program specific: `{ cmd = "siren", mode = "on" | "off" | "auto" }`, `{ cmd = "beep" }`, `{ cmd = "showImage", name }`.

## Repo layout

- `cc/`: mirrors the computer's disk. `cc/waiste/...` is installed to `/waiste/...`.
  - `roles.json`: codes, and the files each code needs
  - `manifest.json`: generated by CI, don't edit it by hand
  - `waiste/boot.lua`: runtime (code prompt, updates, restart after crashes, status broadcast)
  - `waiste/lib/`: shared libraries, `waiste/roles/`: one file per program
  - `apps/`: pocket OS apps for the store
  - `images/`: converted pictures, generated by CI
- `images/`: pictures for the picture frame, converted by `tools/images.py` into `cc/images/` (also done by CI)
- `tools/manifest.py`: builds `cc/manifest.json`
- `tools/test/`: a small CC emulator (Lua 5.2 via `lupa`) that runs several computers with rednet and a fake GitHub, plus end-to-end tests. `python3 -m pytest tools/test`. Monitor previews end up in `tools/test/out/`.
- `.github/workflows/deploy.yml`: on every push to `main` it runs the tests, and only if they pass it rebuilds and commits `cc/manifest.json`. The computers only install what the manifest lists, so untested code never reaches them.

To add a program: put it in `cc/waiste/roles/`, add a code to `cc/roles.json`, and push.

## branding/

`logos/` holds the full logos and `symbols/` the symbols alone. Each is in SVG and PNG, on the dark background and transparent.
Colours: bg `#0D1117`, text `#EDEFF2`, accent `#8BC34A`, dim `#6E7681`. Font: the 5x7 pixel font from `cc/waiste/lib/pixel.lua`.

`tools/cpg.py`, `tools/logos.py` and `tools/symbols.py` generated them. They import a module from `/home/claude/logo`, which was not in the upload, so they don't run as they are.
