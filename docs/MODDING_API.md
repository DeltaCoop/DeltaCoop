# DeltaCoop multiplayer API for mods (API version 1)

DeltaCoop exposes a small GML API so other DELTARUNE mods can be multiplayer-aware without touching
the networking. The API lives in `src/game/common/gml_GlobalScript_scr_mp_api.gml`; the core is separate
and may change freely behind it. `global.mp_api_version` is `1`.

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

`mp_can_equip()` — may this player change the shared equipment (host, or Kris if the host allowed it).
`mp_is_host()` — gate anything only the authority should do.

## Custom synchronised objects

There is no generic object replication yet. The supported pattern today: keep the object's state in a
tracked global (array/struct fields flattened to arrays) and let each game render it from there, or send
your own events and apply them in `mp_event_on`. A first-class "synced object" helper is planned on top of
these two primitives.

## UI helpers

`mp_toast_show(text)` — short message at the top of the screen. `mp_log(text)` — debug output.
