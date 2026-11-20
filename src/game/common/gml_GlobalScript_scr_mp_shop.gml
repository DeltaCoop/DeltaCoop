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
    if (!open) return false;
    if (!mp_shop_mine())
    {
        for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
        return true;
    }
    return mp_pre_active();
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
