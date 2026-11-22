/// DeltaCoop — cooperative room transitions ("everyone at the door, then go").
///
/// Every ordinary exit in DELTARUNE is a child of obj_doorparent, and the ONLY thing
/// that fires one is obj_mainchara's step: it calls the door's User Event 9 while the
/// player's box overlaps it. That one call is replaced by mp_door_touch() (hook in
/// common.hooks). In a session with more than one player online:
///   1. walking into an exit PROPOSES it (no room change happens);
///   2. the others see the proposal and walk to the same exit ("near" = within a short
///      distance of the door's box);
///   3. as soon as everybody is at the exit (for a third of a second) the HOST, which owns
///      the proposal state, sends GO - no button press (playtest 2026-11-18) - and every
///      game runs that door's own User Event 9 - the game's own fade, music and entrance
///      logic - so the whole party changes room together. Nobody is ever moved to the door;
///      a player who walks into an exit that is still waiting stays at its threshold.
/// A door is named by id AND object + position: doors the game creates at run time have a
/// different id in every game (the classroom exit, playtest 2026-11-18). After a door GO
/// the host announces its new room, so anyone who could not go through follows.
/// Story-driven room changes (cutscenes, warps that are not doors) are not gated; they
/// keep the host-ordered follow in scr_mp_world so nobody ends up in another room.
///
/// Game messages: 16 EXIT-REPORT (player -> host), 17 EXIT-STATE (host -> all),
///                18 READY-SET (player -> host), 19 READY-STATE (host -> all).

function mp_exit_init()
{
    global.mp_ex = { phase: 0, door: noone, rm: -1, init: 0, nonce: 0, members: [] };
    global.mp_ex_touch = noone;
    global.mp_ex_near = false;
    global.mp_ex_ready = false;
    global.mp_ex_want = noone;          // door we walked into while nothing was proposed
    global.mp_ex_sent = "";
    global.mp_ex_go_door = noone;
    global.mp_ex_transit = false;
    global.mp_ex_seen_go = -1;
    global.mp_ex_h = undefined;         // host: { door, rm, init, near: ds_map, ready: ds_map, nonce, idle }
    global.mp_ex_hnonce = 0;
    global.mp_ex_hsent = "";
    mp_ready_init();
}

/// More than one player is playing right now: exits are cooperative.
function mp_exit_gated()
{
    if (!mp_active() || !global.mp_world_ready) return false;
    var n = 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].online) n++;
    return n > 1;
}

/// Called by obj_mainchara (hook) with the door it overlaps this frame (or noone).
function mp_door_touch_do(door)
{
    global.mp_ex_touch = door;
    if (door == noone) exit;
    // a player who only watches (character not in the story yet) never uses doors on
    // their own; they go along when the party goes
    if (mp_spectating() && mp_exit_gated()) { if (global.mp_ex_go_door == door) with (door) event_user(9); exit; }
    if (!mp_exit_gated() || global.mp_ex_go_door == door)
    {
        with (door) event_user(9);
        exit;
    }
    if (global.mp_ex.phase == 0 || global.mp_ex.door != door) global.mp_ex_want = door;
    // the exit is waiting for the others: do not walk on through it (door triggers sit at
    // the edge of the room - walking on leaves the map). Not while this game's F3 noclip is on: the hold put the
    // player back every frame, an invisible wall at every exit trigger (0.12, playtest 2026-11-22, 02:36). The
    // exit is still proposed; only the hold-back is skipped (a local debug aid - the party's GO still decides).
    if (!mp_noclip_on()) with (obj_mainchara) { x = xprevious; y = yprevious; }
}

/// A door as the other games can find it: { id, obj, x, y }.
function mp_door_desc(door)
{
    if (!instance_exists(door)) return { id: noone, obj: -1, x: 0, y: 0 };
    return { id: door, obj: door.object_index, x: door.x, y: door.y };
}

function mp_door_write(b, door)
{
    var d = mp_door_desc(door);
    buffer_write(b, buffer_s32, d.id);
    buffer_write(b, buffer_s32, d.obj);
    buffer_write(b, buffer_f32, d.x);
    buffer_write(b, buffer_f32, d.y);
}

