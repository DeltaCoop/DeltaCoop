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
    // Items, equipment and money change hands: those changes are compare-and-swap
    // batches the host accepts or refuses as a whole (no duplicated or lost items).
    global.mp_cas = array_create(array_length(global.mp_track), false);
    var cas = ["gold", "lgold", "lweapon", "larmor", "item", "keyitem", "weapon", "armor", "charweapon", "chararmor1", "chararmor2", "litem", "pocketitem"];
    for (var i = 0; i < array_length(global.mp_track); i++)
        for (var j = 0; j < array_length(cas); j++)
            if (global.mp_track[i].name == cas[j]) global.mp_cas[i] = true;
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

/// Index of a tracked value by name (-1 if not tracked).
function mp_track_id(name)
{
    for (var i = 0; i < array_length(global.mp_track); i++) if (global.mp_track[i].name == name) return i;
    return -1;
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
        if (mp_neq(v, sh)) { array_push(global.mp_out, [tid, 0, 0, v, sh]); global.mp_shadow[tid] = v; }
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
                var old = (i < array_length(sh)) ? sh[i] : 0;
                array_set(sh, i, cur);
                array_push(global.mp_out, [tid, i, 0, cur, old]);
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
                var old = (j < array_length(srow)) ? srow[j] : 0;
                array_set(srow, j, cur);
                array_push(global.mp_out, [tid, i, j, cur, old]);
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
    if (mp_ev_copy_running())
    {
        // our copy of someone else's scene: its results are reported by the owner
        global.mp_out = [];
        exit;
    }
    global.mp_out = [];
    var host = mp_is_host();
    var target = host ? 0 : 255;
    var plain = [];
    var cas = [];
    // in a shared battle a guest's HP reaches the host only as damage reports (scr_mp_bt09): a plain value
    // would overwrite hits from the other games (two games hitting the same unplayed character)
    var hp_tid = (!host && mp_bt_coop()) ? mp_track_id("hp") : -2;
    for (var k = 0; k < total; k++)
    {
        if (q[k][0] == hp_tid) continue;
        if (!host && global.mp_cas[q[k][0]] && array_length(q[k]) > 4) array_push(cas, q[k]);
        else array_push(plain, q[k]);
    }
    var pos = 0;
    var np = array_length(plain);
    while (pos < np)
    {
        var cnt = min(40, np - pos);
        var b = mp_msg_begin(1);
        buffer_write(b, buffer_u8, 0);                 // flags: plain values
        buffer_write(b, buffer_u8, cnt);
        for (var k = 0; k < cnt; k++)
        {
            var c = plain[pos + k];
            buffer_write(b, buffer_u8, c[0]);
            buffer_write(b, buffer_u16, c[1]);
            buffer_write(b, buffer_u8, c[2]);
            mp_w_val(b, c[3]);
        }
        mp_msg_send(1, target);
        pos += cnt;
    }
    // One atomic batch per FAMILY of values that change hands together: weapons (the
    // bag + who holds what), armour, and items/money. Both sides of an equipment swap
    // travel in one batch; an unrelated pick-up in the same frame is judged on its own.
    for (var fam = 0; fam < 3; fam++)
    {
        var part = [];
        for (var k = 0; k < array_length(cas); k++)
            if (mp_world_family(global.mp_track[cas[k][0]].name) == fam) array_push(part, cas[k]);
        var nc = min(array_length(part), 120);
        if (nc == 0) continue;
        var b = mp_msg_begin(1);
        buffer_write(b, buffer_u8, 1);                 // flags: atomic compare-and-swap
        buffer_write(b, buffer_u8, nc);
        for (var k = 0; k < nc; k++)
        {
            var c = part[k];
            buffer_write(b, buffer_u8, c[0]);
            buffer_write(b, buffer_u16, c[1]);
            buffer_write(b, buffer_u8, c[2]);
            mp_w_val(b, c[3]);
            mp_w_val(b, c[4]);
        }
        mp_msg_send(1, 255);
    }
}

