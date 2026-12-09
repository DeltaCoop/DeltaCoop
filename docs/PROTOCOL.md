# DeltaCoop protocols

Three layers. All integers little-endian.

## 1. Peer protocol v13 (sidecar ⇄ sidecar; `src/sidecar/Protocol`, `Session`)

v6 = DeltaCoop 0.7.0, v7 = 0.7.1 (new game messages), v8 = 0.8.0-dev (doors by object + position, replay 50),
v9 = 0.9.0-dev (game heartbeats and messages 51–59: a 0.8 game sends no heartbeat and would look frozen to a
0.9 game), v10 = 0.10.0-dev (bullets by identity 59, numbered yellow shots 60, messages 61–64),
v11 = 0.11.0-dev (messages 65–67: a 0.10 game would not mirror stores, not take battle-text skips or the host's
song; the two bytes added to BT-START / BT-GO in milestone 36 were already in the 0.10.0-dev package),
v12 = 0.11.1 (message 52 gains the action "win": only the host's glow puzzle wins a round; a 0.11.0 game would still
win rounds by its own count), v13 = 0.12.0-dev (BT-START 31 / BT-GO 32 end with the enemy's key; messages 68–71: the
host releases each enemy attack, the host's overworld enemies, ACT keys and ACT state - a 0.11.1 game would misread
START/GO and start attacks / move enemies on its own). Different versions refuse each other.

Datagram header (9 bytes): `'D' 'C'`, `u16 version`, `u8 type`, `u8 flags`, `u8 senderPid`, `u16 seq`.
A packet with another version is dropped; the peer is told once (`Reject: VersionMismatch`) and the
incompatibility is logged **once per peer**.

| Type | Dir | Body | Notes |
|---|---|---|---|
| 1 Hello | client→host | `u64 token, str name` | resent every 0.5 s until welcomed; the token (SteamID) makes joins idempotent and reconnects keep the same pid |
| 2 Welcome | host→client | `u8 pid, u32 hostClockMs, str hostName` | |
| 3 Reject | host→client | `u8 reason` (1 version, 2 full) | |
| 4 PlayerState | both | `u8 pid, PlayerState` | unreliable, 20 Hz; the host relays each client's state to the others |
| 5 Ping / 6 Pong | both | `u32 timeMs` | RTT, liveness (timeout 5 s) |
| 7 Bye | both | `u8 reason` | sent 3× |
| 8 Rel | both | `u16 rseq, u8 flags(bit0 = more fragments), u8 inner, payload` | reliable ordered stream |
| 9 Ack | both | `u16 rseq` | cumulative |
| 10 GameMsgU | both | `u8 target, u8 fromPid, payload` | unreliable game message |

`PlayerState` (32 bytes): `f32 x, f32 y, u16 room, u8 facing, u8 visible, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp, u32 tick`.

Reliable inner types: `1 LobbyState` (host→client, serialized `LobbyModel`), `2 LobbyReq` (client→host:
`u8 kind` 1 pick / 2 ready, `u8 value`), `3 GameMsg` (`u8 target, u8 fromPid, payload`).

Reliability: per-peer 16-bit sequence, retransmit after RTO (2.5×RTT, clamped 0.12–1 s), cumulative acks,
in-order delivery with a 512-message reorder window, duplicates dropped, payloads over 1000 bytes fragmented.
Routing target: `0` everyone else, `255` the host, otherwise a pid. The host never trusts a claimed sender id.

## 2. Local protocol v2 (game ⇄ sidecar, loopback UDP; `GameBridge.cs`, `scr_mp_core`, `scr_mpl`)

Strings are NUL-terminated (`buffer_string`). GameMaker prepends a 12-byte header to what it sends; the
sidecar strips it. **Lobby ids are decimal strings** (a 64-bit Steam id exceeds GM number precision).

Game → sidecar

| Op | Name | Body |
|---|---|---|
| 0x01 | HELLO | `u8 version, u8 context (0 launcher, 1 chapter), u8 chapter` — resent until the sidecar answers |
| 0x02 | STATE | PlayerState without `tick` |
| 0x03 | CREATE | — |
| 0x04 | JOIN | `str lobbyId` |
| 0x05 | READY | `u8` |
| 0x06 | INVITE | `str friendId` |
| 0x08 | PICKCHAR | `u8 char` (0 = none) |
| 0x09 | CONFIG | `u8 chapter, s8 slot, u8 charMask, u8 partyMask, u8 perm, str saveLabel` (host). `perm`: bit0 Kris equips unplayed characters, bit1 story votes, bit2 ready check before scripted battles. The perm bits may change during a session, the rest only before the start |
| 0x0A | START | — (host) |
| 0x0B | LEAVE | — |
| 0x0C | MSG | `u8 reliable, u8 target, payload` |
| 0x0D | UNSTART | — (host, back in chapter select) |
| 0x0E | PREFS | `str json` — personal settings to store (sidecar writes `%LOCALAPPDATA%\DeltaCoop\prefs.json`) |
| 0x0F | LOG | `str line` — a game log line / error, written to the sidecar log as `[game] …` |

