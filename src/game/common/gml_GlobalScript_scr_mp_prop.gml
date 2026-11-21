/// DeltaCoop — shared puzzle props (playtest 2026-11-20, items 8 and 11).
///
/// DELTARUNE's puzzles keep their state in the room's objects (a box's position, the suits row, the eye
/// switches), driven by the LOCAL player: pressing a button, pushing a box, standing on a tile. In a session
/// only the game of the player who did it changed, so the puzzle was solved in one game and not the other.
///
/// One mechanism for every puzzle object (extensible: mp_prop_define, also for mods):
///   * ACTIONS - interacting with a registered prop (Z) is applied in our game at once (prediction) and
///     sent to the host; the host applies it in its game and passes it on to everybody else, in its order
///     (game message 52). Receivers run the same action on the same instance: the object's own User
///     Event 0, or for a pushable box the same 8-px steps (without taking the receiver's controls).
///   * FEET - tiles that react to who stands on them (glow tiles, box tiles) are pressed in every game by
///     every player standing there: the others' puppets count like the local player (their feet = Kris's
///     collision box at their position).
///   * STATE - the host sends the registered state of the props in its room (game message 53) when it
///     changes and every 2 s; the others take the host's values (host authority). A prop this game itself
///     moved in the last 1.5 s keeps its predicted value until the host's answer can have arrived.
///   * COMPLETION follows: every game's own puzzle controller sees the same state and runs its own
///     "solved" code (spikes, blocks, flags); the flags themselves are shared world state anyway.
/// Instances are matched by object and their place in the room's creation order (the same in every game).

function mp_prop_init()
{
    global.mp_props = ds_map_create();            // object name -> { act, vars, feet }
    global.mp_prop_pred = ds_map_create();        // key -> current_time of our own action on it
    global.mp_prop_state_sig = "";
    global.mp_prop_state_t = 0;
    global.mp_prop_seq = 0;
    global.mp_prop_applying = false;               // running somebody else's action here
    // Chapter 1's puzzles (names missing in a chapter are simply never found)
    mp_prop_define("obj_pushableblock",        { act: "push", vars: ["x", "y"], feet: false });
    mp_prop_define("obj_suitspuzz_button",     { act: "event0", vars: [], feet: false });
    mp_prop_define("obj_suitspuzz",            { act: "", vars: ["suit", "cur_s", "won", "reset", "swap"], feet: false });
    mp_prop_define("obj_darkeyepuzzle_switch", { act: "event0", vars: [], feet: false });
    mp_prop_define("obj_darkeyepuzzle",        { act: "", vars: ["eye"], feet: false });
    mp_prop_define("obj_glowtilepuzz",         { act: "event0", vars: [], feet: false });
    mp_prop_define("obj_glowtile",             { act: "", vars: [], feet: true });
    mp_prop_define("obj_blocktile",            { act: "", vars: [], feet: true });
    // Chapter 2 (milestone 19). Their own Step tests the feet (mp_feet_meeting, common.hooks). LATCHES stay
    // pressed once stepped on: a press seen in any game is reported through the host, the others replay it
    // as one forced feet contact so the object's own code runs its effects (force field, mouse score, sound).
    mp_prop_define("obj_ch2_blue_button",      { act: "", vars: ["pressed"], latch: "pressed" });
    mp_prop_define("obj_mice2Switch",          { act: "", vars: ["toggle"], latch: "toggle" });
    mp_prop_define("obj_mice3_platSwitch",     { act: "", vars: ["toggle"], latch: "toggle" });
    // The keyboard puzzle: only the host's game types letters (every player's feet count there); it sends
    // each letter in order, so every game types the same word and wins / fails the same way.
    mp_prop_define("obj_ch2_keyboardpuzzle_tile",       { act: "", vars: [] });
    mp_prop_define("obj_ch2_keyboardpuzzle_controller", { act: "", vars: ["currentString", "letterCount"], idle: "con" });
    // Chapters 4-5 (milestone 20): floor switches; one-time switches (pushonce) latch, the others are
    // momentary (everybody's feet count; their flags are shared world state).
    mp_prop_define("obj_floorswitch",          { act: "", vars: ["pressed"], latch: "pressed", latch_when: "pushonce" });
}

