/// DeltaCoop - GML unit tests for 0.12.0-dev (playtest 2026-11-22: enemies, battle turns, the ready check, votes,
/// noclip, hearts). DEVELOPMENT ONLY (tests/gml). Framework: gml_GlobalScript_scr_mp_unit.gml (registered in
/// mp_unit_run). Objects of one chapter only are looked up with asset_get_index.

/// A co-op battle in progress (no battle objects needed by the functions under test).
function mp_ut12_battle(bid, turn)
{
    mp_bt_reset();
    var b = global.mp_bt;
    b.active = true; b.id = bid; b.seed = 123456; b.turn = turn; b.last_my = -1; b.last_mn = 1; b.last_mn_bta = 1;
    ds_map_replace(b.parts, 1, true); ds_map_replace(b.parts, 2, true);
    return b;
}

/// A battle controller that exists but never ran its Create (it would set up a whole battle): an instance changed
/// into obj_battlecontroller without events; mp_ut12_unfake_bc turns it back before it is destroyed.
function mp_ut12_fake_bc()
{
    var i = instance_create_depth(-3000, -3000, 0, obj_mp_remote);
    with (i) instance_change(obj_battlecontroller, false);
    return i;
}

function mp_ut12_unfake_bc(i)
{
    with (i) { instance_change(obj_mp_remote, false); instance_destroy(); }
}

/// A talking enemy (obj_monsterparent has no events of its own in any chapter).
function mp_ut12_talker(t, tmax)
{
    var e = instance_create_depth(-3000, -3000, 0, asset_get_index("obj_monsterparent"));
    e.talked = 1; e.talktimer = t; e.talkmax = tmax;
    return e;
}

// ---------------------------------------------------------------- the host releases the attack

function mp_ut12_attack_release()
{
    global.mp_unit_cap = [];
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);           // host Susie, guest Kris (the playtest)
    var b = mp_ut12_battle(7, 1);
    var e = mp_ut12_talker(5, 60);
    mp_ut_clear();
    mp_bta_step(-1, 1);
    mp_ut_eq([e.talktimer, b.atk_rel, array_length(mp_ut_msgs(69))], [5, -1, 0], "host, the bubble still running: held, nothing sent");
    e.talktimer = 59;                                              // the game's own timer would end the talk now
    mp_bta_step(-1, 1);
    var m = mp_ut_msgs(69);
    mp_ut_eq([e.talktimer, b.atk_rel, array_length(m)], [60, 1, 1], "host: talk over -> released once (talktimer = talkmax: the game's own code starts the attack)");
    if (array_length(m) == 1)
    {
        var r = mp_ut_rd(m[0].b, [buffer_u8, buffer_u16, buffer_u16]);
        mp_ut_eq([m[0].target, m[0].rel, r[0], r[1], r[2]], [0, 1, 1, 7, 1], "BT-ATTACK to everybody, reliable: release, battle 7, turn 1");
    }
    mp_ut_clear();
    e.talktimer = 10;
    mp_bta_step(-1, 1);
    mp_ut_eq([e.talktimer, array_length(mp_ut_msgs(69))], [10, 0], "the same turn is never released twice");
    with (e) instance_destroy();
    mp_bt_reset();
}

