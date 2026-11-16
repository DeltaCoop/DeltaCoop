# NETWORK_ARCHITECTURE.md

The gameplay networking model: authority, tick loop, protocol, prediction.
Transport is covered in `STEAM_NETWORKING_ANALYSIS.md`; this doc is
transport-agnostic above the `src/networking` boundary.

---

## 1. Authority model: **host-authoritative star**
- One peer is the **host** (the Steam lobby owner). The host runs the
  **authoritative simulation** for shared state and is the source of truth for
  story/save progression and battle outcomes.
- Clients send **inputs/intents**; the host applies them, updates authoritative
  state, and broadcasts **state deltas**.
- Topology: **star** (every client ↔ host). No client↔client traffic. This matches
  2–3 players and the "host controls the campaign" requirement. **[PROPOSAL]**

Rationale over alternatives:
- *Deterministic lockstep* (used by RTS) would require the GameMaker simulation to
  be bit-deterministic across machines — **not** achievable in a game we don't
  fully control (floating point, RNG, instance ordering). Rejected. **[ASSUMPTION]**
- *Pure peer-to-peer with distributed authority* complicates conflict resolution
  and save ownership. Rejected for v1.

## 2. What is authoritative vs. locally predicted
| Data | Authority | Client behaviour |
|---|---|---|
| Local player position/velocity/anim | **Client-owned**, host relays | Predict locally (instant input), send to host |
| Remote player position/anim | Host relay of owner | Interpolate between snapshots |
| Story flags / `global.flag[]` | **Host** | Apply host deltas; never self-advance main story |
| Room/world objects (doors, switches, chests) | **Host** | Request → host confirms → broadcast |
| NPC/dialogue/cutscene progression | **Host** (one interactor) | Spectate/lock |
| Battle phase/turn/enemy attacks | **Host** | Run visuals locally from host timeline |
| Own SOUL position (battle) | **Client-owned**, host validates | Predict; host authoritative for collision/damage |
| HP / damage / death | **Host** | Display; host decides |
| Save writes | **Host only** | Clients never write campaign save |

Principle: **movement is client-predicted for responsiveness; consequences (damage,
flags, save) are host-authoritative for consistency.**

## 3. Tick & update loop
- GameMaker runs at **30 FPS** in DELTARUNE (room speed). **[ASSUMPTION — verify in
  OPTN/room settings; Undertale/DR are 30fps.]**
- **Network tick:** send local state at a fixed rate (start **15–20 Hz** for
  overworld position; **30 Hz** for battle SOUL). Decouple from render.
- **Snapshot interpolation:** remote entities render ~100 ms (≈2–3 ticks) in the
  past, interpolating between the two most recent snapshots → smooth motion
  despite packet jitter. **[PROPOSAL]**
- **Unreliable** channel for position snapshots (latest-wins; loss is harmless).
  **Reliable ordered** channel for events (flag changes, interactions, battle
  phase transitions, save sync).

## 4. Client-side prediction & reconciliation
- **Overworld:** the local player moves immediately from local input (prediction).
  Because overworld movement rarely conflicts with host authority, reconciliation
  is light: the host may issue an **authoritative correction** (teleport/soft-snap)
  only on collision/warp disagreements. **[PROPOSAL]**
- **Battle SOUL:** local SOUL is predicted from input for zero-feel-latency.
  **Collision with bullets is validated by the host** using the SOUL position the
  client reports (with sanity bounds) + the host's bullet simulation. On
  disagreement the host's damage decision wins; a small grace/rollback window
  reduces unfair hits. See `BATTLE_SYNCHRONIZATION.md`. **[PROPOSAL]**
- Do **not** add blanket input delay. Responsiveness is a hard requirement for
  reaction-based battles.

## 5. Protocol (versioned)
- **Envelope:** `[u16 protocolVersion][u8 channel][u8 msgType][u16 seq][payload]`.
  Reject on version mismatch at handshake. **[PROPOSAL]**
- **Message types (initial set):**
  | Type | Dir | Channel | Purpose |
  |---|---|---|---|
  | `HELLO` / `WELCOME` | C↔H | reliable | handshake, version, assign playerId |
  | `PLAYER_STATE` | C→H→all | unreliable | pos, vel, facing, animIndex, frame, room |
  | `INPUT_INTENT` | C→H | reliable | interaction/confirm presses |
  | `WORLD_EVENT` | H→all | reliable | flag set, object state, door open |
  | `ROOM_CHANGE` | H→all | reliable | authoritative room transition |
  | `CUTSCENE` | H→all | reliable | start/step/end, locked participants |
  | `BATTLE_SETUP` | H→all | reliable | encounter id, participants, soul assignment |
  | `BATTLE_TICK` | H→all | unreliable | bullet spawns/positions, phase timer |
  | `SOUL_STATE` | C→H | unreliable | own soul pos for validation |
  | `DAMAGE` | H→all | reliable | who took damage, new HP |
  | `SAVE_SYNC` | H→all | reliable | authoritative save snapshot/delta |
  | `PING` | C↔H | unreliable | RTT/clock sync |
- **Serialization:** compact binary; given the GM extension ABI passes strings,
  encode binary as length-prefixed bytes through the native layer (not GML string
  math). Define each message in `src/networking` with explicit field order.
  **[PROPOSAL]**

## 6. Clock & ordering
- Host timeline is canonical. Clients estimate **offset + RTT** via `PING`.
- Battle events carry a **host tick stamp** so clients schedule bullet
  spawns/phase changes on a shared timeline despite latency. **[PROPOSAL]**

## 7. Reliability, loss, and bad input
- Unreliable position loss → ignored (next snapshot supersedes).
- Reliable events → ordered, retransmitted by transport (Steam Sockets handles it).
- **Validation:** host rejects malformed/out-of-range messages; clients ignore
  messages failing version/sanity checks. Never trust client-reported damage,
  flags, or save data. **[PROPOSAL]**

## 8. Disconnect / reconnect / recovery
- Client drop: host marks player `disconnected`, freezes/removes their avatar,
  continues session; on reconnect, host sends a **full state resync** (world
  snapshot + relevant flags + current room/battle). **[PROPOSAL]**
- Host drop: hardest case. v1 = **graceful session end with host's last
  authoritative save preserved**; host migration is a **stretch goal** (requires
  transferring authority + save ownership + re-pointing the star topology). See
  `TECHNICAL_RISKS.md` R-7 and `SAVE_SYSTEM.md`. **[PROPOSAL]**

## 9. Bandwidth sketch (2–3 players)
- `PLAYER_STATE` ≈ 16–24 B × 20 Hz × (N−1) peers ≈ a few KB/s. Trivial.
- Battle `BATTLE_TICK` with many bullets is the peak: send **spawn events +
  deterministic trajectories** rather than per-bullet positions every tick to keep
  it bounded. **[PROPOSAL]**

## 10. Layer boundary
`src/networking` exposes: `connect/host`, `send(channel,type,payload)`,
`on_message(type, handler)`, `tick()`, `peers()`, `is_host()`. Everything above
(players, world, battle, saves) uses only this interface — so the Steam transport
can be swapped for a sidecar/loopback for testing without touching gameplay code.
This boundary is also the base for the **modding API**.
