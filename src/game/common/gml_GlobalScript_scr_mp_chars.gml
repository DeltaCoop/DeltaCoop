/// DeltaCoop — character ownership.
///
/// One table answers "who drives this character?" for every party member:
///   - the LOCAL player's character is this machine's obj_mainchara, wearing that
///     character's sprites (obj_mainchara reads dsprite/rsprite/usprite/lsprite every
///     step, so swapping those four variables makes the real player object BE Susie,
///     Ralsei, ... with the game's own movement, collision, interaction and camera);
///   - a character owned by ANOTHER player is drawn by an obj_mp_remote puppet driven
///     by that player's state;
///   - a character nobody owns keeps the game's own follower AI (obj_caterpillarchara);
///   - the vanilla follower of an owned character is hidden, so nobody exists twice.
/// Ownership comes from the lobby (mp_owner_of / mp_char_of), which the host arbitrates.

function mp_sprite_named(name)
{
    var i = asset_get_index(name);
    if (i < 0) return -1;
    if (asset_get_type(name) != asset_sprite) return -1;
    return i;
}

/// Register a walking-sprite set. Each argument is a list of candidate sprite names
/// (chapters name them differently); the first that exists wins.
function mp_skin_define(ch, world, dnames, rnames, unames, lnames)
{
    var lists = [dnames, rnames, unames, lnames];
    var out = [-1, -1, -1, -1];
    for (var f = 0; f < 4; f++)
    {
        var names = lists[f];
        for (var k = 0; k < array_length(names); k++)
        {
            var s = mp_sprite_named(names[k]);
            if (s >= 0) { out[f] = s; break; }
        }
    }
    global.mp_skin[ch][world] = out;
}

function mp_chars_init()
{
    global.mp_skin = [];
    for (var c = 0; c <= 4; c++)
    {
        global.mp_skin[c][0] = [-1, -1, -1, -1];
        global.mp_skin[c][1] = [-1, -1, -1, -1];
    }
    // world 0 = Light World, 1 = Dark World.  facing: 0 down, 1 right, 2 up, 3 left.
    mp_skin_define(1, 0, ["spr_krisd"], ["spr_krisr"], ["spr_krisu"], ["spr_krisl"]);
    mp_skin_define(1, 1, ["spr_krisd_dark"], ["spr_krisr_dark"], ["spr_krisu_dark"], ["spr_krisl_dark"]);
    // Chapter 2+ renamed the walking sprites (spr_<name>_walk_<dir>_dw/_lw); Chapter 1 has the old names.
    mp_skin_define(2, 0, ["spr_susie_walk_down_lw", "spr_susied", "spr_susied_dark"], ["spr_susie_walk_right_lw", "spr_susier", "spr_susier_dark"],
                         ["spr_susie_walk_up_lw", "spr_susieu", "spr_susieu_dark"], ["spr_susie_walk_left_lw", "spr_susiel", "spr_susiel_dark"]);
    mp_skin_define(2, 1, ["spr_susie_walk_down_dw", "spr_susied_dark"], ["spr_susie_walk_right_dw", "spr_susier_dark"],
                         ["spr_susie_walk_up_dw", "spr_susieu_dark"], ["spr_susie_walk_left_dw", "spr_susiel_dark"]);
    mp_skin_define(3, 0, ["spr_ralsei_walk_down", "spr_ralseid"], ["spr_ralsei_walk_right", "spr_ralseir"],
                         ["spr_ralsei_walk_up", "spr_ralseiu"], ["spr_ralsei_walk_left", "spr_ralseil"]);
    mp_skin_define(3, 1, ["spr_ralsei_walk_down", "spr_ralseid"], ["spr_ralsei_walk_right", "spr_ralseir"],
                         ["spr_ralsei_walk_up", "spr_ralseiu"], ["spr_ralsei_walk_left", "spr_ralseil"]);
    mp_skin_define(4, 0, ["spr_noelle_walk_down_lw", "spr_noelle_d"], ["spr_noelle_walk_right_lw", "spr_noelle_r"],
                         ["spr_noelle_walk_up_lw", "spr_noelle_ut"], ["spr_noelle_walk_left_lw", "spr_noelle_l"]);
    mp_skin_define(4, 1, ["spr_noelle_walk_down_dw"], ["spr_noelle_walk_right_dw"], ["spr_noelle_walk_up_dw"], ["spr_noelle_walk_left_dw"]);
}

