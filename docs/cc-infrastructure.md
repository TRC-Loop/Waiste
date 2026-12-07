# CC: Infrastructure (`ccinfra`): feature list

A general addon for CC: Tweaked: real hardware for computer networks and bases. It's a separate mod
that anyone can use. Waiste is one user of it and must keep working without it.

This is the list of features, not an implementation plan. "Planned" = wanted. "Maybe" = ideas that
weren't picked yet.

## Ground rules for every feature

- **Works on busy multiplayer servers.** No per-tick work when idle, data sent to players only when
  it changed, limits on rates and sizes. Anything that could lag a server has a config limit.
- **Server owners decide.** Everything that can be abused (chunk loading, sniffing, scanning) can be
  turned off or limited in the server config.
- **Lua first.** Every block is a CC peripheral with a small, documented Lua API, using CC's own
  conventions (`peripheral.find`, events, `blit`-style strings). Big data goes in as one call
  (a string or table), never one call per pixel/item.
- **No security theatre.** If something isn't secure (like a PIN), the docs say so.
- **Not decided yet:** Minecraft version and loader (NeoForge/Fabric).
  Note: the current servers run Purpur and vanilla, and neither can load mods.

## Planned

### 1. Full-res screen
A monitor (multiblock, like CC's) that shows real pixels instead of 2x3 teletext blocks.

- Pixel buffer per screen, a palette (at least 256 colours) or direct RGB.
- Lua: `getSize()` in pixels, `setPixel`, `fill(x, y, w, h, colour)`, `blit(x, y, w, h, data)`
  (a whole area at once), `drawText` with a built-in font, `clear`, `flush` (frame done).
- Touch events with pixel coordinates (`screen_touch`).
- **Hard part:** sending pixels to players. Only send changed areas, compress, rate limit, and
  only to players who can see the screen. Config: maximum resolution and updates per second.
- Also used by the pocket computer and the tablet (below).

### 2. Crypto peripheral
Signing, encryption and hashing done in Java, because pure Lua is far too slow for real crypto.

- Key pairs (Ed25519 for signing, X25519 for key exchange), AES-GCM or ChaCha20-Poly1305,
  SHA-256, secure random numbers.
- Private keys stay inside the block/item: Lua can use a key, but never read it out. Keys survive
  breaking the block only if the config allows it.
- Lua: `generateKey()`, `publicKey()`, `sign(data)`, `verify(publicKey, data, signature)`,
  `encrypt(publicKey, data)`, `decrypt(data)`, `hash(data)`, `random(n)`.
- Also as a pocket upgrade and a turtle upgrade.

### 3. Crypto server / certificate authority (CA)
Signatures only mean something if everyone agrees whose key is whose.

- A server (a computer with a crypto peripheral) holds the root key and signs the keys of other
  servers and players ("this key belongs to the DNS server", "this key belongs to player X").
- Certificates: who, public key, valid until, signed by. Revocation list.
- Programs pin the root public key (Waiste: shipped in its repo).
- Mostly Lua on top of the crypto peripheral, plus a small standard certificate format so
  different programs understand each other.

### 4. Player ID peripheral
Knows which player is using a computer, pocket computer or tablet.

- Lua: `getUser()` returns the player's name and UUID for the last interaction, event
  `player_use` with the player.
- Pocket/tablet: the holding player.
- Can't be faked from Lua, but it only says who clicked, not that they're allowed to do anything.
- Use: unlock a device for its owner only (instead of a PIN), real names in logs and chat.

### 5. Inventory / storage bridge
Reads (and optionally moves) items in connected inventories.

- Lua: `list()` of every item across connected storage, totals per item, `find(name)`,
  `export(item, count, target)`, events when stock changes.
- Works with vanilla chests and other mods' storage through the loader's item API.
- Limits: how many inventories, how often a full scan may run.
- Use: live stock in a database, shop websites, alarms when something runs low.

### 6. Pocket computer with ender modem and full-res screen
A new handheld: built-in ender modem and a small full-res screen (from 1).

- Same Lua as a pocket computer, plus the screen API.
- Upgrade slots for crypto and player ID.

### 7. Tablet
A bigger handheld that opens full screen (the GUI fills the whole game window).

- Full-res screen, ender modem, crypto, player ID built in.
- Same programs as the pocket computer, just more room.

### 8. Chunk loader
Keeps a small area loaded so servers keep running when nobody is around.

- Block, controlled from Lua: `enable()`, `disable()`, `isLoaded()`, radius within the config limit.
- **Server owners set limits:** off by default or on, maximum per player and per server, maximum
  radius, optional allow list, optional fuel/power cost, auto-off when its owner hasn't been
  online for N days.
- Shown in an admin command (`/ccinfra chunkloaders`) with owner and position.
- Use: the central DHCP/DNS/DB servers of a network must never unload.

### 9. Smart lights and LED panels
Full-colour lights driven from computers.

- **Light block:** any RGB colour and brightness, emits real light (vanilla light levels).
- **LED panel:** a flat, multiblock low-res pixel panel (cheaper than the full-res screen) for
  signs, arrows and status lights.
- **LED strip:** thin line of lights along walls.
- Lua: `setColour(rgb)`, `setBrightness`, `blink(pattern)`, panels: `blit` like the screen.
  Groups: one call sets many lights.
- Use: status lights for each base, driven by the status board (green ok, orange warning, red
  down), signs at shops.

### 10. Server rack
A rack block that holds several computers, each with its own ID.

- Rack block (maybe 2 blocks high) with slots for "blade" computers (normal and advanced).
- Every blade is a real CC computer with its own ID, disk and terminal (open it from the rack's
  GUI). Copying a rack never copies IDs (fixes the duplicate ID problem of ctrl+pick copies).
- Blades in a rack share one network connection: the rack has a wired port, and blades are on
  that cable automatically.
- Rack slots also take network gear: switch, SFP cage, fibre server (below), crypto module.
- Status LEDs on the front per blade (on, error, network).

### 11. Fibre cable, SFP modules and fibre server
Long-distance cable between bases, so traffic stays off the public ender modems.

- **Fibre cable:** a cable that carries wired-modem traffic over long distances, with no range
  limit along its length and no loss.
- **SFP module:** an item that goes into an SFP slot (on a fibre server or a rack switch). The cable
  only works with a module at both ends. Module tiers can set speed (packets per second) and
  maximum length.
- **Fibre server / fibre switch:** the block (or rack unit) with SFP slots that connects a fibre
  line to a base's cable. Lua: link status, packets per second, errors, which far end it
  reaches.
- Fibre traffic can't be read by others, unlike ender modems. Only someone who taps the cable can
  (see the packet sniffer below).
- Unloaded chunks along the cable must not break it: the link is between the two ends, not
  block by block.

### 12. Network switch with port isolation (VLANs)
A wired cable today is one shared bus: everything on it hears everything.

- Switch block (and rack unit) with ports. Each port can be in its own VLAN: ports in different
  VLANs don't hear each other.
- Lua: set VLANs per port, port status, traffic counters.
- Use: the router's WAN and LAN can't leak into each other. Guests' computers on their own
  VLAN.

## Maybe

- **Keycard reader and keycards:** cards signed by the CA, for doors, server rooms and computers.
- **Packet sniffer:** shows traffic on a cable, admin-only or off by default, for debugging.
- **Keyboard for monitors:** type on a big screen without walking to its computer.
- **Camera / area scanner:** a picture or map of an area for the full-res screen. Range and rate
  limits, no seeing through walls.
- **Holographic projector:** 3D pixels in the air.
- **Payment terminal and bank:** signed transfers with the crypto peripheral.
- **Mail server:** messages that wait until the player is online, signed.
- **Printer for full-res pictures:** receipts, tickets, maps.
- **Energy use:** computers, screens and lights cost FE (configurable, off by default).
- **Audio streaming:** radio and announcements over the network (check first whether CC's speaker
  already does enough).

## Open questions

- Minecraft version and loader. The servers need to become modded servers (NeoForge or Fabric)
  either way.
- Check that the name "CC: Infrastructure" / `ccinfra` is free on CurseForge and Modrinth.
- Licence: CC: Tweaked's licence allows addons, but check what it requires for the mod itself.
- Crafting recipes and progression (how expensive is a fibre line, a rack, a chunk loader).
