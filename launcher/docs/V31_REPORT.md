# DeltaCoop Launcher 0.3.1: window controls and an original in-universe UI

Date: 2026-12-03. Status: built and tested locally. Nothing is committed, published or signed, and no keys were generated.

## 1. Window controls (critical fix)

**Cause.** The title bar used GPUI's `window_control_area` correctly. However, the whole window, title bar included, sat inside the root element that tracks keyboard focus.
- GPUI gives a focusable element a mouse-down listener that calls `prevent_default()`.
- On Windows, GPUI then reports the non-client mouse-down as handled (`handle_nc_mouse_down_msg` returns 0).
- So `DefWindowProc` never saw it: no caption drag, and the Min/Max/Close buttons were never "pressed".

**Fix** (`app/src/launcher.rs`, `render`):
- The title bar is now a sibling of the focus-tracked body, not inside it.
- The key handler stays on the root, so keyboard input is unchanged.
- The custom title bar is kept. The three buttons are real caption buttons (HTMINBUTTON / HTMAXBUTTON / HTCLOSE), so Windows itself minimizes, maximizes, restores and closes; double-click on the title bar and Snap work as for any Windows caption.
- The maximize icon switches to a restore icon while maximized.

**Test.** `tools/wintest.py` drives the title bar with **real** mouse input (SendInput), so Windows' own hit-testing runs.

| Check | 0.3.0 | 0.3.1 |
|---|---|---|
| Drag the title bar moves the window | FAIL | PASS |
| Press on a button, drag away: window does not move | (vacuous) | PASS |
| Maximize button maximizes | FAIL | PASS |
| Same button restores | (vacuous) | PASS |
| Double-click title bar maximizes | FAIL | PASS |
| Double-click again restores | (vacuous) | PASS |
| Minimize button minimizes | FAIL | PASS |
| Window comes back from the taskbar | (vacuous) | PASS |
| Close button closes, and the process exits | not reached | PASS |

The 0.3.1 column was 9/9 on two builds with the final title-bar code: the development build and the test-key build. The final `out/` exe differs from the test-key build only by not having the key; its own run is explained in section 5.

## 2. The redesign

0.3.0 copied the websites. 0.3.1 keeps the identity:
- black backgrounds;
- DeltaCoop Operator, including its Cyrillic glyphs;
- white pixel frames;
- the yellow selection;
- the red SOUL, with blue as the second player.

What's new is the interface, now an original one: a launcher that could exist inside the game's world.

**Shell**
- **Title bar:** slim, with the red and blue SOULs, the DELTACOOP name, the launcher version, and three pixel buttons (yellow hover; red for close).
- **Command bar** along the bottom, in the spirit of a battle menu. It replaces the website nav bar:
  - one box per screen, each with an original pixel icon;
  - the current box is yellow and slightly raised, with the SOUL in place of its icon.
- **Screen headings:** each screen opens with a left-aligned location plate: SOUL, a big name and a pixel rule to the edge.
- **Panels:** content sits in framed panels whose titles are cut into the top border.
- **Motion** (all frozen by Reduce motion):
  - the SOUL cursor breathes left and right on the selected entry;
  - screens slide in by a few pixels and fade;
  - the HOME fountain rises; the multiplayer link pulses while DeltaCoop runs;
  - the credits roll in block by block.

**Screens**

| Screen | 0.3.1 |
|---|---|
| HOME | A title screen over an animated, pixel-drawn column of darkness (stepped bands and rising motes, drawn in code, original art). It has the wordmark, the main menu (PLAY first), an overworld text box with the status typed out, and a MAIL slot that turns yellow ("NEW MAIL!") when a release you don't have is announced. |
| INSTALL | A save device. Left: YOUR DELTARUNE (source slots) and DELTACOOP VERSION (radio list, import). Right: INSTALLED COPY as a save file, with big command boxes (Install/Reinstall, Verify files, Repair) and a WORKING panel with the HP bar. Below: UNINSTALL in red. |
| MULTIPLAYER | Two big SOULs, YOU (red) and FRIENDS (blue), joined by a dotted LINK that comes alive while DeltaCoop runs; the link mode (Steam / LAN·IP) is chosen on the link itself. Below: four step cards and a troubleshooting panel. |
| NEWS | A mail reader: INBOX list (newest first, `[NEW]` / `[INSTALLED]` tags) and the open LETTER (FROM / SUBJECT / DATE / CHANNEL, then the notes). The SOUL over a letter opens it. Only signed-manifest content is shown. |
| CREDITS | An ending roll: blocks appear in turn on bare black and end on the two SOULs. No invented names. |
| CONFIG | An OPTIONS panel (label on the left, `< VALUE >` on the right when selected) with a description box. |

**Removed:** the website nav bar, the deltarune.com blue band, the Sweepstakes banner and colours, the centred website headings, and the unused tokens and components.

## 3. Behaviour fixes found while testing

