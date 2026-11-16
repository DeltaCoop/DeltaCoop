# DeltaCoop Roadmap

Phases are sequential; each gate must pass before the next begins. Dates are
relative effort estimates, not calendar commitments.

## Phase 0 — Research & Technical Audit  ← *current*
**Goal:** evidence-based architecture decisions before any multiplayer code.
- [x] Environment audit (game version, runtime, tools)
- [x] `data.win` parser + chapter inventory (bytecode 17 / GMS 2.3+)
- [x] Save system + save-location discovery
- [ ] Complete 14 research documents in `research/`
- [ ] Decompile & annotate the critical scripts (player, camera, save, battle)
- [ ] Decide: native Steam extension vs. GM networking vs. external sidecar
**Exit gate:** architecture chosen, risks ranked, PoC spec written.

## Phase 1 — Proof of Concept (networking + rendering)
**Goal:** two instances, Steam-connected, see each other move in a test room.
- [ ] Steam native extension (lobby create/join + P2P messages) — hello-world
- [ ] GM-side bridge object `obj_mp_net` wrapping the extension
- [ ] Remote player object `obj_mp_remote` rendered from network state
- [ ] Position/animation serialization at fixed tick rate + interpolation
- [ ] One hardcoded test room, no game logic
**Exit gate:** stable 2-player visible movement over real internet via Steam.

## Phase 2 — Independent cameras + 3rd player
- [ ] Per-client camera follows the *local* player, renders remote players
- [ ] Lobby UI + character selection (L4D-style)
- [ ] 3-player session stability
**Exit gate:** each player has own view; remotes visible; 2–3 players stable.

## Phase 3 — Overworld co-op (single shared room)
- [ ] Host-authoritative room state; clients mirror
- [ ] NPC interaction / dialogue arbitration (one authoritative interactor)
- [ ] Doors, save points, chests, switches, collectibles sync
- [ ] Cutscene gating (one protagonist semantics preserved)
**Exit gate:** a real Chapter 1 room is co-op playable start to finish.

## Phase 4 — Room transitions & shared progression
- [ ] Synchronized room transitions (`obj_doorC`)
- [ ] Decide v1 policy: players locked to same room vs. free roam (see
      `research/WORLD_SYNCHRONIZATION.md`)
- [ ] Shared save model + host authority (`research/SAVE_SYSTEM.md`)
**Exit gate:** a multi-room Chapter 1 segment co-op playable with shared save.

## Phase 5 — Battle multiplayer
- [ ] One authoritative battle simulation on host
- [ ] Multiple independent SOULs (`obj_heart` per player), individual HP/colour
- [ ] Shared bullet patterns, host-validated collision, client prediction
- [ ] Turn/ACT/menu arbitration
**Exit gate:** a full Chapter 1 encounter + one boss co-op playable.

## Phase 6 — Chapter coverage & compatibility matrix
- [ ] Chapters 1–5 encounter pass using `research/COMPATIBILITY_ANALYSIS.md`
- [ ] Handle SOUL transformations, battle-box transforms, scripted attacks
**Exit gate:** documented, tested compatibility matrix per encounter.

## Phase 7 — Resilience
- [ ] Disconnect/reconnect, session recovery, host-migration strategy
- [ ] Save backups + corruption guards
**Exit gate:** sessions survive a client drop and a host drop gracefully.

## Phase 8 — Modding SDK
- [ ] Stable public API boundary (`src/modding_api/`)
- [ ] Mod loader + example mods in `examples/`
- [ ] Developer docs
**Exit gate:** a third party can ship a network-synced custom character/mode.

## Non-goals (v1)
- Compatibility with existing single-player DELTARUNE mods.
- Competitive/PvP modes.
- Mobile/console targets.
