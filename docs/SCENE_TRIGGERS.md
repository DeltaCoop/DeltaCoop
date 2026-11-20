# Scene triggers - systematic pass (roadmap 4)

Generated tables at the end come from `python tools/scan_scene_triggers.py --out ...` (a static scan of the
decompiled chapters in `research_dump/`). Status as of 2026-11-21, 0.10.0-dev.

## Why this matters in co-op

Every game runs DELTARUNE's scenes itself. DeltaCoop shares a scene ("story event") when it notices that a
scene took control in one game: the host gives it an id, the other games in the room start their copy at the
same spot, shared-state updates are held while a copy runs (so a copy never acts on the owner's results
twice), and nobody walks off until every game is done. Two kinds of scenes escape a simple detector:

* **Room-entry scenes** take control in their **Create** event as the room starts (`global.interact = 1`).
  A door leaves `interact = 3`; the new room's player resets it to 0 unless the scene took it first, so the
  game goes 3 -> 1 and the old 0 -> 1 detector never saw the scene. **Fixed in milestone 39**: door (3) ->
  scene (1) is a scene start. Found through the playtest of 2026-11-20 evening (castle front: the Lancer scene
  ran unshared in both games; one copy added Susie after the shared world had her - party Kris, Susie, Susie).
  Verified with the real scene (`lancer_scene_real`, local, 6/6). Some Create events in the list are not
  room-entry scenes (menus created on demand, e.g. `obj_savemenu`, doors): the list is a superset.