function mp_ut12_attack_guest()
{
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    var b = mp_ut12_battle(7, 1);
    var e = mp_ut12_talker(59, 60);
    mp_ut_clear();
    mp_bta_step(-1, 1);
    mp_ut_eq([e.talktimer, b.atk_rel, array_length(mp_ut_msgs(69))], [58, -1, 0], "guest: its own timer ran out - held just before the end, nothing sent (was: the attack started here first)");
    // releases that must not count
    var bad = [[2, 7, 1, "a release from a guest"], [1, 8, 1, "a release for another battle"], [1, 7, 0, "a late release of an older turn"]];
    for (var i = 0; i < array_length(bad); i++)
    {
        var bb = mp_ut_pb(); buffer_write(bb, buffer_u8, 1); buffer_write(bb, buffer_u16, bad[i][1]); buffer_write(bb, buffer_u16, bad[i][2]);
        mp_bta_on(bad[i][0], mp_ut_go(bb)); buffer_delete(bb);
        e.talktimer = 59;
        mp_bta_step(-1, 1);
        mp_ut_eq([e.talktimer, b.atk_rel], [58, -1], bad[i][3] + ": still held");
    }
    // the host's release of this turn
    var b2 = mp_ut_pb(); buffer_write(b2, buffer_u8, 1); buffer_write(b2, buffer_u16, 7); buffer_write(b2, buffer_u16, 1);
    mp_bta_on(1, mp_ut_go(b2));
    mp_bta_step(-1, 1);
    mp_ut_eq([e.talktimer, b.atk_rel], [60, 1], "the host's release: the talk ends here (talktimer = talkmax), once");
    // the same release again (duplicate delivery)
    mp_bta_on(1, mp_ut_go(b2)); buffer_delete(b2);
    e.talktimer = 3;
    mp_bta_step(-1, 1);
    mp_ut_eq(e.talktimer, 3, "a repeated release does nothing more");
    // a release that comes BEFORE our talk phase (we are behind): kept for its turn
    var b3 = mp_ut_pb(); buffer_write(b3, buffer_u8, 1); buffer_write(b3, buffer_u16, 7); buffer_write(b3, buffer_u16, 2);
    mp_bta_on(1, mp_ut_go(b3)); buffer_delete(b3);
    b.turn = 2; e.talktimer = 4;
    mp_bta_step(-1, 1);
    mp_ut_eq([e.talktimer, b.atk_rel], [60, 2], "a release that arrived early: applied when our turn 2's talk begins");
    with (e) instance_destroy();
    mp_bt_reset();
}

function mp_ut12_attack_skip()
{
    // a guest's Z: never ends the talk in its own game; it asks the host once per turn
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    var b = mp_ut12_battle(9, 3);
    var e = mp_ut12_talker(20, 90);
    var bc = mp_ut12_fake_bc();
    global.mnfight = 1; global.myfight = -1;
    mp_ut_clear();
    global.input_pressed[4] = 1;
    mp_bta_input();
    var m = mp_ut_msgs(69);
    mp_ut_eq(global.input_pressed[4], 0, "guest: Z is taken out of the talk phase (the game's own skip cannot run)");
    mp_ut_eq(array_length(m), 1, "...and sent to the host as a request");
    if (array_length(m) == 1) { var r = mp_ut_rd(m[0].b, [buffer_u8, buffer_u16, buffer_u16]); mp_ut_eq([m[0].target, r[0], r[1], r[2]], [255, 0, 9, 3], "request: to the host, battle 9, turn 3"); }
    mp_ut_clear();
    global.input_pressed[4] = 1; mp_bta_input();
    mp_ut_eq(array_length(mp_ut_msgs(69)), 0, "a second Z in the same turn: no second request");
    // host: requests decide only after the game's own skip threshold (talktimer > 15), once
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true], [3, 0, true]]);
    b = mp_ut12_battle(9, 3);
    e.talktimer = 10;
    var q = mp_ut_pb(); buffer_write(q, buffer_u8, 0); buffer_write(q, buffer_u16, 9); buffer_write(q, buffer_u16, 3);
    mp_bta_on(3, mp_ut_go(q));
    mp_ut_eq(b.atk_skip, -1, "host: a request of a player not in the battle (watching) is ignored");
    mp_bta_on(2, mp_ut_go(q));
    global.input_pressed[4] = 1; global.input_pressed[7] = 0; mp_bta_input();      // the host's own Z at the same time
    mp_ut_clear();
    mp_bta_step(-1, 1);
    mp_ut_eq([b.atk_rel, array_length(mp_ut_msgs(69))], [-1, 0], "talktimer 10 (under the game's skip threshold 15): not yet");
    e.talktimer = 16;
    mp_bta_step(-1, 1);
    mp_ut_eq([b.atk_rel, array_length(mp_ut_msgs(69)), e.talktimer], [3, 1, 90], "two simultaneous skips (guest + host): ONE release");
    mp_ut_clear();
    mp_bta_on(2, mp_ut_go(q)); buffer_delete(q);
    mp_bta_step(-1, 1);
    mp_ut_eq(array_length(mp_ut_msgs(69)), 0, "a late request after the release: nothing");
    // single player: Z untouched
    global.mp_lobby.started = false; global.mp_local_id = 0;
    global.input_pressed[4] = 1; mp_bta_input();
    mp_ut_eq(global.input_pressed[4], 1, "single player: the game's own Z");
    with (e) instance_destroy();
    mp_ut12_unfake_bc(bc);
    global.mnfight = 0; global.myfight = 0;
    mp_bt_reset();
}

