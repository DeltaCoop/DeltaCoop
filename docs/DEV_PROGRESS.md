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

## Milestone 6 — SDK objects across rooms, mod scenes with offline players (done)

Bugs found and fixed:
- **Owner lost an object's state when leaving its room.** The owner's last-known values were replaced
  by each frame's changes (usually none), so on re-entering the room the object was re-created at 0,0
  without its variables, and that empty state was then sent to everyone. Values are now merged.
- **A player away during a mod scene could stay "in the scene" forever** (never got "done"), a copy
  that ended while offline was never reported, and a player offline at the start never played the scene.
  On rejoin the host now sends the running scene (and waits for that player) or the last finished one;
  a repeated start is answered with the END if the copy already ended; a repeated "done" is ignored.

| Test | Category | Result |
|---|---|---|
| `sdk_rooms`: box in room 1, both go through a door, box absent in room 2, box2 spawned there in both games, back in room 1 the box is re-created at its last position/colour in both games, box2 destroyed from room 1 is forgotten everywhere | Verified locally | 10/10 (8/10 before the fix) |
| `sdk_scene_offline`: guest drops out during scene 1 (back after it finished: closed, done once); guest offline when scene 2 starts, returns while it runs, plays it, host waits for it, done for both | Simulated | 8/8; with the rejoin catch-up disabled the scenario stalls (negative control) |
| `sdk_demo`, `sdk_late` after the changes | Verified locally / Simulated | 12/12, 9/9 |

Known limit: an object registered with `mp_sync_register` (a room-placed instance) must be registered
again by the mod when its room is entered again; spawned objects are re-created automatically.

## Milestone 7 — deeper chapter 2–5 tests (done)

New scenario `deep` (any chapter 2–5, two players Kris + Susie, unplayed Ralsei in the battle): text
mirrored, only Kris turns pages, a door gather taking both players to the next room together, a shared
battle with a native single-enemy encounter per chapter (ch2 67 Virovirokun, ch3 111 Shuttah, ch4 185
Mizzle, ch5 212 Scarecrow): own commands, Kris commanding unplayed Ralsei, own attack bars, the other soul
visible, the same enemy HP in both games, the next turn reached, no game errors.
Control scenario `battle_nosession`: the same battle in one game without a session.