Sidecar → game

| Op | Name | Body |
|---|---|---|
| 0x81 | WELCOME | `u8 pid` |
| 0x82 | UPSERT | `u8 pid, u8 online, PlayerState` (interpolated, 60 Hz) |
| 0x83 | REMOVE | `u8 pid` |
| 0x84 | LOBBY | `str id, u8 role (0/1 host/2 client), u8 phase (0 idle,1 creating,2 hosting,3 joining,4 connected,5 host lost), u8 selfPid, u8 chapter, s8 slot, u8 charMask, u8 partyMask, u8 flags (bit0 Kris equips unplayed, bit1 started, bit2 votes, bit3 ready check), u8 startNonce, str saveLabel, str status, str backend, u8 n, n × { u8 pid, u8 char, u8 flags (1 ready, 2 online), str name }` |
| 0x85 | FRIENDS | `u8 n, n × { str id, str name }` |
| 0x86 | MSG | `u8 fromPid, payload` |
| 0x87 | PEER | `u8 pid, u8 joined` |
| 0x88 | PREFS | `str json` — the stored personal settings, sent whenever a game context says HELLO |
| 0x89 | DIAG | `s32 rtt_ms (-1 = not measured), str backend, str local_id, u8 n, n × { u8 pid, str link }` — once a second, for the F3 overlay (0.10) |

## 3. Game messages (payload of MSG; `scr_mp_world`, `scr_mp_api`)

First byte = type. Values are `u8 kind (0 f64, 1 string)` + data; numbers always arrive as reals.