- **Cursor hopping.** When the chosen entry became unavailable (e.g. "Check for updates" while checking), the cursor jumped to the next entry, Repair, so a second Enter could start an action the user never chose. The cursor now stays where the user put it and shows as a grey SOUL until the entry is available again. Automatic skipping is kept only for a screen's first selection (e.g. PLAY while not installed). This bug was also present in 0.3.0.
- **Measuring of wrapped text.** Text inside flex rows is now given definite pixel widths (`ui::para_w`). GPUI otherwise measures percentage-width text at its narrowest width:
  - after uninstalling, this reserved roughly 1000 px of empty space above UNINSTALL;
  - it also overflowed the WORKING label and the Russian action row of 0.3.0 (the action row is now a column of command boxes).

## 4. Regression

The run used a test-key build (`test_runs/v31/DCL-031-testkey.exe`, throwaway key; never distribute it) and a loopback update feed. All actions went through the new UI: keyboard for menus and command-bar clicks for screens.

| Test | Result |
|---|---|
| Automatic check on start: HOME shows "Update to 0.11.2-test" and NEW MAIL | Pass |
| Update 0.11.1 → 0.11.2-test from HOME (keyboard); moving to INSTALL while it runs | Pass |
| NEWS mail reader with the real feed (EN, RU) | Pass |
| Rollback from CONFIG through the Yes/No box ("No" preselected), then confirm | Pass: 0.11.1 installed, 0.11.2-test previous |
| Language and channel change with ←/→, saved; channel change re-checks | Pass |
| Forged manifest (one size byte changed) | Pass: refused, "signature is NOT valid" |
| Repair after deleting a music file and corrupting chapter 2 | Pass: 2 problems, then all 485 hashes good |
| PLAY: game and helper start; closing the game stops the helper | Pass |
| PLAY, then close the launcher first: the detached watcher stops the helper | Pass |
| Reinstall with the WORKING panel | Pass |
| Uninstall the copy through the red Yes/No box, keeping saves | Pass: copy removed; DeltaCoop saves identical (sha256) |
| Install again from the empty state (version 0.11.1 chosen) | Pass |
| Cursor stays on "Check for updates" during and after the check | Pass |
| Mouse: command-bar navigation; entry hover and click | Pass |
| Both languages and every screen, at 1920×1080 and the 1100×720 minimum | Checked (screenshots) |
| `core` unit tests | 8 passed, 0 failed |
| No processes left over | Pass |
| Test key absent from `out/DeltaCoopLauncher-0.3.1.exe` | Pass |

**Integrity** (size, sha256 and mtime, before and after the whole run): the Steam DELTARUNE install (485 files), the real saves in `%LOCALAPPDATA%\DELTARUNE` (35 files), and the legacy installer files (320 files) are all **unchanged**.

**Incidents during testing (none in the launcher):**
- **Reset pressed by my script.** My key script counted rows wrongly and pressed Enter on CONFIG → Reset, which correctly cleared the test update address. That is its designed behaviour. A later probe of mine then pressed Enter on Language (switching it to Russian) and on PLAY, which started the game normally. I put the address back and continued; every Enter in the scripts is now preceded by a capture of the selection.
- **Clicks into another application** (section 5).

## 5. Limitations

- **The final exe's own window-control run.** It was blocked by safety: while it ran, another application's maximized window covered the launcher, and Windows refused to raise the launcher above it. That run's real mouse input went into the other window before I noticed. `tools/wintest.py` now checks with `WindowFromPoint` that every point it clicks or drags belongs to the launcher, and refuses otherwise; the next two runs refused, as intended. The same code passed 9/9 on the test-key build. To rerun it on the final exe, bring the launcher to the front and run `python tools/wintest.py DeltaCoopLauncher-0.3.1.exe`.
- **Keyboard and the scroll position.** Keyboard selection doesn't scroll the page. On INSTALL at small sizes, the UNINSTALL entries can be selected below the visible area; the mouse wheel scrolls.
- **←/→ on a value row.** On a row with a value (CONFIG rows, the multiplayer link), ←/→ changes the value instead of switching screens; Ctrl+←/→ or Ctrl+Tab switches. This matches the on-screen hint.
- **Unchanged from 0.3.0:** the font has no arrow glyphs, the Cyrillic is our own work, and updates stay off until a production key is built in.

## 6. Builds and files

| Path | What it is |
|---|---|
| `out/DeltaCoopLauncher-0.3.1.exe` | New build, no update key (sha256 starts `b92e940275c6e5e9`) |
| `out/DeltaCoopLauncher-0.3.0.exe` | Untouched (sha256 still starts `28dd2fcdc62ce0ff`) |
| `out/DeltaCoopLauncher-0.2.0.exe` | Untouched |
| `app/src-0.3.0-snapshot/` | The 0.3.0 UI source |
| `app/src-0.2-snapshot/` | The 0.2 UI source |
| `src/`, `src-tauri/` | The Tauri 0.1 rollback |

**Screenshots** (`docs/screenshots/`):
- `v31_en_1_home` … `v31_en_6_config` and `v31_ru_1_home` … `v31_ru_6_config`: every screen at 1920×1080 in both languages;
- `v31_en_4b_news_mail` and `v31_ru_4b_news_mail`: the mail reader with a release;
- `v31_en_2b_install_working` and `v31_en_2c_uninstall_ask`: INSTALL during an operation and the uninstall question;
- `v31_small_1` and `v31_small_2`: the 1100×720 minimum size.
