/// DeltaCoop SDK (API version 3): players, synced objects, mod scenes, dialogue helper,
/// mod compatibility. Design and usage: docs/SDK_DESIGN.md, docs/MODDING_API.md.
/// Everything works without a session too (acts locally), so SDK mods stay single-player safe.
///
/// Game messages: 42 SYNC-VARS (owner -> all), 43 SYNC-CTRL (host -> all: 1 spawn, 2 destroy,
/// 3 owner), 45 MODS (all -> host), 46 SCENE-REQ (player -> host), 47 SCENE-STATE (host -> all),
/// 48 SCENE-END (player -> host), 49 SYNC-REQ (player -> host: 1 spawn, 2 destroy).

function mp_sdk_init()
{
    global.mp_sync = ds_map_create();            // key -> entry
    global.mp_scene_cb = ds_map_create();        // name -> fn(data)
    global.mp_scene_done_cb = ds_map_create();   // name -> fn(data)
    global.mp_scene = { id: 0, name: "", phase: 0, data: undefined, ended: false };
    global.mp_scene_h = undefined;               // host: { id, name, data, json, parts, ended: ds_map, t }
    global.mp_scene_hnext = 0;
    global.mp_scene_last = undefined;            // host: the last finished scene { id, name, json }
    global.mp_scene_done_id = -1;                // the last scene this game saw finish
    global.mp_mods_sent = false;
    global.mp_sync_binds = [];                   // { obj, key, vars, owner }: re-bound on every room start
    global.mp_sync_change_cb = ds_map_create();  // key (or "*") -> fn(key, changed)
    global.mp_sync_owner_filter = undefined;     // host: fn(pid, key) -> may this player take it?
    global.mp_say_open = [];                     // boxes opened by mp_say, watched until they close
}

/// A mod mistake: logged; the calling function returns false (or undefined).
function mp_sdk_warn(msg)
{
    mp_log("SDK: " + msg);
    return false;
}

// ================================================================ players

function mp_local_pid() { return global.mp_local_id; }
function mp_host_pid()  { return 1; }

/// Every lobby member: { pid, name, char, online, present, host, me }.
function mp_players()
{
    var out = [];
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        array_push(out, { pid: m[i].pid, name: mp_player_name(m[i].pid), char: m[i].char, online: m[i].online,
                          present: mp_char_present(m[i].char), host: m[i].pid == 1, me: m[i].pid == global.mp_local_id });
    return out;
}

/// Run a mod callback; an error is logged with where it came from and contained.
function mp_sdk_call(where, fn, arg)
{
    try { fn(arg); }
    catch (e) { mp_error("mod callback " + where, e); }
}

// ================================================================ synced objects

function mp_sync_entry(key)
{
    return ds_map_find_value(global.mp_sync, key);
}

/// Adopt an instance that exists in every game (room-placed or created by the mod in every game).
/// Returns the entry, or undefined on a mistake (see the log). For room-placed objects prefer
/// mp_sync_bind, which adopts the instance again every time the room is entered.
function mp_sync_register(inst, key, vars, owner = 0)
{
    if (!is_string(key) || key == "") { mp_sdk_warn("mp_sync_register: the key must be a non-empty string"); return undefined; }
    if (!instance_exists(inst)) { mp_sdk_warn("mp_sync_register(" + key + "): the instance does not exist"); return undefined; }
    if (!is_array(vars)) { mp_sdk_warn("mp_sync_register(" + key + "): vars must be an array of variable names"); return undefined; }
    var e = mp_sync_entry(key);
    if (is_undefined(e))
    {
        e = { key: key, inst: inst, vars: vars, owner: owner, obj: (instance_exists(inst) ? object_get_name(inst.object_index) : ""),
              rm: room, spawned: false, last: {}, t_send: 0, t_full: 0, values: {} };
        ds_map_replace(global.mp_sync, key, e);
    }
    else { e.inst = inst; e.vars = vars; e.rm = room; }
    // values received before this game registered it
    mp_sync_apply_values(e, e.values);
    return e;
}

