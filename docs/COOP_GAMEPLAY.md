# Cooperative gameplay (v0.7): audit, design, status

Every player plays their own character in one shared game. This document records **what in the
original game each system builds on** (found by decompiling Chapters 1 and 2 and checking the same
code in 3–5), **how each system works**, and **exactly what was tested**.

Code: `src/game/common/` — `scr_mp_coop` (presence, AFK, settings, HUD, input gate), `scr_mp_exit`
(exits + ready checks), `scr_mp_dialog` (dialogue, choices, votes), `scr_mp_battle` (battles),
`scr_mp_world` (shared state, inventory, equipment), `scr_mp_chars` (characters, sprite alignment),
`common.hooks` (every place the original code is touched).

## 1. Stage A — what the original game does (and where we hook in)

| System | Original mechanism (decompiled) | DeltaCoop hook |
|---|---|---|
| Input | `obj_time` Begin Step fills `global.input_pressed/held[0..9]` (0 down, 1 right, 2 up, 3 left, 4 Z, 5 X, 6 C, 7–9 alternates); every `button1_p()`, `left_p()`… reads them | append to `obj_time_Step_1`: `mp_after_input()` → `mp_input_gate()`: each system may take presses away or inject the deciding player's presses **before any object reads input** |
| Text | `obj_dialoguer` → `obj_writer` copies `global.msg[]` into `nstring[]`; its Draw reads `button1_p()` (next page / close, when `halt != 0`) and `button2_h()` (show the page) | none in the writer: presses are gated/injected through the input arrays; writers are tracked by a hash of their pages |
| Choices | `obj_choicer_neo` / `obj_choicer_old`: arrows set `mychoice`, Z → User Event 0 (`global.choice = mychoice`), Alarm 0 continues with `scr_text(++global.msc)` | the decided value is applied through User Event 0 itself |
| Interaction | `obj_mainchara` Step finds the object in front and calls `scr_interact()` (→ its User Event 0) | regex into `scr_interact`: `mp_on_interact(id)` |
| Doors | all exits are children of `obj_doorparent`; `obj_mainchara` Step: `with (collision_rectangle(bbox…, obj_doorparent)) event_user(9)`; User Event 9 freezes the player, fades, sets `global.entrance` and `room_goto*` | that one line → `mp_door_touch(collision_rectangle(…))` |
| Collision | `obj_mainchara` keeps `mask_index` = Kris's walking sprite; sprites have a top-left origin; followers are drawn up/left of Kris's recorded position (`obj_caterpillarchara`: Susie −6/−16, others −4/−12 at Dark World scale) | `draw_self()` in `obj_mainchara` Draw → `mp_draw_self()` |
| Battle start | touching `obj_chaseenemy` (Ch.1) / `obj_overworldenemy_parent` (Ch.2+) → User Event 0 sets the flag, `global.encounterno`, spawns the transition; `obj_encounterbasic` builds the battle; scripted battles set `encounterno` themselves | prepend `mp_bt_touch(id)` to the enemy's User Event 0; prepend a hold to `obj_encounterbasic` Step (ready check) |
| Battle menu | `obj_battlecontroller` Step, `global.myfight == 0`: the slot `global.charturn` chooses via `bmenuno/bmenucoord`; `scr_nexthero` / `scr_prevhero` | none: owner-routed input |
| Attack timing | `obj_attackpress`: bolts per party slot (layout from `choose()`); `global.flag[13]` selects the original per-slot mode (Z/X/C → `scr_boltcheck(slot)`) or one button (`scr_boltcheck_onebutton`); a bar resolves when its bolts are gone → User Event 1 → hero attacks with `points` | prepend `mp_bt_reseed(1)` to Create; regex: coop presses → `mp_bt_attack_input()` (per-slot check, own bars only); resolve only own bars, send `points` |
| Rude Buster | `obj_rudebuster_bolt` Step: `button1_p() && bolt_timer >= 4` sets `chosen_bolt`; explodes at distance ≤ 40, damage bonus from `chosen_bolt` | regex: owner's raw Z only; explosion waits for the owner's timing |
| Soul / damage | one `obj_heart`; a bullet's User Event 5 → `scr_damage()` / `scr_damage_all()` on the bullet's `target` slot; game over when all are down | regex into both: `mp_bt_retarget()` (a hit on your soul hurts your character) |
| Enemy turn | monster Step at `global.mnfight == 1` picks target/attack with `choose()`; bullets use `random()` | reseed at the start of every enemy turn |
| Equipment | `obj_darkcontroller` (C menu): `menuno 2` = EQUIP, `submenu 10` = character row (`submenucoord[10]` → `charselect`), 11 = slot, 12–14 = inventory list; arrays `charweapon/chararmor1/2` ⇄ `weapon/armor` | input gate for submenu 10; the existing EQUIP entry check |
| Inventory | plain global arrays (`item`, `keyitem`, `weapon`, `armor`, `litem`, `pocketitem`) + `gold` | compare-and-swap in the shared state |
| Saves | `scr_saveprocess` | (v0.6) guests never write |