/// Register a puzzle object. opts: { act: "" | "event0" | "push", vars: [names], feet: bool,
///   latch: "" | a variable that turns 1 when stepped on and stays (the host's 1 is replayed as a step),
///   idle: "" | a variable that must be 0 here before the host's values are taken (a running sequence),
///   latch_when: "" | the latch only applies to instances whose variable of this name is true }.
function mp_prop_define(object_name, opts)
{
    var o = { act: "", vars: [], feet: false, latch: "", idle: "", latch_when: "" };
    var names = variable_struct_get_names(opts);
    for (var i = 0; i < array_length(names); i++) variable_struct_set(o, names[i], variable_struct_get(opts, names[i]));
    ds_map_replace(global.mp_props, object_name, o);
}

function mp_prop_kind(inst)
{
    if (!instance_exists(inst)) return undefined;
    return ds_map_find_value(global.mp_props, object_get_name(inst.object_index));
}

/// "name#n": the n-th instance of that object in this room (creation order - the same in every game).
function mp_prop_key(inst)
{
    var o = inst.object_index;
    var n = instance_number(o);
    for (var i = 0; i < n; i++) if (instance_find(o, i) == inst) return object_get_name(o) + "#" + string(i);
    return "";
}

function mp_prop_find(key)
{
    var p = string_pos("#", key);
    if (p <= 0) return noone;
    var o = asset_get_index(string_copy(key, 1, p - 1));
    var n = real(string_delete(key, 1, p));
    if (o < 0 || n < 0 || n >= instance_number(o)) return noone;
    return instance_find(o, n);
}

// ---------------------------------------------------------------- actions

/// scr_interact hook (via mp_on_interact): the local player pressed Z on inst. True when it is a prop.
function mp_prop_on_interact(inst)
{
    var k = mp_prop_kind(inst);
    if (is_undefined(k) || k.act == "") return false;
    if (global.mp_prop_applying) return true;            // our own replay of somebody else's action
    var key = mp_prop_key(inst);
    if (key == "") return false;
    global.mp_replay_quiet = global.mp_frames + 20;      // a puzzle press is not a party scene
    // a push is shared when the box really starts moving (the game's own checks decide: mp_prop_push_detect)
    if (k.act == "push") return true;
    ds_map_replace(global.mp_prop_pred, key, current_time);
    mp_prop_send_act(global.mp_local_id, key, k.act, 0, mp_is_host() ? 0 : 255, -1);
    mp_log("prop: " + key + " " + k.act);
    return true;
}

function mp_prop_send_act(origin, key, act, f, target, except)
{
    if (target == -2)
    {
        // host passing an action on: everybody except the origin
        var m = global.mp_lobby.members;
        for (var i = 0; i < array_length(m); i++)
        {
            if (m[i].pid == global.mp_local_id || m[i].pid == except || !m[i].online) continue;
            mp_prop_send_act(origin, key, act, f, m[i].pid, -1);
        }
        exit;
    }
    var b = mp_msg_begin(52);
    buffer_write(b, buffer_u8, origin);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_string, act);
    buffer_write(b, buffer_u8, f);
    buffer_write(b, buffer_u16, room);
    mp_msg_send(1, target);
}

function mp_prop_on_act(from, buf)
{
    var origin = buffer_read(buf, buffer_u8);
    var key = buffer_read(buf, buffer_string);
    var act = buffer_read(buf, buffer_string);
    var f = buffer_read(buf, buffer_u8);
    var rm = buffer_read(buf, buffer_u16);
    if (mp_is_host())
    {
        if (from != origin) exit;                        // a guest only reports its own actions
        if (act == "kbd") exit;                          // letters are typed by the host's game only
        if (act == "win") exit;                          // rounds are won by the host's puzzle only (mp_glow_round)
        if (rm == room) mp_prop_apply(key, act, f, origin);
        mp_prop_send_act(origin, key, act, f, -2, origin);
        global.mp_prop_state_sig = "";                   // the state changes: tell everybody soon
        exit;
    }
    if (from != 1 || origin == global.mp_local_id || rm != room) exit;
    mp_prop_apply(key, act, f, origin);
}

