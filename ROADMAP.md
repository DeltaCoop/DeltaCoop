# DeltaCoop Roadmap

Status legend: **done** = implemented and tested with real game instances on one PC (how:
`docs/BUILD_AND_TEST.md`, `docs/TEST_INFRASTRUCTURE.md`); **partial** = implemented, some part untested or
limited; **open** = not implemented. Nothing below is verified between two real machines unless it says so.

## Done
- **Research** — decompiled launcher and chapters, reference mods compared (`docs/RESEARCH_COMPARISON.md`),
  cooperative-play audit (`docs/COOP_GAMEPLAY.md` §1).
- **Networking** — sidecar with Steam P2P / UDP, 4-player star, reliable ordered channel, reconnect into the
  same character, protocol versioning (v0.6).
- **Lobby** in the original chapter select — chapter, save, unique characters, ready, start, host options (v0.6/0.7).
- **Character ownership** — your own player object wears your character; collision box shared with Kris and the
  sprite aligned to it (v0.6/0.7). **Followers follow Kris** in every game; the game's stand-ins of a played
  character are hidden, the game's own scene hiding kept (0.9).
- **Shared world** — host-authoritative campaign state, in-memory save transfer, guest save protection (v0.6).
- **Cooperative exits** with gathering, AFK marker; automatic GO; story transitions followed (v0.7/0.8).
- **Shared dialogue** — Kris leads (the host when Kris's game does not respond), mirrored text, synced choices,
  party votes, hold-C skip, diverged scene copies do not wait (0.7–0.9).
- **Liveness** — game heartbeats; no co-op wait waits for a frozen game (0.9).
- **Shared battles (Chapter 1)** — per-player commands, attack bars, Rude Buster timing, colored souls (now
  interpolated), synced randomness and TP, damage confirmed by the heart owner and applied by the host, host
  bullet snapshots, DEFEND for absent/frozen players, catch-up after reconnect (v0.7, 0.9).
- **Inventory and equipment** — compare-and-swap item changes, per-player equipment (own armour for Susie) (v0.7, 0.9).
- **Save points** — host-only saving, guests request, shared save popup (0.8, 0.9).
- **Puzzles (Chapter 1)** — shared box pushes, buttons, switches, tiles; host state reconciliation (0.9).
- **Chapter 2 floor puzzles under host authority** — every player's feet, latching switches replayed through the host, the keyboard puzzle typed by the host (0.9+).
- **Chapters 3-5 floor puzzles** — floor switches and spikes (everybody's feet, one-time switches through the host), chapter 3's quiz tiles answered by Kris (0.9+).
- **Aimed bullets aim at the nearest player's SOUL** (generated hooks for every chapter, 0.9+).
- **Story event 10 (playtest 2026-11-20) found and fixed** — scenes that react to Kris's running read Kris's puppet (0.9+).
- **Chapter 2 battles** — Noelle played by a guest (spells verified with IceShock); yellow SOUL shots run in every game (0.9+; Spamton NEO's fight itself not run).
- **Battle ready-up asks only the fighters** (the host's party decides, 0.10).
- **Stores: only Kris shops, every game shows the same store** — the shopper's presses are replayed through the host into the
  others' stores (same text, menus, choices, goodbye); those are sandboxes, the purchase happens once (0.10, mirrored since 0.11).
- **Player names stay inside the game's picture** (never on the black bars, 0.10).
- **The lobby chooses the save for everybody** — guests never load their own files (their file menu is frozen, every load takes the host's world); the host's menu follows the lobby's choice (0.10).
- **Bullets have identities** — guests match the host's bullets by identity, drop old / repeated snapshots, remove what the host no longer has; yellow shots de-duplicated (0.10).
- **The host starts every fight** — a guest's touch only asks; every game starts on the host's GO, arenas open together on the host's BEGIN; fighters in another room go to the fight (0.10).
- **The watching camera follows Kris smoothly** (Kris's interpolated puppet; snaps only on teleports / doors, 0.10).
- **F3 debug** — overlay (FPS/TPS, room, position, session, RTT, Steam ID and links from the helper; N/A when not available), hitboxes, labels, noclip, warp to Kris, host-authoritative Omega-Warp (0.10).
- **Team characters nobody plays follow the host's copy** (Susie, Ralsei, Noelle as followers: the host's positions and animation, interpolated; scenes keep their own actors, 0.10).
- **Playtest of 2026-11-20 evening (screenshots + the guest's log)** — followers trail Kris's network position
  (Ralsei no longer collapses into Kris; Kris's own game keeps its followers), the ready check works while watching a
  scene, a touched enemy's fight is joined through that enemy (backdrop, no second fight; a battle intro is not a
  scene), a character joins the party once, no SOUL/outline for a hidden player in bullet areas (0.10, milestones 34-38).
- **Room-entry scenes are shared** (door → scene start), with a static list of every chapter's scene triggers
  (`docs/SCENE_TRIGGERS.md`); chapter 1's eye-lever puzzle and castle-front Lancer scene run in their real rooms (0.10, milestone 39).
- **Playtest of 2026-11-21 (0.11)** — one F3 overlay (the 0.7 debug HUD removed), music and looping sounds follow a
  room change DeltaCoop makes (the host's song, the left room's loops stopped), other players' hearts are spr_heart in
  their character colour, battle popup X decided by the host (milestones 40-44).
- **0.11.1 (critical fix)** — chapter 1's three-character glow puzzle (room_field_puzzle2) can no longer be solved by
  two players: a follower DeltaCoop hides (the player IS that character) no longer presses tiles, a puppet presses only
  for a party member, and only the host's puzzle wins a round. A party without Susie at plot 37-44 is put back before
  her reunion (the game's own scene plays again); the scare scene waits instead of crashing.
- **0.12.0-dev (playtest 2026-11-22)** — chapter 1's overworld enemies under the host (one key per enemy in every
  game, positions from the host, the nearest party player chased, one battle per enemy: the two duplicate fights of
  the playtest), the enemies' talk and the attack start released by the host per turn, the turn's random numbers
  re-seeded per phase, C during an ACT belongs to Kris's player (Bloxer soft-lock) with the actor's enemy state, no
  ready check before battles, votes only for players in the party, noclip not held at exit triggers, SOULs drawn
  as the game's own heart (Kris red). Details and test results: `docs/PLAYTEST_2026-11-22.md`, `docs/DEV_PROGRESS.md`.
- **Presence** — status, HUD (not over the game's interface), markers, personal visual settings (v0.7, 0.9).
- **Installer and package** with backups, manifest, uninstall; mod API (now 3) + SDK with synced objects.
- **Test infrastructure** — unit tests for every layer (C#, GML in the real runtime, Python), multi-instance
  scenario runner with simulated latency/loss and real freezes, safe test ports (0.8, 0.9).

## Partial
- **Two real machines over Steam** — v0.6 ~15 min stable; 0.8.0 dev package played 2026-11-18 and 2026-11-20,
  0.9.0-dev played 2026-11-20 evening (~70 min, the host's game stopped responding at the end); the bugs found there
  are fixed and verified locally; 0.10.0-dev played 2026-11-21 (~30 min; ended with a crash in both games, see Open 2a);
  **0.11 not yet run between machines**.
- **Chapters 2–5** — every hook compiles, smoke and `deep` scenarios pass (shared battle with own commands,
  bars, souls); those chapters' bosses (Spamton NEO, Queen, chapters 3-5) are not tested; chapters 3-5 puzzles beyond
  the floor switches (moving actors, conveyors, stealth rooms) stay local.
- **Ready checks** — removed before battles in 0.12 (on request: the party's characters fight without confirming);
  the mechanism remains for the SDK; no per-scene table of "major story scenes".
- **Cutscenes** — text, choices and their start shared; NPC/actor movement only in each game's own copy.
- **Scene copies** — each game runs its own copy; state updates are held during a copy (to avoid doing things
  twice), which can make a copy take another branch (playtest 2026-11-20, event 10). The lead no longer waits
  for such a copy, and the log names the held values (0.9); the branch difference itself is open.

## Open (next, in order)
1. Two-machine Steam run of 0.12.0-dev (3 players if possible) — needs other people's PCs; the package
   `builds/package_dev_0.12.0/DeltaCoop-0.12.0-dev.zip` is built for it (0.12 does not talk to 0.11.1: protocol v13). The F3 overlay's Steam fields
   (Steam ID, relay / direct) are only filled with the Steam backend.
2b. From the playtest of 2026-11-22: the host's game stopped responding during the Bloxer ACT (02:56:54) - no host
   log, not reproduced; chapters 2-5's overworld enemies (obj_overworldenemy_parent) get the enemy key only, their
   movement is still each game's own; a guest away from the host's room runs its own enemies; ACT keys other than
   C (arrows / Z inside an ACT minigame) are not routed.
2a. ~~The 2026-11-21 crash~~ — fixed in 0.11.1 (reachable without noclip, confirmed by the players: the hidden Ralsei
   follower counted as a third body). Still open: the second encounter-7 fight in getsusie (not investigated); a save
   already past room_field_getsusie without Susie must walk back there (the reunion then plays); `global.mp_chapter`
   is read before the game sets `global.chapter` (it said 1 in a chapter 3 game - lobby chapter / autoload file name
   may be affected; not investigated).
2. Puzzles in their real rooms — chapter 1's eye-lever puzzle done (0.10, milestone 39); the other puzzles still
   use spawned objects in a test room (the chapter 3 quiz scene is unit-tested only), and the remaining puzzle kinds
   of chapters 3-5 (moving actors, conveyors) stay local.
3. Boss fights: Spamton NEO with the yellow SOUL, the Queen, then chapters 3-5's special battle modes.
4. Scene copies: scenes whose logic reads the local player — the list exists (`tools/scan_scene_triggers.py`,
   `docs/SCENE_TRIGGERS.md`: 174 room-entry objects, 266 position triggers); room-entry scenes are shared since
   milestone 39. Open: walk the position table chapter by chapter, and real-room runs of chapters 2-5's scenes.
   Chapter 1's lobby chase, closet and Thrash scenes read Kris since 0.9+.
5. Cutscene actor mirroring (or a "watch the scene" camera for players whose game does not run it).
6. Local co-op driver (several input devices on one PC), using the same ownership table - after the online game is reliable in every chapter.
7. Host migration (after the online game is reliable in every chapter).

## Non-goals (v1)
- Compatibility with other single-player DELTARUNE mods.
- Competitive/PvP modes.
- Mobile/console targets.