Reference screenshot `screenshots/reference1.png` shows the original EQUIP panel (the character's own
equipment above, the shared weapon list below). That is exactly the original menu, so it is **kept as
is** and restricted, instead of replaced.

## 2. The input gate (one place, every system)

`mp_input_gate()` runs right after the game sampled the keyboard:

1. records activity (AFK) and the player's raw Z (for character mechanics, see Rude Buster);
2. F2 panel open → the game sees no input;
3. battle → the menu belongs to the current slot's controller (others' presses removed, controller's
   presses injected at the same frame spacing);
4. text → only the dialogue authority's Z/X (others' removed; the authority's page turns injected);
5. EQUIP character row → arrows only move between characters this player may equip;
6. ready check / exit confirmation → Z/X confirm / withdraw (consumed so they do not also talk to an object).

Because every object reads the same arrays, this changes **who** presses, never **what the game does**
with a press: menus, text, timing and damage all run on the original code.

## 3. Systems

### Dialogue (Kris decides)
- **Authority** = the Kris player; the host when nobody (online) plays Kris.
- A writer is identified by an MD5 of its real pages (pages up to the one containing `%`).
- When the authority's writer turns page *n* (or closes), it sends `ADV(key, n)`. Another game with the
  same writer waiting on page *n* gets one Z injected → the game turns the page itself.
- A dialogue only one game runs (somebody checked an object) is **mirrored**: that game sends the pages
  (`DLG-BEGIN`); the others wait 20 frames for their own identical writer and otherwise open the same text
  with the game's own `obj_dialoguer` (player frozen, `free = 1` restores control). The logic behind the
  text runs **once**, in the game that owns it; results arrive through the shared state.
- Choices: the authority's pick is sent (`CHOICE`), cursor movement is mirrored; every game applies it
  through the choice box's own User Event 0. A mirror closes after the choice (the real dialogue continues
  in its game and is mirrored again).
- **Votes** (host option): for story choices (dialogues not started by checking an object) every player
  moves their own cursor and casts one vote with Z; the host counts online players only; majority wins; a
  tie goes to the Kris player's pick if it is among the tied options, else the lowest. A player who leaves
  stops being waited for.
- The source of a mirror leaving → the mirror closes; the Kris player leaving → the host moves text.

### Cooperative exits (Dying Light style)
- Walking into an exit **proposes** it; nothing moves. The host owns the proposal
  `{door, room, near[pid], ready[pid]}`.
- "Near" = the player's box within 36 px (×2 in the Dark World) of the door's box.
- Everyone near → confirmation phase; Z confirms, X withdraws, walking away withdraws **your**
  confirmation only. Players who are offline are not waited for.
- All online players near and confirmed → host `GO` → every game runs **that door's own User Event 9**:
  original fade, music fade, entrance marker. Nobody is ever moved to the door.
- No proposal for 45 frames with nobody near → dropped.
- With one player online (or no session) doors fire at once, as in the original.
- **Not gated**: room changes that are not doors (cutscenes, warps, falls, the game-over room). They keep
  the v0.6 host-ordered room follow, so nobody ends up in another room or story state; a player who
  reconnects is brought to the party's room by the snapshot.

### Ready checks
A host-run "everyone ready?" gate (`mp_ready_begin/mp_ready_done`, also for mods). Used before
**scripted battles** (host option): `obj_encounterbasic` holds with the party frozen and the battle markers
in place until every online player confirmed. Exits use their own confirmation (the same rules), so there
are not two competing ready mechanisms.

### Battles (one battle, everyone at the controls)
- **Start**: the game where a battle starts sends `BT-START`; the host gives it an id and a seed
  (`BT-GO`); the other games enter the same encounter — the touched enemy's own User Event 0 when that
  enemy exists there (same object index), else `obj_encounterbasic`.
