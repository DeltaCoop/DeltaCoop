# DeltaCoop Launcher — development report (2026-12-02)

Launcher 0.1.0, built and tested on one Windows 11 PC. Everything below marked "tested" was run against the real Steam DELTARUNE (build 24484059) and the real DeltaCoop 0.11.1 package. Nothing was tested between two PCs. Nothing was committed.

## Phase summaries

### Phase 1: repository analysis
Written up in `PHASE1_ANALYSIS.md`. Key findings:
- The old installer patches the Steam folder **in place** and keeps the real save folder.
- The patcher already has `--savedir`.
- The sidecar and the play sequence can be reused unchanged.
- There is no single version file: the launcher reads `global.mp_version` from the package.

No project file was changed.

### Phase 2: foundation and visual design
**Built:** Tauri 2 + React + TypeScript app, with a custom title bar and the six sections HOME, INSTALLATION, MULTIPLAYER, NEWS, CREDITS and SETTINGS.

**Visual language:** taken from the CSS of deltarune.com and deltarune.cozy-inn.ru:
- black background, white pixel type, thick white frames;
- yellow selection, heart cursor, near-instant hover states;
- slow pixel dust and faint scanlines, switched off when reduced motion is requested.

**Original assets only:** the icon and the "two hearts" mark are drawn in code, and the font is Pixelify Sans (SIL OFL 1.1). No game or website artwork is used.

**Localization:** English and Russian, 128 keys each, in JSON files. The disclaimer is in the footer and in CREDITS.

**Tested:** all screens render in both languages, Cyrillic renders in the pixel font, and left/right switches sections.

