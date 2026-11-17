# DeltaCoop Roadmap

Status legend: **done** = implemented and tested with real game instances (how: `docs/BUILD_AND_TEST.md`);
**partial** = implemented, some part untested or limited; **open** = not implemented.

## Done
- **Research** — decompiled launcher and chapters, reference mods compared (`docs/RESEARCH_COMPARISON.md`),
  cooperative-play audit (`docs/COOP_GAMEPLAY.md` §1).
- **Networking** — sidecar with Steam P2P / UDP, 4-player star, reliable ordered channel, reconnect into the
  same character, protocol versioning (v0.6).
- **Lobby** in the original chapter select — chapter, save, unique characters, ready, start, host options (v0.6/0.7).
- **Character ownership** — your own player object wears your character; collision box shared with Kris and the
  sprite aligned to it (v0.6/0.7).
- **Shared world** — host-authoritative campaign state, in-memory save transfer, guest save protection (v0.6).
- **Cooperative exits** with gathering, confirmation, AFK marker; story transitions followed (v0.7).
- **Shared dialogue** — Kris decides, mirrored text, synced choices, optional party votes (v0.7).
- **Shared battles (Chapter 1)** — per-player commands, attack bars, Rude Buster timing, colored souls, synced
  randomness and TP, DEFEND for absent players, catch-up after reconnect (v0.7).
- **Inventory and equipment** — compare-and-swap item changes, per-player equipment in the original menu (v0.7).
- **Presence** — status, HUD, markers, personal visual settings (v0.7).
- **Installer and package** with backups, manifest, uninstall; mod API v2 with an example.

## Partial
- **Two real machines over Steam** — v0.6 ran ~15 min stable between two PCs; **v0.7 not yet run between machines**.
- **Chapters 2–5** — every hook compiles and the 2-player smoke test passes; battles, special SOUL modes
  (yellow/shooting), Noelle's spells and those chapters' bosses not played cooperatively.
- **Ready checks** — before battles started through `obj_encounterbasic`; no per-scene table of "major story scenes".
- **Cutscenes** — text and choices shared; NPC/actor movement only in the game that runs the scene.

## Open (next, in order)
1. Two-machine Steam run of v0.7 (3 players if possible) — needs other people's PCs.
2. Chapter 2 battles cooperatively (yellow SOUL, Noelle's spells, X-Slash / Susie's actions), then 3–5.
3. Aimed bullets aiming at the nearest soul instead of only the local one.
4. Cutscene actor mirroring (or a "watch the scene" camera for players whose game does not run it).
5. Local co-op driver (several input devices on one PC), using the same ownership table.
6. Host migration.
7. A first-class "synced object" helper in the mod API.

## Non-goals (v1)
- Compatibility with other single-player DELTARUNE mods.
- Competitive/PvP modes.
- Mobile/console targets.