- **Same randomness**: every game reseeds at the attack-bar creation and at the start of every enemy turn
  with `seed + turn·7919 + k·104729` → same bolt layout, enemy choices and bullet patterns.
- **Commands**: the controller of slot *s* = the player who owns `global.char[s]` and is in the battle;
  a character nobody plays → the Kris player (as in single player). Only the controller's presses act; they
  are sent with their exact frame gaps and injected elsewhere, so the original menu code makes the same
  choice in every game. Nobody can go "back" into a slot another player commands.
- **Attack timing**: Z presses only your own bars (`scr_boltcheck` on your slot — the original per-slot
  mode); your game resolves your bar and sends the points; other games hold that bar until the points
  arrive, then run the original User Event 1. Damage is computed by the original code from identical
  points.
- **Rude Buster**: only Susie's controller's Z counts (read before the text gate); the others' bolts wait
  (≤ 2 s) for that timing before exploding.
- **Souls**: everybody steers the `obj_heart` on their own screen; the others' souls are drawn in their
  colours (Kris red, Susie purple, Ralsei green, Noelle yellow) at the personal opacity setting, positions
  relative to the battle view (20 Hz). A hit on your soul damages **your** character (when it is down, the
  original retargeting, never onto a character another player protects). HP is shared state.
- **TP**: each game reports the TP its own soul grazed (`BT-GRAZE`); remote grazes received meanwhile are
  excluded from your report, so the sum is counted once.
- **Checkpoint**: the host sends enemy HP and mercy at the start of every turn; a game reaching that turn
  adopts them if they differ.
- **Game over**: all party members down in a game → that game runs `scr_gameover` too.
- **Disconnect**: the absent player's character **defends** every turn (the host injects DEFEND through
  the menu's own buttons) — predictable, nothing corrupted. The battle never waits for them.
- **Reconnect**: the host keeps every battle message; a returning player's game gets the battle so far
  and the host's turn, replays what it missed (inputs others already made for its slot win; its idle soul
  is invulnerable and reports no TP while catching up) and plays on with its character.

### Inventory and equipment
- One shared inventory (the original arrays). Items, equipment and money travel as **compare-and-swap
  batches**: a client sends `(value, value it replaced)`; the host accepts a batch only if everything is
  still what the client saw. Batches are per family (weapons, armour, items+money), so both sides of a
  swap are atomic and an unrelated pick-up is judged on its own.
- Two pick-ups into the same empty slot: the second goes to the next free slot (both kept).
- Two players taking the same weapon: the first wins, the second's swap is refused and reverted, and that
  player sees "Someone else got to it first".
- **EQUIP (C → EQUIP)**: the original menu; the character row only selects characters this player may
  equip — their own; plus characters nobody plays for the Kris player when the host enables it.

### Presence, HUD, AFK
- Each game computes its status (dialogue, battle, menu, checking an object, at the exit, confirmed,
  ready, voted, AFK) and sends it only when it changes (plus every 10 s).
- **AFK**: no input for the personal threshold (default 60 s) while free to act; reading, menus,
  battles and the F2 panel never count. Informational only: shown in the HUD and the exit/ready panels,
  it never confirms or moves anyone.
- HUD (top right): colour, character, player name, status or distance (nearby / close / far away / in
  another room / disconnected). Markers: a coloured arrow over each player, edge arrows for players
  off screen, a "!" over the object someone is checking. Names are drawn on the GUI layer (crisp).

### Personal settings (F2 → SETTINGS)
Other players' soul opacity (15–100 %), player names, player markers, player list, HUD opacity
(30–100 %), AFK threshold (15–600 s). Stored by the sidecar in `%LOCALAPPDATA%\DeltaCoop\prefs.json` —
never in the game's save folder, never sent to others. Host options are in the same list (and in the
chapter-select lobby): party votes on story choices, ready check before scripted battles, Kris equips
unplayed characters.

