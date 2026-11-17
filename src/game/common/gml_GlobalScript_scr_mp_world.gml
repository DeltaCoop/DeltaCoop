/// DeltaCoop — shared world: one host-authoritative copy of the campaign state.
///
/// DELTARUNE keeps its whole campaign in global variables (the save file is just a
/// dump of them — see docs/phase1/SAVES_AND_PARTY.md). We track exactly that set:
///   - every game diffs its tracked globals against a shadow copy;
///   - a CLIENT sends its local change to the host; the HOST validates it, applies it
///     and broadcasts it; everyone else applies what the host says (host order wins);
///   - a joining client gets a full SNAPSHOT of the host's state — the host's save,
///     transferred in memory, never written to the guest's disk;
///   - when any player changes room, the host tells everyone to follow.
/// Nothing here runs unless a session is active.
///
/// Game message types: 1 SET, 2 SNAPSHOT, 3 SNAPSHOT-REQUEST, 4 ROOM, 7 EVENT,
/// 8 CLAIM-REQUEST, 9 CLAIM-RESULT  (docs/PROTOCOL.md)


function mp_track_add(name, kind)
{
    array_push(global.mp_track, { name: name, kind: kind });
}

function mp_world_init()
{
    global.mp_track = [];
    // kind 0 = number/string, 1 = 1-D array, 2 = 2-D array. Names missing in a chapter are skipped.
    var scalars = ["plot", "gold", "xp", "lv", "maxtension", "lweapon", "larmor", "lxp", "llv", "lgold",
                   "lhp", "lmaxhp", "lat", "ldf", "lwstrength", "ladef", "boltspeed", "grazeamt", "grazesize",
                   "truename", "lcharname"];
    for (var i = 0; i < array_length(scalars); i++) mp_track_add(scalars[i], 0);
    var arrays = ["char", "hp", "maxhp", "at", "df", "mag", "guts", "charweapon", "chararmor1", "chararmor2",
                  "weaponstyle", "item", "keyitem", "weapon", "armor", "litem", "phone", "pocketitem", "othername"];
    for (var i = 0; i < array_length(arrays); i++) mp_track_add(arrays[i], 1);
    var arrays2 = ["itemat", "itemdf", "itemmag", "itembolts", "itemgrazeamt", "itemgrazesize", "itemboltspeed", "itemspecial", "spell"];
    for (var i = 0; i < array_length(arrays2); i++) mp_track_add(arrays2[i], 2);
    mp_track_add("flag", 1);                               // last: the big one, scanned in slices
    global.mp_flag_id     = array_length(global.mp_track) - 1;
    global.mp_plot_id     = 0;
    global.mp_char_id     = array_length(scalars);

    global.mp_shadow      = [];
    global.mp_flag_cursor = 0;
    global.mp_scan_phase  = 0;
    global.mp_out         = [];                            // pending changes: [tid, i, j, value]
    global.mp_world_ready = false;                         // client: snapshot applied
    global.mp_snapreq_timer = 0;
    global.mp_follow      = undefined;                     // pending room follow
    global.mp_place       = undefined;                     // position to take after a follow
    global.mp_room_followed = false;
    global.mp_room_announce = false;
    global.mp_claims      = ds_map_create();               // key -> winner pid
    global.mp_claim_cb    = ds_map_create();               // key -> callback
    global.mp_evt_counter = 0;
}

function mp_neq(a, b)
{
    if (is_string(a) != is_string(b)) return true;
    if (is_undefined(a) || is_undefined(b)) return is_undefined(a) != is_undefined(b);
    if (is_array(a) || is_array(b)) return false;
    return a != b;
}

function mp_copy1(a)
{
    var n = array_length(a);
    var o = array_create(n, 0);
    for (var i = 0; i < n; i++) o[i] = a[i];
    return o;
}

