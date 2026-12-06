# Waiste network

How the computers talk to each other: local networks (LAN), the internet over ender modems, routers as firewalls, and the address plan for the central address server (DHCP), DNS and websites.

| Part | Status |
|---|---|
| LAN on wired modems | works |
| Router + firewall (`ROUTR`) | works |
| Wireless router (`WLESS`), ender modem away from the router | works |
| Static addresses from the central address server (`DHCPS`) | works |
| DNS server with domains (`DNSRV`) | works |
| WaisteDB by DNS name (a friend's DB) | works |
| Websites (`WEBSV`) and browsers (pocket OS, TRMNL) between bases | works |
| Network tiles on the status board | works |
| Routing between bases for any protocol (LAN to LAN) | planned |

## The basics: what CC modems can and can't do

- **Wired modems** only reach computers on the same cable. Nobody else can listen in. This is your LAN.
- **Ender modems** reach every computer in every dimension that has one. Every message is effectively public:
  - anyone can **read** everything (open channel 65533, the rednet repeat channel, and you see all rednet traffic in the world)
  - anyone can **fake** a sender id (a message's sender is just a number in the message)
  - there is **no encryption** in CC
- Wireless modems are the same as ender modems, just with a range.

So: anything you don't want the whole server to read or control stays on wires, and exactly one computer per base touches the ender network: the router.

## Layout of a base

```
                  ender network (the internet, everyone)
                               |
                         [ender modem]
                               |
   +---------------------- ROUTER (ROUTR) ----------------------+
   |   firewall: only services in waiste.router.expose get in   |
   +------------------------------------------------------------+
                               | wired modem
        ==========================================================  cable = LAN
          |            |             |             |
        DBSRV        STATS         TRMNL         IMAGE ...         wired modems only
```

The ender modem can sit on another computer, e.g. on the roof for looks:

```
   ROUTR (no ender modem) ===cable=== WLESS (wireless router, has the ender modem)
          |
        LAN ...
```

The wireless router only passes frames between the ender network and its router, every decision is made on the router. It belongs to the first router that claims it, so a stray router on the cable can't take it over. To give it to another router, run `lua` on it, then `settings.unset("waiste.uplink.router") settings.save()`, and reboot it.

**Rules for a safe base**

1. The LAN computers have **only wired modems**. A computer with an ender modem is on the internet, router or not, and anyone can send it `waiste reboot all`.
2. One router per base. It needs at least one wired modem (LAN) and an ender modem, or a wireless router on the cable.
3. By default the router lets in every service a LAN computer hosts (like WaisteDB), and never waiste's own control traffic. To open only some: `set waiste.router.expose waistedb`.
4. **Ender modems go directly on a side of the computer.** One placed on a cable or a wired modem block belongs to that block, and the computer can't see it. The router and the wireless router print what they see when something is missing.

## Router (`ROUTR`)

What it does:

- **Firewall.** waiste's control and status traffic (`reboot all`, `update all`, the status board feed) never gets in. By default every service a LAN computer hosts is open (`auto`); set a list to open only those.
- **Port forwarding.** For an exposed service (e.g. `waistedb`) the router answers lookups from the internet with its own id. Requests are passed to the LAN computer that hosts the service, and its answers go back to the sender. The friend's app never knows the DB is behind a router.
- **Rate limit.** One internet computer may send `waiste.router.rateLimit` (default 30) requests per 10 seconds.
- **Log.** Other people's broadcasts (every computer sends its status every 10 seconds) are summed up once a minute instead of flooding the log. The screen shows live traffic, newest at the bottom, and `/waiste/router.log` keeps the last 200 lines (saved every 30 seconds). Press `c` to clear the screen log.

```
 ROUTER #2 router-2                       20:14:59
 internet: wireless router #3   LAN: 2 computers
 open: all LAN services (never waiste control)
 in 5  out 5  dropped 1  limited 0  errors 0
20:14:59 info router up: internet on wireless router #3, LAN on back
20:14:59 info waistedb is on LAN computer #1
20:14:59 in   #9 looked up waistedb
20:14:59 in   #9 waistedb insert -> #1
20:14:59 out  #9 <- waistedb ok
20:14:59 drop broadcast waiste_ctl from #9
```

Colours: green = in, blue = out, red = dropped, orange = errors (service offline, no answer).

Settings (`set <name> <value>`):

| Setting | Default | |
|---|---|---|
| `waiste.router.expose` | `auto` | `auto` = every service hosted on the LAN. Or a comma separated list `protocol[=hostname]`, e.g. `waistedb`. Empty = nothing gets in |
| `waiste.router.block` | empty | protocols that never get in, on top of waiste's control traffic |
| `waiste.router.rateLimit` | `30` | requests per 10 seconds per internet computer |
| `waiste.router.uplink` | | id of the wireless router, set on first start |

Limits, honestly:

- An open service is open to **everyone** on the server. The router can't tell your friends from anyone else, because sender ids can be faked. If that matters, set `waiste.db.token` on the DB server and give the token to your friends. But the token travels in the clear over ender modems, so it keeps out the casual, not someone who reads channel 65533.
- Only request/answer services that send a `reqId` can be forwarded (WaisteDB does). That's how the router knows where an answer goes.
- The router relays DHCP and DNS for its LAN and lets in only the answers to requests it sent itself. Other outgoing traffic from LAN computers (NAT) comes with routing between bases.

### Why the router doesn't just open its ender modem for rednet

CC's rednet turns **every** message arriving on a rednet-open modem into a rednet message for all programs on that computer. A router with a normally opened ender modem would pass `waiste reboot all` from anyone straight to its own control loop. The router (and the wireless router) instead open only channel 65533, which every rednet send also goes out on, and look at each frame themselves. Don't "fix" this by calling `rednet.open` on the ender modem.

## Setting up the central servers

The central base is base 1: the servers everyone uses. All on one cable:

| Computer | Code | Needs | Address |
|---|---|---|---|
| DNS DB | `DBSRV` | wired modem | `10.1.0.4` |
| DNS | `DNSRV` | wired modem | `10.1.0.3` |
| DHCP 01 | `DHCPS` | wired modem | `10.1.0.2` |
| Central router | `ROUTR` | wired modem + ender modem (or a `WLESS`) | `100.1.0.1` / `10.1.0.1` |

1. Wired modems on all four (right-click each, it turns red), one cable. Only the router gets an ender modem, **directly on a side** of the computer.
2. Install in this order: DNS DB, DHCP 01, DNS, central router. On each: `wget run https://raw.githubusercontent.com/TRC-Loop/Waiste/main/cc/install.lua` and pick the code.
3. On the central router, open only DHCP and DNS to the internet, **not** the DNS DB:
   ```
   set waiste.router.expose waiste_dhcp,waiste_dns
   reboot
   ```
   With the default `auto` everyone on the server could edit the address list. The router warns about this in its log.
4. Done. Every computer gets its address within a minute, other bases' routers get their base number from DHCP 01 over the internet.

The DHCP and DNS servers keep everything in memory and reload from the DNS DB every 30 to 60 seconds. If the DNS DB is down, known addresses and domains still work; only new ones wait.

## Addresses

Every computer gets a **static** address that says where it is. It looks like IPv4, four numbers from 0 to 255:

```
100.N.0.1      the router of base N, its internet address
10.N.0.1       the same router on its LAN
10.N.0.H       computer H in base N, H = 2..254
```

`N` is the base number, the same in both. `10.7.0.12` is computer 12 in base 7, from outside you reach base 7 through `100.7.0.1`. Room for 254 bases with 253 computers each. In base 1, `.2` to `.4` are kept for DHCP, DNS and the DNS DB.

How it works:

1. A router starts and asks DHCP 01 for a base number: on its own cable (the central router, which gets 1) or over the internet through the central router. It keeps it in `waiste.router.base`.
2. Every computer asks for its address at boot and every 10 minutes. Behind a router the router relays the request to DHCP 01 and adds its base number (like DHCP relay in real networks). The address is saved in `waiste.address`, shown by `waiste` in the shell, on the status board and in TRMNL.
3. **Every address is static.** It is tied to the CC computer id: a reboot, a code change or a week offline doesn't change it. A computer only gets a new address when it moves to another base. To free one, delete the row with the DB app.
4. Everything is in WaisteDB on the DNS DB, database `network`:

| Table | Columns |
|---|---|
| `bases` | `n` (base number), `router` (router id), `name`, `added` |
| `hosts` | `address`, `computer` (id), `base`, `label`, `code`, `added` |
| `domains` | `name`, `address`, `note`, `added` |

   Browse, search and fix them with the DB app (`DBAPP`) on the central cable. DB history and undo work as for any table.

A computer with its own ender modem and no router gets no address: put it behind a router.

Honest note: inside one LAN, CC already delivers messages by computer id, so addresses add nothing there. They matter for DNS (a name points to `100.N.0.1`, the router forwards to the service) and later for routing between bases.

## DNS

Domains are added **on the DNS computer's screen** and nowhere else: `+ add a domain`, type the name (e.g. `shop.waiste`), then the address (e.g. `100.2.0.1`, the router of base 2). Select a domain to delete it.

Anyone can read them, inside or outside:

| Request | Answer |
|---|---|
| `resolve { name = "shop.waiste" }` | `{ name, address = "100.2.0.1", id = 22 }` |
| `reverse { address = "100.2.0.1" }` | `{ names = { "shop.waiste" } }` |
| `list {}` | `{ domains = { ... } }` |

`id` is the CC computer to send to: for `100.N.0.1` the router of base N, which forwards to the service on its LAN.

```lua
local rpc = require("rpc")
local r = rpc.call("waiste_dns", "dns", "resolve", { name = "shop.waiste" })
-- a friend's WaisteDB by name, through their router:
local db = require("waistedb").connect({ name = "shop.waiste" })
```

For the DB app on a computer: `set waiste.db.name shop.waiste`.

Limits, honestly: DHCP and DNS answers over the internet can be faked like everything on ender modems, and anyone can claim any computer id when asking for an address. Fine among friends, not a security boundary.

## Websites

Setup and the page format: [README, Websites](../README.md#websites-waiste). How a page gets to a browser:

- **Same base:** the browser finds the web server on the cable by its domain and asks it directly.
- **Another base:** the browser asks its own router (`waiste_router`), which sends the request over the internet to the router of the web server's base. That router forwards it to the LAN computer hosting `waiste_http` under that domain, and the answer goes back the same way. The firewall lets the answer in because the router sent the request itself.
- **On the internet** (a pocket with an ender modem, no router): the browser sends straight to the router of the web server's base.

The domain's address on the DNS server must be the router's public address `100.N.0.1`, not the web server's `10.N.0.H`: computers outside the base can't reach a LAN address.

## Status board: network

With a router on its cable, the status board (`STATS`) shows network tiles: bases (from DHCP), whether DHCP and DNS answer, router packets and dropped packets per minute, and a chart of router packets (dropped in red) that takes turns with the DB chart. Routers never pass status broadcasts on, so a board sees only its own base's computers and router; bases and DHCP/DNS health are asked over the internet once a minute. If DHCP or DNS stops answering, an event says so.

## Troubleshooting

| Message | Fix |
|---|---|
| `no ender modem: the wireless router ...` | The ender modem has to be directly on a side of the `WLESS` computer. The message lists what the computer sees: if no `ender/wireless modem` is in it, move the modem. Also check that `WLESS` is on the computer with the ender modem and `ROUTR` on the one connected to your LAN, not the other way round |
| Router shows `No ender modem on this router` and waits | It has no ender modem itself and found no working `WLESS` on its cable. Fix the `WLESS` first, the router picks it up within 10 seconds |
| `another computer has the same id #N` | Two computers share one id, usually from copying a computer with ctrl + pick block in creative. They share one disk (same code, same settings) and rednet mixes them up: a terminal suddenly runs the wireless router, routers can't find each other. Break the copies and place new computers: from the creative tab **without** ctrl, or crafted. A new computer gets its own id the first time it starts. `id` in the shell shows a computer's id |
| `no wired modem` | Put a wired modem on the computer and right-click it so it shows red (connected) |
| A friend gets `db server not found` | The DB server must be on the router's LAN cable, and `waiste.router.expose` must be `auto` or include `waistedb`. The router log shows the lookup |
