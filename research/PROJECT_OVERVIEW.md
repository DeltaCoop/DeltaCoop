# PROJECT_OVERVIEW.md

## 1. Vision
DeltaCoop is an **online cooperative multiplayer** modification of DELTARUNE for
**2–3 players**. Each player runs their own copy, joins via Steam, picks a
character, and plays on their own machine with **independent movement, controls,
and camera**, while the group shares **one campaign, one save, and the same
battles**.

Experience pillars:
- **Lobby & character select** — Left 4 Dead style.
- **Shared visible world** — GTA San Andreas Multiplayer style.
- **Unchanged DELTARUNE gameplay & story** — we add co-op, we don't rewrite the game.

Explicitly **not** local same-screen co-op. Every participant = one game instance.

## 2. Hard requirements (from the brief)
- One shared campaign; **host is authoritative** over save/progression.
- Independent per-player: identity, position, movement, animation, camera,
  controls, HP, battle SOUL, damage state.
- Players see each other in their local views.
- Shared battles with multiple independent SOULs.
- Single-player must still work, unchanged.
- Target chapters **1–5**, extensible to future chapters.
- Eventually ship a **multiplayer modding SDK** (own ecosystem; no obligation to
  support existing single-player mods).
- Safety: never overwrite original saves without backups; never modify the
  original install during research; handle disconnect/reconnect/recovery.

## 3. Feasibility verdict (summary — details in the subsystem docs)
| Requirement | Verdict | Confidence |
|---|---|---|
| Separate instances connected via Steam | **Feasible** | High |
| Remote player rendering | **Feasible** (game has a party-follower system to model on) | High |
| Independent cameras | **Feasible** (GMS2 cameras/views are scriptable) | High |
| Shared single-room overworld co-op | **Feasible, hard** | Medium-High |
| Players in *different* rooms simultaneously | **Feasible but very invasive**; v1 should constrain | Medium |
| Shared narrative progression | **Feasible** via host authority + event arbitration | Medium |
| Multiplayer battles (multi-SOUL) | **Feasible, hardest subsystem** | Medium |
| Reaction-sensitive battle netcode | **Feasible** with prediction + host-validated collision | Medium |
| Shared saves | **Feasible** (line-based save format is tractable) | High |
| Host disconnect / migration | **Partial**; full migration is a stretch goal | Low-Medium |

No requirement is currently assessed as *infeasible*. The two highest-risk areas
are **battle synchronization** and **multi-room support**.

## 4. Why this is tractable
- DELTARUNE ships as **VM bytecode (version 17, GMS 2.3+)**, which
  UndertaleModTool can decompile and recompile. A YYC build would have made this
  near-impossible; it is not YYC. **[VERIFIED]**
- The game **already loads GameMaker native extension DLLs** (Chapter 5), so a
  Steam networking native extension fits the shipping runtime. **[VERIFIED]**
- The game already has a **multi-character party + follower system**
  (`obj_heroparent` → Kris/Susie/Ralsei, `obj_caterpillarchara`) — a natural
  template for rendering remote players. **[VERIFIED]**

## 5. Architecture at a glance (proposed)
Six layers, mapped to `src/`:
1. **Multiplayer Core** (`src/core`) — session lifecycle, player registry,
   fixed-tick update, authority model.
2. **Networking Layer** (`src/networking`) — transport-agnostic protocol,
   (de)serialization, reliability, versioning.
3. **Steam Layer** (`src/steam`) — lobby, matchmaking, P2P transport via a native
   extension DLL bridging Steamworks to GML.
4. **Game Integration Layer** (`src/players`, `camera`, `world`, `battle`,
   `saves`) — the GML-side objects/patches that hook DELTARUNE's systems.
5. **Modding API** (`src/modding_api`) — stable public boundary for 3rd-party
   multiplayer mods.
6. **Mod Loader + Dev Tools** — later phase.

The **Networking + Steam layers are generic**; the **Game Integration layer** is
DELTARUNE-specific and where most reverse-engineering effort goes.

## 6. Phase plan (see ROADMAP.md)
Phase 0 research → **Phase 1 PoC** (two instances see each other move) → cameras
& 3rd player → overworld co-op → transitions & shared save → **battles** →
chapter coverage → resilience → SDK.

## 7. What "done" means
A stable, genuinely playable DELTARUNE co-op with shared campaign progression,
independent players and cameras, cooperative battles, and an extensible SDK.

## 8. Document map
This overview sits above 13 companion documents (see README). Read order for a
new engineer: `ENVIRONMENT_AUDIT` → `GAME_ARCHITECTURE` → `NETWORK_ARCHITECTURE`
→ `STEAM_NETWORKING_ANALYSIS` → subsystem docs → `TECHNICAL_RISKS` →
`DEVELOPMENT_ROADMAP` → `TEST_PLAN`.
