/// DeltaCoop — F3 debug overlay and key combinations (brief "multiplayer improvements", task 4).
///
///   F3          toggle the debug information (on release, when no combination was used while it was held)
///   F3 + Q      list of the combinations
///   F3 + B      hitboxes of the players, followers and NPCs
///   F3 + N      noclip for the local player (only this game's own player; others see it move as usual)
///   F3 + H      labels over players, props and NPCs
///   F3 + P      warp the local player to Kris
///   F3 + O      Omega-Warp: the HOST brings every player to Kris's room and position, with its world state
///
/// Information shown is measured or read, never made up: what the helper (sidecar) does not report, or what
/// the Steam API in use does not expose (the relay's location: classic ISteamNetworking P2P), reads "N/A".
/// Warps are refused during scenes, text, battles, menus and the pre-game; they need a Kris that exists, is
/// present and has reported a position in a valid room within 2 s; repeated presses within 2 s (P) or 5 s (O)
/// are ignored; the Omega-Warp is decided and numbered by the host (repeated / old messages do nothing).
/// Nothing here changes a game where no key is pressed. Game messages: 62 OMEGA-REQ (player -> host),
/// 63 OMEGA (host -> all). Sidecar -> game: 0x89 DIAG (once a second: RTT, backend, our id, the links).

function mp_debug_init()
{
    global.mp_f3 = { overlay: false, help: false, hit: false, noclip: false, tags: false };
    global.mp_f3_combo = false;          // a combination was used while F3 was held (no toggle on release)
    global.mp_f3_down = false;
    global.mp_diag = undefined;          // { rtt, backend, id, peers: [[pid, link]], t }
    global.mp_warp_t = -100000;          // last F3+P
    global.mp_omega_req_t = -100000;     // last F3+O request
    global.mp_omega_hseq = 0;            // host: Omega-Warps sent
    global.mp_omega_ht = -100000;
    global.mp_omega_seen = 0;            // the last Omega-Warp applied here
    global.mp_omega_pending = undefined; // { seq, rm, x, y, dark, facing, t } waiting for this game to be free
    global.mp_tps_n = 0;                 // steps counted this second
    global.mp_tps_t = current_time;
    global.mp_tps = 0;
}

// ---------------------------------------------------------------- helper data

/// 0x89 from the sidecar.
function mp_diag_on(buf)
{
    var d = {};
    d.rtt = buffer_read(buf, buffer_s32);
    d.backend = buffer_read(buf, buffer_string);
    d.id = buffer_read(buf, buffer_string);
    var n = buffer_read(buf, buffer_u8);
    d.peers = [];
    for (var i = 0; i < n; i++) { var pid = buffer_read(buf, buffer_u8); array_push(d.peers, [pid, buffer_read(buf, buffer_string)]); }
    d.t = current_time;
    global.mp_diag = d;
}

/// The helper's report, if it is recent (else undefined: everything from it reads N/A).
function mp_diag_fresh()
{
    var d = global.mp_diag;
    if (is_undefined(d) || current_time - d.t > 3000) return undefined;
    return d;
}

function mp_diag_rtt_text()
{
    var d = mp_diag_fresh();
    if (is_undefined(d) || d.rtt < 0) return "N/A";
    return string(d.rtt) + " ms";
}

// ---------------------------------------------------------------- keys

/// Begin Step (input gate, before everything else): F3 and its combinations. The combination keys are taken
/// from the game while F3 is held.
function mp_debug_input()
{
    global.mp_tps_n += 1;
    if (current_time - global.mp_tps_t >= 1000) { global.mp_tps = global.mp_tps_n; global.mp_tps_n = 0; global.mp_tps_t = current_time; }
    var down = keyboard_check(vk_f3);
    if (down)
    {
        if (!global.mp_f3_down) global.mp_f3_combo = false;
        var keys = ["Q", "B", "N", "H", "P", "O"];
        for (var i = 0; i < array_length(keys); i++)
            if (keyboard_check_pressed(ord(keys[i]))) { global.mp_f3_combo = true; mp_debug_combo(keys[i]); }
    }
    else if (global.mp_f3_down && !global.mp_f3_combo)
    {
        global.mp_f3.overlay = !global.mp_f3.overlay;
    }
    global.mp_f3_down = down;
    if (global.mp_f3.noclip) mp_noclip_step();
}