/// The player who writes the object now: its owner, or the host while the owner is offline (the
/// owner gets it back on return). Every game computes the same from the lobby.
function mp_sync_owner_pid(e)
{
    if (e.owner == 0 || e.owner == 1) return 1;
    var m = mp_member(e.owner);
    if (is_undefined(m) || !m.online) return 1;
    return e.owner;
}

/// Adopt the first instance of `object_name` as `key` in every room that has one, now and on every
/// room start. "{room}" in the key is replaced by the room name (one synced object per room).
function mp_sync_bind(object_name, key, vars, owner = 0)
{
    if (asset_get_index(object_name) < 0) return mp_sdk_warn("mp_sync_bind: no object " + string(object_name) + " in this game");
    array_push(global.mp_sync_binds, { obj: object_name, key: key, vars: vars, owner: owner });
    mp_sync_bind_room();
    return true;
}

function mp_sync_bind_room()
{
    for (var i = 0; i < array_length(global.mp_sync_binds); i++)
    {
        var bd = global.mp_sync_binds[i];
        var o = asset_get_index(bd.obj);
        if (o < 0 || !instance_exists(o)) continue;
        mp_sync_register(instance_find(o, 0), string_replace_all(bd.key, "{room}", room_get_name(room)), bd.vars, bd.owner);
    }
}

/// fn(key, changed_struct) when values from the owner arrive in this game (key "*" = any object).
function mp_sync_on_change(key, fn) { ds_map_replace(global.mp_sync_change_cb, key, fn); }

function mp_sync_fire_change(key, vals)
{
    var f = ds_map_find_value(global.mp_sync_change_cb, key);
    if (is_undefined(f)) f = ds_map_find_value(global.mp_sync_change_cb, "*");
    if (is_undefined(f)) exit;
    try { f(key, vals); } catch (err) { mp_error("mod sync change '" + key + "'", err); }
}

/// Every synced key this game knows.
function mp_sync_keys()
{
    var out = [];
    var k = ds_map_find_first(global.mp_sync);
    while (!is_undefined(k)) { array_push(out, k); k = ds_map_find_next(global.mp_sync, k); }
    return out;
}

/// Ask the host for ownership (granted unless the host's mp_sync_owner_rule says no).
function mp_sync_request_owner(key)
{
    if (is_undefined(mp_sync_entry(key))) return mp_sdk_warn("mp_sync_request_owner: unknown key " + string(key));
    if (!mp_active() || mp_is_host()) { mp_sync_owner_decide(global.mp_local_id, key); return true; }
    var b = mp_msg_begin(49);
    buffer_write(b, buffer_u8, 3);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_string, "{}");
    mp_msg_send(1, 255);
    return true;
}

/// Host-side rule for ownership requests: fn(pid, key) -> true to grant.
function mp_sync_owner_rule(fn) { global.mp_sync_owner_filter = fn; }

function mp_sync_owner_decide(pid, key)
{
    var ok = true;
    if (!is_undefined(global.mp_sync_owner_filter))
    {
        try { ok = global.mp_sync_owner_filter(pid, key); } catch (err) { mp_error("mod owner rule", err); ok = false; }
    }
    if (!ok) { mp_log("sync: P" + string(pid) + " may not take " + key); exit; }
    mp_sync_host_ctrl(3, key, { owner: (pid == 1) ? 0 : pid });
}

/// The player the object belongs to (1 = the host), also while that player is offline.
function mp_sync_owner(key)
{
    var e = mp_sync_entry(key);
    if (is_undefined(e)) return 0;
    return (e.owner == 0) ? 1 : e.owner;
}

/// The player who writes it right now: the owner, or the host while the owner is offline.
function mp_sync_writer(key)
{
    var e = mp_sync_entry(key);
    return is_undefined(e) ? 0 : mp_sync_owner_pid(e);
}

/// True when this game writes the object now (its owner, or the host standing in).
function mp_sync_is_mine(key)
{
    if (!mp_active()) return true;
    var e = mp_sync_entry(key);
    return !is_undefined(e) && mp_sync_owner_pid(e) == global.mp_local_id;
}

