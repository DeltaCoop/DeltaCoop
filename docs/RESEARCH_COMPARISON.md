# Comparative research: how each implementation does it

Sources, all read at code level (nothing below is taken from a README alone):

| Name | What was inspected |
|---|---|
| **Original** | DELTARUNE v1.05 install: launcher `data.win` (101 code entries decompiled) and Chapter 1 (1293 entries decompiled); asset tables of Chapters 2–5. |
| **Local mod** | `deltarunelocalmultiplayer/` (Yomsman, "Local Multiplayer Mod", xdelta patches). Its Chapter 1 patch was applied to a *copy* with `tools/vcdiff.py`, decompiled, and diffed against the original: 79 changed code entries, ~6300 changed lines. |
| **Network mod** | `github.com/AeEn123AI/deltarune-multiplayer` (GPL-3.0): `mod/hooks/core.hook`, `mod/gml/*.gml` (~6000 lines), patcher, TODO/test reports. **No code was copied**; only concepts were studied, and everything here is an independent implementation. |
| **Ours (before)** | DeltaCoop up to commit `ae8600c`: sidecar + position sync + F2 menu. |
| **Ours (now)** | This repository. |

## 1. Feature-by-feature

| Feature | Original game | Local mod (Yomsman) | Network mod (AeEn123AI) | DeltaCoop before | DeltaCoop now / recommendation |
|---|---|---|---|---|---|
| **Process model** | One runner; launcher starts a chapter with `game_change("/chapterN_windows", "-game data.win" + params)` (same exe, new data file). | Same game, one instance. | One instance per player. | One instance per player + sidecar process. | Same as before. The sidecar outlives `game_change`, which is what lets a lobby created in the chapter select continue inside the chapter. |
| **Input** | `obj_time` Begin Step fills `global.input_held/pressed[0..9]`; `left_h()` etc. read them. | Adds input slots 200–205 (P2) and 300–305 (P3), sampled from extra keys/gamepads; every input function gets a player argument (`left_h(1)`). | Unchanged (each player has their own keyboard); "input replication/blocking" hooks around `obj_time` for cutscenes. | Unchanged. | Unchanged for online play. The hook point after input sampling is used for scripted tests, and is where a local second input device would be routed (not implemented yet). |
| **Who is controllable** | Only `obj_mainchara` reads input and owns the camera. Susie/Ralsei are `obj_caterpillarchara`: they replay Kris's last 25 positions (`remx/remy/facing`), no input. | `obj_caterpillarchara` End Step is replaced by a copy of the player movement code driven by `controls` (1 = P2, 2 = P3); interactions are forwarded to `obj_mainchara` (`caterpillarInteracted`). Fixed mapping: P2 = Susie, P3 = Ralsei (detected by sprite id). No character selection. | Every player keeps controlling their own `obj_mainchara`, **drawn** as the chosen character (Draw event replaced); followers of played characters are hidden; duplicates allowed. | Everyone was Kris. | One ownership table (lobby). The local `obj_mainchara` *wears the character's walking sprites* by swapping its `dsprite/rsprite/usprite/lsprite` variables (the game reads them every step), keeping Kris's collision mask; other players are puppets; owned followers are hidden; unowned ones keep the original AI. Unique reservation per character. |
| **Camera** | Follows `obj_mainchara`. | One shared camera on P1; a "teleport everyone to P1" key (P) and noclip compensate. | Independent per player. | Independent per player. | Independent per player (each machine's own `obj_mainchara`). |
| **Remote Play** | — | The mod's "online" mode is Steam Remote Play / Parsec: **video streaming of one machine + remote input**. There is no state synchronisation at all. | Explicitly not Remote Play. | — | Not used. Recorded so nobody assumes Remote Play gives network multiplayer. |
| **Transport** | — | — | Raw UDP from GML (`network_create_socket_ext`), port-forwarding, own reliability layer in GML. | Sidecar: Steam lobby + Steam P2P (no port forwarding), unreliable only. | Sidecar keeps Steam (proven in two two-machine sessions) and adds a reliable ordered channel + multi-peer star. UDP backend for development/LAN. |
| **Lobby** | — | Hotkeys F1–F3 set the player count. | In-game F9 menu, join by IP. | In-game F2 overlay. | Native entry in the original chapter select + lobby screen in the game's style; in-chapter F2 panel remains as a view/fallback. |
| **World state** | All campaign state is globals; the save file is a positional dump of them (`scr_saveprocess`). Story flags: `global.flag[0..9998]`, `global.plot`. | Shared automatically (one process). | Tracks a table of globals, diffs against a shadow, sends changes; host's world wins; "plot never goes backwards" rule (added after a real softlock). | Not synchronised. | Same principle, independently implemented: tracked set = the save-file variables; client → host request, host validates → broadcast; plot monotonic; full snapshot for joiners. |
| **Inventory / equipment** | `global.item/keyitem/weapon/armor[13]`, `charweapon/chararmor1/2[4]`, derived `item*[4][4]`; changed in the `obj_darkcontroller` menu. | Shared (one process). | Synced as part of the variable table. | Not synchronised. | Part of the tracked set. The original menu is kept; entering its Equip page is gated by a permission (host, or Kris if the host allows). |
| **Room transitions** | Doors set `global.entrance`, `global.interact = 3`, `room_goto`; `obj_mainchara` Create places the player at marker A–X by `global.entrance`. | Followers simply come along. | Players roam independently; battles and story cutscenes *pull* everyone. | Independent. | Everyone follows every room change (this project's requirement): the mover announces room/entrance/world/position, the host orders it, the others enter through the same door logic. |
| **Cutscenes / dialogue** | Per-room event objects driven by `global.plot`/flags. | One process. | A large state machine (leading/following/waiting/watching), cutscene killing, post-battle rebuilds — and a long list of softlocks fixed case by case. | — | **Not mirrored yet.** State converges (flags/plot/room), but a cutscene plays only for the player who triggered it. See limitations. |
| **Battles** | `obj_battlecontroller`, in the same room. | Extra hearts for P2/P3, shared damage. | Full shared battles (turn gate, shared RNG seed, per-player SOUL, ~1000 lines). | — | **Not implemented.** A battle is fought by whoever started it; party HP/items still sync; players in a battle are not pulled to other rooms. |
| **Saves** | `filech<chapter>_<slot>`, `dr.ini`, Steam cloud. | Normal saves. | Host's world; "loading a save must not broadcast its flags". | Untouched. | Lobby picks one of the host's files; host loads it with the game's own `scr_load`; guests receive it in memory and can never write a save file during a session. |

## 2. What we reuse conceptually

- From the **local mod**: the proof that followers can be driven by a second input set, and the pattern
  "an input function takes a player index". This is the template for local co-op in our ownership layer.
- From the **network mod**: state-table diffing with a shadow copy, host-wins ordering, the monotonic
  plot rule, hiding the follower of a played character, hooks at function entry (`scr_saveprocess`).
  Its test reports are also the best available list of what goes wrong with cutscenes and battles.
- From the **original**: its own door/entrance logic for placing pulled players, `scr_load` for the
  host's save, `scr_depth` for draw order, the launcher's own transition for starting a chapter.

## 3. Where we deliberately differ

- **Steam instead of raw UDP + port forwarding.** GML has no Steam P2P access, so a sidecar is required;
  in exchange nobody opens a router port and lobbies/invites work.
- **Lobby before the game** rather than a hotkey menu inside it.
- **Unique character ownership** (the network mod removed reservation because its picker locked up with
  3+ players; our lobby has an explicit empty slot for rearranging instead).
- **Everyone follows room transitions** (requirement here) instead of independent exploration.
- **Reliability in the sidecar**, not in GML: tested deterministically offline (loss, duplication, reordering).

## 4. Licensing notes

- The network mod is GPL-3.0. Nothing was copied from it.
- `UndertaleModLib.dll` (bundled so the patcher can run on a player's machine) is **GPL-3.0**, Underanalyzer
  is MPL-2.0. A distributed package that links UndertaleModLib has to comply with the GPL; this repository
  currently has no licence file — choosing one (GPL-3.0 is the straightforward fit) is an open decision.
- The local mod's `.xdelta` files contain derived game data; they are git-ignored and never redistributed.
