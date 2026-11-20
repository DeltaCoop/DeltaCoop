/// DeltaCoop — host-authoritative battle state: damage reports, souls, bullets (playtest 2026-11-20,
/// items 6 and 7). Ownership model: docs/AUTHORITY_MODEL.md.
///
///   * DAMAGE: a hit on a soul is confirmed only by the game whose OWN soul it is (bullets only collide
///     with this game's obj_heart; the others' souls are drawings). That game applies the hit at once
///     (prediction, the game's own scr_damage) and reports the change of that character's HP as a delta
///     with a sequence number (BT-DMG). The host checks it (battle, sender entitled to that character,
///     a loss, not seen before), applies it to the authoritative HP - including the game's own "down"
///     step - and every game takes the host's HP (BT-HP). During a shared battle guests no longer send
///     their HP as plain values (two games hitting the same unplayed character used to overwrite each
///     other's result: lost hits).
///   * SOULS: each game sends its soul every frame (30 Hz, unreliable, sequence numbered); the others
///     render it ~2 frames behind the newest sample, interpolated, with a short extrapolation and a snap
///     on teleports - smooth even with irregular arrival.
///   * BULLETS: every game simulates the enemy turn from the shared seed (prediction). The host sends
///     where its bullets are (BT-BULLETS, 10 Hz, unreliable; creation order + object + position +
///     velocity); the others pull their matching bullets towards the host's (reconciliation) - bullets
///     that do not match by order and object are left alone. Aimed bullets therefore follow the host's
///     aim in every game (one shared bullet field) instead of each game aiming at its own soul.
///
/// Game messages: 57 BT-DMG (guest -> host), 58 BT-HP (host -> all), 59 BT-BULLETS (host -> all),
///                24 BT-SOUL (now with a sequence number).

function mp_bt09_init()
{
    global.mp_yshot_sent = 0;
    global.mp_aim_other = 0;
    global.mp_yshot_got = 0;
    global.mp_dmg_pending = ds_map_create();     // char -> HP before this frame's hits (our soul)
    global.mp_dmg_seq = 0;
    global.mp_dmg_seen = ds_map_create();        // host: "pid:seq" -> true
    global.mp_soul_seq = 0;
    global.mp_soulbuf = ds_map_create();         // pid -> { s: [{x, y, t, seq}], ch, jit, last_t }
    global.mp_bul_t = 0;
    global.mp_bul_fix = 0;                        // bullets corrected (diagnostics)
    global.mp_bul_next = ds_map_create();         // object -> identities given this turn (milestone 29)
    global.mp_bul_seq = 0;
    global.mp_bul_last = -1;
    global.mp_bul_miss = ds_map_create();         // guest: identity -> complete snapshots it was missing from
    global.mp_bul_stale = 0;                      // snapshots / shots dropped as old or repeated (diagnostics)
    global.mp_bul_gone = 0;                       // guest: bullets removed because the host no longer has them
    global.mp_bul_far = 0;                        // guest: corrections of 20-160 px (diagnostics: a wrong match pulls that far)
    global.mp_yshot_seq = 0;                      // our yellow shots (numbered: a repeated message is no second shot)
    global.mp_yshot_seen = ds_map_create();       // "pid:seq" -> time
}

// ---------------------------------------------------------------- damage

/// scr_damage gate (bullet scope), before the hit lands: remember every party member's HP (the game may
/// still retarget the hit itself, e.g. away from a character who is down).
function mp_dmg_before()
{
    if (!mp_bt_coop()) exit;
    for (var s = 0; s < 3; s++)
    {
        var ch = global.char[s];
        if (ch == 0 || ds_map_exists(global.mp_dmg_pending, ch)) continue;
        ds_map_replace(global.mp_dmg_pending, ch, global.hp[ch]);
    }
}

