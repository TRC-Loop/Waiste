# Waiste Industries

Minecraft (CC: Tweaked) scripts and branding for Waiste Industries, CPG and Proton.

## cc/

Each folder is one computer. Copy the files onto that computer with the same names.

| Folder | Computer | Notes |
|---|---|---|
| `display/` | advanced computer + 8x6 advanced monitor | slideshow: WAISTE INDUSTRIES, big clock, footer with time/date |
| `siren/` | computer + speaker | air raid siren, optional redstone toggle (`redstoneSide`) |
| `beep/` | computer + speaker | `startup.lua` note block beep, `sine.lua` generated tone |
| `db/dbserver/` | computer + wireless/ender modem | WaisteDB server, stores data in `/data` |
| `db/pocket/` | advanced wireless/ender pocket computer | WaisteDB app, browse and edit all tables |
| `db/companies/` | advanced computer + modem | creates `waiste/companies`, runs the app pinned to it |

WaisteDB: set the same `token` in `dbserver`, `dbapp` (both copies). rednet is not encrypted, the token only stops casual tampering.

WaisteDB protocol (rednet, protocol `waistedb`, host `waistedb`): request `{ op, token, reqId, db, table, id, values, columns }`, reply `{ ok, data | err, reqId }`.
Ops: `ping`, `listDbs`, `createDb`, `listTables`, `createTable` (also adds missing columns), `describe`, `list`, `get`, `insert`, `update`, `delete`.

Storage: default 1 MB per computer (`computer_space_limit` in `serverconfig/computercraft-server.toml`).

## branding/

`logos/` full logos, `symbols/` symbols only. SVG and PNG, each on the dark background and transparent.
Colours: bg `#0D1117`, text `#EDEFF2`, accent `#8BC34A`, dim `#6E7681`. Font: built in 5x7 pixel font (same as the CC display).

## tools/

Python helpers used to build and test (paths inside are absolute from the original session, adjust before use).

- `cpg.py`, `logos.py`, `symbols.py`: generate the logos and symbols (needs `rsvg-convert` for PNG)
- `sim.py`: runs a CC monitor script against stubbed CC APIs and renders a PNG preview (needs `lupa`, `Pillow`)
- `simdb.py`: runs dbserver + dbapp together headless and prints the screens