/// Read a door and find OUR instance of it: the same id if it is the same door, otherwise the
/// same object at the same place.
function mp_door_read(b)
{
    var did = buffer_read(b, buffer_s32);
    var dobj = buffer_read(b, buffer_s32);
    var dx = buffer_read(b, buffer_f32);
    var dy = buffer_read(b, buffer_f32);
    if (did == noone) return noone;
    if (instance_exists(did) && did.object_index == dobj && abs(did.x - dx) < 2 && abs(did.y - dy) < 2) return did;
    if (dobj < 0 || !object_exists(dobj)) return noone;
    var found = noone;
    with (dobj) if (found == noone && object_index == dobj && abs(x - dx) < 2 && abs(y - dy) < 2) found = id;
    return found;
}

/// Is the local player close enough to the door to count as "at the exit"?
function mp_exit_is_near(door)
{
    if (!instance_exists(obj_mainchara) || !instance_exists(door)) return false;
    var p = obj_mainchara;
    var cx = (p.bbox_left + p.bbox_right) * 0.5;
    var cy = (p.bbox_top + p.bbox_bottom) * 0.5;
    var r = 36 * ((global.darkzone == 1) ? 2 : 1);
    var dx = max(door.bbox_left - cx, 0, cx - door.bbox_right);
    var dy = max(door.bbox_top - cy, 0, cy - door.bbox_bottom);
    return (dx * dx) + (dy * dy) <= r * r;
}

/// Confirm / withdraw with the game's own buttons. Runs right after the input sample;
/// a used button is consumed so it does not also talk to an object.
function mp_exit_input()
{
    // (no confirmation since playtest 2026-11-18: being at the exit is enough)
    exit;
    if (!mp_exit_gated()) exit;
    var e = global.mp_ex;
    if (e.phase == 0 || e.rm != room || !global.mp_ex_near) exit;
    if (!variable_global_exists("interact") || global.interact != 0) exit;
    if ((global.input_pressed[4] || global.input_pressed[7]) && e.phase == 2 && !global.mp_ex_ready)
    {
        global.mp_ex_ready = true;
        snd_play_safe("snd_select");
        global.input_pressed[4] = 0; global.input_pressed[7] = 0;
    }
    if ((global.input_pressed[5] || global.input_pressed[8]) && global.mp_ex_ready)
    {
        global.mp_ex_ready = false;
        global.input_pressed[5] = 0; global.input_pressed[8] = 0;
    }
}

function snd_play_safe(name)
{
    var s = asset_get_index(name);
    if (s >= 0 && asset_get_type(name) == asset_sound) audio_play_sound(s, 50, false);
}

/// End Step: work out where we are relative to the proposed exit and tell the host.
function mp_exit_step()
{
    if (!mp_exit_gated())
    {
        global.mp_ex_near = false; global.mp_ex_ready = false; global.mp_ex_want = noone;
        exit;
    }
    var e = global.mp_ex;
    if (e.phase > 0 && e.rm == room && instance_exists(e.door))
    {
        global.mp_ex_near = mp_exit_is_near(e.door) || global.mp_ex_touch == e.door;
        // only YOUR walking away takes your confirmation back; somebody else leaving
        // the door does not cancel the ones who already confirmed
        if (!global.mp_ex_near) global.mp_ex_ready = false;
    }
    else
    {
        global.mp_ex_near = false;
        global.mp_ex_ready = false;
    }
    // report: [want door] near ready
    var want = (global.mp_ex_want != noone && global.mp_ex_touch == global.mp_ex_want) ? global.mp_ex_want : noone;
    global.mp_ex_want = noone;
    var cur = (e.phase > 0) ? e.door : noone;
    var sig = string(want) + "|" + string(cur) + "|" + string(global.mp_ex_near) + "|" + string(global.mp_ex_ready) + "|" + string(room);
    if (sig == global.mp_ex_sent && want == noone) exit;
    global.mp_ex_sent = sig;
    if (mp_is_host()) mp_exit_host_report(global.mp_local_id, want, cur, room, global.mp_ex_near, global.mp_ex_ready);
    else
    {
        var b = mp_msg_begin(16);
        mp_door_write(b, want);
        mp_door_write(b, cur);
        buffer_write(b, buffer_u16, room);
        buffer_write(b, buffer_u8, global.mp_ex_near);
        buffer_write(b, buffer_u8, global.mp_ex_ready);
        mp_msg_send(1, 255);
    }
}