/// End Step: report what our soul's hits did (once per character per frame).
function mp_dmg_step()
{
    if (ds_map_size(global.mp_dmg_pending) == 0) exit;
    var keys = ds_map_keys_to_array(global.mp_dmg_pending);
    for (var i = 0; i < array_length(keys); i++)
    {
        var ch = keys[i];
        var before = ds_map_find_value(global.mp_dmg_pending, ch);
        var delta = global.hp[ch] - before;
        if (delta >= 0 || !mp_bt_coop()) continue;
        if (mp_is_host()) { mp_dmg_broadcast(ch); continue; }     // the host's own soul: already authoritative
        global.mp_dmg_seq = (global.mp_dmg_seq mod 60000) + 1;
        var b = mp_msg_begin(57);
        buffer_write(b, buffer_u16, global.mp_bt.id);
        buffer_write(b, buffer_u16, global.mp_dmg_seq);
        buffer_write(b, buffer_u8, ch);
        buffer_write(b, buffer_f32, delta);
        buffer_write(b, buffer_f32, before);
        mp_msg_send(1, 255);
        mp_log("battle: our soul was hit - " + mp_char_name(ch) + " " + string(delta) + " HP (report " + string(global.mp_dmg_seq) + ")");
    }
    ds_map_clear(global.mp_dmg_pending);
}

/// Host: may player `from` report damage to character ch? Its own character, or one nobody plays (the
/// game retargets hits there when the player's own character is down).
function mp_dmg_allowed(from, ch)
{
    if (ch < 1 || ch > 4 || mp_bt_slot_of(ch) < 0) return false;
    var own = 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].char == ch) own = m[i].pid;
    return own == from || own == 0;
}

function mp_dmg_on_report(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var seq = buffer_read(buf, buffer_u16);
    var ch = buffer_read(buf, buffer_u8);
    var delta = buffer_read(buf, buffer_f32);
    var before = buffer_read(buf, buffer_f32);
    if (!mp_is_host() || !mp_bt_coop() || bid != global.mp_bt.id) exit;
    var key = string(from) + ":" + string(seq);
    if (ds_map_exists(global.mp_dmg_seen, key)) exit;                // duplicate
    ds_map_replace(global.mp_dmg_seen, key, true);
    if (delta >= 0 || delta < -9999) { mp_log("battle: dropped P" + string(from) + "'s damage report (not a loss)"); exit; }
    if (!mp_dmg_allowed(from, ch)) { mp_log("battle: dropped P" + string(from) + "'s damage report for " + mp_char_name(ch) + " (not theirs)"); exit; }
    mp_dmg_apply(ch, delta);
    mp_log("battle: P" + string(from) + "'s soul was hit - " + mp_char_name(ch) + " " + string(delta) + " HP (now " + string(global.hp[ch]) + ")");
    mp_dmg_broadcast(ch);
}

/// Host: apply a loss to character ch the way the game's scr_damage does (going down at 0: HP set to
/// -max/2 and the character falls).
function mp_dmg_apply(ch, delta)
{
    var was = global.hp[ch];
    if (was <= 0) { global.hp[ch] = was + round(delta / 4); exit; }
    global.hp[ch] = was + delta;
    if (global.hp[ch] <= 0)
    {
        global.hp[ch] = round(-global.maxhp[ch] / 2);
        var s = mp_bt_slot_of(ch);
        if (s >= 0 && instance_exists(obj_battlecontroller)) scr_dead(s);
    }
}

/// Host: the authoritative HP of one character, to everybody.
function mp_dmg_broadcast(ch)
{
    var b = mp_msg_begin(58);
    buffer_write(b, buffer_u16, global.mp_bt.id);
    buffer_write(b, buffer_u8, ch);
    buffer_write(b, buffer_f32, global.hp[ch]);
    mp_msg_send(1, 0);
}

function mp_dmg_on_hp(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var ch = buffer_read(buf, buffer_u8);
    var hp = buffer_read(buf, buffer_f32);
    if (from != 1 || mp_is_host() || ch < 1 || ch > 4) exit;
    if (global.mp_bt.id != 0 && bid != global.mp_bt.id) exit;
    var was = global.hp[ch];
    if (was == hp) exit;
    mp_world_apply(mp_track_id("hp"), ch, 0, hp, true);   // (also our shadow: not sent back)
    // the character went down by somebody else's hit: it falls here too
    if (was > 0 && hp <= 0)
    {
        var s = mp_bt_slot_of(ch);
        if (s >= 0 && instance_exists(obj_battlecontroller)) scr_dead(s);
    }
}