function mp_debug_combo(k)
{
    var f = global.mp_f3;
    switch (k)
    {
        case "Q": f.help = !f.help; break;
        case "B": f.hit = !f.hit; mp_toast_show("Hitboxes: " + (f.hit ? "shown" : "hidden")); break;
        case "N":
            f.noclip = !f.noclip;
            mp_toast_show("Noclip: " + (f.noclip ? "ON (this game's player only)" : "off"));
            mp_log("F3: noclip " + (f.noclip ? "on" : "off"));
            break;
        case "H": f.tags = !f.tags; mp_toast_show("Labels: " + (f.tags ? "shown" : "hidden")); break;
        case "P": mp_warp_to_kris(); break;
        case "O": mp_omega_request(); break;
    }
}

// ---------------------------------------------------------------- noclip

/// Is this game's F3 noclip on (and moving the player now)?
function mp_noclip_on()
{
    return variable_global_exists("mp_f3") && global.mp_f3.noclip;
}

/// The local player walks through walls: the game gets no direction keys (so its own movement and wall checks
/// do nothing) and we move the player ourselves. Only while the player is free to walk (no text, scene, menu,
/// battle). The position is still this game's own player's - sent to the others as always.
function mp_noclip_step()
{
    if (!instance_exists(obj_mainchara) || mp_in_battle()) exit;
    if (!variable_global_exists("interact") || global.interact != 0) exit;
    var dx = (global.input_held[1] ? 1 : 0) - (global.input_held[3] ? 1 : 0);
    var dy = (global.input_held[0] ? 1 : 0) - (global.input_held[2] ? 1 : 0);
    for (var i = 0; i < 4; i++) { global.input_held[i] = 0; global.input_pressed[i] = 0; }
    var spd = (variable_global_exists("darkzone") && global.darkzone == 1) ? 6 : 3;
    if (global.input_held[5]) spd *= 2;                 // X / Shift: run
    obj_mainchara.x += dx * spd;
    obj_mainchara.y += dy * spd;
    if (dy > 0) global.facing = 0; else if (dy < 0) global.facing = 2;
    if (dx > 0) global.facing = 1; else if (dx < 0) global.facing = 3;
}

// ---------------------------------------------------------------- warps

/// Why a warp may not happen now in THIS game ("" = it may).
function mp_warp_blocked()
{
    if (!mp_active()) return "not in a multiplayer game";
    if (!instance_exists(obj_mainchara) || mp_pre_active()) return "no player yet";
    if (mp_in_battle()) return "in a battle";
    if (mp_ev_busy()) return "a scene is playing";
    if (mp_dlg_any_text() || instance_exists(obj_dialoguer)) return "text is on screen";
    if (!variable_global_exists("interact") || global.interact != 0) return "busy (menu or event)";
    if (global.mp_ex_transit || !is_undefined(global.mp_follow)) return "already moving to another room";
    return "";
}

/// Where Kris is: { pid, rm, x, y } or a refusal text.
function mp_kris_where()
{
    var k = mp_owner_of(1);
    if (k == 0) return "nobody plays Kris";
    if (!mp_present(k)) return "Kris's player is not responding";
    if (k == global.mp_local_id)
    {
        if (!instance_exists(obj_mainchara)) return "Kris is not in the game yet";
        return { pid: k, rm: room, x: obj_mainchara.x, y: obj_mainchara.y };
    }
    var s = mp_pst_get(k);
    if (current_time - s.t > 2000) return "no recent position of Kris";
    if (!room_exists(s.rm)) return "Kris is in an unknown room";
    return { pid: k, rm: s.rm, x: s.x, y: s.y };
}

