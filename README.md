# DeltaCoop

Online co-op for **DELTARUNE** (Chapters 1–5): up to four players, each on their own PC with their own
copy of the game, connected through Steam. Players pick Kris, Susie, Ralsei or Noelle in a lobby inside
the game's own chapter-select screen and then share one world: story flags, inventory, equipment, party,
room transitions. The host is authoritative; your own movement stays local and responsive.

This repository contains **no game files**. The installer patches your own copy and keeps a verified
backup outside the Steam folder.

## Status in one paragraph

Working and tested on two real game instances: the pre-game lobby (chapter, save, unique character
slots, ready, start), launching the chapter for everyone, the host's save transferred to guests in
memory, real character ownership with the game's own sprites, host-authoritative shared state,
room following, save protection for guests, a public mod API. **Not done yet:** shared cutscenes and
shared battles (each plays only for the player who triggered it; the results still sync), local co-op
on one PC, and a two-machine Steam run of the current build. Exact test coverage:
[`docs/BUILD_AND_TEST.md`](docs/BUILD_AND_TEST.md).

## For players

Get `builds/package/DeltaCoop.zip` (built by `python tools/build_package.py`), unzip, run `Install.cmd`,
then `Play.cmd`. Guide (Russian): [`dist/README_RU.md`](dist/README_RU.md).

## Layout

| Path | What |
|---|---|
| `src/sidecar/` | C# helper process: Steam/UDP transports, session, reliable channel, lobby authority, game link |
| `src/game/common/` | GML applied to every chapter: core/link, character ownership, shared world, UI, mod API, test driver |
| `src/game/launcher/` | GML applied to the chapter-select program: the lobby |
| `tools/patcher/` | builds a modded `data.win` from the sources above (scripts + hooks); decompile/inspect helpers |
| `tools/coop_test.py` | two-instance integration tests; `tools/build_package.py` package builder |
| `dist/` | installer (`DeltaCoop.ps1`), wrappers, player guide |
| `examples/coop_wave/` | example add-on using the mod API |
| `docs/` | architecture, protocol, comparison of all implementations, mod API, build & test |
| `research/`, `docs/phase1/` | earlier research and Phase 1 history (kept for reference) |

## Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — layers, character ownership, host authority, limitations
- [`docs/RESEARCH_COMPARISON.md`](docs/RESEARCH_COMPARISON.md) — original game vs. local mod vs. network mod vs. DeltaCoop
- [`docs/PROTOCOL.md`](docs/PROTOCOL.md) — peer, local and game-message protocols
- [`docs/MODDING_API.md`](docs/MODDING_API.md) — the public multiplayer API for other mods
- [`docs/BUILD_AND_TEST.md`](docs/BUILD_AND_TEST.md) — build, install, tests, status matrix
- [`docs/phase1/SAVES_AND_PARTY.md`](docs/phase1/SAVES_AND_PARTY.md), [`docs/phase1/STEAM_INVITES.md`](docs/phase1/STEAM_INVITES.md)

## Legal

DELTARUNE belongs to Toby Fox. This project is an unofficial fan mod and distributes none of the game's
data. The package bundles `UndertaleModLib` (GPL-3.0) and `Underanalyzer` (MPL-2.0); see
`docs/RESEARCH_COMPARISON.md` §4 for the licensing note. Steam lobbies currently use the public test
AppID 480.