// ---------------------------------------------------------------- souls

function mp_soul_send()
{
    global.mp_soul_seq = (global.mp_soul_seq + 1) mod 65536;
    var cam = view_camera[0];
    var m = mp_msg_begin(24);
    buffer_write(m, buffer_u16, global.mp_bt.id);
    buffer_write(m, buffer_f32, obj_heart.x - camera_get_view_x(cam));
    buffer_write(m, buffer_f32, obj_heart.y - camera_get_view_y(cam));
    buffer_write(m, buffer_u8, mp_my_char());
    buffer_write(m, buffer_u16, global.mp_soul_seq);
    mp_msg_send(0, 0);
}

/// A soul sample arrived (seq: sender's counter, wraps at 65536).
function mp_soul_add(pid, sx, sy, ch, seq, now)
{
    var e = ds_map_find_value(global.mp_soulbuf, pid);
    if (is_undefined(e)) { e = { s: [], ch: ch, jit: 0, last_t: now }; ds_map_replace(global.mp_soulbuf, pid, e); }
    var n = array_length(e.s);
    if (n > 0)
    {
        var d = (seq - e.s[n - 1].seq + 65536) mod 65536;
        if (d == 0 || d > 32768) exit;                                 // duplicate or out of order
        // jitter: how irregular the arrival is (expected one sample per 33 ms per sequence step)
        var dev = abs((now - e.last_t) - (d * 33.3));
        e.jit = e.jit * 0.9 + dev * 0.1;
    }
    e.last_t = now;
    e.ch = ch;
    array_push(e.s, { x: sx, y: sy, t: now, seq: seq });
    if (array_length(e.s) > 12) array_delete(e.s, 0, array_length(e.s) - 12);
}

/// Where to draw a remote soul now: [x, y] (view-relative) or undefined (nothing recent).
/// Rendered `delay` ms behind the newest sample - enough to have two samples around most of the time,
/// growing with the measured jitter, never more than 150 ms.
function mp_soul_pos(e, now)
{
    var s = e.s;
    var n = array_length(s);
    if (n == 0 || now - s[n - 1].t > 600) return undefined;
    var delay = clamp(50 + (e.jit * 2), 50, 150);
    var rt = now - delay;
    if (n == 1 || rt <= s[0].t) return [s[0].x, s[0].y];
    if (rt >= s[n - 1].t)
    {
        // behind on samples: carry on along the last movement for at most 60 ms, then hold
        var a = s[n - 2], b = s[n - 1];
        var span = max(1, b.t - a.t);
        var ahead = min(rt - b.t, 60);
        if (point_distance(a.x, a.y, b.x, b.y) > 80) return [b.x, b.y];
        return [b.x + (b.x - a.x) * (ahead / span), b.y + (b.y - a.y) * (ahead / span)];
    }
    for (var i = n - 1; i >= 1; i--)
    {
        if (s[i - 1].t <= rt)
        {
            var a = s[i - 1], b = s[i];
            if (point_distance(a.x, a.y, b.x, b.y) > 80) return [b.x, b.y];      // a teleport: no sliding across
            var span = max(1, b.t - a.t);
            var k = clamp((rt - a.t) / span, 0, 1);
            return [a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k];
        }
    }
    return [s[0].x, s[0].y];
}

// ---------------------------------------------------------------- bullets

function mp_bul_parent() { return asset_get_index("obj_bulletparent"); }

