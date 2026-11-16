/// obj_mp_remote — Step
/// Smoothly move the avatar toward the latest networked position and keep depth
/// sorted. Offline backstop in case a REMOVE is lost.

x += (net_x - x) * smooth;
y += (net_y - y) * smooth;

// Depth exactly as DELTARUNE's scr_depth() computes it for obj_mainchara:
//   depth = 100000 - (y*10 + sprite_height*10)
// sprite_height is the sprite's native height scaled by image_yscale, so we
// reproduce it from the networked sprite + scale. This makes remotes occlude
// with scenery the same way the local player does (instead of drawing on top).
var sh = 40;
if (net_sprite != -1 && sprite_exists(net_sprite)) sh = sprite_get_height(net_sprite) * net_yscale;
depth = 100000 - ((y * 10) + (sh * 10));

// Advance animation locally when the remote is moving (keeps legs walking even
// between upserts). image_index sync is approximate by design.
if (target_move > 0 && sprite_index != -1 && sprite_exists(sprite_index)) {
    image_index += 0.25;
}

// Backstop: if we somehow stop getting updates, fade out then remove.
if (current_time - last_update > 2500) {
    online = false;
    image_alpha -= 0.05;
    if (image_alpha <= 0) {
        if (variable_global_exists("mp_remotes")) ds_map_delete(global.mp_remotes, pid);
        instance_destroy();
    }
} else {
    image_alpha = min(1, image_alpha + 0.1);
}
