/// DeltaCoop — in-game session panel (F2), debug HUD (F3), toasts.
/// The pre-game lobby lives in the chapter-select screen (src/game/launcher); this
/// panel is the in-chapter view of the same lobby: it shows who plays whom and lets
/// you host/join/pick when the game was started without going through the lobby.
/// It never touches DELTARUNE's own menus and is closed by default.

function mp_ui_key(ch)
{
    return keyboard_check_pressed(ord(ch));
}

function mp_ui_step()
{
    if (keyboard_check_pressed(vk_f3)) global.mp_hud_visible = !global.mp_hud_visible;
    if (keyboard_check_pressed(vk_f2)) global.mp_menu_open = !global.mp_menu_open;

    var l = global.mp_lobby;
    // A lobby created from inside a chapter plays "the game the host is in right now".
    if (l.role == 1 && l.phase == 2 && l.chapter == 0)
        mp_lobby_config(global.mp_chapter, -1, mp_chars_mask(), mp_party_mask(), 0, "Current game");

    if (!global.mp_menu_open) exit;
    if (l.role == 0)
    {
        if (mp_ui_key("H")) mp_lobby_create();
        if (mp_ui_key("J"))
        {
            if (clipboard_has_text()) mp_lobby_join(clipboard_get_text());
            else mp_toast_show("Clipboard is empty - copy the host's lobby id first");
        }
        exit;
    }
    if (mp_ui_key("L")) mp_lobby_leave();
    if (mp_ui_key("K") && l.id != "") { clipboard_set_text(l.id); mp_toast_show("Lobby id copied"); }
    if (!l.started)
    {
        for (var c = 0; c <= 4; c++)
            if (mp_ui_key(string(c))) mp_lobby_pick(c);
        if (mp_ui_key("R"))
        {
            var me = mp_member(l.self);
            if (!is_undefined(me)) mp_lobby_ready(me.ready ? 0 : 1);
        }
        if (l.role == 1 && mp_ui_key("S")) mp_lobby_start();
        if (l.role == 1 && mp_ui_key("E"))
            mp_lobby_config(l.chapter, l.slot, l.charmask, l.partymask, l.kris_equip ? 0 : 1, l.label);
    }
}

/// Characters that are in the party right now (bit c = character c).
function mp_party_mask()
{
    var m = 2;
    if (variable_global_exists("char") && is_array(global.char))
        for (var i = 0; i < array_length(global.char); i++)
            if (is_real(global.char[i]) && global.char[i] >= 1 && global.char[i] <= 4) m |= (1 << global.char[i]);
    return m;
}

function mp_ui_text(x, y, s, k, col)
{
    draw_set_color(c_black);
    draw_text_transformed(x + k, y + k, s, k, k, 0);
    draw_set_color(col);
    draw_text_transformed(x, y, s, k, k, 0);
}

