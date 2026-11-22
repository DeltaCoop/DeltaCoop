/// DeltaCoop — the SOULs of the players, drawn as the game's own heart (0.12, playtest 2026-11-22).
///
/// The battle SOUL is obj_heart, whose sprite is spr_dodgeheart in every chapter: 20 x 20, a 16-pixel red heart
/// with a 2-pixel black outline (invisible on the black battle box). Since 0.7 a player who is not Kris saw their
/// own SOUL repainted with gpu_set_fog - fog paints EVERY opaque pixel, so the black outline turned into the soul
/// colour as well: a 20-pixel blob instead of the 16-pixel heart, rounder and thicker than the game's (the
/// "chunky" heart; screenshot builds/tests hearts_roles, host Susie). The other players' SOULs were spr_heart
/// (no outline, 16 x 16 - drawn 2 pixels off the real position) fogged with the character's NAME colour: Kris's
/// was blue.
///
/// Now every SOUL drawn by DeltaCoop is the game's own sprite (obj_heart's) with only its red pixels recoloured,
/// brightness kept: the outline stays black, the shape, size, origin and frames are the game's. The recoloured
/// copies are made once per sprite and colour (pixels read from a surface, recoloured, made into a sprite).
/// Colours: the soul colours of mp_soul_color - Kris RED (the original heart, never recoloured, also when a guest
/// plays Kris and on the other players' screens), Susie purple, Ralsei green, Noelle yellow. Single player: the
/// game draws its own heart; nothing here runs.

function mp_heart_init()
{
    global.mp_heart_cache = ds_map_create();     // "sprite:colour" -> recoloured sprite
    global.mp_heart_order = -1;                  // byte of red in a surface pixel (calibrated once)
}

/// The SOUL sprite of the game (obj_heart's own sprite; spr_heart only if a build had none).
function mp_heart_base()
{
    var s = object_get_sprite(obj_heart);
    if (s >= 0 && sprite_exists(s)) return s;
    var h = asset_get_index("spr_heart");
    return (h >= 0 && sprite_exists(h)) ? h : -1;
}

/// The colour a character's SOUL is drawn in (Kris: the original red).
function mp_heart_color(ch)
{
    return mp_soul_color(ch);
}

/// Sprite `base` with its red pixels in the soul colour of character `ch` (Kris / unknown: `base` itself).
/// Must run in a Draw event (surfaces).
function mp_heart_sprite(base, ch)
{
    if (base < 0 || !sprite_exists(base)) return base;
    var col = mp_heart_color(ch);
    if (col == c_red) return base;                       // Kris: the game's own heart, untouched
    var key = string(base) + ":" + string(col);
    var c = ds_map_find_value(global.mp_heart_cache, key);
    if (!is_undefined(c) && sprite_exists(c)) return c;
    var made = mp_heart_recolour(base, col);
    ds_map_replace(global.mp_heart_cache, key, made);
    return made;
}

/// Which byte of a surface pixel (buffer_get_surface) holds red: 0 (RGBA) or 2 (BGRA).
function mp_heart_red_byte()
{
    if (global.mp_heart_order >= 0) return global.mp_heart_order;
    var s = surface_create(1, 1);
    surface_set_target(s);
    draw_clear_alpha(c_red, 1);
    surface_reset_target();
    var b = buffer_create(4, buffer_fixed, 1);
    buffer_get_surface(b, s, 0);
    global.mp_heart_order = (buffer_peek(b, 0, buffer_u8) > 200) ? 0 : 2;
    buffer_delete(b);
    surface_free(s);
    return global.mp_heart_order;
}

/// Is a pixel part of the heart's red (not its black outline, not a white flash frame)?
function mp_heart_is_red(r, g, b)
{
    return r >= 48 && r > g + 40 && r > b + 40;
}

function mp_heart_recolour(base, col)
{
    var w = sprite_get_width(base), h = sprite_get_height(base), n = sprite_get_number(base);
    var xo = sprite_get_xoffset(base), yo = sprite_get_yoffset(base);
    var rb = mp_heart_red_byte();
    var bb = 2 - rb;                                     // blue's byte
    var cr = colour_get_red(col), cg = colour_get_green(col), cb = colour_get_blue(col);
    var out = -1;
    for (var f = 0; f < n; f++)
    {
        var s = surface_create(w, h);
        surface_set_target(s);
        draw_clear_alpha(c_black, 0);
        gpu_set_blendmode_ext(bm_one, bm_zero);          // the sprite's pixels as they are (colour and alpha)
        draw_sprite(base, f, xo, yo);
        gpu_set_blendmode(bm_normal);
        surface_reset_target();
        var buf = buffer_create(w * h * 4, buffer_fixed, 1);
        buffer_get_surface(buf, s, 0);
        for (var i = 0; i < w * h; i++)
        {
            var o = i * 4;
            var pr = buffer_peek(buf, o + rb, buffer_u8), pg = buffer_peek(buf, o + 1, buffer_u8), pb = buffer_peek(buf, o + bb, buffer_u8);
            if (buffer_peek(buf, o + 3, buffer_u8) == 0 || !mp_heart_is_red(pr, pg, pb)) continue;
            var k = pr / 255;                            // the red's brightness, kept
            buffer_poke(buf, o + rb, buffer_u8, round(cr * k));
            buffer_poke(buf, o + 1, buffer_u8, round(cg * k));
            buffer_poke(buf, o + bb, buffer_u8, round(cb * k));
        }
        buffer_set_surface(buf, s, 0);
        buffer_delete(buf);
        if (f == 0) out = sprite_create_from_surface(s, 0, 0, w, h, false, false, xo, yo);
        else sprite_add_from_surface(out, s, 0, 0, w, h, false, false);
        surface_free(s);
    }
    return (out >= 0) ? out : base;
}

/// A pixel test of a drawn heart (unit tests): the colour of pixel (px, py) of frame 0 of sprite `spr`.
function mp_heart_pixel(spr, px, py)
{
    var w = sprite_get_width(spr), h = sprite_get_height(spr);
    var s = surface_create(w, h);
    surface_set_target(s);
    draw_clear_alpha(c_black, 0);
    gpu_set_blendmode_ext(bm_one, bm_zero);
    draw_sprite(spr, 0, sprite_get_xoffset(spr), sprite_get_yoffset(spr));
    gpu_set_blendmode(bm_normal);
    surface_reset_target();
    var buf = buffer_create(w * h * 4, buffer_fixed, 1);
    buffer_get_surface(buf, s, 0);
    var rb = mp_heart_red_byte();
    var o = (py * w + px) * 4;
    var r = [buffer_peek(buf, o + rb, buffer_u8), buffer_peek(buf, o + 1, buffer_u8), buffer_peek(buf, o + 2 - rb, buffer_u8), buffer_peek(buf, o + 3, buffer_u8)];
    buffer_delete(buf);
    surface_free(s);
    return r;
}