/// A game whose own code ended the talk (no talk timer): the host lets everybody go at once.
function mp_ut12_attack_own_code()
{
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    var b = mp_ut12_battle(4, 2);
    mp_ut_clear();
    mp_bta_step(-1, 2);                                            // mnfight 1 -> 2 by the enemy's own code
    mp_ut_eq([b.atk_rel, array_length(mp_ut_msgs(69))], [2, 1], "host: an attack started by the game's own code is released to everybody");
    mp_bt_reset();
}

// ---------------------------------------------------------------- random numbers

function mp_ut12_rng()
{
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    var b = mp_ut12_battle(5, 2);
    // identical seed + turn + phase: identical gameplay values, however many random calls happened before
    var runs = [];
    for (var k = 0; k < 2; k++)
    {
        repeat (k * 37) irandom(100);                              // a different number of calls during the phase
        mp_bt_reseed(3);
        var pat = [];
        for (var i = 0; i < 12; i++) array_push(pat, irandom(1000));
        array_push(pat, choose(0, 1, 2));
        array_push(runs, pat);
    }
    mp_ut_eq(runs[0], runs[1], "the attack's pattern after the release: the same in every game (seeded at the release)");
    b.turn = 3; mp_bt_reseed(3);
    var v_turn3 = irandom(1000000);
    b.turn = 2; mp_bt_reseed(3);
    mp_ut_ok(irandom(1000000) != v_turn3, "another turn: another pattern");
    // phases of different length: the frame that leaves the phase starts from the same state everywhere
    mp_bt_reseed_phase(10, 4); repeat (5) irandom(10); mp_bt_reseed_phase(10, 4);
    var a1 = irandom(1000000);
    mp_bt_reseed_phase(10, 4);
    mp_ut_eq(irandom(1000000), a1, "menu phase: the same presses -> the same state in any frame");
    mp_bt_reseed_phase(10, 5);
    mp_ut_ok(irandom(1000000) != a1, "one more menu press: another state (presses are replayed everywhere)");
    // no session: nothing is re-seeded
    global.mp_lobby.started = false; global.mp_local_id = 0;
    random_set_seed(42); var s1 = irandom(1000000);
    random_set_seed(42); mp_bt_reseed(3); mp_bt_reseed_phase(10, 1);
    mp_ut_eq(irandom(1000000), s1, "single player: the game's random generator is never touched");
    randomize();
    mp_bt_reset();
}

// ---------------------------------------------------------------- C during an ACT