/// Can this build draw the character in the given world (0 light, 1 dark)?
function mp_skin_ok(ch, world)
{
    if (ch < 1 || ch > 4) return false;
    var s = global.mp_skin[ch][world];
    return s[0] >= 0 && s[1] >= 0 && s[2] >= 0 && s[3] >= 0;
}

/// Which characters this chapter can show at all (bit c = character c). Sent to the
/// lobby so nobody can pick a character the chapter has no sprites for.
function mp_chars_mask()
{
    var m = 0;
    for (var c = 1; c <= 4; c++)
        if (mp_skin_ok(c, 1)) m |= (1 << c);
    return m;
}

/// Which character a sprite belongs to (by its asset name); 0 = unknown.
function mp_char_from_sprite(spr)
{
    if (spr < 0 || !sprite_exists(spr)) return 0;
    var n = sprite_get_name(spr);
    if (string_pos("susie", n) > 0) return 2;
    if (string_pos("ralsei", n) > 0) return 3;
    if (string_pos("noelle", n) > 0) return 4;
    if (string_pos("kris", n) > 0) return 1;
    return 0;
}

function mp_chars_step()
{
}

/// End Step: after the game's own logic, make the local player wear its character and
/// hide followers that are being played by someone.
function mp_chars_step_end()
{
    var ch = mp_my_char();
    var world = (global.darkzone == 1) ? 1 : 0;
    if (instance_exists(obj_mainchara))
    {
        with (obj_mainchara)
        {
            if (!variable_instance_exists(id, "mp_skin_char"))
            {
                mp_orig = [dsprite, rsprite, usprite, lsprite];   // what the game chose (Kris, this world)
                mp_skin_char = 1;
            }
            if (mp_skin_char != ch)
            {
                var use_orig = (ch == 1 || !mp_skin_ok(ch, world));
                var set = use_orig ? mp_orig : global.mp_skin[ch][world];
                var cur = [dsprite, rsprite, usprite, lsprite];
                for (var f = 0; f < 4; f++)
                    if (sprite_index == cur[f]) sprite_index = set[f];
                dsprite = set[0]; rsprite = set[1]; usprite = set[2]; lsprite = set[3];
                // Keep Kris's collision shape whatever we look like, so every character
                // fits through the same gaps and triggers the same things.
                mask_index = use_orig ? -1 : mp_orig[0];
                mp_skin_char = ch;
            }
        }
    }
    with (obj_caterpillarchara)
    {
        if (!variable_instance_exists(id, "mp_char")) { mp_char = mp_char_from_sprite(dsprite); mp_hidden = false; }
        if (mp_char != 0 && mp_owner_of(mp_char) != 0)
        {
            if (visible) { visible = false; mp_hidden = true; }
        }
        else if (mp_hidden) { visible = true; mp_hidden = false; }
    }
}

/// Session over: give obj_mainchara and the followers back to the game.
function mp_chars_restore()
{
    with (obj_mainchara)
    {
        if (variable_instance_exists(id, "mp_skin_char") && mp_skin_char != 1)
        {
            var cur = [dsprite, rsprite, usprite, lsprite];
            for (var f = 0; f < 4; f++)
                if (sprite_index == cur[f]) sprite_index = mp_orig[f];
            dsprite = mp_orig[0]; rsprite = mp_orig[1]; usprite = mp_orig[2]; lsprite = mp_orig[3];
            mask_index = -1;
            mp_skin_char = 1;
        }
    }
    with (obj_caterpillarchara)
    {
        if (variable_instance_exists(id, "mp_hidden") && mp_hidden) { visible = true; mp_hidden = false; }
    }
}

// ---------------------------------------------------------------- remote players (puppets)

