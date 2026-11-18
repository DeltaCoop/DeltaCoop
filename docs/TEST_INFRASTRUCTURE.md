# DeltaCoop test infrastructure

How DeltaCoop is tested, what runs without a game window, and how game tests are kept off your desktop.
Measured on the development PC (Windows 11 IoT Enterprise LTSC, build 26100, 2 virtual desktops).

## Categories

| Category | What it is | Window? | Command |
|---|---|---|---|
| **headless** | sidecar self-tests (sessions, reliable channel under 20% loss, routing, reconnect, version rejection, friend order), scenario-table check | none | `python tools/run_tests.py` |
| **build** | the patcher compiles DeltaCoop for the launcher and chapters 1–5 from the backups (read-only) | none | `python tools/run_tests.py` (or `tools/validate_all.py`) |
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
session's processes the same safe way.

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

Per-instance memory has not been measured precisely yet (estimate: a few hundred MB per game copy).
`run_one.py` refuses to start a game test below 1500 MB free and stops the test copies if free memory falls
below 800 MB during a run. **Run game tests strictly one at a time** (the default); with other heavy
programs open (a game using 6–7 GB was running during development) even one test can be refused.

## Starting, watching, stopping

```
python tools/run_tests.py                       # headless + build (no game window)
python tools/run_tests.py --suite fixes         # + playtest regression scenarios, one at a time
python tools/run_tests.py --only vote2,dustpile # chosen scenarios
python tools/run_tests.py --windows normal      # watch the games
python tools/run_tests.py --stop                # stop test processes (test copies only)
```
Results: `builds/test_runs/<date_time>/results.md` (start/end, category, result, frame rates, stall notes)
and every instance's game and sidecar logs per scenario. To look at a running minimized test, click its
taskbar button; minimize it again afterwards.

## Measurements

**Not yet done.** The minimized/no-focus mode and its effect on frame rate, timers, networking and
cutscenes could not be measured on 2026-11-18: the PC had 0.7–1.5 GB free (another game was using
6–7 GB) and the memory guard refused every game test; a background wait was stopped by Claude Code for
low memory. Until measured, treat "tests keep running correctly while minimized" as **unverified**; the
first run should be `python tools/run_tests.py --only skip_hold_c,story_susie --windows minimized` compared
with the same run `--windows normal` (FPS lines in results.md), while you use the main desktop.

Fallbacks compared:
1. headless — used for everything that can be (sidecar, build, scenario table);
2. Virtual Desktop 2 — not automatable with documented APIs (measured above);
3. minimized, no-activate windows — implemented, behaviour to be measured;
4. a separate Windows user session — would isolate fully, but needs a second account set up by you;
5. game windows left normal — works (all earlier results), but covers the desktop.
Recommendation: headless + build always; game tests one at a time minimized once (3) is measured; a
second Windows account if complete isolation is wanted.
