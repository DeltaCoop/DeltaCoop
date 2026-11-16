# MODDING_SDK_DESIGN.md

The future public API for third-party **multiplayer-compatible** mods. Not built
in the first phase, but the architecture must leave room for it. We do **not**
support existing single-player DELTARUNE mods; we define our own ecosystem.

---

## 1. Goals
Let third-party developers add, without touching unstable internals:
- Custom multiplayer characters.
- Custom game modes & rules.
- New gameplay mechanics and battle mechanics.
- New encounters.
- Custom events and interactions.
- New **network-synchronized** objects.

## 2. Layering (the API boundary)
```
[ Third-party mods ]            ← untrusted, versioned against public API
        │  (public API only)
┌───────────────────────────────┐
│  Modding API  (src/modding_api)│  ← STABLE boundary; the only surface mods see
├───────────────────────────────┤
│  Game Integration (players,    │
│  camera, world, battle, saves) │  ← DeltaCoop-internal, may change freely
├───────────────────────────────┤
│  Networking Layer              │  ← NOT exposed raw to mods
├───────────────────────────────┤
│  Steam Transport               │
└───────────────────────────────┘
```
**Hard rule (from brief):** do **not** expose raw networking/transport to mods.
Mods declare *what* to sync; the core decides *how* it goes on the wire. **[PROPOSAL]**

## 3. The core abstraction: **synchronized entities & events**
Instead of letting mods send packets, give them two primitives:

### 3.1 Networked variables / state objects
A mod registers a **synced object type** with a schema:
```
mp_register_sync_object("mymod_crate", {
    fields: [ {name:"x", type:real, authority:host},
              {name:"open", type:bool, authority:host} ],
    on_apply: <callback to update the GM instance from state> );
```
The core handles ownership, delta encoding, interpolation, and reliability based
on declared `authority` and `type`. **[PROPOSAL]**

### 3.2 Networked events (RPC-like, mediated)
```
mp_register_event("mymod_pull_lever", {authority:host, reliable:true},
                   <handler(senderPlayerId, args)>);
mp_send_event("mymod_pull_lever", {leverId: 3});   // routed via host, validated
```
Events are **always mediated by host authority** — a client "sends" an intent; the
host validates and broadcasts the authoritative result. Mods cannot bypass this.
**[PROPOSAL]**

## 4. Extension points (hooks)
A registration API (not monkey-patching internals):
- `mp_register_character(id, {sprites, soul_color, stats, ...})` — custom MP char.
- `mp_register_game_mode(id, {on_session_start, on_tick, rules})`.
- `mp_register_encounter(id, {enemies, attack_scripts, soul_rules})`.
- `mp_register_interactable(objectType, {on_interact(player)})`.
- `mp_hook(event_name, handler)` for a **curated** set of lifecycle events
  (session start/end, player join/leave, room enter, battle start/end, save).
**[PROPOSAL]** The curated hook list is the stability contract; internal objects
(`obj_mp_net`, `obj_mp_remote`) are **not** part of the API.

## 5. Determinism & authority rules for mods
- Mod-synced state must declare authority (host/owner). The core rejects
  client-authored host-authoritative writes.
- Mod battle content uses the same **spawn-event + trajectory** model so custom
  bullets sync cheaply (see `BATTLE_SYNCHRONIZATION.md`). Mods that need
  per-tick positions must opt in and accept bandwidth cost.

## 6. Versioning & compatibility
- Public API is **semver**'d independently from internals.
- Each mod declares `requires_api: ">=1.2 <2.0"`; the loader refuses incompatible
  mods and refuses to start a session where peers' mod sets/versions disagree
  (all peers must run the same mod set — enforced via lobby metadata hash).
  **[PROPOSAL]**

## 7. Mod loader (later phase)
- Discovers mods in a `mods/` folder; each mod = metadata manifest + GML scripts
  (and optional assets) applied to the patched `data.win` at build/load time.
- Because DELTARUNE is `data.win` VM bytecode, "loading" a mod realistically means
  **compile-time patching** (UMT-style) rather than runtime DLL loading, unless we
  build a GML-level script interpreter/registry. v1 loader = build-time mod merge;
  runtime registry for data-only mods (characters/encounters) where feasible.
  **[HYPOTHESIS — the runtime vs. build-time split needs a Phase-8 spike.]**

## 8. Developer tools & docs (later)
- API reference, example mods in `examples/`, a protocol/version compatibility
  checker, and a local 2-instance test harness (`tests/`).

## 9. What the first phases must preserve for this to be possible
- Keep the **`src/networking` public interface** (`send/on_message/tick/peers/
  is_host`) clean and the **only** way gameplay touches the wire.
- Route **all** world/battle mutations through host-authoritative event handlers
  (not ad-hoc code) so the same path can later carry mod events.
- Keep player/character definitions **data-driven** (lookup tables), not hardcoded,
  so custom characters slot in.
These are design constraints on Phases 1–6, not features — enforce them early.

## 10. Risk
- **Low for v1** (deferred), but **high if ignored**: retrofitting a clean API onto
  tangled internals is expensive. Mitigation = the Phase-1–6 constraints in §9.
