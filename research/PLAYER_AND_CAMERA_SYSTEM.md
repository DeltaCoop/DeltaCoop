# PLAYER_AND_CAMERA_SYSTEM.md

Independent players + independent cameras. Grounded in verified objects:
`obj_mainchara`, `obj_heroparent`/`obj_herokris/susie/ralsei`,
`obj_caterpillarchara`, camera scripts `__view_set*`, `scr_outside_camera`.

---

## 1. Players

### 1.1 Local vs. remote split
- **Local player** = the existing `obj_mainchara` on each client, but we **rebind
  input and camera to *this* client's player only**. Each machine's
  `obj_mainchara` is "you". **[PROPOSAL]**
- **Remote players** = a new object **`obj_mp_remote`**, one instance per other
  participant, driven entirely by `PLAYER_STATE` network snapshots (no input, no
  AI). **[PROPOSAL]**

### 1.2 Why remote rendering is low-risk here
DELTARUNE already renders **multiple trailing party characters with correct depth
sorting** via `obj_heroparent` + `obj_caterpillarchara`. `obj_mp_remote` reuses
that sprite/animation/depth machinery but swaps the data source from the
caterpillar path to the network. **[PROPOSAL, VERIFIED building blocks]**

### 1.3 Per-player state (network-synced)
```
playerId, steamId, characterId
x, y, roomId
facing (dir), moveState (idle/walk/run)
sprite_index, image_index (animation frame)
hp, maxhp            (individual)
soul color/mode      (battle)
flags: in_cutscene, disconnected
```

### 1.4 Character selection
- Each player's `characterId` chosen in the lobby (member metadata) → determines
  sprite set (Kris/Susie/Ralsei or custom via SDK). **[PROPOSAL]**
- Overworld sprites exist for the party (`obj_hero*`); mapping characterId →
  sprite set is a lookup table. Battle SOUL colour may key off character.

### 1.5 Animation sync
- Send `sprite_index` + `image_index` (or a compact animState enum + phase) at tick
  rate; remote interpolates position and advances animation locally to hide jitter.
  **[PROPOSAL]**

### 1.6 Single-player assumptions to override
- Input → only local player (gate `scr_controls_default` consumers by "is this the
  local player?").
- `obj_caterpillarchara` AI followers: in co-op, decide whether party followers
  remain AI (Ralsei as NPC) or are replaced by human players. v1 proposal: human
  players replace party slots; remaining slots stay AI. **[PROPOSAL]**
- Depth/collision: remote players should collide with world solids but **not**
  block each other hard by default (ghost/soft collision) to avoid desync-induced
  stucks. Tunable. **[PROPOSAL]**

---

## 2. Cameras (critical requirement)

### 2.1 Requirement
Each client sees the world from **its own player's** position; remote players are
visible inside that local view. P1 sees from P1, P2 from P2, P3 from P3.

### 2.2 Feasibility — **high**
GameMaker Studio 2 cameras are fully scriptable:
- Each room has `view_camera[0..7]`; a camera has a view matrix set via
  `camera_set_view_pos`, `camera_set_view_target`, `camera_set_view_size`.
- DELTARUNE already drives its camera through `__view_set*` / `scr_outside_camera`,
  which means **there is a single chokepoint we can override** to make the camera
  follow the local player instead of a globally-assumed protagonist. **[VERIFIED
  building blocks, PROPOSAL for override]**

### 2.3 Design — **one camera per instance, not split-screen**
Because every player runs a **separate game instance**, we do **not** need
multi-viewport split-screen. Each instance has **one camera** that:
1. Targets the **local** player's `obj_mainchara`.
2. Renders the same room, including all `obj_mp_remote` instances currently in that
   room.

This is far simpler than same-screen multiplayer: "independent cameras" is
satisfied by each machine simply tracking its own player. **[PROPOSAL]**

### 2.4 Implementation approach
- Replace/shim the camera-follow target in `scr_outside_camera` / `__view_set` so
  it reads `global.local_player` rather than a hardcoded protagonist reference.
- Keep DELTARUNE's existing camera easing/bounds logic intact (preserve feel).
- For cutscenes that script the camera (pan to an NPC), the **authoritative
  cutscene** drives the camera for *participants*; non-participants either mirror
  the cutscene camera (shared cinematic) or keep local control (free). Policy per
  cutscene — default: mirror, to preserve narrative framing. **[PROPOSAL]**

### 2.5 Edge cases
- Players in **different rooms**: each instance renders its own room; no shared
  camera concerns (but see world-sync multi-room feasibility). **[note]**
- Camera-bound puzzles/triggers that assume the protagonist is on-screen must be
  checked per compatibility matrix. **[HYPOTHESIS]**

---

## 3. Verification tasks (Phase 1–2)
1. Decompile `obj_mainchara` Step + `scr_outside_camera` to find the exact
   camera-target reference to override. **[to-do]**
2. Prototype `obj_mp_remote` rendering a second character from fake snapshots
   locally (no network) → confirm sprite/depth reuse works. **[PoC step]**
3. Then feed it from real network state (Phase 1 PoC success criterion).

## 4. Risk notes
- **Low risk:** remote rendering (reuses shipped follower system), per-instance
  camera (single chokepoint).
- **Medium:** collision/stuck handling between players; cutscene camera policy.