function mp_ut12_act_key()
{
    // the playtest: host Susie (P1), guest Kris (P2) - Kris's player ACTs (Bloxer: "Press [C] to choose")
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true], [3, 3, true]]);
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 0;
    var b = mp_ut12_battle(11, 2);
    var bc = mp_ut12_fake_bc();
    mp_ut_eq(mp_btk_actor(), 2, "the actor is the player commanding Kris");
    global.myfight = 3;
    // the host's (non-actor's) own C never reaches its game
    global.mp_raw_c = true; global.input_pressed[6] = 1;
    mp_btk_input();
    mp_ut_eq(global.input_pressed[6], 0, "a non-actor's C is taken out");
    // the actor's C at ACT frame 5
    var k = mp_ut_pb(); buffer_write(k, buffer_u16, 11); buffer_write(k, buffer_u16, 2); buffer_write(k, buffer_u16, 5); buffer_write(k, buffer_u8, 1);
    mp_btk_on(2, mp_ut_go(k));
    var k3 = mp_ut_pb(); buffer_write(k3, buffer_u16, 11); buffer_write(k3, buffer_u16, 2); buffer_write(k3, buffer_u16, 2); buffer_write(k3, buffer_u8, 1);
    mp_btk_on(3, mp_ut_go(k3)); buffer_delete(k3);
    var ko = mp_ut_pb(); buffer_write(ko, buffer_u16, 11); buffer_write(ko, buffer_u16, 1); buffer_write(ko, buffer_u16, 2); buffer_write(ko, buffer_u8, 1);
    mp_btk_on(2, mp_ut_go(ko)); buffer_delete(ko);
    mp_ut_eq(array_length(global.mp_btk_q), 1, "kept: the actor's press; dropped: another player's and an older turn's");
    var got = [];
    for (var f = 2; f <= 6; f++) { global.mp_raw_c = false; global.input_pressed[6] = 0; mp_btk_input(); array_push(got, global.input_pressed[6]); }
    mp_ut_eq([b.actf, got], [6, [0, 0, 0, 1, 0]], "the actor's C is pressed here at ACT frame 5 exactly, once");
    // a duplicate delivery after it was used: pressed once more would pick another part - it is a new press only
    // if it is a new message; the same message delivered twice is the channel's duplicate (reliable: never)
    buffer_delete(k);
    // the actor's own game: C stays and is sent with the ACT frame
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    b = mp_ut12_battle(11, 2);
    global.myfight = 3; b.actf = 0;
    mp_ut_clear();
    global.mp_raw_c = true; global.input_pressed[6] = 0;            // an earlier gate took it as a text key
    mp_btk_input();
    var m = mp_ut_msgs(68);
    mp_ut_eq(global.input_pressed[6], 1, "the actor's own C reaches its game");
    mp_ut_eq(array_length(m), 1, "...and is sent to everybody");
    if (array_length(m) == 1) { var r = mp_ut_rd(m[0].b, [buffer_u16, buffer_u16, buffer_u16, buffer_u8]); mp_ut_eq([m[0].target, r[0], r[1], r[2]], [0, 11, 2, 1], "BT-ACTKEY: battle 11, turn 2, ACT frame 1"); }
    // outside an ACT: nothing (the text rules apply)
    global.myfight = 0; global.input_pressed[6] = 1; global.mp_raw_c = true; mp_ut_clear();
    mp_btk_input();
    mp_ut_eq([global.input_pressed[6], b.actf, array_length(mp_ut_msgs(68))], [1, 0, 0], "outside an ACT: C untouched, nothing sent");
    mp_ut12_unfake_bc(bc);
    global.myfight = 0; global.mnfight = 0;
    mp_bt_reset();
}

// ---------------------------------------------------------------- no ready check before battles

function mp_ut12_no_ready()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    global.mp_lobby.options = 2;                                    // the old lobby bit still set
    var b = global.mp_bt;
    b.active = true; b.id = 5;
    global.mp_bt_begun = 5; global.mp_bt_hold_t = -1; global.mp_bt_go = undefined; global.mp_bt_touch_frame = -1000;
    global.encounterno = 4;
    mp_ut_eq(mp_bt_hold_do(), false, "a scripted battle with the host's BEGIN: it starts, no ready check (0.12)");
    mp_ut_eq(global.mp_rd.active, 0, "no ready check was opened");
    global.mp_bt_begun = 0;
    mp_ut_eq(mp_bt_hold_do(), true, "without the host's BEGIN it still waits (the host's battle state stays)");
    // the fighters are still the party's characters (not who is connected)
    global.char[0] = 1; global.char[1] = 3; global.char[2] = 0;
    mp_ut_eq([mp_bt_participant(1), mp_bt_participant(2), mp_bt_participant(3)], [true, false, true], "fighters: Kris and Ralsei - Susie's player (not in the party) is not one");
    global.char[1] = 2; global.char[2] = 3;
    mp_bt_reset();
    global.mp_bt_begun = 0;
}

