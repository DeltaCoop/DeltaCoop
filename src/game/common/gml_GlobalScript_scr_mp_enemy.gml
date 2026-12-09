/// DeltaCoop — overworld enemies under the host (0.12, playtest 2026-11-22).
///
/// The enemies you touch to start a battle (chapter 1's obj_chaseenemy and obj_ponman_appear, chapters 2-5's
/// children of obj_overworldenemy_parent) ran in EVERY game on their own: each copy chased that game's own player
/// (obj_mainchara), so the copies stood in different places, and when a battle started from one game's copy the
/// other games did not always find "the same enemy":
///   * enemies a scene creates at run time (room_field_getsusie's Hathy, obj_getsusieevent Create) get a
///     different instance id in each game - the id in the battle message named nothing (or something else) in
///     the other game, which joined without the enemy and kept its own copy; that copy then caught its player
///     and started the same fight again (02:41: encounter 7 twice);
///   * chapter 1's Ponman (obj_ponman_appear, room_field_checkers5) has no "touched" event at all - joining
///     through it did nothing; the host's copies stayed, and one started encounter 14 a second time (02:50).
///
/// Now, in a session:
///   * IDENTITY: every such enemy has a key that is the same in every game: object name + where it was created
///     (xstart, ystart) + a counter for twins. Battle messages carry the key (BT-START / BT-GO, protocol v13);
///     a game joins through ITS instance with that key.
///   * POSITION: the host's copies are the real ones. They chase the nearest player in the party (the host's
///     player or a puppet of a player whose character is in the party - not just the host's own player). The
///     host sends where they are (EN-STATE, message 70, ~15 Hz while something moves, once a second otherwise,
///     unreliable with a sequence number - an older state never overwrites a newer one). A guest in the host's
///     room does not run its copies' own movement (their Step is skipped where hooked; other kinds are put back
///     every frame) and shows them at the host's positions, eased. A guest touching an enemy only ASKS the host
///     (0.10); the touch is therefore tested against the host's positions.
///   * ONE BATTLE PER ENEMY: the host remembers the enemies a battle was started from in this room visit and
///     refuses a second start from the same key (a late or repeated request). The host's state lists every enemy
///     it still has: a guest removes copies the host no longer has (after a short grace for copies created at
///     the room's start), so a copy that survived in one game can never start the fight again.
///   * Away from the host's room (or with the host gone) a guest's enemies run on their own as before.
///   * Positions and removal cover chapter 1's chase enemies and Ponmen (tested in their real rooms). Chapters 2-5's
///     overworld enemies (children of obj_overworldenemy_parent) get the key - a battle is joined through the same
///     enemy - but keep moving on their own in each game: they were not run in their rooms with this yet, and
///     some of them appear and disappear with a player's view (mp_en_followed).
/// Single player: nothing here runs; mp_en_tx / mp_en_ty return obj_mainchara.x / .y as the game had them.

function mp_enemy_init()
{
    global.mp_en_tgt = ds_map_create();      // guest: key -> host state { x, y, spr, img, fac, walk, con, eye }
    global.mp_en_alive_t = -100000;          // guest: when the last host state (for our room) arrived
    global.mp_en_room = -1;                  // the room the keys / states belong to
    global.mp_en_seq = 0;                    // host: sequence of our states
    global.mp_en_seen = -1;                  // guest: newest sequence applied (-1 none)
    global.mp_en_last = "";                  // host: signature of the last state sent
    global.mp_en_last_t = 0;
    global.mp_en_done = ds_map_create();     // host: "room:key" -> true - a battle was started from that enemy here
    global.mp_en_logged = false;
}

/// The overworld enemy objects of this chapter (asset indices).
function mp_en_objs()
{
    if (!variable_global_exists("mp_en_objlist"))
    {
        global.mp_en_objlist = [];
        var names = ["obj_chaseenemy", "obj_overworldenemy_parent", "obj_ponman_appear"];
        for (var i = 0; i < array_length(names); i++)
        {
            var o = asset_get_index(names[i]);
            if (o >= 0 && object_exists(o)) array_push(global.mp_en_objlist, o);
        }
    }
    return global.mp_en_objlist;
}