/// F3 + P: the local player to Kris (same room: placed there; another room: followed like a party move).
function mp_warp_to_kris()
{
    var why = mp_warp_blocked();
    if (why == "" && current_time - global.mp_warp_t < 2000) why = "wait a moment";
    var w = (why == "") ? mp_kris_where() : why;
    if (why == "" && is_string(w)) why = w;
    if (why == "" && w.pid == global.mp_local_id) why = "you are Kris";
    if (why != "") { mp_toast_show("Warp to Kris: not now (" + why + ")"); mp_log("F3: warp to Kris refused - " + why); return false; }
    global.mp_warp_t = current_time;
    mp_place_at(w.rm, w.x, w.y, global.darkzone, global.facing, w.pid);
    mp_log("F3: warp to Kris (room " + room_get_name(w.rm) + ")");
    return true;
}

/// Put our player at (x, y) in room rm (now, or through the room follow).
function mp_place_at(rm, px, py, dark, facing, from)
{
    if (rm == room) { obj_mainchara.x = px; obj_mainchara.y = py; return; }
    global.mp_follow = { rm: rm, entrance: 0, dark: dark, x: px, y: py, facing: facing, from: from };
}

/// F3 + O from any player: ask the host (the host decides).
function mp_omega_request()
{
    if (!mp_active()) { mp_toast_show("Omega-Warp: not in a multiplayer game"); return; }
    if (current_time - global.mp_omega_req_t < 5000) { mp_toast_show("Omega-Warp: wait a moment"); return; }
    global.mp_omega_req_t = current_time;
    if (mp_is_host()) { mp_omega_host(global.mp_local_id); return; }
    mp_msg_begin(62);
    mp_msg_send(1, 255);
    mp_toast_show("Omega-Warp: asked the host");
}

function mp_omega_on_req(from, buf)
{
    if (!mp_is_host()) exit;
    mp_omega_host(from);
}

/// Host: validate and send the Omega-Warp: the world state to everyone (snapshot), then where Kris is.
function mp_omega_host(by)
{
    var why = "";
    if (global.mp_bt_hcur != 0 || mp_in_battle()) why = "a battle is on";
    else if (global.mp_ev.phase == 1 || global.mp_ev_local) why = "a scene is playing";
    else if (current_time - global.mp_omega_ht < 5000) why = "one just happened";
    var w = (why == "") ? mp_kris_where() : why;
    if (why == "" && is_string(w)) why = w;
    if (why != "")
    {
        mp_log("Omega-Warp by P" + string(by) + " refused: " + why);
        if (by == global.mp_local_id) mp_toast_show("Omega-Warp: not now (" + why + ")");
        else mp_toast_to(by, "Omega-Warp: not now (" + why + ")");
        return false;
    }
    global.mp_omega_ht = current_time;
    global.mp_omega_hseq = (global.mp_omega_hseq mod 65535) + 1;
    mp_log("Omega-Warp #" + string(global.mp_omega_hseq) + " by P" + string(by) + ": everybody to Kris (P" + string(w.pid) + ", room " + room_get_name(w.rm) + ")");
    // 1) the world, as the host has it (the reliable channel keeps the order: state before the move)
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].pid != global.mp_local_id && m[i].online) mp_world_send_snapshot(m[i].pid);
    // 2) where Kris is
    var b = mp_msg_begin(63);
    buffer_write(b, buffer_u16, global.mp_omega_hseq);
    buffer_write(b, buffer_u16, w.rm);
    buffer_write(b, buffer_f32, w.x);
    buffer_write(b, buffer_f32, w.y);
    buffer_write(b, buffer_u8, global.darkzone);
    buffer_write(b, buffer_u8, clamp(global.facing, 0, 3));
    buffer_write(b, buffer_u8, w.pid);
    mp_msg_send(1, 0);
    mp_omega_take({ seq: global.mp_omega_hseq, rm: w.rm, x: w.x, y: w.y, dark: global.darkzone, facing: global.facing, kris: w.pid, t: current_time });
    return true;
}