/// Every bullet of the enemy turn gets an IDENTITY: (its object, its place in the order bullets OF THAT
/// OBJECT were created this turn) - mp_bid, given in every game the same way: each frame the new bullets in
/// the order of their instance ids (= creation order). Every game runs the same turn from the shared seed,
/// so the n-th needle created is the same needle everywhere, also after one game lost a bullet the others
/// still have. Counted per object: some bullet objects are created only in the game whose SOUL was touched
/// (chapter 2's obj_viro_poison_effect) - with one counter for all of them, those shifted every later
/// identity in that game (found by `bullets_dup_ch2`).
/// (Before milestone 29 the host's bullet i was matched to the i-th bullet in the guest's instance list: a
/// bullet that hit the guest's own SOUL is destroyed only in the guest's game, every later index shifted, and
/// each following guest bullet was pulled onto the host's position of the one before it - two copies of one
/// bullet on the guest's screen, task 8.)
function mp_bul_tag()
{
    if (!mp_bt_coop() || global.mnfight != 2) exit;
    var o = mp_bul_parent();
    if (o < 0) exit;
    var fresh = [];
    with (o) if (!variable_instance_exists(id, "mp_bid")) array_push(fresh, id);
    var n = array_length(fresh);
    if (n == 0) exit;
    // creation order: ascending instance ids (insertion sort, a handful per frame)
    for (var i = 1; i < n; i++)
    {
        var v = fresh[i];
        var j = i - 1;
        while (j >= 0 && real(fresh[j]) > real(v)) { fresh[j + 1] = fresh[j]; j--; }
        fresh[j + 1] = v;
    }
    for (var i = 0; i < n; i++)
    {
        var ob = fresh[i].object_index;
        var c = ds_map_find_value(global.mp_bul_next, ob);
        c = is_undefined(c) ? 1 : (c mod 65535) + 1;
        ds_map_replace(global.mp_bul_next, ob, c);
        fresh[i].mp_bid = c;
        fresh[i].mp_bturn = global.mp_bt.turn;
    }
}

/// The key of a bullet's identity: object and number.
function mp_bul_key(obj, bid) { return string(obj) + ":" + string(bid); }

/// A new enemy turn: identities start again at 1 (in every game at the same point).
function mp_bul_turn_start()
{
    ds_map_clear(global.mp_bul_next);
    global.mp_bul_seq = 0;                   // host: snapshot counter of this turn
    global.mp_bul_last = -1;                 // guest: newest snapshot applied this turn
    ds_map_clear(global.mp_bul_miss);
}

/// Host, enemy turn: where our bullets are, 10 times a second (unreliable; numbered).
function mp_bul_send()
{
    if (!mp_is_host() || global.mnfight != 2) exit;
    if (current_time - global.mp_bul_t < 100) exit;
    global.mp_bul_t = current_time;
    var o = mp_bul_parent();
    if (o < 0) exit;
    var all_n = instance_number(o);
    var n = min(all_n, 60);
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam);
    global.mp_bul_seq = (global.mp_bul_seq mod 65535) + 1;
    var b = mp_msg_begin(59);
    buffer_write(b, buffer_u16, global.mp_bt.id);
    buffer_write(b, buffer_u16, global.mp_bt.turn);
    buffer_write(b, buffer_u16, global.mp_bul_seq);
    // the newest identity given so far, per object (at most 16 kinds)
    var kinds = [];
    var k = ds_map_find_first(global.mp_bul_next);
    while (!is_undefined(k) && array_length(kinds) < 16) { array_push(kinds, k); k = ds_map_find_next(global.mp_bul_next, k); }
    buffer_write(b, buffer_u8, array_length(kinds));
    for (var i = 0; i < array_length(kinds); i++) { buffer_write(b, buffer_u16, kinds[i]); buffer_write(b, buffer_u16, ds_map_find_value(global.mp_bul_next, kinds[i])); }
    buffer_write(b, buffer_u8, (all_n <= 60 && ds_map_size(global.mp_bul_next) <= 16) ? 1 : 0);   // complete: every bullet of ours is listed
    buffer_write(b, buffer_u8, n);
    for (var i = 0; i < n; i++)
    {
        var u = instance_find(o, i);
        buffer_write(b, buffer_u16, variable_instance_exists(u, "mp_bid") ? u.mp_bid : 0);
        buffer_write(b, buffer_u16, u.object_index);
        buffer_write(b, buffer_f32, u.x - vx);
        buffer_write(b, buffer_f32, u.y - vy);
        buffer_write(b, buffer_f32, u.hspeed);
        buffer_write(b, buffer_f32, u.vspeed);
    }
    mp_msg_send(0, 0);
}

