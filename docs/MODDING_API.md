# DeltaCoop multiplayer API for mods (API version 3)

DeltaCoop exposes a small GML API so other DELTARUNE mods can be multiplayer-aware without touching
the networking. The API lives in `src/game/common/gml_GlobalScript_scr_mp_api.gml`; the core is separate
and may change freely behind it. `global.mp_api_version` is `3` (v0.7 added the cooperative-play
functions; API 3 adds the SDK: synced objects, mod scenes, `mp_say`, lifecycle callbacks, players,
mod compatibility check — design in `docs/SDK_DESIGN.md`). Everything from versions 1 and 2 is unchanged.

**Start here:** `examples/coop_demo/` is a complete SDK mod (synced object, ownership hand-over, mod scene,
events) and is run by the automated test `python tools/coop_test.py sdk_demo`.

A working example is in `examples/coop_wave/` (compiled against Chapter 1 in CI-style checks; its key
press has not been exercised by an automated test).

## Building an add-on

An add-on is a folder with the same layout as DeltaCoop's own sources:

```
my_mod/
  common/                      applied to every chapter
    gml_GlobalScript_scr_my_mod.gml     functions (top-level `function name(...) { }`)
    my_mod.hooks                        hooks into existing code
  chapter2/                    optional chapter-specific files
```

Build it together with DeltaCoop (DeltaCoop first):

```
DeltaCoopPatcher --in <original data.win> --out <patched data.win> --mod "src/game;my_mod" --target chapter1
```

Hook file syntax (`*.hooks`):

```
[append <code entry>]   ... [end]        add code at the end of an entry
[prepend <code entry>]  ... [end]        add code at the start
[replace <code entry>]  find [with] replacement [end]     exact text in the decompiled entry
[regex <code entry>]    pattern [with] replacement [end]
[chapters 2 3]                           limit the following blocks ("[chapters all]" resets)
[optional replace ...]                   skip silently if the entry/text is missing
;; comment
```

Run your code from DeltaCoop's controller: append to `gml_Object_obj_mp_net_Create_0` (init) and
`gml_Object_obj_mp_net_Step_0` (per frame). Every player must run the same mod build.

GML notes for this game's compiler: use `ds_map_find_value`/`ds_map_replace` (no `[? ]`), `array_set`
(no `[@ ]`), no `#macro`, and do not name a local variable `id`.

## Session and players

| Function | Returns |
|---|---|
| `mp_active()` | a multiplayer game is running |
| `mp_is_host()` | this game is the authority (also true in single-player) |
| `global.mp_local_id` | my player id (1 = host) |
| `mp_my_char()` | my character: 1 Kris, 2 Susie, 3 Ralsei, 4 Noelle |
| `mp_char_of(pid)` / `mp_owner_of(char)` | ownership lookups (0 = none) |
| `mp_member(pid)` | `{ pid, char, ready, online, name }` or `undefined` |
| `mp_player_name(pid)`, `mp_char_name(char)` | display strings |
| `global.mp_lobby` | `{ chapter, slot, kris_equip, started, members[], ... }` |

## Registration and versioning

```gml
if (!mp_api_register("my_mod", "1.2", 1)) exit;   // name, version, minimum DeltaCoop API
```

Returns `false` if the installed DeltaCoop API is older than your mod needs.

## Lifecycle events

```gml
mp_on("session_start", function(my_pid) { });
mp_on("session_end",   function(my_pid) { });
mp_on("player_joined", function(pid) { });
mp_on("player_left",   function(pid) { });
mp_on("room_changed",  function(room_index) { });   // I moved by myself
mp_on("room_follow",   function(room_index) { });   // I am about to follow someone
mp_on("state_changed", function(variable_name) { });// a shared variable changed remotely
mp_on("snapshot_applied", function(host_pid) { });  // client: received the host's world
mp_on("exit_go",       function(door_instance) { });// the party goes through a door together (v0.7)
mp_on("ready_done",    function(key) { });          // a ready check passed (v0.7)
mp_on("story_event",   function(event_id) { });     // the party's story scene started (v0.7.1)
mp_on("story_event_done", function(event_id) { });  // ...and every game finished it (v0.7.1)
```

## Custom network events

Reliable, ordered, exactly-once. `data` may be a number, a string or a struct (sent as JSON).

```gml
mp_event_on("my_mod_ping", function(from_pid, data) { show_debug_message(data.text); });
mp_event_send("my_mod_ping", { text: "hi" });        // to everyone else
mp_event_send("my_mod_ping", { text: "hi" }, 255);   // to the host only
mp_event_send("my_mod_ping", { text: "hi" }, 3);     // to player 3
```

## Shared variables (host-authoritative)

```gml
global.my_counter = 0;
mp_shared_track("my_counter", 0);     // 0 number/string, 1 array, 2 two-dimensional array
```

