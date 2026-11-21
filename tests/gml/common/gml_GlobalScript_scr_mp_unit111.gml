/// DeltaCoop - GML unit tests for 0.11.1 (the three-character glow puzzle of room_field_puzzle2 solved by two
/// players; Susie's reunion skipped; the 07:02 crash). DEVELOPMENT ONLY (tests/gml).
/// Framework and conventions: gml_GlobalScript_scr_mp_unit.gml. Registered in mp_unit_run.

/// A glow tile, lit (the puzzle's current round wants it stepped on).
function mp_ut111_tile(px, py)
{
    var t = instance_create_depth(px, py, 0, asset_get_index("obj_glowtile"));
    t.active = 1; t.stepped = 0; t.stepbuffer = -1;
    return t;
}

// ---------------------------------------------------------------- one body per party member

function mp_ut111_bodies()
{
    // alone: nothing is hidden, every body counts (vanilla)
    var o = instance_create_depth(10, 10, 0, obj_mp_remote);
    mp_ut_eq(mp_feet_counts(o), true, "alone: a body counts");
    mp_ut_eq(mp_feet_counts(noone), true, "no instance: the game's own collision decides");
    // a body DeltaCoop hides (the follower of a played character, a watching player) never presses a tile
    mp_ut_session(1, 1, [[1, 1, true], [2, 3, true]]);
    with (o) mp_alpha_hide(true);
    mp_ut_eq(mp_feet_counts(o), false, "a hidden follower / watching player does not count (was: Ralsei counted twice)");
    with (o) mp_alpha_hide(false);
    mp_ut_eq(mp_feet_counts(o), true, "shown again: counts again");
    with (o) instance_destroy();
    // puppets: only for a character who is in the party
    global.char[0] = 1; global.char[1] = 3; global.char[2] = 0;         // Kris, Ralsei - Susie is not here
    mp_ut_session(1, 1, [[1, 1, true], [2, 3, true], [3, 2, true]]);
    var pr = mp_ut09_puppet(2, 100, 100);
    var ps = mp_ut09_puppet(3, 140, 100);
    with (pr) mp_ut_eq(mp_puppet_counts(), true, "the Ralsei player's puppet stands for Ralsei");
    with (ps) mp_ut_eq(mp_puppet_counts(), false, "the Susie player's puppet while Susie is not in the party: not a stand-in for her");
    ps.net_visible = 0;
    with (ps) mp_ut_eq(mp_puppet_counts(), false, "a hidden puppet never counts");
    global.char[1] = 2; global.char[2] = 3;
    ps.net_visible = 1;
    with (ps) mp_ut_eq(mp_puppet_counts(), true, "...Susie in the party: her player's puppet counts");
    with (obj_mp_remote) instance_destroy();
    ds_map_clear(global.mp_remotes);
}

/// The others' feet press tiles here (mp_prop_feet_step): one press per party member, none for a stand-in.
function mp_ut111_feet_step()
{
    var go = asset_get_index("obj_glowtile");
    if (go < 0) { mp_ut_ok(true, "no glow tiles in this chapter (skipped)"); exit; }
    global.char[0] = 1; global.char[1] = 3; global.char[2] = 0;
    mp_ut_session(1, 1, [[1, 1, true], [2, 3, true], [3, 2, true]]);
    var t1 = mp_ut111_tile(400, 400);
    var t2 = mp_ut111_tile(480, 400);
    // puppets stand with Kris's collision box at their position: put them over the tiles' centres
    var m = obj_mainchara;
    var cx = ((m.bbox_left + m.bbox_right) / 2) - m.x, cy = ((m.bbox_top + m.bbox_bottom) / 2) - m.y;
    var pr = mp_ut09_puppet(2, ((t1.bbox_left + t1.bbox_right) / 2) - cx, ((t1.bbox_top + t1.bbox_bottom) / 2) - cy);
    var ps = mp_ut09_puppet(3, ((t2.bbox_left + t2.bbox_right) / 2) - cx, ((t2.bbox_top + t2.bbox_bottom) / 2) - cy);
    mp_prop_feet_step();
    mp_ut_eq([t1.stepped, t2.stepped], [1, 0], "Ralsei's player presses a tile; the watching Susie player does not");
    with (go) instance_destroy();
    with (obj_mp_remote) instance_destroy();
    ds_map_clear(global.mp_remotes);
}

