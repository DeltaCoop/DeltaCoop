/// DeltaCoop — team characters nobody plays (Susie, Ralsei, Noelle as followers) follow the HOST's copy
/// (brief "multiplayer improvements", task 5).
///
/// Every game creates the party's followers itself (obj_caterpillarchara, from the shared party global.char[])
/// and, since 0.9, they trail KRIS in every game (the follower code reads Kris's puppet, mp_lead_*). Each game
/// still simulated its own trail from its own view of Kris (Kris's position arrives ~100 ms late and irregularly
/// in the others), so the followers of different games walked slightly different paths, turned and animated at
/// different moments. Now:
///   * the HOST sends where its followers are (game message 64, ~15 Hz, unreliable, numbered): character,
///     position, sprite, frame, scale, shown;
///   * the other games render the host's followers ~120 ms behind the newest sample, interpolated between
///     samples (a jump of more than 80 px - a door, a teleport - snaps), and apply that in Draw Begin, after
///     their own follower code ran: the host's copy is what everybody sees;
///   * not during a scene (in either game: scene copies move their own actors), a battle, or when the samples
///     are older than 0.6 s (then the game's own follower logic shows - nothing freezes);
///   * not in the Kris player's own game when Kris's player is a guest (milestone 34): that game's followers
///     trail Kris with no delay, along the path the host's copy also follows;
///   * only followers of characters nobody plays (a played character's follower is hidden anyway), only in the
///     same room. Followers are never created or destroyed from a message (the party itself is shared world
///     state), so a late or repeated message cannot make a second Susie.
/// Game message: 64 TEAM (host -> all, unreliable).

function mp_team_init()
{
    global.mp_team_seq = 0;            // host: samples sent
    global.mp_team_t = 0;
    global.mp_team_buf = ds_map_create();   // guest: char -> [{ x, y, spr, img, xs, vis, t, seq }] (newest last)
    global.mp_team_last = -1;          // guest: newest sequence number taken
    global.mp_team_room = -1;
    global.mp_team_scene = false;      // guest: the host's game is in a scene
    global.mp_team_applied = 0;        // guest: frames the host's followers were shown (diagnostics)
}

/// Host, every frame: our followers, 15 times a second.
function mp_team_send()
{
    if (!mp_active() || !mp_is_host() || mp_in_battle()) exit;
    if (current_time - global.mp_team_t < 66) exit;
    global.mp_team_t = current_time;
    var list = [];
    with (obj_caterpillarchara)
    {
        if (!variable_instance_exists(id, "mp_char") || mp_char == 0 || mp_owner_of(mp_char) != 0) continue;
        array_push(list, id);
    }
    global.mp_team_seq = (global.mp_team_seq mod 65535) + 1;
    var b = mp_msg_begin(64);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_u16, global.mp_team_seq);
    buffer_write(b, buffer_u8, mp_ev_busy() ? 1 : 0);
    buffer_write(b, buffer_u8, min(array_length(list), 4));
    for (var i = 0; i < min(array_length(list), 4); i++)
    {
        var u = list[i];
        buffer_write(b, buffer_u8, u.mp_char);
        buffer_write(b, buffer_f32, u.x);
        buffer_write(b, buffer_f32, u.y);
        buffer_write(b, buffer_s16, u.sprite_index);
        buffer_write(b, buffer_f32, u.image_index);
        buffer_write(b, buffer_f32, u.image_xscale);
        buffer_write(b, buffer_u8, (u.visible && u.image_alpha > 0) ? 1 : 0);
    }
    mp_msg_send(0, 0);
}