### Character collision
Root cause of "Susie walks on walls": her player object uses Kris's collision box (correct — every
character must fit through the same gaps and trigger the same things), but her taller sprite was drawn
from the same top-left corner, so her feet were drawn 7–8 sprite pixels below the box. Fix: draw the
sprite with its feet bottom and centre aligned with Kris's (from the sprites' bounding boxes): Susie
−3/−8 (Light) and −3/−7 (Dark, ×2 = −6/−14 px), Ralsei −2/−6 (= the game's own −4/−12), Noelle −2/−7.
The collision box, doors and triggers are unchanged; remote players use the same offset.

## 3b. Story coordination (0.7.1, after the first two-PC playtest - see docs/PLAYTEST_2026-11-17.md)

- **Presence is not ownership.** A character is in the story when the game's party (`global.char`)
  contains it (Kris always). A player whose character is absent **watches** (hidden, camera with the
  party, no doors/objects/bullets/soul) and takes over when the story adds the character.
- **Story events.** A scene that takes control in one game becomes the party's event (host-coordinated).
  The other games start their own copy (check the same object, or the protagonist at the same spot), hold
  the host's state updates while it runs, and wait until every copy has finished. During a scene
  everyone is shown as its protagonist with the game's own actors and followers.
- **Pre-game sequences** (Legend, intros, before a player object exists) are played by the host; the
  guests' games replay the host's presses.
- **Dialogue** additions: page reports, page barrier (Kris's press waits until everyone shows the page),
  catch-up after missed page turns, repeated identical lines each get their box.

## 4. Robustness
Every DeltaCoop entry point (controller events, the input hook) and every function the game's own code
calls through a hook runs inside `try/catch`; an error is logged once (`ERROR in …`, in the sidecar log)
and hooks fall back to the original behaviour. Game log lines go to the sidecar log, never to the save
folder.

## 5. Tested how (real games, `tools/coop_test.py`, `tools/coop_scenarios.py`)
All scenarios run patched copies of the game with their own save areas and UDP sidecars on one PC
(three instances for the 3-player scenarios). Results of the final run: `docs/BUILD_AND_TEST.md`.

| Scenario | Players | What it proves |
|---|---|---|
| `solo` | 1 | no session and a host-only session behave like the original (doors, text, a full battle) |
| `collision` | 2 | same collision box for Kris and Susie, same stopping points, sprite offsets |
| `exits` | 3 | proposal, gathering, AFK marker, confirmation, walking away resets only your confirmation, everyone leaves together |
| `exits2` | 3 | a player disconnecting at the exit does not block the party; two exits in a row; the returning player is brought along |
| `dialog` | 3 | mirrored text, only Kris advances, Kris's story choice applied everywhere, cursors follow |
| `dialog2` | 3 | Kris drops out → host moves text; the mirrored dialogue's owner drops out → mirrors close |
| `vote` | 3 | majority vote; tie after a disconnect → Kris decides |
| `battle` | 3 | one battle; per-player commands (others blocked); per-player bars with identical points; souls; identical enemy HP, HP and TP; disconnect → DEFEND; reconnect → catch-up with no HP/TP leak |
| `buster` | 2 | Rude Buster timed by Susie's player only; identical damage |
| `items` | 3 | simultaneous pick-ups, simultaneous take of one weapon, EQUIP menu locked to the own character |
| `ready` | 3 | scripted battle waits for every player's ready |
| `core`, `lobby`, `smoke` (Ch.2–5) | 2 | v0.6 behaviour unchanged |

## 6. Limitations (precise)
1. **Not tested between real machines over Steam** with this build (all of the above ran on one PC over
   loopback UDP). The Steam transport code is unchanged since v0.6.
2. **Only Chapter 1 battles are tested.** The hooks apply to Chapters 2–5 (all compile; the 2-player
   smoke test passes in each) but those chapters' battles, special SOUL modes (yellow/shooting SOULs,
   Ch.2+), and their bosses were not run cooperatively.
3. **Aimed bullets aim at your own soul** on your screen (patterns use the local `obj_heart`); bullets
   that do not aim are identical in every game.
4. **Cutscene movement is not mirrored**; text is. A cutscene that runs in every game (room-start events)
   stays page-locked; one that only one game runs shows its text everywhere, but NPC movement only there.
5. Enemy talk bubbles that time out on their own are not page-locked (they advance by timer).
6. A battle a player cannot join (in another room, or in a menu for 15 s) goes on without them: their
   character defends.
7. While Susie's story flag keeps her on autopilot in early Chapter 1 (`global.charauto[2]`), her player
   watches her attack automatically, as in the original.
8. "Story choice" for votes = a choice in a dialogue that was not started by checking an object; there is
   no per-choice importance table.
9. The ready check before battles covers battles that go through `obj_encounterbasic` without an enemy
   being touched; scripted battles that build the battle themselves start without it.
10. No host migration (unchanged).