function mp_draw_gui()
{
    var gw = display_get_gui_width();
    var gh = display_get_gui_height();
    if (gh <= 0) gh = 480;
    var s = gh / 480;                                   // independent of the GUI scale
    var k = s * 0.5;
    scr_84_set_draw_font("main");
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    var l = global.mp_lobby;

    if (global.mp_toast_timer > 0)
    {
        draw_set_halign(fa_center);
        draw_set_alpha(min(1, global.mp_toast_timer / 20));
        mp_ui_text(gw * 0.5, 14 * s, global.mp_toast, k, c_yellow);
        draw_set_alpha(1);
        draw_set_halign(fa_left);
    }

    if (mp_active() && !global.mp_world_ready)
    {
        draw_set_halign(fa_center);
        mp_ui_text(gw * 0.5, gh - (40 * s), "Waiting for the host's game...", k, c_white);
        draw_set_halign(fa_left);
    }

    if (global.mp_hud_visible)
    {
        var y0 = 6 * s;
        draw_set_color(c_black); draw_set_alpha(0.7);
        draw_rectangle(4 * s, 4 * s, 250 * s, 58 * s, false);
        draw_set_alpha(1);
        mp_ui_text(8 * s, y0, "DeltaCoop " + global.mp_version + (global.mp_linked ? "" : "  (no sidecar)"), k, c_lime);
        mp_ui_text(8 * s, y0 + (12 * s), "P" + string(global.mp_local_id) + " " + mp_char_name(mp_my_char()) + "  room " + string(room) + "  remotes " + string(ds_map_size(global.mp_remotes)), k, c_white);
        mp_ui_text(8 * s, y0 + (24 * s), "plot " + string(global.plot) + "  out " + string(array_length(global.mp_out)) + "  ready " + string(global.mp_world_ready), k, c_white);
        mp_ui_text(8 * s, y0 + (36 * s), "phase " + string(l.phase) + " " + l.backend + "  " + l.status, k, c_ltgray);
    }

    if (!global.mp_menu_open) { draw_set_color(c_white); exit; }

    var pw = 380 * s;
    var ph = 250 * s;
    var px = (gw - pw) * 0.5;
    var py = 40 * s;
    var tx = px + (14 * s);
    var ty = py + (10 * s);
    var lh = 15 * s;
    draw_set_color(c_black); draw_set_alpha(0.9);
    draw_rectangle(px, py, px + pw, py + ph, false);
    draw_set_alpha(1); draw_set_color(c_white);
    draw_rectangle(px, py, px + pw, py + ph, true);
    draw_rectangle(px + (2 * s), py + (2 * s), px + pw - (2 * s), py + ph - (2 * s), true);

    mp_ui_text(tx, ty, "MULTIPLAYER", s * 0.75, c_white); ty += lh * 1.6;
    if (!global.mp_linked)
    {
        mp_ui_text(tx, ty, "The DeltaCoop helper is not running.", k, c_orange); ty += lh;
        mp_ui_text(tx, ty, "Start the game with the DeltaCoop launcher.", k, c_ltgray);
        draw_set_color(c_white);
        exit;
    }
    var phase_txt = "Not in a lobby";
    if (l.phase == 1) phase_txt = "Creating lobby...";
    else if (l.phase == 2) phase_txt = l.started ? "Hosting - in game" : "Hosting - waiting for players";
    else if (l.phase == 3) phase_txt = "Joining...";
    else if (l.phase == 4) phase_txt = l.started ? "Connected - in game" : "Connected";
    else if (l.phase == 5) phase_txt = "Lost the host - retrying";
    mp_ui_text(tx, ty, phase_txt, k, c_yellow); ty += lh;
    if (l.status != "") { mp_ui_text(tx, ty, l.status, k, c_orange); ty += lh; }

    if (l.role == 0)
    {
        ty += lh * 0.5;
        mp_ui_text(tx, ty, "[H] Host a game", k, c_white); ty += lh;
        mp_ui_text(tx, ty, "[J] Join (lobby id from the clipboard)", k, c_white); ty += lh;
    }
    else
    {
        if (l.role == 1 && l.id != "") { mp_ui_text(tx, ty, "Lobby id: " + l.id + "   [K] copy", k, c_white); ty += lh; }
        ty += lh * 0.4;
        // Four character slots.
        for (var c = 1; c <= 4; c++)
        {
            var owner = mp_owner_of(c);
            var avail = (l.charmask & (1 << c)) != 0;
            var line = "[" + string(c) + "] " + mp_char_name(c);
            var col = c_white;
            if (!avail) { line += "   (not in this chapter)"; col = c_dkgray; }
            else if (owner == 0) { line += "   - free -"; col = c_ltgray; }
            else
            {
                var m = mp_member(owner);
                line += "   " + mp_player_name(owner) + (m.ready || owner == 1 ? "   READY" : "");
                col = (owner == l.self) ? c_yellow : c_white;
            }
            if (avail && (l.partymask & (1 << c)) == 0) line += "  (joins later)";
            mp_ui_text(tx, ty, line, k, col); ty += lh;
        }
        // Players without a character.
        var mm = l.members;
        for (var i = 0; i < array_length(mm); i++)
            if (mm[i].char == 0) { mp_ui_text(tx, ty, "     " + mp_player_name(mm[i].pid) + "   choosing...", k, c_orange); ty += lh; }
        ty += lh * 0.4;
        if (!l.started)
        {
            mp_ui_text(tx, ty, "[1-4] choose   [0] none   [R] ready" + (l.role == 1 ? "   [S] start" : ""), k, c_ltgray); ty += lh;
            if (l.role == 1) { mp_ui_text(tx, ty, "[E] Kris may change equipment: " + (l.kris_equip ? "YES" : "no"), k, c_ltgray); ty += lh; }
        }
        mp_ui_text(tx, ty, "[L] leave", k, c_ltgray); ty += lh;
    }
    mp_ui_text(tx, py + ph - lh - (4 * s), "[F2] close", k, c_gray);
    draw_set_color(c_white);
}