function mp_sync_get(key)
{
    var e = mp_sync_entry(key);
    if (is_undefined(e) || !instance_exists(e.inst)) return noone;
    return e.inst;
}

/// Create an object in every game (the host decides). vars: struct of initial variables
/// (numbers, strings, booleans, arrays, structs - sent as JSON). Returns false on a mistake.
function mp_sync_spawn(object_name, key, px, py, vars = {}, owner = 0)
{
    if (!is_string(key) || key == "") return mp_sdk_warn("mp_sync_spawn: the key must be a non-empty string");
    if (asset_get_index(object_name) < 0) return mp_sdk_warn("mp_sync_spawn(" + key + "): no object " + string(object_name) + " in this game");
    if (!is_struct(vars)) return mp_sdk_warn("mp_sync_spawn(" + key + "): vars must be a struct");
    if (!is_undefined(mp_sync_entry(key))) return mp_sdk_warn("mp_sync_spawn: key " + key + " already exists (destroy it first)");
    if (!mp_active() || mp_is_host()) { mp_sync_host_spawn(object_name, key, px, py, vars, owner, room); return true; }
    var b = mp_msg_begin(49);
    buffer_write(b, buffer_u8, 1);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_string, json_stringify({ obj: object_name, x: px, y: py, vars: vars, owner: owner, rm: room }));
    mp_msg_send(1, 255);
    return true;
}

function mp_sync_destroy(key)
{
    if (is_undefined(mp_sync_entry(key))) return mp_sdk_warn("mp_sync_destroy: unknown key " + string(key));
    if (!mp_active() || mp_is_host()) { mp_sync_host_ctrl(2, key, {}); return true; }
    var b = mp_msg_begin(49);
    buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_string, "{}");
    mp_msg_send(1, 255);
    return true;
}

/// Host: hand a synced object to a player (0 = the host). Players use mp_sync_request_owner.
function mp_sync_set_owner(key, pid)
{
    if (mp_active() && !mp_is_host()) return mp_sdk_warn("mp_sync_set_owner: only the host decides ownership (use mp_sync_request_owner)");
    if (is_undefined(mp_sync_entry(key))) return mp_sdk_warn("mp_sync_set_owner: unknown key " + string(key));
    if (pid != 0 && is_undefined(mp_member(pid))) return mp_sdk_warn("mp_sync_set_owner(" + key + "): no player P" + string(pid));
    mp_sync_host_ctrl(3, key, { owner: (pid == 1) ? 0 : pid });
    return true;
}

function mp_sync_host_spawn(object_name, key, px, py, vars, owner, rm)
{
    mp_sync_host_ctrl(1, key, { obj: object_name, x: px, y: py, vars: vars, owner: owner, rm: rm });
}

/// Host: apply a control decision locally and tell everybody.
function mp_sync_host_ctrl(op, key, d)
{
    var js = json_stringify(d);
    mp_sync_ctrl_apply(op, key, d);
    if (!mp_active()) exit;
    var b = mp_msg_begin(43);
    buffer_write(b, buffer_u8, op);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_string, js);
    mp_msg_send(1, 0);
}

