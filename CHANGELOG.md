# Changelog

All notable changes to DeltaCoop are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### 2026-11-16 — Phase 1: PoC achieved + Steam transport implemented
- **Two-instance PoC achieved (loopback):** two patched DELTARUNE processes + a
  host/client sidecar each, both warped into `room_krisroom`, each rendering the
  other player in-world (`obj_mp_remote`, HUD `remotes:1`, `P1` nametag). Verified
  by screenshots + both sidecar logs (`GAME STATE recv pos=(246,97)`).
- Fixes found by running: `global.hp` is an array (coerce state to numbers);
  `network_send_udp` prepends a 12-byte GM header (strip in GameBridge).
- Added a debug warp (`DELTACOOP_AUTOWARP` env / `M` key) into an overworld room.
- **Steam P2P transport implemented** (`src/sidecar/Steam/SteamNet.cs`,
  Steamworks.NET 2024.8.0): `SteamManager` (lobby create/join, peer resolution) +
  `SteamP2PTransport : ITransport`; `steamhost`/`steamjoin` commands. **Steam init +
  lobby creation validated live on AppID 480.** Two-machine P2P exchange still
  needs a second machine. Gotcha documented: use a third-party redistributable
  `steam_api64.dll` (Valve's game builds lack the flat API). See
  `docs/phase1/STEAM_SETUP.md`.

### 2026-11-16 — Phase 1: Runtime validation (patch applied to a copy & run live)
- Built a headless patcher (`tools/patcher`) and applied the MP patch to a COPY of
  Chapter 1; ran the real game from `builds/poc/smoke/` (full chapter payload).
- **Validated in-game:** patched DELTARUNE boots and runs; `obj_mp_net` spawns at
  boot via `obj_gamecontroller`; `network_create_socket`/`network_send_udp` execute
  at runtime; sidecar received the game packet (`GAME CONNECTED`); Async Networking
  event works (HUD shows `local id:1` after `WELCOME`); PoC HUD renders live. The
  critical unknown (GM `network_*`/Async in a patched build) is resolved: **yes**.
- **Fixed two bugs found by running it:** (1) run folder needs full chapter assets
  (`lang/` etc.) or DELTARUNE's localization init crashes; (2) this game's GML
  compiler doesn't support the `[? ]` ds_map accessor — switched to
  `ds_map_find_value`/`ds_map_replace`.
- Spawn point changed to `obj_gamecontroller` Create (boot, persistent).
- Still outstanding: two instances in a gameplay room seeing each other; Steam
  transport; second machine. See `docs/phase1/RUNTIME_VALIDATION.md`.

### 2026-11-16 — Phase 1: Proof-of-Concept foundations
- **Step 1 (uncertainties resolved):** MSVC C++ Build Tools + .NET 10 SDK present;
  Facepunch.Steamworks (NuGet) avoids the gated SDK download; sidecar path needs
  only GM built-in `network_*` (avoids native-extension injection for the PoC);
  UMT `ImportGML` auto-creates objects/events. See `research/PHASE1_STEP1_FINDINGS.md`.
- **Decision (user):** C# sidecar transport; loopback first then Facepunch; patch
  backed-up + staged (apply after review); single-machine testing.
- **Networking core (built + tested):** versioned binary protocol, `NetSession`
  (handshake, player registry, RTT, timeout disconnect), snapshot interpolation,
  in-memory + UDP transports, localhost game-link bridge. `src/sidecar/`.
- **Self-test PASSES** on perfect/lan/goodwan/poorwan incl. a 10-minute simulated
  run (0 packets rejected). Real metrics in `docs/phase1/TEST_RESULTS.md`.
- **Game-side GML (written, not yet validated in-game):** `obj_mp_net`
  (Create/Step/Async-68/Destroy/HUD), `obj_mp_remote` (Create/Step/Draw).
- **Staged patch** `scripts/phase1_apply_mp.csx` (imports GML, makes net manager
  persistent, places a test instance) — NOT applied.
- **Backup:** Chapter 1 `data.win` copied to `backups/chapter1/` with SHA-256 manifest.
- Phase 1 docs: build/install, as-built network architecture, test results, report.
- **Not claimed:** no two-client end-to-end demo yet (gated on patch approval,
  Steam transport, second machine).

## [Earlier] — Phase 0: Research

### 2026-11-16 — Project inception & technical audit
- Initialized project structure, Git, and `.gitignore` (blocks copyrighted
  game content, saves, and tool binaries from the repo).
- **Environment audit (verified):**
  - DELTARUNE installed via Steam (AppID 1671210, build 24484059).
  - Game ships a launcher `data.win` + five chapter `data.win` files
    (chapters 1–5), all **bytecode version 17 (GameMaker Studio 2.3+)**.
  - Chapter 5 already ships GameMaker native extension DLLs.
  - UndertaleModTool (GUI, Underanalyzer), GameMaker LTS 2026, Python 3.14,
    Git 2.55, VS Code all available.
- **Reverse-engineering groundwork:**
  - Wrote a standalone Python `data.win` (FORM/IFF) parser (`tools/winparse.py`)
    that dumps GEN8 version, chunk table, and object/script/room names without
    requiring UndertaleModTool's CLI.
  - Inventoried key objects: `obj_mainchara`, `obj_heroparent`/`obj_hero*`,
    `obj_caterpillarchara`, `obj_heart` (SOUL), `obj_battlecontroller`,
    `obj_bulletparent`, `obj_monsterparent`.
  - Mapped save system: `scr_save`/`scr_load`/`scr_saveprocess`, line-based
    positional save files at `%LOCALAPPDATA%\DELTARUNE\filechN_slot`, global
    `dr.ini`, Steam autocloud.
- Authored README, ROADMAP, and the Phase-0 research document set.
