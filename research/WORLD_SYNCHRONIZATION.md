# WORLD_SYNCHRONIZATION.md

Overworld co-op: NPCs, dialogue, doors, chests, save points, puzzles, switches,
collectibles, cutscenes, room transitions, and the hard "different rooms"
question. Grounded in: `global.flag[]` state model, `obj_interactable`,
`scr_interact`, `obj_doorC`, `obj_event_manager`, `obj_roomcontroller`.

---

## 1. Core model: host-authoritative world, flag-delta sync
Most persistent world state lives in **`global.*` / `global.flag[]`**
(**[ASSUMPTION — DR/UT convention; confirm by decompile]**). Strategy:
- The **host owns the canonical `global.flag[]`**.
- Any gameplay action that would set a flag goes **through the host**: client
  sends `INPUT_INTENT`, host applies, host broadcasts `WORLD_EVENT` (flag delta).
- Clients apply deltas; **clients never set story flags locally**. This directly
  implements "individual clients must not independently advance the main story."
  **[PROPOSAL]**

## 2. Interactions (NPCs, signs, objects)
- `scr_interact` fires on proximity+facing+confirm. For co-op:
  1. Local player presses confirm near `obj_interactable` → send `INPUT_INTENT`.
  2. Host validates (is that player actually adjacent? is the object free?).
  3. Host runs the interaction authoritatively and broadcasts the result
     (dialogue start, flag change, item grant).
- **Conflict:** two players interact the same object same tick → host processes
  the first by arrival order, rejects/queues the second. **[PROPOSAL]**

## 3. Dialogue synchronization
- `obj_dialoguer`/`obj_writer` run a typewriter + choice flow assuming one reader.
- Proposal: when a dialogue starts, host marks it with an **owner** (the
  interacting player). Owner advances text; others see a **synchronized read-only**
  view of the same `obj_dialoguer` (text, portrait, position mirrored via
  `CUTSCENE`/`WORLD_EVENT`), and are input-locked for that dialogue.
- Choice boxes (`obj_choicer_*`): only the **owner** chooses; the chosen branch is
  broadcast. **[PROPOSAL]**

## 4. Doors, chests, save points, switches, collectibles
| Object | Sync rule |
|---|---|
| `obj_doorC` / transitions | Host-authoritative room change (see §6) |
| Chests / item pickups | Host grants to party inventory once; broadcast "taken" so it can't be double-collected |
| Save points | Only host commits the campaign save; any player may *request* a save → host confirms (see `SAVE_SYSTEM.md`) |
| Switches / puzzle elements | Host owns switch state; client toggles are requests; broadcast resulting state |
| Collectibles (e.g. hidden items) | Host-owned flag; first valid collector wins |

## 5. Cutscenes & scripted scenes (one-protagonist problem)
- Cutscenes (`obj_event_manager`, `*cutscene`) script the single protagonist, lock
  input, move the camera, and advance flags.
- Proposal: a cutscene has **one authoritative runner** (host). The scene plays on
  the host and is **mirrored** to clients via `CUTSCENE` messages (step index,
  camera, actor positions). Non-participant players are **input-locked and set to
  spectate** for the scene's duration, preserving original narrative behaviour.
- Scenes that *require* "Kris" specifically should bind to whichever player holds
  the Kris role (or to the host if ambiguous). Catalogued per encounter in
  `COMPATIBILITY_ANALYSIS.md`. **[PROPOSAL]**

## 6. Room transitions
- `obj_doorC` calls `room_goto`. In co-op the question is **who moves and when**.
- v1 policy (recommended): **party-linked transitions** — when any player enters a
  transition trigger, the host coordinates moving the **whole group** to the new
  room (like DR's party moving together), with a short "wait for all" or
  "auto-pull" rule. This sidesteps the different-rooms problem for v1. **[PROPOSAL]**

## 7. The "different rooms simultaneously" question
**Feasibility: technically possible but highly invasive. [ASSUMPTION/HYPOTHESIS]**

Why it's hard:
- A GameMaker **room** is a container of instances; changing room **destroys all
  non-persistent instances** and creates the new room's. Two players in two rooms
  means **two different active instance sets** — but each game instance can only
  have **one active GameMaker room at a time**. A client in Room B cannot natively
  render Room A's objects for a player who stayed there.
- So "P1 in room A, P2 in room B, both visible to each other" is **not** natively
  supported — each client only simulates its own current room.

Workable interpretations:
1. **Independent exploration, not co-visible:** each player can be in a different
   room; you simply don't *see* players who aren't in your room. The host tracks
   each player's `roomId`; `obj_mp_remote` is only instantiated for players sharing
   your room. World flags stay globally synced. This **is** feasible and
   moderately invasive. **[PROPOSAL for v1.5]**
2. **Fully co-visible across rooms:** would require rendering remote rooms or a
   custom streaming system — **out of scope**. **[rejected v1]**

**v1 recommendation:** **party-linked, same-room co-op** (§6). **v1.5 stretch:**
interpretation (1) — split exploration with room-scoped visibility. Do **not**
silently assume same-room forever; the global-flag model already supports (1).

## 8. NPC & world-object simulation ownership
- Ambient NPCs with movement/AI: **host simulates**, broadcasts positions
  (treat like low-priority remote entities). For purely decorative NPCs, clients
  may simulate locally if deterministic enough; prefer host-owned for anything
  that gates progress. **[PROPOSAL]**

## 9. Order of advancement rule
> **Exactly one authoritative event advances shared story progression.**
Implemented by: all flag writes routed through the host; a single `WORLD_EVENT`
log that is the ordered source of truth; clients are pure appliers. **[PROPOSAL]**

## 10. Verification tasks
1. Confirm world state really is `global.flag[]`-centric (decompile `scr_save`,
   `obj_event_manager`, a few `*_event` objects). **[to-do]**
2. Enumerate flag-setting call sites to build the `INPUT_INTENT → host` routing.
3. Prototype one Chapter-1 room (NPC + door + a switch) end-to-end. **[Phase 3]**

## 11. Risk
- **Medium-high.** The flag-delta model is sound, but the volume of
  one-protagonist scripted content (cutscenes, puzzles) means heavy per-scene
  arbitration work, tracked in the compatibility matrix.
