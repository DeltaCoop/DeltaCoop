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
    global.mp_lead_frame = -1;            // followers' leader (mp_lead_inst), cached per frame
    global.mp_lead_cache = noone;
    global.mp_lead_last  = noone;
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

    // Where each character's sprite sits relative to the player's position.
    // obj_mainchara keeps KRIS's collision box (feet) whatever it looks like, and every
    // sprite has a top-left origin. A taller sprite (Susie, Ralsei, Noelle) drawn at the
    // same x/y therefore has its feet BELOW the collision box: the character looks as if
    // it walked over walls. The game itself solves this for followers by drawing them up
    // and to the left of Kris's recorded position (obj_caterpillarchara: Susie -6/-16,
    // others -4/-12 at Dark World scale). We do the same, computed from the sprites'
    // bounding boxes: feet bottom and centre aligned with Kris's. The collision box
    // itself stays Kris's, so doors, walls and triggers behave exactly as in the game.
    global.mp_skin_off = [];
    for (var c = 0; c <= 4; c++)
        for (var w = 0; w <= 1; w++)
            global.mp_skin_off[c][w] = mp_skin_offset(c, w);
}

/// [dx, dy] in sprite pixels (multiply by the image scale) for character ch in world w.
function mp_skin_offset(ch, w)
{
    if (ch <= 1 || !mp_skin_ok(ch, w) || !mp_skin_ok(1, w)) return [0, 0];
    var k = global.mp_skin[1][w][0];
    var o = global.mp_skin[ch][w][0];
    var kb = sprite_get_bbox_bottom(k) - sprite_get_yoffset(k);
    var ob = sprite_get_bbox_bottom(o) - sprite_get_yoffset(o);
    var kc = ((sprite_get_bbox_left(k) + sprite_get_bbox_right(k)) * 0.5) - sprite_get_xoffset(k);
    var oc = ((sprite_get_bbox_left(o) + sprite_get_bbox_right(o)) * 0.5) - sprite_get_xoffset(o);
    var r = [round(kc - oc), kb - ob];
    mp_log("sprite offset " + mp_char_name(ch) + (w ? " (dark)" : " (light)") + ": " + string(r[0]) + "," + string(r[1]) + " px");
    return r;
}

/// The player object's own Draw (hook replaces its draw_self()): draw at the aligned spot.
function mp_draw_self_do()
{
    var c = variable_instance_exists(id, "mp_skin_char") ? mp_skin_char : 1;
    if (c <= 1 || !mp_active()) { draw_self(); exit; }
    var w = (global.darkzone == 1) ? 1 : 0;
    var off = global.mp_skin_off[c][w];
    draw_sprite_ext(sprite_index, image_index, x + (off[0] * image_xscale), y + (off[1] * image_yscale), image_xscale, image_yscale, image_angle, image_blend, image_alpha);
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
    // Presence and events decide what the player object shows - not the lobby pick alone:
    //  - a character who is not in the story yet is not shown at all (the player watches);
    //  - during a party story event every game plays the scene as the game wrote it, with
    //    its protagonist and its own actors/followers.
    var busy = mp_ev_busy();
    var spec = mp_spectating();
    if (busy || spec) ch = 1;
    var world = (global.darkzone == 1) ? 1 : 0;
    // hidden with image_alpha, never `visible`: scenes set the player object's visible themselves
    // (e.g. obj_boxpuzzle_event hides Kris and puts a marker in its place) and must keep that
    with (obj_mainchara) mp_alpha_hide(spec && !busy);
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
    // the game's follower of a character somebody plays: hidden (the player IS that character).
    // During a party scene the game's own followers/actors are shown again - and only shown: if the
    // scene itself hid a follower (scr_markify_caterpillar puts a marker in its place), it stays hidden
    // (playtest 2026-11-20: two Susies in the Lancer scene).
    with (obj_caterpillarchara)
    {
        if (!variable_instance_exists(id, "mp_char")) mp_char = mp_char_from_sprite(dsprite);
        mp_alpha_hide(mp_char != 0 && mp_owner_of(mp_char) != 0 && !busy);
    }
    mp_standins_step(busy);
    mp_lead_step();
}

// ---------------------------------------------------------------- hiding without touching `visible`

/// Instance scope: hide (on) or show (off) this instance for DeltaCoop's reasons only. Uses image_alpha,
/// which the game never animates on these objects; the game's own `visible` stays the game's.
function mp_alpha_hide(on)
{
    if (!variable_instance_exists(id, "mp_ah")) { mp_ah = false; mp_ah_a = 1; }
    if (on)
    {
        if (!mp_ah) { mp_ah_a = image_alpha; mp_ah = true; }
        else if (image_alpha != 0) mp_ah_a = image_alpha;      // the game changed it meanwhile: remember that
        image_alpha = 0;
    }
    else if (mp_ah)
    {
        image_alpha = (mp_ah_a > 0) ? mp_ah_a : 1;
        mp_ah = false;
    }
}

