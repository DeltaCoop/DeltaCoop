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
    buffer_write(b, buffer_string, "");                       // protocol v13: the enemy key ("" = none)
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
    // milestone 43 drew the others' SOULs as spr_heart in the NAME colour (Kris blue). 0.12 (playtest 2026-11-22):
    // the game's own SOUL sprite (obj_heart's) in the SOUL colour - Kris red, the original sprite untouched.
    var base = object_get_sprite(obj_heart);
    mp_ut_ok(base >= 0 && sprite_exists(base), "obj_heart has its own sprite in this chapter");
    var cols = [];
    for (var ch = 1; ch <= 4; ch++)
    {
        var r = mp_remote_heart(ch, -1);
        mp_ut_eq(r.base, base, "character " + string(ch) + ": drawn from the game's own SOUL sprite (not spr_heart)");
        mp_ut_eq(r.col, mp_soul_color(ch), "character " + string(ch) + ": its SOUL colour");
        array_push(cols, r.col);
    }
    mp_ut_eq(mp_remote_heart(1, -1).spr, base, "Kris: the original red heart, not recoloured");
    mp_ut_eq(mp_remote_heart(1, -1).col, c_red, "Kris's SOUL is red on the others' screens (was: blue)");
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

// ---------------------------------------------------------------- milestone 40: stores mirrored, sandboxed

function mp_ut10b_shop_relay()
{
    mp_shop_init();
    // the shopper is the Kris player - here a guest (P2)
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    mp_ut_clear();
    global.input_pressed[4] = 1;
    global.mp_shop_gap = 4;
    mp_shop_send_presses();
    var m = mp_ut_msgs(65);
    mp_ut_eq(array_length(m), 1, "the shopper's press is sent");
    if (array_length(m) == 1)
    {
        var r = mp_ut_rd(m[0].b, [buffer_u8, buffer_u16, buffer_u8, buffer_u16, buffer_u16]);
        mp_ut_eq([m[0].target, r[0], r[1], r[2], r[3], r[4]], [255, 2, 1, 5, 16, room], "to the host: origin, number, frame gap, Z, room");
    }
    global.input_pressed[4] = 0;
    mp_ut_clear();
    mp_shop_send_presses();
    mp_ut_eq(array_length(mp_ut_msgs(65)), 0, "no press, nothing sent");
    // the host: takes the shopper's presses only, and sends them on to everybody
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true], [3, 3, true]]);
    mp_shop_init();
    mp_ut_clear();
    mp_ut_eq(mp_shop_take_in(2, { origin: 2, seq: 1, gap: 5, mask: 16, rm: room }), true, "host: the shopper's press is taken");
    m = mp_ut_msgs(65);
    mp_ut_eq(array_length(m) == 1 ? m[0].target : -1, 0, "...and sent on to everybody");
    mp_ut_clear();
    mp_ut_eq(mp_shop_take_in(3, { origin: 3, seq: 1, gap: 5, mask: 16, rm: room }), false, "host: another player's keys are not the store's");
    mp_ut_eq(array_length(mp_ut_msgs(65)), 0, "...and not sent on");
    mp_ut_eq(mp_shop_take_in(2, { origin: 2, seq: 1, gap: 5, mask: 16, rm: room }), false, "a repeated press is dropped");
    // a guest that mirrors: from the host only, in order
    mp_ut_session(3, 2, [[1, 2, true], [2, 1, true], [3, 3, true]]);
    mp_shop_init();
    mp_ut_eq(mp_shop_take_in(2, { origin: 2, seq: 1, gap: 5, mask: 16, rm: room }), false, "a guest takes presses from the host only");
    mp_ut_eq(mp_shop_take_in(1, { origin: 2, seq: 2, gap: 3, mask: 16, rm: room }), true, "...from the host: taken");
    mp_ut_eq(mp_shop_take_in(1, { origin: 2, seq: 1, gap: 3, mask: 8, rm: room }), false, "an older one (late) is dropped");
    mp_shop_take_in(1, { origin: 2, seq: 3, gap: 2, mask: 2, rm: room + 1 });   // another store room's
    // replay at the shopper's pace
    global.mp_shop_gap = 0;
    for (var i = 0; i < 10; i++) global.input_pressed[i] = 0;
    mp_shop_replay(); mp_shop_replay();
    mp_ut_eq(global.input_pressed[4], 0, "two frames: not yet (the shopper waited three)");
    mp_shop_replay();
    mp_ut_eq(global.input_pressed[4], 1, "third frame: the shopper's Z, replayed into our store");
    global.input_pressed[4] = 0; global.input_held[4] = 0;
    mp_shop_replay(); mp_shop_replay(); mp_shop_replay();
    mp_ut_eq([global.input_pressed[1], array_length(global.mp_shop_q)], [0, 0], "another room's press is dropped, never replayed here");
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    mp_shop_init();
}