function mp_sync_ctrl_apply(op, key, d)
{
    var e = mp_sync_entry(key);
    if (op == 1)
    {
        if (is_undefined(e))
        {
            e = { key: key, inst: noone, vars: variable_struct_get_names(d.vars), owner: d.owner, obj: d.obj, rm: d.rm,
                  spawned: true, last: {}, t_send: 0, t_full: 0, values: d.vars };
            ds_map_replace(global.mp_sync, key, e);
        }
        else { e.spawned = true; e.obj = d.obj; e.rm = d.rm; e.owner = d.owner; }
        e.values = d.vars;
        if (variable_struct_exists(d, "x")) { e.values.x = d.x; e.values.y = d.y; }
        // position is always part of a spawned object's synced state
        var vv = e.vars;
        var hasx = false, hasy = false;
        for (var q = 0; q < array_length(vv); q++) { if (vv[q] == "x") hasx = true; if (vv[q] == "y") hasy = true; }
        if (!hasx) array_push(vv, "x");
        if (!hasy) array_push(vv, "y");
        e.vars = vv;
        mp_sync_materialize(e);
        mp_sync_apply_values(e, e.values);      // also when it already existed here (rejoin refresh)
        if (mp_sync_owner_pid(e) != global.mp_local_id) mp_sync_fire_change(key, e.values);
        exit;
    }
    if (op == 4)
    {
        var gone = [];
        var kk = ds_map_find_first(global.mp_sync);
        while (!is_undefined(kk))
        {
            var ee = ds_map_find_value(global.mp_sync, kk);
            var keep = !ee.spawned;
            for (var q = 0; q < array_length(d.keys); q++) if (d.keys[q] == kk) keep = true;
            if (!keep) array_push(gone, kk);
            kk = ds_map_find_next(global.mp_sync, kk);
        }
        for (var q = 0; q < array_length(gone); q++)
        {
            mp_log("sync: " + gone[q] + " was removed while we were away");
            mp_sync_ctrl_apply(2, gone[q], {});
        }
        exit;
    }
    if (is_undefined(e)) exit;
    if (op == 2)
    {
        if (instance_exists(e.inst)) with (e.inst) instance_destroy();
        ds_map_delete(global.mp_sync, key);
        exit;
    }
    if (op == 3)
    {
        e.owner = d.owner;
        e.last = {};                                  // the new owner sends everything once
        mp_api_fire("sync_owner", key);
    }
}

/// A spawned object exists in the room it belongs to (created again when a player enters it).
function mp_sync_materialize(e)
{
    if (!e.spawned || e.rm != room || instance_exists(e.inst)) exit;
    var o = asset_get_index(e.obj);
    if (o < 0) { mp_log("sync: object " + e.obj + " does not exist in this game (different mod build?)"); exit; }
    var vx = variable_struct_exists(e.values, "x") ? e.values.x : 0;
    var vy = variable_struct_exists(e.values, "y") ? e.values.y : 0;
    e.inst = instance_create_depth(vx, vy, object_get_depth(o), o);
    e.inst.mp_sync_key = e.key;
    mp_sync_apply_values(e, e.values);
}

function mp_sync_apply_values(e, vals)
{
    if (!instance_exists(e.inst) || !is_struct(vals)) exit;
    var names = variable_struct_get_names(vals);
    for (var i = 0; i < array_length(names); i++)
        variable_instance_set(e.inst, names[i], variable_struct_get(vals, names[i]));
}

function mp_sync_room_start()
{
    var k = ds_map_find_first(global.mp_sync);
    while (!is_undefined(k))
    {
        var e = ds_map_find_value(global.mp_sync, k);
        e.inst = noone;
        mp_sync_materialize(e);
        k = ds_map_find_next(global.mp_sync, k);
    }
}

/// Owner side, every frame: send what changed (<= 15 Hz) and a full refresh every 2 s.
function mp_sync_step()
{
    var k = ds_map_find_first(global.mp_sync);
    while (!is_undefined(k))
    {
        var e = ds_map_find_value(global.mp_sync, k);
        k = ds_map_find_next(global.mp_sync, k);
        if (!instance_exists(e.inst)) { mp_sync_materialize(e); continue; }
        if (mp_sync_owner_pid(e) != global.mp_local_id || !mp_active()) continue;
        e.t_send += 1; e.t_full += 1;
        if (e.t_send < 2) continue;
        var full = e.t_full >= 60;
        var out = {};
        var any = false;
        for (var i = 0; i < array_length(e.vars); i++)
        {
            var n = e.vars[i];
            if (!mp_sync_has(e.inst, n)) continue;
            var v = variable_instance_get(e.inst, n);
            if (full || !variable_struct_exists(e.last, n) || variable_struct_get(e.last, n) != v)
            {
                variable_struct_set(out, n, v);
                variable_struct_set(e.last, n, v);
                any = true;
            }
        }
        // keep the full last-known state (used to re-create the object when its room is entered again)
        var on = variable_struct_get_names(out);
        for (var q = 0; q < array_length(on); q++) variable_struct_set(e.values, on[q], variable_struct_get(out, on[q]));
        if (!any) continue;
        e.t_send = 0;
        if (full) e.t_full = 0;
        var b = mp_msg_begin(42);
        buffer_write(b, buffer_string, e.key);
        buffer_write(b, buffer_u16, e.rm);
        buffer_write(b, buffer_string, json_stringify(out));
        mp_msg_send(full ? 1 : 0, 0);
    }
}