function mp_world_family(name)
{
    if (name == "weapon" || name == "charweapon" || name == "lweapon") return 0;
    if (name == "armor" || name == "chararmor1" || name == "chararmor2" || name == "larmor") return 1;
    return 2;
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
    mp_sbx_took(tid);                                  // a mirrored store keeps the shared value (scr_mp_shop)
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
    var flags = buffer_read(buf, buffer_u8);
    var cnt = buffer_read(buf, buffer_u8);
    if (flags & 1) { mp_world_on_cas(from, buf, cnt); exit; }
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

/// Host: an atomic batch of item / equipment / money changes. It is accepted only if
/// every value is still what the sender saw (old == current). One safe exception: an
/// item put into an inventory slot that meanwhile got filled goes to the next free
/// slot instead (two players picking things up at once both keep theirs). Otherwise
/// the WHOLE batch is refused and everybody - the sender too - gets the true values,
/// so an item can neither be duplicated nor lost.
function mp_world_on_cas(from, buf, cnt)
{
    var e = [];
    for (var k = 0; k < cnt; k++)
    {
        var c = {};
        c.tid = buffer_read(buf, buffer_u8);
        c.i = buffer_read(buf, buffer_u16);
        c.j = buffer_read(buf, buffer_u8);
        c.val = mp_r_val(buf);
        c.old = mp_r_val(buf);
        c.orig = c.i;
        array_push(e, c);
    }
    if (!mp_is_host()) exit;
    var ok = true;
    var moved = 0;
    var taken = [];                                     // slots this batch already filled
    for (var k = 0; k < cnt; k++)
    {
        var c = e[k];
        if (c.tid >= array_length(global.mp_track)) { ok = false; break; }
        var cur = mp_world_current(c.tid, c.i, c.j);
        if (!mp_neq(cur, c.old) || !mp_neq(cur, c.val)) continue;      // unchanged since, or already so
        var te = global.mp_track[c.tid];
        if (te.kind == 1 && !mp_neq(c.old, 0) && mp_neq(c.val, 0) && mp_world_is_bag(te.name))
        {
            var a = variable_global_get(te.name);
            var fslot = -1;
            for (var q = 0; q < array_length(a); q++)
            {
                if (mp_neq(a[q], 0)) continue;
                var used = false;
                for (var u = 0; u < array_length(taken); u++) if (taken[u] == te.name + ":" + string(q)) used = true;
                if (!used) { fslot = q; break; }
            }
            if (fslot >= 0) { c.i = fslot; array_push(taken, te.name + ":" + string(fslot)); moved += 1; continue; }
        }
        ok = false;
        break;
    }
    if (ok)
    {
        for (var k = 0; k < cnt; k++)
        {
            var c = e[k];
            if (!mp_world_allow(from, c.tid, c.i, c.j, c.val)) continue;
            mp_world_apply(c.tid, c.i, c.j, c.val, true);
            mp_api_fire("state_changed", global.mp_track[c.tid].name);
        }
        if (moved > 0) mp_log("inventory: P" + string(from) + "'s new item went to the next free slot");
    }
    else mp_log("inventory: refused P" + string(from) + "'s change (someone changed it first)");
    // everybody, the sender too, gets the outcome (and the slot the sender wrote into)
    for (var k = 0; k < cnt; k++)
    {
        var c = e[k];
        if (c.tid >= array_length(global.mp_track)) continue;
        array_push(global.mp_out, [c.tid, c.i, c.j, mp_world_current(c.tid, c.i, c.j)]);
        if (c.orig != c.i) array_push(global.mp_out, [c.tid, c.orig, c.j, mp_world_current(c.tid, c.orig, c.j)]);
    }
    if (!ok) mp_toast_to(from, "Someone else got to it first");
}

function mp_world_is_bag(name)
{
    return name == "item" || name == "keyitem" || name == "weapon" || name == "armor" || name == "litem" || name == "pocketitem";
}

/// Host: show a short message on one player's screen.
function mp_toast_to(pid, text)
{
    if (pid == global.mp_local_id) { mp_toast_show(text); exit; }
    var b = mp_msg_begin(36);
    buffer_write(b, buffer_string, text);
    mp_msg_send(1, pid);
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
    mp_sbx_took_all();
    global.mp_world_ready = true;
    mp_log("world snapshot applied (plot " + string(global.plot) + ", host room " + string(hroom) + ")");
    mp_api_fire("snapshot_applied", from);
    if (room != hroom || !instance_exists(obj_mainchara))
        global.mp_follow = { rm: hroom, entrance: 0, dark: hdark, x: hx, y: hy, facing: hface, from: 1 };
}

// ---------------------------------------------------------------- room follow

/// Controller Room Start event.
function mp_room_start()
{
    mp_exit_room_start();
    mp_sync_room_start();
    mp_api_fire("room_start", room);
    mp_sync_bind_room();            // after the mods' room_start (they may create what they bind)
    if (!mp_active()) exit;
    if (global.mp_ex_transit)
    {
        // the whole party went through a door together: everyone arrives by themselves -
        // the host still announces where it arrived, so a game that could not go through
        // (door not found there) follows instead of staying behind (playtest 2026-11-18)
        global.mp_ex_transit = false;
        global.mp_room_followed = false;
        if (mp_is_host()) global.mp_room_announce = true;
        exit;
    }
    // a game over is personal: never pull the party into the game-over room
    if (string_pos("gameover", room_get_name(room)) > 0) { global.mp_room_followed = false; exit; }
    if (global.mp_room_followed) global.mp_room_followed = false;     // we were pulled here: nothing to announce
    else global.mp_room_announce = true;                              // a story / scripted room change: the others follow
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
    f.from     = from;
    if (!room_exists(f.rm)) { mp_log("room change by P" + string(from) + " to an unknown room " + string(f.rm) + " ignored"); exit; }
    if (string_pos("gameover", room_get_name(f.rm)) > 0) exit;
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
    if (mp_ev_busy() && !mp_ev_copy_stranded()) return true;   // a synchronized story event is still playing here
    if (mp_shop_follow_wait()) return true;        // our mirrored store is still saying goodbye (scr_mp_shop)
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
        if (p.rm == room)
        {
            obj_mainchara.x = p.x;
            obj_mainchara.y = p.y;
            if (global.interact == 3) global.interact = 0;
        }
        global.mp_place = undefined;
    }
    // 2) leave: follow a pending room change (not while our own door transition runs: we
    //    arrive in that room by ourselves, and the follow then has nothing to do)
    if (!is_undefined(global.mp_follow) && !mp_follow_blocked() && !global.mp_ex_transit)
    {
        var f = global.mp_follow;
        global.mp_follow = undefined;
        if (f.rm != room && room_exists(f.rm))
        {
            // Followed (non-door) transitions enter with entrance 0 and take the mover's
            // position. The mover's entrance number refers to markers of ITS route into
            // the room; obj_mainchara's Create looks that marker up and halts the game
            // when the room has none (playtest 2026-11-17: obj_markerA missing).
            mp_log("following P" + string(f.from) + " to room " + room_get_name(f.rm) + " (their entrance " + string(f.entrance) + ", placed at " + string(round(f.x)) + "," + string(round(f.y)) + ")");
            f.entrance = 0;
            global.entrance = 0;
            global.darkzone = f.dark;
            global.facing = f.facing;
            global.interact = 0;
            global.mp_room_followed = true;
            global.mp_room_announce = false;
            global.mp_place = f;
            mp_api_fire("room_follow", f.rm);
            mp_audio_leaving(f.rm);                    // the room's own exit did not run here (scr_mp_audio)
            mp_ev_leave_stranded();                    // a copy of a finished scene ends with the room (scr_mp_story)
            room_goto(f.rm);
        }
    }
}