function mp_ut10b_shop_sandbox()
{
    mp_shop_init();
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var keep_gold = global.gold, keep_i0 = global.item[0];
    global.gold = 100; global.item[0] = 0;
    mp_sbx_begin();
    // our mirrored store "buys" (its own code, in its Draw)
    global.gold = 80; global.item[0] = 5;
    mp_sbx_restore();
    mp_ut_eq([global.gold, global.item[0]], [100, 0], "the mirrored store's purchase is undone after the frame's Draw");
    // the shopper's real purchase arrives through the shared world
    mp_world_apply(mp_ut_tid("gold"), 0, 0, 80, true);
    mp_world_apply(mp_ut_tid("item"), 0, 0, 5, true);
    global.gold = 60;                                 // ...and our store "buys" again in this frame
    mp_sbx_restore();
    mp_ut_eq([global.gold, global.item[0]], [80, 5], "the shared purchase stays; ours is undone (bought once)");
    // nothing of the mirror reaches the host: the scan sees the shared values only
    mp_ut_clear();
    global.gold = 40;
    mp_world_step_end();
    var sent = 0;
    var mm = mp_ut_msgs(1);
    for (var i = 0; i < array_length(mm); i++) sent += 1;
    mp_ut_eq([global.gold, sent], [80, 0], "the scan never sees the mirrored store's money (nothing sent)");
    // the follow waits for our store's goodbye
    global.mp_shop_q = [{ origin: 1, seq: 9, gap: 1, mask: 16, rm: room }];
    mp_ut_eq(mp_shop_follow_wait(), true, "room follow waits while the shopper's presses for this store are queued");
    global.mp_shop_left_t = current_time - 11000;
    mp_ut_eq(mp_shop_follow_wait(), false, "...never longer than 10 s");
    mp_sbx_end();
    global.gold = 33;
    mp_sbx_restore();
    mp_ut_eq(global.gold, 33, "store closed: no sandbox any more");
    global.gold = keep_gold; global.item[0] = keep_i0;
    mp_shop_init();
    mp_ut_clear();
}

// ---------------------------------------------------------------- milestone 42: music and loops when DeltaCoop moves us

/// A "song" for the test: a looping sound instance named like a stream from snd_init (no music file needed).
function mp_ut10b_song(file)
{
    var s = asset_get_index("snd_select");
    var inst = audio_play_sound(s, 1, true);
    audio_sound_gain(inst, 0, 0);                     // silent
    var stream = 900000 + irandom(9999);
    mp_snd_init_note(stream, file);
    global.currentsong[0] = stream; global.currentsong[1] = inst;
    return inst;
}

