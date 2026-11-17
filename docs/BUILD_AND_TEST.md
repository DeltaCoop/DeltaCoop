# Building, installing and testing

## Requirements (development)
.NET 10 SDK, Python 3, UndertaleModTool's `UndertaleModLib.dll` + `Underanalyzer.dll` in `UndertaleModTool/`
(git-ignored), a flat-API `steam_api64.dll` next to the built sidecar (see `docs/phase1/STEAM_SETUP.md`),
and your own DELTARUNE (v1.05, Steam).

## Build
```
dotnet build -c Release src/sidecar/DeltaCoop.Sidecar.csproj
dotnet build -c Release tools/patcher/DeltaCoop.Patcher.csproj
python tools/build_package.py          # builds/package/DeltaCoop(.zip); fails if a game file is inside
```

## Install into the real game (reversible)
```
builds\package\DeltaCoop\DeltaCoop.ps1 install      # or Install.cmd
builds\package\DeltaCoop\DeltaCoop.ps1 status
builds\package\DeltaCoop\DeltaCoop.ps1 play         # helper + game; copies the save folder first
builds\package\DeltaCoop\DeltaCoop.ps1 uninstall    # restores the originals
```
Backups and `manifest.json` (file, backup path, original and patched SHA-256) are in
`%LOCALAPPDATA%\DeltaCoop\`. Steam's "Verify integrity of game files" also restores the originals.

## Tests

| Command | What it runs |
|---|---|
| `DeltaCoopSidecar selftest` | 9 deterministic session tests on a simulated network (no game, no Steam) |
| `python tools/coop_test.py core` | two real Chapter 1 processes + two sidecars (UDP loopback), scripted, 22 checks |
| `python tools/coop_test.py lobby` | full flow from the chapter-select lobby to an in-memory shared save, 10 checks |
| `python tools/coop_test.py smoke --chapter N` | chapter-agnostic checks (N = 2..5), 7 checks |
| `python tools/steam_check.py out.png` | real install + Steam backend: open lobby, create a Steam lobby, quit |

The game tests run patched **copies** in `builds/dev/` with their own save areas
(`%LOCALAPPDATA%\DELTARUNE_coopA/B`); they never read or write the real save folder. They open two game
windows for about a minute.

## Status matrix (what is proven how)

Legend: **U** unit-tested offline · **2L** tested with two real game instances on one PC (loopback) ·
**S1** tested with Steam on one machine · **2S** tested with two Steam-connected players · **C** compiled only · **—** not implemented

| Feature | Status |
|---|---|
| Handshake, stable ids, 4 players, full-lobby refusal | U |
| Reliable ordered channel (loss, duplication, reordering, fragmentation) | U |
| Lobby rules: unique character, empty slot, ready, start gating, Kris required | U, 2L |
| Disconnect detection, reservation kept, reconnect into the same character | U (not yet 2L) |
| Protocol-version mismatch logged once | U |
| Lobby in the chapter-select screen (create/join, chapter, save, characters, ready, start) | 2L; create via Steam: S1 |
| Chapter launch for everyone from the lobby | 2L |
| Host auto-loads the chosen save; guest receives it in memory; nothing written on the guest | 2L |
| Character ownership: own sprites on the real player object, puppets, hidden owned followers | 2L (Ch.1: Kris/Susie; Ch.2–5: Noelle) |
| Dark World scale of remote players | U (interpolator), 2L |
| Shared state both directions (gold, flags, items, party), plot cannot go backwards | 2L |
| Room follow both directions, Light→Dark World | 2L |
| Guests cannot write saves | 2L |
| Equipment permission (logic) | 2L; the menu hook itself: C |
| Mod API: custom events, claims | 2L; shared_track/filter in the example add-on: C |
| Steam lobby + P2P transport with **this** build between two machines | **not yet** (the previous build ran 15 min stable; the Steam transport code path is unchanged in principle but re-addressed per peer) |
| Friend invites / accepting an invite | C (invite call returned OK in an earlier two-machine session) |
| Shared cutscenes / dialogue | — |
| Shared battles | — |
| Local co-op on one PC | — |

## The remaining external test (needs a second PC + Steam account)
Both players: `Install.cmd`, then `Play.cmd`. Host: chapter select → Multiplayer → Create Lobby (the id is
copied to the clipboard) → send it. Guest: copy the id → Multiplayer → Join Lobby. Pick characters, guest
Ready, host START GAME. Collect `%LOCALAPPDATA%\DeltaCoop\logs\sidecar_*.log` from both machines.
What to watch: both arrive in the same room as their characters; walking is smooth; opening a chest /
changing rooms on one side shows on the other; unplugging one side for >5 s and back reconnects into the
same character.