/// Instance scope, from the Draw of objects that draw themselves at a fixed alpha (common.hooks):
/// is this instance hidden by DeltaCoop right now?
function mp_ah_hidden()
{
    try { return variable_instance_exists(id, "mp_ah") && mp_ah; }
    catch (e) { mp_error("mp_ah_hidden", e); return false; }
}

/// Is this instance shown (by the game and by us)?
function mp_shown(inst)
{
    return instance_exists(inst) && inst.visible && inst.image_alpha > 0;
}

/// Is the player of character ch here, in this room (this game's player, or their puppet)?
function mp_char_here(ch)
{
    var own = mp_owner_of(ch);
    if (own == 0) return false;
    if (own == global.mp_local_id) return instance_exists(obj_mainchara) && !mp_spectating();
    var inst = ds_map_find_value(global.mp_remotes, own);
    return !is_undefined(inst) && instance_exists(inst) && inst.net_visible != 0;
}

/// Story actors that stand in for a party member outside a scene - the game's NPC / marker copies
/// of Susie, Ralsei, Noelle (e.g. the puzzle rooms' obj_npc_facing Susie, obj_boxpuzzle_event's
/// markers). While that character's player is in this room, the player IS that character: the copy
/// is hidden (it keeps its collision and can still be talked to). Never during a scene or a battle.
function mp_standins_names() { return ["obj_npc_facing", "obj_marker"]; }

function mp_standins_step(busy)
{
    var free = !busy && !mp_in_battle();
    var names = mp_standins_names();
    for (var n = 0; n < array_length(names); n++)
    {
        var o = asset_get_index(names[n]);
        if (o < 0) continue;
        with (o)
        {
            if (object_index != o) continue;                      // children have their own reasons
            var c = mp_char_from_sprite(sprite_index);
            mp_alpha_hide(free && c >= 2 && mp_char_here(c));
        }
    }
}

// ---------------------------------------------------------------- followers follow Kris

/// Followers (obj_caterpillarchara) record the leader's trail. The game's leader is obj_mainchara - in a
/// session that is THIS game's player, whoever they play, so Ralsei walked behind Susie on Susie's screen
/// (playtest 2026-11-20). The followers' End Step reads its leader through these functions (common.hooks):
/// Kris's position - this game's player if we play Kris, else the Kris player's puppet in this room - and
/// the game's own leader during a scene or when Kris is not here.
function mp_lead_inst()
{
    if (global.mp_lead_frame == global.mp_frames) return global.mp_lead_cache;
    global.mp_lead_frame = global.mp_frames;
    global.mp_lead_cache = noone;
    if (!mp_active() || mp_ev_busy() || !instance_exists(obj_mainchara)) return noone;
    var k = mp_owner_of(1);
    if (k == 0 || k == global.mp_local_id) return noone;
    var inst = ds_map_find_value(global.mp_remotes, k);
    if (is_undefined(inst) || !instance_exists(inst) || inst.first || inst.net_visible == 0) return noone;
    global.mp_lead_cache = inst;
    return inst;
}

/// The Kris player's puppet in this room, also while a scene runs (mp_lead_inst is not: the followers
/// keep the scene's own order then). noone: we play Kris, nobody does, no session, or Kris is not here.
function mp_kris_inst()
{
    if (!mp_active()) return noone;
    var k = mp_owner_of(1);
    if (k == 0 || k == global.mp_local_id) return noone;
    var inst = ds_map_find_value(global.mp_remotes, k);
    if (is_undefined(inst) || !instance_exists(inst) || inst.first || inst.net_visible == 0) return noone;
    return inst;
}

/// Scenes that react to how KRIS moves (common.hooks: chapter 1's lobby chase, the closet, the Thrash
/// follower) read Kris's position and speed in every game - in a guest's game obj_mainchara is the
/// guest's own character (playtest 2026-11-20, story event 10: the lobby scene counts how much "the
/// player" ran and branched differently in the guest's game). Not Kris here: the local player (vanilla).
function mp_kris_x()  { try { var k = mp_kris_inst(); if (k != noone) return k.x; } catch (e) { mp_error("mp_kris_x", e); } return obj_mainchara.x; }
function mp_kris_y()  { try { var k = mp_kris_inst(); if (k != noone) return k.y; } catch (e) { mp_error("mp_kris_y", e); } return obj_mainchara.y; }
function mp_kris_px() { try { var k = mp_kris_inst(); if (k != noone) return variable_instance_exists(k, "mp_dx") ? k.mp_dx : 0; } catch (e) { mp_error("mp_kris_px", e); } return obj_mainchara.px; }
function mp_kris_py() { try { var k = mp_kris_inst(); if (k != noone) return variable_instance_exists(k, "mp_dy") ? k.mp_dy : 0; } catch (e) { mp_error("mp_kris_py", e); } return obj_mainchara.py; }

