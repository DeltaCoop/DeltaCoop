/// DeltaCoop — public multiplayer API for other mods (API version 1).
/// Everything a mod needs is a function starting with mp_ in this file or one of the
/// queries in scr_mp_core (mp_active, mp_is_host, mp_my_char, mp_char_of, mp_owner_of,
/// mp_member, mp_player_name). Guide + example: docs/MODDING_API.md, examples/.
///
///   mp_api_register(name, version)          announce your mod (checked between players)
///   mp_on(event, callback)                  session_start, session_end, player_joined,
///                                           player_left, room_changed, room_follow,
///                                           state_changed, snapshot_applied,
///                                           player_unresponsive, player_responsive (0.9)
///   mp_present(pid)                         that player's game is running and answering (0.9):
///                                           wait only for players who are present
///   mp_event_send(name, data, target)       reliable custom event (data: string/number/struct)
///   mp_event_on(name, callback)             callback(from_pid, data)
///   mp_shared_track(name, kind)             add your own global to the shared state
///   mp_shared_filter(callback)              host: veto a client's change
///   mp_claim(key, callback)                 host-arbitrated "first one wins" (no duplicates)
///   mp_can_equip() / mp_is_host()           permission checks

function mp_api_init()
{
    global.mp_mods      = [];                    // [{name, version}]
    global.mp_listeners = ds_map_create();       // event -> array of callbacks
    global.mp_evt_cb    = ds_map_create();       // custom event name -> array of callbacks
    global.mp_filters   = [];
}

/// Announce a mod. Returns false when the DeltaCoop API is older than the mod needs.
function mp_api_register(name, version, needs_api = 1)
{
    array_push(global.mp_mods, { name: name, version: version });
    mp_log("mod registered: " + string(name) + " " + string(version));
    return global.mp_api_version >= needs_api;
}

function mp_on(event, callback)
{
    var a = ds_map_find_value(global.mp_listeners, event);
    if (is_undefined(a)) a = [];
    array_push(a, callback);
    ds_map_replace(global.mp_listeners, event, a);
}

function mp_api_fire(event, arg)
{
    if (!variable_global_exists("mp_listeners")) exit;
    var a = ds_map_find_value(global.mp_listeners, event);
    if (is_undefined(a)) exit;
    // a mod's error is logged and contained (never stops the game or the other mods)
    for (var i = 0; i < array_length(a); i++)
    {
        try { a[i](arg); }
        catch (e) { mp_error("mod callback '" + event + "'", e); }
    }
}

/// Send a custom event to other players (reliable, ordered). target: 0 = everyone
/// else, 255 = the host, or a player id. data may be a string, a number or a struct.
function mp_event_send(name, data, target = 0, reliable = true)
{
    if (!mp_active()) return false;
    var b = mp_msg_begin(7);
    buffer_write(b, buffer_string, name);
    buffer_write(b, buffer_string, json_stringify({ v: data }));
    mp_msg_send(reliable ? 1 : 0, target);
    return true;
}

function mp_event_on(name, callback)
{
    var a = ds_map_find_value(global.mp_evt_cb, name);
    if (is_undefined(a)) a = [];
    array_push(a, callback);
    ds_map_replace(global.mp_evt_cb, name, a);
}

function mp_api_on_event(from, buf)
{
    var name = buffer_read(buf, buffer_string);
    var raw = buffer_read(buf, buffer_string);
    var a = ds_map_find_value(global.mp_evt_cb, name);
    if (is_undefined(a)) exit;
    var data = undefined;
    try { data = json_parse(raw).v; } catch (e) { mp_log("bad event payload for " + name); exit; }
    for (var i = 0; i < array_length(a); i++)
    {
        try { a[i](from, data); }
        catch (e) { mp_error("mod event '" + name + "'", e); }
    }
}

/// Add a global variable to the host-authoritative shared state.
/// kind: 0 number/string, 1 one-dimensional array, 2 two-dimensional array.
/// Call it at startup, identically on every player's game (before a session starts).
function mp_shared_track(name, kind = 0)
{
    // keep "flag" last (it is scanned in slices)
    var flag = array_pop(global.mp_track);
    mp_track_add(name, kind);
    array_push(global.mp_track, flag);
    global.mp_flag_id = array_length(global.mp_track) - 1;
}

/// Host-side veto: callback(from_pid, name, i, j, value) -> true to accept.
function mp_shared_filter(callback)
{
    array_push(global.mp_filters, callback);
}

function mp_api_filter(from, name, i, j, val)
{
    for (var k = 0; k < array_length(global.mp_filters); k++)
        if (!global.mp_filters[k](from, name, i, j, val)) return false;
    return true;
}

function mp_api_claim_result(key, winner)
{
    ds_map_replace(global.mp_claims, key, winner);
    var cb = ds_map_find_value(global.mp_claim_cb, key);
    if (is_undefined(cb)) exit;
    ds_map_delete(global.mp_claim_cb, key);
    cb(winner == global.mp_local_id, winner);
}

function mp_api_claim_decide(pid, key)
{
    var w = ds_map_find_value(global.mp_claims, key);
    if (is_undefined(w)) { w = pid; ds_map_replace(global.mp_claims, key, w); }
    var b = mp_msg_begin(9);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_u8, w);
    mp_msg_send(1, 0);
    mp_api_claim_result(key, w);
}

/// Host-arbitrated one-time claim: the first player to claim `key` wins, everybody
/// learns the winner exactly once. Use it for anything that must not happen twice
/// (a reward, a one-shot trigger). callback(won, winner_pid).
function mp_claim(key, callback)
{
    if (!mp_active()) { callback(true, 0); exit; }
    var w = ds_map_find_value(global.mp_claims, key);
    if (!is_undefined(w)) { callback(w == global.mp_local_id, w); exit; }
    ds_map_replace(global.mp_claim_cb, key, callback);
    if (mp_is_host()) mp_api_claim_decide(global.mp_local_id, key);
    else
    {
        var b = mp_msg_begin(8);
        buffer_write(b, buffer_string, key);
        mp_msg_send(1, 255);
    }
}


function mp_api_on_claim_req(from, buf)
{
    if (!mp_is_host()) exit;
    mp_api_claim_decide(from, buffer_read(buf, buffer_string));
}

function mp_api_on_claim_res(from, buf)
{
    if (from != 1) exit;
    var key = buffer_read(buf, buffer_string);
    mp_api_claim_result(key, buffer_read(buf, buffer_u8));
}

