/// obj_mp_net — Draw GUI (event 64)
/// Diagnostics overlay. HIDDEN by default; press F3 to toggle (handled in Step).
/// Sized relative to the current GUI dimensions so it occupies a consistent
/// fraction of the screen no matter what GUI scale / window size DELTARUNE is
/// using on this machine — i.e. it does NOT depend on the GUI scale factor.
if (!global.mp_enabled) exit;
if (!global.mp_hud_visible) exit;

var gw = display_get_gui_width();
var gh = display_get_gui_height();
if (gh <= 0) gh = 480;
var s  = gh / 480;        // 1.0 at DELTARUNE's native 640x480 GUI; scales with screen
var m  = 8 * s;           // margin from the top-left corner
var lh = 14 * s;          // line height

var n = ds_map_size(global.mp_remotes);

draw_set_halign(fa_left);
draw_set_valign(fa_top);

draw_set_color(c_black);
draw_set_alpha(0.75);
draw_rectangle(m, m, m + (190 * s), m + (52 * s), false);
draw_set_alpha(1);

draw_set_color(c_lime);
draw_text_transformed(m + (6 * s), m + (4 * s),            "DeltaCoop PoC", s, s, 0);
draw_set_color(c_white);
draw_text_transformed(m + (6 * s), m + (4 * s) + lh,       "local id: " + string(global.mp_local_id), s, s, 0);
draw_text_transformed(m + (6 * s), m + (4 * s) + (lh * 2), "remotes : " + string(n) + "   port " + string(global.mp_game_port), s, s, 0);
draw_text_transformed(m + (6 * s), m + (4 * s) + (lh * 3), "(F3 hides)", s, s, 0);

draw_set_color(c_white);
draw_set_alpha(1);
