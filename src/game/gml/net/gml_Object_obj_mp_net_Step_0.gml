/// obj_mp_net — Step
/// Sample the LOCAL player and push state to the sidecar at a fixed rate.
/// The local player is DELTARUNE's own obj_mainchara on THIS machine.

if (!global.mp_enabled) exit;

// --- F3 toggles the diagnostics HUD (hidden by default). ---
if (keyboard_check_pressed(vk_f3)) global.mp_hud_visible = !global.mp_hud_visible;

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