function mp_ut10b_audio()
{
    mp_audio_init();
    mp_shop_init();
    var keep_song = [global.currentsong[0], global.currentsong[1]];
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    // the host's song: from the host only, newer only
    mp_ut_eq(mp_mus_take(2, 1, room, "a.ogg", 1, 1), false, "a guest's song is not the host's");
    mp_ut_eq(mp_mus_take(1, 5, room, "castle.ogg", 1, 1), true, "the host's song is taken");
    mp_ut_eq(mp_mus_take(1, 4, room, "old.ogg", 1, 1), false, "an older announcement (late) is dropped");
    mp_ut_eq(global.mp_mus_host.file, "castle.ogg", "...the newest stays");
    // our song is named by the file snd_init opened
    var s1 = mp_ut10b_song("chase.ogg");
    mp_ut_eq(mp_mus_current(), "chase.ogg", "our song: the file snd_init opened");
    // a looping sound of this room (the slide), one of another room
    var lo = snd_loop(asset_get_index("snd_select"));
    audio_sound_gain(lo, 0, 0);
    var lo2 = audio_play_sound(asset_get_index("snd_select"), 1, true);
    audio_sound_gain(lo2, 0, 0);
    array_push(global.mp_snd_loops, { inst: lo2, rm: room + 1 });
    mp_ut_eq(array_length(global.mp_snd_loops), 2, "snd_loop is remembered with its room (hook)");
    // DeltaCoop moves us (room follow): the room's own exit did not run
    mp_audio_leaving(room + 1);
    mp_ut_eq([audio_is_playing(lo), audio_is_playing(lo2)], [false, true], "the left room's loop is stopped, another room's is not");
    mp_ut_eq(audio_is_playing(s1), false, "our song differs from the host's: stopped (the next room starts its own)");
    // the host plays the same song: it keeps playing across rooms (no restart)
    var s2 = mp_ut10b_song("castle.ogg");
    mp_audio_leaving(room + 1);
    mp_ut_eq(audio_is_playing(s2), true, "the host's own song keeps playing (no restart)");
    // a song DeltaCoop cannot name is never stopped on its account
    audio_stop_sound(s2);
    var s3 = audio_play_sound(asset_get_index("snd_select"), 1, true); audio_sound_gain(s3, 0, 0);
    global.currentsong[0] = -77; global.currentsong[1] = s3;
    mp_ut_eq(mp_mus_current(), "?", "a song not opened with snd_init: unknown");
    mp_audio_leaving(room + 1);
    mp_ut_eq(audio_is_playing(s3), true, "...and not stopped");
    audio_stop_sound(s3); audio_stop_sound(lo2);
    // settled in the host's room, our song still differs for 3 s: the host's (here: none) wins
    var s4 = mp_ut10b_song("chase.ogg");
    mp_mus_take(1, 6, room, "", 1, 1);
    global.mp_mus_off_t = -1;
    mp_mus_guest_step();
    mp_ut_eq(audio_is_playing(s4), true, "a difference is not corrected at once");
    global.mp_mus_off_t = current_time - 3100;
    mp_mus_guest_step();
    mp_ut_eq(audio_is_playing(s4), false, "...after 3 s settled in the host's room: the host plays no song, ours stops");
    // never during a scene copy
    var s5 = mp_ut10b_song("chase.ogg");
    global.mp_ev_local = true;
    global.mp_mus_off_t = current_time - 5000;
    mp_mus_guest_step();
    mp_ut_eq(audio_is_playing(s5), true, "during a scene our song is the scene's");
    global.mp_ev_local = false;
    audio_stop_sound(s5);
    // the host announces its song on change
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_audio_init();
    var s6 = mp_ut10b_song("field.ogg");
    mp_ut_clear();
    mp_mus_host_step(); mp_mus_host_step();
    var m = mp_ut_msgs(67);
    mp_ut_eq(array_length(m), 1, "host: announced once per change");
    if (array_length(m) == 1) { var r = mp_ut_rd(m[0].b, [buffer_u16, buffer_u16, buffer_string]); mp_ut_eq([m[0].target, r[1], r[2]], [0, room, "field.ogg"], "to everybody: room, song file"); }
    audio_stop_sound(s6);
    global.currentsong[0] = keep_song[0]; global.currentsong[1] = keep_song[1];
    mp_audio_init();
    mp_ut_clear();
}

// ---------------------------------------------------------------- milestone 45: a stranded scene copy

function mp_ut10b_stranded()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_ev = { id: 4, phase: 1, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = true; global.mp_ev_over_t = -1;
    mp_ut_eq(mp_follow_blocked(), true, "the party's scene runs here and so does our copy: the follow waits");
    // the party's scene is over (the host left the room), our copy still waits for a page turn
    global.mp_ev = { id: 4, phase: 0, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_over_t = current_time - 1000;
    mp_ut_eq(mp_follow_blocked(), true, "...just over: the copy may still finish by itself (5 s)");
    global.mp_ev_over_t = current_time - 6000;
    mp_ut_eq(mp_follow_blocked(), false, "over for 5 s and our copy is stuck: the follow may leave (was: held forever - deep@ch5)");
    mp_ev_leave_stranded();
    mp_ut_eq(global.mp_ev_local, false, "leaving ends our copy");
    // a copy of a scene the party still plays in our room is never left
    global.mp_ev = { id: 5, phase: 1, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = true;
    mp_ut_eq(mp_ev_copy_stranded(), false, "the party's scene in this room: never stranded");
    global.mp_ev = { id: 0, phase: 0, owner: 0, rm: -1, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = false; global.mp_ev_over_t = -1;
}

function mp_ut10b_owner_left()
{
    // the host: a guest owns the party's scene in this room and walks / warps away
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_ev_h = undefined;
    mp_ev_host_start(2, room, 10, 10, 0, noone, -1);
    var h = global.mp_ev_h;
    mp_ut_ok(!is_undefined(h), "the party's scene is open");
    mp_pst_position(2, 10, 10, room);
    mp_ev_host_step();
    mp_ut_ok(!is_undefined(global.mp_ev_h), "the owner is in the scene's room: open");
    mp_pst_position(2, 10, 10, room + 1);
    mp_ev_host_step();
    mp_ut_ok(!is_undefined(global.mp_ev_h), "the owner just left: still open (2 s)");
    if (!is_undefined(global.mp_ev_h)) global.mp_ev_h.left_t = current_time - 2500;
    mp_ev_host_step();
    mp_ut_ok(is_undefined(global.mp_ev_h), "the owner left the room 2 s ago: the party's scene is over");
    global.mp_ev_h = undefined;
    global.mp_ev = { id: 0, phase: 0, owner: 0, rm: -1, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
}