// ---------------------------------------------------------------- votes: players in the party only

function mp_ut12_vote(pid, key, c)
{
    var b = mp_ut_pb(); buffer_write(b, buffer_string, key); buffer_write(b, buffer_s8, c);
    mp_vote_on_cast(pid, mp_ut_go(b)); buffer_delete(b);
}

function mp_ut12_votes()
{
    global.char[0] = 1; global.char[1] = 0; global.char[2] = 0;     // only Kris in the party
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);              // Susie's player connected, not in the party
    global.mp_lobby.options = 1;
    mp_ut_eq([mp_vote_eligible(1), mp_vote_eligible(2), mp_vote_eligible_count()], [true, false, 1], "two connected, one in the party: one voter");
    mp_ut12_vote(2, "q1", 1);
    mp_ut_eq(ds_map_exists(global.mp_vote_h, "q1"), false, "the watching player's vote is ignored (even sent by hand)");
    mp_vote_host_add(1, "q1", 0);
    mp_vote_host_step();
    mp_ut_eq([global.mp_vote.done, global.mp_vote.result, global.mp_vote.voters], [1, 0, [1]], "the threshold counts only players in the party: Kris's vote decides");
    // two in the party: both needed
    global.char[1] = 2;
    mp_vote_host_add(1, "q2", 1);
    mp_vote_host_step();
    mp_ut_eq(global.mp_vote.done, 0, "Kris and Susie in the party: Kris alone does not close it");
    mp_vote_host_add(1, "q2", 0);                                  // a new vote replaces the old one (no double vote)
    mp_ut12_vote(2, "q2", 0); mp_ut12_vote(2, "q2", 0);           // duplicate messages
    mp_vote_host_step();
    mp_ut_eq([global.mp_vote.done, global.mp_vote.result, global.mp_vote.counts[0]], [1, 0, 2], "both voted once each (duplicates and a changed vote count once)");
    // a vote arriving after the count closed (stale) is not reused
    mp_ut12_vote(2, "q2", 1);
    mp_ut_eq(ds_map_exists(global.mp_vote_h, "q2"), false, "a late vote for a closed question opens nothing");
    // character changes: Susie leaves the party while a vote is open - recounted without her
    mp_vote_host_add(1, "q3", 1); mp_ut12_vote(2, "q3", 0);
    global.char[1] = 0;
    mp_vote_host_step();
    mp_ut_eq([global.mp_vote.done, global.mp_vote.result, global.mp_vote.voters], [1, 1, [1]], "Susie left the party: her vote no longer counts, the open vote closes with the eligible votes");
    // a disconnected player in the party is not waited for
    global.char[1] = 2;
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, false]]);
    global.mp_lobby.options = 1;
    mp_vote_host_add(1, "q4", 0);
    mp_vote_host_step();
    mp_ut_eq(global.mp_vote.done, 1, "a disconnected party member is not waited for");
    // a pid that is not in the session at all
    mp_ut12_vote(9, "q5", 0);
    mp_ut_eq(ds_map_exists(global.mp_vote_h, "q5"), false, "an unknown player's vote is ignored");
    // a spectator (no character) never votes
    mp_ut_session(1, 1, [[1, 1, true], [2, 0, true]]);
    mp_ut_eq(mp_vote_eligible(2), false, "a player with no character does not vote");
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 3;
}

// ---------------------------------------------------------------- noclip and the exit hold