function mp_exit_on_report(from, buf)
{
    if (!mp_is_host()) exit;
    var want = mp_door_read(buf);
    var cur  = mp_door_read(buf);
    var rm   = buffer_read(buf, buffer_u16);
    var near = buffer_read(buf, buffer_u8);
    var rdy  = buffer_read(buf, buffer_u8);
    mp_exit_host_report(from, want, cur, rm, near, rdy);
}

// ---------------------------------------------------------------- host authority

function mp_exit_host_report(pid, want, cur, rm, near, rdy)
{
    var h = global.mp_ex_h;
    if (is_undefined(h) && want != noone && rm == room)
    {
        global.mp_ex_hnonce = (global.mp_ex_hnonce + 1) mod 250;
        h = { door: want, rm: rm, init: pid, near: ds_map_create(), ready: ds_map_create(), nonce: global.mp_ex_hnonce, idle: 0, all_t: 0 };
        global.mp_ex_h = h;
        mp_log("exit proposed by P" + string(pid) + ": door " + string(want) + " in room " + string(rm));
        ds_map_replace(h.near, pid, true);
    }
    if (is_undefined(h)) exit;
    if (rm != h.rm) { ds_map_replace(h.near, pid, false); ds_map_replace(h.ready, pid, false); exit; }
    if (want == h.door) ds_map_replace(h.near, pid, true);
    if (cur == h.door)
    {
        ds_map_replace(h.near, pid, near || want == h.door);
        ds_map_replace(h.ready, pid, near && rdy);
    }
}

/// Host, every frame: phase, cancel, GO; broadcast on change.
function mp_exit_host_step()
{
    if (!mp_is_host() || !mp_active()) exit;
    var h = global.mp_ex_h;
    var m = global.mp_lobby.members;
    var phase = 0;
    var go = false;
    if (!is_undefined(h))
    {
        if (!mp_exit_gated()) { mp_exit_host_clear(); exit; }
        var all_near = true, all_ready = true, any_near = false;
        for (var i = 0; i < array_length(m); i++)
        {
            if (!mp_present(m[i].pid) || mp_exit_watcher(m[i].pid)) continue;   // offline or frozen: not waited for
            var n = ds_map_find_value(h.near, m[i].pid);
            var r = ds_map_find_value(h.ready, m[i].pid);
            n = !is_undefined(n) && n;
            r = !is_undefined(r) && r;
            if (n) any_near = true; else all_near = false;
            if (!(n && r)) all_ready = false;
        }
        if (!any_near) h.idle += 1; else h.idle = 0;
        if (h.idle > 45) { mp_log("exit proposal dropped (nobody at the door)"); mp_exit_host_clear(); exit; }
        phase = all_near ? 2 : 1;
        // everyone has been at the exit for 10 frames: go (no confirmation press)
        if (all_near) h.all_t += 1; else h.all_t = 0;
        if (h.all_t >= 10) { phase = 3; go = true; }
    }
    var sig = string(phase);
    if (!is_undefined(h))
    {
        sig += "|" + string(h.door) + "|" + string(h.nonce);
        for (var i = 0; i < array_length(m); i++)
        {
            var n = ds_map_find_value(h.near, m[i].pid);
            var r = ds_map_find_value(h.ready, m[i].pid);
            sig += "|" + string(!is_undefined(n) && n) + string(!is_undefined(r) && r) + string(m[i].online);
        }
    }
    if (sig != global.mp_ex_hsent)
    {
        global.mp_ex_hsent = sig;
        var b = mp_msg_begin(17);
        mp_exit_write_state(b, phase, h);
        mp_msg_send(1, 0);
        // the host applies its own broadcast directly
        buffer_seek(b, buffer_seek_start, 4);
        mp_exit_read_state(b);
    }
    if (go)
    {
        mp_log("exit GO: everybody is at door " + string(h.door));
        mp_exit_host_clear_silent();
    }
}

