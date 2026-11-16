# DeltaCoop — DELTARUNE Online Cooperative Multiplayer

> **Status: Phase 0 — Research & Technical Audit.** No multiplayer code has been
> written yet. This phase produces evidence-based engineering documents that
> decide the architecture *before* implementation begins.

DeltaCoop is a long-term modification that lets **2–3 players** play DELTARUNE
together over the internet through Steam. Each player runs their **own copy** of
the game on their **own computer**, picks their **own character**, and has
**independent movement, controls, and camera**, while sharing one cooperative
campaign and fighting in the same battles.

The target experience blends:

- **Left 4 Dead**-style lobby + character selection,
- **GTA: San Andreas Multiplayer**-style shared world with visible players,
- original DELTARUNE gameplay and narrative.

This is **not** local/same-screen multiplayer. Every participant has a separate
game instance connected over the network.

---

## What has been verified about this environment

All facts below were confirmed by direct inspection on 2026-11-16 (see
[`research/ENVIRONMENT_AUDIT.md`](research/ENVIRONMENT_AUDIT.md)).

| Item | Finding |
|---|---|
| Game | DELTARUNE, Steam AppID **1671210**, build **24484059** |
| Install | `C:\Program Files (x86)\Steam\steamapps\common\DELTARUNE` |
| Structure | Top-level launcher `data.win` + per-chapter `chapterN_windows\data.win` for **chapters 1–5** |
| GameMaker runtime | **Bytecode version 17** (GameMaker Studio **2.3+** family) in every chapter |
| Native extensions | Chapter 5 already ships GM native DLLs — native extension integration is proven to work in this game |
| Save data | Line-based positional files `%LOCALAPPDATA%\DELTARUNE\filechN_slot`, global `dr.ini`, Steam autocloud |
| Player object | `obj_mainchara`; party followers `obj_heroparent`→`obj_herokris/susie/ralsei`; `obj_caterpillarchara` |
| Camera | `scr_outside_camera`, `__view_get/__view_set/__init_view` (GMS2 single-camera) |
| SOUL / battle | `obj_heart` (the SOUL), `obj_battlecontroller`, `obj_bulletparent`, `obj_monsterparent` |
| Tools present | UndertaleModTool (GUI, Underanalyzer decompiler), GameMaker **LTS 2026** (2026.0.0.16), Python 3.14, Git 2.55, VS Code |

> ⚠️ The installed GameMaker IDE (LTS 2026) does **not** necessarily match
> DELTARUNE's shipping runtime. The game data is modded via **UndertaleModTool**
> (bytecode patching of `data.win`), not by rebuilding in the GameMaker IDE.

---

## Repository layout

```
DeltaCoop/
├── docs/            Human-facing design docs (filled as the project matures)
├── research/        Phase-0 technical research (the 14 audit documents)
├── src/
│   ├── core/        Multiplayer core (session, player registry, tick loop)
│   ├── networking/  Transport abstraction, protocol, serialization
│   ├── steam/       Steamworks lobby + networking native extension bridge
│   ├── players/     Remote player objects, movement, animation sync
│   ├── camera/      Per-client independent camera
│   ├── world/       Overworld sync (NPCs, doors, puzzles, cutscenes)
│   ├── battle/      Shared battle simulation, multi-SOUL, bullet sync
│   ├── saves/       Shared campaign save model + host authority
│   ├── compatibility/ Per-encounter compatibility matrix & shims
│   └── modding_api/ Public SDK boundary for third-party multiplayer mods
├── scripts/         UMT automation scripts (.csx) and build helpers
├── tools/           Reverse-engineering helpers (e.g. data.win parser)
├── tests/           Test plans and harnesses
├── builds/          (gitignored) produced mod builds
├── backups/         (gitignored) backups of original data.win before patching
└── examples/        Example SDK mods
```

## The 14 research documents (`research/`)

1. `PROJECT_OVERVIEW.md` — vision, scope, phase plan
2. `ENVIRONMENT_AUDIT.md` — verified machine/tooling/game inventory
3. `GAME_ARCHITECTURE.md` — how DELTARUNE is built (objects, scripts, globals)
4. `STEAM_NETWORKING_ANALYSIS.md` — Steamworks lobby + transport options
5. `NETWORK_ARCHITECTURE.md` — host-authoritative model, protocol, prediction
6. `PLAYER_AND_CAMERA_SYSTEM.md` — multi-player + independent cameras
7. `WORLD_SYNCHRONIZATION.md` — overworld co-op sync
8. `BATTLE_SYNCHRONIZATION.md` — multi-SOUL battle simulation
9. `SAVE_SYSTEM.md` — shared campaign save strategy
10. `MODDING_SDK_DESIGN.md` — public API for third-party multiplayer mods
11. `COMPATIBILITY_ANALYSIS.md` — per-encounter compatibility matrix
12. `TECHNICAL_RISKS.md` — ranked risks + mitigations
13. `DEVELOPMENT_ROADMAP.md` — milestones, PoC-first
14. `TEST_PLAN.md` — how each subsystem is validated

Every document labels claims as **[VERIFIED]**, **[STRONG ASSUMPTION]**,
**[HYPOTHESIS]**, or **[PROPOSAL]**.

## Legal / ethical notes

- You must own DELTARUNE. This project distributes **patches/scripts**, never
  original game assets or decompiled game code.
- The `.gitignore` blocks `*.win`, assets, and save files from ever entering the
  repo. Original `data.win` files are backed up locally (in gitignored
  `backups/`) before any modification.
- The original game installation is never modified in place during research.

## First implementation milestone (after research)

A minimal **proof of concept**: two separate DELTARUNE instances on two
computers connect through Steam, enter a shared test room, and **see each
other's independently controlled characters moving**. This validates transport +
remote rendering before the full experience is built.
