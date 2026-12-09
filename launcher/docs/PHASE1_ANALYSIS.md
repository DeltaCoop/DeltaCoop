# DeltaCoop Launcher — Phase 1: repository analysis (2026-12-02)

Read-only analysis of `C:\projects\DeltaCoop` at commit `114349a`. The working tree also has uncommitted, paused 0.12 work in `src/game` and `tools`; nothing was changed. The launcher lives in the new folder `launcher/`.

## 1. How DeltaCoop is built and shipped today

| Piece | Where | What it is |
|---|---|---|
| Mod sources | `src/game/common`, `src/game/launcher`, `src/game/chapterN` | GML scripts (`gml_*.gml`), hook files (`*.hooks`) and `objects.txt`, applied by the patcher |
| Patcher | `tools/patcher` (C#, .NET 10, UndertaleModLib) | `DeltaCoopPatcher --in <data.win> --out <data.win> --mod <dir> --target launcher\|chapter1..5 [--savedir <name>] [--umt <dir>]`. It reads `--in`, writes `--out`, then reloads the output and checks every imported entry: exit 0 = PASS, 3 = verify failed, 1 = error. |
| Sidecar | `src/sidecar` (C#, .NET 10, Steamworks.NET, app 480) | `DeltaCoopSidecar run [--backend steam\|udp] [--game-port 27060] [--peer-port 27050] [--name n]`; also `selftest` and `steamprobe`. Exit 3 = Steam init failed, 4 = game port in use. Logs go to `<sidecar dir>\logs\sidecar_<backend>_<stamp>_<port>.log`. |
| Package | `tools/build_package.py` → `builds/package*/DeltaCoop{,.zip}` | Self-contained `sidecar/` (with `steam_api64.dll` and `steam_appid.txt`=480) and `patcher/` (with `umt/`), `mod/` (a copy of `src/game`), and `DeltaCoop.ps1` plus the `.cmd` wrappers. The build fails if any game-like file is inside. The last packaged build is **0.11.1** (`builds/package_dev_0.11.1/DeltaCoop-0.11.1.zip`). |
| Installer | `dist/DeltaCoop.ps1` (`install` / `uninstall` / `play` / `status`) | See §2. |

**Version information:** there is no single version file.
- The game-side version is `global.mp_version` in `src/game/common/gml_GlobalScript_scr_mp_core.gml` (`"0.12.0-dev"` at HEAD).
- The sidecar has its protocol version (v13) and no assembly version.
- The package zip carries the version only in its file name.

## 2. Current install model: in place, which conflicts with the new requirement

`DeltaCoop.ps1 install`:
- **patches the Steam installation in place**;
- makes backups of the originals in `%LOCALAPPDATA%\DeltaCoop\backups\<sha16>_<rel>`;
- writes `%LOCALAPPDATA%\DeltaCoop\manifest.json` (`rel`, `file`, `backup`, `originalSha256`, `patchedSha256` for each of the 6 `data.win`);
- always patches from the backup.

It does **not** pass `--savedir`, so the patched game uses the player's real save folder `%LOCALAPPDATA%\DELTARUNE`.

**This PC's Steam install is in that state.** All 6 `data.win` files match `patchedSha256` (installed 2026-11-21); this was verified in the copy-launch experiment.

What this means for the launcher:
- The launcher must never call `DeltaCoop.ps1 install` or `uninstall` (both write into the Steam folder).
- **Where the clean originals come from.** For each `data.win`, hash the Steam file:
  - if it matches the legacy manifest's `patchedSha256`, use the legacy backup, after checking it against `originalSha256`;
  - otherwise, use the Steam file itself.

  All other game files (the runner, `mus/`, audio, `lang/`) are never patched and are copied from Steam.
- The legacy files `%LOCALAPPDATA%\DeltaCoop\{manifest.json,backups,saves,logs}` are left alone: read-only for the launcher.
- `prefs.json` is shared with the game (see §4).
- Restoring the Steam folder itself is not the launcher's job, since the spec forbids writing there. The launcher only tells the user that the legacy uninstall or Steam's "Verify integrity of game files" restores it.

## 3. Save isolation: reuse `--savedir`

- GameMaker stores saves in `%LOCALAPPDATA%\<GEN8 name>`.
- The patcher's `--savedir <name>` sets that name (`Patch.cs:108`). The test rig already uses it (`DELTARUNE_coopA/B/C/U`).
- The copy-launch experiment confirmed on the real runner that a renamed copy writes only to its own folder.

Proposal: `--savedir DELTARUNE_DeltaCoop` gives saves in `%LOCALAPPDATA%\DELTARUNE_DeltaCoop\`.
- That folder is outside the managed game folder, so updates, repair and reinstall never touch it.
- The spec's example `%LOCALAPPDATA%\DeltaCoop\Saves` would need a GEN8 name containing a path separator (`DeltaCoop\Saves`). It is untested whether the runner accepts that. It can be checked in the experiment copy before deciding.
- A separate save folder means a fresh start. Offer an optional **"Import my DELTARUNE saves"**: copy `filech*`/`dr.ini` *from* the real folder (reading only) *into* the DeltaCoop folder, and never the other way.

## 4. Launch mechanism (`DeltaCoop.ps1 play`): reuse as is

1. Stop any running `DELTARUNE`/`DeltaCoopSidecar`. The launcher will stop only processes whose image is inside its own managed folders, never the player's own game.
2. Back up the save folder (keep the 10 newest).
3. Start `sidecar\DeltaCoopSidecar.exe run --backend steam --game-port 27060 --peer-port 27050`, hidden, with stdout and stderr in `%LOCALAPPDATA%\DeltaCoop\logs`. If it has exited after 1.5 s, it failed: exit 3 means Steam is not running.
4. Start `<game>\DELTARUNE.exe` with working directory `<game>` and env `DELTACOOP_PORT=27060`.
5. The player chooses **Multiplayer** in the chapter select. The game talks to the sidecar over loopback UDP.
6. The chapter switch restarts the runner (`-game data.win launcher …`) inside the same folder. When no `DELTARUNE.exe` is left, stop the sidecar.

Other facts:
- The game reads `DELTACOOP_PORT` (port), `DELTACOOP_DEBUG`, and `DELTACOOP_TEST`/`DELTACOOP_LTEST` (test rig only).
- The sidecar keeps personal settings in `%LOCALAPPDATA%\DeltaCoop\prefs.json`; the launcher keeps it.
- The Steam overlay does not reach the sidecar (`docs/phase1/STEAM_INVITES.md`). The launcher changes nothing here.

## 5. Reuse plan

| Need | Reuse | New in the launcher (Rust) |
|---|---|---|
| Patching | `DeltaCoopPatcher.exe` + `umt/` + `mod/` from the package, unchanged | Run it per target with `--savedir`, into a staging file, then move it into place |
| Save isolation | `--savedir` | Choose the name; import of saves |
| Networking / multiplayer | Sidecar, unchanged | Start, monitor and stop it, as `play` does |
| Steam detection | The same registry → `libraryfolders.vdf` → `steamapps\common\DELTARUNE` logic as `Find-Game` | Port it to Rust, plus `appmanifest_1671210.acf` for the build id |
| Update payload | The existing package zip (`sidecar/`, `patcher/`, `mod/`) | A manifest and its signature, download, verify, staging, swap, rollback |
| Package build | `tools/build_package.py` | A separate script that hashes a built zip and writes the release manifest; `build_package.py` itself stays unchanged |

## 6. Proposed managed layout

```
%LOCALAPPDATA%\DeltaCoop\
  manifest.json, backups\, saves\, logs\, prefs.json   ← legacy installer + sidecar: launcher reads only (prefs: sidecar)
  Launcher\
    state.json             installed mod version, channel, game source, settings
    packages\<version>\    unpacked mod packages (sidecar\, patcher\, mod\); current + previous kept for rollback
    originals\             the 6 clean data.win (hash-checked), the source for every re-patch
    staging\               downloads and patch output; emptied on start (interrupted work)
    logs\                  launcher logs
  Game\                    managed game copy (runner + chapters + mus), patched data.win
%LOCALAPPDATA%\DELTARUNE_DeltaCoop\   DeltaCoop saves (GameMaker save folder); never deleted without explicit confirmation
```

Disk use:
- The game copy is about 850 MB.
- `originals\` holds about 500 MB (the chapter `data.win` sizes are 13, 67, 126, 132 and 165 MB).
- Each mod package is about 150 MB unpacked: the self-contained .NET patcher plus the sidecar.

## 7. Updates: what the spec needs that does not exist yet

- **There are no GitHub Releases or tags in the repository.** Publishing releases is an outward action that stays with you. The launcher will read a manifest URL from settings. For testing it uses a local HTTPS-less mock server; the production check will require HTTPS.
- **Authenticity.** SHA-256 values in a manifest fetched from the same release only prove integrity. The manifest will be **signed with Ed25519**, and the launcher embeds only the public key. You generate the private key once and keep it offline. It is never in the repository or in any build.
- **Launcher self-update.** The launcher downloads the new exe and verifies its hash and signature. It then starts a copy of itself from `staging\` with `--apply-update`. That copy waits until the old process exits, renames the old exe to `.old`, moves the new one in and restarts it. If anything fails, it renames back.

## 8. Toolchain on this PC

- Rust 1.97.1 (MSVC), VS Build Tools 2026, Node 24.18 / npm 12, WebView2 158, .NET 10.0.400.
- No `gh` CLI.
- 5.5 GB of RAM free and 69 GB of disk free. Cargo builds will be limited to `-j 2` because of the earlier low-memory kills.

## 9. Risks and notes

- `.gitignore` ignores `*.png` and `*.log`, so launcher artwork in PNG would not be committed. Use SVG, or add an exception when you decide to commit.
- A Steam game update replaces `data.win`. The launcher then detects that the Steam hashes differ from `originals\` and offers to rebuild the copy, since the mod may not support the new version.
- **Visual design.** The launcher will follow DELTARUNE's style (black, white pixel text, thin borders, heart cursor) with original art only. It will use an OFL-licensed pixel font with Cyrillic, bundled locally. No sprites, logos or fonts from the game or its websites.
- **Licences to ship with the updates:** UndertaleModLib/Underanalyzer (GPL-3.0) and Steamworks.NET (MIT). `steam_api64.dll` is Valve's redistributable.