/// Is instance `inst` one of the overworld enemies?
function mp_en_is(inst)
{
    if (!instance_exists(inst)) return false;
    var l = mp_en_objs();
    for (var i = 0; i < array_length(l); i++)
        if (inst.object_index == l[i] || object_is_ancestor(inst.object_index, l[i])) return true;
    return false;
}

/// Does the host send this enemy's position, and does a guest show it there / remove it when the host has none?
function mp_en_followed(inst)
{
    var o = inst.object_index;
    var co = asset_get_index("obj_chaseenemy"), po = asset_get_index("obj_ponman_appear");
    return (co >= 0 && (o == co || object_is_ancestor(o, co))) || (po >= 0 && (o == po || object_is_ancestor(o, po)));
}

/// All overworld enemies in this room, each with its key (given on first sight).
function mp_en_list()
{
    if (global.mp_en_room != room)
    {
        global.mp_en_room = room;
        ds_map_clear(global.mp_en_tgt);
        global.mp_en_seen = -1;
        global.mp_en_alive_t = -100000;
        global.mp_en_last = "";
        if (mp_active() && mp_is_host()) ds_map_clear(global.mp_en_done);
    }
    var out = [];
    var used = {};
    var l = mp_en_objs();
    for (var i = 0; i < array_length(l); i++)
    {
        with (l[i])
        {
            if (!variable_instance_exists(id, "mp_ekey"))
            {
                var base = object_get_name(object_index) + ":" + string(round(xstart)) + "," + string(round(ystart));
                // twins (same object, same start): numbered in id order - the order of creation in every game
                var n = 0;
                var me = id;
                with (object_index) if (id < me && round(xstart) == round(other.xstart) && round(ystart) == round(other.ystart)) n++;
                mp_ekey = (n == 0) ? base : base + "#" + string(n);
                mp_eborn = current_time;
            }
            if (variable_struct_exists(used, mp_ekey)) continue;        // a child listed under its parent too
            variable_struct_set(used, mp_ekey, true);
            array_push(out, id);
        }
    }
    return out;
}

/// The key of an enemy instance ("" if it is not one).
function mp_en_key(inst)
{
    if (!mp_en_is(inst)) return "";
    if (!variable_instance_exists(inst, "mp_ekey")) mp_en_list();
    return variable_instance_exists(inst, "mp_ekey") ? inst.mp_ekey : "";
}

/// Our instance with this key, in this room (noone).
function mp_en_find(key)
{
    if (key == "") return noone;
    var l = mp_en_list();
    for (var i = 0; i < array_length(l); i++) if (l[i].mp_ekey == key) return l[i];
    return noone;
}

// ---------------------------------------------------------------- whom the host's enemies chase

/// Enemy scope (hooks on the chase code): the x / y of the body this enemy goes after - the nearest player in
/// the party in this room. Alone (or in a guest's own fallback): this game's player, as the game had it.
function mp_en_tx()
{
    try { mp_en_pick(); return mp_en_bx; }
    catch (e) { mp_error("mp_en_tx", e); return obj_mainchara.x; }
}

function mp_en_ty()
{
    try { mp_en_pick(); return mp_en_by; }
    catch (e) { mp_error("mp_en_ty", e); return obj_mainchara.y; }
}