function mp_ut12_noclip_door()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var door = mp_ut_door(-500, -500);
    obj_mainchara.xprevious = 100; obj_mainchara.yprevious = 200;
    obj_mainchara.x = 90; obj_mainchara.y = 200;
    global.mp_f3.noclip = false;
    mp_door_touch_do(door);
    mp_ut_eq(obj_mainchara.x, 100, "an exit waiting for the others holds a walking player back (unchanged)");
    obj_mainchara.x = 90;
    global.mp_f3.noclip = true;
    mp_door_touch_do(door);
    mp_ut_eq(obj_mainchara.x, 90, "noclip: not held back at an exit trigger (was: an invisible wall)");
    mp_ut_eq(global.mp_ex_want, door, "...the exit is still proposed");
    global.mp_f3.noclip = false;
    with (door) instance_destroy();
}

// ---------------------------------------------------------------- hearts

function mp_ut12_hearts()
{
    var base = object_get_sprite(obj_heart);
    mp_ut_ok(base >= 0, "obj_heart's own sprite");
    if (base < 0) exit;
    mp_ut_eq(mp_heart_sprite(base, 1), base, "Kris: the game's own red heart, never recoloured");
    var w = sprite_get_width(base), h = sprite_get_height(base);
    for (var ch = 2; ch <= 4; ch++)
    {
        var s = mp_heart_sprite(base, ch);
        mp_ut_ok(s != base && sprite_exists(s), "character " + string(ch) + ": a recoloured copy");
        mp_ut_eq([sprite_get_width(s), sprite_get_height(s), sprite_get_xoffset(s), sprite_get_yoffset(s), sprite_get_number(s)],
                 [w, h, sprite_get_xoffset(base), sprite_get_yoffset(base), sprite_get_number(base)], "character " + string(ch) + ": the game's size, origin and frames");
        // pixel by pixel: the same opaque pixels; black outline stays black; red becomes the soul colour
        var same = true, outline = 0, outline_ok = true, fill = 0, fill_ok = true;
        var col = mp_soul_color(ch);
        for (var yy = 0; yy < h; yy += 1)
            for (var xx = 0; xx < w; xx += 1)
            {
                var p0 = mp_heart_pixel(base, xx, yy), p1 = mp_heart_pixel(s, xx, yy);
                if ((p0[3] > 0) != (p1[3] > 0)) same = false;
                if (p0[3] == 0) continue;
                if (mp_heart_is_red(p0[0], p0[1], p0[2]))
                {
                    fill++;
                    var kk = p0[0] / 255;
                    if (abs(p1[0] - colour_get_red(col) * kk) > 3 || abs(p1[1] - colour_get_green(col) * kk) > 3 || abs(p1[2] - colour_get_blue(col) * kk) > 3) fill_ok = false;
                }
                else { outline++; if (p1[0] != p0[0] || p1[1] != p0[1] || p1[2] != p0[2]) outline_ok = false; }
            }
        mp_ut_ok(same, "character " + string(ch) + ": exactly the game's shape (no thicker heart)");
        mp_ut_ok(outline > 0 && outline_ok, "character " + string(ch) + ": the outline (" + string(outline) + " px) keeps the game's colour - not painted (was: fog painted it: the chunky heart)");
        mp_ut_ok(fill > 0 && fill_ok, "character " + string(ch) + ": the heart's red (" + string(fill) + " px) in the soul colour");
        if (ch == 2) break;                                       // one character pixel by pixel is enough (slow)
    }
    mp_ut_eq(mp_heart_sprite(base, 3), mp_heart_sprite(base, 3), "made once per colour (cached)");
    // the others' SOULs: the same sprite in their SOUL colour, Kris red
    mp_ut_eq([mp_remote_heart(1, -1).spr, mp_remote_heart(1, -1).col], [base, c_red], "another player's Kris: red, the game's heart");
    mp_ut_eq(mp_remote_heart(2, -1).spr, mp_heart_sprite(base, 2), "another player's Susie: the same recoloured heart as her own");
}