/// Guest: pull each of our bullets towards the host's bullet with the SAME identity. Snapshots that are
/// older than one already applied (delayed, repeated, out of order) are dropped. A bullet of ours that the
/// host no longer has - created before the host's newest identity and missing from two complete snapshots
/// in a row (it hit the host's SOUL, or ran out there) - is removed: the host's bullets are the shared
/// ones. Bullets are never CREATED from a snapshot (every game creates its own from the seed), so a
/// repeated message cannot make a second copy.
function mp_bul_on(from, buf)
{
    if (from != 1 || mp_is_host() || !mp_bt_coop() || !instance_exists(obj_battlecontroller) || global.mnfight != 2) exit;
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var seq = buffer_read(buf, buffer_u16);
    var kn = buffer_read(buf, buffer_u8);
    var newest = {};
    for (var i = 0; i < kn; i++) { var ko = buffer_read(buf, buffer_u16); variable_struct_set(newest, string(ko), buffer_read(buf, buffer_u16)); }
    var complete = buffer_read(buf, buffer_u8);
    var n = buffer_read(buf, buffer_u8);
    if (bid != global.mp_bt.id) exit;
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam);
    var list = array_create(n);
    for (var i = 0; i < n; i++)
    {
        var e = {};
        e.bid = buffer_read(buf, buffer_u16);
        e.obj = buffer_read(buf, buffer_u16);
        e.x = buffer_read(buf, buffer_f32) + vx;
        e.y = buffer_read(buf, buffer_f32) + vy;
        e.hs = buffer_read(buf, buffer_f32);
        e.vs = buffer_read(buf, buffer_f32);
        list[i] = e;
    }
    mp_bul_apply(turn, seq, newest, complete, list);
}

/// The matching itself (room positions in `list`: [{ bid, obj, x, y, hs, vs }]; `newest`: the host's newest
/// identity per object, { "<object>": n }).
function mp_bul_apply(turn, seq, newest, complete, list)
{
    if (turn != global.mp_bt.turn) exit;
    if (seq <= global.mp_bul_last) { global.mp_bul_stale += 1; exit; }
    global.mp_bul_last = seq;
    var o = mp_bul_parent();
    if (o < 0) exit;
    mp_bul_tag();                                              // bullets created earlier this frame get their identity
    var mine = ds_map_create();
    with (o) if (variable_instance_exists(id, "mp_bid") && mp_bturn == global.mp_bt.turn) ds_map_replace(mine, mp_bul_key(object_index, mp_bid), id);
    var seen = ds_map_create();
    for (var i = 0; i < array_length(list); i++)
    {
        var e = list[i];
        var key = mp_bul_key(e.obj, e.bid);
        ds_map_replace(seen, key, true);
        var u = ds_map_find_value(mine, key);
        if (is_undefined(u) || !instance_exists(u) || u.object_index != e.obj) continue;
        // where the host's bullet is NOW (the snapshot is ~2 frames old)
        var tx = e.x + (e.hs * 2), ty = e.y + (e.vs * 2);
        var err = point_distance(u.x, u.y, tx, ty);
        if (err < 3 || err > 160) continue;                 // already there / not the same bullet after all
        if (err >= 20) global.mp_bul_far += 1;               // a big pull: the games disagree on this bullet (diagnostics)
        u.x += (tx - u.x) * 0.5;
        u.y += (ty - u.y) * 0.5;
        if (e.hs != 0 || e.vs != 0) { u.hspeed = e.hs; u.vspeed = e.vs; }
        global.mp_bul_fix += 1;
    }
    if (complete)
    {
        var k = ds_map_find_first(mine);
        while (!is_undefined(k))
        {
            var u = ds_map_find_value(mine, k);
            var hn = instance_exists(u) ? variable_struct_get(newest, string(u.object_index)) : undefined;
            if (!is_undefined(hn) && u.mp_bid <= hn && !ds_map_exists(seen, k))
            {
                var miss = ds_map_find_value(global.mp_bul_miss, k);
                miss = is_undefined(miss) ? 1 : miss + 1;
                ds_map_replace(global.mp_bul_miss, k, miss);
                if (miss >= 2 && instance_exists(u)) { with (u) instance_destroy(); global.mp_bul_gone += 1; }
            }
            else ds_map_delete(global.mp_bul_miss, k);
            k = ds_map_find_next(mine, k);
        }
    }
    ds_map_destroy(mine);
    ds_map_destroy(seen);
}

