# DeltaCoop Roadmap

Status legend: **done** = implemented and tested with real game instances on one PC (how:
`docs/BUILD_AND_TEST.md`, `docs/TEST_INFRASTRUCTURE.md`); **partial** = implemented, some part untested or
limited; **open** = not implemented. Nothing below is verified between two real machines unless it says so.

## Done
- **Research** — decompiled launcher and chapters, reference mods compared (`docs/RESEARCH_COMPARISON.md`),
  cooperative-play audit (`docs/COOP_GAMEPLAY.md` §1).
- **Networking** — sidecar with Steam P2P / UDP, 4-player star, reliable ordered channel, reconnect into the
  same character, protocol versioning (v0.6).
- **Lobby** in the original chapter select — chapter, save, unique characters, ready, start, host options (v0.6/0.7).
- **Character ownership** — your own player object wears your character; collision box shared with Kris and the
  sprite aligned to it (v0.6/0.7). **Followers follow Kris** in every game; the game's stand-ins of a played
  character are hidden, the game's own scene hiding kept (0.9).
- **Shared world** — host-authoritative campaign state, in-memory save transfer, guest save protection (v0.6).
- **Cooperative exits** with gathering, AFK marker; automatic GO; story transitions followed (v0.7/0.8).
- **Shared dialogue** — Kris leads (the host when Kris's game does not respond), mirrored text, synced choices,
  party votes, hold-C skip, diverged scene copies do not wait (0.7–0.9).
- **Liveness** — game heartbeats; no co-op wait waits for a frozen game (0.9).
- **Shared battles (Chapter 1)** — per-player commands, attack bars, Rude Buster timing, colored souls (now
  interpolated), synced randomness and TP, damage confirmed by the heart owner and applied by the host, host
  bullet snapshots, DEFEND for absent/frozen players, catch-up after reconnect (v0.7, 0.9).
- **Inventory and equipment** — compare-and-swap item changes, per-player equipment (own armour for Susie) (v0.7, 0.9).
- **Save points** — host-only saving, guests request, shared save popup (0.8, 0.9).
- **Puzzles (Chapter 1)** — shared box pushes, buttons, switches, tiles; host state reconciliation (0.9).
- **Chapter 2 floor puzzles see every player's feet** — blue button, keyboard tiles, mouse/alley switches (0.9).
- **Presence** — status, HUD (not over the game's interface), markers, personal visual settings (v0.7, 0.9).
- **Installer and package** with backups, manifest, uninstall; mod API (now 3) + SDK with synced objects.
- **Test infrastructure** — unit tests for every layer (C#, GML in the real runtime, Python), multi-instance
  scenario runner with simulated latency/loss and real freezes, safe test ports (0.8, 0.9).

## Partial
- **Two real machines over Steam** — v0.6 ~15 min stable; 0.8.0 dev package played 2026-11-18 and 2026-11-20
  (bugs found there are fixed and verified locally); **0.9 not yet run between machines**.
- **Chapters 2–5** — every hook compiles, smoke and `deep` scenarios pass (shared battle with own commands,
  bars, souls); special SOUL modes, Noelle's spells and those chapters' bosses are not shared yet. Chapter 2's floor
  puzzles count every player's feet (each game evaluates them; not host-reconciled); chapters 3–5 puzzles open.
- **Ready checks** — before battles started through `obj_encounterbasic`; no per-scene table of "major story scenes".
- **Cutscenes** — text, choices and their start shared; NPC/actor movement only in each game's own copy.
- **Scene copies** — each game runs its own copy; state updates are held during a copy (to avoid doing things
  twice), which can make a copy take another branch (playtest 2026-11-20, event 10). The lead no longer waits
  for such a copy, and the log names the held values (0.9); the branch difference itself is open.

## Open (next, in order)
1. Two-machine Steam run of 0.9 (3 players if possible) — needs other people's PCs.
2. Chapter 2+ puzzles: host reconciliation for chapter 2's puzzle objects (the feet are shared since 0.9),
   then chapters 3–5's puzzles (each needs its objects looked up and a scenario).
3. Chapter 2 battles cooperatively (yellow SOUL, Noelle's spells, X-Slash / Susie's actions), then 3–5.
4. Aimed bullets: the host's aim is shared now; aiming at the nearest soul instead of the host's.
5. Scene-copy branches: read the held values in the next two-PC logs (named since 0.9), then a rule for them.
6. Cutscene actor mirroring (or a "watch the scene" camera for players whose game does not run it).
7. Local co-op driver (several input devices on one PC), using the same ownership table.
8. Host migration.

## Non-goals (v1)
- Compatibility with other single-player DELTARUNE mods.
- Competitive/PvP modes.
- Mobile/console targets.
