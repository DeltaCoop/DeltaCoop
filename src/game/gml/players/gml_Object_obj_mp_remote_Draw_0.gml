/// obj_mp_remote — Draw
/// Render the remote character in WORLD space. Because we draw in world
/// coordinates, the LOCAL camera (which follows the local obj_mainchara) places
/// the remote correctly on screen automatically — this is why independent
/// cameras need no coordinate syncing (see PLAYER_AND_CAMERA_SYSTEM.md).

var spr = net_sprite;
var sx = (net_xscale == 0) ? 1 : net_xscale;
var sy = (net_yscale == 0) ? 1 : net_yscale;
var sprite_h = 40;   // for nametag placement when there's no sprite yet
if (spr == -1 || !sprite_exists(spr)) {
    // Fallback: a visible placeholder so the PoC always shows *something*.
    draw_set_color(c_aqua);
    draw_circle(x, y - 10, 10, false);
    draw_set_color(c_white);
} else {
    var frames = sprite_get_number(spr);
    var img = (frames > 0) ? (net_image mod frames) : 0;
    // Draw at the networked scale so the remote is the right SIZE in both worlds.
    draw_sprite_ext(spr, img, x, y, sx, sy, 0, c_white, image_alpha);
    sprite_h = sprite_get_height(spr) * sy;
}

// Name tag above the head, offset by the SCALED sprite height (so it clears the
// larger dark-world sprite instead of overlapping it) plus a small margin.
draw_set_halign(fa_center);
draw_set_color(online ? c_lime : c_gray);
draw_text(x, y - sprite_h - 8, "P" + string(pid));
draw_set_color(c_white);
draw_set_halign(fa_left);
