# DeltaCoop Launcher 0.2: GPUI redesign (2026-12-03)

The launcher UI was rebuilt as a native GPUI application (gpui 0.2.2 from crates.io, Zed Industries, pinned with `=0.2.2`). The launcher's functions were kept unchanged. The Tauri launcher 0.1 (`src/`, `src-tauri/`) was **not modified** and still builds; it is the rollback point. Nothing was committed or published.

**Build:** `launcher\out\DeltaCoopLauncher-0.2.0.exe`
- One portable exe of 17.8 MB, with fonts, icons and translations embedded.
- SHA-256 starts `c9e37d413ccb502d`.
- Built **without** an update key, so updates show as "not set up" until you build with your own key (see `UPDATES.md`).
- I checked that the test key is not in the exe.

**Screenshots:** `launcher\docs\screenshots\`
- `en_1..6_*.png` and `ru_1..6_*.png`: all six screens at 1920×1080.
- `small_home.png` and `small_installation.png`: the minimum window size, 1100×720.

## What changed

### Visual design
- **Palette:** layered midnight-blue surfaces instead of flat black, warm-white text, SOUL red as the primary accent, electric blue as the second player, and gold for "attention" moments. Tokens are in `app/src/theme.rs`.
- **Typography:**
  - Inter (UI text, 4 weights);
  - Unbounded (display titles);
  - Pixelify Sans (small decorative labels, **English only**).

  Pixelify's Cyrillic capitals are inconsistent at label sizes, so Russian labels use Unbounded Medium instead (`ui::label`). All three fonts are SIL OFL 1.1 and bundled with their licences in `app/assets/fonts`.
- **Shell:**
  - custom title bar (native drag, minimise, maximise and close through GPUI window-control areas);
  - navigation rail with an animated heart marker and accent bar;
  - a status panel at the bottom of the rail (Steam client, installed version, channel, launcher version);
  - a content area that fills the width.
- **Art, all drawn in code, nothing from the game:**
  - slow drifting star field and two soft ambient glows;
  - the DeltaCoop mark (red and blue pixel hearts);
  - the HOME hero scene (two floating hearts above a receding grid floor, with orbiting motes);
  - 23 pixel-art icons on a 12×12 grid.
- **Interaction:**
  - page fade and slide transitions, hover and press states;
  - a pulsing PLAY glow;
  - progress bars with a moving light sweep;
  - toasts, which auto-dismiss or close on click;
  - confirmation dialogs (Enter confirms, Esc cancels).
- **Keyboard:** Ctrl+1…6, Ctrl+Tab and Alt or Ctrl+↑/↓ switch pages, and Enter on HOME starts the game. These shortcuts were not tested; see Limitations.
- **Reduce motion setting:** stops the star field, the hero animation and the transitions.

### Screens
| Screen | Content |
|---|---|
| Home | Hero with PLAY (or "Install DeltaCoop"), update callouts, 4 status tiles (installation, updates, channel, Steam), latest release card, quick actions |
| Installation | Source choice (Steam or folder, with validity, size, build), version chips plus zip import, install or reinstall with a live progress panel, installed-copy card with verify and repair, disk space, uninstall with a confirmation dialog (a second, explicit one for saves) |
| Multiplayer | Mod version, helper status, Steam client tiles; connection mode switch; how-to-play steps; troubleshooting. Lobbies are stated to be created in the game, with no invented features. |
| News | Release cards from the signed manifest (latest featured), or an honest empty state saying why there is nothing to show |
| Credits | DeltaCoop card ("the DeltaCoop contributors", no invented names), built-with cards with licences, disclaimer |
| Settings | General (language), Updates (channel, check on start, update source: paste from clipboard or reset, key status), Connection, Appearance (reduce motion), Installation (game folder, open copy, rollback), Diagnostics (logs, version) |

### Behaviour added
- **Settings that used to live in browser storage** now persist in `state.json`: language, connection mode, reduce motion.
- **Detached sidecar watcher:** PLAY also starts `DeltaCoopLauncher.exe --watch-sidecar <pid>`. If the launcher is closed while the game runs, the helper is still stopped when the game exits. Before, only the launcher's own thread did that.
- **Steam client status** (process present) is shown in the rail, on HOME and on MULTIPLAYER.
- **Manual update checks** report failures and "up to date" as toasts; the automatic start-up check stays quiet.

## Architecture

```
launcher/
  core/              dcl-core: the 0.1 backend modules, copied unchanged except
    src/ops.rs         + ops.rs: orchestration from the old Tauri commands, as blocking functions
    src/state.rs       + language, backend, reduce_motion fields
    src/launch.rs      + detached sidecar watcher
  app/               DeltaCoopLauncher (GPUI)
    src/main.rs        entry: --apply-self-update, --watch-sidecar, zip import, fonts, window
    src/launcher.rs    root view: state, background operations, toasts, modal, keyboard, shell
    src/screens/*.rs   one file per screen (each adds a render method to Launcher)
    src/ui.rs          components: buttons, cards, badges, progress bar, switch, segmented control, rows
    src/art.rs         Starfield view (own entity, animation frames), coop mark, hero scene
    src/theme.rs       design tokens and fonts
    src/assets.rs      pixel icons served to GPUI as SVG
    src/i18n.rs        en/ru dictionaries (src/i18n/*.json, generated by tools_make_i18n.py; 252 keys each)
  src/, src-tauri/   launcher 0.1 (Tauri), untouched
```

**Threading:**
- Every long operation runs on its own OS thread (`Launcher::run`). Progress and the result come back to the UI thread through a channel and a GPUI foreground task.
- Status refresh (process scan, Steam libraries) and update checks run on GPUI's background executor.
- The window never blocks. This was tested during an update: page switches stayed instant while the copy was being downloaded and patched.

**Security logic:** `update.rs`, `fsx.rs`, `package.rs` and `install.rs` are byte-identical copies of the 0.1 code. Signature verification, hash checks, path guards and staging are unchanged.

## Tests (one PC, this session)

| # | Requirement | Result |
|---|---|---|
| 1 | Native GPUI app builds on Windows | **Pass.** gpui 0.2.2, DirectX renderer. First build 8 min; incremental builds about 20 s. |
| 2 | All screens implemented | **Pass.** 6/6, screenshots in both languages. |
| 3–4 | Russian and English, no broken Cyrillic | **Pass** after one fix. Pixelify's Cyrillic was replaced by Unbounded for Russian labels. Inter and Unbounded Cyrillic render cleanly; zoomed crops were checked. |
| 5 | Buttons and navigation | **Pass** for everything exercised in the tests below. Title-bar buttons: close was tested with WM_CLOSE (same as Alt+F4). Synthetic clicks cannot press GPUI's caption buttons, so minimise, maximise, close-by-click and dragging were not tested by automation. |
| 6 | Installation | **Pass.** Reinstall from Steam through the new UI, with live progress: stage, %, MB, current file. |
| 7 | Launching | **Pass.** PLAY started the helper and the copy; closing the game stopped the helper. With the launcher closed during play, the detached watcher stopped the helper after the game exited, and no DeltaCoop or DELTARUNE process remained. |
| 8 | Verify and repair | **Pass.** A deleted music file and a corrupted Chapter 1 file: Verify reported 2 problems, Repair restored them, and all 485 files match. |
| 9 | Update checks | **Pass:** automatic check on start, manual check, update 0.11.1 → 0.11.2-test, rollback through the dialog, channel switch re-checks, and launcher self-update 0.2.0 → 0.2.1 of the GPUI exe (hash verified, old exe removed). |
| 10 | Signing and update security | **Pass.** A manifest edited after signing was refused, the old offer was cleared, and the tile shows "Check failed". Core unit tests: 8/8. |
| 11 | Settings persist | **Pass:** language, channel, reduce motion and connection are stored in `state.json` and restored on start. |
| 12 | No UI freeze | **Pass:** navigation during an update and during a reinstall. |
| 13 | No leftover processes | **Pass** (see 7). |
| 14 | Saves and Steam untouched | **Pass.** Before and after all tests (size, SHA-256, mtime): Steam install 485 files, real saves 35 files, old installer files 320 files, all unchanged. |

Updates were tested against a local signed test feed, using the throwaway **test** key (in a temporary folder, never in the repository) and a test exe kept in `test_runs/`. The final exe has no key.

## Known limitations
- **Backend error messages are English.** Toast titles are translated, but the detail text from `dcl-core` (for example a patcher error) is not.
- **Untested by automation:**
  - the folder picker and zip import dialogs in the GPUI build (the folder picker was tested in 0.1);
  - keyboard shortcuts with modifiers;
  - title-bar buttons by mouse, and dragging.
- **No text field** for the update address: it is set from the clipboard ("Paste address") or reset. GPUI has no ready-made text input. Not tested.
- **The detached watcher** only exists while the game runs, so a crashed launcher cannot leave it behind. If Windows reuses the helper's PID, the watcher still checks that the PID is a DeltaCoop sidecar from the launcher's packages before stopping it.
- **gpui 0.2.2 warning:** it pulls `proc-macro-error2`, which triggers a future-incompatibility warning from Rust. It is harmless today.
- **Code signing:** the exe is not code-signed, so SmartScreen will warn.

## Remaining work
- Translate backend error messages (error codes in `dcl-core`).
- A proper text input for the update address (gpui's `input` example as a base).
- Optional: delete the Tauri implementation once you accept 0.2 (I have not deleted it).
- Your production update key and release flow: `UPDATES.md`. The release tool `dcl-release` currently lives in `src-tauri` and works unchanged with the GPUI launcher; the manifest format is the same.