function mp_sync_on_vars(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    var rm = buffer_read(buf, buffer_u16);
    var js = buffer_read(buf, buffer_string);
    var e = mp_sync_entry(key);
    var vals;
    try { vals = json_parse(js); } catch (err) { exit; }
    if (is_undefined(e)) exit;                                  // not registered here (yet)
    if (from != mp_sync_owner_pid(e)) exit;                    // single writer
    var names = variable_struct_get_names(vals);
    for (var i = 0; i < array_length(names); i++) variable_struct_set(e.values, names[i], variable_struct_get(vals, names[i]));
    mp_sync_apply_values(e, vals);
    mp_sync_fire_change(key, vals);
}

function mp_sync_on_ctrl(from, buf)
{
    var op = buffer_read(buf, buffer_u8);
    var key = buffer_read(buf, buffer_string);
    var js = buffer_read(buf, buffer_string);
    if (from != 1) exit;
    var d;
    try { d = json_parse(js); } catch (err) { exit; }
    mp_sync_ctrl_apply(op, key, d);
}

function mp_sync_on_req(from, buf)
{
    var op = buffer_read(buf, buffer_u8);
    var key = buffer_read(buf, buffer_string);
    var js = buffer_read(buf, buffer_string);
    if (!mp_is_host()) exit;
    var d;
    try { d = json_parse(js); } catch (err) { exit; }
    if (op == 1)
    {
        if (!is_undefined(mp_sync_entry(key))) { mp_log("sync: P" + string(from) + " asked to spawn " + key + " again - ignored"); exit; }
        mp_sync_host_spawn(d.obj, key, d.x, d.y, d.vars, d.owner, d.rm);
    }
    if (op == 3) { if (!is_undefined(mp_sync_entry(key))) mp_sync_owner_decide(from, key); exit; }
    if (op == 2)
    {
        var e = mp_sync_entry(key);
        if (is_undefined(e)) exit;
        if (from != mp_sync_owner_pid(e)) { mp_log("sync: P" + string(from) + " may not destroy " + key + " (not the owner)"); exit; }
        mp_sync_host_ctrl(2, key, {});
    }
}

/// Host: a player (re)joined - send them every spawned object and every owner.
function mp_sync_send_all(pid)
{
    // first the list of live keys: the receiver drops spawned objects destroyed while it was away
    var live = [];
    var k0 = ds_map_find_first(global.mp_sync);
    while (!is_undefined(k0)) { array_push(live, k0); k0 = ds_map_find_next(global.mp_sync, k0); }
    var b0 = mp_msg_begin(43);
    buffer_write(b0, buffer_u8, 4);
    buffer_write(b0, buffer_string, "");
    buffer_write(b0, buffer_string, json_stringify({ keys: live }));
    mp_msg_send(1, pid);
    var k = ds_map_find_first(global.mp_sync);
    while (!is_undefined(k))
    {
        var e = ds_map_find_value(global.mp_sync, k);
        var vals = e.values;
        if (instance_exists(e.inst))
            for (var i = 0; i < array_length(e.vars); i++)
                if (mp_sync_has(e.inst, e.vars[i])) variable_struct_set(vals, e.vars[i], variable_instance_get(e.inst, e.vars[i]));
        var b = mp_msg_begin(43);
        if (e.spawned)
        {
            buffer_write(b, buffer_u8, 1);
            buffer_write(b, buffer_string, e.key);
            buffer_write(b, buffer_string, json_stringify({ obj: e.obj, x: variable_struct_exists(vals, "x") ? vals.x : 0, y: variable_struct_exists(vals, "y") ? vals.y : 0, vars: vals, owner: e.owner, rm: e.rm }));
        }
        else
        {
            buffer_write(b, buffer_u8, 3);
            buffer_write(b, buffer_string, e.key);
            buffer_write(b, buffer_string, json_stringify({ owner: e.owner }));
        }
        mp_msg_send(1, pid);
        k = ds_map_find_next(global.mp_sync, k);
    }
}