Every failure on the way was investigated; none was a DeltaCoop bug:
- encounter 4 (ch1's Rudinn) crashes in chapters 2–5 even without DeltaCoop (the table refers to
  `obj_diamondenemy`, which those chapters don't contain) → native encounters per chapter;
- `room_dw_castle_town` changes the party and starts its own story scene at this point of the story;
  a battle forced on top of it could not be joined by the guest (correct: it was still in the scene)
  → the battle happens back in the first room;
- ch3 Shuttah never leaves its talk phase without Ralsei in the party — reproduced in a single game
  with no session (`battle_nosession` ch3 with Kris + Susie: stalls; with the full party: works) → the
  battle uses the full party;
- two test-check mistakes (three battle slots are always dumped; a dump right after the attack phase
  has no bars).

| Test | Category | Result |
|---|---|---|
| `deep` ch2 / ch3 / ch4 / ch5 | Verified locally | 12/12 each |
| `battle_nosession` ch3 (control, full party) | Verified locally (single game) | 3/3; with Kris + Susie only it stalls (the unmodified game's behaviour) |

Not yet tested in chapters 2–5: special SOULs (e.g. yellow shooting), Noelle's spells, chapter
bosses, chapter-specific overworld mechanics.

## Milestone 8 — SDK reviewed from a mod author's side (done)

Gaps found and closed (details: `docs/SDK_DESIGN.md`, "Review"; reference: `docs/MODDING_API.md`):
- SDK calls report mistakes (return false, `SDK:` log line) instead of failing silently;
- a duplicate spawn no longer overwrites an existing object;
- `mp_sync_bind`: room-placed objects adopted again on every room start (`{room}` keys);
- an object whose owner is offline is written by the host meanwhile; the owner gets it back
  (`mp_sync_owner` = assigned owner, new `mp_sync_writer` = current writer);
- `mp_sync_request_owner` with a host-side `mp_sync_owner_rule`;
- `mp_sync_on_change` callbacks; `mp_sync_keys`;
- `mp_say` options `on_close` and `end_scene` (the example scene no longer needs its own per-frame code).
The example mod (`coop_demo` 1.1) uses all of it.

| Test | Category | Result |
|---|---|---|
| `sdk_api`: 8/8 deliberate mistakes refused and logged; a bound marker's change reaches the guest and the change callback runs; ownership request granted for the box, refused for a marker by the host rule; the host writes the box while its owner is offline, the owner gets it back with the host's values, its next move reaches the host | Simulated | 11/11 (first run 9/11: a test-order mistake, and the owner/writer split above) |
| `sdk_rooms` + bound marker re-bound per room, state kept per room | Verified locally | 12/12 |
| `sdk_demo`, `sdk_late`, `sdk_scene_offline` with the changes | Verified locally / Simulated | 12/12, 9/9, 8/8 |
| `validate_all.py --mods examples/coop_demo` | Verified locally | launcher + ch1–5 compile |

## Milestone 9 — more of the game under packet loss (done)

Lossy variants (10% loss, 60–120 ms) now exist for every multi-step co-op flow:
`battle_lossy`, `dialog_lossy`, `story_susie_lossy` (milestone 2) plus `exits_lossy`, `exits2_lossy`,
`vote_lossy`, `items_lossy`, `sdk_late_lossy` (one list in `tools/coop_scenarios.py`).

`items_lossy` failed once in five runs. Cause (from the failed run's values): with latency the two
"simultaneous" actions became sequential — a legal order in which nothing has to be refused — and the
test's `item:SLOT:ID` command writes into a slot even when it is occupied, which a real pick-up never
does. Not a DeltaCoop bug. Test changes:
- new `pickup:ID` test command (first free slot, like the game's own pick-up);
- the items checks are now invariants that hold in either order (both items kept; weapon 7 exactly once,
  nothing duplicated or lost, same everywhere; a refused player is told when the host refused);
- the "told" check used to pass on the host's own log line; toasts are now written to the game log
  (`toast: ...`), so the check verifies that the message actually reached the refused player.

| Test | Category | Result |
|---|---|---|
| `exits_lossy` | Simulated | 11/11 |
| `exits2_lossy` | Simulated | 6/6 |
| `vote_lossy` | Simulated | 5/5 |
| `sdk_late_lossy` | Simulated | 9/9 |
| `items_lossy` | Simulated | 8/8 in 6 of 7 runs; the 1 failure is explained above (test assumption), 3/3 after the test fix |
| `items` (no loss) after the test fix | Verified locally | 8/8 |

## Milestone 10 — a bad connection: 20% loss, 100–200 ms (done)

`<name>_harsh` variants (`battle`, `dialog`, `story_susie`, `exits`). The checks look at snapshots taken a
fixed time after an action, so in the harsh variants every scripted wait is doubled (except in the
battle, where waits decide when a bar is pressed and therefore the damage). Every failure on the way
was read in the logs; none was a desync:
- `exits_harsh` first run: the third player's session setup finished so late that room follow placed it
  next to the host, who already stood at the exit, so "everyone is at the exit" was correct. The exits
  scenario now waits until that player is in place (also in the normal variant).
- `dialog_harsh` first runs: the cursor and the page close arrived 0.5–1 s after the snapshot (the
  cursor was right before the choice closed; the choice was applied everywhere).
- `battle_harsh` with doubled waits: later bar presses hit harder and killed the enemy in turn 1 — all
  three games agreed (HP −54 everywhere, same victory phase).

| Test | Category | Result |
|---|---|---|
| `story_susie_harsh` | Simulated | 16/16 |
| `dialog_harsh` | Simulated | 10/10 |
| `exits_harsh` | Simulated | 11/11 |
| `battle_harsh` | Simulated | 13/15: all outcomes the same in all three games (commands, enemy HP, turn 3, drop-out with auto-DEFEND, reconnect and catch-up, HP, TP); the 2 misses are snapshots taken before data arrived — one bar score shown 0 for a moment in one game (same HP everywhere a turn later) and the other players' SOULs appearing ~1.5 s into the enemy turn |
| `exits` (normal) with the scenario change | Verified locally | 11/11 |

Known limit (cosmetic): on a connection this bad, other players' SOULs show up late in the enemy turn.

## Playtest 2026-11-18 (two PCs over Steam) — fixed, verified locally

Diagnosis and per-issue results: `docs/PLAYTEST_2026-11-18.md`. Test infrastructure: `docs/TEST_INFRASTRUCTURE.md`.

| Test | Category | Result |
|---|---|---|
| sidecar self-tests (incl. friend order) | Headless | 11/11 |
| compile launcher + chapters 1–5 | Build | pass |
| playtest regressions (skip ×3, votes ×5, exits ×2, save points ×2, run-time door, dust pile, phantom) | Game / Simulated | all pass |
| broad regression (dialog, dialog2, vote, story_susie, story_lancer(+_lag), story_disconnect, core, lobby, battle, buster, items, ready, presence, repeat_text, follow_marker, legend, host_lost, collision, solo, sdk_demo, sdk_rooms, sdk_scene_offline, smoke ch2, deep ch2–ch5) | Game / Simulated | all pass (after test-script fixes) |
| all of it | Real two-PC | **Not tested** |

All game tests ran with minimized, unfocused windows at 30 FPS per instance.

## Unit tests for all layers (2026-11-19)

Details: `docs/TEST_INFRASTRUCTURE.md` ("Unit tests").

| Test | Category | Result |
|---|---|---|
| sidecar unit tests (`tests/sidecar`) | Headless | 45/45 |
| sidecar self-tests | Headless | 11/11 |
| Python unit tests (`tests/python`) | Headless | 32/32 |
| GML static checks (`tools/gml_lint.py`) | Headless | 0 findings (src/game + tests/gml) |
| GML unit tests, chapters 1–5 | Game (one minimized instance, no session) | 427/427 each |
| GML unit tests, chapter select | Game (one minimized instance) | 28/28 |
| compile launcher + chapters 1–5 | Build | pass |
| core, lobby, dialog, exits, story_susie after the changes below | Game | all pass |

Code changes that came with them: unit-test seams (send capture in `mp_link_send` / `mpl_send`, receive entry
points `mp_link_on_data` / `mpl_on_data`, `call` and `quit` in the lobby test driver); the chapter's friend-list
reader now reads the 0.8 status byte (it was unused there - the sidecar sends friends to the chapter select only);
the chapter-select hook calls `mpl_open()` inside try/catch like every chapter hook. Nothing here is multiplayer
verification: the GML tests simulate a session inside one game.

## Playtest 2026-11-20 — 0.9 development

Diagnosis: `docs/PLAYTEST_2026-11-20.md`. Ownership model (written first): `docs/AUTHORITY_MODEL.md`.
Order chosen: characters first (they change what every other test sees), then menus/UI, then liveness
(the base every "never wait forever" rule builds on), saves, puzzles, battles.

### Milestone 11 — characters: followers follow Kris, no doubles (items 1, 10)

- **Followers follow Kris.** Every chapter's `obj_caterpillarchara` End Step reads its leader from
  `obj_mainchara` / `global.facing`; three optional regex hooks route those reads through
  `mp_lead_x/y/facing`, which return the Kris player's puppet in this room when another player plays
  Kris (else exactly what the game read). The game's own per-sprite offsets and slide logic stay.
  When the leader changes, the followers' trail is laid again from the new leader (no retracing).
- **No doubles.** DeltaCoop hides things with `image_alpha` now (`mp_alpha_hide`), never `visible`: a
  scene's own `visible = 0` (follower → marker in `scr_markify_caterpillar`) is kept, so the follower no
  longer reappears next to the scene's marker. Story stand-ins of a played character outside scenes
  (`obj_npc_facing`, `obj_marker` wearing Susie/Ralsei/Noelle) are hidden while that player is in the
  room; objects that draw at a fixed alpha get a draw guard (`mp_ah_hidden`).
- Files: `scr_mp_chars.gml`, `common.hooks`, `scr_mp_test.gml` (dump: `fol[c]`, `sin[c]`, `lead`).

### Milestone 12 — menus and the HUD (items 3, 4, 5)

- **Susie's own armour** (item 4): optional regex hook in `obj_darkcontroller` Step lets the player who
  plays Susie take off Susie's armour ("nothing" entry only, session only); the game's refusal stays in
  single player and for anyone else.
- **Dialogue interrupts menus** (item 5): when a party dialogue (mirrored text due for our room) or the
  party's scene waits for this player, an open item/equipment menu is closed the way the game's own X
  closes it; C cannot reopen it while that lasts. Same rule in every game.
- **Labels and HUD** (item 3): name labels and the player list are not drawn while the game's own
  interface is up (text, choices, menus, save menu, shops, battle). Vote/exit panels stay.
- Files: `scr_mp_world.gml` (`mp_equip_own_off`), `scr_mp_dialog.gml` (`mp_menu_*`), `scr_mp_coop.gml`
  (`mp_game_ui_up`), `scr_mp_core.gml`, `common.hooks`.

Commit: `18ec9f6`.

### Milestone 13 — liveness and a host-led dialogue (item 9)

- **Heartbeat** (`scr_mp_live`, game message 51, 2/s unreliable; any game message counts). `online` only
  says a player's *sidecar* is connected — a frozen game behind it looked present forever (the sidecar
  keeps relaying its last state). `mp_present(pid)` (online + heard from within 4 s, 8 s grace after
  coming online) is now what every wait asks: the dialogue page barrier, vote counting, story-event
  completion, exit gathering, ready checks, battle command slots (a frozen owner's character DEFENDs),
  mod-scene completion. A frozen player keeps character and slot and is waited for again once its game
  answers. HUD: "not responding". Mod API events `player_unresponsive` / `player_responsive`.
- **Dialogue lead**: the Kris player while their game responds, otherwise the host; every game also
  accepts page turns and choices from the host (host authority).
- **Diverged scene copies** (guest log, story event 10): our own text that the lead demonstrably is not
  showing (its page reports name another, newer text) continues after 5 s instead of 20 s.

### Milestone 14 — save points (item 2)

- A guest's `scr_save` writes nothing (before, `scr_saveprocess` was blocked but `scr_save` still wrote
  the slot's name/LV/time into the guest's own `dr.ini`) and becomes a request; the host saves its world
  with the game's own `scr_save` when its game is free (not in a battle or a running scene; answered
  "not saved" after 60 s), answers the guest; duplicates are not queued twice, a request within 3 s of a
  save is answered with it.
- Everybody sees the save popup: the player's save menu is reported (open / cursor / saved / closed and
  what it shows); the others in the room get a read-only copy on screen that does not take their
  controls (they can keep walking — the earlier "the other player can move" rule stays true).
- A guest's own save menu shows what the host's save will contain (the shared world), not the guest's
  own file.
- Test change: `savepoint_guest`'s "the guest's own save is refused" now checks that no file appears in
  the guest's save area and that the host saved instead (it used to check a toast text).

| Test | Category | Result |
|---|---|---|
| `hang_dialog` (guest = Kris freezes 20 s in a real busy loop while the host's text is up: the host is told after ~4 s, turns its own pages, no 20 s fallback; the guest answers again, its mirror closes) | Verified locally | 8/8 |
| `save_popup` (host saves: the guest sees the popup with the host's cursor and "saved", keeps walking, the popup closes with the host's) | Verified locally | 8/8 |
| `save_guest_host` (guest saves: nothing written in the guest's save area, the host saves for it, the guest is told, the host sees the guest's popup) | Verified locally | 7/7 |
| `savepoint`, `savepoint_guest` (earlier rules + the stricter guest check) | Verified locally | 6/6, 8/8 |
| GML unit: liveness, lead fallback + host override, diverged copies, save requests/answers/expiry, popups | Game (unit) | in 578/578 (chapter 1) |

### Milestone 15 — puzzle props and puzzle completion (items 8, 11)

One mechanism for every puzzle object (`scr_mp_prop`, extensible with `mp_prop_define`, also for mods):
- **Actions**: Z on a registered prop (suits buttons, eye switches, the glow-tile starter) is applied at
  once and sent to the host (game message 52); the host applies it and passes it on in its order. A box
  push is shared when the box really starts moving (the game's own checks decide); others move their
  copy the same 8 px × 5 frames without taking anybody's controls.
- **Feet**: tiles that react to who stands on them (glow tiles, box tiles) are pressed in every game by
  the others' puppets too (Kris's collision box at their position).
- **State**: the host sends the registered state of the room's props (53) on change and every 2 s; the
  others take it (a prop this game moved in the last 1.5 s keeps its predicted value until the host's
  answer can arrive).
- **Completion** follows from the shared state: every game's own puzzle code sees the same suits / eyes /
  box positions and runs its own "solved" part; progression flags are shared world state.
- Puzzle presses are not treated as party scenes any more (guest log 02:43 / 02:46).
- Instances are matched by object + creation order in the room (the same in every game).

### Milestone 16 — battles: damage ownership, souls, bullets (items 6, 7)

- **Damage** (`scr_mp_bt09`): a hit is confirmed only by the game whose own soul was hit; it applies it
  (prediction) and reports the HP change as a delta with a sequence number (57). The host validates
  (shared battle, same battle id, a loss, the sender's own character or one nobody plays, not seen
  before), applies it — with the game's own "down" step — and sends the authoritative HP (58). In a
  shared battle guests no longer send HP as plain values (two games hitting unplayed Ralsei used to
  overwrite each other: a lost hit).
- **Remote souls**: sent every frame with a sequence number; rendered 50–150 ms behind the newest
  sample (adapting to measured jitter), interpolated, short extrapolation (≤ 60 ms), no sliding across
  teleports, hidden after 0.6 s of silence. Out-of-order and duplicate samples dropped.
- **Bullets**: the host sends its bullets (creation order, object, position, velocity; 10 Hz,
  unreliable); the others pull matching bullets towards the host's (only same order + same object,
  error 3–160 px). Aimed bullets thereby follow the host's aim in every game: one shared bullet field.
  Bullets that do not match are left to the local simulation.

| Test | Category | Result |
|---|---|---|
| `puzzle_props` (guest presses spade + swap and pushes a box: same suits and box position in the host's game; the guest's feet press a glow tile in the host's game; the host's press reaches the guest; no party scene from puzzle presses) | Verified locally | 8/8 (first run 6/8: the test's tile stood next to a chase enemy and the guest walked into a battle — moved) |
| `battle`, `battle_lossy` (3 players; damage now by reports: every report applied exactly once by the host — 4/4 and 2/2 for P2, 2/2 and 1/1 for P3 — same HP in all games) | Verified locally / Simulated | 15/15, 15/15 |
| `buster` | Verified locally | 4/4 |
| GML unit: prop keys/actions/host relay/state + prediction window, suits puzzle everywhere, feet on tiles, damage reports (duplicates, two hits on Ralsei, not-yours, heal-as-damage, other battle), no plain HP from guests in battle, soul interpolation / ordering / extrapolation / staleness / jitter | Game (unit) | 578/578 ch1, 554–555 ch2–5, 28/28 chapter select |
| Real two-PC | — | **Not tested** (real latency for souls and bullets especially) |

Known limits: glow-tile puzzles are pressed by every game from positions that arrive ~100 ms late, so a
two-player simultaneous press can be seen a moment apart (the host's state does not reconcile glow-tile
counters, whose side effects run inline). Bullet reconciliation covers bullets that inherit
`obj_bulletparent`. Chapter 2–5 puzzles are not yet registered (only chapter 1's objects).

Milestones 13–16 were developed together and share files (message dispatch, the unit-test file), so
they are one commit: `4d60be2`. Test runner (chapter scenarios in their chapters): `156cf70`. Protocol v9 and
docs: `2d36eb5`.

### Full suite after the 0.9 commits (2026-11-20)

`run_tests.py --suite full` (run `20261120_043514`) was stopped by Claude Code during `vote_timeout`
because the PC ran low on memory (not a test failure); the scenarios it had not reached were run
afterwards one at a time (`20261120_071634`). Together every scenario ran once on 0.9.

| Part | Result |
|---|---|
| headless (C# 45, self-tests 11, Python 35, lint, scenario table) + build of all chapters | OK (C# after the header test was moved to v9, see below) |
| GML unit, chapters 1–5 + chapter select | 578 / 554 / 555 / 554 / 554 / 28 — all pass |
| game + simulated scenarios that ran in the stopped run | 61 OK, 3 failed (below) |
| lobby, vote_timeout, vote_watcher, smoke ch2–5, deep ch2–5 (second part) | 11/11 OK |

The three failures:
1. **`story_disconnect` — a real regression from 0.9 (fixed, `c6e150d`).** The new "diverged copy" exit
   in the dialogue gate's safety valve returned before `mp_dlg_catch_up`, so a guest that missed the
   host's page turns while disconnected waited for its own player's Z instead of being moved on. The
   exit is removed (the catch-up already handles a diverged copy and logs "continuing this one here").
   New GML unit test of the catch-up. Re-run: 6/6, twice.
2. **`dialog_lossy` — a snapshot taken before one retransmit (test timing, `863306b`).** At 10% loss a
   lost choice-cursor message is resent after up to 1 s (Rto = 2.5 RTT); the observers' snapshots were
   taken ~0.7 s after Kris's arrow (run 1: C missed it, a re-run: B). The final choice was applied in
   every game. The `_lossy` variant now looks ~2 s later (still before Kris's Z); the assertion is
   unchanged. 10/10 twice; plain `dialog` 10/10.
3. **`battle_harsh` 14/15 — known snapshot timing at 20% loss (not changed).** Game C took its first
   battle snapshot ~2 s after joining, before the host's participant update naming B arrived
   (`parts=2`); every outcome check (commands, enemy HP, drop-out, catch-up, HP, TP) agreed. Earlier
   runs of this variant were 13/15 for the same reason (milestone 10).

The C# header test still expected version 8 in the packet header; it now expects 9 (the documented v9
bump, `c6e150d`).

### Milestone 17 — chapter 2 floor puzzles see the other players (roadmap 2)

Chapter 2's floor puzzles test the player in their own Step with `place_meeting(x, y, obj_mainchara)`
(84 there): the blue button, the keyboard-puzzle tiles, the city's mouse switches, the alley switch.
Optional chapter-2 regex hooks replace exactly that call with `mp_feet_meeting(x, y)` (scr_mp_prop): the
local player, or a visible remote puppet whose Kris collision box overlaps the instance. Outside a
session only the local player counts (vanilla). The follower loops and other `place_meeting` calls in
those objects (markers, actors, Noelle) are untouched. Test driver: `standon:OBJ`.

| Test | Category | Result |
|---|---|---|
| `puzzle_ch2` (chapter 2: the guest stands on a blue button, the host 210 px away; host's button 0 → 1) | Verified locally | 6/6; **with the remote check planted out: 5/6** (the host's button stays up) |
| `deep@ch2`, `puzzle_props` (regression) | Verified locally | 12/12, 8/8 |
| GML unit: nobody / another player / hidden puppet / before the first position / elsewhere / no session | Game (unit) | ch1 589/589 (glow tile), ch2 565/565 (blue button) |
| Real two-PC | — | **Not tested** |

Limits: each game evaluates the feet itself (positions arrive ~100 ms late), so these puzzles are
consistent but not host-authoritative; a puzzle whose result depends on the exact order of quick steps
(the keyboard puzzle's typed word) could differ between games on a bad connection. The host-state
reconciliation of milestone 15 covers chapter 1's objects only. Commit: `626b4d3`.

### Milestone 18 — scene-copy diagnostics (roadmap 5)

When a scene copy ends, the log now names the shared values that were held while it ran:
`scene over here: applying 2 held state updates from the host (snapshot, char[1]=2)`. A copy that takes
another branch than the owner's usually read one of these before it arrived (playtest 2026-11-20,
story event 10). Next two-PC playtest logs will show which values decide it. GML unit test (named values,
snapshots, item changes, truncated data); story_disconnect 6/6, story_susie 17/17. Commit: `a99368f`.

### Test-runner safety fix (found while testing, 2026-11-20)

The player's installed sidecar was still running (game port 27060) when the first new scenario ran. The
test host's sidecar could not bind 27060 and exited; test game A then talked to the **player's real
sidecar (Steam backend)** and ran its scenario script against it (host, pick, start, game messages).
That sidecar's log shows it was still a guest in the playtest lobby with the host already lost: each
test game became "P2 as Susie" there, its host/start commands were refused, and with no reachable host
its messages had nowhere to go; no save or settings file was written. Changes: test game ports are 27160+ (never 27060), the
runner refuses to start when a test port is busy and stops when a test sidecar exits at start;
`lobby_shot.py` and `steam_check.py` no longer kill processes by image name (they would have closed a
player's own game or sidecar). New Python tests guard all of it.

| Test | Category | Result |
|---|---|---|
| `follow_kris` (guest = Susie: Ralsei trails the Kris puppet, not the guest's Susie; host: Ralsei trails Kris) | Verified locally | 13/13 |
| `follow_kris_guest` (roles swapped: guest = Kris) | Verified locally | 13/13 |
| `standin_npc` (Susie's stand-in hidden in both games while Susie's player is here, shown after she left; Ralsei's kept) | Verified locally | 5/5 |
| `equip_susie` (Susie's player takes off her armour in the original EQUIP; the bag and the host agree) | Verified locally | 7/7 |
| `menu_interrupt` (Kris in EQUIP; the guest's dialogue closes the menu, is mirrored, Kris turns the page, no 20 s fallback) | Verified locally | 6/6 |
| GML unit: alpha hiding, leader selection + trail reset, stand-ins, own armour, menu interrupt + gate | Game (unit) | 472/472 per chapter (was 427) |
| Python: test ports, busy-port check, no image-name kills in any tool | Headless | 34/34 |
| Real two-PC | — | **Not tested** |

## Regression of the development branch (after milestone 10)

The full suite was started one scenario at a time (`builds/regression_dev.txt`). Claude Code stopped
the run during `story_disconnect` because the PC ran critically low on memory (not a test failure);
it was not restarted.

| Scenario | Category | Result |
|---|---|---|
| core, lobby, solo, collision, battle, buster, ready, dialog2, exits2, presence, repeat_text, follow_marker, legend, story_lancer | Verified locally | all OK (16 of 16 that ran) |
| host_lost, story_lancer_lag | Simulated | OK |
| story_disconnect, control_lancer_solo, visual, repro_lancer, smoke ch2–5 | Not yet run on this branch | (run stopped: low memory) |

Recently re-run on this branch in the milestones above: dialog, vote, items, exits, story_susie, the
`_lossy` / `_harsh` variants, deep ch2–5, all sdk_* scenarios.

Packaging: `tools/build_package.py` now writes test builds to `builds/package_dev` (or `--out DIR`) and
only writes the release folder `builds/package` with `--release`, so the 0.7.1 release cannot be
overwritten by accident. No development package has been built yet.

## Continued development after 0.9.0-dev (brief of 2026-11-20, afternoon)

Priorities given: host correction for chapter 2 floor puzzles, the same for chapters 3-5 (investigate
first), chapter 2 battles (yellow SOUL, Noelle), aimed bullets at the nearest heart, scene-copy branches,
cutscene actors. Not before the rest is reliable: local co-op, host migration. The 0.9.0-dev package in
`builds/package_dev_0.9.0` stays as built (nothing below is in it).

### Milestone 19 — host authority for chapter 2's floor puzzles

Investigated (decompiled chapter 2, read-only): the blue button and the city's mouse switches **latch**
(stay pressed; the button's alarm then moves a force field, the third mouse switch counts a score); the
alley switch is momentary (two must be held at once; its result is the shared `flag[383]`); the keyboard
puzzle's tiles call the controller's letter event, which builds the word and runs a fail (freeze, Kris
thrown back to the start) or win sequence.

- `mp_prop_define` gains `latch` and `idle` (missing options get defaults). A latch that turns on in any
  game is reported through the host (action `feet`, game message 52); every other game replays it as a
  **forced feet contact** (`mp_feet_force`, 1 s), so the object's own Step presses it and runs its own
  effects — the value is never simply copied (that would skip the force field / the score). The host's
  state (53) never releases a latch and replays a press a game missed. A replay is not reported again.
- Keyboard puzzle: in a session only the **host's game types** (everybody's feet count there, milestone
  17) and it sends each letter (`kbd`) in order; the guests' controllers type the host's letters with
  their own letter event. A guest cannot type through the host (refused). Alone: the game's own call.
  `idle: "con"`: the host's word is only taken while the controller's own fail/win sequence is not running.

| Test | Category | Result |
|---|---|---|
| `puzzle_ch2_latch` (a press only the guest's game saw: reported; the host's own button presses itself; nobody stands on it) | Verified locally | 7/7 |
| `puzzle_ch2_keyboard` (room_dw_cyber_keyboard_puzzle_1: the guest walks A-P-P-L-E; host sends 5 letters, the guest takes those 5; both games show APPLE and won=1) | Verified locally | 7/7, twice; **with guest-side typing planted back in: 3/7** |
| `puzzle_ch2`, `puzzle_props`, `deep@ch2` (regression) | Verified locally | 6/6, 8/8, 12/12 |
| GML unit: defaults, latch report / replay / no release / not re-reported / host relay, idle, keyboard (guest types nothing and sends nothing, takes the host's letter, host types + sends, guest letter refused, vanilla alone) | Game (unit) | all pass, chapters 1-5 + chapter select |
| Real two-PC | — | **Not tested** |

Limits: a letter typed by the guest's own feet appears in the guest's word one round trip later (the
tile's sound and press are immediate). A quick tap the host's game never saw (the guest's puppet arrives
~100 ms late) is not typed anywhere — consistent, but the guest must step again. Commit: `3d4de79`.

### Milestone 20 — chapters 3-5 floor puzzles

Investigated: chapters 3-5 were decompiled from the backups into `research_dump/ch3_orig`..`ch5_orig`
(git-ignored, read-only use). Objects that test the player in their own Step, sorted out:
- **Chapter 4-5 `obj_floorswitch`** (the common floor switch): pressed by the player (and actors,
  followers, in chapter 5 held items/enemies); `pushonce` switches latch and set `global.flag[globalflag]`
  (shared world state), the others are momentary. → feet hook (everybody's feet) + `latch` with the new
  `latch_when: "pushonce"` (a momentary switch is never forced or replayed).
- **Chapter 5 `obj_floorspike`**: rises again when its switch is up and nobody stands on it → feet hook (it
  does not close under another player).
- **Chapter 3 `obj_dw_ch3_teevie_keyboard_tile`**: the tiles of a quiz *scene*; the first tile stepped on
  answers. In a guest's game the guest's own player would answer (another answer than Kris's game). →
  `mp_feet_kris`: only the Kris player's feet count, in every game (nobody plays Kris: the host's).
- Left local on purpose: chapter 4's `obj_floorSwitcher` (which floor layer a player walks on: personal),
  conveyor belts (move the local player), camera / stealth / chase objects (scene and enemy logic, not
  puzzles), room controllers (`obj_ch4_DCA*`, `obj_ch5_LW*`…: story triggers, already handled by the
  story-event system).

| Test | Category | Result |
|---|---|---|
| `puzzle_floorswitch` ch4 and ch5 (momentary: down in the host's game while the guest stands on it, up when it leaves; a one-time press only the guest's game saw is replayed by the host's own Step; only that one is reported) | Verified locally | 7/7, 7/7 (first runs 6/7: the test's own sync flags were already set by chapter 4-5's world state — the script now clears them first) |
| GML unit: latch_when (momentary not reported / forced / replayed; one-time reported), mp_feet_kris (Ralsei's player no answer, Kris's player answers, Kris absent, no Kris player = host, Kris's own game ignores the others, alone vanilla) | Game (unit) | ch1 623, ch2 607, ch3 600, ch4 592, ch5 592, chapter select 28 — all pass |
| Chapter 3 quiz in its scene | — | **Not run** (needs the story position of the quiz; unit-tested only) |
| Real two-PC | — | **Not tested** |

Commit: `3ce38e9`.

### Milestone 21 — chapter 2 battle with Noelle (item 3, first part)

A guest playing Noelle had never been tested in a battle. `battle_noelle` (chapter 2, encounter 67): Kris
(host) FIGHTs, Noelle (guest) opens MAGIC and casts IceShock (her third spell) on the enemy.
First runs found two test-script issues, no game bug: TP is reset when a battle starts (the script set it
before), and the spell's text ("* Noelle cast ICESHOCK!") waits for a Z — in a shared battle that is the
dialogue lead's (Kris's) Z, as for every battle text.

| Test | Category | Result |
|---|---|---|
| `battle_noelle` (same commands 1,2 / TP 250 → 210 → 217 / enemy HP 240 → 43 / party HP after the enemy turn in both games; the spell text waits for Kris's Z) | Verified locally | 10/10 |
| Real two-PC | — | **Not tested** |

No game-code change was needed: the owner-routed menu input already covers the spell list and targeting.
Not covered: SnowGrave (another route), Noelle's other spells, Noelle with three or four players. Commit: `b4a889d`.

### Milestone 22 — the yellow SOUL (item 3, second part)

Investigated: in chapter 2 the SOUL turns yellow only in the Spamton NEO fight (`scr_heartcolor`); Z
shoots `obj_yheart_shot` (charged: a big shot), which destroys destroyable bullets and hits the boss's
parts (about 20 objects react to it). Before: every player shot only in their own game — the other games
never saw the shots, so bullets and boss damage differed.

- Each game sends the shots its own heart fires (game message 60, reliable; position relative to the
  view, size, speed, damage, charged or not). The other games run the same shot from the same place,
  marked as remote (never sent back). Every game then destroys the same bullets and hits the same boss
  parts — as the attacks of shared battles already run in every game; the host's checkpoint keeps the
  enemy HP the same.
- The game's own limit of 3 shots on screen counts only our shots (chapter 2 hook on `obj_heart`'s Step),
  so other players' shots do not stop anyone from shooting.

| Test | Category | Result |
|---|---|---|
| `battle_yellow` (chapter 2, normal battle with the SOUL forced yellow in the enemy turn; both players shoot: each game sent 6 shots and ran the other's 6; turn 2 reached; no errors) | Verified locally | 8/8 |
| GML unit: our shot sent once with its values, the other player's shot runs here at their place, not sent back, not counted against our limit, another battle's shot dropped | Game (unit) | ch2 617/617 |
| The Spamton NEO fight itself | — | **Not run** (a secret boss: needs its story setup; its bullets, boss parts and the yellow mode together are untested) |
| Real two-PC | — | **Not tested** (shot latency: a remote shot starts ~1 round trip late, at the right place) |

Limits: a remote shot is created where the shooter's heart was when it fired, one round trip later, so
it can hit a bullet that already moved on in that game. In Spamton NEO's fight a remote shot's Create
event can mark the boss's "big shot used" in the receiving game (its own Create code); not observed,
not tested.


### Milestone 23 — aimed bullets aim at the nearest player's SOUL (item 4)

Investigated: bullets aim with `point_direction(..., obj_heart.x [+c], obj_heart.y [+c])` or
`move_towards_point(obj_heart.x [+c], obj_heart.y [+c], speed)` — `obj_heart` is the SOUL of the game
running the bullet. The host's bullets are the shared ones (snapshots, message 59), so before this every
aimed bullet chased the **host's** SOUL in every game; the guests were never aimed at.

- `tools/gen_aim_hooks.py` generates `src/game/common/aim.hooks` from the decompiled chapters: 136
  optional regex hooks (ch1 15, ch2 44, ch3 27, ch4 28, ch5 22 code entries) that rewrite exactly those two
  forms to `mp_aim_x()` / `mp_aim_y()`; every other use of the SOUL's position (graze, collisions, limits)
  is untouched. A Python test checks the file is generated, all hooks optional, and current.
- `mp_aim_choose` picks the nearest SOUL to the bullet among ours and the other players' (interpolated
  remote souls; only players present, online and seen within 0.6 s; ties: the lower player id, so every
  game picks the same). Cached per bullet per frame, so x and y name the same SOUL. Outside a shared
  enemy turn: the game's own `obj_heart` (vanilla).

| Test | Category | Result |
|---|---|---|
| GML unit: next to ours / P2's / P3's SOUL, a stale SOUL, an offline player, a tie, no other SOULs | Game (unit) | pass (ch1 631, ch2 624) |
| `battle` (3 players, chapter 1): all 15 checks; the host's bullets aimed at another player's SOUL 11 times | Verified locally | 15/15 |
| `battle_lossy`, `buster`, `deep@ch2`, `battle_yellow` | Verified locally / Simulated | 15/15 (one run 14/15: a TP snapshot taken before a delayed graze report, the values agreed afterwards; re-run 15/15), 4/4, 12/12, 8/8 |
| Real two-PC | — | **Not tested** (a remote SOUL is aimed at where it was ~100 ms ago) |

Limits: when a bullet maker aims a bullet it creates (`bul.direction = point_direction(bul.x, ...)`), the
nearest SOUL is chosen from the maker's position. Bullets that home every frame re-choose every frame.
Commit: `076e7a8`.

### Milestone 24 — the cause of story event 10 found and fixed (item 5)

Investigated with the playtest's guest log (read-only copy) and the game's English text file (read-only):
the two games were not in "different branches of the same text" — they were in **different scenes**.
The host's screenshot line ("Fine! If you're gonna be a WIMP...") belongs to `obj_darkdoor` (the closet,
room 32); the guest's ("Nah, I get it.") to `obj_schoollobbycutscene` (the school lobby, room 29). The lobby
scene has Susie chase Kris and **counts how much the player runs** (`obj_mainchara.px > 3`, `py < -3`)
to pick its text ("Hey, you walk pretty fast." or "God, can you walk any slower..."), and waits for the
player to reach two positions. In the guest's game `obj_mainchara` is the guest's own character, standing
still: the guest's copy took the slow branch and then waited for its own player to walk there — the host
moved on through two rooms. The held state updates were not the cause.

- `mp_kris_inst` / `mp_kris_x/y/px/py` (scr_mp_chars): the Kris player's puppet — also during a scene,
  unlike the followers' leader — with its per-frame movement (`mp_dx/mp_dy`, recorded by the puppet's own
  step). Chapter 1 hooks: the lobby chase's speed reads and its two trigger positions, the closet scene's
  and the Thrash follower's speed reads. The lobby's room-edge checks (they stop each player at the edge)
  stay local.
- Test driver: `until:var:OBJ:VAR:VALUE` (a scene's own state), `autoz:N` (press Z on every finished page
  for N frames, across texts).

| Test | Category | Result |
|---|---|---|
| `story_lobby_chase` (the real scene: plot 3, the lobby; the host's Kris runs through the chase, the guest stands still; both games show "Hey, you walk pretty fast.") | Verified locally | 7/7; **with the hooks removed: 5/7** — the guest's copy never gets past the chase and logs "the Kris player is showing another text", the playtest's symptom |
| GML unit: Kris's puppet in a guest's game, its position and speed, not the guest's own; not here / we are Kris / alone: vanilla | Game (unit) | ch1 640/640 |
| Real two-PC | — | **Not tested** |

| Regression after the change (the puppet now records its movement) | Game (unit) / Verified locally | GML unit ch2 633, ch3 617, ch4/5 609, chapter select 28 — all pass; `follow_kris` 13/13. **Not run:** `follow_kris_guest`, `story_susie`, `story_disconnect`, `dialog`, `collision` — Claude Code stopped the run for low memory (~3.5 GB free); not restarted  — **run later (milestone 33): all pass** |

The scene's pages each wait up to ~2 s for the other game's copy to show them (the page barrier); the
whole lobby scene takes ~90 s with two games on one PC.

Remaining for item 5: other scenes that read the local player's position or speed for their own logic
(not only for followers). Chapter 1 has three that read the speed (all three hooked now); scenes that
wait for the player to reach a place are many more (`obj_mainchara.x >= ...` in scene objects) — a
systematic pass over them is the next step. The held-value log line stays for diagnostics.

## Multiplayer improvements brief (2026-11-20, evening) — 0.10 development

Ten tasks (ready-up, stores, names, F3 debug, team characters, spectator camera, battle arena, duplicate
projectiles, fight locations, save selection). Each milestone below names the root cause found in the code
and how it was tested. "Verified locally" = real game instances on one PC over the loopback sidecar; nothing
here has been tested between two computers over Steam. Scenarios: `tools/coop_scenarios10.py`; GML unit
tests: `tests/gml/common/gml_GlobalScript_scr_mp_unit10.gml`.

### Milestone 25 — battle ready-up asks only the fighters (task 1)

Root cause: the host's ready check (`mp_ready_step`, scr_mp_exit) waited for **every present member**; a
battle's check (`mp_bt_hold_do`) used it unchanged, so Susie's player blocked a battle Susie is not in.
- `mp_ready_begin(key, label, who)`: an optional `who(pid)` the host evaluates every frame; checks without it
  still ask everybody (mods' own checks unchanged). The state message lists only the players asked; a player
  who is not asked keeps their keys (Z is not taken as a confirmation) and sees "waiting for the fighters".
- `mp_bt_participant(pid)` decides from the **host's party** (`global.char[]`, the authoritative world), not
  from who is connected: the Kris player always; another player while their character is in the party;
  nobody plays Kris → the host is asked (it decides for Kris).

| Test | Category | Result |
|---|---|---|
| GML unit: Susie not in the party, online, never ready → done once Kris and Ralsei are; Susie in the party → waited for; a check without `who` → everybody; nobody plays Kris → the host; a guest not asked keeps its Z | Game (unit) | ch1 674/674 (the existing ready test's fixture now carries the member list the host really sends; its assertions are unchanged) |
| `ready_fighters` (3 players, party Kris + Ralsei; Susie's player online and pressing Z): the check lists 1,3 in all games, Susie's Z is no confirmation, no battle before Ralsei's player is ready, then the battle starts in all three | Verified locally | 7/7 |
| `ready` (everyone in the fight, unchanged scenario) | Verified locally | 6/6 |
| Real two-PC | — | **Not tested** |

### Milestone 26 — only Kris shops (task 2)

Root cause: a store room (obj_shop1, …) has no player object, so the **pre-game rule** applied there: the
host's keys were replayed into every game's store and every game bought for itself (with a guest as Kris the
host still drove everybody's store). Vending machines (chapters 3-5, `obj_shop_vending`, checked in the
overworld) could be opened by anyone.
- New `scr_mp_shop.gml`: the shopper is the Kris player (the host while Kris's game does not respond — the
  dialogue's authority). Only the shopper's store takes keys; in the other games the store is frozen with a
  note ("Kris is shopping for the party"), nothing is replayed into it, so a purchase happens in one game.
  Money, items and equipment reach the others through the shared world's compare-and-swap changes.
- `scr_interact` hook: another player checking a vending machine is refused ("Only Kris can shop here").
- Side fix: the "game interface is up" test treated a vending machine merely standing in the room as an open
  store (names and the player list were hidden in such rooms); now only one in use.
- Single player and a session without a store: unchanged.

| Test | Category | Result |
|---|---|---|
| GML unit: store open / not, the shopper's keys kept, others' taken, vending refused for Susie's player and allowed for Kris's, Kris offline → host, no session → nothing refused | Game (unit) | pass |
| `shop` (chapter 1's `room_shop1`): host Kris buys (500 → 460); Susie's player presses ↓ Z Z in their store — it stays at menu 0:0; nothing replayed; the guest's money becomes 460 through the world | Verified locally | 9/9; **with the gate disabled: 6/9** (the guest's store moves) |
| Real two-PC | — | **Not tested** |

Not done: the other players see their own (frozen) store, not the shopper's cursor; entering a store room
still goes through the normal exit gathering (anyone may propose the door, everybody confirms).

### Milestone 27 — player names stay inside the picture (task 3)

Measured in the runtime (`names_bars`, window 1280×600): the GUI layer is 640×480 and GameMaker letterboxes it
with the game's picture; anything drawn at GUI coordinates outside 0..640 × 0..480 lands on the black bars.
Root cause: a name was drawn for **every** puppet in the room, also for players outside the camera's view —
at negative / too large GUI coordinates, i.e. on the bars (planted old behaviour: the guest's name at x = −90).
- `mp_game_rect` / `mp_game_rect_gui`: the picture on the GUI layer for both cases (a GUI layer of its own
  size: the whole layer; a GUI layer spanning the window: the centred picture at `window_scale`).
- `mp_world_to_gui`: names of players outside the view are not drawn; a name near the edge is moved inside;
  the text size follows the picture, not the window.
- Test driver: `winsize:W:H` (a window of another aspect ratio); dump fields `gui`, `win`, `pic`, `lblN`.

| Test | Category | Result |
|---|---|---|
| GML unit: 16:9 and 5:4 fullscreen rectangles, a GUI layer of its own size, view centre/corner, players left / right / below the view | Game (unit) | pass |
| `names_bars` (normal windows; the host's window 1280×600): the name inside the picture; the guest moved 410 px away in the same room → no name | Verified locally | 6/6; **old behaviour planted: 5/6** (name at x = −90) |
| Real fullscreen on a 16:9 monitor | — | **Not tested** (a test run must not take over the screen) |

### Milestone 28 — the lobby is the single source of truth for the save (task 10)

How saves worked (read from the code and the decompiled chapters): the lobby lists the **host's** files of
the chosen chapter plus "New Game" (slot −1). At boot the host loads the lobby's file through the game's own
`scr_load` (`mp_host_autoload`); a guest asks the host for its world (snapshot, message 2) — answered only once
the host's game has a player — applies it and follows the host's room. `scr_load` starts with `scr_gamestart`
and overwrites every global from the file.

Root cause: with **New Game** nothing was loaded, so every game went on to the chapter's own file menu
(`DEVICE_MENU`). There, the pre-game rule replays the host's keys into the guests' menus — which list the
guests' **own** files. The host's "continue" became, in the guest's game, a load of the guest's own file in the
same slot; its progression then flowed into the session as changes. Reproduced (old behaviour planted): the
guest's plot/gold went 0 → 77/999 (its own file) at the moment the host pressed Z, before the host's values
arrived.
- Guests (multiplayer only): the file menu is frozen behind a panel ("The host is starting the game — Save:
  New Game (chosen in the lobby) — Your own save files are not used"), also before the link reports the session
  active; `scr_load`, `scr_load_chapter1..4` and `scr_load_prev_chapter_file` refuse and ask the host for its
  world at once (a guest never reads its own file — also after a game over). The guest leaves the menu only by
  following the host, with the host's world.
- Host: a lobby file still loads at boot (the menu never shows). New Game: the host's menu refuses to continue
  an existing file of this chapter (the game's own error sound + a note); starting a new file, or from the
  previous chapter's completion save (chapters 2-5), works. A file other than the lobby's is refused.
- Single player / no lobby session: the menu and `scr_load` are unchanged (unit-tested).
- Test tooling: `coop_test.py` can give the guest its own save (`guest_save`) and records its SHA-256;
  `{CH}` in scenario scripts; test driver `gwatch:NAME` (logs every change of a global) and `skipintro`
  (chapter 5's logo intro waits for its music's position, which does not advance in the test copies).

| Test | Category | Result |
|---|---|---|
| GML unit: no session → untouched; host New Game → existing refused, empty allowed; host file 2 → only file 2; guest → menu frozen (also while joining), every load refused, world asked again at once | Game (unit) | pass, all chapters: ch1 689, ch2 682, ch3 666, ch4 658, ch5 658; chapter select 28 |
| `lobby_newgame` (full flow from the chapter select; host has file 1 = plot 42 / gold 321 but picks New Game; guest has its own file 1 = plot 77 / gold 999; both press Z in the file menu; the host's game then gets a player — **a warp with plot 5 / gold 7 stands in for naming a new file**) | Verified locally | **10/10 in chapters 1, 2, 3, 4 and 5**: host's continue refused, guest's 77/999 never appeared (watched every frame), guest stayed in the menu until the host had a player, then plot 5 / gold 7 in both games, same room, the guest's file byte-identical |
| The same with the old behaviour planted | Verified locally | 7/10 — the guest loaded its own file (0 → 77/999) |
| `lobby` (lobby file → the host's autoload, unchanged path) | Verified locally | 11/11 |
| Real two-PC | — | **Not tested** |

Not covered by a test: the host actually naming a new file (chapter 1's name entry) — the scenario replaces it
with a warp; a guest's game over in a session (the refused load asks for the host's world; not run).
Deviation from the brief: the host still sees its own file menu with New Game (to name / place the new file or
import the previous chapter's completion save); it can no longer continue a different file there.

### Milestone 29 — bullets have identities; no doubled projectiles on guests (task 8)

How projectiles work (0.9): every game simulates the enemy turn itself from the shared seed (prediction); the
host sends where its bullets are (message 59, 10 Hz, unreliable) and the guests pull their bullets towards the
host's. Guests never create a bullet from a message. Yellow SOUL shots (message 60) are the one projectile
created from messages.

Root cause found in the code: the host's bullet *i* was matched to the guest's *i*-th bullet in its instance
list. A bullet that hits the guest's own SOUL is destroyed only in the guest's game (and some bullet objects —
chapter 2's `obj_viro_poison_effect` — are created only there); every later index shifted and each following
guest bullet was pulled onto the host's position of a *different* bullet: two copies of one bullet on the guest's
screen, a gap elsewhere. Snapshots had no order: a delayed one could pull bullets back. A repeated yellow-shot
message would have run the shot twice.
- Identity = (object, the n-th bullet of that object created this turn), given in every game the same way
  (each frame the new bullets in instance-id order = creation order; numbered per object so local-only effects
  do not shift the others — the first version counted all objects together and `bullets_dup_ch2` showed the
  poison effects shifting it). The snapshot carries identities, a sequence number (older, repeated or
  out-of-order snapshots are dropped, another turn's too) and the newest identity per object.
- Cleanup: a guest bullet the host no longer has (identity not newer than the host's newest, missing from two
  complete snapshots — it hit the host's SOUL) is removed; a snapshot with over 60 bullets (incomplete)
  removes nothing; bullets are still never created from a snapshot.
- Yellow shots carry a per-sender sequence number; the same shot twice runs once.
- Test driver: `killbullet` (a bullet destroyed in this game only), dump fields `bn`, `bstack` (same-kind
  pairs on top of each other), `bkinds`, `bgone`, `bstale`, `bfar` (corrections of 20–160 px, diagnostics).

| Test | Category | Result |
|---|---|---|
| GML unit: identities in creation order and per object; bullet 2 lost on the guest → bullet 3 follows the host's bullet 3 (not 2's place), nothing stacked; repeated / older / other-turn snapshots dropped; never creates; missing once → kept, twice → removed; newer than the host's newest → kept; incomplete → nothing removed; a new turn restarts; a yellow shot delivered twice runs once | Game (unit) | pass (ch1 705, ch2 700) |
| `bullets_dup` (ch1, encounter 4) and `bullets_dup_ch2` (ch2, encounter 67): two bullets destroyed in the guest's game only during the enemy turn; no same-kind pair on top of each other on the guest; corrections still applied | Verified locally | 6/6 each |
| The same scenarios with the old matching planted | Verified locally | also pass — these encounters' patterns are too sparse for two copies to land on each other; the count of big corrections (diagnostic) was ch2 [0, 1, 13, 17, 17] with the old matching vs [0, 6, 6, 8, 10] and [0, 0, 0, 0, 4] with identities, ch1 [0, 1, 3, 3, 3] vs [0, 0, 3, 3, 3] — aimed needles also differ legitimately, so this is not a pass/fail measure. **The real-instance runs show no regression; the fix itself is proven by the unit test only.** |
| `yshot` with duplicated messages | Game (unit) | pass (chapter 2) |
| Real two-PC | — | **Not tested** |

Messages 59 and 60 changed layout: 0.9 and 0.10 games cannot share a battle (the protocol version is raised
with the package build).

### Milestone 30 — the host starts every fight; arenas open together; the fight's room (tasks 7, 9)

How battles started (0.9): whoever's game began a battle told the host (BT-START, 31); the host gave it an id and
a seed (BT-GO, 32); the other games joined through the touched enemy's own event or `obj_encounterbasic`.
Root causes:
- A guest that touched an enemy started the fight **in its own game at once** — no battle id, no seed — and only
  then asked the host; when the host was already in another fight, the guest adopted that fight's id and seed for
  a *different* encounter (incompatible battle state).
- Nothing synchronised the start: each game went into its arena as soon as its own transition ended, the
  touching game first (the "client enters the arena before the host" report).
- A GO for a fight in another room was dropped after 15 s ("could not join"): that player's character just
  defended.
Changes (scr_mp_battle):
- A guest's touch only asks the host (`mp_bt_touch` returns true, the enemy's event is skipped; asked again at
  most every 2 s while touching). The fight starts in every game — the toucher's too — from the host's GO, through
  the same enemy's own event (`remote start`). If the host does not answer (lost or not responding for 5 s) the
  game's own event runs (never a softlock).
- **BEGIN (new message 61, host → all, reliable, logged for catch-up):** every game's arena waits at the existing
  hold point of `obj_encounterbasic` (just before the battle box) until it has the host's battle (GO) **and** the
  host's BEGIN for it. The host sends BEGIN once every present *fighter's* game has joined (`mp_bt_participant`:
  players whose character is not in the fight are not waited for) or after 4 s. A guest without BEGIN goes on after
  8 s (logged). A BEGIN for another battle, from a guest, or repeated is ignored.
- A fighter whose game is in another room when the GO arrives goes to the fight's room (room follow, at the host's
  position) and joins there.

| Test | Category | Result |
|---|---|---|
| GML unit: touch (single player / host start at once; guest asks once per 2 s and does not start; the GO's remote start runs the event), the arena's wait (no id; id without BEGIN; BEGIN for another battle; from a guest; twice; 8 s fallback), the host's BEGIN (not before Susie's game joined, Ralsei not a fighter not waited for, once, 4 s fallback), a fight in another room → follow | Game (unit) | pass (ch1 735, ch2 730) |
| `battle_guest_touch` (the guest walks into a chase enemy): the guest asks, never starts by itself; the host defines the battle "started by P2"; both join; BEGIN once both are in; same id and seed; both in the battle | Verified locally | 9/9; **old behaviour planted: 6/9** |
| Regression: `battle` 15/15, `buster`, `ready`, `ready_fighters`, `deep@ch2`, `battle_yellow@ch2` pass; `battle_noelle@ch2` 10/10 on the second run (first run: TP check — each game sets TP 250 from its own script at a different moment, test setup); `battle_lossy` 15/15 on the second run (first run: the TP check that already failed once in 0.9, a graze report arriving after the snapshot) | Verified locally / Simulated | as stated |
| A fight in another room (real instances) | — | **Not run** (the party moves together, so a guest is only in another room while a scene or a menu holds it; unit-tested only) |
| Real two-PC | — | **Not tested** |

### Milestone 31 — the watching player's camera follows Kris smoothly (task 6)

A player whose character is not in the story watches; the game's camera follows their (invisible) player object,
which DeltaCoop moves to Kris every frame. Root cause: it was set to Kris's **raw last report** (`mp_pst_get`),
which arrives irregularly on a real connection — the anchor stood still, then jumped. Kris's puppet in the same
room is already interpolated (the sidecar's feed + the puppet's ease) but was not used.
- `mp_spec_follow`: follow Kris's puppet exactly when it is here; otherwise ease towards the last report (35% a
  frame); snap on a jump over 120 px, a room change or a change of the followed player (a door or teleport is not
  smoothed into a slide). `mp_spec_target` / `mp_spec_step_to` are separately unit-tested.
- Test driver: `track:N` (our player's x every frame for N frames, logged as TRACK).

| Test | Category | Result |
|---|---|---|
| GML unit: puppet followed exactly, report eased 35%, near enough → there, jump / room / player change → snap, target from the puppet, else the report in this room, none in another room | Game (unit) | pass |
| `spec_camera` (Susie's player watches, Kris walks right and back; 200 frames tracked) | Verified locally | 5/5 — moving on every frame while Kris walks (≤ 1 single still frame), largest step 6.5–9 px. On loopback the old behaviour passes too (the feed is smooth there) |
| `spec_camera_lag` (the same, 100 ms latency + 100 ms jitter, 20% loss) | Simulated | 5/5; **old behaviour planted: 4/5 — steps up to 18.7 px a frame (jumps); new: at most 9 px** |
| Real two-PC | — | **Not tested** |

### Milestone 32 — F3 debug overlay and key combinations (task 4)

New `scr_mp_debug.gml`. F3 alone toggles the information (on release, Minecraft-style); while F3 is held:
Q the list of combinations, B hitboxes (our player, the other players' puppets with the shared Kris box, followers,
NPC-like objects), N noclip, H labels (players with status and position, puzzle props by key, NPCs), P warp to Kris,
O Omega-Warp. Works in single player too (warps say "not in a multiplayer game").
- **Information shown is measured, never made up.** FPS (real / drawn), TPS (steps counted per second / the game
  speed), chapter, room, position, facing, plot, interact, party, session (role, world, watching), battle and scene
  state, each other player (present / not responding / offline, room, link). From the helper (new sidecar → game
  message **0x89 DIAG**, once a second): RTT (`CoopSession`'s measured round trip; −1 → "N/A"), backend, the local
  Steam ID, and per player the link as Steam reports it (`ISteamNetworking.GetP2PSessionState`: active / connecting,
  **Steam relay or direct**, bytes queued, session error; other clients: "through the host"; the UDP backend: "N/A
  (UDP backend, no Steam)"). **Relay location: N/A** — the classic P2P API in use does not expose it. A report older
  than 3 s shows N/A. IP addresses are never shown.
- **Noclip** moves only this game's own player (the game gets no direction keys, so its wall checks do nothing; the
  position is sent to the others as always); only while free to walk.
- **F3 + P:** to Kris (same room: placed; another room: the room follow). **F3 + O (Omega-Warp, host-authoritative):**
  any player asks (message 62); the host refuses during a battle or a scene, without a Kris present with a position
  reported in a valid room within 2 s, or within 5 s of the last one; else it sends its world (snapshot) to everyone,
  then OMEGA (message 63, numbered: Kris's room and position). Each game applies a number once, when it is free (not in
  a battle, scene or text; at most 10 s later); Kris's own game stays. Neither warp can run during scenes, text,
  battles, menus or the pre-game; P is refused within 2 s of the last one.
- Lint: a call's result indexed directly (`f(x)[0]`) is now reported (it does not compile with the patcher).

| Test | Category | Result |
|---|---|---|
| C#: `SendDiag` bytes (fixture `diag`, `diag_none`) | Unit (C#) | 45/45 |
| GML unit: the DIAG fixture read by the game; RTT / Steam id N/A when missing or stale; relay N/A; warp refusals (no session, busy, stale Kris, Kris offline, we are Kris, repeat) and the same-room / other-room warp; Omega: refused in a battle, sent once (snapshot first), the host's own player moved, repeated / from a guest / too old → nothing, Kris stays; noclip moves through, takes the game's direction keys, does nothing while busy; combinations toggle; the list has every combination | Game (unit) | ch1 774 |
| `f3_debug` (guest: overlay with the helper's report "udp / 31 ms"; walking up stops at y 190, with noclip reaches y −54; F3+P to Kris; F3+O → the host's Omega-Warp #1 applied; F3+O during a battle → refused) + screenshots of the overlay, hitboxes and labels | Verified locally | 8/8 |
| Steam fields with the Steam backend (Steam ID, relay / direct) | — | **Not tested** (needs Steam; the UDP backend shows N/A) |
| Real two-PC | — | **Not tested** |

### Milestone 33 — team characters nobody plays follow the host's copy (task 5)

How followers worked (0.9): every game creates the party's followers itself (`obj_caterpillarchara`, from the
shared party) and they trail **Kris** in every game (the follower code reads Kris's puppet). Root cause of the
differences: each game simulated its own trail from its own view of Kris (Kris's position reaches the other games
~100 ms late and irregularly), so the followers walked different paths and stopped in different places (measured:
the guest's Ralsei 58 px and 73 px away from the host's after two walks).
- New `scr_mp_team.gml`. The host sends its followers of characters nobody plays (message **64 TEAM**, ~15 Hz,
  unreliable, numbered): character, position, sprite, frame, scale. The other games render them 120 ms behind the
  newest sample, interpolated (a jump over 80 px — a door — is not slid across), in **Draw Begin** (new
  `obj_mp_net` event), after their own follower code: everybody sees the host's copy.
- Not during a scene (in the host's game or ours: scene copies move their own actors), a battle, in another room,
  or with samples older than 0.6 s (the game's own follower shows; nothing freezes). Followers are never created or
  destroyed from a message (the party is shared world state), so late or repeated messages cannot duplicate a
  character; a player who rejoins gets the stream at once. Played characters' followers stay hidden as before.

| Test | Category | Result |
|---|---|---|
| GML unit: samples, repeated / older dropped, interpolation 120 ms behind, nothing beyond the newest, nothing after 0.6 s, a jump snaps, another room starts over, the host's scene flag, the host sends once per 66 ms (unreliable), a guest's message ignored | Game (unit) | ch1 791 |
| `team_follow` (Kris walks a path with turns and stops, twice; Ralsei nobody plays) | Verified locally | 6/6 — Ralsei at the same pixel in both games after each walk; **old behaviour (no apply): 3/6, 58 px / 73 px apart** |
| `team_follow_lag` (100 ms + 100 ms jitter, 20% loss) | Simulated | 6/6; old behaviour 3/6 |
| Regression: `follow_kris`, `follow_kris_guest`, `standin_npc`, `story_susie`, `story_disconnect`, `dialog`, `collision` (the last five were the ones left unrun by the low-memory stop after milestone 24) | Verified locally | all pass |
| Real two-PC | — | **Not tested** |

Not covered: actors moved by a scene (cutscene actor mirroring, roadmap) — scenes still run in each game's copy.

### Version 0.10.0-dev, protocol v10 — and the whole branch re-checked

Messages 59 and 60 changed layout and 61-64 / 0x89 are new: the game reports `0.10.0-dev` and the sidecars speak
protocol **v10** (a 0.9 game would misread bullet snapshots and yellow shots; the sidecars refuse each other and
log it, as for earlier versions). No package was built (none was asked for); `package_dev_0.9.0`, the 0.7.1 release
folder, `package_dev_0.8.0` and the backups are untouched.

| Check (final code) | Category | Result |
|---|---|---|
| Headless suite (C# unit + self-tests, Python, lint with the test GML, build checks) | Unit | 6/6 (C# 45/45, Python 38) |
| GML unit, all chapters | Game (unit) | ch1 791, ch2 786, ch3 768, ch4 760, ch5 760, chapter select 28 — all pass |
| `core`, `lobby` after the version bump | Verified locally | pass |
| Scenarios of this brief | Verified locally / Simulated | as listed in milestones 25-33 |
| **Anything between two real PCs over Steam** | — | **Not tested** |

## Playtest of 2026-11-20 evening — screenshots and the guest's log (0.10 development, continued)

Source: 8 screenshots in `screenshots/` (left half = the host's screen as a Discord stream, right half = the
guest's own screen) and the guest's own log of that session (`%LOCALAPPDATA%\DeltaCoop\logs\sidecar_20261120_185853.out.log`,
read only). The session ran the **0.9.0-dev package** (the host's F3-style overlay reads "DeltaCoop 0.9.0-dev"),
so milestones 19-33 were not in it. Roles: the guest played **Kris**, the host played **Susie** (watching while
Susie was not in the party). The host's half is a live stream and lags ~1 s behind the guest's half: differences
that only last a moment (a lever just pulled, a step) can be stream delay.

| Time | Screenshot | What it shows | Verdict | Root cause | Fixed in |
|---|---|---|---|---|---|
| 19:11 | `0UqlsJ6tkX` | eye-lever puzzle: right lever down on the host, up on the guest | **not a bug** (most likely stream delay: Kris stands at that lever; the log shows the pulls arriving in both games) | — | real-room scenario added (milestone 39) |
| 19:13 | `DELTARUNE_C0hzuI4d6E`, `q24EbTseWW` | host: Kris's red outline + SOUL drawn beside Kris's puppet in a bullet area | **confirmed** | the watching host's own hidden player still drew battlemode's outline and SOUL | 38 |
| 19:13 | same | overworld spade bullets at different places in the two games | possible issue, not fixed | overworld bullet areas run in each game (a watching player is never hit) | — |
| 19:15 | `9G08Qlk6Ug` | Lancer fight: Kris, Susie, **Susie** in both games | **confirmed** | the castle-front scene takes control in its Create, was never shared, and one copy's `scr_getchar(2)` ran after the shared world already had Susie | 37, 39 |
| 19:18 | `avNxbYst25`, `dAcRVRrUK5` | host: Ralsei stands inside Kris | **confirmed, reproduced** | followers trailed the puppet's eased drawing position: after Kris stopped, every tiny easing step was a trail point | 34 |
| 20:05 | `hEbLNF0Rk2` | guest (Kris) fights over the bare room; "Watching the scene..." under the battle | **confirmed** | the host's touch was sent with object -1 → the guest joined with a bare obj_encounterbasic (no backdrop); the touch intro was taken for a scene → the guest was moved onto the enemy, watched, and the scene gate took its keys | 35, 36 |
| 20:05-20:08 | log | the guest fought encounter 33 a second time (battles 8 and 9) | **confirmed** | the guest's copy of the enemy survived the first fight (see above) and caught the guest | 36 |
| 20:09 | `GNWlObQOff` | "CAN'T PRESS Z FOR READY (SOFT-LOCKED)" — host Susie watching, ready check open | **confirmed** | `mp_ev_input` cleared Z every frame before `mp_ready_input` read it | 35 |
| 20:10 | log | "P1's game is not responding", host timed out | not investigated (end of the session) | — | — |

Milestone 25 (ready-up asks only the fighters) would **not** have prevented the 20:09 softlock: Susie was a fighter.

### Milestone 34 — followers trail Kris's network position
The follower code adds a trail point whenever its leader's x/y changes. Kris's puppet eases its drawn position
halfway to the network position every frame, so after Kris stopped it kept making ever smaller moves, each a
trail point, and the trail collapsed onto Kris. The followers now read `net_x`/`net_y` (exactly still while Kris
stands still). The Kris player's own game keeps its own followers (milestone 33's host copy is not applied there):
no network delay between Kris and Ralsei. Trade-off: the host's Ralsei and Kris's own Ralsei are laid from two
trails and stood 0-8 px apart (7 measured runs), once more than 8 px; 13 px with 100 ms + 20% loss.

### Milestone 35 — the ready check while watching a scene
The ready check reads its keys first (Z / X, only while a check that asks this player is open). In a battle the
scene gate leaves the keys alone and "Watching the scene..." is not shown.

### Milestone 36 — a touched enemy's fight; a battle intro is not a scene
The touched object is noted at the touch; BT-START / BT-GO carry the backdrop and `global.specialbattle`
(255 = not known); a game joining without the enemy creates the backdrop and takes the mode. While a battle starts
(a touch in the last 4 s, the encounter intro, the battle) no scene candidate is created. Message layout of 31 / 32
changed (two bytes appended; 0.10 has not been released, protocol stays v10).

### Milestone 37 — a character joins the party once
In a session `scr_getchar` does nothing for a character already in the party (numbers and chapter 3+'s names).

### Milestone 38 — no SOUL / outline for a hidden player in bullet areas
`obj_mainchara`'s battlemode drawing is skipped while DeltaCoop hides that player.

### Milestone 39 — room-entry scenes; puzzles and the Lancer scene in their real rooms (roadmap 2, 4)
`tools/scan_scene_triggers.py` → `docs/SCENE_TRIGGERS.md`: 174 objects take control in their Create (a superset),
266 Step conditions read the local player's position before taking control (chapters 1-5). Door (3) → scene (1)
now starts a party scene. Real rooms: chapter 1's eye-lever puzzle (`room_dark_eyepuzzle`) and the castle-front
Lancer scene (`room_castle_front`, entered through a door, with the scene's two votes).

### Tests (2026-11-21, one PC; nothing between two PCs)

| Test | Category | Result | Old behaviour planted |
|---|---|---|---|
| GML unit, chapters 1-5 + chapter select | Game (unit) | ch1 823, ch2 818, ch3 800, ch4 792, ch5 792, select 28 — 0 failures | the 8 new suites fail (6 failures in ch1; the trail ends 0.06 px from Kris) |
| Headless (C# 45, self-tests 11, Python 42, lint, compile ch1-5 + launcher) | Unit / build | 6/6 | — |
| `follow_gap_spec` (the playtest's roles) | Verified locally | 9/9 in 5 runs; 1 run failed the then 8 px "same place" check (now 12 px), 1 run stopped by the memory guard | 6/9: Ralsei (606,298), Kris (610,310) in both games |
| `follow_gap` / `follow_gap_lag` | Verified locally / Simulated | 9/9 / 9/9 | follow_gap 8/9 (Ralsei is the 2nd follower there: 24 points, no full collapse) |
| `ready_watching` | Verified locally | 7/7 | 5/7 (the check never passes) |
| `battle_touch_host` (room_field2) | Verified locally | 7/7 | 4/7 (object none, no backdrop, the guest's enemy stays) |
| `getchar_twice` | Verified locally | 5/5 | 3/5 (1,2,2 in both games) |
| `lancer_scene_real` / `_lag` (150 ± 100 ms, 10% loss) | Verified locally / Simulated | 6/6 / 6/6 | 6/6 — **the real scene did not reproduce the race on one PC**, also not with lag |
| `eyepuzzle_real` / `_lag` | Verified locally / Simulated | 6/6 / 6/6 | — (shared since 0.9) |
| Regression: battle, battle_guest_touch, ready, ready_fighters, buster, follow_kris, follow_kris_guest, team_follow, spec_camera, f3_debug, story_disconnect, dialog, standin_npc, core, lobby, exits, vote, collision, deep (ch2), battle_yellow (ch2) | Verified locally | all pass | — |
| `team_follow_lag`, `story_susie` | Verified locally / Simulated | each failed **once in 3 runs** (Ralsei > 2 px apart under 20% loss; the watching player a few px from Kris at the dump) — intermittent, not investigated further | — |
| Real two-PC | — | **Not tested** | — |

Not done: the other overworld bullet rooms' bullets (each game's own), chapters 2-5 room-entry scenes in their
real rooms, boss fights (Spamton NEO, Queen), cutscene actor mirroring.

## Playtest of 2026-11-21 (0.10.0-dev) and milestones 40-44 — 0.11.0-dev

Source: 4 screenshots in `screenshots/` (left = the host's screen as a Discord stream, ~1 s behind; right = the
guest's own screen) and the guest's own log (`%LOCALAPPDATA%\DeltaCoop\logs\sidecar_20261121_063433.out.log`, read
only). The session ran **0.10.0-dev** (overlay "DeltaCoop 0.10.0-dev"). Roles: the host played Kris, the guest
Ralsei (watching until Ralsei joined).

| Time | Screenshot | What it shows | Verdict | Root cause | Milestone |
|---|---|---|---|---|---|
| 06:37 | `kHRShEDhnu` | host in the vessel creation, guest on "The host is starting the game - Waiting for the host's game" | **intended** (milestone 28: guests never use their own file menu; they wait for the host's world) - not a sync bug | — | — |
| 06:48 | `cudUA6z99m` | castle outskirts: "still hearing song and sfx from previous room (guest)" | **confirmed** | the Lancer slide (room 43) stops its loop and frees the song in its own exit; the guest was moved by DeltaCoop's room follow while its slide still ran (log: "following P1 to room room_castle_outskirts", 17 s after its copy of the scene ended); room 44's music object starts a song only if none plays | 42 |
| 07:01 | `23yhxjumoY` | store: host shows "See you again...", guest still "Welcome, travellers" with Buy/Sell/Talk/Exit | **confirmed** | since 0.10 (milestone 26) only the Kris player's store took keys; the others were frozen, nothing of the shopper's store reached them | 40 |
| 07:01 | same | two overlapping F3 overlays on the host ("plot 40 out 0 ready 1" under the new one) | **confirmed** | the 0.7 debug HUD was still toggled by F3 in `mp_ui_step` | 41 |
| 07:01 | log | "ERROR in step_end ... obj_mainchara ... at mp_lead_x" in the store room | **confirmed** (caught, logged) | the followers' leader code read the player object in a room that has none | 40 |
| 07:02 | `zAjUdXYs5c` | **Code Error in both games**: obj_scarelancerevent, "Unable to find instance" | **confirmed crash** | the scene reads Susie's follower (`global.cinstance[1].x`); the party was Kris + Ralsei (overlay: party 1,3,0): Susie never rejoined. The log shows the host using the glow-tile puzzle of room_field_puzzle2 (06:59:40) BEFORE the party first entered room_field_getsusie (07:00:02); that puzzle sets plot 38 when solved, and the getsusie scene skips its "Susie rejoins" part at plot >= 37. In the 0.9 playtest the order was 57 -> 58 (Susie rejoins) -> 57. Whether this order is reachable without F3 noclip is **not known** (the host's log is needed) - **not fixed** | — |
| 07:00 | log | encounter 7 fought twice in room_field_getsusie (battles 5 and 6, the second "without its enemy") | possible issue, not investigated (the room may hold two such enemies; the host's log is needed) | — | — |
| — | report | battle popups go out of step when the host or a guest presses X | **confirmed** (reproduced with old code: the other game kept typing page 0 for 40+ frames) | the writer's X skip ("skipme") makes a "%" page move on by itself; typing battle text was not shared | 44 |
| — | request | other players' hearts | requested change | they used this game's current heart sprite and the soul palette | 43 |

### Milestone 40 — stores are mirrored
The shopper's presses go through the host (65 SHOP-IN) and are replayed into every other game's store at the
shopper's pace; a mirrored store is a sandbox (its money / item values are restored after every frame's Draw - all
stores of chapters 1-5 buy and sell in Draw - and values from the host / the shopper update the sandbox); it leaves by
its own goodbye (the room follow waits, at most 10 s). Also fixed: the leader code in store rooms.

### Milestone 41 — one F3 overlay
The 0.7 debug HUD, its F3 toggle and its global were removed; scr_mp_debug alone reads F3.

### Milestone 42 — audio when DeltaCoop moves a game
snd_loop loops are remembered with their room; DeltaCoop's room follow stops the left room's loops and a song that is
not the host's; the host announces its song (67 MUSIC); a guest settled in the host's room with another song for 3 s
takes the host's. Unknown songs are never touched; nothing global is stopped.

### Milestone 43 — other players' hearts
spr_heart in the represented character's colour (Kris blue, Susie pink, Ralsei green, Noelle yellow). Each player's
OWN SOUL is unchanged - so Susie's own SOUL is purple on her screen (the soul palette) while the others see her heart
pink; unify it if you prefer (one line).

### Milestone 44 — battle popup X through the host
In a battle (outside the command menu) X / C on typing text is never local: an X of any player asks the host
(66 BT-SKIP op 0) for the pages it would skip; the host grants each page of each turn once (op 1) to everybody and
itself; each game applies a grant when its writer shows that page. Z on waiting pages stays with the shared dialogue.

### Version
0.11.0-dev, protocol v11: the new game messages 65-67 (a 0.10 game would ignore them). The commit `Version 0.11.0-dev,
protocol v11` also named the two BT-START / BT-GO bytes of milestone 36 as a reason - wrong: they were already in the
0.10.0-dev package; corrected in the code comment, the test and docs/PROTOCOL.md. A 0.10 game cannot play with 0.11.

### Milestone 45 — a stranded scene copy no longer holds a player (found by the full suite)
deep@ch5 failed in the 0.11 full suite (it passed in all 4 earlier full runs): a regression of milestone 39. The
chapter 5 castle-town scene became a party scene; the host warped on during it; the guest's copy waited for a page
turn that never came and the room follow waited for the copy. Now the host closes the party's scene 2 s after its
owner left the scene's room, and a copy of a finished scene (5 s) no longer blocks the room follow; leaving ends it.

### Tests (2026-11-21, one PC; nothing between two PCs)

| Test | Category | Result | Old code planted |
|---|---|---|---|
| GML unit, chapters 1-5 + chapter select (final code) | Game (unit) | ch1 893, ch2 888, ch3 870, ch4 862, ch5 862, select 28 — 0 failures | the new suites fail |
| Headless: C# 45, sidecar self-tests 11, Python 44, lint, compile ch1-5 + launcher | Unit / build | all pass | `test_single_f3`: 2/2 fail on the old HUD |
| `shop_mirror` / `shop_mirror_guest` / `shop_mirror_lag` | Verified locally / Simulated | 9/9 each | frozen store: 7/9; replay without sandbox: bought twice (500 -> 420) |
| `shop` (0.10 scenario, check updated for the new requirement) | Verified locally | 9/9 | — |
| `bt_skip_host` / `bt_skip_guest` / `bt_skip_guest_lag` | Verified locally / Simulated | 7/7, 7/7, 6/6 | the other game keeps typing page 0 for 40+ frames (in 2 of 3 old-code runs the check caught it in time) |
| `audio_follow` / `audio_follow_lag` / `audio_keep` | Verified locally / Simulated | 6/6, 6/6, 5/5 | loop and old song continue: 4/6 |
| `hearts_visual` (screenshots of both games in the enemy's turn) | Verified locally | 3/3, pictures checked | — |
| Full suite `run_tests.py --suite full` (114 runs) | Verified locally / Simulated | **110/114** | — |
| ...failed: `deep@ch5` | | regression of milestone 39 -> fixed in 45, then OK (and deep@ch3, 9 scene scenarios OK) | — |
| ...failed: `battle_harsh` (20% loss, 100-200 ms) | Simulated | failed again 2/2; has failed in **every** full run since 2026-11-19 - pre-existing, open | — |
| ...failed: `battle_lossy` (10% loss) | Simulated | current code: 3 of 5 runs failed, each on ONE different check (TP sum, Ralsei's press during Kris's turn); with milestone 44's gate removed: 1 of 2 failed (TP). Before this round: 2 of 6 full runs failed. **Intermittent, not attributed - open** | — |
| ...failed: `dialog_harsh` | Simulated | 1 of 2 reruns OK; intermittent since 2026-11-19 | — |
| Real two-PC | — | **Not tested** | — |

Not done / open: the 07:02 crash (Susie missing; roadmap 2a), the second encounter-7 fight in getsusie (possible),
battle_lossy / battle_harsh, Susie's own SOUL colour vs. the others' view of her heart (milestone 43).

## 0.11.1 — critical fix: the three-character glow puzzle and Susie's reunion (2026-11-21)

Report (two-PC playtest of 0.10.0-dev, no F3 noclip): Kris and Ralsei solved the glow puzzle of
`room_field_puzzle2` that needs three characters; Susie's reunion in `room_field_getsusie` was skipped and both games
crashed at 07:02 in `obj_scarelancerevent` (it reads Susie's follower).

**Root cause.** The puzzle (obj_glowtilepuzz) counts lit tiles that are "stepped" - any `obj_mainchara` or
`obj_caterpillarchara` colliding with an `obj_glowtile` steps it (event_user 7); its last round needs three at once.
It does not check identities. DeltaCoop hides the game's follower of a character a player plays with `image_alpha`
(`mp_alpha_hide`) - the hidden follower keeps its collision and trails Kris. Since 0.9 the other players' puppets press
tiles too (`mp_prop_feet_step`). In the host's game: Kris + the hidden Ralsei follower + the Ralsei player's puppet =
three bodies (in the guest's game: the guest's Ralsei + the hidden Ralsei follower + Kris's puppet). Ralsei counted
twice. Plot 38 then made getsusie skip the reunion (`plot >= 37`) and open its exit (`plot >= 38`). Also: each game's
own puzzle could win a round, and a guest's plot advance is accepted by the host. Chapter 5's newer glow tile already
ignores followers with `image_alpha == 0`; chapter 2-5 switches react to anybody's feet and need no characters.

**Fix (shared logic, not room-specific).**
- `mp_feet_counts(other)` in the collision events of chapter 1/3's `obj_glowtile` and chapter 1's `obj_blocktile`: a
  body DeltaCoop hides (followers of played characters, a watching player) never presses a tile.
- `mp_puppet_counts()`: a puppet presses tiles only for a character in the party (`mp_prop_feet_step`,
  `mp_feet_remote_on`).
- `mp_glow_round` (hook on the puzzle's win test): in a session only the host's puzzle wins a round; it sends message
  52 act `win` (rounds won); the others win exactly that round once in their own controller (same lit tiles, shake,
  plot); a guest's `win` is ignored by the host; older / repeated wins do nothing; a missed round takes the host's count.
- `mp_susie_repair` (host, chapter 1, session only): plot 37-44 without Susie -> plot 36, every frame (so also after a
  load and before any save) and at the Create of `obj_getsusieevent` / `obj_glowtilepuzz` - the game's own reunion
  plays again and the puzzle must be solved again, with her. Susie is never added without her scene.
  `mp_susie_scene_wait`: `obj_scarelancerevent` is not created while she is missing (plot < 45 keeps it for later).
- The chapter is read from the game's own `global.chapter` (`mp_chapter_now`): `global.mp_chapter` said 1 in a
  chapter 3 game (found by the new unit test).

**Version.** 0.11.1, peer protocol v12 (a 0.11.0 game would still win rounds by its own count and disagree; the
wire format of message 52 is unchanged).

### Tests (2026-11-21, one PC; nothing between two PCs)

| Test | Category | Result | Old code planted |
|---|---|---|---|
| GML unit: `scr_mp_unit111` (bodies, puppets, feet step, host-only rounds incl. late / repeated / out-of-order / missed wins, Susie repair incl. load / guest / other chapters / single player, the real getsusie Create) | Game (unit) | ch1 932, ch2 912, ch3 907, ch4 885, ch5 885, chapter select 28 - 0 failed | 15 assertions fail |
| `glow_two` (the playtest: Kris + Ralsei, hidden Ralsei follower put on the third lit tile in both games) | Verified locally | 9/9 (also on the final code) | 3 checks fail: 3 bodies counted, the round won (the new Susie repair then put plot 38 back to 36) |
| `glow_three` (control: Susie in the party as follower) / `glow_three_lag` (100 ms, 20% loss) | Verified locally / Simulated | 8/8, 8/8 | — |
| `susie_reunion` (plot 38 without Susie, then room_field_getsusie: the reunion plays, Susie joins, plot 37 in both games) | Verified locally | 8/8 (first runs: 2 checks of the scenario itself were wrong and corrected - details in the commit) | — |
| `puzzle_props` (ch1) | Verified locally | 2 of 3 runs 8/8; 1 run 3/8 (all guest->host relays failed in that run, not feet-specific) - intermittent | — |
| `puzzle_ch2`, `puzzle_ch2_latch`, `puzzle_ch2_keyboard` (ch2), `puzzle_floorswitch` (ch4, ch5) | Verified locally | 6/6, 7/7, 7/7, 7/7, 7/7 | — |
| `solo` (single player) | Verified locally | 9/9 | — |
| Headless: C# 45, sidecar self-tests 11, Python 44, lint, compile ch1-5 + launcher | Unit / build | all pass | — |
| Full suite | — | **not run** (emergency release) | — |
| Real two-PC | — | **Not tested** | — |

Not covered: a save already past getsusie without Susie (the repair lowers the plot; the players must walk back);
the second encounter-7 fight; the `global.mp_chapter` issue outside this fix.

## Development package 0.11.1 (2026-11-21)

`builds/package_dev_0.11.1/DeltaCoop-0.11.1.zip` - 74,867,732 bytes, 435 files, SHA-256
`d49e3eaa29bd064a399d21600d9bde54920e0dfaed67d2a96093e7ab72582a6c`, from commit 88dd457. Verified: extracts completely
(zip test OK), `mp_version = "0.11.1"`, the packaged sidecar's self-test 11/11 (protocol 12), the 0.11.1 functions and
hooks are inside, no tests / tools / game files. Both players install the same package. Not installed anywhere;
0.11.0-dev and older packages untouched.

## Development package 0.11.0-dev (2026-11-21)

`python tools/build_package.py --out builds/package_dev_0.11.0` (commit `5dd5752`, milestones 40-45):
`builds/package_dev_0.11.0/DeltaCoop.zip`, 74,864,803 bytes (74.9 MB), 435 files, SHA-256 starts a2de9fa07d91c52f.
Checked: the zip opens and extracts completely (435 files, no corrupt entry); the game reports `0.11.0-dev`; the packaged
helper's self-test passes 11/11 including "protocol version is 11"; this round's code is inside (store relay and sandbox,
battle-text skips, audio, remote hearts, stranded copies; the old F3 HUD is gone, one F3 reader); the sidecar, patcher,
Install / Uninstall / Play wrappers are present; no unit tests, tools, scenarios or examples, no game files (the
packager's scan). Not installed anywhere; not tested between two PCs. `package_dev_0.10.0` (your running sidecar is from
it), `package_dev_0.9.0`, `package_dev_0.8.0`, the 0.7.1 release folder and the backups were not touched. Both players
need this package (protocol v11 does not talk to 0.10).

## Development package 0.10.0-dev (2026-11-21)

`python tools/build_package.py --out builds/package_dev_0.10.0` (after commit `9907579`, milestones 25-39):
`builds/package_dev_0.10.0/DeltaCoop.zip`, 74,855,106 bytes (74.9 MB), 433 files. Checked inside the zip: the
game reports `0.10.0-dev`; the milestone 34-39 code is in (followers' `net_x`, `mp_getchar_dup`, `mp_bt_starting`,
the door → scene rule, the ready-check order); no unit tests, tools or game files (the packager's scan found none).
The scripted test driver is inside but inert without `DELTACOOP_TEST`, as before. `package_dev_0.9.0`,
`package_dev_0.8.0`, the 0.7.1 release folder and the backups were not touched. Both players need this package
(protocol v10 does not talk to 0.9). Not installed anywhere; not tested between two PCs.

## Development package 0.9.0-dev (2026-11-20)

`python tools/build_package.py --out builds/package_dev_0.9.0` (commit `dffbfa1`): 74.8 MB, 428 files;
the packager's scan found no game files; no unit tests, scenarios, fixtures or examples inside (checked);
the scripted test driver is inside but inert without `DELTACOOP_TEST`, as in 0.7.1/0.8. The 0.7.1 release
folder, `package_dev_0.8.0` (your installed sidecar runs from it) and the backups were not touched. Both
players need this package: protocol v9 does not talk to 0.8.

## Tasks that need you

1. ~~Finish the regression~~ — done 2026-11-20: every scenario ran on 0.9 (see "Full suite after the
   0.9 commits"). A full run takes ~2.5 h; with other heavy programs open Claude Code may stop it for
   low memory, so run it in parts (`--only a,b,c`) if that happens.
2. **Two PCs over Steam** — nothing in this file has been tested between real computers. With a test
   package of this branch (`python tools/build_package.py`, installed by the testers on their own
   copies), check in this order:
   - lobby create/join over Steam, start a chapter, both see each other (as in 0.7.1's checklist,
     `docs/BUILD_AND_TEST.md`, "The remaining external test");
   - pull the network cable / quit the host's game for ~20 s mid-battle: the guest plays on alone,
     no save is written on the guest; the host comes back and the guest rejoins the host's world;
   - a story scene, a dialogue with a choice and a vote, a door gather, a battle — on a real
     connection with real latency (compare with the `_lossy` results above);
   - a guest's Wi-Fi drop of ~10 s during dialogue and during a battle (reconnect and catch-up);
   - chapters 2–5: a battle in each with the full party (as in `deep`);
   - an SDK mod (`examples/coop_demo`, built into both packages with `--mod "src/game;examples/coop_demo"`):
     box spawn / move / ownership, a mod scene, a player dropping out during it;
   - collect `%LOCALAPPDATA%\DeltaCoop\logs\` from every player.

## Current commit
See `git log -1` (updated with each milestone).
