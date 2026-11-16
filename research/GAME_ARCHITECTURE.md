# GAME_ARCHITECTURE.md

How DELTARUNE is built, with real object/script names from the shipping
`data.win` files. Names below are **[VERIFIED]** (present in `data.win`) unless
marked otherwise. Behaviour described from a name is **[ASSUMPTION]** until the
script is decompiled and annotated — decompilation is a Phase-0 to-do.

Extraction method: `tools/winparse.py` (our FORM/IFF parser) + UndertaleModTool
for code. Counts from Chapter 1: 353 objects, 147 rooms, 692 scripts.

---

## 1. Runtime & data model
- GameMaker Studio **2.3+**, **VM bytecode 17**. **[VERIFIED]**
- Each chapter is a **standalone game image** (`chapterN_windows\data.win`) booted
  by the launcher `DELTARUNE.exe`. **[VERIFIED]**
- Data file chunks of interest: `CODE` (VM bytecode), `OBJT` (objects), `ROOM`
  (rooms + instances), `SCPT`/`FUNC` (scripts/functions), `GLOB` (global scripts
  run at boot), `VARI` (variables), `STRG` (strings), `EXTN` (extensions).
  **[VERIFIED]**

## 2. Boot & global state
Global init scripts **[VERIFIED]**: `__init_global`, `__global_object_depths`,
`__init_view`, `__init_background`, `__init_d3d`, `ossafe_init`,
`scr_init_launch_parameters`, `snd_init`, `scr_84_init_localization`,
`scr_84_load_map_json`.
- DELTARUNE stores most mutable state in **`global.*` variables and
  `global.flag[]` arrays**. Story progress, inventory, party, and room state live
  here. **[ASSUMPTION — matches Undertale/DR convention; confirm via decompile]**
- **Implication for MP:** a large fraction of "world state" is global, not
  instance-local. Synchronizing `global.flag[]` deltas is likely the backbone of
  world/narrative sync (see `WORLD_SYNCHRONIZATION.md`).

## 3. Player & party system (critical)
**[VERIFIED] objects:**
- `obj_mainchara` — the **player-controlled leader** (Kris in the overworld).
  Movement + input handled in its Step event. **[ASSUMPTION]**
- `obj_heroparent` → `obj_herokris`, `obj_herosusie`, `obj_heroralsei` — the
  **party followers** that trail the leader.
- `obj_caterpillarchara` — the "caterpillar" trailing system that records the
  leader's path and makes followers walk it.
- `obj_face_parent`, `obj_face`, `obj_smallface` — portrait rendering.

**Why this matters:** DELTARUNE already renders **multiple character sprites that
follow a path** with correct depth sorting. Remote players can be implemented as
a new object (`obj_mp_remote`) modeled on `obj_heroparent`, driven by **network
state** instead of the caterpillar path. This de-risks remote rendering
substantially. **[PROPOSAL]**

**Single-player assumptions to break:**
- Input and camera are bound to the single `obj_mainchara`. **[ASSUMPTION]**
- Interactions assume "the protagonist" is the only actor (`scr_interact`).
- The caterpillar system assumes followers are AI, not networked humans.

## 4. Input & controls
**[VERIFIED]**: `scr_controls_default`, `scr_gamepad_axis_check`, keyboard/gamepad
handling; key-item scripts (`scr_keyitemcheck/get/remove/shift/info`).
- Input is read globally and applied to `obj_mainchara`. For MP, **local input
  must drive only the local player**; remote players are state-driven. **[PROPOSAL]**

## 5. Camera & rendering
**[VERIFIED] scripts:** `__init_view`, `__view_get`, `__view_set`,
`__view_set_internal`, `scr_outside_camera`.
- GMS2 **cameras/views** are used; a single active camera follows the leader.
  **[ASSUMPTION]**
- GMS2 supports up to 8 simultaneous view ports and arbitrary camera matrices,
  and cameras are fully scriptable (`camera_set_view_pos`, `view_camera[]`), so
  **a per-client camera that follows the local player is achievable without engine
  changes** — it's a matter of overriding which instance the camera tracks.
  **[PROPOSAL]** Details in `PLAYER_AND_CAMERA_SYSTEM.md`.

## 6. Rooms & transitions
**[VERIFIED]:** 147 rooms (Ch1); `obj_roomcontroller`; `obj_doorC`,
`obj_doorC_musfade` (door/transition objects); many `*_event` and `*cutscene`
objects are **room-local**.
- Room change uses GML `room_goto` wrapped by door objects. On room change,
  **non-persistent instances are destroyed and the new room's instances are
  created**; persistent state lives in `global.*`. **[ASSUMPTION]**