function mp_team_on(from, buf)
{
    if (from != 1 || mp_is_host()) exit;
    var rm = buffer_read(buf, buffer_u16);
    var seq = buffer_read(buf, buffer_u16);
    var scene = buffer_read(buf, buffer_u8);
    var n = buffer_read(buf, buffer_u8);
    var list = [];
    for (var i = 0; i < n; i++)
    {
        var e = {};
        e.ch = buffer_read(buf, buffer_u8);
        e.x = buffer_read(buf, buffer_f32);
        e.y = buffer_read(buf, buffer_f32);
        e.spr = buffer_read(buf, buffer_s16);
        e.img = buffer_read(buf, buffer_f32);
        e.xs = buffer_read(buf, buffer_f32);
        e.vis = buffer_read(buf, buffer_u8);
        array_push(list, e);
    }
    mp_team_take(rm, seq, scene, list, current_time);
}

/// A sample set from the host (testable without a buffer). Older / repeated sets are dropped; another room
/// starts over.
function mp_team_take(rm, seq, scene, list, now)
{
    if (rm != global.mp_team_room) { ds_map_clear(global.mp_team_buf); global.mp_team_room = rm; global.mp_team_last = -1; }
    if (seq <= global.mp_team_last && global.mp_team_last - seq < 30000) return false;
    global.mp_team_last = seq;
    global.mp_team_scene = (scene != 0);
    for (var i = 0; i < array_length(list); i++)
    {
        var e = list[i];
        var a = ds_map_find_value(global.mp_team_buf, e.ch);
        if (is_undefined(a)) { a = []; ds_map_replace(global.mp_team_buf, e.ch, a); }
        array_push(a, { x: e.x, y: e.y, spr: e.spr, img: e.img, xs: e.xs, vis: e.vis, t: now });
        if (array_length(a) > 6) array_delete(a, 0, 1);
        ds_map_replace(global.mp_team_buf, e.ch, a);
    }
    return true;
}

/// Where the host's follower of character ch is to be drawn now: { x, y, spr, img, xs, vis } or undefined
/// (nothing recent). 120 ms behind the newest sample, interpolated; a jump over 80 px between two samples is
/// not interpolated (the later sample is taken).
function mp_team_pos(ch, now)
{
    var a = ds_map_find_value(global.mp_team_buf, ch);
    if (is_undefined(a) || array_length(a) == 0) return undefined;
    var last = a[array_length(a) - 1];
    if (now - last.t > 600) return undefined;
    var rt = now - 120;
    if (rt >= last.t || array_length(a) == 1) return last;
    for (var i = array_length(a) - 1; i > 0; i--)
    {
        var s1 = a[i], s0 = a[i - 1];
        if (rt >= s0.t && rt <= s1.t)
        {
            if (point_distance(s0.x, s0.y, s1.x, s1.y) > 80) return s1;
            var k = (s1.t == s0.t) ? 1 : (rt - s0.t) / (s1.t - s0.t);
            return { x: lerp(s0.x, s1.x, k), y: lerp(s0.y, s1.y, k), spr: s0.spr, img: s0.img, xs: s0.xs, vis: s0.vis };
        }
    }
    return a[0];
}

/// Draw Begin (obj_mp_net): show the host's followers in this game (after this game's own follower code).
function mp_team_apply()
{
    if (!mp_active() || mp_is_host() || mp_in_battle()) exit;
    // The Kris player's own game keeps its own followers: they trail Kris with no network delay, along the same
    // path the host's copy follows (the host's followers trail Kris's network position - milestone 34). Showing
    // the host's copy there would put Kris's network round trip plus the 120 ms buffer between Kris and Ralsei.
    if (mp_owner_of(1) == global.mp_local_id) exit;
    if (global.mp_team_room != room || global.mp_team_scene || mp_ev_busy()) exit;
    var now = current_time;
    with (obj_caterpillarchara)
    {
        if (!variable_instance_exists(id, "mp_char") || mp_char == 0 || mp_owner_of(mp_char) != 0) continue;
        var p = mp_team_pos(mp_char, now);
        if (is_undefined(p)) continue;
        x = p.x; y = p.y;
        if (p.spr >= 0 && sprite_exists(p.spr)) sprite_index = p.spr;
        image_index = p.img;
        image_xscale = p.xs;
        global.mp_team_applied += 1;
    }
}