function mp_prop_apply(key, act, f, origin)
{
    var inst = mp_prop_find(key);
    if (inst == noone || !instance_exists(inst)) { mp_log("prop: no " + key + " here"); exit; }
    var k = mp_prop_kind(inst);
    if (is_undefined(k)) exit;
    if (act == "feet" && k.latch != "") { mp_prop_force_feet(inst, k); exit; }
    if (act == "kbd") { mp_kbd_apply(inst); exit; }
    if (act == "win") { inst.mp_win_to = variable_instance_exists(inst, "mp_win_to") ? max(inst.mp_win_to, f) : f; exit; }
    if (k.act != act) exit;
    mp_log("prop: P" + string(origin) + " " + act + " " + key + " - same here");
    global.mp_prop_applying = true;
    if (act == "event0") with (inst) event_user(0);
    else if (act == "push") with (inst) { mp_push_dir = f; mp_push_n = 5; var bs = asset_get_index("spr_npc_block"); if (bs >= 0) sprite_index = bs; }
    global.mp_prop_applying = false;
}

// ---------------------------------------------------------------- per frame

function mp_prop_step()
{
    if (!mp_active()) exit;
    // pushes we replay: the same 8 px per frame for 5 frames the game uses, without taking anybody's controls
    mp_prop_push_detect();
    mp_prop_push_step();
    mp_prop_feet_step();
    mp_prop_latch_step();
    mp_prop_state_step();
}

/// A latch (opts.latch) turned on in OUR game: report it (the host passes it on), unless it was the
/// replay of somebody else's press.
function mp_prop_latch_step()
{
    var kinds = ds_map_keys_to_array(global.mp_props);
    for (var i = 0; i < array_length(kinds); i++)
    {
        var k = ds_map_find_value(global.mp_props, kinds[i]);
        if (k.latch == "") continue;
        var o = asset_get_index(kinds[i]);
        if (o < 0 || !instance_exists(o)) continue;
        var lv = k.latch;
        var lw = k.latch_when;
        with (o)
        {
            if (!mp_prop_latches(id, lw)) continue;
            var on = variable_instance_exists(id, lv) && variable_instance_get(id, lv) != 0;
            if (!variable_instance_exists(id, "mp_latch_prev")) { mp_latch_prev = on; continue; }
            if (on && !mp_latch_prev)
            {
                var key = mp_prop_key(id);
                if (variable_instance_exists(id, "mp_latch_quiet") && mp_latch_quiet) mp_latch_quiet = false;
                else
                {
                    ds_map_replace(global.mp_prop_pred, key, current_time);
                    mp_prop_send_act(global.mp_local_id, key, "feet", 0, mp_is_host() ? 0 : 255, -1);
                    mp_log("prop: " + key + " stepped on (" + lv + ")");
                }
            }
            mp_latch_prev = on;
        }
    }
}

/// Somebody else's press of a latch: a forced feet contact (1 s: the object may be waiting for the
/// game's interact state), so its own Step runs its own effects. Already on: nothing to do.
/// Does this instance latch (opts.latch_when: only those whose variable of that name is true)?
function mp_prop_latches(inst, latch_when)
{
    if (latch_when == "") return true;
    return variable_instance_exists(inst, latch_when) && variable_instance_get(inst, latch_when);
}

function mp_prop_force_feet(inst, k)
{
    if (!instance_exists(inst) || !mp_prop_latches(inst, k.latch_when)) exit;
    if (variable_instance_exists(inst, k.latch) && variable_instance_get(inst, k.latch) != 0) exit;
    inst.mp_feet_force = global.mp_frames + 30;
    inst.mp_latch_quiet = true;
    mp_log("prop: " + mp_prop_key(inst) + " pressed by another player - same here");
}

/// A box started moving in OUR game (the game's own push: movecourse 0 -> 1): share it.
function mp_prop_push_detect()
{
    var o = asset_get_index("obj_pushableblock");
    if (o < 0) exit;
    with (o)
    {
        var mc = variable_instance_exists(id, "movecourse") ? movecourse : 0;
        if (!variable_instance_exists(id, "mp_mc_prev")) mp_mc_prev = mc;
        if (mc == 1 && mp_mc_prev == 0)
        {
            var key = mp_prop_key(id);
            ds_map_replace(global.mp_prop_pred, key, current_time);
            mp_prop_send_act(global.mp_local_id, key, "push", clamp(movedir, 0, 3), mp_is_host() ? 0 : 255, -1);
            mp_log("prop: " + key + " push dir " + string(movedir));
        }
        mp_mc_prev = mc;
    }
}

function mp_prop_push_step()
{
    var o = asset_get_index("obj_pushableblock");
    if (o < 0) exit;
    with (o)
    {
        if (!variable_instance_exists(id, "mp_push_n") || mp_push_n <= 0) continue;
        if (mp_push_dir == 1) x += 8;
        if (mp_push_dir == 0) y += 8;
        if (mp_push_dir == 2) y -= 8;
        if (mp_push_dir == 3) x -= 8;
        mp_push_n -= 1;
    }
}

