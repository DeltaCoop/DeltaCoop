# Authority and ownership model (0.9 development, 2026-11-20)

This document records who decides what in a DeltaCoop session, written **before** the 0.9 changes
(playtest 2026-11-20, `screenshots/`) and kept up to date with them. It extends `ARCHITECTURE.md`
("Host authority") and `COOP_GAMEPLAY.md`.

## Principles

1. **The host's game is the authority** for anything shared: campaign state, room progression, story
   events, dialogue progression, battle outcome, puzzle state, saving.
2. **A player owns what only they can observe**: their own movement (never delayed), their own soul's
   collisions (damage), their own presses. Owned things are *reported* to the host; the host validates
   and incorporates them; everybody else applies the host's result.
3. **Prediction where waiting would feel bad, reconciliation always.** A game may apply its own action
   at once (pushing a box, a hit on its own soul); the host's state later wins if they differ.
4. **No game waits for another game forever.** Every wait has a liveness check (below) and a timeout;
   an unresponsive player is skipped, never waited for.
5. **One mechanism per kind of thing**, reused by every feature (no per-feature sync systems).

## Liveness: online vs. responsive

`online` (lobby) only means the player's *sidecar* is connected. A frozen or hung game behind a live
sidecar used to look present forever (the sidecar keeps relaying its last state), so anything that
waited for it could wait for good (issue 9).

New: every game sends a **heartbeat** (game message 51, unreliable, 2 per second) from its own step.
`mp_responsive(pid)` = online **and** a heartbeat (or any game message) arrived in the last 4 s
(a grace period covers session start and room loads). `mp_present(pid)` is the single test every
co-op wait uses (dialogue page barrier, votes, exits, story-event completion, battle turns, ready
checks, save requests). An unresponsive player is treated like an offline one *for waiting*, but keeps
their character and slot (they come back without a rejoin).

## Who decides what

| Thing | Authority | Others | Recovery |
|---|---|---|---|
| Campaign state (flags, party, items, gold, plot) | host (compare-and-swap for items/money) | send changes as requests | snapshot on (re)join |
| Room changes | host order | follow | announce after door GO |
| Story event (scene) | host opens/closes it; each game plays its own copy | report end | host closes after everyone present finished, 2 s after the owner left the scene's room (0.11), or 20 s after the owner finished; a copy of a closed scene (5 s) no longer holds its player in the room (0.11) |
| **Dialogue progression** | the **dialogue lead**: the Kris player while their game responds, otherwise the host; every game accepts page turns and choices from the lead **and from the host** (the host may always advance) | follow page tokens | lead unresponsive → host takes over within 4 s; barrier skips unresponsive players; 5 s barrier cap; a text the lead demonstrably is not showing continues after 5 s |
| Choices / votes | lead's pick / host-counted vote - only players whose character is in the party vote (0.12) | apply; a watching player cannot vote | 30 s vote close; unresponsive voters not waited for; the threshold is recounted when the party changes (0.12) |
| Menu vs. dialogue | dialogue wins | a player in the EQUIP / item menu is taken out of it when a party dialogue or scene needs them | — |
| Equipment | each player for their own character (Kris player for unplayed ones) | — | item batches are host compare-and-swap |
| **Saving** | host writes the file | a guest's SAVE is a request the host executes; everyone sees the save popup | duplicate requests within 2 s ignored |
| **Puzzle props** | host | interaction applied locally (prediction) and sent; host applies and relays in its order | host state snapshot every 2 s / on change wins |
| **Puzzle completion** | follows from prop state in every game; progression flags through the world state; chapter 1's glow puzzle: only the host's controller wins a round (0.11.1) | replay the host's round win once | host reconciliation of controller state; late / repeated wins ignored |
| **Who stands on a floor tile (0.11.1)** | one body per party member: the local player, the game's followers of characters nobody plays, puppets of players whose character is in the party | a hidden follower or a watching player never presses a tile | — |
| **Story prerequisites (0.11.1)** | host: chapter 1, plot 37-44 without Susie is put back to plot 36 (her reunion plays again) | follow the host's plot | the scare scene waits while she is missing |
| Battle start, seed, turn checkpoint | host; who fights = the players whose characters are in the host's party (no ready check since 0.12) | join with host's id + seed, through THEIR copy of the touched enemy (same key, 0.12) | catch-up log; a second start from the same enemy in one room visit is refused (0.12) |
| Battle commands | owner of the character (Kris player for unplayed) | inject owner's presses | auto-DEFEND for absent/unresponsive owner |
| **Damage to a character** | reported by the game whose **own soul** was hit (the heart owner) as a delta event; the host validates and applies it to the authoritative HP | never apply damage to another player's character from a bullet in their game; apply the host's HP | sequence numbers: duplicates dropped, reliable ordered channel |
| **Bullets (projectiles)** | host: periodic snapshot (identity = object + creation number of that object this turn, position, velocity; numbered) | simulate locally from the shared seed (prediction), reconcile the bullet with the SAME identity towards the host's; never created from a message | older / repeated snapshots dropped; entries that do not match are left alone; a bullet the host no longer has (two complete snapshots) is removed (0.10) |
| **Stores (0.11)** | the shopper = the Kris player (host if Kris's game does not respond) | the shopper's presses, relayed by the host, replayed into every other store (same text and choices); a mirrored store is a sandbox: its money / items restored after every frame's Draw | purchases reach everybody once, through the compare-and-swap world; the mirror leaves by its own goodbye (follow waits ≤ 10 s) |
| **Battle text that is typing (0.11)** | host grants skips | any player's X is a request (writer key + page); never a local skip | one grant per page per turn; a grant is applied once and forgotten after 10 s |
| **Overworld enemies (0.12)** | host: chapter 1's chase enemies and Ponmen chase the nearest party player and freeze only off every party player's view; their positions are sent (EN-STATE) | a guest in the host's room shows them at the host's positions (eased), skips their own movement, removes copies the host does not have; a touch only asks the host | sequence numbers (late states dropped); a guest away from the host's room runs its own; chapters 2-5: key only, own movement |
| **Enemy talk -> attack (0.12)** | host releases each turn (its own timer or a fighter's Z) | held just before the end; Z is a request; apply the release once per battle and turn | early releases kept for their turn, late ones ignored; no host in the battle / host away: own timer (1.5 s / 8 s), never more than 15 s |
| **Battle randomness (0.12)** | host's battle seed | re-seeded at the release and in every frame of phases whose length differs (menu, held talk, ACT text) | single player untouched |
| **ACT input (0.12)** | the player commanding Kris (the actor) | C replayed at the same ACT frame; the actor's enemy state (changed variables) applied | others' C dropped |
| **SOUL appearance (0.12)** | the game's own SOUL sprite; colour by character (Kris red) | the same for every player's SOUL on every screen | - |
| **Music (0.11)** | host's song | a room change DeltaCoop makes stops the left room's loops and a song that is not the host's; settled 3 s in the host's room with another song: take the host's | unknown songs never touched |
| Remote souls | their owner | interpolated ~100 ms behind, short extrapolation, snap on large jumps; drawn as spr_heart in the character's colour (0.11) | stale after 0.6 s |
| Yellow SOUL shots | the shooter (their own heart) | run the same shot from the same place (not sent back; not counted against your own 3-shot limit) | enemy HP: host checkpoint |
| Floor latches (chapter 2 button / mouse switches, chapters 4-5 one-time floor switches) | any game that saw the press reports it; host relays | replay as a forced feet contact (the object's own code runs) | host state replays a missed press, never releases one |
| Keyboard puzzle (chapter 2) | host's game types (everybody's feet count there) | type the host's letters | host word while the controller's own sequence is idle |
| Quiz tiles (chapter 3) | the Kris player's feet (host if nobody plays Kris) | the same rule in every game | — |

## Characters and in-game NPCs (issues 1, 10)

One table: character → owning player (`mp_owner_of`). In every game:

- The **local** player's character is `obj_mainchara` wearing that character's sprites.
- A character owned by **another** player is drawn by an `obj_mp_remote` puppet.
- A character nobody owns keeps the game's own follower (`obj_caterpillarchara`).
- **Followers follow Kris**, not the local player: a follower's trail is recorded from the Kris
  player's position (local `obj_mainchara` if this game plays Kris, else the Kris puppet), so Ralsei
  walks behind Kris in every game.
- The game's own stand-ins for a played character (its follower, and story **actors** such as the
  markers/NPCs the game creates for Susie or Ralsei outside a scene) are hidden while that character's
  player is present, so nobody exists twice. Hiding uses `image_alpha` (the game never uses it on these
  objects), never `visible` — the game's own `visible` changes (scenes hide followers and create
  markers) stay intact.
