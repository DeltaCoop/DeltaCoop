# Phase 1 — static review of staged patch and GML (2026-11-16)

Status: READ-ONLY review. Nothing was executed in-game. No game files were touched.
Scope: scripts/phase1_apply_mp.csx and src/game/gml/**.

## [UNVERIFIED] still needs a real run
- ImportGMLString signature/behaviour in the installed UMT build, and that it auto-creates obj_mp_net / obj_mp_remote.
- network_* and Async Networking (Other 68) available in the patched Chapter-1 runner (the critical unknown).
- Data.Rooms[0] is a sensible room to host the persistent obj_mp_net; TEST_ROOM may need setting by name.

## Observations (from reading the code)
1. Two instances on ONE PC share the same working dir => the same mp_config.txt => same game-link port.
   Use two copies of the game folder (different mp_config.txt) or pass the port another way.
2. Step_0 sends sprite_index as u16; fine while all instances run the same data.win (same sprite IDs).
3. Step_0 uses instance_nearest(0,0,obj_mainchara); OK for one local leader, revisit with followers/cutscenes.
4. Remote avatars are created only when remote room == local room (matches the v1 same-room limitation).
5. obj_mp_remote Draw falls back to an aqua circle if the sprite is missing, so a first run will show something even if sprite sync is wrong.
6. Config read uses a relative path (file_exists("mp_config.txt")); confirm it resolves next to the patched game.
