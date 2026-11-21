# DeltaCoop test infrastructure

How DeltaCoop is tested, what runs without a game window, and how game tests are kept off your desktop.
Measured on the development PC (Windows 11 IoT Enterprise LTSC, build 26100, 2 virtual desktops).

## Categories

| Category | What it is | Window? | Command |
|---|---|---|---|
| **headless** | sidecar unit tests (C#, 45) and self-tests (11); Python unit tests (35, incl. every scenario command); GML static checks; scenario-table check | none | `python tools/run_tests.py` |
| **build** | the patcher compiles DeltaCoop for the launcher and chapters 1–5 from the backups (read-only) | none | `python tools/run_tests.py` (or `tools/validate_all.py`) |
| **gml-unit** | DeltaCoop's GML functions called directly in the real GameMaker runtime: 593 assertions in chapter 1, ~570 in chapters 2–5 (chapter-specific objects), 28 in the chapter select | one game window at a time, minimized | `python tools/run_tests.py --suite unit` (or `tools/run_gml_unit.py`) |
| **game** | 2–3 real game instances on this PC over loopback UDP, driven by in-game test scripts | yes | `python tools/run_tests.py --suite fixes|full` |
| **simulated** | game + the test sidecar's latency / loss / outage simulation (`_lossy`, `_harsh`, blackout scenarios) | yes | same |
| **two-pc** | two computers over Steam | — | manual, `docs/DEV_PROGRESS.md` checklist |

A simulated result is never reported as real multiplayer verification.

## What can and cannot be headless

The co-op rules (dialogue gate, votes, exits, story events, presence, battles) are GameMaker code that
runs inside the game's own objects (`obj_writer`, `obj_choicer_neo`, `obj_mainchara`, doors …); they cannot
run without the GameMaker runtime, and the runtime always opens a window. **These tests stay game tests.**
What genuinely runs headless is everything in the sidecar (C#): transport, reliable delivery, lobby, routing,
reconnect, interpolation, version checks, the friend-list order; plus the build check and the scenario table.
Nothing in this repository claims a test is headless if it starts `DELTARUNE.exe`.

## Unit tests (added 2026-11-19)

| Layer | Where | Runs in | What it covers |
|---|---|---|---|
| sidecar (C#) | `tests/sidecar` (own small runner, no test packages downloaded) | headless | wire format and byte order, packet header and version, reliable channel (order, duplicates, fragments, retransmits, window, 16-bit wrap), lobby rules and wire round trip, interpolation, in-memory transport, UDP peer keys, settings file (in a temp folder via `DELTACOOP_PREFS`), friend order, the game bridge over loopback (HELLO, player state with/without GameMaker's header, every command, malformed datagrams), the session self-tests |
| contract | `tests/contracts/local_protocol.json` | both sides | the exact bytes between game and sidecar: the C# tests check GameBridge writes / reads them, the GML tests check the game's real parser / writer against the same bytes |
| GML | `tests/gml` (separate mod root, **never in a package**) | one real game process | core queries and the sidecar link both ways, settings, presence and status text, personal objects and replayed interactions, input gate, world values / change detection / host rules / item batches / snapshot round trip / room follow / permissions, exits (doors by id and by object+place, host proposal and GO timing, watchers, client reports, threshold), ready check, dialogue tokens / announcements / choices / votes (majority, Kris tie-break, 30 s close, guests counted), story presence / host event lifecycle / held state / pre-game queue, the mod API, SDK synced objects / spawn / ownership / scenes, UI rows, sprites, battle command rights; launcher: helpers, friend-list scrolling and cursor, lobby parsing |
| Python | `tests/python` | headless | test-tool helpers (FPS, script position, dumps, unit-result parsing), every scenario command against the in-game drivers, runner lists, process safety (only `builds/dev` copies count as test processes; no `taskkill /IM`), packaging (release folder protected, game files detected, unit tests never shipped), the GML checker's rules |
| GML static checks | `tools/gml_lint.py` | headless | undefined functions, duplicates, two buffer reads in one statement (GML evaluates array items and arguments right to left), built-in local names, accessors, sent game messages without a dispatch case, local-protocol ops each side does not understand, `.hooks` syntax, hooks calling DeltaCoop code without try/catch, undeclared objects |

How the GML tests run: `run_gml_unit.py` builds `builds/dev/U` with `src/game` **plus** `tests/gml`, its own save
area `DELTARUNE_coopU`, no sidecar and a port nothing listens on. The game warps to Kris's room, waits ~35 s of game
time (timeout tests backdate timestamps by up to 31 s), calls `mp_unit_run` and quits. Everything the code would
send is captured in memory (one unit-test seam in `mp_link_send` / `mpl_send`, inert unless a test sets
`global.mp_unit_cap`); incoming messages go through the real receive path (`mp_link_on_data` / `mpl_on_data`).
Sessions are simulated by filling in the lobby view the sidecar would send. These are not multiplayer tests.

Lessons the unit tests taught (now checked by `gml_lint.py` or noted here): GML evaluates the items of an array
literal right to left (`[buffer_read(b), buffer_read(b)]` reads backwards); `other` is a keyword; instance ids
are refs that compare equal (`==`) to their number; the chapter's friend-list reader still expected the 0.7
layout without the status byte (fixed - the sidecar only sends friends to the chapter select today).
Each suite was checked to catch a planted bug (exit GO after 1 instead of 10 frames: 5 GML failures; friend
order reversed: the C# test fails).

## Input and focus isolation (verified by design)

Game tests never use global keyboard or mouse automation. Each game reads a script from
`DELTACOOP_TEST` and its test driver (`scr_mp_test`) writes the game's own input arrays
(`global.input_pressed/held`) after the game sampled the keyboard. Keys typed into other applications do
not reach the test games' scripts, and the tests never type into other applications. A test game window
that happens to have focus would still receive real key presses — the minimized mode below avoids that.

## Process safety

Only processes whose executable lies under `builds/dev` (the patched test copies) and the repository's
own sidecar are ever stopped or inspected (`coop_test.stop_test_processes`, `run_one.py`). Until
2026-11-18 the runner used `taskkill /IM DELTARUNE.exe` / `DeltaCoopSidecar.exe`, which would also have
closed a player's own game and helper; that is fixed. `python tools/run_tests.py --stop` stops a test
session's processes the same safe way (and does nothing else - it starts no tests).

**Ports (2026-11-20).** Test games talk to their sidecars on 127.0.0.1:27160+ (A, B, C = +0, +1, +2) and the
test sidecars peer on 27050+; an installed DeltaCoop uses 27060. Before 2026-11-20 the test ports were
27060+: with the player's own sidecar running, the test host's sidecar could not bind 27060, exited, and
test game A talked to the player's real sidecar (it was still a guest in a lost playtest session, so its
commands were refused and nothing was saved — see `docs/DEV_PROGRESS.md`). Now the runner checks that every
test port is free before starting anything and stops if a test sidecar exits at start. No tool kills
processes by image name (a Python test scans every tool for `taskkill /IM`).

**Freezes.** The test driver's `hang:MS` busy-loops the game for MS milliseconds — a real freeze: the game
stops (no input, no drawing, no messages) while its sidecar stays connected, as a hung game looks to the
others. Used by `hang_dialog` (playtest 2026-11-20, item 9).

**Chapter-specific scenarios.** A scenario with `chapters=[...]` runs only there; `--suite full` runs
`smoke` and `deep` as `@ch2..5` and never in chapter 1; `puzzle_ch2` runs in chapter 2
(`--only puzzle_ch2@ch2`).

**Scenes.** `until:var:OBJ:VAR:VALUE` waits for a scene's own state (e.g. the lobby scene's `type`);
`autoz:N` presses Z on every finished page for N frames, across several texts (`advance` stops when a text
closes). `heartcolor:N` sets the battle SOUL's colour (1 = yellow).
`f3` toggles the F3 overlay, `f3:X` runs the combination F3 + X (a script cannot hold the real key); dump fields
`f3` (overlay / hitboxes / noclip / labels / help), `diag` (backend / RTT / links), `omega`.
`track:N` logs our player's x every frame for N frames (TRACK line); `killbullet` destroys one bullet in this game
only (as a hit on its own SOUL does).
`gwatch:NAME` logs every change of `global.NAME` ("GWATCH name old -> new room=..."); `skipintro` presses Z
while the chapter's logo intro is up. Scenario scripts may use `{CH}` (the chapter); `guest_save=(plot, gold)` gives
the guest its own file in slot 0 before a launcher run.
`winsize:W:H` gives the window another size / aspect ratio (black bars; run with normal windows: a minimized
window has no size). Dump fields: `rdm` (players a ready check asks), `rdme`, `shop`/`shopper`/`smenu`,
`gui`/`win`/`pic` (the picture on the GUI layer), `lblN` (where player N's name was drawn this frame).

**Real rooms (0.10 continued, `tools/coop_scenarios10b.py`).** `doorwarp:ROOM:ENTRANCE` enters a room the way a
door does (interact 3, the entrance's marker) - room-entry scenes take control in their Create;
`faceobjn:OBJ:X:u|d` stands below (u, facing up) or above (d) the instance of OBJ nearest to x = X so the player's
own check covers it (levers of a puzzle in its real room); `getchar:N` runs the game's own `scr_getchar(N)`.
Dump fields: `chase` (chase enemies in the room), `bb` (battle backdrop up), `ev` (scene phase, our copy runs,
watching), `rd` (ready check open, we confirmed), `it` (global.interact), `eyes`/`econ`/`eblock` (chapter 1's
eye-lever puzzle), `heroes` (hero objects in a battle). Two-game scenarios need ~1.5-2 GB free RAM: `run_one.py`
refuses to start below 1500 MB and stops its own games below 800 MB (it did both on 2026-11-21 while other
programs were open; the affected runs were repeated).

**0.11 (`tools/coop_scenarios11.py`).** `btpopup:PAGE|PAGE` opens a battle popup the way the game's own are made
(an obj_writer at the battle box, every page ending with "%": it moves on by itself once fully shown);
`sndloop:SOUND` runs the game's snd_loop; `music:FILE` starts a song like the game's music objects. Dump fields:
`bw` (every writer in a battle: text key, page, fully shown, halt), `mnf`/`myf`, `mus` (our song file; "" none,
"?" unknown) and `musi` (its sound instance), `loop` (the test's loop still plays). **Songs in test copies:** the
test copies have no `mus` folder, so no song played in any scenario before 0.11; a scenario that checks music
lists its songs (`music=["field_of_hopes.ogg", ...]`) and `coop_test.py` COPIES only those files (read from the
game's mus folder) into the test copy - no links, so a recursive delete of a test copy cannot reach the game.

**Floor puzzles.** `standon:OBJ[:VAR:VALUE]` puts the player's collision box on the centre of the first OBJ (with
`spawnobj` a puzzle object can be placed in any room); `logvar:OBJ:VAR` logs its state for the checks.

## Virtual Desktop 2 — feasibility (measured)

`tools/vd_probe.ps1` (documented API only, `IVirtualDesktopManager`) on this PC:

| Window | `MoveWindowToDesktop` to desktop 2 |
|---|---|
| owned by the calling process | **OK** (moved; no longer on the current desktop) |
| owned by another process (stand-in for a game window) | **refused: 0x80070005 access denied** |

Windows documents this restriction: a process may move only its own windows. A test runner therefore
**cannot** put the game's windows on Virtual Desktop 2 with a supported API. The ways around it are the
undocumented `IVirtualDesktopManagerInternal` interface (its GUIDs change between Windows builds; fragile)
or third-party tools (would need installing — not done without your approval). There is also no
documented API to create or switch desktops without moving *your* view. Conclusion: **Virtual Desktop 2 is
not used for automation.** You can still start a test run from a terminal on Desktop 2 yourself; whether
the game windows then open there was not verified (see below).

## Minimized, no-focus game windows

`DELTACOOP_TEST_WINDOWS=minimized` (the default of `run_tests.py`): every test game window is minimized
**without being activated** the moment it appears (`ShowWindow(SW_SHOWMINNOACTIVE)` — allowed on other
processes' windows; nothing is moved, closed or focused). Windows that show a GameMaker error stay visible.
Each test reports the frame rate of every instance (from its 60-frame state lines) and where each test
script stood at the end, so throttling or a stall is visible in the results.

Background behaviour: **see "Measurements"** — filled in from real runs only.

## Memory and concurrency

Measured 2026-11-19 during a 3-player scenario (minimized windows): each test game copy ~240 MB private
memory (~100 MB working set while minimized), each sidecar ~11 MB — about 0.75 GB for a 3-player scenario,
0.5 GB for 2 players, plus patching (~1 copy of data.win per instance at start).
`run_one.py` refuses to start a game test below 1500 MB free and stops the test copies if free memory falls
below 800 MB during a run. Concurrency recommendation: **one scenario at a time** (the default). Two scenarios in parallel would
fit in memory on a 16 GB PC with nothing else open, but they would share the fixed loopback ports
(27050–27052 and 27160–27162) and the dev save folders, so the runner does not do it; with a large game open (6–7 GB was
seen during development) even one test can be refused by the 1500 MB guard.

## Starting, watching, stopping

```
python tools/run_tests.py                       # headless + build (no game window)
python tools/run_tests.py --suite unit          # + GML unit tests (one minimized game per chapter, ~4 min)
python tools/run_tests.py --suite fixes         # + GML unit tests + playtest regression scenarios, one at a time
python tools/run_tests.py --only vote2,dustpile # chosen scenarios
python tools/run_tests.py --windows normal      # watch the games
python tools/run_tests.py --stop                # stop test processes (test copies only)
```
Results: `builds/test_runs/<date_time>/results.md` (start/end, category, result, frame rates, stall notes)
and every instance's game and sidecar logs per scenario. To look at a running minimized test, click its
taskbar button; minimize it again afterwards.

## Measurements

**Minimized, no-focus game windows (measured 2026-11-19).** Runs `20261119_011911`, `_015605`, `_020718`,
`_021807`, `_022241` (in `builds/test_runs/`): 33 scenario runs with every test window minimized without
focus, 2–3 game instances each.
- Frame rate: **30.0 FPS in every instance of every run** (the game's normal rate) — no background
  throttling of game logic.
- Timers, scenes, network: story scenes (`story_susie`, 17/17), dialogue barriers and page tokens, votes,
  exits, story events, the replayed interactions and the simulated loss/latency scenarios all completed
  normally while minimized; every failure in those runs was traced to a test script, none to the
  window mode (see `docs/DEV_PROGRESS.md`).
- Rendering: the game does not need to draw while minimized for its logic; screenshots (`shot:`) of a
  minimized instance were not tested.
- Steam: not involved (loopback UDP); a minimized game with Steam networking is untested.
- Focus: the windows are minimized without activation; nothing in the runner calls SetForegroundWindow.
  Whether a test window ever took focus *while you were typing* has not been observed by you yet — please
  report it if it happens (the first test of that is yours: start a run and keep working).

Fallbacks compared:
1. headless — used for everything that can be (sidecar, build, scenario table);
2. Virtual Desktop 2 — not automatable with documented APIs (measured above);
3. minimized, no-activate windows — **works** (measured above): recommended default;
4. a separate Windows user session — full isolation, but needs a second account set up by you;
5. normal windows — works, but covers the desktop (`--windows normal` when you want to watch).