function mp_en_pick()
{
    if (variable_instance_exists(id, "mp_en_pf") && mp_en_pf == global.mp_frames) exit;
    mp_en_pf = global.mp_frames;
    mp_en_bx = obj_mainchara.x;
    mp_en_by = obj_mainchara.y;
    try
    {
        if (!mp_active() || !mp_is_host()) exit;
        var cx = (bbox_left + bbox_right) / 2, cy = (bbox_top + bbox_bottom) / 2;
        var best = -1;
        if (!mp_spectating()) best = point_distance(cx, cy, obj_mainchara.x, obj_mainchara.y);
        var me = id;
        with (obj_mp_remote)
        {
            if (!mp_puppet_counts()) continue;
            var d = point_distance(cx, cy, net_x, net_y);
            if (best < 0 || d < best) { best = d; me.mp_en_bx = net_x; me.mp_en_by = net_y; }
        }
    }
    catch (e) { mp_error("mp_en_pick", e); }
}

/// Enemy scope (hook on the chase enemy's "frozen while off camera" test): off the camera of EVERY player in the
/// party. The game freezes chase enemies outside its own camera; in the host's game that is the host's camera, so
/// an enemy next to a guest far from the host stood still (and the guest's copy, following the host's, too).
/// Alone: the game's own test.
function mp_en_offscreen(m)
{
    var off = scr_outside_camera(m);
    try
    {
        if (!off || !mp_active() || !mp_is_host()) return off;
        var cam = view_camera[0];
        var hw = camera_get_view_width(cam) / 2 + m, hh = camera_get_view_height(cam) / 2 + m;
        var cx = (bbox_left + bbox_right) / 2, cy = (bbox_top + bbox_bottom) / 2;
        var seen = false;
        with (obj_mp_remote) if (mp_puppet_counts() && abs(net_x - cx) < hw && abs(net_y - cy) < hh) seen = true;
        return !seen;
    }
    catch (e) { mp_error("mp_en_offscreen", e); return off; }
}

// ---------------------------------------------------------------- host: where they are

/// Host, End Step: the state of this room's enemies when something changed (or once a second).
function mp_en_host_step()
{
    var every = mp_en_list();
    var l = [];
    for (var i = 0; i < array_length(every); i++) if (mp_en_followed(every[i])) array_push(l, every[i]);
    var sig = string(room) + ":";
    for (var i = 0; i < array_length(l); i++) with (l[i]) sig += mp_ekey + "@" + string(round(x * 2)) + "," + string(round(y * 2)) + "," + string(sprite_index) + "," + string(floor(image_index)) + ";";
    var changed = (sig != global.mp_en_last);
    if (!changed && current_time - global.mp_en_last_t < 1000) exit;
    if (changed && current_time - global.mp_en_last_t < 66) exit;       // at most ~15 Hz
    if (array_length(l) == 0 && global.mp_en_last == string(room) + ":" && current_time - global.mp_en_last_t < 1000) exit;
    global.mp_en_last = sig;
    global.mp_en_last_t = current_time;
    global.mp_en_seq = (global.mp_en_seq + 1) mod 65536;
    var m = mp_msg_begin(70);
    buffer_write(m, buffer_u16, room);
    buffer_write(m, buffer_u16, global.mp_en_seq);
    buffer_write(m, buffer_u8, min(array_length(l), 40));
    for (var i = 0; i < min(array_length(l), 40); i++)
    {
        var e = l[i];
        buffer_write(m, buffer_string, e.mp_ekey);
        buffer_write(m, buffer_f32, e.x);
        buffer_write(m, buffer_f32, e.y);
        buffer_write(m, buffer_s16, e.sprite_index);
        buffer_write(m, buffer_f32, e.image_index);
        buffer_write(m, buffer_u8, variable_instance_exists(e, "facing") && is_real(e.facing) ? clamp(e.facing, 0, 255) : 0);
        buffer_write(m, buffer_f32, variable_instance_exists(e, "walk_index") && is_real(e.walk_index) ? e.walk_index : 0);
        buffer_write(m, buffer_u8, variable_instance_exists(e, "con") && is_real(e.con) ? clamp(e.con, 0, 255) : 0);
        buffer_write(m, buffer_u8, variable_instance_exists(e, "draw_eye") && is_real(e.draw_eye) ? clamp(e.draw_eye, 0, 1) : 0);
    }
    mp_msg_send(0, 0);
}

