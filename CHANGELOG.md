# Changelog

All notable changes to DeltaCoop are documented here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased] — Phase 0: Research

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