/// Take the current globals as the agreed state (no changes are generated from it).
function mp_world_reshadow()
{
    var t = global.mp_track;
    for (var tid = 0; tid < array_length(t); tid++)
    {
        var e = t[tid];
        if (!variable_global_exists(e.name)) { global.mp_shadow[tid] = undefined; continue; }
        var v = variable_global_get(e.name);
        if (e.kind == 0) global.mp_shadow[tid] = v;
        else if (e.kind == 1) global.mp_shadow[tid] = is_array(v) ? mp_copy1(v) : undefined;
        else
        {
            if (!is_array(v)) { global.mp_shadow[tid] = undefined; continue; }
            var o = array_create(array_length(v), 0);
            for (var i = 0; i < array_length(v); i++) o[i] = is_array(v[i]) ? mp_copy1(v[i]) : [];
            global.mp_shadow[tid] = o;
        }
    }
    global.mp_out = [];
}

function mp_world_session_start()
{
    global.mp_world_ready = mp_is_host();
    global.mp_snapreq_timer = 0;
    global.mp_follow = undefined;
    global.mp_place = undefined;
    global.mp_room_followed = false;
    global.mp_room_announce = false;
    ds_map_clear(global.mp_claims);
    mp_world_reshadow();
}

// ---------------------------------------------------------------- change detection

function mp_world_scan_entry(tid, lo, hi)
{
    var e = global.mp_track[tid];
    if (!variable_global_exists(e.name)) exit;
    var v = variable_global_get(e.name);
    var sh = global.mp_shadow[tid];
    if (e.kind == 0)
    {
        if (mp_neq(v, sh)) { global.mp_shadow[tid] = v; array_push(global.mp_out, [tid, 0, 0, v]); }
        exit;
    }
    if (!is_array(v)) exit;
    if (!is_array(sh)) { sh = []; global.mp_shadow[tid] = sh; }
    if (e.kind == 1)
    {
        var n = min(array_length(v), hi);
        for (var i = lo; i < n; i++)
        {
            var cur = v[i];
            if (i >= array_length(sh) || mp_neq(cur, sh[i]))
            {
                array_set(sh, i, cur);
                array_push(global.mp_out, [tid, i, 0, cur]);
            }
        }
        global.mp_shadow[tid] = sh;
        exit;
    }
    for (var i = 0; i < array_length(v); i++)
    {
        var row = v[i];
        if (!is_array(row)) continue;
        if (i >= array_length(sh) || !is_array(sh[i])) array_set(sh, i, []);
        var srow = sh[i];
        for (var j = 0; j < array_length(row); j++)
        {
            var cur = row[j];
            if (j >= array_length(srow) || mp_neq(cur, srow[j]))
            {
                array_set(srow, j, cur);
                array_push(global.mp_out, [tid, i, j, cur]);
            }
        }
        array_set(sh, i, srow);
    }
    global.mp_shadow[tid] = sh;
}

function mp_world_scan_all()
{
    for (var tid = 0; tid < array_length(global.mp_track); tid++) mp_world_scan_entry(tid, 0, 100000);
}

function mp_world_scan()
{
    var n = array_length(global.mp_track);
    // Small state: every other frame. Flags (thousands): 1500 per frame, full pass ~0.25 s.
    global.mp_scan_phase = (global.mp_scan_phase + 1) mod 2;
    if (global.mp_scan_phase == 0)
        for (var tid = 0; tid < n - 1; tid++) mp_world_scan_entry(tid, 0, 100000);
    var lo = global.mp_flag_cursor;
    mp_world_scan_entry(global.mp_flag_id, lo, lo + 1500);
    global.mp_flag_cursor = lo + 1500;
    if (variable_global_exists("flag") && global.mp_flag_cursor >= array_length(global.flag)) global.mp_flag_cursor = 0;
}

// ---------------------------------------------------------------- values on the wire

function mp_w_val(b, v)
{
    if (is_string(v)) { buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_string, v); }
    else if (is_real(v) || is_bool(v) || is_int32(v) || is_int64(v)) { buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_f64, v); }
    else { buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_f64, 0); }
}