// ---------------------------------------------------------------- yellow SOUL shots (milestone 22)

/// The yellow SOUL (chapter 2, Spamton NEO: scr_heartcolor) shoots with Z. Every player shoots with their
/// own heart in their own game; each shot is sent (game message 60) and the other games run the same shot
/// from the same place (marked mp_remote: not sent back). The shots then hit the same bullets and the same
/// boss parts in every game, as the attacks of shared battles run in every game; the host's checkpoint
/// keeps enemy HP the same. End Step, after obj_heart created (and set up) its shots this frame.
function mp_yshot_step()
{
    if (!mp_bt_coop()) exit;
    var so = asset_get_index("obj_yheart_shot");
    if (so < 0 || !instance_exists(so)) exit;
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam);
    with (so)
    {
        if (variable_instance_exists(id, "mp_seen")) continue;
        mp_seen = true;
        if (variable_instance_exists(id, "mp_remote")) continue;
        global.mp_yshot_seq = (global.mp_yshot_seq mod 65535) + 1;
        var b = mp_msg_begin(60);
        buffer_write(b, buffer_u16, global.mp_bt.id);
        buffer_write(b, buffer_u16, global.mp_yshot_seq);
        buffer_write(b, buffer_f32, x - vx);
        buffer_write(b, buffer_f32, y - vy);
        buffer_write(b, buffer_u8, big);
        buffer_write(b, buffer_f32, hspeed);
        buffer_write(b, buffer_f32, friction);
        buffer_write(b, buffer_s16, sprite_index);
        buffer_write(b, buffer_f32, image_xscale);
        buffer_write(b, buffer_f32, image_yscale);
        buffer_write(b, buffer_f32, image_alpha);
        buffer_write(b, buffer_u8, trail);
        buffer_write(b, buffer_f32, damage);
        mp_msg_send(1, 0);
        global.mp_yshot_sent += 1;
    }
}

function mp_yshot_on(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var sq = buffer_read(buf, buffer_u16);
    var rx = buffer_read(buf, buffer_f32);
    var ry = buffer_read(buf, buffer_f32);
    var bg = buffer_read(buf, buffer_u8);
    var hs = buffer_read(buf, buffer_f32);
    var fr = buffer_read(buf, buffer_f32);
    var spr = buffer_read(buf, buffer_s16);
    var xs = buffer_read(buf, buffer_f32);
    var ys = buffer_read(buf, buffer_f32);
    var al = buffer_read(buf, buffer_f32);
    var tr = buffer_read(buf, buffer_u8);
    var dmg = buffer_read(buf, buffer_f32);
    if (from == global.mp_local_id || !mp_bt_coop() || bid != global.mp_bt.id) exit;
    // the same shot twice (a repeated message): one shot
    var key = string(from) + ":" + string(sq);
    if (ds_map_exists(global.mp_yshot_seen, key)) { global.mp_bul_stale += 1; exit; }
    ds_map_replace(global.mp_yshot_seen, key, current_time);
    if (ds_map_size(global.mp_yshot_seen) > 256) ds_map_clear(global.mp_yshot_seen);   // bounded (a shot lives < 2 s)
    var so = asset_get_index("obj_yheart_shot");
    if (so < 0) exit;
    var cam = view_camera[0];
    var inst = instance_create_depth(camera_get_view_x(cam) + rx, camera_get_view_y(cam) + ry, object_get_depth(so), so);
    with (inst)
    {
        mp_remote = true; mp_seen = true; mp_from = from;
        big = bg; hspeed = hs; friction = fr;
        if (spr >= 0 && sprite_exists(spr)) sprite_index = spr;
        image_xscale = xs; image_yscale = ys; image_alpha = al; trail = tr; damage = dmg;
    }
    global.mp_yshot_got += 1;
}