// ---------------------------------------------------------------- overworld enemies

function mp_ut12_enemy_keys()
{
    var co = asset_get_index("obj_chaseenemy");
    var ow = asset_get_index("obj_overworldenemy_parent");
    var eo = (co >= 0) ? co : ow;
    if (eo < 0) { mp_ut_ok(true, "no overworld enemies in this chapter (skipped)"); exit; }
    global.mp_en_room = -1;
    var a = instance_create_depth(250, 240, 0, eo);
    var b = instance_create_depth(250, 240, 0, eo);
    var c = instance_create_depth(400, 100, 0, eo);
    var nm = object_get_name(eo);
    if (!instance_exists(a)) { mp_ut_ok(true, "this room destroys new enemies at once (skipped)"); exit; }
    mp_ut_eq([mp_en_key(a), mp_en_key(b), mp_en_key(c)], [nm + ":250,240", nm + ":250,240#1", nm + ":400,100"],
             "keys from the creation place (the same in every game, whatever the instance ids) and a counter for twins");
    mp_ut_eq([mp_en_find(nm + ":250,240#1"), mp_en_find(nm + ":400,100"), mp_en_find("nothing")], [b, c, noone], "our instance by key");
    mp_ut_eq(mp_en_key(obj_mainchara), "", "not an enemy: no key");
    with (a) instance_destroy(); with (b) instance_destroy(); with (c) instance_destroy();
}

function mp_ut12_enemy_state()
{
    var co = asset_get_index("obj_chaseenemy");
    var eo = (co >= 0) ? co : asset_get_index("obj_overworldenemy_parent");
    if (eo < 0) { mp_ut_ok(true, "no overworld enemies in this chapter (skipped)"); exit; }
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    global.mp_en_room = -1;
    var a = instance_create_depth(300, 300, 0, eo);
    var g = instance_create_depth(500, 300, 0, eo);
    if (!instance_exists(a)) { mp_ut_ok(true, "this room destroys new enemies at once (skipped)"); exit; }
    var ka = mp_en_key(a), kg = mp_en_key(g);
    mp_en_apply_state(room, 10, [{ key: ka, x: 320, y: 310, spr: a.sprite_index, img: 0, fac: 1, walk: 0, con: 0, eye: 0 },
                                 { key: kg, x: 500, y: 300, spr: g.sprite_index, img: 0, fac: 0, walk: 0, con: 0, eye: 0 }]);
    mp_ut_eq(mp_en_following(), true, "guest in the host's room with a fresh state: our enemies follow the host's");
    with (a) mp_ut_eq(mp_en_puppet(), true, "...their own movement is skipped");
    a.speed = 5;
    mp_en_guest_step();
    mp_ut_eq([a.speed, round(a.x), round(a.y)], [0, 308, 304], "moved toward the host's position (eased), its own speed stopped");
    repeat (12) mp_en_guest_step();
    mp_ut_eq([round(a.x), round(a.y)], [320, 310], "...and arrives where the host's enemy is");
    // an older state (out of order) never wins
    mp_en_apply_state(room, 9, [{ key: ka, x: 0, y: 0, spr: a.sprite_index, img: 0, fac: 1, walk: 0, con: 0, eye: 0 }]);
    mp_ut_eq(ds_map_find_value(global.mp_en_tgt, ka).x, 320, "a late (older) state is dropped");
    mp_en_apply_state(room, 65530, [{ key: ka, x: 1, y: 1, spr: a.sprite_index, img: 0, fac: 1, walk: 0, con: 0, eye: 0 }]);
    mp_ut_eq(ds_map_find_value(global.mp_en_tgt, ka).x, 320, "...also across the 16-bit wrap (65530 is older than 10)");
    // another room's state: ignored
    mp_en_apply_state(room + 1, 11, []);
    mp_ut_eq(ds_map_size(global.mp_en_tgt), 2, "a state of another room is ignored");
    // the host no longer has `g` (a battle started from it there): our copy goes - after the start-up grace
    mp_en_apply_state(room, 11, [{ key: ka, x: 320, y: 310, spr: a.sprite_index, img: 0, fac: 1, walk: 0, con: 0, eye: 0 }]);
    mp_en_guest_step();
    mp_ut_ok(instance_exists(g), "a copy just created is kept (grace)");
    g.mp_eborn = current_time - 5000;
    mp_en_guest_step();
    mp_ut_ok(!instance_exists(g), "the host's game has no such enemy: our copy is removed (it can never start the fight again)");
    // the host away from our room: our enemies run on their own
    global.mp_en_alive_t = current_time - 5000;
    mp_ut_eq(mp_en_following(), false, "no recent host state: our own enemies again");
    with (a) instance_destroy();
    ds_map_clear(global.mp_en_tgt);
}