- During a party scene the game's actors are shown and the puppets hidden (the scene is the game's).

## Message types added in 0.9 (game messages)

| Type | Name | Direction | Reliable |
|---|---|---|---|
| 51 | HEARTBEAT | all → all | no |
| 52 | PROP-ACT (prop interaction / tile press) | player → host → all | yes |
| 53 | PROP-STATE (host snapshot of props in a room) | host → all | yes |
| 54 | SAVE-MENU (save popup state) | actor → all | yes |
| 55 | SAVE-REQ (guest asks the host to save) | guest → host | yes |
| 56 | SAVE-DONE (host saved; file info) | host → all | yes |
| 57 | BT-DMG (damage to a character, delta, seq) | heart owner → host | yes |
| 58 | BT-HP (authoritative HP after damage) | host → all | yes |
| 59 | BT-BULLETS (bullet snapshot) | host → all | no |
| 60 | BT-YSHOT (a yellow SOUL shot) | shooter → all | yes |
| 24 | BT-SOUL (changed: + sequence number, sent every frame) | all → all | no |

(The dialogue lead is computed in every game from the lobby and liveness rather than broadcast: a game
whose view of a frozen player lags by a moment still takes the host's page turns, so no extra message
is needed.)

## What cannot be verified on one PC

Everything here is tested with real game instances on one PC over loopback UDP (plus the simulated
latency / loss sidecar). Real latency between two machines over Steam, real freezes on another
machine and real Wi-Fi drops still need the two-PC test (`docs/DEV_PROGRESS.md`, "Tasks that need you").

0.10: **battle start** — the host only. A guest's touch on an enemy is a request (BT-START); every game starts the
fight on the host's GO and opens its arena on the host's BEGIN (message 61).

0.10: **followers of characters nobody plays** — the host's copy (positions / sprite / frame, message 64), shown by
every game outside scenes and battles; each game's own follower logic is the fallback.