function mp_r_val(b)
{
    var t = buffer_read(b, buffer_u8);
    if (t == 1) return buffer_read(b, buffer_string);
    return buffer_read(b, buffer_f64);                     // always a real (never int32: avoids integer division surprises)
}

function mp_world_flush()
{
    var q = global.mp_out;
    var total = array_length(q);
    if (total == 0) exit;
    var target = mp_is_host() ? 0 : 255;
    var pos = 0;
    while (pos < total)
    {
        var cnt = min(40, total - pos);
        var b = mp_msg_begin(1);
        buffer_write(b, buffer_u8, cnt);
        for (var k = 0; k < cnt; k++)
        {
            var c = q[pos + k];
            buffer_write(b, buffer_u8, c[0]);
            buffer_write(b, buffer_u16, c[1]);
            buffer_write(b, buffer_u8, c[2]);
            mp_w_val(b, c[3]);
        }
        mp_msg_send(1, target);
        pos += cnt;
    }
    global.mp_out = [];
}

/// Write one tracked value into the game's globals (and optionally the shadow).
function mp_world_apply(tid, i, j, val, to_shadow)
{
    var e = global.mp_track[tid];
    if (!variable_global_exists(e.name)) exit;
    if (e.kind == 0)
    {
        variable_global_set(e.name, val);
        if (to_shadow) global.mp_shadow[tid] = val;
    }
    else if (e.kind == 1)
    {
        var a = variable_global_get(e.name);
        if (!is_array(a)) exit;
        array_set(a, i, val);
        variable_global_set(e.name, a);
        if (to_shadow)
        {
            if (!is_array(global.mp_shadow[tid])) global.mp_shadow[tid] = [];
            var sh = global.mp_shadow[tid];
            array_set(sh, i, val);
            global.mp_shadow[tid] = sh;
        }
    }
    else
    {
        var a = variable_global_get(e.name);
        if (!is_array(a) || i >= array_length(a) || !is_array(a[i])) exit;
        var row = a[i];
        array_set(row, j, val);
        array_set(a, i, row);
        variable_global_set(e.name, a);
        if (to_shadow)
        {
            if (!is_array(global.mp_shadow[tid])) global.mp_shadow[tid] = [];
            var sh = global.mp_shadow[tid];
            if (i >= array_length(sh) || !is_array(sh[i])) array_set(sh, i, []);
            var srow = sh[i];
            array_set(srow, j, val);
            array_set(sh, i, srow);
            global.mp_shadow[tid] = sh;
        }
    }
    if (tid == global.mp_char_id) mp_world_party_changed();
}

function mp_world_current(tid, i, j)
{
    var e = global.mp_track[tid];
    if (!variable_global_exists(e.name)) return 0;
    var v = variable_global_get(e.name);
    if (e.kind == 0) return v;
    if (!is_array(v) || i >= array_length(v)) return 0;
    if (e.kind == 1) return v[i];
    var row = v[i];
    if (!is_array(row) || j >= array_length(row)) return 0;
    return row[j];
}

/// Host rule set: may this client change be accepted?
function mp_world_allow(from, tid, i, j, val)
{
    // Story progress never moves backwards through an ordinary update (a lagging
    // client must not rewind everyone). A snapshot can still set anything.
    if (tid == global.mp_plot_id && is_real(val) && val < global.plot) return false;
    return mp_api_filter(from, global.mp_track[tid].name, i, j, val);
}