/// The others' feet press tiles here as our own player's do (the tile's own "stepped on" event).
function mp_prop_feet_step()
{
    if (!instance_exists(obj_mainchara) || mp_in_battle()) exit;
    var p = obj_mainchara;
    // Kris's collision box relative to the player position (everybody walks with Kris's box)
    var bl = p.bbox_left - p.x, bt = p.bbox_top - p.y, br = p.bbox_right - p.x, bb = p.bbox_bottom - p.y;
    var kinds = ds_map_keys_to_array(global.mp_props);
    for (var i = 0; i < array_length(kinds); i++)
    {
        var k = ds_map_find_value(global.mp_props, kinds[i]);
        if (!k.feet) continue;
        var o = asset_get_index(kinds[i]);
        if (o < 0 || !instance_exists(o)) continue;
        with (obj_mp_remote)
        {
            if (!mp_puppet_counts()) continue;
            var hit = collision_rectangle(x + bl, y + bt, x + br, y + bb, o, false, true);
            if (hit != noone) with (hit) event_user(7);
        }
    }
}

/// Host: the registered state of the props in our room, when it changes and every 2 s.
function mp_prop_state_step()
{
    if (!mp_is_host()) exit;
    var entries = mp_prop_collect();
    if (array_length(entries) == 0) exit;
    var sig = json_stringify(entries);
    if (sig == global.mp_prop_state_sig && current_time - global.mp_prop_state_t < 2000) exit;
    // a box still moving: wait until it rests
    var o = asset_get_index("obj_pushableblock");
    if (o >= 0) { var moving = false; with (o) if ((variable_instance_exists(id, "movecourse") && movecourse == 1) || (variable_instance_exists(id, "mp_push_n") && mp_push_n > 0)) moving = true; if (moving) exit; }
    global.mp_prop_state_sig = sig;
    global.mp_prop_state_t = current_time;
    var b = mp_msg_begin(53);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, sig);
    mp_msg_send(1, 0);
}

/// [[key, [values...]], ...] for every registered prop with state in this room.
function mp_prop_collect()
{
    var out = [];
    var kinds = ds_map_keys_to_array(global.mp_props);
    array_sort(kinds, true);
    for (var i = 0; i < array_length(kinds); i++)
    {
        var k = ds_map_find_value(global.mp_props, kinds[i]);
        if (array_length(k.vars) == 0) continue;
        var o = asset_get_index(kinds[i]);
        if (o < 0) continue;
        var n = instance_number(o);
        for (var j = 0; j < n; j++)
        {
            var inst = instance_find(o, j);
            var vals = [];
            for (var v = 0; v < array_length(k.vars); v++)
                array_push(vals, variable_instance_exists(inst, k.vars[v]) ? variable_instance_get(inst, k.vars[v]) : undefined);
            array_push(out, [kinds[i] + "#" + string(j), vals]);
        }
    }
    return out;
}

function mp_prop_on_state(from, buf)
{
    var rm = buffer_read(buf, buffer_u16);
    var sig = buffer_read(buf, buffer_string);
    if (from != 1 || mp_is_host() || rm != room) exit;
    var entries = undefined;
    try { entries = json_parse(sig); } catch (e) { entries = undefined; }
    if (!is_array(entries)) exit;
    var fixed = 0;
    for (var i = 0; i < array_length(entries); i++)
    {
        var key = entries[i][0];
        var vals = entries[i][1];
        var pt = ds_map_find_value(global.mp_prop_pred, key);
        if (!is_undefined(pt) && current_time - pt < 1500) continue;        // our own action is on its way
        var inst = mp_prop_find(key);
        if (inst == noone) continue;
        var k = mp_prop_kind(inst);
        if (is_undefined(k) || array_length(k.vars) != array_length(vals)) continue;
        if ((variable_instance_exists(inst, "movecourse") && inst.movecourse == 1) || (variable_instance_exists(inst, "mp_push_n") && inst.mp_push_n > 0)) continue;
        if (k.idle != "" && variable_instance_exists(inst, k.idle) && variable_instance_get(inst, k.idle) != 0) continue;   // its own sequence runs here
        for (var v = 0; v < array_length(vals); v++)
        {
            if (is_undefined(vals[v])) continue;
            if (k.vars[v] == k.latch)
            {
                if (!mp_prop_latches(inst, k.latch_when)) continue;     // a momentary switch: the feet decide
                // a latch is never released by the host's state; pressed there = replayed here
                var lon = variable_instance_exists(inst, k.latch) && variable_instance_get(inst, k.latch) != 0;
                var forcing = variable_instance_exists(inst, "mp_feet_force") && inst.mp_feet_force >= global.mp_frames;
                if (vals[v] != 0 && !lon && !forcing) { mp_prop_force_feet(inst, k); fixed += 1; }
                continue;
            }
            var cur = variable_instance_exists(inst, k.vars[v]) ? variable_instance_get(inst, k.vars[v]) : undefined;
            if (!mp_prop_same(cur, vals[v])) { variable_instance_set(inst, k.vars[v], vals[v]); fixed += 1; }
        }
    }
    if (fixed > 0) mp_log("prop: took " + string(fixed) + " value(s) from the host's puzzle state");
}