/// Is `a` a newer 16-bit sequence than `b` (wrapping)?
function mp_en_newer(a, b)
{
    if (b < 0) return true;
    var d = (a - b + 65536) mod 65536;
    return d != 0 && d < 32768;
}

function mp_en_on_state(from, buf)
{
    if (from != 1 || mp_is_host()) exit;
    var rm = buffer_read(buf, buffer_u16);
    var seq = buffer_read(buf, buffer_u16);
    var n = buffer_read(buf, buffer_u8);
    var rows = [];
    for (var i = 0; i < n; i++)
    {
        var r = {};
        r.key = buffer_read(buf, buffer_string);
        r.x = buffer_read(buf, buffer_f32);
        r.y = buffer_read(buf, buffer_f32);
        r.spr = buffer_read(buf, buffer_s16);
        r.img = buffer_read(buf, buffer_f32);
        r.fac = buffer_read(buf, buffer_u8);
        r.walk = buffer_read(buf, buffer_f32);
        r.con = buffer_read(buf, buffer_u8);
        r.eye = buffer_read(buf, buffer_u8);
        array_push(rows, r);
    }
    mp_en_apply_state(rm, seq, rows);
}

/// Guest: take a host state (our room only; an older one than the newest applied is dropped).
function mp_en_apply_state(rm, seq, rows)
{
    mp_en_list();                                          // our keys / room first
    if (rm != room) exit;
    if (!mp_en_newer(seq, global.mp_en_seen)) exit;         // late or repeated
    global.mp_en_seen = seq;
    global.mp_en_alive_t = current_time;
    ds_map_clear(global.mp_en_tgt);
    for (var i = 0; i < array_length(rows); i++) ds_map_replace(global.mp_en_tgt, rows[i].key, rows[i]);
}

// ---------------------------------------------------------------- guest: show the host's enemies

/// Guest: do our enemies follow the host's now? (the host is in our room and its state is recent)
function mp_en_following()
{
    if (!mp_active() || mp_is_host() || !mp_present(1)) return false;
    if (global.mp_en_room != room) return false;
    return current_time - global.mp_en_alive_t < 2000;
}

/// Enemy scope (prepended to the movement events of the hooked enemy objects): skip the game's own movement
/// while this copy shows the host's enemy.
function mp_en_puppet()
{
    try { return mp_en_following() && variable_instance_exists(id, "mp_ekey") && mp_en_followed(id); }
    catch (e) { mp_error("mp_en_puppet", e); return false; }
}