function mp_remote_upsert(buf)
{
    var pid     = buffer_read(buf, buffer_u8);
    var online  = buffer_read(buf, buffer_u8);
    var rx      = buffer_read(buf, buffer_f32);
    var ry      = buffer_read(buf, buffer_f32);
    var rroom   = buffer_read(buf, buffer_u16);
    var rface   = buffer_read(buf, buffer_u8);
    var rvis    = buffer_read(buf, buffer_u8);
    var rsprite = buffer_read(buf, buffer_u16);
    var rimage  = buffer_read(buf, buffer_f32);
    var rxs     = buffer_read(buf, buffer_f32);
    var rys     = buffer_read(buf, buffer_f32);
    var rhp     = buffer_read(buf, buffer_u16);

    var inst = ds_map_find_value(global.mp_remotes, pid);
    var have = !is_undefined(inst) && instance_exists(inst);
    if (!mp_active() || !online || rroom != room)
    {
        if (have) instance_destroy(inst);
        ds_map_delete(global.mp_remotes, pid);
        exit;
    }
    if (!have)
    {
        inst = instance_create_depth(rx, ry, 0, obj_mp_remote);
        inst.pid = pid;
        ds_map_replace(global.mp_remotes, pid, inst);
    }
    inst.net_x = rx; inst.net_y = ry;
    inst.net_facing = rface; inst.net_visible = rvis;
    inst.net_sprite = rsprite; inst.net_image = rimage;
    inst.net_xscale = rxs; inst.net_yscale = rys;
    inst.net_hp = rhp;
    inst.last_update = current_time;
}

function mp_remote_remove(pid)
{
    var inst = ds_map_find_value(global.mp_remotes, pid);
    if (!is_undefined(inst) && instance_exists(inst)) instance_destroy(inst);
    ds_map_delete(global.mp_remotes, pid);
}

function mp_remote_create()
{
    pid = 0;
    net_x = x; net_y = y;
    net_facing = 0; net_visible = 1;
    net_sprite = -1; net_image = 0;
    net_xscale = 1; net_yscale = 1;
    net_hp = 0;
    last_update = current_time;
    first = true;
    image_speed = 0;
}

function mp_remote_step()
{
    // The sidecar already interpolates between snapshots; a light local ease absorbs
    // the difference between its 60 Hz feed and the game's 30 fps. Big jumps snap.
    if (first || point_distance(x, y, net_x, net_y) > 80) { x = net_x; y = net_y; first = false; }
    else { x += (net_x - x) * 0.5; y += (net_y - y) * 0.5; }

    // Same depth rule the game uses for the player (scr_depth):
    //   depth = 100000 - (y*10 + sprite_height*10)
    var sh = 40;
    if (net_sprite >= 0 && sprite_exists(net_sprite)) sh = sprite_get_height(net_sprite) * abs(net_yscale);
    depth = 100000 - ((y * 10) + (sh * 10));

    if (current_time - last_update > 3000)
    {
        ds_map_delete(global.mp_remotes, pid);
        instance_destroy();
    }
}

function mp_remote_draw()
{
    if (net_visible == 0) exit;
    var sx = (net_xscale == 0) ? 1 : net_xscale;
    var sy = (net_yscale == 0) ? 1 : net_yscale;
    var w = 20 * abs(sx);
    if (net_sprite >= 0 && sprite_exists(net_sprite))
    {
        var frames = sprite_get_number(net_sprite);
        draw_sprite_ext(net_sprite, (frames > 0) ? (floor(net_image) mod frames) : 0, x, y, sx, sy, 0, c_white, 1);
        w = sprite_get_width(net_sprite) * abs(sx);
    }
    // Name label: a fixed distance above the sprite's top edge (DELTARUNE sprites have a
    // top-left origin, so y IS the top). The offset scales with the world, not the sprite.
    var k = (global.darkzone == 1) ? 1 : 0.5;
    scr_84_set_draw_font("main");
    draw_set_halign(fa_center);
    draw_set_valign(fa_bottom);
    var label = mp_player_name(pid);
    var lx = x + (w * 0.5);
    var ly = y - (4 * k);
    draw_set_color(c_black);
    draw_text_transformed(lx + k, ly + k, label, k * 0.5, k * 0.5, 0);
    draw_set_color(c_white);
    draw_text_transformed(lx, ly, label, k * 0.5, k * 0.5, 0);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
}