function mp_exit_host_clear_silent()
{
    var h = global.mp_ex_h;
    if (is_undefined(h)) exit;
    ds_map_destroy(h.near);
    ds_map_destroy(h.ready);
    global.mp_ex_h = undefined;
}

function mp_exit_host_clear()
{
    mp_exit_host_clear_silent();
    global.mp_ex_hsent = "";
}

function mp_exit_write_state(b, phase, h)
{
    buffer_write(b, buffer_u8, phase);
    if (is_undefined(h))
    {
        mp_door_write(b, noone); buffer_write(b, buffer_u16, 0);
        buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 0);
        exit;
    }
    mp_door_write(b, h.door);
    buffer_write(b, buffer_u16, h.rm);
    buffer_write(b, buffer_u8, h.init);
    buffer_write(b, buffer_u8, h.nonce);
    var m = global.mp_lobby.members;
    buffer_write(b, buffer_u8, array_length(m));
    for (var i = 0; i < array_length(m); i++)
    {
        var n = ds_map_find_value(h.near, m[i].pid);
        var r = ds_map_find_value(h.ready, m[i].pid);
        buffer_write(b, buffer_u8, m[i].pid);
        buffer_write(b, buffer_u8, (!is_undefined(n) && n) ? 1 : 0);
        buffer_write(b, buffer_u8, (!is_undefined(r) && r) ? 1 : 0);
    }
}

function mp_exit_read_state(buf)
{
    var e = {};
    e.phase = buffer_read(buf, buffer_u8);
    e.door  = mp_door_read(buf);
    e.rm    = buffer_read(buf, buffer_u16);
    e.init  = buffer_read(buf, buffer_u8);
    e.nonce = buffer_read(buf, buffer_u8);
    var n = buffer_read(buf, buffer_u8);
    e.members = [];
    for (var i = 0; i < n; i++)
    {
        var pid = buffer_read(buf, buffer_u8);
        var near = buffer_read(buf, buffer_u8);
        var rdy = buffer_read(buf, buffer_u8);
        array_push(e.members, { pid: pid, near: near, ready: rdy });
    }
    var was = global.mp_ex;
    global.mp_ex = e;
    if (e.phase == 3 && !(was.phase == 3 && was.nonce == e.nonce)) mp_exit_go(e);
    if (e.phase == 0) global.mp_ex_ready = false;
}

function mp_exit_on_state(from, buf)
{
    if (from != 1) exit;
    mp_exit_read_state(buf);
}

/// Everyone confirmed: run this door's own transition on this machine.
function mp_exit_go(e)
{
    if (global.mp_ex_seen_go == e.nonce) exit;
    global.mp_ex_seen_go = e.nonce;
    global.mp_ex_ready = false;
    global.mp_ex_near = false;
    if (e.rm != room || !instance_exists(e.door))
    {
        mp_log("exit GO for room " + string(e.rm) + " but we are in " + string(room) + (instance_exists(e.door) ? "" : " (door not found here)") + " - following the host to its next room");
        exit;
    }
    mp_log("exit GO: through door " + string(e.door) + " with the party");
    global.mp_ex_go_door = e.door;
    global.mp_ex_transit = true;
    with (e.door) event_user(9);
    mp_api_fire("exit_go", e.door);
}

function mp_exit_room_start()
{
    global.mp_ex_go_door = noone;
    global.mp_ex_near = false;
    global.mp_ex_ready = false;
    global.mp_ex_touch = noone;
    global.mp_ex_sent = "";
}

// ---------------------------------------------------------------- drawing

