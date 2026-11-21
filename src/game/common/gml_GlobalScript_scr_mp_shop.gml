/// DeltaCoop — stores in a session: only KRIS shops (brief "multiplayer improvements", task 2).
///
/// A store is either a whole room run by one object (obj_shop1, obj_shop2, chapter 2's Spamton / Swatch /
/// music shops, chapter 5's shop) or a vending machine the player checks in the overworld
/// (obj_shop_vending and its kinds, chapters 3-5). Before this, a store room has no player object, so the
/// pre-game rule applied there: the HOST's keys were replayed into every game's store, and every game
/// bought for itself.
/// Rules now:
///   * The SHOPPER is the Kris player (the host while Kris's game does not respond, or when nobody plays
///     Kris) - the same authority as the shared dialogue (mp_dlg_authority).
///   * Only the shopper's store takes keys. In everybody else's game the store is shown but frozen (their
///     keys do nothing in it) with a note; nothing is replayed into it, so a purchase happens in ONE game.
///   * The purchase itself (money, items, equipment) reaches the others through the shared world: those
///     values are compare-and-swap changes the host accepts or refuses as a whole (scr_mp_world).
///   * Vending machines: another player checking one is refused ("Only Kris can shop here").
///   * Leaving a store room: the shopper's room change is followed by everybody (room follow).
/// Milestone 40 (playtest 2026-11-21, 07:01: the host saw the store's goodbye text, the guest still its welcome
/// menu): every game shows the SAME store - text, menus, choices, cursor, its goodbye:
///   * the shopper's presses in the store are sent through the host (game message 65 SHOP-IN: origin, number,
///     frame gap, keys, room) and replayed into every other game's store at the shopper's pace - the store's own
///     code then shows the same text and choices (as the host's presses are replayed into intros, pre-game);
///   * a mirrored store is a SANDBOX: what it buys or sells is undone after every frame's Draw (every store of
///     chapters 1-5 buys and sells in its Draw event) - money and items come only from the shopper's purchase,
///     through the shared world; incoming shared values update the sandbox, so nothing is bought twice and no
///     guest-side change reaches the host;
///   * leaving: a game that mirrors a store leaves by the store's own exit (its replayed goodbye), the room
///     follow waits for that (at most 10 s after the shopper left).
/// Outside a session nothing here does anything (single player unchanged).

function mp_shop_init()
{
    // whole-room stores (their controller exists while the store is open); mods add theirs with mp_shop_allow
    global.mp_shop_rooms = ["obj_shop1", "obj_shop2", "obj_shop_ch2_swatch", "obj_shop_ch2_spamton", "obj_shop_ch2_music",
                            "obj_shop_music", "obj_shop_ch5"];
    // stores in the overworld that open when checked (open while is_interacting)
    global.mp_shop_checks = ["obj_shop_vending"];
    global.mp_shop_refused_t = -100000;
    global.mp_shop_was = false;
    // milestone 40: the shopper's presses, replayed into the other games' stores
    global.mp_shop_seq = 0;                    // shopper: presses sent
    global.mp_shop_gap = 0;                    // frames since our last press (shopper) / last replayed one (mirror)
    global.mp_shop_q = [];                     // mirror: [{ origin, seq, gap, mask, rm }]
    global.mp_shop_last = ds_map_create();     // mirror: origin -> newest seq taken (repeats / old ones dropped)
    global.mp_shop_in_t = -100000;             // mirror: when the last press arrived
    global.mp_shop_left_t = -1;                // mirror: when the shopper left the store room (follow waits)
    global.mp_sbx = { on: false, vals: [] };   // mirror: the sandbox's shared values
}

function mp_shop_allow(object_name) { array_push(global.mp_shop_rooms, object_name); }

function mp_shop_obj(name)
{
    var o = asset_get_index(name);
    if (o < 0 || asset_get_type(name) != asset_object) return -1;
    return o;
}

/// Is a store open in this game?
function mp_shop_open()
{
    var n = global.mp_shop_rooms;
    for (var i = 0; i < array_length(n); i++) { var o = mp_shop_obj(n[i]); if (o >= 0 && instance_exists(o)) return true; }
    n = global.mp_shop_checks;
    var open = false;
    for (var i = 0; i < array_length(n); i++)
    {
        var o = mp_shop_obj(n[i]);
        if (o >= 0) with (o) if (variable_instance_exists(id, "is_interacting") && is_interacting) open = true;
    }
    return open;
}

/// Who shops for the party (pid).
function mp_shopper() { return mp_dlg_authority(); }

/// May THIS game's player use a store? (Always outside a session.)
function mp_shop_mine() { return !mp_active() || mp_shopper() == global.mp_local_id; }

