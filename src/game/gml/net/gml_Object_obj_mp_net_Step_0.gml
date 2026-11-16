/// obj_mp_net — Step
/// Sample the LOCAL player and push state to the sidecar at a fixed rate.
/// The local player is DELTARUNE's own obj_mainchara on THIS machine.

if (!global.mp_enabled) exit;

send_accum += (delta_time / 1000000); // delta_time is microseconds
if (send_accum < send_rate) exit;
send_accum = 0;

// Find the local player. obj_mainchara is the controllable leader on this client.
if (!instance_exists(obj_mainchara)) exit;
var p = instance_nearest(0, 0, obj_mainchara); // the (single) local mainchara

// Map DELTARUNE facing to our enum if available; fall back to 0.
var facing = 0;
if (variable_instance_exists(p, "facing")) facing = p.facing;

var movestate = (variable_instance_exists(p, "walking") && p.walking) ? 1 : 0;

var hp = 92;
if (variable_global_exists("hp")) hp = global.hp;

// LOCAL_STATE: f32 x, f32 y, u16 room, u8 facing, u8 move, u16 sprite, f32 image, u16 hp
buffer_seek(mp_sendbuf, buffer_seek_start, 0);
buffer_write(mp_sendbuf, buffer_u8,  MP_G_STATE);
buffer_write(mp_sendbuf, buffer_f32, p.x);
buffer_write(mp_sendbuf, buffer_f32, p.y);
buffer_write(mp_sendbuf, buffer_u16, room);                 // GM room index
buffer_write(mp_sendbuf, buffer_u8,  facing);
buffer_write(mp_sendbuf, buffer_u8,  movestate);
buffer_write(mp_sendbuf, buffer_u16, p.sprite_index);
buffer_write(mp_sendbuf, buffer_f32, p.image_index);
buffer_write(mp_sendbuf, buffer_u16, hp);
network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