function mp_exit_draw_gui(s)
{
    var e = global.mp_ex;
    if (e.phase == 0 || e.phase == 3 || !mp_exit_gated()) exit;
    var gw = display_get_gui_width();
    var gh = display_get_gui_height();
    var k = s * 0.5;
    var a = global.mp_prefs.hud_alpha;
    var n = array_length(e.members);
    var w = 230 * s;
    var lh = 12 * s;
    var h = (n + 2) * lh + (6 * s);
    var x0 = (gw - w) * 0.5;
    var y0 = gh - h - (96 * s);
    if (e.rm != room) y0 = 30 * s;
    draw_set_alpha(0.75 * a);
    draw_set_color(c_black);
    draw_rectangle(x0, y0, x0 + w, y0 + h, false);
    draw_set_alpha(a);
    draw_set_color(c_white);
    draw_rectangle(x0, y0, x0 + w, y0 + h, true);
    var title = "Everyone is here - going through";
    if (e.phase == 1) title = mp_char_name(mp_char_of(e.init)) + " wants to go through here";
    if (e.rm != room) title = "The party is leaving from another room";
    draw_set_halign(fa_center);
    mp_ui_text(x0 + (w * 0.5), y0 + (3 * s), title, k, c_yellow);
    draw_set_halign(fa_left);
    var yy = y0 + (3 * s) + lh * 1.3;
    for (var i = 0; i < n; i++)
    {
        var mm = e.members[i];
        var mem = mp_member(mm.pid);
        if (is_undefined(mem)) continue;
        var col = mp_char_color(mem.char);
        var txt = mm.near ? "at the exit" : "on the way";
        var tcol = mm.near ? c_lime : c_ltgray;
        if (!mem.online) { txt = "disconnected"; tcol = c_gray; }
        else if (mm.pid != global.mp_local_id && (mp_pst_get(mm.pid).flags & MP_ST_AFK()) && !mm.near) { txt = "on the way (AFK)"; tcol = c_orange; }
        var nm = mp_char_name(mem.char) + ((mm.pid == global.mp_local_id) ? " (you)" : "");
        mp_ui_text(x0 + (10 * s), yy, nm, k, col);
        draw_set_halign(fa_right);
        mp_ui_text(x0 + w - (10 * s), yy, txt, k, tcol);
        draw_set_halign(fa_left);
        yy += lh;
    }
    if (e.phase == 2 && !global.mp_ex_near && e.rm == room)
    {
        draw_set_halign(fa_center);
        mp_ui_text(x0 + (w * 0.5), yy, "Walk to the exit to go along", k, c_ltgray);
        draw_set_halign(fa_left);
    }
    draw_set_alpha(1);
}

// ================================================================ general READY check
//
// A host-run "is everybody ready?" gate for important moments (boss battles; mods can
// open their own with mp_ready_begin). Same rules as the exits: the host owns the
// state, everyone confirms with Z, X takes it back, players who are offline are not
// waited for, and nothing starts until every online player is ready.
// A check can be limited to some players (`who`: a function pid -> bool, evaluated by the host
// every frame): a battle's check waits only for the players whose character is in the fight
// (mp_bt_participant) - Susie's player does not block a battle Susie is not in.

function mp_ready_init()
{
    global.mp_rd = { active: 0, key: "", label: "", members: [], done: 0, nonce: 0 };
    global.mp_rd_mine = false;
    global.mp_rd_sent = "";
    global.mp_rd_h = undefined;          // host: { key, label, ready: ds_map, nonce }
    global.mp_rd_hsent = "";
    global.mp_rd_hnonce = 0;
    global.mp_rd_done_keys = ds_map_create();
}

/// Host: open a ready check (no-op when one with this key is running or done).
function mp_ready_begin(key, label, who = undefined)
{
    if (!mp_is_host()) exit;
    if (!is_undefined(global.mp_rd_h)) exit;
    if (ds_map_exists(global.mp_rd_done_keys, key)) exit;
    global.mp_rd_hnonce = (global.mp_rd_hnonce + 1) mod 250;
    global.mp_rd_h = { key: key, label: label, ready: ds_map_create(), nonce: global.mp_rd_hnonce, who: who };
    mp_log("ready check opened: " + key);
}

