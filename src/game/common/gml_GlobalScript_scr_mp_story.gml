/// DeltaCoop — story coordination: pre-game sequences, story presence, story events.
///
/// Playtest 2026-11-17 (two PCs over Steam) showed three things that were treated as one:
///   * OWNERSHIP  - who plays a character (lobby pick, scr_mp_chars);
///   * PRESENCE   - whether that character exists in the story right now: the game's own
///                  party array global.char[] (from the save / story progress);
///   * EVENTS     - DELTARUNE's scripted scenes, which start from the LOCAL obj_mainchara's
///                  position (e.g. obj_lancerchaseevent: obj_mainchara.x >= 1060;
///                  obj_dustpile_susie: view x / obj_mainchara.y), so every game decided on
///                  its own whether a scene happened.
/// This module keeps them apart and lets the host coordinate story progression while
/// every game still runs the original presentation itself.
///
/// Game messages: 37 PRE-IN (host -> all), 38 EV-START (player -> host),
///                39 EV-STATE (host -> all), 40 EV-END (player -> host).

function MP_ST_SPECTATE() { return 512; }
function MP_ST_EVENT()    { return 1024; }

function mp_story_init()
{
    // pre-game input (host -> guests)
    global.mp_pre_q = [];            // [{ seq, gap, mask, rm }]
    global.mp_pre_seq = 0;
    global.mp_pre_gap = 0;
    global.mp_pre_seen = ds_map_create();   // rooms already left (their queued input is stale)
    global.mp_pre_last_room = -1;
    // presence
    global.mp_spec = false;          // this player watches (their character is not in the story yet)
    global.mp_spec_was = false;
    global.mp_spec_room = -1;        // the room / player the watching camera followed last frame (a change snaps)
    global.mp_spec_pid = 0;
    global.mp_spec_logged = -1;
    // events
    global.mp_ev = { id: 0, phase: 0, owner: 0, rm: -1, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = false;      // a scripted event runs in OUR game
    global.mp_ev_quiet = 0;          // frames with control back (end detection)
    global.mp_ev_prev_interact = 0;
    global.mp_ev_sent_end = -1;      // event id we reported finished
    global.mp_ev_follow = -1;        // frames since the host's GO without a local start (-1 = none)
    global.mp_ev_watch = false;      // our game could not start the scene: watch it (mirrors)
    global.mp_ev_seen_go = 0;
    global.mp_ev_replaying = false;  // we are starting our copy of somebody else's event
    global.mp_ev_px = 0;             // where our player stood before this frame's scripts ran
    global.mp_ev_held = [];          // shared-state updates held while our copy of the scene plays
    global.mp_ev_cand = -1;          // frames a possible scene has held control (-1 = none)
    global.mp_ev_cand_x = 0;
    global.mp_ev_cand_y = 0;
    global.mp_ev_cand_f = 0;
    global.mp_ev_cand_by = noone;
    global.mp_ev_py = 0;
    global.mp_ev_h = undefined;      // host: { id, owner, rm, x, y, facing, ended: ds_map, parts: [], t }
    global.mp_ev_hnext = 0;
    global.mp_ev_hsent = "";
    global.mp_ev_hlast = undefined;  // host: { id, rm, t, watchers } of the last closed event
    global.mp_ev_over_t = -1;        // when the party's last event was declared over (a stranded copy may then be left)
}

// ================================================================ pre-game sequences

/// Before there is a player object (Legend, vessel creation, chapter intros) nothing
/// belongs to a character: the HOST plays these, and every game follows the host's
/// presses so all of them show the same progression.
function mp_pre_active()
{
    return mp_active() && !instance_exists(obj_mainchara) && !mp_in_battle();
}

function mp_pre_input()
{
    if (!mp_pre_active()) exit;
    if (room != global.mp_pre_last_room)
    {
        if (global.mp_pre_last_room >= 0) ds_map_replace(global.mp_pre_seen, global.mp_pre_last_room, true);
        global.mp_pre_last_room = room;
    }
    global.mp_pre_gap += 1;
    if (mp_is_host())
    {
        var mask = 0;
        for (var i = 0; i < 10; i++) if (global.input_pressed[i]) mask |= (1 << i);
        if (mask == 0) exit;
        global.mp_pre_seq += 1;
        var b = mp_msg_begin(37);
        buffer_write(b, buffer_u16, global.mp_pre_seq);
        buffer_write(b, buffer_u8, min(global.mp_pre_gap, 255));
        buffer_write(b, buffer_u16, mask);
        buffer_write(b, buffer_u16, room);
        mp_msg_send(1, 0);
        global.mp_pre_gap = 0;
        exit;
    }
    // guest: only the host's presses, in order, at the host's pace
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    var q = global.mp_pre_q;
    while (array_length(q) > 0 && q[0].rm != room)
    {
        if (!ds_map_exists(global.mp_pre_seen, q[0].rm)) exit;      // the host is ahead: wait until we get there
        array_delete(q, 0, 1);                                        // a room we already left
    }
    if (array_length(q) == 0) exit;
    var e = q[0];
    if (global.mp_pre_gap < ((e.gap < 4) ? e.gap : 3)) exit;
    for (var i = 0; i < 10; i++) if (e.mask & (1 << i)) { global.input_pressed[i] = 1; global.input_held[i] = 1; }
    array_delete(q, 0, 1);
    global.mp_pre_gap = 0;
}

function mp_pre_on_input(from, buf)
{
    if (from != 1) exit;
    var e = {};
    e.seq = buffer_read(buf, buffer_u16);
    e.gap = buffer_read(buf, buffer_u8);
    e.mask = buffer_read(buf, buffer_u16);
    e.rm = buffer_read(buf, buffer_u16);
    if (!room_exists(e.rm)) exit;
    if (array_length(global.mp_pre_q) > 600) array_delete(global.mp_pre_q, 0, 1);     // never unbounded
    array_push(global.mp_pre_q, e);
}

// ================================================================ story presence

/// Is this character in the story right now? Kris always is; anyone else only while the
/// game's own party (global.char[], i.e. the save / story progress) contains them.
function mp_char_present(ch)
{
    if (ch == 1) return true;
    if (!variable_global_exists("char") || !is_array(global.char)) return false;
    for (var i = 0; i < array_length(global.char); i++) if (global.char[i] == ch) return true;
    return false;
}

/// This player only watches: their character is not (yet) part of the story.
function mp_spectating()
{
    return global.mp_spec;
}

function mp_spec_step()
{
    var ch = mp_my_char();
    var spec = mp_active() && instance_exists(obj_mainchara) && !mp_char_present(ch);
    global.mp_spec = spec;
    if (spec != global.mp_spec_was)
    {
        global.mp_spec_was = spec;
        if (spec)
        {
            mp_log("presence: " + mp_char_name(ch) + " is not in the party in this part of the story - watching");
            mp_toast_show(mp_char_name(ch) + " is not here yet - you are watching");
        }
        else
        {
            mp_log("presence: " + mp_char_name(ch) + " joined the party - playing");
            mp_toast_show(mp_char_name(ch) + " joined the party!");
            // take over from the game's follower of that character, where the story put it -
            // but never while a scene runs (the scene may branch on where the player is)
            if (!mp_ev_busy()) with (obj_caterpillarchara)
            {
                if (!variable_instance_exists(id, "mp_char")) continue;
                if (mp_char == ch && instance_exists(obj_mainchara)) { obj_mainchara.x = x; obj_mainchara.y = y; }
            }
        }
    }
}

/// Watching: the camera stays with the party (the Kris player); the player object is not
/// shown anywhere and never touches doors, objects or enemies on its own.
/// The camera follows our (invisible) player object, so that object follows Kris smoothly (brief task 6:
/// before 0.10 it was set to Kris's raw position reports, 20 a second - the picture stuttered and lagged):
///   * Kris's puppet in this room is already interpolated (the sidecar's feed + the puppet's own ease):
///     follow it exactly;
///   * no puppet (Kris not drawn here): ease towards the last reported position (35% a frame);
///   * a jump of more than 120 px, another room or another player to follow: snap (a teleport / door is not
///     smoothed into a slide across the room).
function mp_spec_follow()
{
    // a watching player is not in the scene: overworld bullets never hit them (the player
    // object only checks bullets while global.inv < 0)
    if (global.mp_spec && !mp_in_battle()) global.inv = max(global.inv, 2);
    if (!global.mp_spec || mp_ev_busy() || !instance_exists(obj_mainchara)) exit;
    var k = mp_owner_of(1);
    if (k == 0 || k == global.mp_local_id) exit;
    var t = mp_spec_target(k);
    if (is_undefined(t)) exit;
    var p = mp_spec_step_to(obj_mainchara.x, obj_mainchara.y, t, global.mp_spec_room != room || global.mp_spec_pid != k);
    obj_mainchara.x = p[0];
    obj_mainchara.y = p[1];
    global.mp_spec_room = room;
    global.mp_spec_pid = k;
}

/// Where the watched player is: [x, y, exact] - exact = their puppet here (already smooth); undefined if they
/// are not in this room or have not reported for 2 s.
function mp_spec_target(k)
{
    var inst = ds_map_find_value(global.mp_remotes, k);
    if (!is_undefined(inst) && instance_exists(inst) && !inst.first) return [inst.x, inst.y, true];
    var s = mp_pst_get(k);
    if (s.rm != room || current_time - s.t > 2000) return undefined;
    return [s.x, s.y, false];
}

/// One frame of the camera's anchor from (cx, cy) towards target t = [x, y, exact].
function mp_spec_step_to(cx, cy, t, changed)
{
    if (changed || t[2] || point_distance(cx, cy, t[0], t[1]) > 120) return [t[0], t[1]];
    var nx = cx + ((t[0] - cx) * 0.35), ny = cy + ((t[1] - cy) * 0.35);
    if (point_distance(nx, ny, t[0], t[1]) < 0.5) return [t[0], t[1]];
    return [nx, ny];
}

function mp_spec_input()
{
    if (!global.mp_spec || mp_ev_busy() || mp_in_battle() || mp_in_menu()) exit;
    // text and choices are the dialogue gate's (a watcher must still be able to vote:
    // playtest 2026-11-18, a watching guest could not move the vote cursor - softlock)
    if (mp_dlg_any_text()) exit;
    for (var i = 0; i < 5; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    global.input_pressed[7] = 0; global.input_held[7] = 0;
}

// ================================================================ story events

/// A synchronized story event is playing (here or for the party, in our room).
function mp_ev_busy()
{
    if (!mp_active()) return false;
    if (global.mp_ev_local) return true;
    return global.mp_ev.phase == 1 && global.mp_ev.rm == room;
}

function mp_ev_step()
{
    if (!mp_active()) exit;
    var it = variable_global_exists("interact") ? global.interact : 0;
    var prev = global.mp_ev_prev_interact;
    global.mp_ev_prev_interact = it;
    var e = global.mp_ev;
    // 1) a scripted event took control in our game. A short loss of control is not a
    //    scene (an overworld bullet hit stuns the player for 7 frames with interact = 1),
    //    so a candidate is confirmed after 15 frames, or as soon as a text box opens.
    //    From free (0) - or straight from a door (3): a scene whose Create takes control as the room starts
    //    (a door leaves interact = 3; the new room's player resets it to 0 unless the scene took it first).
    //    Those room-entry scenes were never shared (playtest 2026-11-20 evening: the castle-front Lancer scene
    //    ran in each game on its own - tools/scan_scene_triggers.py lists them, docs/SCENE_TRIGGERS.md).
    if (!global.mp_ev_local && global.mp_ev_cand < 0 && (prev == 0 || prev == 3) && it == 1 && instance_exists(obj_mainchara)
        && !global.mp_dlg_froze && !mp_dlg_mirror_active() && !mp_pre_active())
    {
        global.mp_ev_cand = 0;
        global.mp_ev_cand_x = obj_mainchara.x;
        global.mp_ev_cand_y = obj_mainchara.y;
        global.mp_ev_cand_f = global.facing;
        global.mp_ev_cand_by = noone;
        if (global.mp_frames - global.mp_interact_frame <= 5 && instance_exists(global.mp_interact_inst)
            && global.mp_interact_inst.object_index != obj_mainchara) global.mp_ev_cand_by = global.mp_interact_inst;
        if (global.mp_ev_replaying) global.mp_ev_cand_by = noone;
        // personal interactions are never a party scene: a save point (each game would open
        // its own save menu - playtest 2026-11-18) or a replayed world interaction
        if (instance_exists(global.mp_ev_cand_by) && mp_interact_personal(global.mp_ev_cand_by)) global.mp_ev_cand = -1;
        if (global.mp_frames < global.mp_replay_quiet) global.mp_ev_cand = -1;
        // a touched enemy's battle intro is not a party scene: the battle system starts that fight in every game
        // (playtest 2026-11-20 evening, 20:04:59: the host's touch became "story event 37"; the guest was put on
        // the host's spot - where the enemy was - and later fought the same encounter a second time)
        if (mp_bt_starting()) global.mp_ev_cand = -1;
    }
    if (global.mp_ev_cand >= 0 && !global.mp_ev_local)
    {
        if (it != 1 && !instance_exists(obj_dialoguer)) global.mp_ev_cand = -1;     // only a stun
        else
        {
            global.mp_ev_cand += 1;
            if (global.mp_ev_cand >= 15 || instance_exists(obj_dialoguer) || instance_exists(obj_writer))
            {
                global.mp_ev_cand = -1;
                mp_ev_confirm_start();
            }
        }
    }
    // 2) the party's event has not started in our game yet: give the scene the same start
    if (global.mp_ev_follow >= 0 && !global.mp_ev_local)
    {
        global.mp_ev_follow += 1;
        if (global.mp_ev_follow > 75 && !global.mp_ev_watch)
        {
            global.mp_ev_watch = true;
            mp_log("story event " + string(e.id) + " did not start in our game - watching it (its text is mirrored)");
            mp_ev_report_end(e.id);
        }
    }
    // 3) our copy of the scene gave control back
    if (global.mp_ev_local)
    {
        if (it == 0 && !instance_exists(obj_dialoguer) && !instance_exists(obj_writer)) global.mp_ev_quiet += 1;
        else global.mp_ev_quiet = 0;
        if (global.mp_ev_quiet >= 10)
        {
            global.mp_ev_local = false;
            mp_log("story event finished here");
            if (e.phase == 1) mp_ev_report_end(e.id);
            else if (mp_is_host()) mp_ev_host_end(global.mp_local_id, e.id);
        }
    }
    if (e.phase != 1 || e.rm != room) { global.mp_ev_follow = -1; global.mp_ev_watch = false; }
    mp_ev_host_step();
}

function mp_ev_report_end(id_)
{
    if (global.mp_ev_sent_end == id_) exit;
    global.mp_ev_sent_end = id_;
    if (mp_is_host())
    {
        if (global.mp_ev_watch && !is_undefined(global.mp_ev_h) && global.mp_ev_h.id == id_) array_push(global.mp_ev_h.watchers, global.mp_local_id);
        mp_ev_host_end(global.mp_local_id, id_);
    }
    else
    {
        var b = mp_msg_begin(40);
        buffer_write(b, buffer_u16, id_);
        buffer_write(b, buffer_u8, global.mp_ev_watch);
        mp_msg_send(1, 255);
    }
}

/// While the party's event is not over everywhere, a player who is done waits: nobody
/// walks into the next scene while another game still shows the previous one.
function mp_ev_input()
{
    var e = global.mp_ev;
    if (e.phase != 1 || e.rm != room || global.mp_ev_local) exit;
    // A battle the scene started is played, not watched: the battle's own input rules decide (playtest
    // 2026-11-20 evening: Kris's player watched the host's scene and fought its battle under "Watching the scene...").
    if (mp_in_battle()) exit;
    // While text or a choice is up, the text rules decide (a watching Kris turns the
    // mirrored pages and picks; everybody votes with the arrows). Otherwise: no walking
    // away and no checking things until every game has finished the scene.
    if (mp_dlg_any_text()) exit;
    for (var i = 0; i < 5; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    global.input_pressed[7] = 0; global.input_held[7] = 0;
}

// ---------------------------------------------------------------- host

function mp_ev_host_start(from, rm, px, py, facing, inst, obj)
{
    var h = global.mp_ev_h;
    if (!is_undefined(h))
    {
        if (h.rm == rm) { mp_log("story event: P" + string(from) + " reached the same scene"); exit; }
        mp_ev_host_close("superseded");
    }
    // A player whose game could not start the last scene (it watched) may still run it a
    // little later on its own: that is a late copy of the same scene, not a new one.
    var last = global.mp_ev_hlast;
    if (!is_undefined(last) && last.rm == rm && current_time - last.t < 30000)
        for (var i = 0; i < array_length(last.watchers); i++)
            if (last.watchers[i] == from)
            {
                mp_log("story event: P" + string(from) + " is running a late copy of event " + string(last.id) + " - not a new party event");
                exit;
            }
    global.mp_ev_hnext = (global.mp_ev_hnext mod 60000) + 1;
    var parts = [];
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
    {
        if (!mp_present(m[i].pid)) continue;
        var srm = (m[i].pid == global.mp_local_id) ? room : mp_pst_get(m[i].pid).rm;
        if (srm == rm || m[i].pid == from) array_push(parts, m[i].pid);
    }
    global.mp_ev_h = { id: global.mp_ev_hnext, owner: from, rm: rm, x: px, y: py, facing: facing, inst: inst, obj: obj, ended: ds_map_create(), parts: parts, t: current_time, owner_done_t: -1, watchers: [] };
    mp_log("host: story event " + string(global.mp_ev_hnext) + " by P" + string(from) + " in " + room_get_name(rm) + " (" + string(array_length(parts)) + " players)");
}

function mp_ev_host_end(from, id_)
{
    var h = global.mp_ev_h;
    if (is_undefined(h) || h.id != id_) exit;
    ds_map_replace(h.ended, from, true);
    if (from == h.owner && h.owner_done_t < 0) h.owner_done_t = current_time;
}

function mp_ev_host_close(why)
{
    var h = global.mp_ev_h;
    if (is_undefined(h)) exit;
    mp_log("host: story event " + string(h.id) + " done (" + why + ")");
    global.mp_ev_h = undefined;
    global.mp_ev_hlast = { id: h.id, rm: h.rm, t: current_time, watchers: h.watchers };
    // broadcast "done"
    var b = mp_msg_begin(39);
    buffer_write(b, buffer_u16, h.id);
    buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_u8, h.owner);
    buffer_write(b, buffer_u16, h.rm);
    buffer_write(b, buffer_f32, h.x);
    buffer_write(b, buffer_f32, h.y);
    buffer_write(b, buffer_u8, h.facing);
    buffer_write(b, buffer_s32, h.inst);
    buffer_write(b, buffer_s16, h.obj);
    mp_msg_send(1, 0);
    buffer_seek(b, buffer_seek_start, 4);
    mp_ev_read_state(b);
    ds_map_destroy(h.ended);
    global.mp_ev_hsent = "";
}

function mp_ev_host_step()
{
    if (!mp_is_host()) exit;
    var h = global.mp_ev_h;
    if (is_undefined(h)) exit;
    var sig = string(h.id);
    if (sig != global.mp_ev_hsent)
    {
        global.mp_ev_hsent = sig;
        var b = mp_msg_begin(39);
        buffer_write(b, buffer_u16, h.id);
        buffer_write(b, buffer_u8, 1);
        buffer_write(b, buffer_u8, h.owner);
        buffer_write(b, buffer_u16, h.rm);
        buffer_write(b, buffer_f32, h.x);
        buffer_write(b, buffer_f32, h.y);
        buffer_write(b, buffer_u8, h.facing);
        buffer_write(b, buffer_s32, h.inst);
        buffer_write(b, buffer_s16, h.obj);
        mp_msg_send(1, 0);
        buffer_seek(b, buffer_seek_start, 4);
        mp_ev_read_state(b);
    }
    // done when every participant still online finished (or never could start it)
    var everyone = true;
    for (var i = 0; i < array_length(h.parts); i++)
    {
        var pid = h.parts[i];
        var mem = mp_member(pid);
        if (is_undefined(mem) || !mp_present(pid)) continue;          // offline or frozen: not waited for
        if (!ds_map_exists(h.ended, pid)) everyone = false;
    }
    if (everyone) { mp_ev_host_close("everyone finished"); exit; }
    // the owner left the scene's room (its scene moved on, or it warped): the party's scene there is over -
    // copies that still run in other games no longer hold them (mp_ev_copy_stranded)
    var orm = (h.owner == global.mp_local_id) ? room : mp_pst_get(h.owner).rm;
    if (orm != h.rm && mp_present(h.owner))
    {
        if (!variable_struct_exists(h, "left_t") || h.left_t < 0) h.left_t = current_time;
        else if (current_time - h.left_t > 2000) { mp_ev_host_close("the owner left the room"); exit; }
    }
    else h.left_t = -1;
    // safety: never stuck - 20 s after the scene ended in the owner's game, or 5 min total
    if (h.owner_done_t >= 0 && current_time - h.owner_done_t > 20000) { mp_ev_host_close("timeout after the owner finished"); exit; }
    if (current_time - h.t > 300000) mp_ev_host_close("timeout");
}

function mp_ev_on_start(from, buf)
{
    var rm = buffer_read(buf, buffer_u16);
    var px = buffer_read(buf, buffer_f32);
    var py = buffer_read(buf, buffer_f32);
    var f = buffer_read(buf, buffer_u8);
    var inst = buffer_read(buf, buffer_s32);
    var obj = buffer_read(buf, buffer_s16);
    if (!mp_is_host() || !room_exists(rm)) exit;
    mp_ev_host_start(from, rm, px, py, f, inst, obj);
}

function mp_ev_on_end(from, buf)
{
    var id_ = buffer_read(buf, buffer_u16);
    var watched = buffer_read(buf, buffer_u8);
    if (!mp_is_host()) exit;
    if (watched && !is_undefined(global.mp_ev_h) && global.mp_ev_h.id == id_) array_push(global.mp_ev_h.watchers, from);
    mp_ev_host_end(from, id_);
}

// ---------------------------------------------------------------- everyone

function mp_ev_on_state(from, buf)
{
    if (from != 1) exit;
    mp_ev_read_state(buf);
}

function mp_ev_read_state(buf)
{
    var e = {};
    e.id = buffer_read(buf, buffer_u16);
    e.phase = buffer_read(buf, buffer_u8);
    e.owner = buffer_read(buf, buffer_u8);
    e.rm = buffer_read(buf, buffer_u16);
    e.x = buffer_read(buf, buffer_f32);
    e.y = buffer_read(buf, buffer_f32);
    e.facing = buffer_read(buf, buffer_u8);
    e.inst = buffer_read(buf, buffer_s32);
    e.obj = buffer_read(buf, buffer_s16);
    if (e.phase == 2)
    {
        if (global.mp_ev.id == e.id) { e.phase = 0; global.mp_ev = e; }
        global.mp_ev_follow = -1;
        global.mp_ev_watch = false;
        mp_log("story event " + string(e.id) + " is over for the party");
        global.mp_ev_over_t = current_time;
        mp_api_fire("story_event_done", e.id);
        exit;
    }
    if (e.id == global.mp_ev_seen_go) { global.mp_ev = e; exit; }
    global.mp_ev_seen_go = e.id;
    global.mp_ev = e;
    mp_api_fire("story_event", e.id);
    if (e.owner == global.mp_local_id || e.rm != room || global.mp_ev_local || !instance_exists(obj_mainchara)) exit;
    // Not running in our game yet: start our copy the way the owner's started - the
    // party's protagonist at the spot where the scene took control. The game's own trigger
    // then starts the scene here, with its own actors, movement and timing.
    obj_mainchara.x = e.x;
    obj_mainchara.y = e.y;
    global.facing = e.facing;
    global.mp_ev_follow = 0;
    global.mp_ev_watch = false;
    mp_log("story event " + string(e.id) + " by P" + string(e.owner) + ": starting our copy at " + string(round(e.x)) + "," + string(round(e.y))
           + ((e.inst != noone) ? " by checking " + ((e.obj >= 0) ? object_get_name(e.obj) : "?") : ""));
    // the owner started it by checking an object: check the same object (same room-placed
    // instance), exactly as the player object does
    if (e.inst != noone && instance_exists(e.inst) && e.inst.object_index == e.obj && global.interact == 0
        && e.obj != obj_mainchara && e.obj != obj_mp_net && e.obj != obj_mp_remote)
    {
        global.mp_ev_replaying = true;
        with (e.inst) scr_interact();
        global.mp_ev_replaying = false;
    }
}

/// Host: a player who reconnects or a lobby change - forget players that left.
function mp_ev_on_player_left(pid)
{
    // nothing to do: the host's completion check skips players who are offline
}


// ---------------------------------------------------------------- shared state during a scene
//
// Every game replays the party's scene from the same starting state. If the owner's
// results (e.g. scr_getchar(2): char[1] = 2) reached another game while that game's copy
// was still before the same step, its copy would act on a changed state (the playtest:
// Susie added twice, party 1,2,2). So while our copy runs, the host's updates are held and
// applied when it ends, and only the owner reports what the scene changed.

function mp_ev_copy_running()
{
    return mp_active() && global.mp_ev_local && global.mp_ev.phase == 1 && global.mp_ev.rm == room && global.mp_ev.owner != global.mp_local_id;
}

/// Game message 1 (SET) arrives: hold it while our copy of someone else's scene plays.
function mp_ev_hold_set(from, buf, size, type)
{
    if (!mp_ev_copy_running()) return false;
    var at = buffer_tell(buf);
    if (size - at <= 0) return true;
    array_push(global.mp_ev_held, { from: from, type: type, data: buffer_base64_encode(buf, at, size - at) });
    return true;
}

/// Diagnostics (playtest 2026-11-20, story event 10): which shared values were held while our copy of a
/// scene ran - "flag[212]=1, plot=50, ...". A copy that takes another branch than the owner's usually
/// read one of these before it arrived (roadmap: scene-copy branches). At most 12 values are named.
function mp_ev_held_names(h)
{
    var out = "";
    var n = 0;
    try
    {
        for (var i = 0; i < array_length(h) && n < 12; i++)
        {
            if (h[i].type == 2) { out += ((out == "") ? "" : ", ") + "snapshot"; n++; continue; }
            var tb = buffer_base64_decode(h[i].data);
            buffer_seek(tb, buffer_seek_start, 0);
            var flags = buffer_read(tb, buffer_u8);
            var cnt = buffer_read(tb, buffer_u8);
            if (flags & 1) { out += ((out == "") ? "" : ", ") + "item change"; n++; buffer_delete(tb); continue; }
            for (var k = 0; k < cnt && n < 12; k++)
            {
                var tid = buffer_read(tb, buffer_u8);
                var ii = buffer_read(tb, buffer_u16);
                var jj = buffer_read(tb, buffer_u8);
                var val = mp_r_val(tb);
                if (tid >= array_length(global.mp_track)) continue;
                var e = global.mp_track[tid];
                var nm = e.name + ((e.kind == 0) ? "" : ("[" + string(ii) + "]")) + ((e.kind == 2) ? ("[" + string(jj) + "]") : "");
                out += ((out == "") ? "" : ", ") + nm + "=" + string(val);
                n++;
            }
            buffer_delete(tb);
        }
    }
    catch (ex) { mp_error("mp_ev_held_names", ex); }
    return out;
}

function mp_ev_release_held()
{
    if (mp_ev_copy_running() || array_length(global.mp_ev_held) == 0) exit;
    var h = global.mp_ev_held;
    global.mp_ev_held = [];
    mp_log("scene over here: applying " + string(array_length(h)) + " held state updates from the host (" + mp_ev_held_names(h) + ")");
    for (var i = 0; i < array_length(h); i++)
    {
        var tb = buffer_base64_decode(h[i].data);
        buffer_seek(tb, buffer_seek_start, 0);
        if (h[i].type == 2) mp_world_on_snapshot(h[i].from, tb); else mp_world_on_set(h[i].from, tb);
        buffer_delete(tb);
    }
}


/// A scene took control in our game (confirmed): our copy of the party's scene, or a new one.
function mp_ev_confirm_start()
{
    var e = global.mp_ev;
    var by = global.mp_ev_cand_by;
    global.mp_ev_local = true;
    global.mp_ev_quiet = 0;
    global.mp_ev_follow = -1;
    global.mp_ev_watch = false;
    if (e.phase == 1 && e.rm == room)
    {
        mp_log("story event " + string(e.id) + " started here too (our copy of the scene)");
        exit;
    }
    mp_log("story event starts here in " + room_get_name(room) + " at " + string(round(global.mp_ev_cand_x)) + "," + string(round(global.mp_ev_cand_y))
           + ((by != noone && instance_exists(by)) ? " (checked " + object_get_name(by.object_index) + ")" : ""));
    var bobj = (by != noone && instance_exists(by)) ? by.object_index : -1;
    if (bobj < 0) by = noone;
    if (mp_is_host()) mp_ev_host_start(global.mp_local_id, room, global.mp_ev_cand_x, global.mp_ev_cand_y, global.mp_ev_cand_f, by, bobj);
    else
    {
        var b = mp_msg_begin(38);
        buffer_write(b, buffer_u16, room);
        buffer_write(b, buffer_f32, global.mp_ev_cand_x);
        buffer_write(b, buffer_f32, global.mp_ev_cand_y);
        buffer_write(b, buffer_u8, clamp(global.mp_ev_cand_f, 0, 3));
        buffer_write(b, buffer_s32, by);
        buffer_write(b, buffer_s16, bobj);
        mp_msg_send(1, 255);
    }
}


/// Our copy of a scene is STRANDED: it still runs here (it waits for something - a page the Kris player never
/// turns in it), but the party's scene is over (5 s ago or more) and the party is not in a scene in this room.
/// Found by the 0.11 full suite (deep@ch5, regression of milestone 39): since room-entry scenes are party scenes,
/// a guest's copy that the host's game left behind (the host walked / warped on) held the guest in the old room
/// forever - the room follow waited for the copy. Such a copy no longer holds anybody: the room follow may leave
/// it (mp_follow_blocked), and leaving ends it (mp_ev_leave_stranded).
function mp_ev_copy_stranded()
{
    if (!mp_active() || !global.mp_ev_local) return false;
    if (global.mp_ev.phase == 1 && global.mp_ev.rm == room) return false;      // the party's scene still runs here
    return global.mp_ev_over_t >= 0 && current_time - global.mp_ev_over_t > 5000;
}

/// The room follow leaves a stranded copy: it is over for us too (its objects go with the room).
function mp_ev_leave_stranded()
{
    if (!global.mp_ev_local) exit;
    global.mp_ev_local = false;
    global.mp_ev_quiet = 0;
    mp_log("story: left our copy of a scene the party has finished - the party is in another room");
}


// ---------------------------------------------------------------- 0.11.1: Susie's reunion (chapter 1)

/// Chapter 1: Susie must be in the party from her reunion in room_field_getsusie (plot 37) until the scare
/// scene after it ends (plot 45). The getsusie scene skips itself at plot >= 37 and opens the way on at 38 (the
/// glow puzzle of room_field_puzzle2), and the scare scene reads Susie's follower. A party without Susie in
/// that stretch (playtest 2026-11-21: the puzzle was solved without her, see mp_feet_counts) crashed both
/// games at 07:02. True: in a session, chapter 1, plot 37-44, Susie not in the party.
function mp_susie_missing()
{
    if (!mp_active() || mp_chapter_now() != 1) return false;
    if (!variable_global_exists("plot") || global.plot < 37 || global.plot >= 45) return false;
    return !mp_char_present(2);
}

/// The chapter this game runs NOW: the game's own global.chapter (global.mp_chapter is read at DeltaCoop's
/// init, before the chapter's game code sets global.chapter - it said 1 in a chapter 3 game, 0.11.1 tests).
function mp_chapter_now()
{
    if (variable_global_exists("chapter") && is_real(global.chapter)) return global.chapter;
    return global.mp_chapter;
}

/// HOST: such a party is put back to plot 36 - before her reunion: room_field_getsusie plays it again (the
/// game's own scene adds Susie, scr_getchar), and the glow puzzle must be solved again, with her. Susie is
/// never added without the scene. Runs every frame (also right after a load, and before every save the host
/// makes) and at the Create of the objects that read the plot (common.hooks), so no room is entered with it.
/// Not during a scene or a battle. Single player: never (mp_susie_missing is false without a session).
function mp_susie_repair(why)
{
    try
    {
        if (!mp_is_host() || !mp_susie_missing()) exit;
        if (mp_ev_busy() || mp_in_battle()) exit;
        var was = global.plot;
        global.plot = 36;
        mp_log("story: Susie is not in the party at plot " + string(was) + " (" + why + ") - back to plot 36, her reunion in room_field_getsusie plays again");
        mp_toast_show("Susie is not in the party - her reunion is ahead (the field where she waits)");
    }
    catch (e) { mp_error("mp_susie_repair", e); }
}

/// obj_scarelancerevent Create (common.hooks): the scene needs Susie. Without her it waits (is not created
/// now; plot < 45 keeps it for later) instead of crashing. True: do not create it.
function mp_susie_scene_wait()
{
    try
    {
        if (!mp_susie_missing()) return false;
        mp_log("story: the scare scene waits - Susie is not in the party");
        return true;
    }
    catch (e) { mp_error("mp_susie_scene_wait", e); return false; }
}