function mp_ut12_enemy_host()
{
    // the host's enemies chase the nearest player in the party
    var co = asset_get_index("obj_chaseenemy");
    var eo = (co >= 0) ? co : asset_get_index("obj_overworldenemy_parent");
    if (eo < 0) { mp_ut_ok(true, "no overworld enemies in this chapter (skipped)"); exit; }
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 0;
    var e = instance_create_depth(1000, 1000, 0, eo);
    if (!instance_exists(e)) { mp_ut_ok(true, "this room destroys new enemies at once (skipped)"); exit; }
    obj_mainchara.x = 100; obj_mainchara.y = 100;
    global.mp_frames += 1;
    with (e) mp_ut_eq([mp_en_tx(), mp_en_ty()], [100, 100], "alone: the game's own target (our player)");
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true], [3, 3, true]]);
    var pk = mp_ut09_puppet(2, 990, 980);                            // Kris's player, near the enemy
    var pr = mp_ut09_puppet(3, 1000, 1001);                          // Ralsei's player - Ralsei is not in the party
    global.mp_frames += 1;
    with (e) mp_ut_eq([mp_en_tx(), mp_en_ty()], [990, 980], "host: the nearest player IN THE PARTY (Kris's puppet), not a watching player, not only the host");
    // one battle per enemy
    global.mp_bt_hcur = 0; ds_map_clear(global.mp_en_done);
    mp_ut_clear();
    mp_bt_host_start(2, 7, room, noone, eo, 255, 255, "obj_chaseenemy:250,240");
    mp_ut_eq(array_length(mp_ut_msgs(32)), 1, "the first battle from an enemy: GO");
    if (array_length(mp_ut_msgs(32)) == 1)
    {
        var m = mp_ut_msgs(32);
        var r = mp_ut_rd(m[0].b, [buffer_u16, buffer_s16, buffer_u32, buffer_u16, buffer_s32, buffer_s16, buffer_u8, buffer_u8, buffer_string]);
        mp_ut_eq(r[8], "obj_chaseenemy:250,240", "GO carries the enemy's key (protocol v13)");
    }
    global.mp_bt_hcur = 0;                                          // that battle is over
    mp_ut_clear();
    mp_bt_host_start(2, 7, room, noone, eo, 255, 255, "obj_chaseenemy:250,240");
    mp_ut_eq([array_length(mp_ut_msgs(32)), global.mp_bt_hcur], [0, 0], "the same enemy again (a late request / a surviving copy): refused, no second battle (was: encounter 7 twice)");
    mp_bt_host_start(2, 7, room, noone, eo, 255, 255, "obj_chaseenemy:400,100");
    mp_ut_ok(global.mp_bt_hcur != 0, "another enemy of the room: its own battle");
    global.mp_bt_hcur = 0; global.mp_bt_hkey = ""; ds_map_clear(global.mp_en_done);
    with (obj_mp_remote) instance_destroy();
    ds_map_clear(global.mp_remotes);
    with (e) instance_destroy();
    global.char[2] = 3;
}