// ================================================================ mod scenes

function mp_scene_on(name, fn)       { ds_map_replace(global.mp_scene_cb, name, fn); }
function mp_scene_on_done(name, fn)  { ds_map_replace(global.mp_scene_done_cb, name, fn); }
function mp_scene_running(name)      { return global.mp_scene.phase == 1 && global.mp_scene.name == name; }

/// Ask the host to play scene `name` for the whole party.
function mp_scene_start(name, data = {})
{
    if (!mp_active())
    {
        global.mp_scene = { id: 0, name: name, phase: 1, data: data, ended: false };
        var fn = ds_map_find_value(global.mp_scene_cb, name);
        if (!is_undefined(fn)) mp_sdk_call("scene " + name, fn, data);
        exit;
    }
    if (mp_is_host()) { mp_scene_host_start(global.mp_local_id, name, json_stringify(data)); exit; }
    var b = mp_msg_begin(46);
    buffer_write(b, buffer_string, name);
    buffer_write(b, buffer_string, json_stringify(data));
    mp_msg_send(1, 255);
}

/// This game finished its copy of the scene.
function mp_scene_end(name)
{
    var s = global.mp_scene;
    if (s.phase != 1 || s.name != name || s.ended) exit;
    s.ended = true;
    if (!mp_active())
    {
        s.phase = 0;
        global.mp_scene_done_id = s.id;
        var fn = ds_map_find_value(global.mp_scene_done_cb, name);
        if (!is_undefined(fn)) mp_sdk_call("scene done " + name, fn, s.data);
        exit;
    }
    if (mp_is_host()) mp_scene_host_end(global.mp_local_id, s.id);
    else mp_scene_send_end(s.id);
}

function mp_scene_send_end(id_)
{
    var b = mp_msg_begin(48);
    buffer_write(b, buffer_u16, id_);
    mp_msg_send(1, 255);
}

function mp_scene_host_start(from, name, js)
{
    if (!is_undefined(global.mp_scene_h)) { mp_log("scene " + name + " requested by P" + string(from) + " while " + global.mp_scene_h.name + " runs - ignored"); exit; }
    global.mp_scene_hnext = (global.mp_scene_hnext mod 60000) + 1;
    var parts = [];
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].online) array_push(parts, m[i].pid);
    global.mp_scene_h = { id: global.mp_scene_hnext, name: name, json: js, parts: parts, ended: ds_map_create(), t: current_time };
    mp_log("host: mod scene " + name + " (" + string(global.mp_scene_hnext) + ") for " + string(array_length(parts)) + " players");
    mp_scene_broadcast(1);
}

function mp_scene_broadcast(phase)
{
    var b = mp_scene_send(phase, global.mp_scene_h, 0);
    buffer_seek(b, buffer_seek_start, 4);
    mp_scene_read_state(b);
}

function mp_scene_send(phase, h, target)
{
    var b = mp_msg_begin(47);
    buffer_write(b, buffer_u16, h.id);
    buffer_write(b, buffer_u8, phase);
    buffer_write(b, buffer_string, h.name);
    buffer_write(b, buffer_string, h.json);
    mp_msg_send(1, target);
    return b;
}

