# Building, installing and testing

## Requirements (development)
.NET 10 SDK, Python 3, UndertaleModTool's `UndertaleModLib.dll` + `Underanalyzer.dll` in `UndertaleModTool/`
(git-ignored), a flat-API `steam_api64.dll` next to the built sidecar (see `docs/phase1/STEAM_SETUP.md`),
and your own DELTARUNE (v1.05, Steam).

## Build
```
dotnet build -c Release src/sidecar/DeltaCoop.Sidecar.csproj
dotnet build -c Release tools/patcher/DeltaCoop.Patcher.csproj
python tools/build_package.py                 # test build: builds/package_dev/DeltaCoop(.zip)
python tools/build_package.py --out <dir>     # test build elsewhere
python tools/build_package.py --release       # the release folder builds/package (only on purpose)
# every build fails if a game file is inside
```

## Install into the real game (reversible)
```
builds\package\DeltaCoop\DeltaCoop.ps1 install      # or Install.cmd
builds\package\DeltaCoop\DeltaCoop.ps1 status
builds\package\DeltaCoop\DeltaCoop.ps1 play         # helper + game; copies the save folder first
builds\package\DeltaCoop\DeltaCoop.ps1 uninstall    # restores the originals
```
Backups and `manifest.json` (file, backup path, original and patched SHA-256) are in
`%LOCALAPPDATA%\DeltaCoop\`. Installing over an older DeltaCoop patches again from those backups.
Steam's "Verify integrity of game files" also restores the originals.

## Tests

| Command | What it runs |
|---|---|
| `DeltaCoopSidecar selftest` | 9 deterministic session tests on a simulated network (no game, no Steam) |
| `python tools/coop_test.py <scenario>` | real DELTARUNE processes + real sidecars (UDP loopback), scripted; 1–3 players |
| `python tools/coop_test.py smoke --chapter N` | chapter-agnostic checks (N = 2..5) |
| `python tools/steam_check.py out.png` | real install + Steam backend: open lobby, create a Steam lobby, quit |

Scenarios (details and the exact checks: `tools/coop_scenarios.py`, `tools/coop_test.py`; design:
`docs/COOP_GAMEPLAY.md` §5): `solo`, `collision`, `exits`, `exits2`, `dialog`, `dialog2`, `vote`, `battle`,
`buster`, `items`, `ready`, `core`, `lobby`, `smoke`, `visual` (screenshots only).

The game tests run patched **copies** in `builds/dev/` with their own save areas
(`%LOCALAPPDATA%\DELTARUNE_coopA/B/C`); they never read or write the real save folder. They open up to three
game windows for one to three minutes. Each instance keeps personal settings in `builds/dev/prefs_X.json`;
`blackout:1` in a script simulates a network outage (the test sidecar drops all packets while
`blackout.flag` exists in that instance's dev save area). `shot:NAME` makes the game save its own frame
(`screen_save`) as `shot_NAME.png` in its dev save area — the desktop is never captured. Every run also
fails if a GameMaker error window is open.

## Results of the v0.7.1 regression (2026-11-18, one PC, loopback UDP, one scenario at a time)

Run with `tools/run_one.py` (memory guard). Every scenario passed after the fixes noted; failures are listed.

| Scenario | Result |
|---|---|
| `DeltaCoopSidecar selftest` (built and packaged) | 9/9 |
| `solo` | 9/9 |
| `dialog` | failed 4/10, then 9/10 → two bugs fixed (a watching Kris lost Z/arrows; choice lost when the close arrived with it) → 10/10 (run twice) |
| `dialog2` | 8/8 (also after the fixes) |
| `repeat_text` | 6/6 (also after the fixes) |
| `vote` | failed 2/5 (same bug: arrows removed while watching) → 5/5 (run twice) |
| `exits` / `exits2` | 11/11 / 6/6 |
| `ready` | 6/6 |
| `battle` / `buster` / `items` | 15/15 / 4/4 / 8/8 |
| `collision` | 7/7 |
| `core` | 21/23 → checks updated to the presence rules (Susie not in the save's party → the guest watches) → 24/24 |
| `lobby` | 10/11 → same check update → 11/11 |
| `legend` | 5/5 |
| `story_susie` | 16/16 (run twice) |
| `story_lancer` | 7/7 |
| `story_lancer_lag` | aborted once by the memory guard (another program took ~2.8 GB) → 7/7 |
| `story_disconnect` | 6/6 (run twice) |
| `follow_marker` / `presence` / `control_lancer_solo` | 4/4 / 6/6 / 3/3 |
| `smoke` Ch.2–5 | 5/8 (Noelle's player now watches until she is in the party; scenario updated to party 1,2,4) → 8/8 each |

None of the final runs showed a GameMaker error window. **Not tested between two computers over Steam.**

## Results of the earlier v0.7 run (2026-11-18, one PC, loopback UDP)

| Scenario | Players | Result |
|---|---|---|
| `DeltaCoopSidecar selftest` | — | 9/9 |
| `solo` | 1 | 9/9 |
| `collision` | 2 | 7/7 |
| `exits` | 3 | 11/11 |
| `exits2` | 3 | 6/6 |
| `dialog` | 3 | 10/10 |
| `dialog2` | 3 | 8/8 |
| `vote` | 3 | 5/5 |
| `battle` | 3 | 15/15 |
| `buster` | 2 | 4/4 |
| `items` | 3 | 8/8 |
| `ready` | 3 | 6/6 |
| `core` (v0.6) | 2 | 23/23 |
| `lobby` (v0.6, from chapter select) | 2 | 11/11 |
| `smoke` Ch.2 / 3 / 4 / 5 | 2 | 8/8 each |

Every row includes "all games still running" and "no GameMaker error window". The full set ran in one
pass; after the last fixes (battle sender validation, exit Z handling, dialogue safety valve, protocol v6)
`solo`, `exits`, `dialog`, `dialog2`, `battle` and `buster` were run again and passed.

## Status matrix (what is proven how)

Legend: **U** unit-tested offline · **3L / 2L / 1L** tested with three / two / one real game instance(s) on one
PC (loopback) · **S1** tested with Steam on one machine · **2S** tested with two Steam-connected players ·
**C** compiled only · **—** not implemented

| Feature | Status |
|---|---|
| Handshake, stable ids, 4 players, full-lobby refusal, reliable channel | U |
| Lobby in the chapter-select screen incl. host options | 2L; create via Steam: S1 (v0.6) |
| Host auto-loads the chosen save; guest gets it in memory; guests never write saves | 2L |
| Character ownership, sprites; collision box shared with Kris, sprite feet aligned to it | 2L |
| Shared state (flags, plot, gold, party, items) both ways; plot never goes back | 2L |
| Single player (no session / host alone) behaves like the original game | 1L |
| Cooperative exits: propose, gather, confirm, withdraw by walking away, everyone leaves together | 3L |
| Exits: disconnected player does not block; consecutive exits; returning player brought along | 3L |
| AFK detection and display | 3L |
| Story (non-door) room changes followed by everyone | 2L |
| Shared dialogue: mirrored text, Kris-only advance, Kris's choice everywhere | 3L |
| Dialogue with disconnects (Kris away → host; mirror source away → mirror closes) | 3L |
| Party votes: majority; tie after a disconnect → Kris | 3L |
| Shared battle (Ch.1): one battle for all, per-player commands, others blocked | 3L |
| Per-player attack bars, identical points/damage/enemy HP/HP/TP in all games | 3L |
| Colored souls, others' souls visible (screenshot) | 3L |
| Rude Buster timed only by Susie's player | 2L |
| Disconnect in battle → DEFEND; reconnect → catch-up without HP/TP loss | 3L |
| Ready check before a scripted battle | 3L |
| Shared inventory: simultaneous pick-ups, simultaneous take of one weapon | 3L |
| EQUIP menu limited to your own character | 3L |
| Personal settings (stored by the sidecar outside the save folder, loaded at start, F2 page) | 1L (stored), 3L (loaded: AFK threshold from the file) |
| Chapters 2–5: everything above compiles; 2-player smoke (ownership, world, rooms) | 2L |
| Chapters 2–5 cooperative battles / special SOULs | C |
| Steam lobby + P2P between two machines with **this** build | **not yet** (v0.6: 15 min stable) |
| Shared cutscene *movement* | — |
| Local co-op on one PC | — |

## The remaining external test: three players on three PCs (Steam)
Everyone: unzip the **same** `DeltaCoop.zip`, `Install.cmd`, then `Play.cmd`.
1. Host: chapter select → Multiplayer → Create Lobby (the id is copied) → send it to both friends.
2. Friends: copy the id → Multiplayer → Join Lobby. Picks: host Kris, friend 1 Susie, friend 2 Ralsei.
3. Host: Chapter 1, a save in the Dark World (after the party has formed), options as you like → START.
4. Try, in this order: walk to a door separately (panel, Z/X, walk away, AFK after 60 s idle); a sign checked by
   Susie (text on all screens, only Kris advances); a fight with an enemy (each picks their own command, own
   bar, own soul); Susie's Rude Buster; C → EQUIP on each PC (only your own character); one friend unplugs
   for ~10 s in a battle and comes back.
5. Collect `%LOCALAPPDATA%\DeltaCoop\logs\sidecar_*.log` from all three machines.