/// Is `inst` a store that opens when checked?
function mp_shop_is_check(inst)
{
    if (!instance_exists(inst)) return false;
    var n = global.mp_shop_checks;
    for (var i = 0; i < array_length(n); i++)
    {
        var o = mp_shop_obj(n[i]);
        if (o >= 0 && (inst.object_index == o || object_is_ancestor(inst.object_index, o))) return true;
    }
    return false;
}

/// scr_interact (hook): refuse checking a store for a player who is not the shopper.
function mp_shop_refuse_do(inst)
{
    if (!mp_active() || mp_shop_mine() || !mp_shop_is_check(inst)) return false;
    if (current_time - global.mp_shop_refused_t > 1500)
    {
        global.mp_shop_refused_t = current_time;
        mp_toast_show("Only Kris can shop here");
        mp_log("store: " + object_get_name(inst.object_index) + " refused - P" + string(mp_shopper()) + " shops for the party");
    }
    return true;
}

/// Input gate (before the pre-game rule): true when the store took this frame's keys.
///  - not the shopper: every key is taken away (the store stays frozen in this game);
///  - the shopper in a store ROOM: its keys are its own (no pre-game replay of the host's keys).
function mp_shop_gate()
{
    var open = mp_active() && mp_shop_open();
    if (open != global.mp_shop_was)
    {
        global.mp_shop_was = open;
        if (open) mp_log("store open here - " + (mp_shop_mine() ? "we shop for the party" : "P" + string(mp_shopper()) + " shops, ours is frozen"));
    }
    var room_store = open && mp_shop_room_open();
    // the sandbox runs while our store mirrors the shopper's
    var mirror = room_store && !mp_shop_mine();
    if (mirror && !global.mp_sbx.on) mp_sbx_begin();
    if (!mirror && global.mp_sbx.on) mp_sbx_end();
    if (!open) { global.mp_shop_gap = 0; return false; }
    if (!mp_shop_mine())
    {
        for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
        if (room_store) mp_shop_replay();
        return true;
    }
    if (room_store) mp_shop_send_presses();
    return mp_pre_active();
}

/// Is a whole-room store open (the kind that is mirrored)? Vending machines are refused to others instead.
function mp_shop_room_open()
{
    var n = global.mp_shop_rooms;
    for (var i = 0; i < array_length(n); i++) { var o = mp_shop_obj(n[i]); if (o >= 0 && instance_exists(o)) return true; }
    return false;
}

/// Shopper: this frame's presses (if any) go to the host (the host sends them on to everybody).
function mp_shop_send_presses()
{
    global.mp_shop_gap += 1;
    var mask = 0;
    for (var i = 0; i < 10; i++) if (global.input_pressed[i]) mask |= (1 << i);
    if (mask == 0) exit;
    global.mp_shop_seq = (global.mp_shop_seq mod 65000) + 1;
    var b = mp_msg_begin(65);
    buffer_write(b, buffer_u8, global.mp_local_id);
    buffer_write(b, buffer_u16, global.mp_shop_seq);
    buffer_write(b, buffer_u8, min(global.mp_shop_gap, 255));
    buffer_write(b, buffer_u16, mask);
    buffer_write(b, buffer_u16, room);
    mp_msg_send(1, mp_is_host() ? 0 : 255);
    global.mp_shop_gap = 0;
}

/// SHOP-IN arrives. The host takes presses only from the shopper and sends them on; everybody else takes them
/// from the host only. Repeated or older numbers are dropped; never more than 600 waiting.
function mp_shop_on_in(from, buf)
{
    var e = {};
    e.origin = buffer_read(buf, buffer_u8);
    e.seq = buffer_read(buf, buffer_u16);
    e.gap = buffer_read(buf, buffer_u8);
    e.mask = buffer_read(buf, buffer_u16);
    e.rm = buffer_read(buf, buffer_u16);
    mp_shop_take_in(from, e);
}

function mp_shop_take_in(from, e)
{
    if (!mp_active() || e.origin == global.mp_local_id) return false;
    if (mp_is_host())
    {
        if (from != e.origin || e.origin != mp_shopper()) { mp_log("store: P" + string(from) + "'s keys dropped (P" + string(mp_shopper()) + " shops)"); return false; }
        var b = mp_msg_begin(65);                                  // to everybody else (the shopper ignores its own)
        buffer_write(b, buffer_u8, e.origin);
        buffer_write(b, buffer_u16, e.seq);
        buffer_write(b, buffer_u8, e.gap);
        buffer_write(b, buffer_u16, e.mask);
        buffer_write(b, buffer_u16, e.rm);
        mp_msg_send(1, 0);
    }
    else if (from != 1) return false;
    var last = ds_map_find_value(global.mp_shop_last, e.origin);
    if (!is_undefined(last) && e.seq <= last && last - e.seq < 30000) return false;
    ds_map_replace(global.mp_shop_last, e.origin, e.seq);
    if (array_length(global.mp_shop_q) > 600) array_delete(global.mp_shop_q, 0, 1);
    array_push(global.mp_shop_q, e);
    global.mp_shop_in_t = current_time;
    return true;
}

