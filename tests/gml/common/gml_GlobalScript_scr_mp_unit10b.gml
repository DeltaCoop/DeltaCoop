/// DeltaCoop - GML unit tests for the work after 0.10.0-dev's first milestones (playtest 2026-11-20 evening,
/// screenshots + the guest's log). DEVELOPMENT ONLY (tests/gml). Framework: gml_GlobalScript_scr_mp_unit.gml.
/// Registered in mp_unit_run.

// ---------------------------------------------------------------- milestone 34: the followers' trail

/// One frame of a follower's End Step against Kris's puppet: the puppet's own step (it eases toward
/// net_x / net_y), then the game's follower code (hooked: it reads its leader through mp_lead_x / mp_lead_y).
function mp_ut10b_frame(k, f)
{
    global.mp_frames += 1;
    k.last_update = current_time;
    with (k) mp_remote_step();
    with (f) event_perform(ev_step, ev_step_end);
}

function mp_ut10b_trail()
{
    // we play Susie (watching Kris's game from another PC), P1 plays Kris
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var x0 = obj_mainchara.x, y0 = obj_mainchara.y;
    var k = mp_ut09_puppet(1, x0, y0);
    var f = instance_create_depth(x0, y0, 0, obj_caterpillarchara);
    f.target = 12;
    for (var i = 0; i < array_length(f.remx); i++) { f.remx[i] = x0; f.remy[i] = y0; }
    // Kris walks right 4 px a frame for 40 frames (his game's positions, as the helper delivers them) ...
    for (var i = 0; i < 40; i++) { k.net_x += 4; mp_ut10b_frame(k, f); }
    var walking = k.net_x - f.remx[f.target];
    // ... and stops. The drawn puppet still eases toward the last position for many frames.
    for (var i = 0; i < 90; i++) mp_ut10b_frame(k, f);
    var stopped = k.net_x - f.remx[f.target];
    mp_ut_ok(abs(k.x - k.net_x) < 0.01, "the puppet arrived where Kris stopped");
    mp_ut_ok(walking >= 4 * f.target - 4 && walking <= 4 * f.target + 4, "while walking the follower is `target` trail points behind Kris (got " + string(walking) + " px)");
    mp_ut_ok(stopped >= walking - 4, "after Kris stopped the follower STAYS that far behind - the puppet's easing adds no trail points (got " + string(stopped) + " px; playtest: Ralsei inside Kris)");
    mp_ut_eq(mp_lead_x(), k.net_x, "the followers' leader position is Kris's network position, not the eased drawing");
    // single player / we play Kris: the game's own leader, unchanged
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_x(), obj_mainchara.x, "we play Kris: obj_mainchara");
    with (f) instance_destroy();
    with (k) instance_destroy();
    ds_map_clear(global.mp_remotes);
    obj_mainchara.x = x0; obj_mainchara.y = y0;
}

/// The Kris player's own game keeps its own followers (zero delay); the others show the host's copy.
function mp_ut10b_team_kris()
{
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);          // we (P2, a guest) play Kris, the host plays Susie
    ds_map_clear(global.mp_team_buf);
    var now = current_time;
    global.mp_team_room = room; global.mp_team_last = -1; global.mp_team_scene = false;
    mp_team_take(room, 1, 0, [{ ch: 3, x: 5, y: 7, spr: -1, img: 0, xs: 2, vis: 1 }], now - 300);
    mp_team_take(room, 2, 0, [{ ch: 3, x: 5, y: 7, spr: -1, img: 0, xs: 2, vis: 1 }], now - 200);
    var f = instance_create_depth(400, 300, 0, obj_caterpillarchara);
    f.mp_char = 3;
    global.mp_team_applied = 0;
    mp_team_apply();
    mp_ut_eq([f.x, f.y, global.mp_team_applied], [400, 300, 0], "the Kris player's game is not moved to the host's copy (its own trail has no network delay)");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);          // we play Susie: the host's copy shows
    global.mp_lead_frame = -1;
    mp_team_apply();
    mp_ut_eq([f.x, f.y], [5, 7], "a player who is not Kris sees the host's followers");
    with (f) instance_destroy();
    ds_map_clear(global.mp_team_buf); global.mp_team_room = -1; global.mp_team_last = -1;
}

