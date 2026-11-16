# Changelog

All notable changes to DeltaCoop are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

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