function mp_world_on_set(from, buf)
{
    var cnt = buffer_read(buf, buffer_u8);
    for (var k = 0; k < cnt; k++)
    {
        var tid = buffer_read(buf, buffer_u8);
        var i = buffer_read(buf, buffer_u16);
        var j = buffer_read(buf, buffer_u8);
        var val = mp_r_val(buf);
        if (tid >= array_length(global.mp_track)) continue;
        if (mp_is_host())
        {
            if (mp_world_allow(from, tid, i, j, val)) mp_world_apply(tid, i, j, val, true);
            else val = mp_world_current(tid, i, j);           // refused: tell everyone the truth
            array_push(global.mp_out, [tid, i, j, val]);       // host broadcast (the sender gets it back too)
        }
        else if (from == 1)
        {
            mp_world_apply(tid, i, j, val, true);
        }
        mp_api_fire("state_changed", global.mp_track[tid].name);
    }
}

/// The party roster changed remotely: let the menu controller recount it (same
/// bookkeeping scr_getchar does). Followers are rebuilt by the game on the next room.
function mp_world_party_changed()
{
    if (!instance_exists(obj_darkcontroller)) exit;
    with (obj_darkcontroller)
    {
        if (!variable_instance_exists(id, "chartotal")) continue;
        chartotal = 0;
        havechar[0] = 0; havechar[1] = 0; havechar[2] = 0;
        for (var q = 0; q < 3; q++)
        {
            if (global.char[q] != 0) chartotal += 1;
            if (global.char[q] >= 1 && global.char[q] <= 3)
            {
                havechar[global.char[q] - 1] = 1;
                charpos[global.char[q] - 1] = q;
            }
        }
    }
}

// ---------------------------------------------------------------- snapshot (the host's save, in memory)

function mp_world_send_snapshot(pid)
{
    if (!mp_is_host() || !instance_exists(obj_mainchara)) exit;
    var t = global.mp_track;
    var b = mp_msg_begin(2);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_f32, obj_mainchara.x);
    buffer_write(b, buffer_f32, obj_mainchara.y);
    buffer_write(b, buffer_u8, global.darkzone);
    buffer_write(b, buffer_u8, clamp(global.facing, 0, 3));
    buffer_write(b, buffer_u8, array_length(t));
    for (var tid = 0; tid < array_length(t); tid++)
    {
        var e = t[tid];
        var v = variable_global_exists(e.name) ? variable_global_get(e.name) : undefined;
        if (e.kind == 0) { mp_w_val(b, v); continue; }
        if (!is_array(v)) { buffer_write(b, buffer_u16, 0); continue; }
        if (e.kind == 1)
        {
            if (tid == global.mp_flag_id)
            {
                // sparse: most flags are 0
                var nz = 0;
                for (var i = 0; i < array_length(v); i++) if (mp_neq(v[i], 0)) nz++;
                buffer_write(b, buffer_u16, nz);
                for (var i = 0; i < array_length(v); i++)
                    if (mp_neq(v[i], 0)) { buffer_write(b, buffer_u16, i); mp_w_val(b, v[i]); }
            }
            else
            {
                buffer_write(b, buffer_u16, array_length(v));
                for (var i = 0; i < array_length(v); i++) mp_w_val(b, v[i]);
            }
            continue;
        }
        buffer_write(b, buffer_u16, array_length(v));
        for (var i = 0; i < array_length(v); i++)
        {
            var row = v[i];
            var m = is_array(row) ? array_length(row) : 0;
            buffer_write(b, buffer_u8, m);
            for (var j = 0; j < m; j++) mp_w_val(b, row[j]);
        }
    }
    var bytes = buffer_tell(b);
    mp_msg_send(1, pid);
    mp_log("sent world snapshot to P" + string(pid) + " (" + string(bytes) + " bytes)");
}