- **Implication:** two players in different rooms = two different sets of
  instances in two different GameMaker rooms. Sharing a world across rooms is
  therefore an *architectural* problem, not a toggle. See
  `WORLD_SYNCHRONIZATION.md` §"Different rooms".

## 7. Dialogue & cutscenes
**[VERIFIED]:** `obj_dialoguer`, `obj_writer` (typewriter text), `obj_face`,
`obj_event_manager`, `obj_event_manager_debug`, many `*cutscene` objects
(`obj_carcutscene`, `obj_kingcutscene`, …), `obj_event_room`.
- Cutscenes are typically **scripted state machines** that move the single
  protagonist, lock input, and advance flags. They assume **one controllable
  character**. **[ASSUMPTION]**
- **Implication:** during cutscenes/dialogue, MP must pick **one authoritative
  participant** (usually the interactor or the host) and put other players into a
  **spectating/locked** state to preserve narrative integrity. **[PROPOSAL]**

## 8. Interaction model
**[VERIFIED]:** `scr_interact`, `obj_interactable`, `obj_interactablesolid`,
`obj_solidblock`.
- Interaction = proximity + facing + confirm button on the leader. For MP, the
  **triggering player is the authority** for that interaction; the result (flag
  change, dialogue) is broadcast. Conflicts (two players interact same object)
  resolved by host ordering. **[PROPOSAL]**

## 9. Battle system (see `BATTLE_SYNCHRONIZATION.md` for depth)
**[VERIFIED] objects:**
- `obj_battlecontroller` — the battle state machine / turn manager.
- `obj_heart` — **the SOUL** the player controls in the bullet-board phase; plus
  `obj_moveheart`, `obj_returnheart`, `obj_heartmarker`, `obj_overworldheart`,
  `obj_spinheart`, `obj_heartshaper`.
- Bullet hierarchy: `obj_bulletparent`, `obj_bulletgenparent`,
  `obj_regularbullet`, `obj_collidebullet`, `obj_chasebullet`, plus many
  enemy-specific bullets (`obj_clubsbullet`, `obj_jigsawbullet`, …).
- Enemies: `obj_monsterparent` → `obj_dummyenemy`, `obj_ralseienemy`,
  `obj_clubsenemy`, bosses, etc.
- `scr_moveheart`, `scr_enemyblcon`.
- Battle scripts assume **one `obj_heart`** and reference it directly. **[ASSUMPTION]**

**Implication:** multiplayer battles require either N `obj_heart` instances with
per-player ownership, or one authoritative simulation broadcasting bullet/soul
state. Attack scripts that hardcode "the soul" must be shimmed. This is the
hardest subsystem.

## 10. Save system (see `SAVE_SYSTEM.md`)
**[VERIFIED]:** `scr_save`, `scr_load`, `scr_saveprocess`, `scr_saveprocess_ut`,
`scr_tempsave`, `scr_tempload`, `ossafe_savedata_save/load`,
`scr_chapter_save_file_exists`, `ossafe_file_text_*` wrappers.
- Saves are **line-based positional** files written via `ossafe_file_text_writeln`
  into `%LOCALAPPDATA%\DELTARUNE\filechN_slot`; global `dr.ini` holds
  cross-chapter flags. **[VERIFIED]**
- `scr_tempsave`/`scr_tempload` snapshot state to memory (used across battles /
  room reloads). **[ASSUMPTION — name-based; a useful hook for state capture.]**

## 11. Systems that assume "only one" (the MP work list)
| System | Single-X assumption | Where |
|---|---|---|
| Player/input | one controllable leader | `obj_mainchara`, `scr_controls_default` |
| Camera | one camera tracks the leader | `scr_outside_camera`, `__view_set` |
| Interaction | one interactor | `scr_interact` |
| Cutscenes | one protagonist | `obj_event_manager`, `*cutscene` |
| Battle SOUL | one `obj_heart` | battle scripts, bullet collision |
| Room | all action in one room | `room_goto`, `obj_doorC` |
| Save | one local campaign | `scr_save`/`scr_load` |

Each row is a concrete target for the Game Integration layer.

## 12. Phase-0 decompilation to-dos
Decompile & annotate these before Phase 1 locks the design:
1. `obj_mainchara` Create/Step (movement, input, how camera follows).
2. `scr_outside_camera` + `__view_set*` (camera ownership).
3. `obj_battlecontroller` Create/Step + `obj_heart` Step + `scr_moveheart`
   (soul ownership, turn flow).
4. `scr_save` + `scr_load` (exact line order → the save schema).
5. `obj_doorC` (room transition mechanics).
6. `obj_caterpillarchara` + `obj_heroparent` (follower rendering to reuse).