// ---------------------------------------------------------------- per-frame driver

function mp_world_step_end()
{
    mp_sbx_restore();                                  // a mirrored store's purchases never reach the scan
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
    mp_live_heard(from);                 // any message from their game: it is running
    switch (type)
    {
        case 51: break;                  // heartbeat (scr_mp_live)
        case 1:      if (!mp_ev_hold_set(from, buf, size, 1)) mp_world_on_set(from, buf); break;
        case 2:     if (!mp_ev_hold_set(from, buf, size, 2)) mp_world_on_snapshot(from, buf); break;
        case 3:  if (mp_is_host()) mp_world_send_snapshot(from); break;
        case 4:     mp_world_on_room(from, buf); break;
        case 7:    mp_api_on_event(from, buf); break;
        case 8: mp_api_on_claim_req(from, buf); break;
        case 9: mp_api_on_claim_res(from, buf); break;
        case 10: mp_status_on_msg(from, buf); break;
        case 11: mp_dlg_on_begin(from, buf); break;
        case 12: mp_dlg_on_adv(from, buf); break;
        case 13: mp_dlg_on_choice(from, buf); break;
        case 14: mp_vote_on_cast(from, buf); break;
        case 15: mp_vote_on_state(from, buf); break;
        case 16: mp_exit_on_report(from, buf); break;
        case 17: mp_exit_on_state(from, buf); break;
        case 18: mp_ready_on_set(from, buf); break;
        case 19: mp_ready_on_state(from, buf); break;
        case 21: mp_bt_log_msg(from, type, buf, size); mp_bt_on_input(from, buf); break;
        case 22: mp_bt_log_msg(from, type, buf, size); mp_bt_on_bolt(from, buf); break;
        case 23: mp_bt_log_msg(from, type, buf, size); mp_bt_on_bust(from, buf); break;
        case 24: mp_bt_on_soul(from, buf); break;
        case 25: mp_bt_on_sync(from, buf); break;
        case 26: mp_bt_log_msg(from, type, buf, size); mp_bt_on_graze(from, buf); break;
        case 30: mp_dlg_on_end(from, buf); break;
        case 31: mp_bt_on_start(from, buf); break;
        case 32: mp_bt_on_go(from, buf); break;
        case 34: mp_bt_on_replay(from, buf, size); break;
        case 35: mp_bt_log_msg(from, type, buf, size); mp_bt_on_joined(from, buf); break;
        case 36: if (from == 1) mp_toast_show(buffer_read(buf, buffer_string)); break;
        case 37: mp_pre_on_input(from, buf); break;
        case 38: mp_ev_on_start(from, buf); break;
        case 39: mp_ev_on_state(from, buf); break;
        case 40: mp_ev_on_end(from, buf); break;
        case 41: mp_dlg_on_at(from, buf); break;
        case 42: mp_sync_on_vars(from, buf); break;
        case 43: mp_sync_on_ctrl(from, buf); break;
        case 45: mp_mods_on_list(from, buf); break;
        case 46: mp_scene_on_req(from, buf); break;
        case 47: mp_scene_on_state(from, buf); break;
        case 48: mp_scene_on_end(from, buf); break;
        case 49: mp_sync_on_req(from, buf); break;
        case 50: mp_replay_on(from, buf); break;
        case 52: mp_prop_on_act(from, buf); break;
        case 53: mp_prop_on_state(from, buf); break;
        case 54: mp_save_on_menu(from, buf); break;
        case 55: mp_save_on_req(from, buf); break;
        case 56: mp_save_on_done(from, buf); break;
        case 57: mp_dmg_on_report(from, buf); break;
        case 58: mp_dmg_on_hp(from, buf); break;
        case 59: mp_bul_on(from, buf); break;
        case 60: mp_yshot_on(from, buf); break;
        case 61: mp_bt_log_msg(from, type, buf, size); mp_bt_on_begin(from, buf); break;
        case 62: mp_omega_on_req(from, buf); break;
        case 63: mp_omega_on(from, buf); break;
        case 64: mp_team_on(from, buf); break;
        case 65: mp_shop_on_in(from, buf); break;
        case 66: mp_bts_on(from, buf); break;
        case 67: mp_mus_on(from, buf); break;
        case 68: mp_btk_on(from, buf); break;
        case 69: mp_bta_on(from, buf); break;
        case 70: mp_en_on_state(from, buf); break;
        case 71: mp_btk_on_state(from, buf); break;
    }
}

