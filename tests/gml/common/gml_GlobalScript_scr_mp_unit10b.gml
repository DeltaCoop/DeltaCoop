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

// ---------------------------------------------------------------- milestone 35: ready while watching a scene

function mp_ut10b_ready_watching()
{
    // the playtest: the host plays Susie and watches Kris's scene (its copy did not start); the scene's
    // battle opens the ready check; Susie is in the party, so the host is asked
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    global.mp_ev = { id: 38, phase: 1, owner: 2, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = false; global.mp_ev_watch = true;
    global.mp_rd = { active: 1, key: "battle:13:66", label: "A big battle is starting", members: [{ pid: 1, ready: 0 }, { pid: 2, ready: 1 }], done: 0, nonce: 1 };
    global.mp_rd_mine = false;
    global.input_pressed[4] = 1; global.input_held[4] = 1;
    mp_input_gate();
    mp_ut_eq(global.mp_rd_mine, true, "Z confirms the ready check while our game watches the scene (was: taken by the scene gate - softlock)");
    mp_ut_eq(global.input_pressed[4], 0, "...and the Z goes no further");
    global.input_pressed[5] = 1;
    mp_input_gate();
    mp_ut_eq(global.mp_rd_mine, false, "X takes it back");
    // not asked (not in this fight): Z is not ours to take
    global.mp_rd.members = [{ pid: 2, ready: 1 }];
    global.input_pressed[4] = 1;
    mp_ready_input();
    mp_ut_eq([global.mp_rd_mine, global.input_pressed[4]], [false, 1], "a player the check does not ask keeps their keys");
    global.mp_rd = { active: 0, key: "", label: "", members: [], done: 0, nonce: 0 };
    // the scene's battle: arrows and Z are the battle's, not taken by the scene gate
    var keep = variable_global_exists("fighting") ? global.fighting : 0;
    global.fighting = 1;
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    global.input_held[0] = 1; global.input_pressed[4] = 1;
    mp_ev_input();
    mp_ut_eq([global.input_held[0], global.input_pressed[4]], [1, 1], "in the scene's battle the scene gate leaves the keys alone");
    global.fighting = 0;
    mp_ev_input();
    mp_ut_eq([global.input_held[0], global.input_pressed[4]], [0, 0], "outside the battle a watching player still cannot walk off");
    global.fighting = keep;
    global.mp_ev = { id: 0, phase: 0, owner: 0, rm: -1, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_watch = false;
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
}

// ---------------------------------------------------------------- milestone 36: the touched enemy, the backdrop

function mp_ut10b_battle_enemy()
{
    // the host touches an enemy; the enemy's own event destroys it before the battle begins
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    var en = instance_create_depth(10, 10, 0, obj_mp_remote);
    en.pid = 97; en.first = false; en.last_update = current_time + 100000; en.myencounter = 33;
    var eobj = en.object_index, eid = en.id;
    mp_ut_eq(mp_bt_touch_do(en), false, "the host starts at once");
    with (en) instance_destroy();
    var si = mp_bt_start_info();
    mp_ut_eq([si.inst, si.obj], [eid, eobj], "the battle names the touched enemy and its object although it is gone (was: object -1)");
    global.mp_bt_touch_frame = global.mp_frames - 200;
    si = mp_bt_start_info();
    mp_ut_eq([si.inst, si.obj], [noone, -1], "a touch long ago is not this battle's");
    // the host defines the battle: GO carries the enemy, the backdrop and the battle mode
    global.mp_bt_hcur = 0;
    mp_ut_clear();
    mp_bt_host_start(1, 33, room, eid, eobj, 1, 0);
    var m = mp_ut_msgs(32);
    mp_ut_eq(array_length(m), 1, "GO to everybody");
    if (array_length(m) == 1)
    {
        var r = mp_ut_rd(m[0].b, [buffer_u16, buffer_s16, buffer_u32, buffer_u16, buffer_s32, buffer_s16, buffer_u8, buffer_u8]);
        mp_ut_eq([r[1], r[3], r[4], r[5], r[6], r[7]], [33, room, eid, eobj, 1, 0], "GO: encounter, room, enemy, object, backdrop, mode");
        // a guest reads it
        mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
        global.mp_bt_go = undefined;
        buffer_seek(m[0].b, buffer_seek_start, 4);            // the payload, after the captured message's header
        mp_bt_on_go(1, m[0].b);
        var g = global.mp_bt_go;
        mp_ut_eq(is_undefined(g) ? undefined : [g.obj, g.back, g.special], [eobj, 1, 0], "the guest has the enemy's object, the backdrop and the mode");
    }
    // a guest's request before its fight began: backdrop and mode not known (255); the host fills them in later
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    global.mp_bt_hcur = 0;
    var b = mp_ut_pb();
    buffer_write(b, buffer_s16, 12); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_s32, noone); buffer_write(b, buffer_s16, -1);
    buffer_write(b, buffer_u8, 255); buffer_write(b, buffer_u8, 255);
    mp_bt_on_start(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([global.mp_bt_henc, global.mp_bt_hback, global.mp_bt_hspecial], [12, 255, 255], "BT-START with unknown backdrop / mode");
    global.mp_bt_hcur = 0; global.mp_bt_go = undefined; global.mp_bt_touch_frame = -1000;
    mp_bt_init();
    mp_ut_clear();
}

// ---------------------------------------------------------------- milestone 36: a battle intro is not a scene

function mp_ut10b_touch_not_scene()
{
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    // the host touched an enemy; its intro takes control (interact 0 -> 1)
    global.mp_bt_touch_frame = global.mp_frames;
    global.mp_ev_cand = -1; global.mp_ev_local = false;
    global.mp_ev_prev_interact = 0; global.interact = 1;
    mp_ev_step();
    mp_ut_eq(global.mp_ev_cand, -1, "a touched enemy's intro is not a party scene (was: story event - the guests were moved onto the enemy)");
    // long after the touch, control taken: a scene as before
    global.mp_bt_touch_frame = global.mp_frames - 1000;
    global.mp_ev_cand = -1; global.mp_ev_prev_interact = 0; global.interact = 1;
    mp_ev_step();
    mp_ut_eq(global.mp_ev_cand >= 0, true, "without a touch, taking control is still a scene candidate");
    global.mp_ev_cand = -1; global.interact = 0; global.mp_ev_prev_interact = 0; global.mp_bt_touch_frame = -1000;
}

// ---------------------------------------------------------------- milestone 37: a character joins once

function mp_ut10b_getchar()
{
    var keep = [global.char[0], global.char[1], global.char[2]];
    // the playtest: the shared world already has Susie when our copy of the Lancer scene adds her
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    mp_ut10_party([1, 2, 0]);
    scr_getchar(2);
    mp_ut_eq([global.char[0], global.char[1], global.char[2]], [1, 2, 0], "Susie already in the party: not added a second time (was: Kris, Susie, Susie)");
    scr_getchar(3);
    mp_ut_eq([global.char[0], global.char[1], global.char[2]], [1, 2, 3], "a new character still joins");
    mp_ut_eq([mp_char_index_of("susie"), mp_char_index_of("RA"), mp_char_index_of(4), mp_char_index_of("x")], [2, 3, 4, 0], "chapter 3+ names are understood");
    mp_ut10_party([1, 3, 0]);
    mp_ut_eq(mp_getchar_dup("ralsei"), true, "by name too");
    // no session: the game's own behaviour, unchanged
    mp_ut_fresh();
    mp_ut10_party([1, 2, 0]);
    scr_getchar(2);
    mp_ut_eq([global.char[0], global.char[1], global.char[2]], [1, 2, 2], "single player: scr_getchar exactly as the game wrote it");
    mp_ut10_party(keep);
}

// ---------------------------------------------------------------- milestone 38: a hidden player in a bullet area

function mp_ut10b_hidden_soul()
{
    var p = obj_mainchara;
    var keep_mode = p.battlemode, keep_a = p.battlealpha;
    with (p) { battlemode = 1; battlealpha = 0; mp_alpha_hide(true); event_perform(ev_draw, 0); }
    mp_ut_eq([p.battlealpha, p.battleheart.image_alpha], [0, 0], "a hidden (watching) player shows no red outline and no SOUL in a bullet area");
    with (p) { mp_alpha_hide(false); battlealpha = 0; event_perform(ev_draw, 0); }
    mp_ut_ok(p.battlealpha > 0, "a shown player's outline fades in as the game wrote it");
    with (p) { battlemode = keep_mode; battlealpha = keep_a; battleheart.image_alpha = keep_a; }
}

// ---------------------------------------------------------------- milestone 39: room-entry scenes are scenes

function mp_ut10b_room_entry_scene()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    // through a door (interact 3) into a room whose scene takes control in its Create (interact 1)
    global.mp_ev_cand = -1; global.mp_ev_local = false;
    global.mp_ev_prev_interact = 3; global.interact = 1;
    mp_ev_step();
    mp_ut_eq(global.mp_ev_cand >= 0, true, "door (3) -> scene (1) as the room starts: a scene candidate (was: never noticed)");
    // an ordinary door: 3 -> 0, nothing
    global.mp_ev_cand = -1; global.mp_ev_prev_interact = 3; global.interact = 0;
    mp_ev_step();
    mp_ut_eq(global.mp_ev_cand, -1, "an ordinary door is not a scene");
    // a menu (5) giving way to text is not a party scene
    global.mp_ev_cand = -1; global.mp_ev_prev_interact = 5; global.interact = 1;
    mp_ev_step();
    mp_ut_eq(global.mp_ev_cand, -1, "the menu's own text (5 -> 1) is not a party scene");
    global.mp_ev_cand = -1; global.interact = 0; global.mp_ev_prev_interact = 0;
}

// ---------------------------------------------------------------- milestone 43: other players' hearts

function mp_ut10b_remote_heart()
{
    var sh = asset_get_index("spr_heart");
    mp_ut_ok(sh >= 0, "this chapter has spr_heart");
    var cols = [];
    for (var ch = 1; ch <= 4; ch++)
    {
        var r = mp_remote_heart(ch, -1);
        mp_ut_eq(r.spr, sh, "character " + string(ch) + ": the default heart sprite");
        mp_ut_eq(r.col, mp_char_color(ch), "character " + string(ch) + ": its character colour");
        array_push(cols, r.col);
    }
    mp_ut_ok(cols[0] != cols[1] && cols[0] != cols[2] && cols[1] != cols[2] && cols[2] != cols[3] && cols[0] != cols[3], "four different colours");
    // our own SOUL keeps its own rules (soul colour; Kris red)
    mp_ut_eq(mp_soul_color(1), c_red, "our own SOUL as Kris stays red (unchanged)");
}

// ---------------------------------------------------------------- milestone 44: battle text X through the host

/// A battle popup that is still typing (ends with "%": no stop, it would move on by itself once fully shown).
function mp_ut10b_popup()
{
    global.msg[0] = "* A long battle popup line that is still being typed out slowly.%";
    global.msg[1] = "%%";
    global.typer = 2; global.fc = 0;
    global.flag[6] = 0;                               // (flag 6 makes text unskippable)
    var w = instance_create_depth(30, 270, 0, obj_writer);   // as a battle's own popups are created
    w.pos = 2;
    mp_dlg_step();                                    // DeltaCoop names the writer (mp_key)
    return w;
}

function mp_ut10b_bt_text()
{
    mp_bttext_init();
    var keepf = variable_global_exists("fighting") ? global.fighting : 0;
    global.fighting = 1;                              // in a battle (no command menu: no obj_battlecontroller)
    var b = global.mp_bt;
    b.id = 7; b.turn = 2;
    // ---- the guest presses X while the popup types (case 2: guest presses X, host does not)
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var w = mp_ut10b_popup();
    mp_ut_ok(instance_exists(w) && variable_instance_exists(w, "mp_key"), "a typing battle popup is on screen");
    if (instance_exists(w))
    {
        mp_ut_clear();
        global.input_held[5] = 1; global.input_pressed[5] = 1;
        mp_bt_text_input();
        mp_ut_eq([global.input_held[5], global.input_pressed[5]], [0, 0], "the guest's X does not skip its own popup");
        var m = mp_ut_msgs(66);
        mp_ut_eq(array_length(m), 1, "it asks the host");
        if (array_length(m) == 1)
        {
            var r = mp_ut_rd(m[0].b, [buffer_u8, buffer_u16, buffer_u16, buffer_string, buffer_u8]);
            mp_ut_eq([m[0].target, r[0], r[1], r[2], r[3], r[4]], [255, 0, 7, 2, w.mp_key, w.msgno], "request: battle, turn, the page it would skip");
        }
        mp_ut_clear();
        global.input_held[5] = 1;
        mp_bt_text_input();
        mp_ut_eq(array_length(mp_ut_msgs(66)), 0, "holding X does not ask again for the same page");
        // a grant from a guest is not the host's
        var g = mp_ut_pb();
        buffer_write(g, buffer_u8, 1); buffer_write(g, buffer_u16, 7); buffer_write(g, buffer_u16, 2); buffer_write(g, buffer_string, w.mp_key); buffer_write(g, buffer_u8, w.msgno);
        mp_bts_on(3, mp_ut_go(g));
        global.input_held[5] = 0;
        mp_bt_text_input();
        mp_ut_eq(global.input_held[5], 0, "a grant from another guest is ignored");
        // an older turn's grant for the same text does nothing
        var go = mp_ut_pb();
        buffer_write(go, buffer_u8, 1); buffer_write(go, buffer_u16, 7); buffer_write(go, buffer_u16, 1); buffer_write(go, buffer_string, w.mp_key); buffer_write(go, buffer_u8, w.msgno);
        mp_bts_on(1, mp_ut_go(go)); buffer_delete(go);
        mp_bt_text_input();
        mp_ut_eq(global.input_held[5], 0, "a grant of an earlier turn does not skip this turn's popup");
        // the host's grant (twice: delivered again) - applied once, as the game's own X
        mp_bts_on(1, mp_ut_go(g)); mp_bts_on(1, mp_ut_go(g)); buffer_delete(g);
        mp_bt_text_input();
        mp_ut_eq(global.input_held[5], 1, "the host's grant: X for this page, applied by the game's own writer");
        global.input_held[5] = 0;
        mp_bt_text_input();
        mp_ut_eq(global.input_held[5], 0, "...once (a repeated grant is not applied again)");
        // ---- the host (case 1: host presses X, guest does not; and simultaneous requests)
        mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
        mp_bttext_init();
        mp_ut_clear();
        var q = mp_ut_pb();
        buffer_write(q, buffer_u8, 0); buffer_write(q, buffer_u16, 7); buffer_write(q, buffer_u16, 2); buffer_write(q, buffer_string, w.mp_key); buffer_write(q, buffer_u8, w.msgno);
        mp_bts_on(2, mp_ut_go(q));                    // the guest asks...
        global.input_held[5] = 1;
        mp_bt_text_input();                           // ...and the host presses X in the same frame
        mp_bts_on(2, mp_ut_go(q)); buffer_delete(q);  // ...and the guest's request arrives again
        m = mp_ut_msgs(66);
        mp_ut_eq(array_length(m), 1, "simultaneous / repeated requests: ONE grant");
        if (array_length(m) == 1) { var rg = mp_ut_rd(m[0].b, [buffer_u8]); mp_ut_eq([m[0].target, rg[0]], [0, 1], "the grant goes to everybody"); }
        mp_ut_eq(global.input_held[5], 1, "the host applies its own grant like everybody else");
        // a request from somebody not in this battle
        mp_ut10_party([1, 0, 0]);
        mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
        mp_bttext_init();
        mp_ut_clear();
        var q3 = mp_ut_pb();
        buffer_write(q3, buffer_u8, 0); buffer_write(q3, buffer_u16, 7); buffer_write(q3, buffer_u16, 2); buffer_write(q3, buffer_string, w.mp_key); buffer_write(q3, buffer_u8, w.msgno);
        mp_bts_on(3, mp_ut_go(q3)); buffer_delete(q3);
        mp_ut_eq(array_length(mp_ut_msgs(66)), 0, "a player who is not in the fight cannot skip it");
    }
    // outside a battle: X is the game's own
    global.fighting = 0;
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.input_held[5] = 1;
    mp_bt_text_input();
    mp_ut_eq(global.input_held[5], 1, "outside a battle the battle-text rule does nothing");
    global.input_held[5] = 0;
    with (obj_writer) instance_destroy();
    with (obj_dialoguer) instance_destroy();
    global.fighting = keepf; global.interact = 0;
    b.id = 0; b.turn = 0;
    mp_bttext_init();
    mp_ut_clear();
}