After this, just assign the global anywhere: DeltaCoop detects the change, a client's change goes to the
host as a request, the host applies and broadcasts it, late joiners get it in the snapshot. Call
`mp_shared_track` at startup, identically on every player (it extends the wire schema).

Host-side validation:

```gml
mp_shared_filter(function(from_pid, name, i, j, value)
{
    if (name == "my_counter") return value >= global.my_counter;   // may only grow
    return true;                                                    // accept everything else
});
```

A refused change is corrected on the sender automatically.

## One-time claims (no duplicates)

For anything that must happen once for the whole party — a reward, a one-shot trigger:

```gml
mp_claim("my_mod_chest_17", function(won, winner_pid)
{
    if (won) scr_itemget(4);          // only the first claimer gets here with won == true
});
```

The host decides; every player learns the same winner. In single-player the callback runs immediately
with `won == true`.

## Permissions

`mp_can_equip()` — does this player have a character they may equip (their own; the Kris player also
manages characters nobody plays when the host enabled it). `mp_equip_slots()` — the party slots this player
may equip. `mp_is_host()` — gate anything only the authority should do.

## Cooperative play (API 2, v0.7)

```gml
// "Is everybody ready?" before something important (host opens it; Z/X on every player's screen)
if (mp_is_host()) mp_ready_begin("my_mod_boss", "The boss is waiting");
if (mp_ready_done("my_mod_boss")) { /* start it */ }          // true outside a session too

mp_dlg_is_auth()        // does this player decide dialogue right now (the Kris player, else the host)?
mp_dlg_authority()      // pid of that player
mp_bt_coop()            // a shared battle is running
mp_bt_ctl(slot)         // pid that commands party slot 0..2 in this battle
mp_status_text(pid)     // "nearby", "in battle", "at the exit", "AFK", ... (what the HUD shows)
mp_char_color(ch), mp_soul_color(ch)
mp_char_present(ch)     // is this character in the story right now (the game's party, global.char)? (0.7.1)
mp_spectating()         // this player's character is not present: they only watch (0.7.1)
mp_ev_busy()            // a synchronized story scene is playing in this room (0.7.1)
global.mp_prefs         // the player's personal visual settings (read-only for mods)
```

Rules that matter for mods:
- Input reaches the game through the input gate (`mp_input_gate`). If your mod reads keys, read
  `global.input_pressed/held` like the game does and you automatically respect who decides; read the
  keyboard directly only for things that belong to this player alone.
- Shared state changes travel as values; items and money as compare-and-swap batches. Use `mp_claim` for
  one-time rewards.

## Custom synchronised objects

There is no generic object replication yet. The supported pattern today: keep the object's state in a
tracked global (array/struct fields flattened to arrays) and let each game render it from there, or send
your own events and apply them in `mp_event_on`. A first-class "synced object" helper is planned on top of
these two primitives.

## SDK (API 3)

```gml
// lifecycle - no hooks into DeltaCoop needed beyond calling your init from obj_mp_net Create
mp_on("step", fn(frame));  mp_on("step_end", fn(frame));  mp_on("draw_gui", fn(scale));
mp_on("room_start", fn(room));  mp_on("host_lost", fn(_));  mp_on("sync_owner", fn(key));

mp_players()                              // [{ pid, name, char, online, present, host, me }]
mp_local_pid(), mp_host_pid()
mp_event_send(name, data, target = 0, reliable = true)

// synced objects (one owner writes, everybody mirrors; host decides spawns/ownership)
mp_sync_spawn("obj_my_thing", "my_mod:thing1", x, y, { hp: 3 }, owner = 0);
mp_sync_register(inst, "my_mod:door7", ["image_index", "open"], owner = 0);
mp_sync_get(key), mp_sync_is_mine(key), mp_sync_owner(key), mp_sync_set_owner(key, pid), mp_sync_destroy(key)

// mod scenes (host starts, every game plays its copy, done when all finished)
mp_scene_on("my_scene", function(data) { mp_say(["* Hello."], { face: 1 }); });
mp_scene_on_done("my_scene", function(data) { ... });
mp_scene_start("my_scene", { anything: 1 });   // from any player
mp_scene_end("my_scene");                      // when your copy has finished (e.g. its text closed)

mp_say(pages, { face, expression, typer })    // the game's own text box, DeltaCoop dialogue rules apply
```
Synced variables may include built-ins (`x`, `y`, `image_index`, ...). A non-owner's writes are
overwritten by the owner. Spawned objects live in the room they were spawned in and are re-created on
entering it; late joiners receive them. Mod callbacks run inside try/catch (errors are logged).
On session start the host compares every player's registered mods and warns about differences.

## UI helpers

`mp_toast_show(text)` — short message at the top of the screen. `mp_log(text)` — debug output.