/// The followers get the puppet's NETWORK position (net_x / net_y: Kris's own positions, interpolated by the
/// helper, exactly still while Kris stands still) - not the drawn x / y, which eases halfway to net_x every
/// frame. The follower code adds a trail point whenever the leader's x / y differs from the last point; the
/// easing kept making ever smaller steps for many frames after Kris stopped, every one a trail point, so the
/// trail collapsed onto Kris and Ralsei stood inside Kris (playtest 2026-11-20 evening, host's screen, 19:18).
function mp_lead_x()
{
    try { var l = mp_lead_inst(); if (l != noone) return l.net_x; }
    catch (e) { mp_error("mp_lead_x", e); }
    return obj_mainchara.x;
}

function mp_lead_y()
{
    try { var l = mp_lead_inst(); if (l != noone) return l.net_y; }
    catch (e) { mp_error("mp_lead_y", e); }
    return obj_mainchara.y;
}

function mp_lead_facing()
{
    try { var l = mp_lead_inst(); if (l != noone) return clamp(l.net_facing, 0, 3); }
    catch (e) { mp_error("mp_lead_facing", e); }
    return global.facing;
}

/// The leader changed (Kris's puppet arrived or left, a scene began or ended): the followers' trail is
/// laid again from the new leader to where they stand, the way scr_caterpillar_interpolate does, so they
/// walk over instead of retracing the old leader's path.
function mp_lead_step()
{
    if (!instance_exists(obj_mainchara)) exit;            // a store room / pre-game: no player, no followers to lead
    var l = mp_lead_inst();
    if (l == global.mp_lead_last) exit;
    global.mp_lead_last = l;
    var lx = mp_lead_x(), ly = mp_lead_y(), lf = mp_lead_facing();
    with (obj_caterpillarchara)
    {
        if (!variable_instance_exists(id, "remx") || !variable_instance_exists(id, "target")) continue;
        var n = array_length(remx);
        var tg = max(1, target);
        for (var i = 0; i < n; i++)
        {
            var t = min(1, i / tg);
            remx[i] = lx + ((x - lx) * t);
            remy[i] = ly + ((y - ly) * t);
            if (is_array(facing) && i < array_length(facing)) facing[i] = lf;
        }
    }
}