/// Mirror, every frame the store is open: the shopper's next press, after the same number of frames.
function mp_shop_replay()
{
    global.mp_shop_gap += 1;
    var q = global.mp_shop_q;
    while (array_length(q) > 0 && q[0].rm != room) array_delete(q, 0, 1);      // presses of another store room
    if (array_length(q) == 0) exit;
    var e = q[0];
    if (global.mp_shop_gap < e.gap) exit;
    for (var i = 0; i < 10; i++) if (e.mask & (1 << i)) { global.input_pressed[i] = 1; global.input_held[i] = 1; }
    array_delete(q, 0, 1);
    global.mp_shop_gap = 0;
}

/// Room follow: a game that mirrors a store leaves by the store's own exit - its replayed presses (the goodbye)
/// first. Waits while presses for this store are queued or arrived in the last 2 s; never longer than 10 s after
/// the shopper left.
function mp_shop_follow_wait()
{
    if (!mp_active() || !global.mp_sbx.on) { global.mp_shop_left_t = -1; return false; }
    if (global.mp_shop_left_t < 0) global.mp_shop_left_t = current_time;
    if (current_time - global.mp_shop_left_t > 10000) return false;
    var q = global.mp_shop_q;
    for (var i = 0; i < array_length(q); i++) if (q[i].rm == room) return true;
    return current_time - global.mp_shop_in_t < 2000;
}

// ---------------------------------------------------------------- the sandbox of a mirrored store

/// The shared values a store can change: the compare-and-swap family (money, items, equipment) - copies.
function mp_sbx_copy(tid)
{
    var e = global.mp_track[tid];
    if (!variable_global_exists(e.name)) return undefined;
    var v = variable_global_get(e.name);
    return is_array(v) ? mp_array_copy_all(v) : v;
}

function mp_array_copy_all(a)
{
    var out = array_create(array_length(a));
    for (var i = 0; i < array_length(a); i++) out[i] = is_array(a[i]) ? mp_array_copy_all(a[i]) : a[i];
    return out;
}

function mp_sbx_begin()
{
    var vals = [];
    for (var tid = 0; tid < array_length(global.mp_track); tid++)
        if (global.mp_cas[tid]) array_push(vals, { tid: tid, val: mp_sbx_copy(tid) });
    global.mp_sbx = { on: true, vals: vals };
    mp_log("store: mirroring P" + string(mp_shopper()) + "'s store (what it buys here is undone; purchases come from the shared world)");
}

function mp_sbx_end()
{
    mp_sbx_restore();
    global.mp_sbx = { on: false, vals: [] };
    global.mp_shop_q = [];
    global.mp_shop_left_t = -1;
}

/// After every frame's Draw (and before the shared-world scan): our store's purchases are undone.
function mp_sbx_restore()
{
    if (!global.mp_sbx.on) exit;
    var v = global.mp_sbx.vals;
    for (var k = 0; k < array_length(v); k++)
    {
        if (is_undefined(v[k].val)) continue;
        var e = global.mp_track[v[k].tid];
        variable_global_set(e.name, is_array(v[k].val) ? mp_array_copy_all(v[k].val) : v[k].val);
    }
}

/// A shared value arrived from the host / the shopper (mp_world_apply, a snapshot): the sandbox keeps it.
function mp_sbx_took(tid)
{
    if (!global.mp_sbx.on) exit;
    var v = global.mp_sbx.vals;
    for (var k = 0; k < array_length(v); k++) if (v[k].tid == tid) v[k].val = mp_sbx_copy(tid);
}

function mp_sbx_took_all()
{
    if (!global.mp_sbx.on) exit;
    var v = global.mp_sbx.vals;
    for (var k = 0; k < array_length(v); k++) v[k].val = mp_sbx_copy(v[k].tid);
}

/// GUI: the note for players whose store is frozen.
function mp_shop_draw_gui(s)
{
    if (!mp_active() || mp_shop_mine() || !mp_shop_open()) exit;
    var gw = display_get_gui_width();
    var gh = display_get_gui_height();
    draw_set_halign(fa_center);
    mp_ui_text(gw * 0.5, gh - (22 * s), mp_char_name(1) + " is shopping for the party (" + mp_player_name(mp_shopper()) + ")", s * 0.5, c_yellow);
    draw_set_halign(fa_left);
}

function mp_shop_refuse(inst)
{
    try { return mp_shop_refuse_do(inst); }
    catch (e) { mp_error("mp_shop_refuse", e); return false; }
}