// ---------------------------------------------------------------- saves & permissions

/// Clients never write save files during a session: shared progress lives with the
/// host, and a guest's personal saves must stay untouched.
function mp_save_blocked_do()
{
    // After playing as a guest the game holds the HOST's world (in memory): saving it
    // would overwrite this player's own save with someone else's progress. Off until the
    // game is restarted - also after leaving or losing the session.
    if (global.mp_guest_tainted && !(mp_active() && mp_is_host()))
    {
        mp_toast_show("Saving is off after playing as a guest - restart the game to save your own progress");
        return true;
    }
    if (!mp_active() || mp_is_host()) return false;
    mp_toast_show("Saved on the host (your own saves are untouched)");
    return true;
}

/// Equipment is personal: every player changes the equipment of THEIR OWN character
/// only, from the one shared inventory (the original Dark World EQUIP menu, opened with
/// C as usual). Characters nobody plays are managed by the Kris player.
function mp_equip_slots()
{
    var out = [];
    if (!variable_global_exists("char")) return out;
    var me = mp_my_char();
    // characters nobody plays: the Kris player (or the host, if nobody is Kris) - when the
    // host's "Kris equips unplayed characters" option is on
    var kris = global.mp_lobby.kris_equip && ((mp_owner_of(1) == global.mp_local_id) || (mp_owner_of(1) == 0 && mp_is_host()));
    for (var s = 0; s < 3; s++)
    {
        var ch = global.char[s];
        if (ch == 0) continue;
        if (!mp_active() || ch == me || (kris && mp_owner_of(ch) == 0)) array_push(out, s);
    }
    return out;
}