/// Guest, End Step: every enemy at the host's place (eased), the host's look; copies the host no longer has
/// are removed; a touch of a Ponman (no collision event of its own) asks the host.
function mp_en_guest_step()
{
    var l = mp_en_list();
    if (!mp_en_following()) exit;
    if (!global.mp_en_logged) { global.mp_en_logged = true; mp_log("enemies: following the host's enemies in " + room_get_name(room)); }
    var po = asset_get_index("obj_ponman_appear");
    for (var i = 0; i < array_length(l); i++)
    {
        var e = l[i];
        if (!mp_en_followed(e)) continue;                    // chapters 2-5: their own movement (see the header)
        var t = ds_map_find_value(global.mp_en_tgt, e.mp_ekey);
        if (is_undefined(t))
        {
            // the host has no such enemy (any more): ours must not start a fight. Not at once: a copy created at the
            // room's start may not be listed yet, and when the host's own player touched it, its enemy is gone a
            // few frames BEFORE the battle's GO arrives (the encounter starts after the touch effect) - our copy
            // is needed to join through it. Removed after 2 s missing, never while a battle is starting or on.
            if (!variable_instance_exists(e, "mp_emiss")) e.mp_emiss = current_time;
            if (current_time - e.mp_eborn > 1500 && current_time - e.mp_emiss > 2000 && !mp_bt_starting() && is_undefined(global.mp_bt_go))
            {
                mp_log("enemies: " + e.mp_ekey + " is gone in the host's game - removed here");
                with (e) instance_destroy();
            }
            continue;
        }
        if (variable_instance_exists(e, "mp_emiss")) e.mp_emiss = current_time;
        with (e)
        {
            speed = 0; hspeed = 0; vspeed = 0;
            var d = point_distance(x, y, t.x, t.y);
            if (d > 96) { x = t.x; y = t.y; }
            else { x += (t.x - x) * 0.4; y += (t.y - y) * 0.4; }
            if (t.spr >= 0 && sprite_exists(t.spr)) sprite_index = t.spr;
            image_index = t.img;
            if (variable_instance_exists(id, "facing")) facing = t.fac;
            if (variable_instance_exists(id, "walk_index")) walk_index = t.walk;
            if (variable_instance_exists(id, "con") && po >= 0 && object_index == po) { con = t.con; draw_eye = t.eye; }
        }
        // the Ponman catches you in its own Step (skipped here): the same test, through the host
        if (po >= 0 && e.object_index == po && t.con == 7 && global.interact == 0 && instance_exists(obj_mainchara) && !mp_spectating())
            with (e) if (place_meeting(x, y, obj_mainchara)) mp_bt_touch(id);
    }
}

/// The encounter a touched enemy starts. Chase enemies carry it (myencounter); chapter 1's Ponman decides it in
/// its own catch code, after the touch - the game's rule here: 13, 14 once flag 502 is 1, 13 or 14 after that,
/// always 14 in room_field_checkers5 (room 70). (Before this the guest asked for encounter -1.)
function mp_en_encounter(inst)
{
    if (!instance_exists(inst)) return -1;
    var po = asset_get_index("obj_ponman_appear");
    if (po >= 0 && inst.object_index == po)
    {
        var enc = 13;
        if (global.flag[502] == 1) enc = 14;
        if (global.flag[502] >= 2) enc = choose(13, 14);
        if (room_get_name(room) == "room_field_checkers5") enc = 14;
        return enc;
    }
    return variable_instance_exists(inst, "myencounter") ? inst.myencounter : -1;
}

// ---------------------------------------------------------------- one battle per enemy

/// Host: may a battle start from enemy `key` in room `rm`? (Not twice in one visit of the room.)
function mp_en_may_start(rm, key)
{
    if (key == "") return true;
    return !ds_map_exists(global.mp_en_done, string(rm) + ":" + key);
}

function mp_en_mark_done(rm, key)
{
    if (key == "") exit;
    ds_map_replace(global.mp_en_done, string(rm) + ":" + key, true);
}

/// Join the party's battle through OUR copy of the enemy it started from: its own "touched" event where it has
/// one (chase enemies), else the plain encounter; our copy is gone afterwards either way.
function mp_en_join(inst, g)
{
    var po = asset_get_index("obj_ponman_appear");
    if (po >= 0 && inst.object_index == po)
    {
        // as the game's catch code: one more Ponman fight (the host's world), every Ponman goes when a fight starts
        if (mp_is_host()) global.flag[502] += 1;
        mp_bt_join_plain(g);
        with (po) fadecon = 1;
        with (inst) instance_destroy();
        return;
    }
    // the same enemy's own event: it hands over to its touch effect (which starts the encounter a few frames later,
    // as in the game) and removes itself. Still there = the event did not run (busy): the plain encounter instead.
    with (inst) event_user(0);
    if (instance_exists(inst))
    {
        with (inst) instance_destroy();
        mp_bt_join_plain(g);
    }
}

function mp_enemy_step()
{
    try
    {
        if (!mp_active()) exit;
        if (mp_is_host()) mp_en_host_step();
        else mp_en_guest_step();
    }
    catch (e) { mp_error("mp_enemy_step", e); }
}