/// Same value (numbers with a tolerance, arrays element by element).
function mp_prop_same(a, b)
{
    if (is_array(a) && is_array(b))
    {
        if (array_length(a) != array_length(b)) return false;
        for (var i = 0; i < array_length(a); i++) if (!mp_prop_same(a[i], b[i])) return false;
        return true;
    }
    if (is_array(a) || is_array(b)) return false;
    if (is_string(a) || is_string(b)) return string(a) == string(b);
    if (is_undefined(a) || is_undefined(b)) return is_undefined(a) == is_undefined(b);
    return abs(a - b) < 0.001;
}

// ---------------------------------------------------------------- feet on chapter 2+ puzzles

/// Instance scope, from a puzzle object's own Step (common.hooks, chapter 2): is the local player OR
/// another player standing on this instance? Chapter 2's pressure switches, keyboard tiles and the blue
/// button test place_meeting(x, y, obj_mainchara); in a session the other players' puppets (with Kris's
/// collision box, as everybody walks with it) count too.
function mp_feet_meeting(px, py)
{
    if (place_meeting(px, py, obj_mainchara)) return true;
    if (variable_instance_exists(id, "mp_feet_force") && mp_feet_force >= global.mp_frames) return true;   // another player's press
    try { return mp_feet_remote_on(id); }
    catch (e) { mp_error("mp_feet_meeting", e); return false; }
}

/// Instance scope, from a tile whose step ANSWERS something (chapter 3's quiz tiles, common.hooks): only
/// the Kris player's feet count, in every game - so every game takes the same answer. Nobody plays Kris:
/// the host's feet. Alone: the local player (vanilla).
function mp_feet_kris(px, py)
{
    try
    {
        if (!mp_active() || !instance_exists(obj_mainchara)) return place_meeting(px, py, obj_mainchara);
        var k = mp_owner_of(1);
        if (k == 0) k = 1;
        if (k == global.mp_local_id) return place_meeting(px, py, obj_mainchara);
        return mp_feet_of(id, k);
    }
    catch (e) { mp_error("mp_feet_kris", e); return place_meeting(px, py, obj_mainchara); }
}

/// Is player pid's puppet (Kris's collision box at its position) over `inst`?
function mp_feet_of(inst, pid)
{
    var p = ds_map_find_value(global.mp_remotes, pid);
    if (is_undefined(p) || !instance_exists(p) || p.first || p.net_visible == 0) return false;
    var m = obj_mainchara;
    var bl = m.bbox_left - m.x, bt = m.bbox_top - m.y, br = m.bbox_right - m.x, bb = m.bbox_bottom - m.y;
    var hit = false;
    with (p) hit = collision_rectangle(x + bl, y + bt, x + br, y + bb, inst, false, false) != noone;
    return hit;
}

/// Is a visible remote player's collision box (Kris's box at their position) over `inst`?
function mp_feet_remote_on(inst)
{
    if (!mp_active() || !instance_exists(obj_mainchara) || mp_in_battle()) return false;
    var p = obj_mainchara;
    var bl = p.bbox_left - p.x, bt = p.bbox_top - p.y, br = p.bbox_right - p.x, bb = p.bbox_bottom - p.y;
    var hit = false;
    with (obj_mp_remote)
    {
        if (!mp_puppet_counts()) continue;
        if (collision_rectangle(x + bl, y + bt, x + br, y + bb, inst, false, false) != noone) { hit = true; break; }
    }
    return hit;
}