function mp_can_equip_do()
{
    return !mp_active() || array_length(mp_equip_slots()) > 0;
}

function mp_equip_denied_do()
{
    mp_toast_show(mp_char_name(mp_my_char()) + " is not in the party yet - nothing to equip");
    var snd = asset_get_index("snd_cantselect");
    if (snd >= 0) audio_play_sound(snd, 50, 0);
}

/// Input gate (after the input sample): in the EQUIP menu's character row, left/right
/// only move between the characters this player may equip, and the cursor never
/// rests on somebody else's character.
function mp_equip_input()
{
    if (!mp_active() || !variable_global_exists("menuno")) exit;
    if (global.interact != 5 || global.menuno != 2 || global.submenu != 10) exit;
    var slots = mp_equip_slots();
    var n = array_length(slots);
    if (n == 0) exit;
    var cur = global.submenucoord[10];
    var at = -1;
    for (var i = 0; i < n; i++) if (slots[i] == cur) at = i;
    if (at < 0) { at = 0; global.submenucoord[10] = slots[0]; }
    var dir = 0;
    if (global.input_pressed[1]) dir = 1;
    if (global.input_pressed[3]) dir = -1;
    global.input_pressed[1] = 0; global.input_pressed[3] = 0;
    if (dir != 0 && n > 1)
    {
        at = (at + dir + n) mod n;
        global.submenucoord[10] = slots[at];
        snd_play_safe("snd_menumove");
    }
}

/// obj_darkcontroller Step (hook, instance scope), EQUIP armour list, Z pressed for character wwho:
/// may this player take off their OWN character's armour although the game says no? Only the
/// "nothing" entry (taking it off), only for the character this player plays, only in a session.
function mp_equip_own_off_do(wwho)
{
    if (!mp_active() || mp_my_char() != wwho || mp_spectating()) return false;
    if (!variable_global_exists("armor") || !variable_global_exists("submenu") || !variable_global_exists("submenucoord")) return false;
    var slot = global.submenucoord[global.submenu];
    if (slot < 0 || slot >= array_length(global.armor) || global.armor[slot] != 0) return false;
    wmsg = " ";                                   // no "Hey, hands off!": it is Susie doing it
    mp_log("equip: " + mp_char_name(wwho) + "'s player takes off their own armour");
    return true;
}

function mp_equip_own_off(wwho)
{
    try { return mp_equip_own_off_do(wwho); }
    catch (e) { mp_error("mp_equip_own_off", e); return false; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_save_blocked()
{
    try { return mp_save_blocked_do(); }
    catch (e) { mp_error("mp_save_blocked", e); return false; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_can_equip()
{
    try { return mp_can_equip_do(); }
    catch (e) { mp_error("mp_can_equip", e); return true; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_equip_denied()
{
    try { mp_equip_denied_do(); }
    catch (e) { mp_error("mp_equip_denied", e);  }
}


// ---------------------------------------------------------------- a character joins the party once

/// scr_getchar (common.hooks): is character `c` (a number, or chapter 3+'s names "susie", "su", ...) already in
/// the party? In a session the second add is skipped - it can only come from a scene copy that ran after the
/// shared world already had the character (playtest 2026-11-20 evening: party Kris, Susie, Susie in the Lancer
/// fight, in both games). Outside a session: false (the game's own behaviour).
function mp_getchar_dup(c)
{
    try
    {
        if (!mp_active() || !variable_global_exists("char")) return false;
        var ch = mp_char_index_of(c);
        if (ch <= 0) return false;
        for (var i = 0; i < 3; i++)
            if (global.char[i] == ch)
            {
                mp_log("party: " + mp_char_name(ch) + " is already in the party (slot " + string(i) + ") - not added twice");
                return true;
            }
    }
    catch (e) { mp_error("mp_getchar_dup", e); }
    return false;
}

/// A character as scr_getchar takes it: 1-4, or chapter 3+'s names. 0 = not a character.
function mp_char_index_of(c)
{
    if (is_string(c))
    {
        switch (string_lower(c))
        {
            case "kr": case "kris": return 1;
            case "su": case "susie": return 2;
            case "ra": case "ralsei": return 3;
            case "no": case "noelle": return 4;
        }
        return 0;
    }
    return is_real(c) || is_int32(c) || is_int64(c) ? floor(c) : 0;
}