// ---------------------------------------------------------------- only the host's puzzle wins a round

function mp_ut111_round()
{
    var po = asset_get_index("obj_glowtilepuzz");
    if (po < 0) { mp_ut_ok(true, "no glow puzzle in this chapter (skipped)"); exit; }
    var c = instance_create_depth(-900, -900, 0, po);
    c.wonamt = 2; c.wonmax = 3;
    var key = mp_prop_key(c);
    // alone: the game's own test
    with (c) mp_ut_eq([mp_glow_round(true), mp_glow_round(false)], [true, false], "alone: the game's own test decides");
    // guest: its own count never wins
    mp_ut_session(2, 2, [[1, 1, true], [2, 3, true]]);
    with (c) mp_ut_eq(mp_glow_round(true), false, "guest: all lit tiles stepped in our game - not a win by itself");
    // a guest's report of a win is never taken by the host
    mp_ut_session(1, 1, [[1, 1, true], [2, 3, true]]);
    mp_ut_clear();
    var b = mp_ut_pb(); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "win"); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_u16, room);
    buffer_seek(b, buffer_seek_start, 0);
    mp_prop_on_act(2, b);
    buffer_delete(b);
    mp_ut_eq([variable_instance_exists(c, "mp_win_to"), array_length(mp_ut_msgs(52))], [false, 0], "host: a guest's 'win' is ignored and not passed on");
    // host: its own win is told to everybody (rounds won after it)
    mp_ut_clear();
    with (c) mp_ut_eq(mp_glow_round(true), true, "host: its own test decides");
    var ms = mp_ut_msgs(52);
    mp_ut_eq(array_length(ms), 1, "host: one 'win' message");
    if (array_length(ms) == 1)
    {
        var r = mp_ut_rd(ms[0].b, [buffer_u8, buffer_string, buffer_string, buffer_u8, buffer_u16]);
        mp_ut_eq([ms[0].target, r[1], r[2], r[3], r[4]], [0, key, "win", 3, room], "to everybody: the puzzle, 'win', 3 rounds won, room");
    }
    mp_ut_clear();
    with (c) mp_ut_eq(mp_glow_round(false), false, "host: no win, nothing sent");
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "...no message");
    // guest: the host's win is won here once, in our own controller
    mp_ut_session(2, 2, [[1, 1, true], [2, 3, true]]);
    mp_prop_apply(key, "win", 3, 1);
    with (c) mp_ut_eq(mp_glow_round(false), true, "guest: the host's win of round 3 is won here");
    mp_ut_eq(c.wonamt, 2, "...from round 3 (the controller then counts it: 3 of 3)");
    c.wonamt += 1;                                       // what the controller's own win code does
    with (c) mp_ut_eq(mp_glow_round(true), false, "...once (a late or repeated message wins nothing more)");
    mp_prop_apply(key, "win", 2, 1);
    with (c) mp_ut_eq(mp_glow_round(false), false, "an older 'win' (out of order) wins nothing");
    // a guest that missed a round takes the host's count
    c.wonamt = 0; c.mp_win_to = 0;
    mp_prop_apply(key, "win", 2, 1);
    with (c) mp_ut_eq(mp_glow_round(false), true, "a missed round: the host's count wins");
    mp_ut_eq(c.wonamt, 1, "...wonamt follows the host (then 2 of 3)");
    with (c) instance_destroy();
}

// ---------------------------------------------------------------- Susie's reunion (chapter 1)

