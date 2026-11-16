/// obj_mp_remote — Step
/// Smoothly move the avatar toward the latest networked position and keep depth
/// sorted. Offline backstop in case a REMOVE is lost.

x += (net_x - x) * smooth;
y += (net_y - y) * smooth;
depth = -y;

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
