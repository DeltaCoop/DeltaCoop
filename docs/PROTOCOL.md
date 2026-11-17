# DeltaCoop protocols

Three layers. All integers little-endian.

## 1. Peer protocol v5 (sidecar ⇄ sidecar; `src/sidecar/Protocol`, `Session`)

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
| 0x09 | CONFIG | `u8 chapter, s8 slot, u8 charMask, u8 partyMask, u8 krisEquip, str saveLabel` (host) |
| 0x0A | START | — (host) |
| 0x0B | LEAVE | — |
| 0x0C | MSG | `u8 reliable, u8 target, payload` |
| 0x0D | UNSTART | — (host, back in chapter select) |

Sidecar → game

| Op | Name | Body |
|---|---|---|
| 0x81 | WELCOME | `u8 pid` |
| 0x82 | UPSERT | `u8 pid, u8 online, PlayerState` (interpolated, 60 Hz) |
| 0x83 | REMOVE | `u8 pid` |
| 0x84 | LOBBY | `str id, u8 role (0/1 host/2 client), u8 phase (0 idle,1 creating,2 hosting,3 joining,4 connected,5 host lost), u8 selfPid, u8 chapter, s8 slot, u8 charMask, u8 partyMask, u8 flags (1 krisEquip, 2 started), u8 startNonce, str saveLabel, str status, str backend, u8 n, n × { u8 pid, u8 char, u8 flags (1 ready, 2 online), str name }` |
| 0x85 | FRIENDS | `u8 n, n × { str id, str name }` |
| 0x86 | MSG | `u8 fromPid, payload` |
| 0x87 | PEER | `u8 pid, u8 joined` |

## 3. Game messages (payload of MSG; `scr_mp_world`, `scr_mp_api`)

First byte = type. Values are `u8 kind (0 f64, 1 string)` + data; numbers always arrive as reals.

| Type | Name | Dir | Body |
|---|---|---|---|
| 1 | SET | client→host (request), host→all (truth) | `u8 n, n × { u8 trackId, u16 i, u8 j, value }` |
| 2 | SNAPSHOT | host→one | `u16 room, f32 x, f32 y, u8 darkzone, u8 facing, u8 trackCount`, then every tracked entry (scalars; arrays; `flag` sparse as `u16 n, n × { u16 index, value }`) |
| 3 | SNAPSHOT-REQUEST | client→host | — (repeated every 1.5 s until answered) |
| 4 | ROOM | mover→host→others | `u16 room, u8 entrance, u8 darkzone, f32 x, f32 y, u8 facing` |
| 7 | EVENT | any | `str name, str json` (mod API) |
| 8 | CLAIM-REQUEST | client→host | `str key` |
| 9 | CLAIM-RESULT | host→all | `str key, u8 winnerPid` |

Tracked state (`mp_world_init`; names missing in a chapter are skipped): scalars `plot gold xp lv maxtension
lweapon larmor lxp llv lgold lhp lmaxhp lat ldf lwstrength ladef boltspeed grazeamt grazesize truename
lcharname`; arrays `char hp maxhp at df mag guts charweapon chararmor1 chararmor2 weaponstyle item keyitem
weapon armor litem phone pocketitem othername`; 2-D `itemat itemdf itemmag itembolts itemgrazeamt
itemgrazesize itemboltspeed itemspecial spell`; and `flag` (scanned 1500 entries per frame).
Both sides must run the same mod build: the track table order is the wire schema (the snapshot checks its length).