| Type | Name | Dir | Body |
|---|---|---|---|
| 1 | SET | client→host (request), host→all (truth); held by a game while its copy of the party's scene runs | `u8 flags, u8 n, n × { u8 trackId, u16 i, u8 j, value [, old value if flags bit0] }` — bit0 = atomic compare-and-swap batch (items / equipment / money, one family per batch) |
| 2 | SNAPSHOT | host→one | `u16 room, f32 x, f32 y, u8 darkzone, u8 facing, u8 trackCount`, then every tracked entry (scalars; arrays; `flag` sparse as `u16 n, n × { u16 index, value }`) |
| 3 | SNAPSHOT-REQUEST | client→host | — (repeated every 1.5 s until answered) |
| 4 | ROOM | mover→host→others | `u16 room, u8 entrance, u8 darkzone, f32 x, f32 y, u8 facing` |
| 7 | EVENT | any | `str name, str json` (mod API) |
| 8 | CLAIM-REQUEST | client→host | `str key` |
| 9 | CLAIM-RESULT | host→all | `str key, u8 winnerPid` |
| 10 | STATUS | any→all | `u16 flags (1 dialogue, 2 battle, 4 menu, 8 interacting, 16 at exit, 32 exit confirmed, 64 AFK, 128 ready, 256 voted), str object, f32 objX, f32 objY, u16 room` — on change + every 10 s |
| 11 | DLG-BEGIN | any→all | `str key, u8 fromInteraction, s16 typer, s16 fc, s16 fe, u16 room, u8 n, n × str page` |
| 12 | DLG-ADV | authority→all | `str key, u8 page, u8 kind (0 next/close, 1 show page)` |
| 13 | DLG-CHOICE | authority→all | `str key, s8 choice, u8 final (0 = cursor only)` |
| 14 | VOTE | player→host | `str key, s8 choice` |
| 15 | VOTE-STATE | host→all | `str key, 4 × u8 count, u8 done, s8 result, u8 n, n × u8 voterPid` |
| 16 | EXIT-REPORT | player→host | `s32 wantDoor, s32 currentDoor, u16 room, u8 near, u8 confirmed` |
| 17 | EXIT-STATE | host→all | `u8 phase (0 none, 1 gathering, 2 confirming, 3 GO), s32 door, u16 room, u8 initiator, u8 nonce, u8 n, n × { u8 pid, u8 near, u8 confirmed }` |
| 18 | READY-SET | player→host | `str key, u8 ready` |
| 19 | READY-STATE | host→all | `u8 active, str key, str label, u8 done, u8 n, n × { u8 pid, u8 ready }` — the n players the check asks (0.10: a battle's check lists only the fighters) |
| 21 | BT-IN | controller→all | `u16 battle, u16 turn, u8 slot, u16 seq, u8 gapFrames, u8 mask (bits 0–3 dirs, 4 Z, 5 X)` |
| 22 | BT-BOLT | bar owner→all | `u16 battle, u16 turn, u8 slot, f32 points` |
| 23 | BT-BUST | Susie's controller→all | `u16 battle, u16 turn, s16 chosenBolt, s16 boltTimer` |
| 24 | BT-SOUL | any→all (unreliable, every frame) | `u16 battle, f32 x, f32 y (relative to the view), u8 char, u16 seq` (0.9: + seq; receivers interpolate) |
| 25 | BT-SYNC | host→all | `u16 battle, u16 turn, 3 × f32 enemyHp, 3 × f32 mercy` |
| 26 | BT-GRAZE | any→all | `u16 battle, u16 turn, f32 tpGained` |
| 30 | DLG-END | owner→all | `str key` |
| 31 | BT-START | player→host | `s16 encounter, u16 room, s32 touchedInstance, s16 itsObject, u8 backdrop, u8 specialbattle, string enemyKey` (the object as noted at the touch; backdrop 0/1 and global.specialbattle of the starter's battle, 255 = not known yet; the two bytes since 0.10 continued; the key since v13: object name + creation place + twin counter, the same in every game - "" = no enemy) |
| 32 | BT-GO | host→all/one | `u16 battle, s16 encounter, u32 seed, u16 room, s32 touchedInstance, s16 itsObject, u8 backdrop, u8 specialbattle, string enemyKey` (a game joins through ITS enemy with that key - instance ids of run-time enemies differ between games; without one it creates the backdrop and takes the battle mode). The host refuses a second START from a key that already started a battle in this room visit (v13) |
| 34 | BT-REPLAY | host→returning player | `u8 originalFrom, u8 originalType, original payload` (catch-up log) |
| 35 | BT-JOINED | any→all | `u16 battle` |
| 36 | TOAST | host→one | `str text` |
| 37 | PRE-IN | host→all | `u16 seq, u8 gapFrames, u16 pressedMask (input 0–9), u16 room` — host's presses before there is a player object |
| 38 | EV-START | player→host | `u16 room, f32 x, f32 y, u8 facing, s32 checkedInstance (-4 none), s16 itsObject` |
| 39 | EV-STATE | host→all | `u16 event, u8 phase (1 running, 2 done), u8 owner, u16 room, f32 x, f32 y, u8 facing, s32 checkedInstance, s16 itsObject` |
| 40 | EV-END | player→host | `u16 event, u8 watched (our copy could not start)` |
| 41 | DLG-AT | any→all | `str key, u8 page` — the page this game shows fully (repeated every 2 s while waiting) |
| 42 | SYNC-VARS | owner→all | `str key, u16 room, str json` (changes ≤15 Hz unreliable; full refresh every 2 s reliable) |
| 43 | SYNC-CTRL | host→all/one | `u8 op (1 spawn, 2 destroy, 3 owner), str key, str json` |
| 45 | MODS | player→host | `str json` (registered mods) |
| 46 | SCENE-REQ | player→host | `str name, str json` |
| 47 | SCENE-STATE | host→all | `u16 id, u8 phase (1 start, 2 done), str name, str json` |
| 48 | SCENE-END | player→host | `u16 id` |
| 49 | SYNC-REQ | player→host | `u8 op (1 spawn, 2 destroy), str key, str json` |
| 50 | REPLAY | player→all | `str object, u16 room, f32 x, f32 y` — a short world interaction (dust pile) to run on the same object |
| 51 | HEARTBEAT | any→all (unreliable, 2/s) | `u32 frames` — the game itself is running (any message counts) |
| 52 | PROP-ACT | player→host, host→others | `u8 origin, str propKey ("obj#n"), str action ("event0", "push", "feet" = a latch was stepped on, "kbd" = the host typed this keyboard tile's letter, "win" = host only (0.11.1): the host's glow puzzle won a round, the byte = rounds won), u8 direction, u16 room` |
| 53 | PROP-STATE | host→all | `u16 room, str json [[propKey, [values…]], …]` — on change and every 2 s |
| 54 | SAVE-MENU | actor→all | `u8 open, u8 cursor (0 SAVE, 1 other, 2 saved), u16 room, str name, f64 level, f64 time, u16 shownRoom` |
| 55 | SAVE-REQ | guest→host | `u16 seq, u16 room` |
| 56 | SAVE-DONE | host→requester | `u8 target, u16 seq, u8 saved` |
| 57 | BT-DMG | heart owner→host | `u16 battle, u16 seq, u8 char, f32 delta (< 0), f32 hpBefore` |
| 58 | BT-HP | host→all | `u16 battle, u8 char, f32 hp` (authoritative) |
| 59 | BT-BULLETS | host→all (unreliable, 10 Hz) | `u16 battle, u16 turn, u16 seq, u8 k, k × { u16 object, u16 newest }, u8 complete, u8 n, n × { u16 id, u16 object, f32 x, f32 y (view-relative), f32 hspeed, f32 vspeed }` — 0.10: bullets matched by identity (object + creation number of that object this turn); older / repeated snapshots dropped (`seq`) |
| 60 | BT-YSHOT | shooter→all | `u16 battle, u16 seq (0.10: a repeated shot is dropped), f32 x, f32 y (view-relative), u8 big, f32 hspeed, f32 friction, s16 sprite, f32 xscale, f32 yscale, f32 alpha, u8 trail, f32 damage` — a yellow SOUL shot to run in every game |
| 61 | BT-BEGIN | host→all (reliable, logged) | `u16 battle` — 0.10: the arenas open (every present fighter's game joined, or 4 s) |
| 62 | OMEGA-REQ | player→host | (empty) — F3 + O: ask the host for an Omega-Warp |
| 63 | OMEGA | host→all (after a world snapshot) | `u16 seq, u16 room, f32 x, f32 y, u8 dark, u8 facing, u8 kris_pid` — everybody to Kris (applied once per seq, when free) |
| 64 | TEAM | host→all (unreliable, ~15 Hz) | `u16 room, u16 seq, u8 scene, u8 n, n × { u8 char, f32 x, f32 y, s16 sprite, f32 image, f32 xscale, u8 shown }` — the host's followers of characters nobody plays (0.10) |
| 65 | SHOP-IN | shopper→host→all | `u8 origin, u16 number, u8 frame gap, u16 keys (bit = input index), u16 room` — the shopper's presses in a store room, replayed into every other game's store (milestone 40; the host takes them only from the shopper and sends them on) |
| 66 | BT-SKIP | player→host (op 0), host→all (op 1) | `u8 op, u16 battle, u16 turn, string writer key, u8 page` — battle text that is typing: a request to skip a page / the host's grant (once per page and turn; milestone 44) |
| 67 | MUSIC | host→all | `u16 number, u16 room, string song file ("" none, "?" unknown), f32 volume, f32 pitch` — the host's song, on change and every 5 s (milestone 42) |
| 68 | BT-ACTKEY | actor→all | `u16 battle, u16 turn, u16 ACT frame, u8 keys (1 = C)` — during an ACT (myfight 3) only the player commanding Kris presses C; the others replay it at the same ACT frame (0.12; others' C is dropped, also from a hand-made message) |
| 69 | BT-ATTACK | player→host (op 0), host→all (op 1) | `u8 op, u16 battle, u16 turn` — the enemies' talk phase: a fighter's Z asks the host to end it / the host's release (each game ends the bubbles and starts the attack once for that battle and turn; early releases wait for their turn, older ones do nothing; 0.12) |
| 70 | EN-STATE | host→all (unreliable) | `u16 room, u16 sequence, u8 n, n × (string key, f32 x, f32 y, s16 sprite, f32 image, u8 facing, f32 walk_index, u8 con, u8 draw_eye)` — the host's overworld enemies in its room (chapter 1's chase enemies and Ponmen), ~15 Hz while something moves, 1 Hz otherwise; a guest in that room shows them there and removes copies not listed; an older sequence (16-bit, wrapping) never overwrites a newer one (0.12) |
| 71 | BT-ACTSTATE | actor→all | `u16 battle, u16 turn, u8 n, n × (u8 enemy slot, u8 m, m × (string variable, u8 kind 0 number / 1 array, f64 value or u8 length + f64 values))` — during an ACT the actor's game sends every enemy variable that changed since the ACT began (3 frames after each C, twice a second); the others apply it to the enemy in the same battle slot (0.12) |

Tracked state (`mp_world_init`; names missing in a chapter are skipped): scalars `plot gold xp lv maxtension
lweapon larmor lxp llv lgold lhp lmaxhp lat ldf lwstrength ladef boltspeed grazeamt grazesize truename
lcharname`; arrays `char hp maxhp at df mag guts charweapon chararmor1 chararmor2 weaponstyle item keyitem
weapon armor litem phone pocketitem othername`; 2-D `itemat itemdf itemmag itembolts itemgrazeamt
itemgrazesize itemboltspeed itemspecial spell`; and `flag` (scanned 1500 entries per frame).
Both sides must run the same mod build: the track table order is the wire schema (the snapshot checks its length).
