# DeltaCoop SDK — design (API version 3)

Goal: other mod authors can make multiplayer-aware DELTARUNE content **without touching DeltaCoop's
core**. A mod is a source folder built together with DeltaCoop (`--mod "src/game;my_mod"`); it calls
the `mp_*` API and never sends raw messages itself.

## Principles
1. **The game's own code does the work.** The SDK coordinates who decides and when; presentation
   (text boxes, actors, effects) runs locally in every game, exactly like DeltaCoop's own systems.
2. **Host-authoritative.** Anything that must be the same everywhere (spawns, ownership, scene start and
   end, claims, shared variables) is decided by the host. Players request; the host confirms.
3. **Single-player safe.** Every call works without a session (it simply acts locally), so a mod built
   on the SDK is also a working single-player mod.
4. **Additive versions.** `global.mp_api_version` only grows; API 1 and 2 calls keep working.
   `mp_api_register(name, version, needs_api)` returns false when the installed DeltaCoop is too old.
5. **Failure-contained.** Mod callbacks run inside `try/catch`; an error in a mod is logged with the mod
   key and never stops the game or DeltaCoop.

## Layers

```
 mod code ──► SDK (scr_mp_sdk)  ── synced objects, scenes, mod list, lifecycle callbacks, players
                │
                ├─► API 1/2 (scr_mp_api): events, shared variables, filters, claims, ready checks
                └─► core: sessions, story events, dialogue, presence, world state, sidecar link
```

## The API

### Lifecycle (no hooks into DeltaCoop needed beyond one init call)
```gml
mp_on("step", fn)         // every frame, after DeltaCoop's own step (also outside a session)
mp_on("step_end", fn)
mp_on("draw_gui", fn)     // GUI layer, after DeltaCoop's HUD
mp_on("room_start", fn)   // room index
mp_on("session_start" | "session_end" | "player_joined" | "player_left" | "room_changed" | "room_follow"
      | "state_changed" | "snapshot_applied" | "exit_go" | "ready_done" | "story_event" | "story_event_done"
      | "host_lost", fn)
```
The only hook a mod needs: `[append gml_Object_obj_mp_net_Create_0] my_mod_init(); [end]`.

### Players
```gml
mp_players()        // [{ pid, name, char, online, present, host, me }]
mp_local_pid(), mp_host_pid(), mp_is_host(), mp_active()
mp_my_char(), mp_char_of(pid), mp_owner_of(char), mp_char_present(char), mp_spectating()
```

### Messages (API 1, extended)
```gml
mp_event_on(name, fn(from_pid, data))
mp_event_send(name, data, target = 0, reliable = true)   // target: 0 all others, 255 host, or a pid
```

### Shared state (API 1)
`mp_shared_track(name, kind)`, `mp_shared_filter(fn)`, `mp_claim(key, fn(won, winner))`.

### Synced objects (new)
An instance whose variables are owned by one player (the host by default) and mirrored in every game.
Objects are identified by a **key** chosen by the mod (stable across games: `"my_mod:door_7"`).
```gml
mp_sync_register(inst, key, ["x", "y", "image_index"], owner = 0)   // adopt an instance that exists in every game
mp_sync_spawn(object_name, key, x, y, vars_struct = {}, owner = 0)  // create it in every game (host decides)
mp_sync_destroy(key)                                                // remove it everywhere (owner or host)
mp_sync_set_owner(key, pid)                                         // host: hand it to a player (0 = host)
mp_sync_owner(key)     mp_sync_is_mine(key)     mp_sync_get(key) -> instance or noone
// added after the first review (see "Review" below):
mp_sync_bind(object_name, key_with_{room}, vars, owner = 0)   // room-placed objects, every room start
mp_sync_writer(key)  mp_sync_request_owner(key)  mp_sync_owner_rule(fn)  mp_sync_on_change(key or "*", fn)  mp_sync_keys()
```
- The owner's game sends the listed variables when they change (at most 15 times a second, unreliable)
  plus a reliable full refresh every 2 seconds and on every ownership change. Non-owners apply them;
  a non-owner's own writes to synced variables are overwritten (single writer).
- Spawned objects belong to the room they were spawned in; a game in another room ignores them until it
  enters that room (it gets the current values with the next refresh).
- Late joiners and reconnecting players get every spawned object and its values from the host.

### Scenes (new) — custom cutscenes coordinated by the host
```gml
mp_scene_on(name, fn(data))         // how this scene plays (runs in EVERY game)
mp_scene_start(name, data = {})     // ask the host to start it for the party
mp_scene_end(name)                  // this game finished its copy
mp_scene_on_done(name, fn(data))    // every game has finished
mp_scene_running(name)
```
The host starts one scene at a time; every online player's game runs `fn(data)` at once. Text the scene
opens with `mp_say` (or the game's own `obj_dialoguer`) follows DeltaCoop's dialogue rules (same text
everywhere, the Kris player turns pages, choices / votes). The host waits for every game's `mp_scene_end`
(players who go offline are not waited for; 5-minute cap) and then calls `mp_scene_on_done` everywhere.

### Dialogue helper (new)
```gml
mp_say(pages, { face, expression, typer })   // opens the game's own text box with these pages
```
Inside a scene every game opens the same box (shared). Outside a scene it is this game's own text and is
mirrored to the others like any object text.

### Compatibility (new)
On session start every game announces its registered mods; the host compares them and logs/shows a
warning naming any mod that is missing or has a different version on a player's game.

## Wire format (game messages, see docs/PROTOCOL.md)
42 SYNC-VARS (owner → all), 43 SYNC-CTRL (host → all: op 1 spawn, 2 destroy, 3 owner),
45 MODS (all → host), 46 SCENE-REQ (player → host), 47 SCENE-STATE (host → all), 48 SCENE-END (player → host),
49 SYNC-REQ (player → host: op 1 spawn, 2 destroy). 44 is reserved. Values travel as JSON.

## Review (after the first implementation)
Looked at as an outside mod author would, the first version had gaps, now closed: calls failed
silently (now true/false plus an `SDK:` log line); a duplicate spawn overwrote an object; room-placed
objects were lost on re-entering a room (`mp_sync_bind`); an object froze while its owner was offline
(the host stands in, `mp_sync_writer`); players could not ask for ownership (`mp_sync_request_owner`
with a host rule); no change notification (`mp_sync_on_change`); scenes had to be ended by hand
(`mp_say(..., { end_scene: true })`, `on_close`).

Still open: a per-object send rate; a reliable "event on an object" helper; a debug overlay listing
synced objects; mod-provided battle logic.

## Not in this version
- Physics-rate (60 Hz) object streaming: synced objects are for gameplay state, not twitch movement.
- Mod-defined battles: battles stay DeltaCoop's (a mod can still use events / shared state around them).
- Automatic mod distribution: every player must install the same mod build.
