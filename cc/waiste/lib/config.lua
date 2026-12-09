-- all waiste settings, stored with the CC settings api in /.settings
-- change one in the shell with: set <name> <value>
local M = {}

M.DEFS = {
  ["waiste.role"] = { type = "string", description = "5 letter code of the program this computer runs" },
  ["waiste.url"] = { type = "string", description = "link of the script this computer runs with the code URL" },
  ["waiste.user"] = { type = "string", description = "your name, shown in the db history" },
  ["waiste.repo"] = { type = "string", default = "TRC-Loop/Waiste", description = "github repo the updates come from" },
  ["waiste.ref"] = { type = "string", default = "main", description = "branch the updates come from" },
  ["waiste.autoUpdate"] = { type = "boolean", default = true, description = "install updates on its own" },
  ["waiste.updateInterval"] = { type = "number", default = 300, description = "seconds between update checks" },
  ["waiste.statusInterval"] = { type = "number", default = 10, description = "seconds between status broadcasts" },
  ["waiste.utcOffset"] = { type = "number", description = "hours added to UTC for clocks, unset uses the server clock" },

  ["waiste.db.token"] = { type = "string", default = "", description = "optional shared db token, empty turns it off" },
  ["waiste.db.timeout"] = { type = "number", default = 3, description = "seconds to wait for the db server" },
  ["waiste.db.dataDir"] = { type = "string", default = "/data", description = "where the db server keeps its files" },
  ["waiste.db.history"] = { type = "number", default = 100, description = "changes kept per table for undo" },

  ["waiste.display.scale"] = { type = "number", default = 0.5, description = "monitor text scale of the slideshow" },
  ["waiste.display.slideSeconds"] = { type = "number", default = 6, description = "seconds per slide" },
  ["waiste.display.monitor"] = { type = "string", description = "monitor name for the slideshow, e.g. monitor_0, unset uses the first one" },
  ["waiste.fuel.monitor"] = { type = "string", description = "monitor name for the fuel price sign" },
  ["waiste.fuel.quality"] = { type = "string", default = "high", description = "fuel price sign: high (text scale 0.5) or normal (scale 1)" },
  ["waiste.fuel.currency"] = { type = "string", default = "$", description = "currency on the fuel price sign, e.g. $ or EUR" },
  ["waiste.status.monitor"] = { type = "string", description = "monitor name for the status board, e.g. monitor_1, unset uses the first one" },
  ["waiste.status.scale"] = { type = "number", default = 0.5, description = "monitor text scale of the status board" },
  ["waiste.image.monitor"] = { type = "string", description = "monitor name for the picture frame" },
  ["waiste.image.name"] = { type = "string", description = "picture shown by the picture frame" },
  ["waiste.image.scale"] = { type = "number", default = 0.5, description = "monitor text scale of the picture frame, 0.5 is the sharpest" },
  ["waiste.siren.side"] = { type = "string", description = "only sound while this side has redstone, unset is always on" },
  ["waiste.siren.mode"] = { type = "string", default = "auto", description = "on, off, or auto (follows waiste.siren.side)" },
  ["waiste.beep.side"] = { type = "string", description = "beep on each redstone pulse on this side" },
  ["waiste.router.expose"] = { type = "string", default = "auto", description = "auto: every service hosted on the LAN. or a comma separated list, protocol[=hostname], e.g. waistedb" },
  ["waiste.router.block"] = { type = "string", default = "", description = "protocols never let in, comma separated (waiste control traffic is always blocked)" },
  ["waiste.router.rateLimit"] = { type = "number", default = 30, description = "requests per 10 seconds one internet computer may send" },
  ["waiste.router.uplink"] = { type = "number", description = "id of the wireless router (WLESS) a router without ender modem uses, set on first start" },
  ["waiste.uplink.router"] = { type = "number", description = "id of the router this wireless router belongs to, unset to give it to another router" },
  ["waiste.address"] = { type = "string", description = "this computer's address from the DHCP server, e.g. 10.2.0.5 (set automatically)" },
  ["waiste.router.base"] = { type = "number", description = "base number from the central DHCP server (set automatically)" },
  ["waiste.db.name"] = { type = "string", description = "DNS name of the WaisteDB to use, e.g. shop.waiste. empty: the one on this network" },
  ["waiste.web.domain"] = { type = "string", description = "the web server's domain, e.g. shop.waiste. add it on the DNS server too" },
  ["waiste.mail.domain"] = { type = "string", description = "the mail server's domain, e.g. shop.waiste. add it on the DNS server too" },
  ["waiste.mail.open"] = { type = "boolean", default = true, description = "mail server: anyone may make a mailbox (false: no new ones)" },
  ["waiste.web.root"] = { type = "string", default = "/www", description = "folder with the web server's pages" },
  ["waiste.status.lights"] = { type = "string", default = "all", description = "status board: smart lights it colours. all, a light group name, or off" },
  ["waiste.noise.mode"] = { type = "string", default = "colour", description = "noise: colour, grey or bw" },
  ["waiste.noise.interval"] = { type = "number", default = 0.2, description = "noise: seconds between frames (0.05 or more)" },
  ["waiste.noise.pixel"] = { type = "number", default = 1, description = "noise: screen pixels per noise pixel" },
  ["waiste.noise.screens"] = { type = "string", default = "all", description = "noise: all, or names like led_panel_0,led_panel_1" },
  ["waiste.chunkLoader"] = { type = "boolean", description = "false: never switch on a CC: Infrastructure chunk loader (server programs do by default)" },
  ["waiste.apps"] = { type = "string", description = "store apps installed on this pocket, e.g. calc,notes" },
  ["waiste.pocket.accent"] = { type = "string", description = "pocket OS colour, e.g. lime" },
  ["waiste.pocket.pin"] = { type = "string", description = "pocket OS lock (salted, set it in Settings)" },
  ["waiste.pocket.setup"] = { type = "boolean", description = "the pocket OS welcome wizard is done" },
  ["waiste.pocket.modem"] = { type = "string", description = "ender or wireless, the modem in this pocket computer" },
  ["waiste.beep.mode"] = { type = "string", default = "note", description = "note or sine" },
}

function M.define()
  for name, def in pairs(M.DEFS) do settings.define(name, def) end
end

function M.get(name)
  return settings.get(name)
end

function M.set(name, value)
  if value == nil then settings.unset(name) else settings.set(name, value) end
  settings.save()
end

return M
