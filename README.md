# DeltaCoop

**Online co-op for DELTARUNE.** Up to four players, each on their own PC with their own copy of the game,
play through the story together: Kris, Susie, Ralsei and Noelle are chosen in a lobby inside the game's
chapter select, and the world, story, battles and inventory stay in sync over Steam.

> [!WARNING]
> **DeltaCoop is experimental and under active development.** Expect bugs, unfinished features,
> desyncs, soft-locks and crashes, and expect things to change between versions. **Back up your saves**
> before playing (the launcher keeps DeltaCoop's saves separate from your normal DELTARUNE saves, but
> please keep your own backup anyway). Bug reports and help are very welcome.

<p align="center">
  <a href="https://github.com/DeltaCoop/DeltaCoop/releases/latest/download/DeltaCoopLauncher.exe"><b>⬇ Download the DeltaCoop Launcher (Windows)</b></a>
</p>

**Players: use the launcher.** It finds DELTARUNE, downloads the current DeltaCoop version, installs it
into a separate copy of the game, checks every file, and starts the game. You do not need to download any
ZIP file from the Releases page; the `-package.zip` files there are what the launcher downloads by itself,
and *Source code (zip)* is the source code, not the mod.

<p align="center"><img src="docs/images/launcher-install.png" alt="The DeltaCoop Launcher's INSTALL screen" width="760"></p>

## What DeltaCoop is

- **One shared world.** The host's game is the authority: story flags, inventory, equipment, party and room
  changes are shared. Your own movement stays local and responsive.
- **Your own character.** Pick Kris, Susie, Ralsei or Noelle in the lobby. In battle you command and time
  your own character, and you dodge with your own coloured SOUL.
- **Cooperative exits and dialogue.** The party gathers at a door and confirms together; Kris's player
  advances the text, everyone sees it, and story choices can be put to a party vote.
- **Your files stay yours.** DeltaCoop plays from its own copy of the game and its own save folder.
  Your Steam installation and your normal DELTARUNE saves are never changed. This repository contains
  no game files.

## Status and known limitations

The latest release is the newest version that has been played between real PCs. Each two-PC session
still finds bugs, so it is far from finished:

- **Tested most:** chapter 1 (lobby, shared world, exits, dialogue, battles, puzzles, shops).
- **Partly working:** chapters 2-5 load and their shared systems run, but their bosses and many special
  scenes are untested; cutscene characters move in each game separately.
- **Known problems:** battles can still go out of step between players (one game waits while the other
  continues), and a game can stop responding; long sessions have ended in crashes.
- **Not done yet:** host migration, local co-op on one PC, most chapter 2-5 boss fights.
- **Steam:** lobbies currently use Valve's public test app (AppID 480, "Spacewar"), so Steam shows you as
  playing *Spacewar* while DeltaCoop runs. A LAN / direct-IP mode exists for playing without Steam lobbies.
- **Everyone in one game needs the same DeltaCoop version.**

Details: [`ROADMAP.md`](ROADMAP.md) (done / partial / open), [`docs/COOP_GAMEPLAY.md`](docs/COOP_GAMEPLAY.md),
and the playtest reports in [`docs/`](docs/).

## Installing (with the launcher)

Requirements: Windows 10 or 11 (64-bit), DELTARUNE from Steam, about 2 GB of free disk space.