/// Host: a player (re)joined. A running scene: they play (or finish) their copy and are waited
/// for. Otherwise: the last finished scene, so a copy that was running when they left is closed.
function mp_scene_catch_up(pid)
{
    var h = global.mp_scene_h;
    if (!is_undefined(h))
    {
        var known = false;
        for (var i = 0; i < array_length(h.parts); i++) if (h.parts[i] == pid) known = true;
        if (!known) array_push(h.parts, pid);
        ds_map_delete(h.ended, pid);                 // they tell us again once their copy has ended
        mp_log("host: P" + string(pid) + " rejoined during mod scene " + h.name + " - sending it");
        mp_scene_send(1, h, pid);
        exit;
    }
    if (!is_undefined(global.mp_scene_last)) mp_scene_send(2, global.mp_scene_last, pid);
}

function mp_scene_host_end(from, id_)
{
    var h = global.mp_scene_h;
    if (is_undefined(h) || h.id != id_) exit;
    ds_map_replace(h.ended, from, true);
}

function mp_scene_host_step()
{
    if (!mp_is_host()) exit;
    var h = global.mp_scene_h;
    if (is_undefined(h)) exit;
    var done = true;
    for (var i = 0; i < array_length(h.parts); i++)
    {
        var mem = mp_member(h.parts[i]);
        if (is_undefined(mem) || !mp_present(h.parts[i])) continue;
        if (!ds_map_exists(h.ended, h.parts[i])) done = false;
    }
    if (current_time - h.t > 300000) { mp_log("host: mod scene " + h.name + " timed out"); done = true; }
    if (!done) exit;
    mp_scene_broadcast(2);
    global.mp_scene_last = { id: h.id, name: h.name, json: h.json };
    ds_map_destroy(h.ended);
    global.mp_scene_h = undefined;
}

function mp_scene_read_state(buf)
{
    var id_ = buffer_read(buf, buffer_u16);
    var phase = buffer_read(buf, buffer_u8);
    var name = buffer_read(buf, buffer_string);
    var js = buffer_read(buf, buffer_string);
    var data;
    try { data = json_parse(js); } catch (err) { data = {}; }
    if (phase == 1)
    {
        if (global.mp_scene.id == id_ && global.mp_scene.phase == 1)
        {
            // repeated start (after a rejoin): our copy may have ended while the host could not hear us
            if (global.mp_scene.ended && !mp_is_host()) mp_scene_send_end(id_);
            exit;
        }
        if (global.mp_scene_done_id == id_) exit;                              // already finished here
        global.mp_scene = { id: id_, name: name, phase: 1, data: data, ended: false };
        mp_log("mod scene " + name + " starts");
        var fn = ds_map_find_value(global.mp_scene_cb, name);
        if (is_undefined(fn)) { mp_log("mod scene " + name + " is not known in this game (mod missing?) - skipped"); mp_scene_end(name); exit; }
        mp_sdk_call("scene " + name, fn, data);
        exit;
    }
    if (global.mp_scene_done_id == id_) exit;                                  // repeated (rejoin)
    global.mp_scene_done_id = id_;
    if (global.mp_scene.id == id_) global.mp_scene.phase = 0;
    mp_log("mod scene " + name + " finished everywhere");
    var dfn = ds_map_find_value(global.mp_scene_done_cb, name);
    if (!is_undefined(dfn)) mp_sdk_call("scene done " + name, dfn, data);
}

function mp_scene_on_req(from, buf)
{
    var name = buffer_read(buf, buffer_string);
    var js = buffer_read(buf, buffer_string);
    if (mp_is_host()) mp_scene_host_start(from, name, js);
}

function mp_scene_on_state(from, buf)
{
    if (from != 1) exit;
    mp_scene_read_state(buf);
}

function mp_scene_on_end(from, buf)
{
    var id_ = buffer_read(buf, buffer_u16);
    if (mp_is_host()) mp_scene_host_end(from, id_);
}

// ================================================================ dialogue helper