/// Session over: give obj_mainchara and the followers back to the game.
function mp_chars_restore()
{
    global.mp_lead_last = noone;
    with (obj_mainchara)
    {
        mp_alpha_hide(false);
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
    with (obj_caterpillarchara) mp_alpha_hide(false);
    var names = mp_standins_names();
    for (var n = 0; n < array_length(names); n++)
    {
        var o = asset_get_index(names[n]);
        if (o >= 0) with (o) mp_alpha_hide(false);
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

    if (online) mp_pst_position(pid, rx, ry, rroom);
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
    label_x = x;
    label_y = y;
}

function mp_remote_step()
{
    // The sidecar already interpolates between snapshots; a light local ease absorbs
    // the difference between its 60 Hz feed and the game's 30 fps. Big jumps snap.
    if (first || point_distance(x, y, net_x, net_y) > 80) { x = net_x; y = net_y; first = false; mp_dx = 0; mp_dy = 0; }
    else { var ox = x, oy = y; x += (net_x - x) * 0.5; y += (net_y - y) * 0.5; mp_dx = x - ox; mp_dy = y - oy; }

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
    if (net_visible == 0 || mp_ev_busy()) exit;
    var sx = (net_xscale == 0) ? 1 : net_xscale;
    var sy = (net_yscale == 0) ? 1 : net_yscale;
    var w = 20 * abs(sx);
    var dx = 0, dy = 0;
    if (net_sprite >= 0 && sprite_exists(net_sprite))
    {
        // same feet alignment as the local player (see mp_skin_offset)
        var ch = mp_char_from_sprite(net_sprite);
        if (ch > 1)
        {
            var off = global.mp_skin_off[ch][(abs(sx) >= 2) ? 1 : 0];
            dx = off[0] * sx; dy = off[1] * sy;
        }
        var frames = sprite_get_number(net_sprite);
        draw_sprite_ext(net_sprite, (frames > 0) ? (floor(net_image) mod frames) : 0, x + dx, y + dy, sx, sy, 0, c_white, 1);
        w = sprite_get_width(net_sprite) * abs(sx);
    }
    if (!global.mp_prefs.names && !global.mp_prefs.markers) exit;
    // Name label: a fixed distance above the sprite's top edge (DELTARUNE sprites have a
    // top-left origin, so y IS the top). The offset scales with the world, not the sprite.
    var k = (global.darkzone == 1) ? 1 : 0.5;
    scr_84_set_draw_font("main");
    draw_set_halign(fa_center);
    draw_set_valign(fa_bottom);
    var mem = mp_member(pid);
    var col = is_undefined(mem) ? c_white : mp_char_color(mem.char);
    var lx = x + dx + (w * 0.5);
    var ly = y + dy - (4 * k);
    if (global.mp_prefs.markers)
    {
        draw_set_color(col);
        draw_triangle(lx - (3 * k), ly - (1 * k), lx + (3 * k), ly - (1 * k), lx, ly + (2 * k), false);
        ly -= 3 * k;
    }
    // the name itself is drawn on the GUI layer (crisp text at any window size): see
    // mp_draw_name_labels - remember where it goes
    label_x = lx;
    label_y = ly;
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
}


/// Where the game's picture is on the GUI layer: [x, y, w, h]. The picture is the application surface
/// scaled by global.window_scale (min of the window/surface ratios; whole numbers on consoles) and centred
/// in the window, with black bars around it (fullscreen, other aspect ratios; the screen border on consoles).
/// Two cases for the GUI layer:
///   * it spans the whole window (GUI size == window size): the picture is that centred rectangle;
///   * it has its own size (GameMaker letterboxes it onto the picture with the application surface): the
///     picture is the whole GUI layer - anything drawn outside [0, gw] x [0, gh] lands on the bars.
function mp_game_rect_gui(gw, gh, ww, wh, sw, sh, sc)
{
    if (ww <= 0 || wh <= 0 || sw <= 0 || sh <= 0) return [0, 0, gw, gh];
    if (abs(gw - ww) > 1 || abs(gh - wh) > 1) return [0, 0, gw, gh];
    if (sc <= 0) sc = min(ww / sw, wh / sh);
    var pw = sw * sc, ph = sh * sc;
    return [floor((ww - pw) / 2), floor((wh - ph) / 2), pw, ph];
}

function mp_game_rect()
{
    var sc = variable_global_exists("window_scale") ? global.window_scale : 0;
    return mp_game_rect_gui(display_get_gui_width(), display_get_gui_height(), window_get_width(), window_get_height(),
                            surface_get_width(application_surface), surface_get_height(application_surface), sc);
}

/// A world position (in the room) on the GUI layer, through the camera into the game's picture.
/// undefined: outside the picture (never drawn over the bars / the border).
function mp_world_to_gui(wx, wy, rect, vx, vy, vw, vh)
{
    if (vw <= 0 || vh <= 0) return undefined;
    var px = rect[0] + ((wx - vx) / vw) * rect[2];
    var py = rect[1] + ((wy - vy) / vh) * rect[3];
    if (px < rect[0] || px > rect[0] + rect[2] || py < rect[1] || py > rect[1] + rect[3]) return undefined;
    return [px, py];
}

/// GUI layer: player names over the puppets, in the game's font at 1:1 pixels - inside the game's picture
/// only (brief task 3: before this the camera was stretched over the whole window, so in fullscreen or with
/// a border the names drifted out of the picture and were drawn over the black bars).
function mp_draw_name_labels(s)
{
    if (!global.mp_prefs.names || mp_ev_busy()) exit;
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam);
    var vw = camera_get_view_width(cam), vh = camera_get_view_height(cam);
    if (vw <= 0 || vh <= 0) exit;
    var rect = mp_game_rect();
    var k = (rect[3] / 480) * 0.5;                     // the picture's scale, not the window's
    var tk = max(1, round(k));
    scr_84_set_draw_font("main");
    draw_set_halign(fa_center);
    draw_set_valign(fa_bottom);
    with (obj_mp_remote)
    {
        if (net_visible == 0) continue;
        var p = mp_world_to_gui(label_x, label_y, rect, vx, vy, vw, vh);
        if (is_undefined(p)) continue;
        var mem = mp_member(pid);
        var col = is_undefined(mem) ? c_white : mp_char_color(mem.char);
        // keep the whole text inside the picture (a name near the edge does not hang over the bar)
        var nm = mp_player_name(pid);
        var hw = string_width(nm) * tk * 0.5;
        var px = clamp(p[0], rect[0] + hw, rect[0] + rect[2] - hw);
        var py = max(p[1], rect[1] + (string_height(nm) * tk));
        mp_ui_text(px, py, nm, tk, col);
        mp_lbl_x = px; mp_lbl_y = py; mp_lbl_f = global.mp_frames;      // where it went (test dumps)
    }
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_draw_self()
{
    try { mp_draw_self_do(); }
    catch (e) { mp_error("mp_draw_self", e); draw_self(); }
}