/// Everyone confirmed this key (true also outside a session: nothing to wait for).
function mp_ready_done(key)
{
    if (!mp_exit_gated()) return true;
    return ds_map_exists(global.mp_rd_done_keys, key);
}

/// Host: is player `pid` asked in the open check? (Everybody, unless the check names who.)
function mp_ready_asks(h, pid)
{
    if (is_undefined(h) || is_undefined(h.who)) return true;
    return h.who(pid);
}

/// Are WE asked in the check on screen (the host's list names us)?
function mp_ready_mine_asked()
{
    var r = global.mp_rd;
    for (var i = 0; i < array_length(r.members); i++) if (r.members[i].pid == global.mp_local_id) return true;
    return false;
}

function mp_ready_input()
{
    if (global.mp_rd.active == 0) exit;
    if (!mp_ready_mine_asked()) exit;                 // not in this fight: our keys stay ours
    if (global.input_pressed[4] || global.input_pressed[7])
    {
        if (!global.mp_rd_mine) { global.mp_rd_mine = true; snd_play_safe("snd_select"); }
        global.input_pressed[4] = 0; global.input_pressed[7] = 0;
    }
    if (global.input_pressed[5] || global.input_pressed[8])
    {
        global.mp_rd_mine = false;
        global.input_pressed[5] = 0; global.input_pressed[8] = 0;
    }
}

function mp_ready_step()
{
    if (global.mp_rd.active == 0) global.mp_rd_mine = false;
    var sig = global.mp_rd.key + "|" + string(global.mp_rd_mine);
    if (sig != global.mp_rd_sent)
    {
        global.mp_rd_sent = sig;
        if (mp_is_host()) mp_ready_host_set(global.mp_local_id, global.mp_rd.key, global.mp_rd_mine);
        else
        {
            var b = mp_msg_begin(18);
            buffer_write(b, buffer_string, global.mp_rd.key);
            buffer_write(b, buffer_u8, global.mp_rd_mine);
            mp_msg_send(1, 255);
        }
    }
    if (!mp_is_host()) exit;
    var h = global.mp_rd_h;
    var done = 0;
    var m = global.mp_lobby.members;
    var hs = "none";
    if (!is_undefined(h))
    {
        done = 1;
        hs = h.key + "|" + string(h.nonce);
        for (var i = 0; i < array_length(m); i++)
        {
            var asked = mp_ready_asks(h, m[i].pid);
            var r = ds_map_find_value(h.ready, m[i].pid);
            r = !is_undefined(r) && r;
            if (asked && mp_present(m[i].pid) && !r) done = 0;
            hs += "|" + string(asked) + string(r) + string(m[i].online);
        }
        if (!mp_exit_gated()) done = 1;
    }
    hs += "|" + string(done);
    if (hs != global.mp_rd_hsent)
    {
        global.mp_rd_hsent = hs;
        var b = mp_msg_begin(19);
        buffer_write(b, buffer_u8, is_undefined(h) ? 0 : 1);
        buffer_write(b, buffer_string, is_undefined(h) ? "" : h.key);
        buffer_write(b, buffer_string, is_undefined(h) ? "" : h.label);
        buffer_write(b, buffer_u8, done);
        var asked = [];                                // only the players this check waits for
        for (var i = 0; i < array_length(m); i++) if (mp_ready_asks(h, m[i].pid)) array_push(asked, m[i]);
        m = asked;
        buffer_write(b, buffer_u8, array_length(m));
        for (var i = 0; i < array_length(m); i++)
        {
            var r = is_undefined(h) ? undefined : ds_map_find_value(h.ready, m[i].pid);
            buffer_write(b, buffer_u8, m[i].pid);
            buffer_write(b, buffer_u8, (!is_undefined(r) && r) ? 1 : 0);
        }
        mp_msg_send(1, 0);
        buffer_seek(b, buffer_seek_start, 4);
        mp_ready_read_state(b);
    }
    if (done && !is_undefined(h))
    {
        ds_map_destroy(h.ready);
        global.mp_rd_h = undefined;
    }
}

