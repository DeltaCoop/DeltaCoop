# DEVELOPMENT_ROADMAP.md

Detailed engineering roadmap. Companion to top-level `ROADMAP.md` (which is the
summary). This doc adds tasks, exit criteria, and complexity estimates.

Complexity scale (relative effort): �â—‹â—‹ small · â—â—â—‹ medium · â—â—â— large.
(Rendered plainly below as S / M / L.)

---

## Phase 0 — Research & audit  ·  *in progress*
**Done:** environment audit, `data.win` parser, chapter/runtime verification
(bytecode 17), save-system discovery, 14 research docs.
**Remaining:**
- Decompile & annotate the 6 critical scripts (player, camera, save, battle, door,
  follower) — see each subsystem doc's "verification tasks". **[M]**
- Decide native-extension vs. sidecar (close R-3 direction). **[S, decision]**
- Obtain Steamworks SDK + UMT CLI; verify C/C++ toolchain. **[S]**
**Exit gate:** architecture locked, PoC spec written, top risks R-1/R-3 have a plan.

## Phase 1 — Proof of Concept  ·  the critical de-risking milestone
**Goal:** two instances, Steam-connected, see each other move in a test room.
- Steam layer hello-world: lobby create/join + P2P send/recv via chosen bridge
  (extension on AppID 480, or sidecar). **[L]** (closes R-1, R-3)
- `obj_mp_net` GML bridge object wrapping the transport; async packet intake. **[M]**
- `src/networking` protocol v0 (`HELLO/WELCOME`, `PLAYER_STATE`). **[M]**
- `obj_mp_remote` renders a remote player from snapshots (reuse follower system).
  **[M]**
- Position/anim serialization @ 15–20 Hz + interpolation. **[M]**
- One hardcoded test room, no game logic. **[S]**
**Exit gate:** stable 2-player visible movement over real internet via Steam.
**Est. total: L.**

## Phase 2 — Independent cameras + lobby/char-select + 3rd player
- Per-instance camera follows local player (override `scr_outside_camera`/
  `__view_set` target). **[M]**
- L4D-style lobby UI + character selection via lobby member metadata. **[M]**
- 3-player session stability + player registry. **[M]**
**Exit gate:** each player own view; remotes visible; 2–3 players stable.
**Est: M–L.**

## Phase 3 — Overworld co-op (single shared room)
- Host-authoritative `global.flag[]` + `WORLD_EVENT` delta sync. **[L]**
- Interaction arbitration (`scr_interact` → intent → host). **[M]**
- Dialogue mirror + owner/spectator locks (`obj_dialoguer`). **[M]**
- Doors/save-points/chests/switches/collectibles sync. **[M]**
- Cutscene gating (host runner + mirror). **[L]**
**Exit gate:** a real Ch1 room fully co-op playable.
**Est: L.**

## Phase 4 — Transitions & shared save
- Synchronized room transitions (`obj_doorC`, party-linked). **[M]**
- Shared save model: host-only `scr_save`, `SAVE_SYNC` snapshots, backups,
  dedicated co-op slots, atomic writes. **[M]** (closes R-6)
- Decide v1 room policy (same-room) vs. v1.5 (room-scoped visibility). **[S]**
**Exit gate:** multi-room Ch1 segment co-op playable with shared save.
**Est: M–L.**

## Phase 5 — Battle multiplayer  ·  highest complexity
- One authoritative battle sim on host (`obj_battlecontroller`). **[L]**
- N souls (`obj_heart` + ownerId): independent pos/colour/HP/invuln. **[L]**
- Shared bullet patterns via spawn-event+trajectory; host-validated collision +
  lag comp. **[L]**
- Turn/ACT/menu arbitration; per-player HP, co-op down/revive semantics. **[L]**
- Prove on the simplest Ch1 fight, then one boss. **[M]**
**Exit gate:** a full Ch1 encounter + one boss co-op playable.
**Est: L (largest phase).**

## Phase 6 — Chapter coverage & compatibility matrix
- Per-encounter passes for Ch1→5 using `COMPATIBILITY_ANALYSIS.md`. **[L, ongoing]**
- Handle SOUL/board transforms, scripted attacks. **[L]**
**Exit gate:** documented, tested matrix per encounter.
**Est: L (spread over time).**

## Phase 7 — Resilience
- Disconnect/reconnect/resync; session recovery. **[M]**
- Host-drop graceful end; periodic snapshots enabling later migration. **[M]**
- Save backups/corruption guards hardening. **[S]**
**Exit gate:** sessions survive client drop + host drop gracefully. **Est: M.**

## Phase 8 — Modding SDK
- Stabilize `src/modding_api` boundary; synced-object + event registration. **[L]**
- Mod loader (build-time merge + data-driven registry) + examples. **[L]**
- Developer docs. **[M]**
**Exit gate:** a third party ships a network-synced custom character/mode.
**Est: L.**

---

## Subsystem complexity summary
| Subsystem | Complexity | Primary risk |
|---|---|---|
| Steam transport + bridge | L | R-1, R-3 |
| Networking core/protocol | M | R-8 |
| Players + remote render | M | low |
| Cameras | M | low |
| World/overworld sync | L | R-4, R-5 |
| Save system | M | R-6 |
| **Battle sync** | **L (highest)** | **R-2** |
| Compatibility (all chapters) | L (ongoing) | R-2 |
| Resilience/migration | M | R-7 |
| Modding SDK | L | design-debt if §9 of SDK doc ignored |

## Immediate next actions (post-research)
1. Decompile the 6 critical scripts → fill exact references in subsystem docs.
2. Acquire Steamworks SDK + UMT CLI; verify C/C++ toolchain.
3. Choose bridge (extension vs sidecar) and start Phase 1 PoC.