1. **Download** [`DeltaCoopLauncher.exe`](https://github.com/DeltaCoop/DeltaCoop/releases/latest/download/DeltaCoopLauncher.exe)
   and run it. No installation is needed; keep it anywhere you like.
   - Windows may show **"Windows protected your PC"**, because the launcher is new and not code-signed.
     Click **More info → Run anyway**. The launcher's source is in [`launcher/`](launcher/).
2. Open **INSTALL** and follow its three steps:
   1. **Your DELTARUNE:** the Steam copy is found automatically. If it is not, choose the game folder.
   2. **DeltaCoop version:** the latest stable version is already selected. Older versions and betas are
      in the collapsed lists below it.
   3. **Install:** the launcher downloads the package, checks its signature and SHA-256, copies the game
      into its own folder and applies DeltaCoop. This takes a few minutes.
3. Press **PLAY** on HOME.

The launcher checks for new DeltaCoop versions (and for new launcher versions) when it starts. Updates
are signed: the launcher refuses anything whose signature or checksum does not match. More: [`docs/INSTALL.md`](docs/INSTALL.md).

## Playing with friends

Every player installs DeltaCoop with the launcher (same version), then:

1. Press **PLAY**, and in DELTARUNE's chapter list choose **Multiplayer** (at the bottom).
2. **Host:** *Create Lobby*. The lobby ID is copied to the clipboard: send it to your friends, or use
   *Invite a friend* through Steam.
3. **Guests:** copy the ID and choose *Join Lobby (ID from clipboard)*.
4. The host picks the chapter, the save and the options; everyone picks a character (one each; someone
   must play Kris); guests set *Ready*, and the host presses **START GAME**.

The host saves the shared progress; guests' own saves are never written. **F2** opens the session panel
and your personal settings, **F3** the debug overlay (useful in bug reports).

## Reporting bugs

Please [open an issue](https://github.com/DeltaCoop/DeltaCoop/issues/new/choose) with:

- your **DeltaCoop and launcher versions** (CONFIG shows the launcher version; the F3 overlay shows DeltaCoop's),
- what you did, what you expected, and what happened (screenshots help a lot),
- the **logs**: CONFIG → *Open logs* (`%LOCALAPPDATA%\DeltaCoop\Launcher\logs`). The sidecar log
  contains the game's own DeltaCoop log too.

Please don't attach game files or save files that contain anything you don't want to be public.

## Contributing

Help of every kind is welcome: **code** (GML, C#, Rust, Python), **testing** sessions between PCs,
**bug reports**, and **documentation** (including translations). Start with
[`CONTRIBUTING.md`](CONTRIBUTING.md). Security problems: [`SECURITY.md`](SECURITY.md).

> **Never commit or upload DELTARUNE's files** (data.win, music, sprites, decompiled code dumps, saves) or
> any other copyrighted game assets. DeltaCoop patches each player's own copy on their own PC.

## For developers

### Layout

| Path | What |
|---|---|
| `src/sidecar/` | C# helper process: Steam/UDP transports, session, reliable channel, lobby authority, game link |
| `src/game/common/` | GML applied to every chapter: core/link, character ownership, shared world, UI, mod API, test driver |
| `src/game/launcher/` | GML applied to the chapter-select program: the lobby |
| `tools/patcher/` | builds a modded `data.win` from the sources above (scripts + hooks); decompile/inspect helpers |
| `tools/coop_test.py`, `tools/coop_scenarios*.py` | integration tests with up to three real game instances |
| `tools/build_package.py` | builds the mod package (the zip the launcher installs) |
| `launcher/` | the DeltaCoop Launcher: `core/` (Rust backend, no UI) and `app/` (GPUI interface) |
| `release/` | the signed update manifest the launcher reads, and release notes |
| `dist/` | the manual installer (`DeltaCoop.ps1`), wrappers, player guide (Russian) |
| `examples/` | example add-ons using the mod API |
| `tests/` | unit tests: C# (sidecar), GML (run inside the real game), Python (tools) |
| `docs/` | architecture, protocol, mod API, build and test, playtest reports |
| `research/`, `docs/phase1/` | earlier research and Phase 1 history (kept for reference) |

### Building

- **Mod package:** .NET 10 SDK and Python 3. Put `UndertaleModLib.dll` and `Underanalyzer.dll` from
  [UndertaleModTool 0.9.2.0](https://github.com/UnderminersTeam/UndertaleModTool/releases/tag/0.9.2.0) into
  `UndertaleModTool/`, and Valve's `steam_api64.dll` redistributable into `src/sidecar/bin/Release/net10.0/`
  (see [`.github/actions/mod-deps`](.github/actions/mod-deps/action.yml) for the exact files and hashes), then
  `python tools/build_package.py --out builds/package_dev`.
- **Launcher:** Rust (stable). `cd launcher/core && cargo test`, then `cd launcher/app && cargo build --release`.
  Details: [`launcher/README.md`](launcher/README.md).

### Testing

- Headless (no game): `python tools/gml_lint.py --with-tests`, `python -m unittest discover -s tests/python`,
  the C# tests in `tests/sidecar`, `cargo test` in `launcher/core`. CI runs these on every pull request.
- With the game: `python tools/run_tests.py --suite unit|fixes|full` runs real game instances on one PC
  (needs your own DELTARUNE). See [`docs/BUILD_AND_TEST.md`](docs/BUILD_AND_TEST.md) and
  [`docs/TEST_INFRASTRUCTURE.md`](docs/TEST_INFRASTRUCTURE.md).

### Releasing

Tags `mod-v<version>` and `launcher-v<version>` build draft releases with GitHub Actions; the update
manifest is signed offline. Step by step: [`docs/RELEASING.md`](docs/RELEASING.md).

### Documentation

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md): layers, character ownership, host authority, limitations
- [`docs/COOP_GAMEPLAY.md`](docs/COOP_GAMEPLAY.md): the cooperative systems: audit of the original code, design, tests, limitations
- [`docs/AUTHORITY_MODEL.md`](docs/AUTHORITY_MODEL.md): who decides what
- [`docs/PROTOCOL.md`](docs/PROTOCOL.md): peer, local and game-message protocols
- [`docs/MODDING_API.md`](docs/MODDING_API.md), [`docs/SDK_DESIGN.md`](docs/SDK_DESIGN.md): the public multiplayer API for other mods
- [`docs/BUILD_AND_TEST.md`](docs/BUILD_AND_TEST.md): build, install, tests, status matrix
- [`docs/RESEARCH_COMPARISON.md`](docs/RESEARCH_COMPARISON.md): original game vs. other mods vs. DeltaCoop
- [`CHANGELOG.md`](CHANGELOG.md), [`ROADMAP.md`](ROADMAP.md)

### Manual installation (testers)

The mod package can also be installed without the launcher, directly into the Steam copy (originals are
backed up to `%LOCALAPPDATA%\DeltaCoop\backups`): unzip `DeltaCoop-<version>-package.zip`, run
`Install.cmd`, then `Play.cmd`; `Uninstall.cmd` restores the originals. Guide (Russian):
[`dist/README_RU.md`](dist/README_RU.md). Players should use the launcher instead.

## Legal

DELTARUNE belongs to Toby Fox. DeltaCoop is an unofficial fan project, not affiliated with or endorsed by
Toby Fox or 8-4, and it distributes none of the game's data. The mod package bundles `UndertaleModLib`
(GPL-3.0) and `Underanalyzer` (MPL-2.0); see `docs/RESEARCH_COMPARISON.md` §4. The launcher's typeface is
based on 8-bit Operator+ by Grand Chaos Productions (see [`launcher/LICENSES.md`](launcher/LICENSES.md)).
Steam lobbies use the public test AppID 480.