function mp_omega_on(from, buf)
{
    if (from != 1) exit;
    var o = {};
    o.seq = buffer_read(buf, buffer_u16);
    o.rm = buffer_read(buf, buffer_u16);
    o.x = buffer_read(buf, buffer_f32);
    o.y = buffer_read(buf, buffer_f32);
    o.dark = buffer_read(buf, buffer_u8);
    o.facing = buffer_read(buf, buffer_u8);
    o.kris = buffer_read(buf, buffer_u8);
    o.t = current_time;
    mp_omega_take(o);
}

/// An Omega-Warp arrived: applied once (by number), as soon as this game is free (at most 10 s later).
function mp_omega_take(o)
{
    if (o.seq == global.mp_omega_seen) return;
    if (!room_exists(o.rm)) { mp_log("Omega-Warp #" + string(o.seq) + ": unknown room, ignored"); return; }
    global.mp_omega_pending = o;
}

function mp_omega_step()
{
    var o = global.mp_omega_pending;
    if (is_undefined(o)) exit;
    if (current_time - o.t > 10000) { mp_log("Omega-Warp #" + string(o.seq) + ": this game was busy for 10 s - not applied"); global.mp_omega_pending = undefined; exit; }
    if (o.kris == global.mp_local_id) { global.mp_omega_seen = o.seq; global.mp_omega_pending = undefined; global.mp_follow = undefined; exit; }   // Kris stays
    if (!instance_exists(obj_mainchara) || mp_in_battle() || mp_ev_busy() || mp_dlg_any_text()) exit;
    global.mp_omega_seen = o.seq;
    global.mp_omega_pending = undefined;
    global.interact = 0;
    mp_place_at(o.rm, o.x, o.y, o.dark, o.facing, 1);
    if (o.rm == room) global.mp_follow = undefined;      // a snapshot's own follow to the host's room does not apply
    mp_toast_show("Omega-Warp: back with Kris");
    mp_log("Omega-Warp #" + string(o.seq) + " applied (room " + room_get_name(o.rm) + ")");
}

// ---------------------------------------------------------------- drawing

/// World layer (obj_mp_net Draw): hitboxes.
function mp_debug_draw_world()
{
    if (!global.mp_f3.hit) exit;
    draw_set_alpha(0.9);
    with (obj_mainchara) { draw_set_color(c_lime); draw_rectangle(bbox_left, bbox_top, bbox_right, bbox_bottom, true); }
    // a puppet has no mask of its own: every player's collision box is Kris's (scr_mp_chars), placed like ours
    var bl = 0, bt = 0, br = 19, bb = 13;
    if (instance_exists(obj_mainchara))
    {
        bl = obj_mainchara.bbox_left - obj_mainchara.x; bt = obj_mainchara.bbox_top - obj_mainchara.y;
        br = obj_mainchara.bbox_right - obj_mainchara.x; bb = obj_mainchara.bbox_bottom - obj_mainchara.y;
    }
    with (obj_mp_remote)
    {
        if (net_visible == 0) continue;
        draw_set_color(c_aqua);
        draw_rectangle(x + bl, y + bt, x + br, y + bb, true);
    }
    with (obj_caterpillarchara) if (visible && image_alpha > 0) { draw_set_color(c_yellow); draw_rectangle(bbox_left, bbox_top, bbox_right, bbox_bottom, true); }
    var npc = mp_debug_npc_objs();
    for (var i = 0; i < array_length(npc); i++) with (npc[i]) { draw_set_color(c_fuchsia); draw_rectangle(bbox_left, bbox_top, bbox_right, bbox_bottom, true); }
    draw_set_alpha(1);
    draw_set_color(c_white);
}