function mp_ready_host_set(pid, key, val)
{
    var h = global.mp_rd_h;
    if (is_undefined(h) || h.key != key) exit;
    ds_map_replace(h.ready, pid, val);
}

function mp_ready_on_set(from, buf)
{
    if (!mp_is_host()) exit;
    var key = buffer_read(buf, buffer_string);
    var val = buffer_read(buf, buffer_u8);
    mp_ready_host_set(from, key, val);
}

function mp_ready_read_state(buf)
{
    var r = {};
    r.active = buffer_read(buf, buffer_u8);
    r.key = buffer_read(buf, buffer_string);
    r.label = buffer_read(buf, buffer_string);
    r.done = buffer_read(buf, buffer_u8);
    var n = buffer_read(buf, buffer_u8);
    r.members = [];
    for (var i = 0; i < n; i++)
    {
        var pid = buffer_read(buf, buffer_u8);
        var rd = buffer_read(buf, buffer_u8);
        array_push(r.members, { pid: pid, ready: rd });
    }
    if (r.done && r.key != "")
    {
        ds_map_replace(global.mp_rd_done_keys, r.key, true);
        mp_log("ready check passed: " + r.key);
        mp_api_fire("ready_done", r.key);
        r.active = 0;
    }
    global.mp_rd = r;
}

function mp_ready_on_state(from, buf)
{
    if (from != 1) exit;
    mp_ready_read_state(buf);
}

function mp_ready_draw_gui(s)
{
    var r = global.mp_rd;
    if (r.active == 0) exit;
    var gw = display_get_gui_width();
    var k = s * 0.5;
    var a = global.mp_prefs.hud_alpha;
    var n = array_length(r.members);
    var w = 230 * s;
    var lh = 12 * s;
    var h = (n + 2) * lh + (6 * s);
    var x0 = (gw - w) * 0.5;
    var y0 = 60 * s;
    draw_set_alpha(0.8 * a);
    draw_set_color(c_black);
    draw_rectangle(x0, y0, x0 + w, y0 + h, false);
    draw_set_alpha(a);
    draw_set_color(c_white);
    draw_rectangle(x0, y0, x0 + w, y0 + h, true);
    draw_set_halign(fa_center);
    mp_ui_text(x0 + (w * 0.5), y0 + (3 * s), r.label + (mp_ready_mine_asked() ? "  -  [Z] ready  [X] wait" : "  -  waiting for the fighters"), k, c_yellow);
    draw_set_halign(fa_left);
    var yy = y0 + (3 * s) + lh * 1.3;
    for (var i = 0; i < n; i++)
    {
        var mem = mp_member(r.members[i].pid);
        if (is_undefined(mem)) continue;
        var rd = r.members[i].ready;
        var txt = rd ? "READY" : "waiting";
        var tcol = rd ? c_lime : c_ltgray;
        if (!mem.online) { txt = "disconnected"; tcol = c_gray; }
        else if (!rd && r.members[i].pid != global.mp_local_id && (mp_pst_get(r.members[i].pid).flags & MP_ST_AFK())) { txt = "waiting (AFK)"; tcol = c_orange; }
        mp_ui_text(x0 + (10 * s), yy, mp_char_name(mem.char) + ((r.members[i].pid == global.mp_local_id) ? " (you)" : ""), k, mp_char_color(mem.char));
        draw_set_halign(fa_right);
        mp_ui_text(x0 + w - (10 * s), yy, txt, k, tcol);
        draw_set_halign(fa_left);
        yy += lh;
    }
    draw_set_alpha(1);
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_door_touch(door)
{
    try { mp_door_touch_do(door); }
    catch (e) { mp_error("mp_door_touch", e); if (door != noone && instance_exists(door)) with (door) event_user(9); }
}


/// Players whose character is not in the story yet only watch: exits do not wait for them.
function mp_exit_watcher(pid)
{
    if (pid == global.mp_local_id) return mp_spectating();
    return (mp_pst_get(pid).flags & MP_ST_SPECTATE()) != 0;
}
