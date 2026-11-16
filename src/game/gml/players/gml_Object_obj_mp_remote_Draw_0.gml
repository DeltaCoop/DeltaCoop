/// obj_mp_remote — Draw
/// Render the remote character in WORLD space. Because we draw in world
/// coordinates, the LOCAL camera (which follows the local obj_mainchara) places
/// the remote correctly on screen automatically — this is why independent
/// cameras need no coordinate syncing (see PLAYER_AND_CAMERA_SYSTEM.md).

var spr = net_sprite;
if (spr == -1 || !sprite_exists(spr)) {
    // Fallback: a visible placeholder so the PoC always shows *something*.
    draw_set_color(c_aqua);
    draw_circle(x, y - 10, 10, false);
    draw_set_color(c_white);
} else {
    var frames = sprite_get_number(spr);
    var img = (frames > 0) ? (net_image mod frames) : 0;
    draw_sprite_ext(spr, img, x, y, 1, 1, 0, c_white, image_alpha);
}

// Name tag so you can tell players apart in the PoC.
draw_set_halign(fa_center);
draw_set_color(online ? c_lime : c_gray);
draw_text(x, y - 48, "P" + string(pid));
draw_set_color(c_white);
draw_set_halign(fa_left);