/// NPC-like objects of this chapter (parents the game uses for characters you talk to).
function mp_debug_npc_objs()
{
    var out = [];
    var names = ["obj_npc_facing", "obj_npc_sign", "obj_interactable", "obj_readable_room1", "obj_chaseenemy", "obj_overworldenemy_parent"];
    for (var i = 0; i < array_length(names); i++) { var o = asset_get_index(names[i]); if (o >= 0 && asset_get_type(names[i]) == asset_object) array_push(out, o); }
    return out;
}

/// GUI layer: the information, the help, the labels.
function mp_debug_draw_gui(s)
{
    var f = global.mp_f3;
    if (!f.overlay && !f.help && !f.tags) exit;
    var k = s * 0.5;
    var lh = 11 * s;
    scr_84_set_draw_font("main");
    draw_set_halign(fa_left); draw_set_valign(fa_top);
    if (f.tags) mp_debug_draw_tags(s);
    if (f.overlay)
    {
        var lines = mp_debug_lines();
        var w = 300 * s;
        draw_set_alpha(0.65); draw_set_color(c_black);
        draw_rectangle(2 * s, 2 * s, 2 * s + w, (4 * s) + (array_length(lines) * lh), false);
        draw_set_alpha(1);
        for (var i = 0; i < array_length(lines); i++) mp_ui_text(5 * s, (3 * s) + (i * lh), lines[i], k, (i == 0) ? c_yellow : c_white);
    }
    if (f.help)
    {
        var hl = mp_debug_help();
        var gw = display_get_gui_width();
        var w2 = 250 * s;
        var x0 = gw - w2 - (4 * s), y0 = 70 * s;
        draw_set_alpha(0.75); draw_set_color(c_black);
        draw_rectangle(x0, y0, x0 + w2, y0 + (array_length(hl) * lh) + (6 * s), false);
        draw_set_alpha(1);
        for (var i = 0; i < array_length(hl); i++) mp_ui_text(x0 + (4 * s), y0 + (3 * s) + (i * lh), hl[i], k, (i == 0) ? c_yellow : c_ltgray);
    }
}

function mp_debug_help()
{
    var f = global.mp_f3;
    return ["F3 KEYS",
            "F3          debug information (" + (f.overlay ? "on" : "off") + ")",
            "F3 + Q      this list",
            "F3 + B      hitboxes (" + (f.hit ? "on" : "off") + ")",
            "F3 + N      noclip, your player only (" + (f.noclip ? "ON" : "off") + ")",
            "F3 + H      labels over players / props / NPCs (" + (f.tags ? "on" : "off") + ")",
            "F3 + P      warp to Kris (not in scenes / text / battles)",
            "F3 + O      Omega-Warp: the host brings everybody to Kris"];
}