// ---------------------------------------------------------------- the keyboard puzzle (chapter 2)

/// Tile scope, from obj_ch2_keyboardpuzzle_tile's Step in place of "with (controller) event_user(0)"
/// (common.hooks); the tile has just set the controller's addString / lastPressedTile. Alone: the game's
/// own letter. In a session only the host's game types (everybody's feet count there) and sends it.
function mp_kbd_letter()
{
    var ctrl = asset_get_index("obj_ch2_keyboardpuzzle_controller");
    if (ctrl < 0) exit;
    var shared = false;
    try { shared = mp_active() && !global.mp_prop_applying; } catch (e) { shared = false; }
    if (!shared) { with (ctrl) event_user(0); exit; }
    try
    {
        if (!mp_is_host()) exit;                          // the host's game decides; its letter comes
        with (ctrl) event_user(0);
        var key = mp_prop_key(id);
        mp_prop_send_act(global.mp_local_id, key, "kbd", 0, 0, -1);
        mp_log("prop: letter " + string(myString) + " (" + key + ")");
    }
    catch (e) { mp_error("mp_kbd_letter", e); }
}

/// The host typed the letter of this tile: the same here (the controller's own letter event).
function mp_kbd_apply(tile)
{
    var ctrl = asset_get_index("obj_ch2_keyboardpuzzle_controller");
    if (ctrl < 0 || !instance_exists(ctrl) || !instance_exists(tile) || !variable_instance_exists(tile, "myString")) exit;
    global.mp_prop_applying = true;
    with (ctrl) { addString = tile.myString; lastPressedTile = tile; event_user(0); }
    global.mp_prop_applying = false;
    mp_log("prop: host typed " + string(tile.myString));
}


// ---------------------------------------------------------------- 0.11.1: one body per party member

/// Does this body (obj_mainchara or one of the game's followers) stand for a party member on a floor tile?
/// DeltaCoop hides (mp_alpha_hide) the game's follower of a character a player plays - that player IS the
/// character, here as obj_mainchara or as their puppet - and a watching player's own obj_mainchara. A hidden
/// body kept its collision, and chapter 1's glow tiles (and block tiles) counted it: in the host's game Kris +
/// the hidden Ralsei follower + the Ralsei player's puppet made THREE bodies, so two players solved the
/// three-character puzzle of room_field_puzzle2 without Susie, her reunion in room_field_getsusie was skipped
/// and both games crashed later (playtest 2026-11-21, 07:02). A hidden body never presses a tile.
/// Alone (no session nothing is ever hidden): always true - vanilla.
function mp_feet_counts(inst)
{
    try { return !(instance_exists(inst) && variable_instance_exists(inst, "mp_ah") && inst.mp_ah); }
    catch (e) { mp_error("mp_feet_counts", e); return true; }
}

/// obj_mp_remote scope: does this puppet stand for a party member here? Shown, placed, and its player's
/// character is in the party (a watching player is never a stand-in for a missing character).
function mp_puppet_counts()
{
    if (net_visible == 0 || first) return false;
    return mp_char_present(mp_char_of(pid));
}

/// obj_glowtilepuzz scope (common.hooks: its Step's "every lit tile is stepped on" test). In a session only
/// the HOST's puzzle decides that a round is won - the bodies on the tiles are not exactly the same in every
/// game (the others are puppets, a little late). The host tells everybody (game message 52, act "win", f =
/// rounds won after this one); every other game then wins that round in its own controller: the same lit
/// tiles next, the same sounds, the shake and the plot. A guest's own count never wins a round.
/// Alone: the game's own test.
function mp_glow_round(won_here)
{
    try
    {
        if (!mp_active()) return won_here;
        var key = mp_prop_key(id);
        if (mp_is_host())
        {
            if (won_here && key != "")
            {
                mp_prop_send_act(global.mp_local_id, key, "win", clamp(wonamt + 1, 0, 255), 0, -1);
                mp_log("prop: " + key + " round " + string(wonamt + 1) + " of " + string(wonmax) + " won");
            }
            return won_here;
        }
        if (!variable_instance_exists(id, "mp_win_to") || mp_win_to <= wonamt) return false;
        wonamt = mp_win_to - 1;                         // a round we missed: the host's count wins
        mp_log("prop: " + key + " round " + string(mp_win_to) + " won by the host's puzzle - same here");
        return true;
    }
    catch (e) { mp_error("mp_glow_round", e); return won_here; }
}