function mp_world_on_snapshot(from, buf)
{
    if (mp_is_host() || from != 1) exit;
    var hroom = buffer_read(buf, buffer_u16);
    var hx = buffer_read(buf, buffer_f32);
    var hy = buffer_read(buf, buffer_f32);
    var hdark = buffer_read(buf, buffer_u8);
    var hface = buffer_read(buf, buffer_u8);
    var n = buffer_read(buf, buffer_u8);
    var t = global.mp_track;
    if (n != array_length(t)) { mp_log("snapshot layout mismatch (different mod build?)"); exit; }
    for (var tid = 0; tid < n; tid++)
    {
        var e = t[tid];
        var have = variable_global_exists(e.name);
        if (e.kind == 0)
        {
            var val = mp_r_val(buf);
            if (have) variable_global_set(e.name, val);
            continue;
        }
        var a = have ? variable_global_get(e.name) : undefined;
        if (e.kind == 1)
        {
            var cnt = buffer_read(buf, buffer_u16);
            if (tid == global.mp_flag_id)
            {
                if (is_array(a)) for (var i = 0; i < array_length(a); i++) array_set(a, i, 0);
                for (var k = 0; k < cnt; k++)
                {
                    var idx = buffer_read(buf, buffer_u16);
                    var val = mp_r_val(buf);
                    if (is_array(a)) array_set(a, idx, val);
                }
            }
            else
            {
                for (var i = 0; i < cnt; i++)
                {
                    var val = mp_r_val(buf);
                    if (is_array(a)) array_set(a, i, val);
                }
            }
            if (is_array(a)) variable_global_set(e.name, a);
            continue;
        }
        var rows = buffer_read(buf, buffer_u16);
        for (var i = 0; i < rows; i++)
        {
            var m = buffer_read(buf, buffer_u8);
            for (var j = 0; j < m; j++)
            {
                var val = mp_r_val(buf);
                if (is_array(a) && i < array_length(a) && is_array(a[i]))
                {
                    var row = a[i];
                    array_set(row, j, val);
                    array_set(a, i, row);
                }
            }
        }
        if (is_array(a)) variable_global_set(e.name, a);
    }
    mp_world_reshadow();
    mp_world_party_changed();
    global.mp_world_ready = true;
    mp_log("world snapshot applied (plot " + string(global.plot) + ", host room " + string(hroom) + ")");
    mp_api_fire("snapshot_applied", from);
    if (room != hroom || !instance_exists(obj_mainchara))
        global.mp_follow = { rm: hroom, entrance: 0, dark: hdark, x: hx, y: hy, facing: hface };
}

// ---------------------------------------------------------------- room follow

/// Controller Room Start event.
function mp_room_start()
{
    if (!mp_active()) exit;
    if (global.mp_room_followed) global.mp_room_followed = false;     // we were pulled here: nothing to announce
    else global.mp_room_announce = true;                              // we moved by ourselves
}

function mp_room_send(target)
{
    var b = mp_msg_begin(4);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_u8, clamp(global.entrance, 0, 255));
    buffer_write(b, buffer_u8, global.darkzone);
    buffer_write(b, buffer_f32, obj_mainchara.x);
    buffer_write(b, buffer_f32, obj_mainchara.y);
    buffer_write(b, buffer_u8, clamp(global.facing, 0, 3));
    mp_msg_send(1, target);
}

function mp_world_on_room(from, buf)
{
    var f = {};
    f.rm       = buffer_read(buf, buffer_u16);
    f.entrance = buffer_read(buf, buffer_u8);
    f.dark     = buffer_read(buf, buffer_u8);
    f.x        = buffer_read(buf, buffer_f32);
    f.y        = buffer_read(buf, buffer_f32);
    f.facing   = buffer_read(buf, buffer_u8);
    if (mp_is_host())
    {
        // A client moved: everyone else follows (the host decides the order).
        var m = global.mp_lobby.members;
        for (var i = 0; i < array_length(m); i++)
        {
            if (m[i].pid == from || m[i].pid == global.mp_local_id || !m[i].online) continue;
            var b = mp_msg_begin(4);
            buffer_write(b, buffer_u16, f.rm);
            buffer_write(b, buffer_u8, f.entrance);
            buffer_write(b, buffer_u8, f.dark);
            buffer_write(b, buffer_f32, f.x);
            buffer_write(b, buffer_f32, f.y);
            buffer_write(b, buffer_u8, f.facing);
            mp_msg_send(1, m[i].pid);
        }
    }
    else if (from != 1) exit;
    if (f.rm != room) global.mp_follow = f;
    mp_log("room change by P" + string(from) + " -> room " + string(f.rm));
}