function mp_ut111_susie()
{
    var keep_plot = global.plot;
    var keep_char = [global.char[0], global.char[1], global.char[2]];
    var ch1 = (mp_chapter_now() == 1);
    mp_ut_eq(mp_chapter_now(), variable_global_exists("chapter") ? global.chapter : global.mp_chapter, "the chapter is the game's own global.chapter");
    // no session: never (single player unchanged)
    global.plot = 38; global.char[0] = 1; global.char[1] = 3; global.char[2] = 0;
    mp_susie_repair("test");
    mp_ut_eq(global.plot, 38, "no session: the plot is never changed");
    mp_ut_eq(mp_susie_scene_wait(), false, "no session: the scare scene is never held");
    // host, the playtest's state: plot 38, party Kris + Ralsei
    mp_ut_session(1, 1, [[1, 1, true], [2, 3, true]]);
    mp_susie_repair("test");
    mp_ut_eq(global.plot, ch1 ? 36 : 38, ch1 ? "host, plot 38 without Susie: back to 36 (her reunion plays again)" : "chapters 2-5: never");
    mp_ut_eq([global.char[0], global.char[1], global.char[2]], [1, 3, 0], "Susie is never added without her scene");
    // a loaded save of that state (plot 40), and after the reunion's plot 37
    global.plot = 40; mp_susie_repair("load");
    mp_ut_eq(global.plot, ch1 ? 36 : 40, "a loaded save without Susie (plot 40): repaired on the next frame");
    global.plot = 37; mp_susie_repair("test");
    mp_ut_eq(global.plot, ch1 ? 36 : 37, "plot 37 without Susie: repaired");
    global.plot = 38;
    mp_ut_eq(mp_susie_scene_wait(), ch1, "the scare scene waits while Susie is missing (was: Code Error)");
    // valid states are never touched
    global.plot = 36; mp_susie_repair("test");
    mp_ut_eq(global.plot, 36, "plot 36 (before the reunion): untouched");
    global.plot = 45; mp_susie_repair("test");
    mp_ut_eq(global.plot, 45, "plot 45 (after the scare scene): untouched");
    global.plot = 38; global.char[1] = 2; global.char[2] = 3;
    mp_susie_repair("test");
    mp_ut_eq(global.plot, 38, "Susie in the party: untouched");
    mp_ut_eq(mp_susie_scene_wait(), false, "...the scare scene runs");
    // a guest never changes the plot itself (the host's repair reaches it as world state)
    global.char[1] = 3; global.char[2] = 0;
    mp_ut_session(2, 2, [[1, 1, true], [2, 3, true]]);
    mp_susie_repair("test");
    mp_ut_eq(global.plot, 38, "guest: never repairs by itself");
    // chapter 1: the getsusie scene itself, created with the playtest's state in the host's game
    var gso = asset_get_index("obj_getsusieevent");
    if (ch1 && gso >= 0)
    {
        mp_ut_session(1, 1, [[1, 1, true], [2, 3, true]]);
        global.plot = 38;
        var ev = instance_create_depth(-2000, -2000, 0, gso);
        mp_ut_eq([global.plot, ev.con], [36, 1], "room_field_getsusie created at plot 38 without Susie: plot 36, the reunion is armed (con 1, was -1: skipped)");
        mp_ut111_wipe_after(ev);                                 // its blocks / markers, created after it
        with (ev) instance_destroy();
        global.plot = 38; global.char[1] = 2; global.char[2] = 3;
        var ev2 = instance_create_depth(-2000, -2000, 0, gso);
        mp_ut_eq([global.plot, ev2.con], [38, -1], "...with Susie: the game's own state (plot 38, the reunion is behind)");
        mp_ut111_wipe_after(ev2);                                // its door, blocks, marker and the Hathy enemy
        with (ev2) instance_destroy();
    }
    global.plot = keep_plot;
    global.char[0] = keep_char[0]; global.char[1] = keep_char[1]; global.char[2] = keep_char[2];
}

/// Destroy every instance created after `first` (what a game object's Create made), never the player.
function mp_ut111_wipe_after(first)
{
    var lim = first;
    with (all) if (id > lim && object_index != obj_mainchara && object_index != obj_mp_net) instance_destroy();
}