/// obj_heart's own limit (3 shots on screen) counts OUR shots only: the other players' shots shown here
/// must not stop us from shooting (common.hooks, chapter 2).
function mp_yshot_own()
{
    var so = asset_get_index("obj_yheart_shot");
    if (so < 0) return 0;
    try
    {
        var n = 0;
        with (so) if (!variable_instance_exists(id, "mp_remote")) n += 1;
        return n;
    }
    catch (e) { mp_error("mp_yshot_own", e); return instance_number(so); }
}

// ---------------------------------------------------------------- aimed bullets (milestone 23)

/// Bullets that aim at the SOUL (point_direction / move_towards_point at obj_heart, aim.hooks) aim at the
/// NEAREST player's SOUL in a shared battle - not always at the SOUL of the game that runs them. The host's
/// bullets are the shared ones (bullet snapshots, message 59), so the host's choice is what everybody sees;
/// the other games choose the same way from the same positions (prediction). Players whose game does not
/// respond, who are offline or whose SOUL has not been seen for 0.6 s are not aimed at.
/// Returns the chosen SOUL's position in the same terms as obj_heart.x / .y (its top-left).
function mp_aim_choose(bx, by, hx, hy, vx, vy, now)
{
    var best_x = hx, best_y = hy;
    var bd = point_distance(bx, by, hx + 8, hy + 8);
    var k = ds_map_find_first(global.mp_soulbuf);
    var keys = [];
    while (!is_undefined(k)) { array_push(keys, k); k = ds_map_find_next(global.mp_soulbuf, k); }
    array_sort(keys, true);                                  // ties: the lower player id, in every game
    for (var i = 0; i < array_length(keys); i++)
    {
        var pid = keys[i];
        if (pid == global.mp_local_id || !mp_present(pid)) continue;
        var pos = mp_soul_pos(ds_map_find_value(global.mp_soulbuf, pid), now);
        if (is_undefined(pos)) continue;
        var sx = vx + pos[0], sy = vy + pos[1];
        var d = point_distance(bx, by, sx + 8, sy + 8);
        if (d < bd) { bd = d; best_x = sx; best_y = sy; }
    }
    return [best_x, best_y];
}

/// Instance scope (a bullet aiming): the chosen SOUL, the same for its x and y this frame.
function mp_aim_pick()
{
    var hx = obj_heart.x, hy = obj_heart.y;
    if (!mp_bt_coop() || global.mnfight != 2) return [hx, hy];
    if (variable_instance_exists(id, "mp_aim_f") && mp_aim_f == global.mp_frames) return [mp_aim_px, mp_aim_py];
    var cam = view_camera[0];
    var p;
    p = mp_aim_choose(x, y, hx, hy, camera_get_view_x(cam), camera_get_view_y(cam), current_time);
    mp_aim_f = global.mp_frames; mp_aim_px = p[0]; mp_aim_py = p[1];
    if (p[0] != hx || p[1] != hy) global.mp_aim_other += 1;   // (diagnostics: aimed at another player's SOUL)
    return p;
}

function mp_aim_x()
{
    try { var p = mp_aim_pick(); return p[0]; }
    catch (e) { mp_error("mp_aim_x", e); return obj_heart.x; }
}

function mp_aim_y()
{
    try { var p = mp_aim_pick(); return p[1]; }
    catch (e) { mp_error("mp_aim_y", e); return obj_heart.y; }
}