/// True while this player must not be yanked to another room.
function mp_follow_blocked()
{
    if (variable_global_exists("fighting") && global.fighting == 1) return true;
    if (instance_exists(obj_battlecontroller)) return true;
    return false;
}

function mp_world_follow_tick()
{
    // 1) arrive: take the mover's position once our player exists in the new room
    if (!is_undefined(global.mp_place) && instance_exists(obj_mainchara))
    {
        var p = global.mp_place;
        if (p.entrance == 0)
        {
            obj_mainchara.x = p.x;
            obj_mainchara.y = p.y;
            if (global.interact == 3) global.interact = 0;
        }
        global.mp_place = undefined;
    }
    // 2) leave: follow a pending room change
    if (!is_undefined(global.mp_follow) && !mp_follow_blocked())
    {
        var f = global.mp_follow;
        global.mp_follow = undefined;
        if (f.rm != room && room_exists(f.rm))
        {
            global.entrance = f.entrance;
            global.darkzone = f.dark;
            global.facing = f.facing;
            global.interact = (f.entrance > 0) ? 3 : 0;
            global.mp_room_followed = true;
            global.mp_room_announce = false;
            global.mp_place = f;
            mp_api_fire("room_follow", f.rm);
            room_goto(f.rm);
        }
    }
}

// ---------------------------------------------------------------- per-frame driver

function mp_world_step_end()
{
    if (!global.mp_world_ready)
    {
        // Client waiting for the host's world: ask until it arrives.
        global.mp_snapreq_timer -= 1;
        if (global.mp_snapreq_timer <= 0)
        {
            global.mp_snapreq_timer = 45;
            mp_msg_begin(3);
            mp_msg_send(1, 255);
        }
        mp_world_follow_tick();
        exit;
    }
    if (global.mp_room_announce && instance_exists(obj_mainchara))
    {
        global.mp_room_announce = false;
        // Everything that changed before the door (flags, party, items) must reach the
        // others BEFORE they build the new room, so flush the whole state first: the
        // reliable channel keeps this order.
        mp_world_scan_all();
        mp_world_flush();
        mp_room_send(mp_is_host() ? 0 : 255);
        mp_api_fire("room_changed", room);
    }
    mp_world_scan();
    mp_world_flush();
    mp_world_follow_tick();
}

/// Game-message dispatch (called from the Async event).
function mp_on_msg(from, type, buf, size)
{
    switch (type)
    {
        case 1:      mp_world_on_set(from, buf); break;
        case 2:     mp_world_on_snapshot(from, buf); break;
        case 3:  if (mp_is_host()) mp_world_send_snapshot(from); break;
        case 4:     mp_world_on_room(from, buf); break;
        case 7:    mp_api_on_event(from, buf); break;
        case 8: mp_api_on_claim_req(from, buf); break;
        case 9: mp_api_on_claim_res(from, buf); break;
    }
}

// ---------------------------------------------------------------- saves & permissions

/// Clients never write save files during a session: shared progress lives with the
/// host, and a guest's personal saves must stay untouched.
function mp_save_blocked()
{
    if (!mp_active() || mp_is_host()) return false;
    mp_toast_show("Saved on the host (your own saves are untouched)");
    return true;
}

/// Shared equipment: the host, or the Kris player when the host allowed it.
function mp_can_equip()
{
    if (!mp_active() || mp_is_host()) return true;
    return global.mp_lobby.kris_equip && mp_my_char() == 1;
}

function mp_equip_denied()
{
    mp_toast_show(global.mp_lobby.kris_equip ? "Only the host or Kris can change equipment" : "Only the host can change equipment");
    var snd = asset_get_index("snd_cantselect");
    if (snd >= 0) audio_play_sound(snd, 50, 0);
}
