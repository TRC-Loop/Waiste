# Waiste network

How the computers talk to each other: local networks (LAN), the internet over ender modems, routers as firewalls, and the address plan for the central address server (DHCP), DNS and websites.

| Part | Status |
|---|---|
| LAN on wired modems | works |
| Router + firewall (`ROUTR`) | works |
| Wireless router (`WLESS`), ender modem away from the router | works |
| Addresses + central address server (DHCP) | planned, design below |
| Routing between bases | planned |
| DNS | planned |
| Websites | planned |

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
- LAN computers can't reach the internet yet (outgoing traffic, NAT). That comes with addresses and routing between bases.

### Why the router doesn't just open its ender modem for rednet

CC's rednet turns **every** message arriving on a rednet-open modem into a rednet message for all programs on that computer. A router with a normally opened ender modem would pass `waiste reboot all` from anyone straight to its own control loop. The router (and the wireless router) instead open only channel 65533, which every rednet send also goes out on, and look at each frame themselves. Don't "fix" this by calling `rednet.open` on the ender modem.

## Addresses (planned): the central address server (DHCP)

Every computer gets a **static** address that says where it is. The format looks like IPv4, four numbers from 0 to 255:

```
100.N.0.1      the router of base N, its internet address
10.N.0.H       computer H in base N (LAN), H = 2..254
10.N.0.1       the router again, its LAN address
```

`N` is the base number, the same in both. `10.7.0.12` is computer 12 in base 7, and from outside you reach base 7 through `100.7.0.1`. Room for 254 bases with 253 computers each.

The central services are base 1:

| Address | Computer |
|---|---|
| `100.1.0.1` | central router (internet side) |
| `10.1.0.1` | central router (LAN side) |
| `10.1.0.2` | DHCP 01, the central address server |
| `10.1.0.3` | DNS |
| `10.1.0.4` | DNS DB (a WaisteDB server with the DNS records) |

How addresses are handed out:

1. A new router asks the central address server (through the internet, the central router exposes `dhcp`) for a base number. It gets `N` and keeps it.
2. A computer on a LAN asks its router. The router asks the central server for the next `H` in its base (DHCP relay, like real networks) and keeps a copy, so the base still works when the central server is down.
3. **Every address is static.** It is tied to the CC computer id and never expires or changes: not on a reboot, a code change, or when the computer is off for a week. CC ids don't change, so neither does the address. An address is only freed when you delete it by hand.
4. **The address list lives in WaisteDB**, on the DNS DB server, database `network`:

| Table | Columns |
|---|---|
| `bases` | `n:number!*` (base number), `router:number*` (router id), `name`, `added` |
| `hosts` | `address!*`, `computer:number*`, `base:number`, `label`, `code`, `added` |

   The address server reads and writes these with the normal client library, so you can see, search and fix addresses with the WaisteDB app (`DBAPP`), and the DB history and undo work for them too. The address server keeps a copy in memory and hands out known addresses even when the DB is briefly down. It only needs the DB for new addresses.

Honest note: inside one LAN, CC already delivers messages by computer id, so addresses add nothing there. They matter for **routing between bases** (a computer in base 2 talks to `10.7.0.12`, router 2 passes it to router 7, router 7's firewall decides) and as what **DNS** names point to.

## DNS (planned)

Names instead of addresses: `db.waiste` → `100.7.0.1:waistedb`. The DNS server keeps a copy of all records in memory, so it still answers when the DNS DB is down. Records are edited with the normal WaisteDB app on the DNS DB.

## Websites (planned)

Comes after DNS: a web server role that serves pages from a folder, and a browser in TRMNL, all over the router's port forwarding.

## Troubleshooting

| Message | Fix |
|---|---|
| `no ender modem: the wireless router ...` | The ender modem has to be directly on a side of the `WLESS` computer. The message lists what the computer sees: if no `ender/wireless modem` is in it, move the modem. Also check that `WLESS` is on the computer with the ender modem and `ROUTR` on the one connected to your LAN, not the other way round |
| Router shows `No ender modem on this router` and waits | It has no ender modem itself and found no working `WLESS` on its cable. Fix the `WLESS` first, the router picks it up within 10 seconds |
| `another computer has the same id #N` | Two computers share one id, usually from copying a computer with ctrl + pick block in creative. They share one disk (same code, same settings) and rednet mixes them up: a terminal suddenly runs the wireless router, routers can't find each other. Break the copies and place new computers: from the creative tab **without** ctrl, or crafted. A new computer gets its own id the first time it starts. `id` in the shell shows a computer's id |
| `no wired modem` | Put a wired modem on the computer and right-click it so it shows red (connected) |
| A friend gets `db server not found` | The DB server must be on the router's LAN cable, and `waiste.router.expose` must be `auto` or include `waistedb`. The router log shows the lookup |