function mp_debug_lines()
{
    var out = [];
    var l = global.mp_lobby;
    array_push(out, "DeltaCoop " + global.mp_version + "  F3 debug  (F3+Q: keys)");
    array_push(out, "FPS " + string(round(fps_real)) + " (" + string(fps) + " drawn)   TPS " + string(global.mp_tps) + " / " + string(game_get_speed(gamespeed_fps)));
    var rn = room_get_name(room);
    array_push(out, "Chapter " + string(global.mp_chapter) + "  room " + string(room) + " " + rn + (variable_global_exists("darkzone") ? (global.darkzone == 1 ? " (Dark World)" : "") : ""));
    if (instance_exists(obj_mainchara))
        array_push(out, "Player x " + string(round(obj_mainchara.x)) + "  y " + string(round(obj_mainchara.y)) + (variable_global_exists("facing") ? "  facing " + string(global.facing) : "") + (global.mp_f3.noclip ? "  NOCLIP" : ""));
    else array_push(out, "Player: none (pre-game / no player object)");
    if (variable_global_exists("plot")) array_push(out, "plot " + string(global.plot) + (variable_global_exists("interact") ? "  interact " + string(global.interact) : "") + (variable_global_exists("char") ? "  party " + string(global.char[0]) + "," + string(global.char[1]) + "," + string(global.char[2]) : ""));
    var d = mp_diag_fresh();
    array_push(out, "Helper: " + (global.mp_linked ? "linked" : "NOT linked") + "   backend " + (is_undefined(d) ? (l.backend != "" ? l.backend : "N/A") : d.backend) + "   RTT " + mp_diag_rtt_text());
    array_push(out, "Local Steam ID: " + (is_undefined(d) ? "N/A" : d.id));
    array_push(out, "Relay location: N/A (not exposed by the Steam P2P API in use)");
    if (l.role == 0) { array_push(out, "Multiplayer: not in a lobby"); return out; }
    array_push(out, "Session: " + (mp_active() ? "active" : "not active") + "  P" + string(global.mp_local_id) + " " + mp_char_name(mp_my_char()) + (mp_is_host() ? " (host)" : " (guest)")
                    + "  world " + (global.mp_world_ready ? "ready" : "waiting") + (mp_spectating() ? "  watching" : ""));
    array_push(out, "Battle " + string(global.mp_bt.id) + (global.mp_bt.active ? " turn " + string(global.mp_bt.turn) : " -") + "   scene " + string(global.mp_ev.id) + ":" + string(global.mp_ev.phase) + (mp_ev_busy() ? " (busy)" : ""));
    var m = l.members;
    for (var i = 0; i < array_length(m); i++)
    {
        var pid = m[i].pid;
        if (pid == global.mp_local_id) continue;
        var link = "N/A";
        if (!is_undefined(d)) for (var j = 0; j < array_length(d.peers); j++) if (d.peers[j][0] == pid) link = d.peers[j][1];
        var ps = mp_pst_get(pid);
        array_push(out, "P" + string(pid) + " " + mp_char_name(m[i].char) + ": " + (m[i].online ? (mp_present(pid) ? "present" : "not responding") : "offline")
                        + "  room " + string(ps.rm) + "  link " + link);
    }
    return out;
}

/// F3 + H: labels over players, props and NPCs (inside the picture only).
function mp_debug_draw_tags(s)
{
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam), vw = camera_get_view_width(cam), vh = camera_get_view_height(cam);
    var rect = mp_game_rect();
    var k = max(1, round((rect[3] / 480) * 0.5)) * 0.5;
    draw_set_halign(fa_center); draw_set_valign(fa_bottom);
    // our own label under our feet (a player standing on us keeps theirs above)
    with (obj_mainchara) { var p = mp_world_to_gui((bbox_left + bbox_right) * 0.5, bbox_bottom + 14, rect, vx, vy, vw, vh); if (!is_undefined(p)) mp_ui_text(p[0], p[1], "P" + string(global.mp_local_id) + " (you) " + string(round(x)) + "," + string(round(y)), k, c_lime); }
    with (obj_mp_remote)
    {
        if (net_visible == 0) continue;
        var p = mp_world_to_gui(x, y, rect, vx, vy, vw, vh);
        if (!is_undefined(p)) mp_ui_text(p[0], p[1], "P" + string(pid) + " " + mp_status_text(pid) + " " + string(round(x)) + "," + string(round(y)), k, c_aqua);
    }
    var keys = ds_map_find_first(global.mp_props);
    while (!is_undefined(keys))
    {
        var o = asset_get_index(keys);
        if (o >= 0) with (o)
        {
            var p = mp_world_to_gui(x, y, rect, vx, vy, vw, vh);
            if (!is_undefined(p)) mp_ui_text(p[0], p[1], mp_prop_key(id), k, c_orange);
        }
        keys = ds_map_find_next(global.mp_props, keys);
    }
    var npc = mp_debug_npc_objs();
    for (var i = 0; i < array_length(npc); i++) with (npc[i])
    {
        var p = mp_world_to_gui(x, y, rect, vx, vy, vw, vh);
        if (!is_undefined(p)) mp_ui_text(p[0], p[1], object_get_name(object_index), k, c_fuchsia);
    }
    draw_set_halign(fa_left); draw_set_valign(fa_top);
}
