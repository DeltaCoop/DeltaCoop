# DeltaCoop development progress (independent work after 0.7.1)

Released: **0.7.1** (`builds/package/DeltaCoop-0.7.1.zip`, SHA-256 `643d3d5e…0d08`), untouched by this work.
The 0.7.0 package is kept in `builds/package_0.7.0`. Everything below is on the development branch
(`master`) and is **not packaged** yet.

Test categories used here:
- **Verified locally** — real game instances on one PC over loopback UDP.
- **Simulated** — same, with the test sidecar's latency / packet loss / outage simulation.
- **Requires real multiplayer testing** — must be checked on two PCs over Steam.
- **Not yet tested** — implemented or designed, no test yet.

## Milestone 1 — graceful host loss (done)

**Problem.** If the host disappeared for good, a guest's game kept every co-op hold (scene waits, battle
turns waiting for the host, exit gathering) with no way out. If the guest then left the session and saved,
the host's world, which the guest's game holds in memory, would have been written over the guest's own save.

**Change.**
- A guest whose host is unreachable plays on alone: after 15 s, or 60 s during a battle or a running scene
  (so short drops still use the in-step catch-up). Every co-op hold is released; a battle continues under
  single-player control.
- When the host returns, the guest rejoins with the host's world (snapshot). What the guest did alone is
  discarded; the host's world wins.
- Saving is off for the rest of the run for anyone who played as a guest, also after leaving or losing the
  session, so a personal save can never receive another player's world.
- On-screen notice while the host is lost.

**Tests.**

| Test | Category | Result |
|---|---|---|
| `host_lost`: host vanishes mid-battle for 80 s and returns — guest plays alone and wins, no save file written, rejoins with the host's world | Simulated | 7/7 |
| `battle` (23 s outage, catch-up path still used) | Simulated | 15/15 |
| `exits2`, `vote`, `dialog2` (20–30 s outages, now past the 15 s fallback) | Simulated | 6/6, 5/5, 8/8 |

Requires real multiplayer testing: a real host crash / network loss over Steam.

## Milestone 2 — packet loss (done)

**Change.** The test sidecar can drop a share of outgoing packets (`DELTACOOP_LOSS`, with latency
`DELTACOOP_LAG`). Two real bugs showed up under loss:
- choice-cursor updates were sent unreliably, so a lost one left the cursor on the wrong option for the
  others; they are now reliable (rare messages);
- a cursor move that arrived before a game's mirrored choice box existed was dropped; the last cursor per
  question is now remembered and applied when the box appears.

**Tests.**

| Test | Category | Result |
|---|---|---|
| `dialog_lossy` (10% loss, 60–120 ms) | Simulated | 10/10 (after the fixes) |
| `battle_lossy` (3 players, 10% loss, 60–120 ms) | Simulated | 15/15 |
| `story_susie_lossy` (10% loss, 60–120 ms) | Simulated | 16/16 |
| `dialog`, `vote` (no loss) after the fixes | Verified locally | 10/10, 5/5 |

## Milestone 3 — SDK for mod authors, API 3 (done)

**Design:** `docs/SDK_DESIGN.md`. **Code:** `src/game/common/gml_GlobalScript_scr_mp_sdk.gml`.
**Example:** `examples/coop_demo/` (built into the test).

- Lifecycle callbacks (`step`, `step_end`, `draw_gui`, `room_start`, `host_lost`, `sync_owner`), so a mod
  needs one init hook only.
- `mp_players()`, `mp_local_pid()`, `mp_host_pid()`; `mp_event_send(..., reliable)`.
- **Synced objects:** spawn / register / destroy / ownership hand-over, a single writer, re-created
  when a room is entered, late joiners receive them.
- **Mod scenes:** host-started, every game plays its copy, done when all finished, `mp_say` for
  text under DeltaCoop's dialogue rules.
- **Mod compatibility check:** the host warns about missing or different mods.
- Mod callbacks are isolated by try/catch.

Bug found while testing: built-in variables (`x`, `y`) were never added to a spawned object's synced
list (struct aliasing in the spawn code); fixed.

| Test | Category | Result |
|---|---|---|
| `sdk_demo`: spawn, owner move reaches the guest, ownership to the guest, guest's move reaches the host, mod scene in both games + done callback, mod event, destroy everywhere, mod-mismatch warning, no mod errors | Verified locally | 12/12 |
| `core`, `dialog`, `story_susie` after the SDK integration | Verified locally | 24/24, 10/10, 16/16 |

Not yet tested: synced objects across room changes; a mod scene while a player is offline.

## Milestone 4 — synced objects for returning players (done)

Two bugs found by the new test and fixed:
- an object destroyed while a player was away stayed in that player's game: the host now sends the list of
  live keys first on every rejoin, and the returning game removes spawned objects that are gone;
- on rejoin the host's refresh of an object the returning game already had was not applied (only
  ownership changed); values are now applied to existing objects too.

| Test | Category | Result |
|---|---|---|
| `sdk_late`: guest away 10 s (host sees it leave and rejoin) while the host moves a box, destroys another and hands the first to the guest; after rejoining the guest has the right position/colour, owns it, the destroyed box is gone, and its own move reaches the host | Simulated | 9/9 (after the fixes) |
| `sdk_demo` after the fixes | Verified locally | 12/12 |

## Milestone 5 — every chapter is compiled and smoke-tested (done)

`python tools/validate_all.py [--mods examples/coop_demo]` compiles DeltaCoop (plus extra mods) for the
launcher and chapters 1–5 from the install backups (read-only), one at a time, into `builds/tmp/validate`
(deleted afterwards), and reports compile errors and skipped optional hooks.

Found: the test driver's `dump` crashed in chapter 2 (a global that is declared but not yet set passes
`variable_global_exists`). Test-only code; guarded.

| Test | Category | Result |
|---|---|---|
| `validate_all.py --mods examples/coop_demo`: launcher + chapters 1–5 | Verified locally | all compile, verify PASS |
| `smoke` in chapters 2, 3, 4, 5 with the SDK | Verified locally | 8/8 each |

Note: `core` uses chapter 1 rooms; it is not a chapter 2+ test (its chapter 2 run fails at setup).

## What is next (no real players needed)
- Synced objects across room changes; a mod scene while a player is offline.
- Packaging the development branch as a separate test build (a new output folder, never `builds/package`).

## Tasks that need you
- Two-PC Steam test of 0.7.1 (checklist: `docs/BUILD_AND_TEST.md`, "The remaining external test").

## Current commit
See `git log -1` (updated with each milestone).
