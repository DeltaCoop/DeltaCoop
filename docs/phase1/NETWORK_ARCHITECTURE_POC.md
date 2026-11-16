# Phase 1 PoC — As-Built Network Architecture

This documents what is **actually implemented**, versus the broader design in
`research/NETWORK_ARCHITECTURE.md`.

## Topology
```
   Machine A (HOST)                               Machine B (CLIENT)
 ┌───────────────────┐                          ┌───────────────────┐
 │ DELTARUNE (patched)│                          │ DELTARUNE (patched)│
 │   obj_mp_net       │  loopback UDP            │   obj_mp_net       │
 │   obj_mp_remote(s) │  (game-link, :27060)     │   obj_mp_remote(s) │
 └─────────┬─────────┘                          └─────────┬─────────┘
           │  built-in network_* (buffers)                 │
 ┌─────────┴─────────┐    peer transport       ┌──────────┴────────┐
 │  DeltaCoopSidecar  │◄══ UDP (PoC) / Steam ══►│  DeltaCoopSidecar  │
 │  (host)            │    P2P (later)          │  (client)          │
 └───────────────────┘                          └───────────────────┘
```
- **Two links per machine:** (1) game ↔ local sidecar over loopback UDP;
  (2) sidecar ↔ sidecar over the peer transport (UDP loopback now, Steam P2P later).
- **Star of 2** for the PoC; the session registry already supports 3 players.
- **Host-authoritative-ready:** the host sidecar is player 1 and assigns ids; the
  PoC itself only relays position (no authority decisions yet — that starts Phase 3).

## Two protocols (intentionally separate)

### A. Peer wire protocol (`src/sidecar/Protocol/Protocol.cs`) — versioned
Header (9 bytes): `magic 'D''C' | u16 version | u8 type | u8 flags | u8 sender | u16 seq`.
Protocol version = **1**; handshake rejects mismatches.

| Type | Dir | Payload |
|---|---|---|
| HELLO | C→H | u16 version, str name |
| WELCOME | H→C | u8 assignedId, u32 hostClockMs |
| REJECT | H→C | u8 reason |
| PLAYER_STATE | ↔ | f32 x,y; u16 room; u8 facing,move; u16 sprite; f32 image; u16 hp; u32 tick |
| PING / PONG | ↔ | u32 clientTimeMs (echoed) |
| BYE | ↔ | u8 reason |

Channels: PLAYER_STATE/PING/PONG are unreliable (latest-wins); HELLO/WELCOME/
REJECT/BYE are control. (Reliability is provided by the transport; Steam Sockets
will supply true reliable lanes.)

### B. Game-link protocol (`src/sidecar/GameLink/GameBridge.cs`) — localhost only
Compact binary over loopback UDP between the GML object and the sidecar:
- game→sidecar: `0x01 HELLO`, `0x02 STATE(x,y,room,facing,move,sprite,image,hp)`
- sidecar→game: `0x81 WELCOME(id)`, `0x82 UPSERT(pid,online,…state…)`, `0x83 REMOVE(pid)`

## Data flow (one frame)
1. `obj_mp_net` Step samples the local `obj_mainchara`, sends `STATE` to the sidecar at 20 Hz.
2. Host/client sidecars exchange `PLAYER_STATE` over the peer transport at 20 Hz.
3. Each sidecar buffers remote snapshots and **interpolates** (render ~100 ms
   behind newest) in `SnapshotInterpolator`.
4. The sidecar pushes interpolated remote positions to its game as `UPSERT` at 60 Hz.
5. `obj_mp_net` Async Networking event updates/creates `obj_mp_remote`, which
   lightly smooths toward the target and **draws in world space**.

## Cameras (independent, no sync)
Each instance's existing DELTARUNE camera follows its **local** `obj_mainchara`.
`obj_mp_remote` is drawn in world coordinates, so the local camera places remotes
correctly with **zero camera-coordinate syncing** — satisfying "independent
cameras" for the PoC. (A camera-target override is only needed later, when the
local player may not be `obj_mainchara`.)

## Interpolation & responsiveness
- Local player: **no added delay** — moves from local input via the unmodified game.
- Remote players: interpolated in the sidecar (buffer + 100 ms delay) and smoothed
  locally in GML. No extrapolation (we hold last position) to avoid overshoot.

## Disconnect handling
- Graceful: `BYE` on quit → peer removes the avatar.
- Ungraceful: session times out a silent remote after 2 s → `REMOVE` to the game →
  avatar fades and is destroyed. Reconnect re-runs the handshake (full re-register).

## What the Steam step changes
Only the peer transport: a `SteamP2PTransport : ITransport` (Facepunch.Steamworks)
replaces `UdpTransport`. Protocol, session, interpolation, and all game code are
unchanged — that is the point of the transport-agnostic boundary.

## Not yet implemented (by design — later phases)
Authority/arbitration, world/flag sync, battles, saves, character select, lobby UI,
3-player UI, native-extension transport, host migration.
