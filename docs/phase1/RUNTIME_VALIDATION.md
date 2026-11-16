# Phase 1 — Runtime Validation (in-game)

Date: 2026-11-16. This records what was proven by actually **running the patched
DELTARUNE**, not just compiling it. Evidence was captured via boot-marker files
the GML writes to the save dir and via on-screen screenshots taken during launch.

> Honesty: the full **two-instance "see each other move"** demo is still
> outstanding (it needs both instances in a gameplay room where `obj_mainchara`
> exists). Everything on the **single-instance game-side networking path** below is
> verified live. Nothing here is fabricated.

## Method
- Patched a COPY of Chapter 1 `data.win` headlessly (`tools/patcher`).
- Built a self-contained run folder `builds/poc/smoke/` = full `chapter1_windows`
  payload (incl. `lang/`, `audiogroup1.dat`, `options.ini`, `.ogg`) + `DELTARUNE.exe`
  + patched `data.win` + `steam_appid.txt` + `mp_config.txt`.
- Ran the host sidecar + launched the game; read `%LOCALAPPDATA%\DELTARUNE\
  deltacoop_boot.txt` and screenshots; killed processes after ~12 s.
- Original game install untouched; the user's save files untouched.

## Bugs found and fixed during validation (real iteration)
1. **Missing chapter assets →** first launch crashed in DELTARUNE's own
   `scr_84_init_localization` (`ds_map_find_value ... undefined`) because the run
   folder lacked `lang/lang_en.json`. *Fix:* run with the full chapter payload.
   (Not our bug — an environment/packaging requirement, now documented.)
2. **`[? ]` ds_map accessor unsupported by this game's GML compiler →** our Async
   event crashed: `unable to convert string "type" to int64` at
   `gml_Object_obj_mp_net_Other_68`. The UMT compiler for bytecode-17 DELTARUNE
   compiled `async_load[? "type"]` as array access. *Fix:* use explicit
   `ds_map_find_value` / `ds_map_replace` everywhere (matches DELTARUNE's own
   style). This is a reusable lesson for all future GML in this project.

## Verified LIVE (after fixes)
| Claim | Evidence |
|---|---|
| Patched game boots & runs normally | Window title `DELTARUNE`, intro cutscene renders; no error dialog |
| `obj_mp_net` spawns at boot (via `obj_gamecontroller` Create) & is persistent | boot marker line `1 create_entered` |
| `ds_map_create` works | marker `2 dsmap_ok` |
| `network_create_socket(network_socket_udp)` works at runtime | marker `3 socket=0` |
| `buffer_*` + `network_send_udp` send works at runtime | marker `4 hello_sent ret=14` (14 bytes sent) |
| Sidecar receives the game's packet | sidecar log `>>> GAME CONNECTED` |
| **Async Networking event works** (Other 68) | HUD shows `local id:1` — game received `WELCOME` from sidecar and parsed it |
| **Draw GUI HUD renders in-world** | green `DeltaCoop PoC / local id:1 / remotes:0 port 27060` overlay visible on the running game |

**Significance:** this closes the Phase-0/Phase-1 *critical unknown* — that GM
`network_*` and the Async Networking event work in a UMT-patched DELTARUNE. They
do, at runtime, both directions (game→sidecar HELLO, sidecar→game WELCOME).

## Still outstanding (for the full PoC acceptance)
- Two game instances, both in a **gameplay room** (so `obj_mainchara` exists and
  `PLAYER_STATE` flows), each seeing the other's `obj_mp_remote` move.
  - Needs: reach an overworld room (play the intro, or load a save, or a debug
    warp) on two instances with host+client sidecars connected.
  - All building blocks are now verified; this is an integration/driving step.
- Steam P2P transport (currently loopback UDP between sidecars).
- Second physical machine.

## Notes / cleanup
- `obj_mp_net` Create currently writes `deltacoop_boot.txt` (debug telemetry).
  Harmless; remove before any release build.
- Spawn point is `obj_gamecontroller` Create (boot, persistent) — better than the
  earlier `obj_mainchara` plan: networking initializes once at game start and
  persists across every room.