* **Position scenes** start when the **local** player's position meets a condition (`obj_mainchara.x >= N`).
  In a session `obj_mainchara` is each game's own player, so the scene starts where *that* player walks. The
  scene is shared when it starts in one game (the others start their copy at the owner's spot). What stays
  open: a scene whose *later* steps read the local player again (chapter 1's lobby chase, the closet and the
  Thrash scenes read Kris since 0.9+), and a non-Kris player walking into a trigger first (the scene then
  starts at their position; the copies follow).

## Also fixed with this pass

* A touched enemy's battle intro (the "!" and slide, `interact = 1` for more than 15 frames) was mistaken
  for a party scene: the other games were moved onto the toucher's spot - where the enemy is - and later
  fought the same encounter again (playtest log 20:04:59-20:08:41). Milestone 36: no scene candidate while a
  battle starts (`mp_bt_starting`).

## Remaining work (roadmap 4)

* Walk the position-trigger table chapter by chapter and mark which scenes read the local player after they
  started (candidates for `mp_kris_x/y`, like the 0.9 lobby chase fix).
* Real-room runs of the most visited room-entry scenes of chapters 2-5 (only chapter 1's castle front has a
  real-room scenario so far).

## Chapter 1

Room-entry (19): `obj_carcutscene`, `obj_classscene`, `obj_darkcastle_event`, `obj_darkdoor`, `obj_darklanding`, `obj_darkphone_event`, `obj_darkwakeevent`, `obj_elevatorcontroller`, `obj_event_room`, `obj_flowershop_event`, `obj_fountainkris`, `obj_insideclosetcutscene`, `obj_kingcutscene`, `obj_krisroom`, `obj_lancerslideevent`, `obj_rudy`, `obj_savemenu`, `obj_schoollobbycutscene`, `obj_unusedclassevent`

Position triggers (50):

| event | line | condition |
|---|---|---|
| `obj_alphysalley_event_Step_0` | 3 | `obj_mainchara.y <= 160` |
| `obj_boxpuzzle_event_Step_0` | 179 | `obj_mainchara.x < 70` |
| `obj_cloverpuzzle_event_Step_0` | 41 | `obj_mainchara.y <= 80` |
| `obj_darkdoorevent_Step_0` | 5 | `obj_mainchara.x >= 220 && global.interact == 0` |
| `obj_darkdoorevent_Step_0` | 34 | `obj_mainchara.y <= 200 && global.interact == 0` |
| `obj_dustpile_susie_Step_0` | 180 | `obj_mainchara.x < 560` |
| `obj_dustpile_susie_Step_0` | 191 | `obj_mainchara.x > 1760` |
| `obj_elevatorcontroller_Step_0` | 707 | `obj_mainchara.x != kremx \|\| obj_mainchara.y != kremy` |
| `obj_event_room_Step_0` | 3 | `obj_mainchara.x >= x && global.interact == 0 && con == 0` |
| `obj_event_room_Step_0` | 215 | `obj_mainchara.x <= 30 && global.interact == 0 && con == 0` |
| `obj_event_room_Step_0` | 244 | `obj_mainchara.x <= 30 && global.interact == 0 && con == 0 && global.plot <= 240` |
| `obj_event_room_Step_0` | 262 | `obj_mainchara.y <= 280 && global.interact == 0 && con == 0` |
| `obj_event_room_Step_0` | 296 | `obj_mainchara.x <= 30 && global.interact == 0 && con == 0` |
| `obj_event_room_Step_0` | 430 | `obj_mainchara.y <= 40 && global.plot < 85 && global.interact == 0 && con == 1` |
| `obj_flowershop_event_Step_0` | 211 | `obj_mainchara.y >= 180 && global.interact == 0` |
| `obj_getsusieevent_Step_0` | 3 | `obj_mainchara.x >= (x - 80) && global.interact == 0` |
| `obj_getsusieevent_Step_0` | 171 | `rcon == 1 && obj_mainchara.x >= 80 && global.interact == 0` |
| `obj_hathyfightevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1300 && obj_mainchara.y > 900 && global.interact == 0` |
| `obj_insideclosetcutscene_Step_0` | 33 | `global.interact == 0 && obj_mainchara.x <= 70` |
| `obj_insideclosetcutscene_Step_0` | 86 | `con == 4 && obj_mainchara.x >= 270 && global.interact == 0` |
| `obj_insideclosetcutscene_Step_0` | 123 | `con == 7 && obj_mainchara.x >= 450 && global.interact == 0` |
| `obj_insideclosetcutscene_Step_0` | 161 | `con == 10 && obj_mainchara.x >= 630 && global.interact == 0` |
| `obj_kingcutscene_Step_0` | 3301 | `con == 700 && global.plot >= 243 && global.interact == 0 && obj_mainchara.x >= 1900` |
| `obj_lancerchase2_Step_0` | 15 | `global.interact == 0 && obj_mainchara.x >= 100` |
| `obj_lancerchaseevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1060 && global.interact == 0` |
| `obj_npc_puzzlemaster1_Step_0` | 53 | `obj_mainchara.y <= 270 && global.interact == 0` |
| `obj_ralsei_runevent_Step_2` | 12 | `obj_mainchara.y > 760 && con == 0 && global.interact == 0` |
| `obj_rurus_checker_event_Step_0` | 3 | `obj_mainchara.x >= x && global.interact == 0` |
| `obj_rurus_event_Step_0` | 13 | `obj_mainchara.x >= 125 && cinstancecheck == 1` |
| `obj_rurus_event_Step_0` | 251 | `obj_mainchara.x >= 125 && cinstancecheck == 1` |
| `obj_scarelancerevent_Step_0` | 3 | `obj_mainchara.x >= tx && global.interact == 0` |
| `obj_schoollobbycutscene_Step_0` | 713 | `obj_mainchara.y <= 80 && global.interact == 0` |
| `obj_schoollobbycutscene_Step_0` | 773 | `obj_mainchara.x >= 560 && global.interact == 0` |
| `obj_schoollobbycutscene_Step_0` | 794 | `obj_mainchara.y >= 300 && global.interact == 0` |
| `obj_schoollobbycutscene_Step_0` | 823 | `obj_mainchara.y >= 320` |
| `obj_suitspuzzle_event_Step_0` | 131 | `con == 9 && obj_mainchara.x < 40 && global.interact == 0` |
| `obj_susieandlancer_event_Step_0` | 5 | `obj_mainchara.x >= x` |
| `obj_susieandlancer_event_Step_0` | 864 | `global.plot < 150 && con == 99 && global.interact == 0 && obj_mainchara.x <= 80` |
| `obj_thrashafter_event_Step_0` | 3 | `obj_mainchara.x >= (x - 140) && global.interact == 0` |
| `obj_thrashafter_follow_Step_0` | 40 | `obj_mainchara.x >= 500 && global.interact == 0 && global.flag[229] < 3` |
| `obj_thrashafter_follow_Step_0` | 69 | `obj_mainchara.x >= 1400 && global.interact == 0 && global.flag[229] < 4` |
| `obj_thrashafter_follow_Step_0` | 90 | `obj_mainchara.x >= 99999 && global.interact == 0 && global.flag[229] < 5` |
| `obj_thrashafter_follow_Step_0` | 110 | `obj_mainchara.x >= 360 && global.interact == 0 && global.flag[229] < 6` |
| `obj_thrashafter_follow_Step_0` | 126 | `obj_mainchara.x >= 1200 && global.interact == 0 && global.flag[229] < 7` |
| `obj_thrashafter_follow_Step_0` | 154 | `obj_mainchara.x >= 360 && global.interact == 0 && global.flag[229] < 8` |
| `obj_thrashafter_follow_Step_0` | 185 | `obj_mainchara.x >= 800 && global.interact == 0 && global.flag[229] < 9` |
| `obj_thrashafter_follow_Step_0` | 207 | `obj_mainchara.x >= 1200 && global.interact == 0 && global.flag[229] < 10` |
| `obj_thrashafter_follow_Step_0` | 221 | `obj_mainchara.x >= 720 && global.interact == 0 && global.flag[229] < 11` |
| `obj_thrashafter_follow_Step_0` | 253 | `obj_mainchara.x >= 1600 && global.interact == 0 && global.flag[229] < 12` |
| `obj_town_event_Step_0` | 69 | `obj_mainchara.x <= 1060 \|\| obj_mainchara.x >= 1200 \|\| obj_mainchara.y >= 120` |

## Chapter 2

Room-entry (17): `obj_bullettester`, `obj_ch2_lw_cutscenes_short`, `obj_ch2_scene26_powers_combined`, `obj_ch2_scene26_powers_combined_old`, `obj_ch2_scene8`, `obj_classscene`, `obj_darkdoor`, `obj_darklanding`, `obj_darkphone_event`, `obj_fountainkris`, `obj_fountainkris_ch2_sideb`, `obj_krisroom`, `obj_lancerslideevent`, `obj_npc_city_cheese`, `obj_rudy`, `obj_savemenu`, `obj_unusedclassevent`

Position triggers (88):

| event | line | condition |
|---|---|---|
| `obj_ch2_city01_Step_0` | 1 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_city01_Step_0` | 248 | `leaverightattempt == 0 && obj_mainchara.x > 520` |
| `obj_ch2_city04_Step_0` | 1 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_city04_Step_0` | 54 | `con == 20 && obj_mainchara.x > 1440` |
| `obj_ch2_city05_Step_0` | 5 | `obj_mainchara.x > 450 && con == -1` |
| `obj_ch2_city07_Step_0` | 1 | `obj_mainchara.x > (x - 60) && con == -1` |
| `obj_ch2_city07_Step_0` | 1106 | `explore && obj_mainchara.x < 50 && global.interact == 0` |
| `obj_ch2_city08_Step_0` | 3 | `obj_mainchara.x >= x && con == -1` |
| `obj_ch2_city_berdly_Step_0` | 5 | `obj_mainchara.x >= 310 && con == -1` |
| `obj_ch2_city_car_a_Step_0` | 1 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_city_noelle_monologue_Step_0` | 26 | `con == 0 && obj_mainchara.x > 150` |
| `obj_ch2_lw_cutscenes_short_Step_0` | 154 | `con == 50 && obj_mainchara.y >= 150 && global.interact == 0` |
| `obj_ch2_room_castle_1f_Step_0` | 1 | `obj_mainchara.y < y && con == -1` |
| `obj_ch2_room_castle_2f_Step_0` | 1 | `(obj_mainchara.x > x && global.plot == 13) && global.interact == 0` |
| `obj_ch2_room_castle_2f_Step_0` | 38 | `(obj_mainchara.x < x && global.plot == 14) && global.interact == 0` |
| `obj_ch2_room_castle_2f_Step_0` | 56 | `(obj_mainchara.x < x && global.plot == 15 && global.flag[432] == 0) && global.interact == 0` |
| `obj_ch2_room_castle_susie_Step_0` | 1 | `obj_mainchara.y < y && con == -1` |
| `obj_ch2_room_castle_transformed_Step_0` | 3 | `obj_mainchara.y < 1220` |
| `obj_ch2_room_dungeon_2f_Step_0` | 1 | `obj_mainchara.x < x && global.flag[301] == 1` |
| `obj_ch2_room_mansion_3f_Step_0` | 1 | `obj_mainchara.x >= 415 && con == -1` |
| `obj_ch2_room_mansion_kitchen_Step_0` | 3 | `obj_mainchara.x < 280 && con == -1` |
| `obj_ch2_room_schoollobby_Step_0` | 3 | `obj_mainchara.y >= 345 \|\| obj_mainchara.x < 360 \|\| obj_mainchara.x > 600` |
| `obj_ch2_room_town_hospital_Step_0` | 342 | `con == 60 && obj_mainchara.y >= 200 && global.interact == 0` |
| `obj_ch2_room_town_mid_diner_Step_0` | 1 | `obj_mainchara.x <= 620 && obj_mainchara.x > 590 && obj_mainchara.y < (y + 6) && con == -1` |
| `obj_ch2_room_town_shelter_Step_0` | 18 | `obj_mainchara.y >= 1130 && (obj_mainchara.x > 80 && obj_mainchara.x < 230) && con == -1` |
| `obj_ch2_room_town_south_Step_0` | 3 | `obj_mainchara.y < 70` |
| `obj_ch2_room_town_south_alphys_Step_0` | 1 | `scr_havechar(2) && obj_mainchara.x < x && con == -1 && global.flag[336] == 0` |
| `obj_ch2_room_town_south_alphys_Step_0` | 56 | `obj_mainchara.x > (x + 40) && global.flag[336] == 1` |
| `obj_ch2_scene11a_Step_0` | 1 | `obj_mainchara.x > 400 && obj_mainchara.y < 300 && con == -1` |
| `obj_ch2_scene11b_Step_0` | 330 | `con == 5 && obj_mainchara.x >= 1120 && global.plot < 65.5` |
| `obj_ch2_scene13_Step_0` | 1 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_scene19a_Step_0` | 8 | `obj_mainchara.x >= 20 && con == -1` |
| `obj_ch2_scene19b_Step_0` | 8 | `obj_mainchara.x >= x && con == -1` |
| `obj_ch2_scene20_Step_0` | 8 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_scene21_Step_0` | 1 | `obj_mainchara.x > x && con == -1` |
| `obj_ch2_scene23a_Step_0` | 1 | `obj_mainchara.x > 240 && con == -1` |
| `obj_ch2_scene25_Step_0` | 22 | `obj_mainchara.x > 650 && con == -1` |
| `obj_ch2_scene26_Step_0` | 1 | `obj_mainchara.x > 1120 && con == -1` |
| `obj_ch2_scene26_Step_0` | 909 | `obj_mainchara.x < 1650` |
| `obj_ch2_scene26_Step_0` | 928 | `obj_mainchara.x > 2300` |
| `obj_ch2_scene28b_Step_0` | 621 | `con == 51 && obj_mainchara.y >= 186` |
| `obj_ch2_scene30a_Step_0` | 1 | `obj_mainchara.x > 140 && obj_mainchara.x < 200 && obj_mainchara.y < y && con == -1 && cantrigger` |
| `obj_ch2_scene30b_Step_0` | 255 | `obj_mainchara.y < 100 && obj_mainchara.x < 170` |
| `obj_ch2_scene30b_Step_0` | 263 | `obj_mainchara.y < 160 && obj_mainchara.x > 568` |
| `obj_ch2_scene4_Step_0` | 187 | `obj_mainchara.y <= 200 && global.interact == 0` |
| `obj_ch2_scene6_Step_0` | 1 | `con == 0 && obj_mainchara.y >= (y - 26) && global.interact == 0` |
| `obj_ch2_scene9_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 540` |
| `obj_ch2_scene9_Step_0` | 6 | `con == 99 && obj_mainchara.x >= 540` |
| `obj_ch2_scene_sideb_noelleroom_Step_0` | 1 | `con == 0 && obj_mainchara.x > (x - 6) && global.interact == 0` |
| `obj_ch2_sceneex1_Step_0` | 1 | `obj_mainchara.x >= 970 && obj_mainchara.x <= 1020 && obj_mainchara.y < 180 && con == -1 && global.flag[309] < ` |
| `obj_ch2_sceneex1_Step_0` | 9 | `con == -1 && global.flag[358] == 1 && obj_mainchara.x <= 900` |
| `obj_ch2_sceneex3_Step_0` | 1 | `obj_mainchara.x < 550 && con == -1` |
| `obj_ch2_town_graveyard_Step_0` | 3 | `con == -1 && obj_mainchara.x > 465` |
| `obj_controller_city_cheesemaze_Step_0` | 11 | `obj_mainchara.x >= trigX && eventTriggered == 0` |
| `obj_controller_city_mice2_Step_0` | 7 | `icon == 0 && obj_mainchara.x >= 278` |
| `obj_controller_city_mice2_Step_0` | 84 | `icon == 0 && obj_mainchara.x >= 278` |
| `obj_controller_city_mice2_Step_0` | 478 | `obj_mainchara.x <= 220` |
| `obj_controller_city_mice2_Step_0` | 607 | `obj_mainchara.x <= 220` |
| `obj_controller_dw_city_big_2_Step_0` | 264 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 272 | `obj_mainchara.x >= 698` |
| `obj_controller_dw_city_big_2_Step_0` | 472 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 557 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 565 | `obj_mainchara.x >= 698` |
| `obj_controller_dw_city_big_2_Step_0` | 587 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 675 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 731 | `obj_mainchara.y <= 1020` |
| `obj_controller_dw_city_big_2_Step_0` | 739 | `obj_mainchara.x > 880` |
| `obj_controller_dw_city_big_2_Step_0` | 817 | `obj_mainchara.x > 1000 \|\| obj_mainchara.x < 420` |
| `obj_controller_dw_mansion_bridges_funny_Step_0` | 129 | `enemySwatch.x <= (obj_mainchara.x + obj_mainchara.sprite_width + 8)` |
| `obj_controller_dw_mansion_single_pot_Step_0` | 1 | `obj_mainchara.x > 120 && con == 0` |
| `obj_cutscene_test_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_dogcar_controller_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x` |
| `obj_dw_leave_Step_0` | 87 | `global.interact == 0 && obj_mainchara.y <= (obj_markerX.y - 8)` |
| `obj_example_cutscene_Step_0` | 1 | `bon == 0 && obj_mainchara.x >= (x - 100) && global.interact == 0` |
| `obj_example_cutscene_Step_0` | 5 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_b_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_old_Step_0` | 8 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_lancerchaseevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1060 && global.interact == 0` |
| `obj_npc_conbini_Step_0` | 1 | `con == -1 && obj_mainchara.x < 130` |
| `obj_npc_conbini_Step_0` | 5 | `con == 0 && obj_mainchara.x > 140 && global.interact == 0 && !d_ex()` |
| `obj_npc_puzzlemaster1_Step_0` | 53 | `obj_mainchara.y <= 270 && global.interact == 0` |
| `obj_onion_event_Step_0` | 44 | `obj_mainchara.x > x` |
| `obj_room_dw_city_postbaseball_Step_0` | 37 | `obj_mainchara.x <= 300 && obj_mainchara.y >= 460 && obj_mainchara.y <= 600` |
| `obj_room_dw_city_postbaseball_Step_0` | 119 | `obj_mainchara.y >= 450 && obj_mainchara.y <= 460` |
| `obj_room_dw_city_postbaseball_Step_0` | 1136 | `obj_mainchara.x < (bucketpillar.x - 120)` |
| `obj_town_event_Step_0` | 69 | `obj_mainchara.x <= 1060 \|\| obj_mainchara.x >= 1200 \|\| obj_mainchara.y >= 120` |
| `obj_unusedclassevent_Step_0` | 175 | `obj_mainchara.y <= (obj_markerC.y - 15) && global.interact == 0` |
| `obj_weirdroute_manipulator_Step_0` | 22 | `obj_mainchara.x < (room_width / 2) && global.interact == 0` |

## Chapter 3

Room-entry (27): `obj_GSA02_B0`, `obj_b3bintro`, `obj_bullettester`, `obj_bullettester_new`, `obj_ch3_BTB06`, `obj_ch3_PTB02`, `obj_ch3_gachaunknown`, `obj_ch3_green_room_racing_game`, `obj_ch3_man_controller`, `obj_classscene`, `obj_darkdoor`, `obj_darklanding`, `obj_darkphone_event`, `obj_dw_ch3_teevie_quiz_controller`, `obj_fountainkris`, `obj_gameshow_nameentry`, `obj_krisroom`, `obj_lancerslideevent`, `obj_rhythmgame_editor`, `obj_room_curtain`, `obj_room_interstitial`, `obj_rudy`, `obj_savemenu`, `obj_shadow_mantle_enemy_outro`, `obj_susiezilla_gamecontroller`, `obj_unusedclassevent`, `obj_victory_minigame`

Position triggers (50):

| event | line | condition |
|---|---|---|
| `obj_ch3_BTB04_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 1120` |
| `obj_ch3_BTB04_Step_0` | 204 | `con == 10 && obj_mainchara.x >= 1240` |
| `obj_ch3_GSB05_Step_0` | 74 | `obj_mainchara.x >= 1120` |
| `obj_ch3_PGS01B_Step_0` | 1 | `con == 0 && obj_mainchara.x >= 1260 && obj_mainchara.y >= 1050 && global.interact == 0` |
| `obj_ch3_PGS01C_Step_0` | 1 | `con == 0 && obj_mainchara.x > 1315 && obj_mainchara.y >= 810 && !d_ex()` |
| `obj_ch3_PTB02_Step_0` | 31 | `con == 0 && obj_mainchara.x >= 1840 && global.interact == 0` |
| `obj_ch3_PTB02_Step_0` | 1103 | `con == 60 && obj_mainchara.x >= (7100 - grand_door_offset)` |
| `obj_ch3_man_controller_Step_0` | 35 | `obj_mainchara.x < 320` |
| `obj_ch3_man_controller_Step_2` | 28 | `obj_mainchara.y > 406` |
| `obj_cutscene_test_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_dw_b3bs_zapper_a_Step_0` | 3 | `obj_mainchara.x >= 240` |
| `obj_dw_b3bs_zapper_a_Step_0` | 156 | `global.interact == 0 && !d_ex() && i_ex(1186) && obj_mainchara.x > 740` |
| `obj_dw_ch3_teevie_quiz_controller_Step_0` | 5 | `con == 0 && global.interact == 0 && abs((quiz_screen.x + 220) - obj_mainchara.x) < 20 && obj_mainchara.y >= qu` |
| `obj_dw_leave_Step_0` | 87 | `global.interact == 0 && obj_mainchara.y <= (obj_markerX.y - 8)` |
| `obj_example_cutscene_Step_0` | 1 | `bon == 0 && obj_mainchara.x >= (x - 100) && global.interact == 0` |
| `obj_example_cutscene_Step_0` | 5 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_b_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_old_Step_0` | 8 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_lancerchaseevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1060 && global.interact == 0` |
| `obj_npc_conbini_Step_0` | 1 | `con == -1 && obj_mainchara.x < 130` |
| `obj_npc_conbini_Step_0` | 5 | `con == 0 && obj_mainchara.x > 140 && global.interact == 0 && !d_ex()` |
| `obj_npc_puzzlemaster1_Step_0` | 53 | `obj_mainchara.y <= 270 && global.interact == 0` |
| `obj_onion_event_Step_0` | 44 | `obj_mainchara.x > x` |
| `obj_room_castle_1f_Step_0` | 1 | `obj_mainchara.y < y && con == -1` |
| `obj_room_castle_2f_Step_0` | 1 | `(obj_mainchara.x > x && global.plot == 13) && global.interact == 0` |
| `obj_room_castle_2f_Step_0` | 38 | `(obj_mainchara.x < x && global.plot == 14) && global.interact == 0` |
| `obj_room_castle_2f_Step_0` | 56 | `(obj_mainchara.x < x && global.plot == 15 && global.flag[432] == 0) && global.interact == 0` |
| `obj_room_castle_town_Step_0` | 3 | `obj_mainchara.y < 1220` |
| `obj_room_dungeon_2f_Step_0` | 1 | `obj_mainchara.x < x && global.flag[301] == 1` |
| `obj_room_interstitial_Step_0` | 5 | `con == 1 && obj_mainchara.x < 18` |
| `obj_room_interstitial_Step_0` | 109 | `con == 45 && global.interact == 0 && obj_mainchara.x < 400` |
| `obj_room_interstitial_Step_0` | 484 | `con == 130 && obj_mainchara.x < 16` |
| `obj_room_puzzle_closet_1a_Step_0` | 5 | `con == 0 && global.interact == 0 && obj_mainchara.x >= 460` |
| `obj_room_teevie_bonus_zone_Step_0` | 7 | `obj_mainchara.x >= 1430 && global.interact == 0` |
| `obj_room_teevie_chef_Step_0` | 7 | `obj_mainchara.x >= 630 && global.interact == 0` |
| `obj_room_teevie_chef_Step_0` | 478 | `con == 50 && obj_mainchara.x >= 1480 && global.interact == 0` |
| `obj_room_teevie_cowboy_after_02_Step_0` | 33 | `con == 4 && obj_mainchara.x >= 450 && global.interact == 0` |
| `obj_room_teevie_cowboy_intro_01_Step_0` | 7 | `obj_mainchara.y < 315 && obj_mainchara.x >= 320` |
| `obj_room_teevie_cowboy_intro_02_Step_0` | 7 | `obj_mainchara.y < 315 && obj_mainchara.x >= 320` |
| `obj_room_teevie_large_02_Step_0` | 5 | `con == 0 && obj_mainchara.y >= 1040 && obj_mainchara.x >= 1080 && global.interact == 0` |
| `obj_room_teevie_stealth_c_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 520 && global.interact == 0` |
| `obj_room_town_hospital_Step_0` | 342 | `con == 60 && obj_mainchara.y >= 200 && global.interact == 0` |
| `obj_room_town_mid_diner_Step_0` | 1 | `obj_mainchara.x <= 620 && obj_mainchara.x > 590 && obj_mainchara.y < (y + 6) && con == -1` |
| `obj_room_town_shelter_Step_0` | 18 | `obj_mainchara.y >= 1130 && (obj_mainchara.x > 80 && obj_mainchara.x < 230) && con == -1` |
| `obj_room_town_south_Step_0` | 3 | `obj_mainchara.y < 70` |
| `obj_room_town_south_alphys_Step_0` | 1 | `scr_havechar(2) && obj_mainchara.x < x && con == -1 && global.flag[336] == 0` |
| `obj_room_town_south_alphys_Step_0` | 56 | `obj_mainchara.x > (x + 40) && global.flag[336] == 1` |
| `obj_town_event_Step_0` | 69 | `obj_mainchara.x <= 1060 \|\| obj_mainchara.x >= 1200 \|\| obj_mainchara.y >= 120` |
| `obj_town_graveyard_Step_0` | 3 | `con == -1 && obj_mainchara.x > 465` |
| `obj_unusedclassevent_Step_0` | 175 | `obj_mainchara.y <= (obj_markerC.y - 15) && global.interact == 0` |

## Chapter 4

Room-entry (42): `obj_bullettester`, `obj_bullettester_new`, `obj_ch4_DCA04`, `obj_ch4_DCA08D`, `obj_ch4_DCA12`, `obj_ch4_DCB02`, `obj_ch4_DCC00_cupstack`, `obj_ch4_DCC01`, `obj_ch4_DCC03`, `obj_ch4_DCC04`, `obj_ch4_PDC01A`, `obj_ch4_churchb_fountain`, `obj_classscene`, `obj_darkdoor`, `obj_darklanding`, `obj_darkphone_event`, `obj_dw_church_a_intro1`, `obj_dw_church_arena`, `obj_dw_church_cupstack`, `obj_dw_church_knightclimb`, `obj_dw_church_knightclimbpost`, `obj_dw_church_organ`, `obj_dw_church_waterfalltearoom`, `obj_dw_churchb_darkclimb`, `obj_dw_churchb_gersonchase`, `obj_dw_churchc_titanclimb1_post`, `obj_dw_churchc_titanclimb2_post`, `obj_fountainkris`, `obj_homealone_basement_garland`, `obj_homealone_vent_loader`, `obj_kris_pianopuppet`, `obj_krisroom`, `obj_lancerslideevent`, `obj_noellehouse_basement`, `obj_rhythmgame_editor`, `obj_room_castle_area_1`, `obj_room_castle_tv_zone_battle`, `obj_rudy`, `obj_savemenu`, `obj_tower_falling_kris_falls`, `obj_unusedclassevent`, `obj_victory_minigame`

Position triggers (58):

| event | line | condition |
|---|---|---|
| `obj_ch4_DCA01_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 240 && global.interact == 0` |
| `obj_ch4_DCA01_Step_0` | 244 | `con == 3 && customcon == 1 && obj_mainchara.y < 230 && global.interact == 0` |
| `obj_ch4_DCA05_Step_0` | 8 | `obj_mainchara.x < leftbit \|\| obj_mainchara.x > rightbit` |
| `obj_ch4_DCA05_Step_0` | 28 | `con == 0 && global.interact == 0 && !d_ex() && obj_mainchara.x < 210` |
| `obj_ch4_DCA05_Step_0` | 502 | `obj_mainchara.x > 570` |
| `obj_ch4_DCA08A_Step_0` | 8 | `(!diffroom && (con == 0 && obj_mainchara.y <= 230 && obj_mainchara.x <= 230)) \|\| (diffroom && con == 0)` |
| `obj_ch4_DCA08D_Step_0` | 624 | `con == 40 && !d_ex() && customcon == 1 && global.interact == 0 && obj_mainchara.x < (1730 + rmx)` |
| `obj_ch4_DCA09_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 400 && global.interact == 0` |
| `obj_ch4_DCC01_Step_0` | 5 | `con == 0 && obj_mainchara.y <= starting_y_pos && global.interact == 0` |
| `obj_ch4_DCC03_Step_0` | 658 | `obj_mainchara.x >= 4310 && global.interact == 0` |
| `obj_ch4_LWF01_Step_0` | 173 | `con == 10 && obj_mainchara.y >= 570` |
| `obj_ch4_LWF02_Step_0` | 80 | `obj_mainchara.x <= 80 \|\| obj_mainchara.y >= 450 \|\| obj_mainchara.y < 200` |
| `obj_ch4_LWF03_Step_0` | 598 | `obj_mainchara.x < 160 && obj_mainchara.y < 80` |
| `obj_ch4_PDC01C_Step_0` | 5 | `con == 0 && global.plot == 10 && obj_mainchara.x < 395` |
| `obj_ch4_PDC02_Step_0` | 3 | `leave_con == 0 && obj_mainchara.y >= 170` |
| `obj_ch4_PDC04_Step_0` | 842 | `leave_con == 0 && obj_mainchara.y >= 560` |
| `obj_ch4_PDC06A_Step_0` | 3 | `leave_con == 0 && obj_mainchara.x >= 1800` |
| `obj_ch4_PDC07_Step_0` | 12 | `con == 0 && obj_mainchara.x <= 322` |
| `obj_ch4_PDC08_Step_0` | 3 | `leave_con == 0 && obj_mainchara.x >= 610` |
| `obj_ch4_PDC09_Step_0` | 3 | `leave_con == 0 && obj_mainchara.x >= 770` |
| `obj_ch4_PDC13B_Step_0` | 1 | `global.plot == 75 && con == 0 && obj_mainchara.y >= 490` |
| `obj_ch4_PDC14A_bathroom_Step_0` | 154 | `global.facing != 2 && (obj_mainchara.x < kris_fall_x \|\| obj_mainchara.y != kris_fall_y)` |
| `obj_ch4_PDC14B_Step_0` | 3 | `leave_con == 0 && obj_mainchara.y <= 220 && obj_mainchara.x >= 290 && obj_mainchara.x < 350` |
| `obj_ch4_PDC14B_Step_0` | 306 | `obj_mainchara.x >= 880 && global.interact == 0` |
| `obj_ch4_PDC14B_Step_0` | 492 | `con == 60 && obj_mainchara.x >= 800` |
| `obj_ch4_PDC14C_Step_0` | 959 | `con == 31 && obj_mainchara.x >= 720 && obj_mainchara.y >= 460` |
| `obj_cutscene_test_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_dw_church_arena_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 410 && global.interact == 0 && !d_ex()` |
| `obj_dw_church_arena_Step_0` | 1204 | `con == 60 && obj_mainchara.x < 360 && obj_mainchara.y >= 240 && global.interact == 0 && !d_ex()` |
| `obj_dw_church_darkmaze_Step_0` | 103 | `obj_mainchara.y > 1040` |
| `obj_dw_church_darkmaze_Step_0` | 1694 | `obj_mainchara.y > 1000` |
| `obj_dw_church_lantern_hallway_Step_0` | 529 | `obj_mainchara.y > 1674` |
| `obj_dw_church_staircase_Step_0` | 5 | `con == 0 && obj_mainchara.x >= 240 && global.interact == 0` |
| `obj_dw_church_waterfalltearoom_Step_0` | 103 | `con == 6 && obj_mainchara.x >= 1010 && global.interact == 0` |
| `obj_dw_churchb_gersonchase_Step_0` | 718 | `timer >= 300 \|\| point_distance(qx, qy, obj_mainchara.x, obj_mainchara.y) >= 600` |
| `obj_dw_churchc_finalclimb_Step_0` | 41 | `con == 0 && global.interact == 0 && obj_mainchara.x >= 160 && obj_mainchara.y < 2350` |
| `obj_example_cutscene_Step_0` | 1 | `bon == 0 && obj_mainchara.x >= (x - 100) && global.interact == 0` |
| `obj_example_cutscene_Step_0` | 5 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_b_Step_0` | 1 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_example_cutscene_old_Step_0` | 8 | `con == 0 && obj_mainchara.x >= x && global.interact == 0` |
| `obj_lancerchaseevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1060 && global.interact == 0` |
| `obj_npc_conbini_Step_0` | 1 | `con == -1 && obj_mainchara.x < 130` |
| `obj_npc_conbini_Step_0` | 5 | `con == 0 && obj_mainchara.x > 140 && global.interact == 0 && !d_ex()` |
| `obj_npc_puzzlemaster1_Step_0` | 53 | `obj_mainchara.y <= 270 && global.interact == 0` |
| `obj_onion_event_Step_0` | 44 | `obj_mainchara.x > x` |
| `obj_room_castle_1f_Step_0` | 1 | `obj_mainchara.y < y && con == -1` |
| `obj_room_castle_2f_Step_0` | 5 | `con == 0 && obj_mainchara.y < 360 && obj_mainchara.x >= 216` |
| `obj_room_castle_town_Step_0` | 5 | `obj_mainchara.y < 1220` |
| `obj_room_castle_tv_zone_1_Step_0` | 9 | `con == 0 && global.interact == 0 && !d_ex() && obj_mainchara.x >= 960` |
| `obj_room_dungeon_2f_Step_0` | 3 | `obj_mainchara.x < x && global.flag[301] == 1` |
| `obj_room_dungeon_2f_Step_0` | 55 | `con == 10 && obj_mainchara.x >= 970 && global.interact == 0` |
| `obj_room_torhouse_Step_0` | 35 | `obj_mainchara.x < 360 && global.interact == 0` |
| `obj_room_town_hospital_Step_0` | 342 | `con == 60 && obj_mainchara.y >= 200 && global.interact == 0` |
| `obj_room_town_south_Step_0` | 82 | `con == 10 && obj_mainchara.y >= 100 && global.interact == 0` |
| `obj_tower_dog_controller_Step_0` | 12 | `con == 0 && obj_mainchara.y < 8640` |
| `obj_town_event_Step_0` | 83 | `obj_mainchara.x <= 1060 \|\| obj_mainchara.x >= 1200 \|\| obj_mainchara.y >= 120` |
| `obj_town_school_Step_0` | 1 | `con == 0 && obj_mainchara.x >= 360 && obj_mainchara.x < 400 && obj_mainchara.y < 135 && global.interact == 0` |
| `obj_unusedclassevent_Step_0` | 175 | `obj_mainchara.y <= (obj_markerC.y - 15) && global.interact == 0` |

## Chapter 5

Room-entry (69): `obj_ch5_DW01`, `obj_ch5_DW05`, `obj_ch5_DW19A`, `obj_ch5_DW22`, `obj_ch5_DW29`, `obj_ch5_DW30`, `obj_ch5_DW40`, `obj_ch5_DW45`, `obj_ch5_DW50`, `obj_ch5_LW01W`, `obj_ch5_LW01`, `obj_ch5_LW02W`, `obj_ch5_LW02`, `obj_ch5_LW07`, `obj_ch5_LW10`, `obj_ch5_LW20W`, `obj_ch5_LW20`, `obj_ch5_LW21_arrive`, `obj_ch5_LWF01`, `obj_ch5_LWF02`, `obj_ch5_LWF_town_mid`, `obj_ch5_LWF_town_north`, `obj_ch5_LWF_town_school`, `obj_ch5_LWF_town_schooldoor`, `obj_ch5_LWF_town_schoollobby`, `obj_ch5_LWF_town_south`, `obj_credits_ch5_castle_2f`, `obj_credits_ch5_castle_area_1`, `obj_credits_ch5_castle_front`, `obj_credits_ch5_castle_rooms_susie`, `obj_credits_ch5_castle_town`, `obj_credits_ch5_schooldoor`, `obj_custom_interactable_solid`, `obj_darkdoor`, `obj_darklanding`, `obj_darkphone_event`, `obj_dooranimation`, `obj_dw_cliff_shicave`, `obj_dw_cliff_verticalwind`, `obj_dw_dogballoon`, `obj_dw_fcastle_cafe_drink`, `obj_dw_fcastle_flowery_gameover`, `obj_dw_fcastle_foxhunt`, `obj_dw_fcastle_foyer`, `obj_dw_fcastle_obscured_bullets`, `obj_dw_fcastle_post_party_jail`, `obj_dw_fcastle_sandtrap`, `obj_dw_fcastle_top_pinkdoor`, `obj_dw_fcastle_yellow_combat`, `obj_dw_fcastle_yellow_miniboss`, `obj_dw_garden_fishingspot`, `obj_dw_garden_hopschef`, `obj_dw_garden_newdash`, `obj_dw_garden_pedestal`, `obj_fountainkris`, `obj_held_mushroom`, `obj_lancerslideevent`, `obj_noellehouse_dess`, `obj_noellehouse_festival`, `obj_plat_player`, `obj_rhythmgame_editor`, `obj_room_castle_tv_mike_b`, `obj_room_town_noellehouse`, `obj_room_town_school`, `obj_rudy`, `obj_savemenu`, `obj_terracotta_stationary_overworld`, `obj_unusedclassevent`, `obj_victory_minigame`

Position triggers (20):

| event | line | condition |
|---|---|---|
| `obj_ch4_PDC06A_Step_0` | 3 | `leave_con == 0 && obj_mainchara.x >= 1800` |
| `obj_ch5_DWCR03_Step_0` | 58 | `i_ex(1200) && obj_mainchara.x < bbox_right` |
| `obj_ch5_DWCR03_Step_0` | 65 | `i_ex(1200) && obj_mainchara.x < bbox_left` |
| `obj_ch5_DWCR03_Step_0` | 578 | `i_ex(1200) && obj_mainchara.x > bbox_right` |
| `obj_ch5_DWC_Onsen_Step_0` | 1633 | `con == 50 && i_ex(1200) && obj_mainchara.x > bbox_right` |
| `obj_ch5_LW11A_Step_0` | 5 | `con == 0 && obj_mainchara.x <= 260 && obj_mainchara.y >= 160` |
| `obj_dw_fcastle_right_endingscene_Step_0` | 35 | `i_ex(1200) && obj_mainchara.x < bbox_right` |
| `obj_dw_garden_enemyrush_Step_0` | 1725 | `obj_mainchara.y > 328` |
| `obj_dw_garden_susiechase_Step_0` | 469 | `obj_mainchara.x < 64` |
| `obj_lancerchaseevent_Step_0` | 1 | `con == 1 && obj_mainchara.x >= 1060 && global.interact == 0` |
| `obj_npc_conbini_Step_0` | 1 | `con == -1 && obj_mainchara.x < 130` |
| `obj_npc_conbini_Step_0` | 5 | `con == 0 && obj_mainchara.x > 140 && global.interact == 0 && !d_ex()` |
| `obj_npc_puzzlemaster1_Step_0` | 53 | `obj_mainchara.y <= 270 && global.interact == 0` |
| `obj_onion_event_Step_0` | 44 | `obj_mainchara.x > x` |
| `obj_room_town_hospital_Step_0` | 342 | `con == 60 && obj_mainchara.y >= 200 && global.interact == 0` |
| `obj_town_north_Step_0` | 7 | `con == 0 && obj_mainchara.x <= 8` |
| `obj_town_north_Step_0` | 29 | `obj_mainchara.x >= 1760 && global.interact == 0 && !d_ex()` |
| `obj_town_north_Step_0` | 83 | `obj_mainchara.x >= 1760 && global.interact == 0 && !d_ex()` |
| `obj_town_north_berdly_Step_0` | 7 | `obj_mainchara.x >= 1020 && global.interact == 0 && !d_ex()` |
| `obj_unusedclassevent_Step_0` | 175 | `obj_mainchara.y <= (obj_markerC.y - 15) && global.interact == 0` |

