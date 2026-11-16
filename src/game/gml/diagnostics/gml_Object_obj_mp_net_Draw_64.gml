/// obj_mp_net — Draw GUI (event 64)
/// Minimal diagnostics overlay for the PoC. Toggle off for release.
if (!global.mp_enabled) exit;

var n = ds_map_size(global.mp_remotes);
draw_set_color(c_black);
draw_rectangle(4, 4, 196, 54, false);
draw_set_color(c_lime);
draw_text(10, 8,  "DeltaCoop PoC");
draw_set_color(c_white);
draw_text(10, 24, "local id: " + string(global.mp_local_id));
draw_text(10, 38, "remotes : " + string(n) + "   port " + string(global.mp_game_port));
