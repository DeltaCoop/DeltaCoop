/// obj_mp_net — Step
/// Sample the LOCAL player and push state to the sidecar at a fixed rate.
/// The local player is DELTARUNE's own obj_mainchara on THIS machine.

if (!global.mp_enabled) exit;

// --- F3 toggles the diagnostics HUD (hidden by default). ---
if (keyboard_check_pressed(vk_f3)) global.mp_hud_visible = !global.mp_hud_visible;

// --- F2 toggles the lobby menu overlay (key-driven so it never conflicts with
//     movement/confirm keys, and never touches DELTARUNE's own menus). ---
if (keyboard_check_pressed(vk_f2)) global.mp_menu_open = !global.mp_menu_open;

if (global.mp_menu_open) {
    if (keyboard_check_pressed(ord("H")) && global.mp_role == 0) {
        global.mp_req_create = true;
        global.mp_status_msg = "creating lobby...";
    }
    if (keyboard_check_pressed(ord("J")) && global.mp_role == 0) {
        if (clipboard_has_text()) {
            global.mp_req_join = clipboard_get_text();
            global.mp_status_msg = "joining lobby from clipboard...";
        } else {
            global.mp_status_msg = "clipboard empty - copy the host's id first";
        }
    }
    if (keyboard_check_pressed(ord("C")) && global.mp_lobby_id != "") {
        clipboard_set_text(global.mp_lobby_id);
        global.mp_status_msg = "lobby id copied to clipboard";
    }
    if (keyboard_check_pressed(ord("R")) && global.mp_role != 0) {
        global.mp_req_ready = (global.mp_self_ready != 0) ? 0 : 1;
    }
    // Host: press a number key (1-9) to invite that friend from the list.
    if (global.mp_role == 1) {
        for (var k = 1; k <= 9; k++) {
            if (keyboard_check_pressed(ord(string(k)))) {
                var idx = k - 1;
                if (idx < array_length(global.mp_friends)) {
                    global.mp_req_invite = global.mp_friends[idx].id;
                    global.mp_status_msg = "invited " + string(global.mp_friends[idx].name);
                }
            }
        }
    }
}

// Host: auto-copy the lobby id to the clipboard once it is created.
if (global.mp_role == 1 && global.mp_lobby_id != "" && !mp_lobby_copied) {
    clipboard_set_text(global.mp_lobby_id);
    mp_lobby_copied = true;
    global.mp_status_msg = "lobby created - id copied to clipboard";
}

// --- debug auto lobby (env-gated test hook; fires once ~1.5s after boot) ---
if (!mp_auto_done) {
    mp_auto_timer += (delta_time / 1000000);
    if (mp_auto_timer > 1.5) {
        mp_auto_done = true;
        if (mp_autohost && global.mp_role == 0) {
            global.mp_req_create = true;
        } else if (global.mp_role == 0 && is_string(mp_autojoin_id) && string_length(mp_autojoin_id) > 0) {
            global.mp_req_join = mp_autojoin_id;
        }
    }
}

// --- forward one-shot lobby requests to the sidecar ---
if (global.mp_req_create) {
    buffer_seek(mp_sendbuf, buffer_seek_start, 0);
    buffer_write(mp_sendbuf, buffer_u8, MP_G_CREATE);
    network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
    global.mp_req_create = false;
}
if (global.mp_req_join != "") {
    buffer_seek(mp_sendbuf, buffer_seek_start, 0);
    buffer_write(mp_sendbuf, buffer_u8, MP_G_JOIN);
    buffer_write(mp_sendbuf, buffer_string, global.mp_req_join);
    network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
    global.mp_req_join = "";
}
if (global.mp_req_ready != -1) {
    buffer_seek(mp_sendbuf, buffer_seek_start, 0);
    buffer_write(mp_sendbuf, buffer_u8, MP_G_SETREADY);
    buffer_write(mp_sendbuf, buffer_u8, global.mp_req_ready);
    network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
    global.mp_req_ready = -1;
}
if (global.mp_req_invite != "") {
    buffer_seek(mp_sendbuf, buffer_seek_start, 0);
    buffer_write(mp_sendbuf, buffer_u8, MP_G_INVITE);
    buffer_write(mp_sendbuf, buffer_string, global.mp_req_invite);
    network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
    global.mp_req_invite = "";
}

// --- PoC debug warp into an overworld room (see Create) ---
if (keyboard_check_pressed(ord("M"))) {
    var _rid = asset_get_index(mp_warp_room);
    if (_rid >= 0) room_goto(_rid);
}
if (global.mp_autowarp && !mp_warp_done) {
    mp_warp_timer += (delta_time / 1000000);
    if (mp_warp_timer > 2.5) {
        var _rid2 = asset_get_index(mp_warp_room);
        if (_rid2 >= 0) { mp_warp_done = true; room_goto(_rid2); exit; }
    }
}

send_accum += (delta_time / 1000000); // delta_time is microseconds
if (send_accum < send_rate) exit;
send_accum = 0;

// Find the local player. obj_mainchara is the controllable leader on this client.
if (!instance_exists(obj_mainchara)) exit;
var p = instance_nearest(0, 0, obj_mainchara); // the (single) local mainchara

// DELTARUNE stores some of these as arrays (e.g. global.hp is the party HP array),
// so coerce every field to a plain number before writing it to the buffer.
var facing = 0;
if (variable_instance_exists(p, "facing") && is_real(p.facing)) facing = p.facing;

var movestate = 0;
if (variable_instance_exists(p, "walking") && is_real(p.walking) && p.walking != 0) movestate = 1;

var hp = 92;
if (variable_global_exists("hp")) {
    if (is_array(global.hp)) { if (array_length(global.hp) > 0 && is_real(global.hp[0])) hp = global.hp[0]; }
    else if (is_real(global.hp)) hp = global.hp;
}

// obj_mainchara scales its sprite (image_xscale/yscale = 2 in the dark world,
// 1 in the light world — confirmed by decompiling its Create event), so we send
// the live scale and the remote applies it to draw at the correct size.
var xscale = 1; var yscale = 1;
if (is_real(p.image_xscale)) xscale = p.image_xscale;
if (is_real(p.image_yscale)) yscale = p.image_yscale;

// LOCAL_STATE: f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, f32 xscale, f32 yscale, u16 hp
buffer_seek(mp_sendbuf, buffer_seek_start, 0);
buffer_write(mp_sendbuf, buffer_u8,  MP_G_STATE);
buffer_write(mp_sendbuf, buffer_f32, p.x);
buffer_write(mp_sendbuf, buffer_f32, p.y);
buffer_write(mp_sendbuf, buffer_u16, room);                 // GM room index
buffer_write(mp_sendbuf, buffer_u8,  facing);
buffer_write(mp_sendbuf, buffer_u8,  movestate);
buffer_write(mp_sendbuf, buffer_u16, p.sprite_index);
buffer_write(mp_sendbuf, buffer_f32, p.image_index);
buffer_write(mp_sendbuf, buffer_f32, xscale);
buffer_write(mp_sendbuf, buffer_f32, yscale);
buffer_write(mp_sendbuf, buffer_u16, hp);
network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