### Phase 3: installation
**Built:** Steam detection, the manual folder picker, the verified copy, original-file selection (Steam files or the old installer's backups), patching with `--savedir DELTARUNE_DeltaCoop` plus a GEN8 read-back, staging and swap, and recovery after interruption.

### Phase 4: launching
**Built:**
- the save backup before each launch (10 kept);
- the hidden sidecar, with exit codes 3 and 4 turned into readable messages;
- the game started with `DELTACOOP_PORT`;
- a watcher that stops the sidecar once no DELTARUNE process from the copy has been seen for 5 seconds;
- refusal of duplicate launches;
- status polling.

### Phase 5: updates
**Built:**
- a signed manifest with stable and dev channels;
- HTTPS only (plain http only for 127.0.0.1 or localhost);
- size and SHA-256 checks, and resumable downloads;
- the version and `min_launcher` checks;
- re-patching in staging, with failed packages discarded;
- rollback, and self-update through a separate updater process;
- `dcl-release` (keygen, add, sign, verify).

### Phase 6: maintenance
**Built:**
- VERIFY and REPAIR;
- uninstall with three choices, deleting saves only after a second confirmation, with paths restricted in code;
- the log file, plus OPEN LOGS.

## Phase 7: test results

| # | Test | Result |
|---|---|---|
| 1 | Fresh installation | **Pass.** 479 files copied and verified, 6/6 patches PASS, in about 46 s. |
| 2 | Steam installation detection | **Pass.** Found through the registry and libraries, with build 24484059 and 849 MB shown. |
| 3 | Manual path selection | **Pass.** The real Windows folder dialog (filled in by a helper) set the folder. Picking a DeltaCoop-patched folder with no backup is **refused**. The first run missed a patched *chapter-select* file; this was fixed and re-tested. |
| 4 | Managed game copy | **Pass.** 485 files in `%LOCALAPPDATA%\DeltaCoop\Game`. All six GEN8 names are `DELTARUNE_DeltaCoop`, confirmed by an independent reader. |
| 5 | Steam files unchanged | **Pass.** Size, SHA-256 and mtime of all 485 files are equal before and after all tests. The real saves (35 files) and the old installer's folder (320 files) are unchanged too. |
| 6 | Separate save directory | **Pass.** The game wrote `dr.ini` into `%LOCALAPPDATA%\DELTARUNE_DeltaCoop` and nothing into `%LOCALAPPDATA%\DELTARUNE`. |
| 7 | DeltaCoop launches | **Pass.** PLAY started the sidecar (Steam backend) and the copy. In the chapter select, Multiplayer opened the lobby and the sidecar created a Steam lobby (friends-only, app 480). Closing the game stopped the sidecar within 5 s. Port in use gave a clear message. A duplicate launch was refused. |
| 8 | Update from an older version | **Pass.** 0.11.1 → 0.11.2-test from a local signed manifest: downloaded, checked, unpacked, re-patched. The new version string is inside the copy and the previous version is kept. |
| 9 | Failed update recovery | **Pass.** A package with a GML error failed at chapter 1 and the copy stayed at 0.11.2-test with 485/485 files intact. A tampered download (one flipped byte) was refused and deleted. A manifest edited after signing was refused. The broken package stayed selectable and a stale update offer stayed on screen; both were fixed and rebuilt. Only the stale-offer part was re-run. |
| 10 | Repair | **Pass.** A deleted music file and a corrupted Chapter 1 `data.win` were found and restored (485/485). The DeltaCoop save was untouched. |
| 11 | Uninstall with save preservation | **Pass.** The game copy, originals, packages and downloads were removed, and the DeltaCoop save was kept, identical by hash. Deleting saves needs a second click: the first click only shows a red confirmation. After confirming, only `DELTARUNE_DeltaCoop` and the launcher's save backups were removed. Two gaps were fixed: the uninstall panel hid when nothing was installed, and settings were not reset. |
| 12 | Stable/Development switching | **Pass.** Switching to DEVELOPMENT offered the dev package. Switching back to STABLE and GO BACK TO 0.11.1 rolled back correctly. |
| 13 | Launcher self-update | **Pass.** 0.1.0 updated itself to 0.1.1: the exe hash equals the 0.1.1 build, 0.1.1 started, and `.old` was removed. |
| – | Interrupted install | **Pass.** The launcher was killed during the originals stage (twice) and during the copy stage. On the next start the leftover staging was removed, and the existing copy verified 485/485. |
| – | Unit tests | 8/8: path guards, game-file filter, version order, signature verification, URL policy, marker search. |

The update tests used a **test key** (generated in a temporary folder, never in the repository) and a loopback HTTP server. The test packages differ from 0.11.1 only in the version string, and are in `test_runs/updsrv/`; they are not for publishing.

## Not tested / known gaps

- **Not tested:**
  - **Two-PC multiplayer** through the launcher. The networking is the unchanged sidecar.
  - **Steam not running** (sidecar exit 3). I did not close your Steam.
  - **The old installer's backups as the source.** Your Steam files were vanilla during the tests (you apparently restored them since this morning), so this path is implemented but not exercised on real files.
  - **Resuming an interrupted download.** It is implemented with HTTP Range but was not exercised.
  - **Real GitHub Releases.** None exist. Publishing is your step; see `UPDATES.md`.
  - **The game-build advisory** (`game_build`). It is shown in the manifest only and not enforced.
- **Known gaps:**
  - **Error messages from the backend are English** even in the Russian UI. The labels are translated, but errors are not yet.
  - **Repair re-patches all six `data.win`** even when only one is damaged (about 40 s).
  - **The exe is not code-signed**, so Windows SmartScreen will warn on first start.
  - **Disk use is about 1.5 GB:** the copy is 850 MB, the clean originals 500 MB, and each package about 150 MB unpacked.
  - **Old saves are not imported.** DeltaCoop saves start empty; an optional "import my DELTARUNE saves" (copying from the real folder, read-only) is not built.

## State left on this PC

- **Managed install:** DeltaCoop 0.11.1 is installed by the launcher in `%LOCALAPPDATA%\DeltaCoop\Game` (with `Launcher\`). Uninstall removes it.
- **DeltaCoop saves:** `%LOCALAPPDATA%\DELTARUNE_DeltaCoop` does not exist; it was deleted in test 11.
- **Test files:** `launcher/test_runs/` holds the test exe (built with the *test* key), screenshots, manifests and test packages. It is git-ignored. One screenshot (`run1/08_mp_menu.png`) shows your Steam display name.
