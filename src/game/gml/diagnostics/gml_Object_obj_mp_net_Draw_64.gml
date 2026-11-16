/// obj_mp_net — Draw GUI (event 64)
/// Two independent overlays, both sized relative to the current GUI dimensions so
/// they do NOT depend on the GUI scale / window size:
///   - diagnostics HUD  (F3, hidden by default)
///   - lobby menu        (F2, hidden by default)
/// Neither touches DELTARUNE's own menus; when both are closed the game is unchanged.
if (!global.mp_enabled) exit;

var gw = display_get_gui_width();
var gh = display_get_gui_height();
if (gh <= 0) gh = 480;
var s  = gh / 480;        // 1.0 at DELTARUNE's native 640x480 GUI; scales with screen

draw_set_halign(fa_left);
draw_set_valign(fa_top);

// ---------------- diagnostics HUD (F3) ----------------
if (global.mp_hud_visible) {
    var m  = 8 * s;
    var lh = 14 * s;
    var n  = ds_map_size(global.mp_remotes);
    draw_set_color(c_black); draw_set_alpha(0.75);
    draw_rectangle(m, m, m + (190 * s), m + (52 * s), false);
    draw_set_alpha(1);
    draw_set_color(c_lime);
    draw_text_transformed(m + (6 * s), m + (4 * s),            "DeltaCoop PoC", s, s, 0);
    draw_set_color(c_white);
    draw_text_transformed(m + (6 * s), m + (4 * s) + lh,       "local id: " + string(global.mp_local_id), s, s, 0);
    draw_text_transformed(m + (6 * s), m + (4 * s) + (lh * 2), "remotes : " + string(n) + "   port " + string(global.mp_game_port), s, s, 0);
    draw_text_transformed(m + (6 * s), m + (4 * s) + (lh * 3), "(F3 hides)", s, s, 0);
}

// ---------------- lobby menu (F2) ----------------
if (global.mp_menu_open) {
    var pw = 360 * s;
    var ph = (global.mp_role == 1) ? (400 * s) : (230 * s);
    var px = (gw * 0.5) - (pw * 0.5);
    var py = 36 * s;
    var lh2 = 16 * s;
    var tx = px + (12 * s);
    var ty = py + (10 * s);

    draw_set_color(c_black); draw_set_alpha(0.85);
    draw_rectangle(px, py, px + pw, py + ph, false);
    draw_set_alpha(1);
    draw_set_color(c_white);
    draw_rectangle(px, py, px + pw, py + ph, true);

    var phase_txt = "idle";
    if (global.mp_phase == 1) phase_txt = "creating lobby...";
    else if (global.mp_phase == 2) phase_txt = "hosting - waiting for a player";
    else if (global.mp_phase == 3) phase_txt = "joining...";
    else if (global.mp_phase == 4) phase_txt = "connected";

    draw_set_color(c_lime);
    draw_text_transformed(tx, ty, "DeltaCoop - Lobby", s, s, 0); ty += lh2;
    draw_set_color(c_white);
    draw_text_transformed(tx, ty, "you: " + string(global.mp_self_name) + "   status: " + phase_txt, s, s, 0); ty += lh2;

    if (global.mp_role == 0) {
        draw_text_transformed(tx, ty, "[H] Host a game", s, s, 0); ty += lh2;
        draw_text_transformed(tx, ty, "[J] Join - paste the host's id (Ctrl+V'd into clipboard)", s, s, 0); ty += lh2;
    } else if (global.mp_role == 1) {
        draw_set_color(c_yellow);
        draw_text_transformed(tx, ty, "lobby id: " + string(global.mp_lobby_id), s, s, 0); ty += lh2;
        draw_set_color(c_white);
        draw_text_transformed(tx, ty, "[C] copy id again    [R] toggle ready (now: " + ((global.mp_self_ready != 0) ? "YES" : "no") + ")", s, s, 0); ty += lh2;
    } else {
        draw_text_transformed(tx, ty, "[R] toggle ready (now: " + ((global.mp_self_ready != 0) ? "YES" : "no") + ")", s, s, 0); ty += lh2;
    }

    ty += 6 * s;
    draw_set_color(c_aqua);
    draw_text_transformed(tx, ty, "Players:", s, s, 0); ty += lh2;
    draw_set_color(c_white);
    var plist = global.mp_players;
    for (var i = 0; i < array_length(plist); i++) {
        var pl = plist[i];
        var mark = (pl.ready != 0) ? "[READY]" : "[    ]";
        var onl  = (pl.online != 0) ? "" : " (offline)";
        var nm   = (string(pl.name) == "") ? "player" : string(pl.name);
        draw_text_transformed(tx, ty, mark + "  P" + string(pl.pid) + "  " + nm + onl, s, s, 0);
        ty += lh2;
    }

    // Host: friends you can invite (press the number key). No Steam overlay needed.
    if (global.mp_role == 1) {
        ty += 4 * s;
        draw_set_color(c_orange);
        draw_text_transformed(tx, ty, "Invite a friend (press its number):", s, s, 0); ty += lh2;
        draw_set_color(c_white);
        var flist = global.mp_friends;
        var fn = min(array_length(flist), 9);
        if (fn == 0) { draw_text_transformed(tx, ty, "  (no online friends found)", s, s, 0); ty += lh2; }
        for (var i = 0; i < fn; i++) {
            draw_text_transformed(tx, ty, string(i + 1) + ") " + string(flist[i].name), s, s, 0);
            ty += lh2;
        }
    }

    ty = py + ph - (lh2 * 2);
    draw_set_color(c_gray);
    if (string(global.mp_status_msg) != "") draw_text_transformed(tx, ty, global.mp_status_msg, s, s, 0);
    ty += lh2;
    draw_text_transformed(tx, ty, "[F2] close", s, s, 0);
}

draw_set_color(c_white);
draw_set_alpha(1);