/// Open the game's own text box with these pages. opts: { face (global.fc), expression
/// (global.fe), typer }. Inside a mod scene every game opens the same box; outside one it
/// is mirrored to the others like any other text.
function mp_say(pages, opts = {})
{
    if (is_string(pages)) pages = [pages];
    for (var i = 0; i < array_length(pages); i++)
    {
        var p = pages[i];
        if (i == array_length(pages) - 1 && string_pos("%", p) == 0) p += "/%";
        else if (string_char_at(p, string_length(p)) != "/" && string_pos("%", p) == 0) p += "/";
        global.msg[i] = p;
    }
    global.msg[array_length(pages)] = "%%";
    global.fc = variable_struct_exists(opts, "face") ? opts.face : 0;
    global.fe = variable_struct_exists(opts, "expression") ? opts.expression : 0;
    global.typer = variable_struct_exists(opts, "typer") ? opts.typer : 2;
    if (variable_global_exists("interact") && global.interact == 0) global.interact = 1;
    var dl = instance_create_depth(0, 0, object_get_depth(obj_dialoguer), obj_dialoguer);
    dl.free = 1;
    var fn = variable_struct_exists(opts, "on_close") ? opts.on_close : undefined;
    var es = variable_struct_exists(opts, "end_scene") && opts.end_scene;
    if (!is_undefined(fn) || es) array_push(global.mp_say_open, { dl: dl, fn: fn, end_scene: es, scene: global.mp_scene.name, t: 0 });
    return dl;
}

/// Every frame: boxes opened by mp_say that have closed -> on_close, and end_scene ends the scene.
function mp_say_step()
{
    var keep = [];
    for (var i = 0; i < array_length(global.mp_say_open); i++)
    {
        var w = global.mp_say_open[i];
        w.t += 1;
        if (w.t < 3 || instance_exists(w.dl) || instance_exists(obj_writer)) { array_push(keep, w); continue; }
        if (!is_undefined(w.fn)) { try { w.fn(); } catch (err) { mp_error("mod mp_say on_close", err); } }
        if (w.end_scene) mp_scene_end(w.scene);
    }
    global.mp_say_open = keep;
}

// ================================================================ mod compatibility

function mp_mods_announce()
{
    if (mp_is_host()) exit;
    var b = mp_msg_begin(45);
    buffer_write(b, buffer_string, json_stringify(global.mp_mods));
    mp_msg_send(1, 255);
}

function mp_mods_on_list(from, buf)
{
    var js = buffer_read(buf, buffer_string);
    if (!mp_is_host()) exit;
    var theirs;
    try { theirs = json_parse(js); } catch (err) { exit; }
    var problems = "";
    for (var i = 0; i < array_length(global.mp_mods); i++)
    {
        var mine = global.mp_mods[i];
        var found = undefined;
        for (var j = 0; j < array_length(theirs); j++) if (theirs[j].name == mine.name) found = theirs[j];
        if (is_undefined(found)) problems += mine.name + " missing; ";
        else if (string(found.version) != string(mine.version)) problems += mine.name + " " + string(found.version) + " (host " + string(mine.version) + "); ";
    }
    for (var j = 0; j < array_length(theirs); j++)
    {
        var known = false;
        for (var i = 0; i < array_length(global.mp_mods); i++) if (global.mp_mods[i].name == theirs[j].name) known = true;
        if (!known) problems += theirs[j].name + " only on their side; ";
    }
    if (problems == "") { mp_log("mods: P" + string(from) + " runs the same mods"); exit; }
    mp_log("mods: P" + string(from) + " differs - " + problems);
    mp_toast_show(mp_player_name(from) + " has different mods: " + problems);
}


/// variable_instance_exists() is false for GameMaker's built-in variables (x, y,
/// image_index, ...), which are exactly what objects usually sync.
function mp_sync_has(inst, n)
{
    switch (n)
    {
        case "x": case "y": case "image_index": case "image_speed": case "image_xscale": case "image_yscale":
        case "image_angle": case "image_alpha": case "image_blend": case "sprite_index": case "visible": case "depth":
        case "direction": case "speed": case "hspeed": case "vspeed":
            return true;
    }
    return variable_instance_exists(inst, n);
}
