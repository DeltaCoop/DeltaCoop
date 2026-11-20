/// DeltaCoop - GML unit tests for the 0.10 changes (multiplayer improvements brief). DEVELOPMENT ONLY (tests/gml).
/// Framework and conventions: gml_GlobalScript_scr_mp_unit.gml. Registered in mp_unit_run.

/// Keep the party array of the running game; the tests below set their own.
function mp_ut10_party(a)
{
    for (var i = 0; i < 3; i++) global.char[i] = a[i];
}

// ---------------------------------------------------------------- milestone 25: battle ready-up

function mp_ut10_ready_participants()
{
    var keep = [global.char[0], global.char[1], global.char[2]];
    // P1 Kris (host), P2 Susie, P3 Ralsei; Susie is NOT in this fight's party
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    mp_ut10_party([1, 3, 0]);
    mp_ut_eq([mp_bt_participant(1), mp_bt_participant(2), mp_bt_participant(3)], [true, false, true], "participants: Kris and Ralsei, not Susie");
    mp_ready_begin("b1", "A big battle is starting", mp_bt_participant);
    mp_ready_step();
    var names = [];
    for (var i = 0; i < array_length(global.mp_rd.members); i++) array_push(names, global.mp_rd.members[i].pid);
    mp_ut_eq(names, [1, 3], "the check lists only the fighters");
    global.mp_rd_mine = true;
    mp_ready_step();
    mp_ut_eq(mp_ready_done("b1"), false, "Ralsei's player is not ready yet");
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "b1"); buffer_write(b, buffer_u8, 1);
    mp_ready_on_set(3, mp_ut_go(b)); buffer_delete(b);
    mp_ready_step();
    mp_ut_eq(mp_ready_done("b1"), true, "Susie's player (online, never ready) does not block a battle Susie is not in");
    // the same with Susie in the party: her player is waited for
    mp_ut10_party([1, 2, 3]);
    global.mp_rd_mine = false; mp_ready_step();
    mp_ready_begin("b2", "x", mp_bt_participant);
    mp_ready_step();                                   // shown first (the host's own Z counts once it is on screen)
    global.mp_rd_mine = true; mp_ready_step();
    b = mp_ut_pb(); buffer_write(b, buffer_string, "b2"); buffer_write(b, buffer_u8, 1);
    mp_ready_on_set(3, mp_ut_go(b)); buffer_delete(b);
    mp_ready_step();
    mp_ut_eq(mp_ready_done("b2"), false, "Susie in the fight: her player is waited for");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "b2"); buffer_write(b, buffer_u8, 1);
    mp_ready_on_set(2, mp_ut_go(b)); buffer_delete(b);
    mp_ready_step();
    mp_ut_eq(mp_ready_done("b2"), true, "...and done once she is ready");
    // a check without `who` still asks everybody (mods' own checks unchanged)
    mp_ut10_party([1, 3, 0]);
    global.mp_rd_mine = false; mp_ready_step();
    mp_ready_begin("all", "x");
    mp_ready_step();                                   // shown first (the host's own Z counts once it is on screen)
    global.mp_rd_mine = true; mp_ready_step();
    b = mp_ut_pb(); buffer_write(b, buffer_string, "all"); buffer_write(b, buffer_u8, 1);
    mp_ready_on_set(3, mp_ut_go(b)); buffer_delete(b);
    mp_ready_step();
    mp_ut_eq(mp_ready_done("all"), false, "a check for everybody still waits for Susie's player");
    if (!is_undefined(global.mp_rd_h)) { ds_map_destroy(global.mp_rd_h.ready); global.mp_rd_h = undefined; }
    // nobody plays Kris: the host decides for Kris, so the host is asked
    mp_ut_session(1, 1, [[1, 2, true], [2, 3, true]]);
    mp_ut_eq([mp_bt_participant(1), mp_bt_participant(2)], [true, true], "nobody plays Kris: the host (Susie, not in the party) is asked for Kris");
    // a guest who is not in the fight: its keys are not taken by the check
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    global.mp_rd = { active: 1, key: "b3", label: "", members: [{ pid: 1, ready: 0 }, { pid: 3, ready: 0 }], done: 0, nonce: 1 };
    global.mp_rd_mine = false;
    global.input_pressed[4] = 1;
    mp_ready_input();
    mp_ut_eq([global.mp_rd_mine, global.input_pressed[4]], [false, 1], "not asked: Z is not a confirmation and stays with the game");
    global.input_pressed[4] = 0;
    global.mp_rd = { active: 0, key: "", label: "", members: [], done: 0, nonce: 0 };
    mp_ut10_party(keep);
}

// ---------------------------------------------------------------- milestone 26: stores

function mp_ut10_shop()
{
    var keep_rooms = global.mp_shop_rooms, keep_checks = global.mp_shop_checks;
    global.mp_shop_rooms = ["obj_mp_remote"];             // a stand-in for a store room's controller
    global.mp_shop_checks = [];
    mp_ut_eq(mp_shop_mine(), true, "no session: anyone shops (single player)");
    // P1 host Susie, P2 Kris: the Kris player shops
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    mp_ut_eq(mp_shopper(), 2, "the shopper is the Kris player");
    mp_ut_eq(mp_shop_open(), false, "no store open");
    global.input_pressed[4] = 1;
    mp_ut_eq(mp_shop_gate(), false, "no store: the keys go on");
    var st = instance_create_depth(0, 0, 0, obj_mp_remote);
    st.pid = 99; st.first = false; st.last_update = current_time + 100000;
    mp_ut_eq(mp_shop_open(), true, "a store room is open");
    global.input_pressed[4] = 1; global.input_held[0] = 1;
    mp_ut_eq(mp_shop_gate(), true, "not the shopper: the store takes the keys");
    mp_ut_eq([global.input_pressed[4], global.input_held[0]], [0, 0], "...and the store gets none of them (frozen here)");
    // the Kris player: its own keys
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    global.input_pressed[4] = 1;
    var took = mp_shop_gate();
    mp_ut_eq(global.input_pressed[4], 1, "the shopper keeps its keys");
    mp_ut_eq(took, mp_pre_active(), "the shopper's keys are not the host's pre-game replay in a store room");
    global.input_pressed[4] = 0;
    with (st) instance_destroy();
    // a vending machine checked by a player who is not the shopper is refused
    global.mp_shop_rooms = [];
    global.mp_shop_checks = ["obj_mp_remote"];
    var vm = instance_create_depth(0, 0, 0, obj_mp_remote);
    vm.pid = 98; vm.first = false; vm.last_update = current_time + 100000; vm.is_interacting = false;
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    global.mp_shop_refused_t = -100000;
    mp_ut_eq(mp_shop_refuse(vm), true, "Susie's player cannot check the vending machine");
    mp_ut_eq(mp_shop_open(), false, "a vending machine nobody uses is not an open store");
    mp_ut_session(2, 2, [[1, 2, true], [2, 1, true]]);
    mp_ut_eq(mp_shop_refuse(vm), false, "the Kris player can");
    vm.is_interacting = true;
    mp_ut_eq(mp_shop_open(), true, "in use: open");
    // Kris's game does not respond: the host shops
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, false]]);
    mp_ut_eq(mp_shopper(), 1, "Kris's player offline: the host shops for the party");
    global.mp_lobby.started = false;
    mp_ut_eq(mp_shop_refuse(vm), false, "no session: nothing refused");
    global.mp_lobby.started = true;
    with (vm) instance_destroy();
    ds_map_clear(global.mp_remotes);
    global.mp_shop_rooms = keep_rooms; global.mp_shop_checks = keep_checks;
}

// ---------------------------------------------------------------- milestone 27: names inside the picture

function mp_ut10_name_rect()
{
    // fullscreen 1920x1080, a GUI layer over the whole window: a 4:3 picture with bars left and right
    mp_ut_eq(mp_game_rect_gui(1920, 1080, 1920, 1080, 640, 480, 2.25), [240, 0, 1440, 1080], "16:9 fullscreen: the picture between the bars");
    mp_ut_eq(mp_game_rect_gui(1920, 1080, 1920, 1080, 640, 480, 0), [240, 0, 1440, 1080], "(the scale from the window when the game has none)");
    mp_ut_eq(mp_game_rect_gui(1280, 1024, 1280, 1024, 640, 480, 2), [0, 32, 1280, 960], "5:4: bars above and below");
    mp_ut_eq(mp_game_rect_gui(640, 480, 1920, 1080, 640, 480, 2.25), [0, 0, 640, 480], "a GUI layer of its own size: the picture is the whole layer");
    var r = [240, 0, 1440, 1080];
    // camera at (100, 50), 320x240 view
    mp_ut_eq(mp_world_to_gui(260, 170, r, 100, 50, 320, 240), [960, 540], "the view's centre: the picture's centre");
    mp_ut_eq(mp_world_to_gui(100, 50, r, 100, 50, 320, 240), [240, 0], "the view's corner: the picture's corner (not the window's)");
    mp_ut_eq(mp_world_to_gui(90, 170, r, 100, 50, 320, 240), undefined, "a player left of the view: not drawn (it would be on the bar)");
    mp_ut_eq(mp_world_to_gui(430, 170, r, 100, 50, 320, 240), undefined, "right of the view: not drawn");
    mp_ut_eq(mp_world_to_gui(260, 300, r, 100, 50, 320, 240), undefined, "below: not drawn");
    mp_ut_eq(mp_world_to_gui(260, 170, r, 100, 50, 0, 240), undefined, "no camera: nothing");
}

// ---------------------------------------------------------------- milestone 28: save selection

function mp_ut10_save_select()
{
    var keep_ready = global.mp_world_ready;
    // no lobby session: the game's own menu and loading are untouched
    global.mp_lobby.role = 0; global.mp_lobby.started = false;
    mp_ut_eq(mp_devmenu_hold(), false, "single player: the file menu works");
    mp_ut_eq(mp_devmenu_refused(0, true, false), false, "single player: any file loads");
    mp_ut_eq(mp_load_refused("scr_load"), false, "single player: scr_load runs");
    // host, lobby chose New Game (slot -1)
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_lobby.slot = -1;
    mp_ut_eq(mp_devmenu_hold(), false, "the host's menu is not frozen");
    mp_ut_eq(mp_devmenu_refused(0, true, false), true, "New Game: continuing an existing file is refused");
    mp_ut_eq(mp_devmenu_refused(1, false, false), false, "New Game: an empty file starts a new game");
    mp_ut_eq(mp_load_refused("scr_load"), false, "the host loads (the lobby's file, at boot)");
    // host, lobby chose file 2 (slot 1)
    global.mp_lobby.slot = 1;
    mp_ut_eq(mp_devmenu_refused(1, true, false), false, "the lobby's file loads");
    mp_ut_eq(mp_devmenu_refused(0, true, false), true, "another existing file is refused");
    // guest: the host's choice, never its own file - also before the link says the session is active
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_lobby.slot = -1;
    global.mp_lobby.phase = 3;                         // still joining: not active yet
    mp_ut_eq(mp_devmenu_hold(), true, "a guest's file menu is frozen (even before the session is active)");
    mp_ut_eq(mp_devmenu_refused(0, true, false), true, "a guest cannot load its existing file 1");
    mp_ut_eq(mp_devmenu_refused(2, false, false), false, "(an empty file is not a load)");
    global.mp_lobby.phase = 4;
    global.mp_world_ready = true; global.mp_snapreq_timer = 45;
    mp_ut_eq(mp_load_refused("scr_load"), true, "a guest's scr_load is refused");
    mp_ut_eq([global.mp_world_ready, global.mp_snapreq_timer], [false, 0], "...and it asks the host for the world at once");
    global.mp_lobby.slot = 0;
    mp_ut_eq(mp_load_refused("scr_load_chapter1"), true, "the previous chapter's file too, whatever the lobby chose");
    global.mp_world_ready = keep_ready;
    global.mp_lobby.slot = -1;
}

// ---------------------------------------------------------------- milestone 29: bullets have identities

function mp_ut10_bul_list(bp, ids, xs, y)
{
    var l = [];
    for (var i = 0; i < array_length(ids); i++) array_push(l, { bid: ids[i], obj: bp, x: xs[i], y: y, hs: 0, vs: 0 });
    return l;
}

function mp_ut10_newest(bp, n) { var r = {}; variable_struct_set(r, string(bp), n); return r; }

function mp_ut10_bullets()
{
    var bp = mp_bul_parent();
    if (bp < 0) { mp_ut_ok(true, "no bullets in this chapter (skipped)"); exit; }
    var keep_mn = variable_global_exists("mnfight") ? global.mnfight : 0;
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_bt.active = true; global.mp_bt.id = 7; global.mp_bt.turn = 3;
    global.mnfight = 2;
    with (bp) instance_destroy();
    mp_bul_turn_start();
    // five bullets created in this order, in a row 40 px apart
    var bs = [];
    for (var i = 0; i < 5; i++) array_push(bs, instance_create_depth(1000 + (i * 40), 500, 0, bp));
    mp_bul_tag();
    mp_ut_eq([bs[0].mp_bid, bs[1].mp_bid, bs[2].mp_bid, bs[3].mp_bid, bs[4].mp_bid], [1, 2, 3, 4, 5], "identities in creation order");
    var b6 = instance_create_depth(1200, 500, 0, bp);
    mp_bul_tag(); mp_bul_tag();
    mp_ut_eq([b6.mp_bid, bs[0].mp_bid], [6, 1], "a later bullet gets the next identity; nobody is renumbered");
    // bullet 2 hit the guest's own SOUL: destroyed only in the guest's game
    with (bs[1]) instance_destroy();
    // the host still has all six, each 10 px lower
    var all6 = mp_ut10_bul_list(bp, [1, 2, 3, 4, 5, 6], [1000, 1040, 1080, 1120, 1160, 1200], 510);
    var fix0 = global.mp_bul_fix;
    mp_bul_apply(3, 1, mp_ut10_newest(bp, 6), 1, all6);
    mp_ut_eq([bs[2].x, bs[2].y], [1080, 505], "bullet 3 follows the host's bullet 3 (not bullet 2's place: no shifted copy)");
    mp_ut_eq([bs[4].x, b6.x], [1160, 1200], "every later bullet keeps its own place");
    var stacked = 0;
    with (bp) { var me = id; with (bp) if (id != me && point_distance(x, y, me.x, me.y) < 3) stacked++; }
    mp_ut_eq(stacked, 0, "no two bullets on top of each other");
    mp_ut_eq(global.mp_bul_fix - fix0, 5, "five corrected (the destroyed one is left out)");
    // the same snapshot again, an older one, one of the previous turn: dropped
    var st0 = global.mp_bul_stale, y0 = bs[2].y;
    mp_bul_apply(3, 1, mp_ut10_newest(bp, 6), 1, mp_ut10_bul_list(bp, [3], [1080], 600));
    mp_bul_apply(3, 0, mp_ut10_newest(bp, 6), 1, mp_ut10_bul_list(bp, [3], [1080], 600));
    mp_bul_apply(2, 9, mp_ut10_newest(bp, 6), 1, mp_ut10_bul_list(bp, [3], [1080], 600));
    mp_ut_eq([bs[2].y, global.mp_bul_stale - st0], [y0, 2], "repeated / older snapshots dropped (and another turn's)");
    var cnt = instance_number(bp);
    mp_bul_apply(3, 2, mp_ut10_newest(bp, 6), 1, all6);
    mp_ut_eq(instance_number(bp), cnt, "a snapshot never creates bullets");
    // the host no longer has bullet 4 (it hit the host's SOUL): removed after two complete snapshots
    var no4 = mp_ut10_bul_list(bp, [1, 2, 3, 5, 6], [1000, 1040, 1080, 1160, 1200], 510);
    mp_bul_apply(3, 3, mp_ut10_newest(bp, 6), 1, no4);
    mp_ut_ok(instance_exists(bs[3]), "missing from one snapshot: kept (it may only be late)");
    mp_bul_apply(3, 4, mp_ut10_newest(bp, 6), 1, no4);
    mp_ut_ok(!instance_exists(bs[3]), "missing from two: removed here too");
    // a bullet newer than the host's newest identity is kept; an incomplete snapshot removes nothing
    var b7 = instance_create_depth(1300, 500, 0, bp);
    mp_bul_tag();
    mp_bul_apply(3, 5, mp_ut10_newest(bp, 6), 1, no4); mp_bul_apply(3, 6, mp_ut10_newest(bp, 6), 1, no4);
    mp_ut_ok(instance_exists(b7), "created here before the host's next snapshot: kept");
    mp_bul_apply(3, 7, mp_ut10_newest(bp, 7), 0, []); mp_bul_apply(3, 8, mp_ut10_newest(bp, 7), 0, []);
    mp_ut_ok(instance_exists(bs[0]) && instance_exists(b7), "an incomplete snapshot (over 60 bullets) removes nothing");
    // a new turn: identities start again
    global.mp_bt.turn = 4;
    mp_bul_turn_start();
    var b8 = instance_create_depth(1400, 500, 0, bp);
    mp_bul_tag();
    mp_ut_eq(b8.mp_bid, 1, "a new turn starts at 1");
    mp_bul_apply(4, 1, mp_ut10_newest(bp, 1), 1, mp_ut10_bul_list(bp, [1], [1400], 500));
    mp_ut_ok(instance_exists(bs[0]), "last turn's bullets are not matched against this turn's");
    // a bullet of ANOTHER kind created only here (like an effect of a hit on our SOUL) does not shift the others
    var cbo = asset_get_index("obj_collidebullet");
    if (cbo >= 0)
    {
        var fx = instance_create_depth(1500, 500, 0, cbo);
        var b9 = instance_create_depth(1440, 500, 0, bp);
        mp_bul_tag();
        mp_ut_eq([fx.mp_bid, b9.mp_bid], [1, 2], "numbered per object: the other kind is its own 1, this kind goes on with 2");
        with (fx) instance_destroy();
    }
    mp_ut_eq(mp_bul_key(bp, 2), string(bp) + ":2", "identity = object and number");
    with (bp) instance_destroy();
    // yellow SOUL shots: the same shot twice is one shot
    var so = asset_get_index("obj_yheart_shot");
    if (so >= 0)
    {
        with (so) instance_destroy();
        for (var t = 0; t < 2; t++)
        {
            var b = mp_ut_in(1, 60);
            buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 41); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_f32, 120); buffer_write(b, buffer_u8, 0);
            buffer_write(b, buffer_f32, 16); buffer_write(b, buffer_f32, 0); buffer_write(b, buffer_s16, -1);
            buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_f32, 1);
            mp_ut_deliver(b);
        }
        mp_ut_eq(instance_number(so), 1, "a yellow shot delivered twice runs once");
        with (so) instance_destroy();
    }
    global.mnfight = keep_mn;
    global.mp_bt.active = false; global.mp_bt.id = 0; global.mp_bt.turn = 0;
    mp_ut_clear();
}

// ---------------------------------------------------------------- milestone 30: the host starts every fight

function mp_ut10_battle_start()
{
    var en = instance_create_depth(10, 10, 0, obj_mp_remote);
    en.pid = 96; en.first = false; en.last_update = current_time + 100000; en.myencounter = 33;
    // no session: the game's own event
    global.mp_lobby.role = 0; global.mp_lobby.started = false;
    mp_ut_eq(mp_bt_touch_do(en), false, "single player: the touched enemy starts the fight");
    // the host starts at once
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_bt_touch_do(en), false, "the host starts at once (it is the authority)");
    // a guest asks the host and does NOT start
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_bt_req_inst = noone; global.mp_bt_remote_start = false;
    mp_ut_clear();
    mp_ut_eq(mp_bt_touch_do(en), true, "a guest's touch does not start a fight by itself");
    var m = mp_ut_msgs(31);
    mp_ut_eq(array_length(m), 1, "it asks the host (BT-START)");
    if (array_length(m) == 1) { var r = mp_ut_rd(m[0].b, [buffer_s16, buffer_u16]); mp_ut_eq([m[0].target, r[0], r[1]], [255, 33, room], "to the host: the enemy's encounter, our room"); }
    mp_ut_clear();
    mp_ut_eq(mp_bt_touch_do(en), true, "touching again (every frame)...");
    mp_ut_eq(array_length(mp_ut_msgs(31)), 0, "...is not asked again within 2 s");
    global.mp_bt_remote_start = true;
    mp_ut_eq(mp_bt_touch_do(en), false, "the host's GO runs the enemy's own event here too");
    global.mp_bt_remote_start = false;
    // the arena waits for the host's battle and its BEGIN
    var b = global.mp_bt;
    b.active = true; b.id = 0;
    global.mp_bt_hold_t = -1; global.mp_bt_begun = 0;
    mp_ut_eq(mp_bt_wait_begin(), true, "no battle id yet: the arena waits");
    b.id = 5;
    mp_ut_eq(mp_bt_wait_begin(), true, "the host's GO (id 5) but no BEGIN: still waits");
    var bb = mp_ut_pb(); buffer_write(bb, buffer_u16, 4); mp_bt_on_begin(1, mp_ut_go(bb)); buffer_delete(bb);
    mp_ut_eq(mp_bt_wait_begin(), true, "a BEGIN for another battle does not open ours");
    bb = mp_ut_pb(); buffer_write(bb, buffer_u16, 5); mp_bt_on_begin(2, mp_ut_go(bb)); buffer_delete(bb);
    mp_ut_eq(mp_bt_wait_begin(), true, "a BEGIN from a guest is not the host's");
    bb = mp_ut_pb(); buffer_write(bb, buffer_u16, 5); mp_bt_on_begin(1, mp_ut_go(bb)); mp_bt_on_begin(1, mp_ut_go(bb)); buffer_delete(bb);
    mp_ut_eq(mp_bt_wait_begin(), false, "the host's BEGIN (twice: the same) opens the arena");
    // no answer at all: a guest goes on after 8 s
    global.mp_bt_begun = 0; global.mp_bt_hold_t = current_time - 9000;
    mp_ut_eq(mp_bt_wait_begin(), false, "no BEGIN in 8 s: the guest goes on (never stuck)");
    // the host: BEGIN once every present fighter joined
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    var keep = [global.char[0], global.char[1], global.char[2]];
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 0;           // Ralsei is not in the fight
    global.mp_bt_hcur = 5; global.mp_bt_hbegun = 0; global.mp_bt_hstart_t = current_time; global.mp_bt_begun = 0;
    b.id = 5; b.active = true; ds_map_clear(b.parts);
    mp_ut_clear();
    mp_bt_begin_step();
    mp_ut_eq(array_length(mp_ut_msgs(61)), 0, "Susie's game has not joined: no BEGIN yet");
    ds_map_replace(b.parts, 2, true);
    mp_bt_begin_step(); mp_bt_begin_step();
    m = mp_ut_msgs(61);
    mp_ut_eq(array_length(m), 1, "Susie's game joined (Ralsei's player is not a fighter): BEGIN, once");
    if (array_length(m) == 1) { var rb = mp_ut_rd(m[0].b, [buffer_u16]); mp_ut_eq([m[0].target, rb[0]], [0, 5], "to everybody, battle 5"); }
    mp_ut_eq(mp_bt_wait_begin(), false, "the host's own arena opens with it");
    global.mp_bt_hcur = 6; global.mp_bt_hbegun = 5; global.mp_bt_hstart_t = current_time - 5000;
    b.id = 6; ds_map_clear(b.parts);
    mp_ut_clear();
    mp_bt_begin_step();
    mp_ut_eq(array_length(mp_ut_msgs(61)), 1, "a fighter who never joins does not hold the others longer than 4 s");
    // a fight in another room: a fighter goes there
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.char[0] = 1; global.char[1] = 2;
    b.active = false; b.id = 0;
    var orm = room_next(room); if (!room_exists(orm)) orm = room_previous(room);
    global.mp_follow = undefined; global.mp_bt_go_follow = 0;
    global.mp_bt_go = { id: 9, enc: 33, seed: 1, rm: orm, inst: noone, obj: -1, back: 255, special: 255, t: current_time };
    mp_bt_step();
    mp_ut_ok(!is_undefined(global.mp_follow) && global.mp_follow.rm == orm, "the party's fight is in another room: Susie's player goes there");
    mp_ut_ok(!is_undefined(global.mp_bt_go), "...and still joins it there (the GO is kept)");
    global.mp_follow = undefined; global.mp_bt_go = undefined; global.mp_bt_go_follow = 0;
    global.char[0] = keep[0]; global.char[1] = keep[1]; global.char[2] = keep[2];
    global.mp_bt_hcur = 0; global.mp_bt_hbegun = 0; global.mp_bt_begun = 0; global.mp_bt_hold_t = -1;
    mp_bt_reset();
    with (en) instance_destroy();
    ds_map_clear(global.mp_remotes);
    mp_ut_clear();
}

// ---------------------------------------------------------------- milestone 31: the watching camera

function mp_ut10_spec_camera()
{
    // the anchor's step
    mp_ut_eq(mp_spec_step_to(100, 100, [110, 100, true], false), [110, 100], "Kris's puppet (already smooth): followed exactly");
    mp_ut_eq(mp_spec_step_to(100, 100, [120, 100, false], false), [107, 100], "a reported position: eased 35% a frame (no 20 Hz steps)");
    mp_ut_eq(mp_spec_step_to(100, 100, [100.3, 100, false], false), [100.3, 100], "close enough: there");
    mp_ut_eq(mp_spec_step_to(100, 100, [400, 100, false], false), [400, 100], "a jump over 120 px (a teleport): snap");
    mp_ut_eq(mp_spec_step_to(100, 100, [120, 100, false], true), [120, 100], "another room / another player: snap");
    // the target: Kris's puppet here, else the last report in this room
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    ds_map_clear(global.mp_remotes);
    mp_ut_eq(mp_spec_target(1), undefined, "nothing known about Kris: no target");
    var pp = mp_ut09_puppet(1, 300, 200);
    mp_ut_eq(mp_spec_target(1), [300, 200, true], "Kris's puppet here: its (interpolated) position");
    with (pp) instance_destroy();
    ds_map_clear(global.mp_remotes);
    mp_pst_position(1, 250, 180, room);
    var t = mp_spec_target(1);
    mp_ut_eq(t, [250, 180, false], "no puppet: the last report in this room");
    mp_pst_position(1, 250, 180, room + 1);
    mp_ut_eq(mp_spec_target(1), undefined, "Kris is in another room: no target here");
}

// ---------------------------------------------------------------- milestone 32: F3 debug

function mp_ut10_f3_diag()
{
    var f = global.mp_ut_fix;
    if (is_undefined(f) || !variable_struct_exists(f, "diag")) { mp_ut_ok(false, "the DIAG fixture was passed in"); exit; }
    global.mp_diag = undefined;
    mp_ut_eq(mp_diag_rtt_text(), "N/A", "nothing from the helper: RTT N/A");
    var b = mp_ut_buf_of_hex(f.diag.hex);
    mp_link_on_data(b, buffer_get_size(b));
    buffer_delete(b);
    var d = global.mp_diag, x_ = f.diag.expect;
    mp_ut_eq([d.rtt, d.backend, d.id], [x_.rtt, x_.backend, x_.id], "DIAG fixture (the sidecar's bytes): RTT, backend, Steam id");
    mp_ut_eq(d.peers, x_.peers, "DIAG fixture: the links per player");
    mp_ut_eq(mp_diag_rtt_text(), "87 ms", "a measured RTT is shown");
    b = mp_ut_buf_of_hex(f.diag_none.hex);
    mp_link_on_data(b, buffer_get_size(b));
    buffer_delete(b);
    mp_ut_eq([global.mp_diag.rtt, mp_diag_rtt_text(), global.mp_diag.id], [-1, "N/A", f.diag_none.expect.id], "no RTT measured / no Steam: N/A, not a number");
    global.mp_diag.t = current_time - 5000;
    mp_ut_eq(mp_diag_fresh(), undefined, "a report older than 3 s is not shown");
    var lines = mp_debug_lines();
    var txt = "";
    for (var i = 0; i < array_length(lines); i++) txt += lines[i] + "|";
    mp_ut_ok(string_pos("Relay location: N/A", txt) > 0, "the relay's location reads N/A (the API in use does not expose it)");
    mp_ut_ok(string_pos("Local Steam ID: N/A", txt) > 0, "a stale report: the Steam id reads N/A");
    mp_ut_ok(string_pos("TPS ", txt) > 0 && string_pos("FPS ", txt) > 0, "FPS and TPS lines");
    global.mp_diag = undefined;
}

function mp_ut10_f3_warps()
{
    var m = obj_mainchara;
    var ox = m.x, oy = m.y;
    var keep_int = global.interact;
    global.interact = 0;
    // no session
    global.mp_lobby.role = 0; global.mp_lobby.started = false;
    mp_ut_eq(mp_warp_blocked(), "not in a multiplayer game", "no session: no warps");
    // a guest (Susie); Kris = P1, here, reported 1 s ago
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_warp_blocked(), "", "free to warp");
    mp_pst_position(1, ox + 100, oy + 20, room);
    var w = mp_kris_where();
    mp_ut_eq([w.pid, w.rm, w.x, w.y], [1, room, ox + 100, oy + 20], "Kris is where his player reported");
    global.mp_warp_t = -100000;
    mp_ut_eq(mp_warp_to_kris(), true, "F3+P: warped");
    mp_ut_eq([m.x, m.y], [ox + 100, oy + 20], "...to Kris in this room");
    mp_ut_eq(mp_warp_to_kris(), false, "pressed again at once: refused (no repeats)");
    global.mp_warp_t = -100000;
    global.interact = 1;
    mp_ut_eq(mp_warp_to_kris(), false, "busy (text / event / menu): refused");
    global.interact = 0;
    var s = mp_pst_get(1); s.t = current_time - 3000;
    mp_ut_eq(mp_warp_to_kris(), false, "no recent position of Kris: refused");
    mp_ut_session(2, 2, [[1, 1, false], [2, 2, true]]);
    mp_ut_eq(is_string(mp_kris_where()), true, "Kris's player offline: no Kris to warp to");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_warp_t = -100000;
    mp_ut_eq(mp_warp_to_kris(), false, "we are Kris: nothing to do");
    // Kris in another room: through the room follow
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var orm = room_next(room); if (!room_exists(orm)) orm = room_previous(room);
    mp_pst_position(1, 40, 50, orm);
    global.mp_warp_t = -100000; global.mp_follow = undefined;
    mp_ut_eq(mp_warp_to_kris(), true, "Kris in another room: warped...");
    mp_ut_ok(!is_undefined(global.mp_follow) && global.mp_follow.rm == orm && global.mp_follow.x == 40, "...through the room follow");
    global.mp_follow = undefined;
    m.x = ox; m.y = oy;
    // Omega-Warp: the host decides
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);              // host Susie, guest Kris
    mp_pst_position(2, ox + 60, oy, room);
    global.mp_omega_ht = -100000; global.mp_omega_seen = 0; global.mp_omega_pending = undefined;
    global.mp_bt_hcur = 3;
    mp_ut_eq(mp_omega_host(2), false, "a battle is on: refused");
    global.mp_bt_hcur = 0;
    mp_ut_clear();
    mp_ut_eq(mp_omega_host(2), true, "the host sends the Omega-Warp");
    var om = mp_ut_msgs(63);
    mp_ut_eq(array_length(om), 1, "one OMEGA to everybody");
    if (array_length(om) == 1) { var r = mp_ut_rd(om[0].b, [buffer_u16, buffer_u16, buffer_f32, buffer_f32]); mp_ut_eq([om[0].target, r[1], r[2], r[3]], [0, room, ox + 60, oy], "Kris's room and position"); }
    mp_ut_ok(array_length(mp_ut_msgs(2)) >= 1, "the world state goes first (snapshot)");
    mp_ut_eq(mp_omega_host(2), false, "again within 5 s: refused");
    mp_omega_step();
    mp_ut_eq([m.x, m.y], [ox + 60, oy], "the host's own player is brought to Kris");
    // a guest: the same number twice is applied once; a busy game waits
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    m.x = ox; m.y = oy;
    global.mp_omega_seen = 0; global.mp_omega_pending = undefined;
    global.interact = 0;
    var ob = mp_ut_pb();
    buffer_write(ob, buffer_u16, 7); buffer_write(ob, buffer_u16, room); buffer_write(ob, buffer_f32, ox + 30); buffer_write(ob, buffer_f32, oy + 10);
    buffer_write(ob, buffer_u8, global.darkzone); buffer_write(ob, buffer_u8, 0); buffer_write(ob, buffer_u8, 1);
    mp_omega_on(2, mp_ut_go(ob));
    mp_ut_eq(global.mp_omega_pending, undefined, "an OMEGA from a guest is not the host's");
    mp_omega_on(1, mp_ut_go(ob));
    mp_ut_ok(!is_undefined(global.mp_omega_pending), "the host's OMEGA is taken");
    mp_omega_step();
    mp_ut_eq([m.x, m.y], [ox + 30, oy + 10], "applied: we stand at Kris");
    m.x = ox; m.y = oy;
    mp_omega_on(1, mp_ut_go(ob));
    mp_omega_step();
    mp_ut_eq([m.x, m.y], [ox, oy], "the same Omega-Warp again: nothing");
    buffer_delete(ob);
    mp_omega_take({ seq: 8, rm: room, x: ox + 5, y: oy, dark: 0, facing: 0, kris: 1, t: current_time - 11000 });
    mp_omega_step();
    mp_ut_eq([m.x, global.mp_omega_pending], [ox, undefined], "too old (10 s busy): dropped");
    m.x = ox; m.y = oy;
    global.interact = keep_int;
}

function mp_ut10_f3_noclip()
{
    var m = obj_mainchara;
    var ox = m.x, oy = m.y, keep_int = global.interact, keep_dz = global.darkzone;
    global.interact = 0; global.darkzone = 0;
    for (var i = 0; i < 10; i++) { global.input_held[i] = 0; global.input_pressed[i] = 0; }
    global.input_held[1] = 1;                        // right
    mp_noclip_step();
    mp_ut_eq([m.x, m.y], [ox + 3, oy], "noclip: our player moves through anything");
    mp_ut_eq(global.input_held[1], 0, "...and the game gets no direction key (its own walls do not apply)");
    global.input_held[0] = 1; global.input_held[5] = 1;     // down, running
    mp_noclip_step();
    mp_ut_eq([m.x, m.y], [ox + 3, oy + 6], "running: twice as fast");
    global.input_held[5] = 0;
    global.interact = 1; global.input_held[1] = 1;
    mp_noclip_step();
    mp_ut_eq([m.x, global.input_held[1]], [ox + 3, 1], "busy (text, menu): noclip does nothing");
    global.input_held[1] = 0;
    var f = global.mp_f3;
    var h0 = f.hit, n0 = f.noclip, t0 = f.tags, q0 = f.help;
    mp_debug_combo("B"); mp_debug_combo("N"); mp_debug_combo("H"); mp_debug_combo("Q");
    mp_ut_eq([f.hit, f.noclip, f.tags, f.help], [!h0, !n0, !t0, !q0], "F3+B / N / H / Q toggle");
    mp_debug_combo("B"); mp_debug_combo("N"); mp_debug_combo("H"); mp_debug_combo("Q");
    mp_ut_eq(array_length(mp_debug_help()), 8, "F3+Q lists every combination");
    m.x = ox; m.y = oy; global.interact = keep_int; global.darkzone = keep_dz;
}

// ---------------------------------------------------------------- milestone 33: the host's followers

function mp_ut10_team()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    ds_map_clear(global.mp_team_buf); global.mp_team_room = -1; global.mp_team_last = -1;
    var now = 900000;
    var e = function(xx, yy) { return [{ ch: 3, x: xx, y: yy, spr: -1, img: 1, xs: 2, vis: 1 }]; };
    mp_ut_eq(mp_team_take(room, 5, 0, e(100, 50), now - 200), true, "a sample of Ralsei");
    mp_ut_eq(mp_team_take(room, 6, 0, e(110, 50), now - 133), true, "the next one");
    mp_ut_eq(mp_team_take(room, 6, 0, e(500, 50), now - 100), false, "the same number again: dropped");
    mp_ut_eq(mp_team_take(room, 4, 0, e(500, 50), now - 100), false, "an older one (late): dropped");
    mp_ut_eq(mp_team_take(room, 7, 0, e(120, 50), now - 66), true, "the next one");
    var p = mp_team_pos(3, now);
    mp_ut_eq([round(p.x), p.y], [112, 50], "shown 120 ms behind the newest, interpolated (no 15 Hz steps): 110 + 13/67 of 10");
    p = mp_team_pos(3, now + 100);
    mp_ut_eq(p.x, 120, "past the newest sample: the newest (no guessing ahead)");
    mp_ut_eq(mp_team_pos(3, now + 700), undefined, "nothing for 0.6 s: the game's own follower shows");
    mp_ut_eq(mp_team_pos(2, now), undefined, "a character the host did not report: nothing");
    // a jump (door / teleport) is not slid across
    mp_team_take(room, 8, 0, e(600, 300), now - 30);
    p = mp_team_pos(3, now + 70);                       // render time between the samples at now-66 (120) and now-30 (600)
    mp_ut_eq([p.x, p.y], [600, 300], "a jump of more than 80 px: the new place at once (not slid across)");
    // another room: everything starts over
    mp_team_take(room + 1, 1, 0, e(5, 5), now);
    mp_ut_eq([global.mp_team_room, global.mp_team_last], [room + 1, 1], "another room: the buffer starts over (also with lower numbers)");
    mp_ut_eq(mp_team_pos(3, now + 130).x, 5, "...with the new room's sample");
    // the host's scene flag stops the guests from overriding
    mp_team_take(room, 1, 1, e(5, 5), now);
    mp_ut_eq(global.mp_team_scene, true, "the host is in a scene: noted (scene copies move their own actors)");
    // the host sends its followers (a session with somebody else)
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_team_t = 0;
    mp_ut_clear();
    mp_team_send(); mp_team_send();
    var m = mp_ut_msgs(64);
    mp_ut_eq(array_length(m), 1, "the host sends once per 66 ms");
    if (array_length(m) == 1) { var r = mp_ut_rd(m[0].b, [buffer_u16, buffer_u16]); mp_ut_eq([m[0].target, m[0].rel, r[0]], [0, 0, room], "to everybody, unreliable, with the room"); }
    // a guest's own message is not the host's
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_team_last = -1; global.mp_team_room = -1;
    var b = mp_ut_pb();
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_u16, 9); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 0);
    mp_team_on(3, mp_ut_go(b));
    mp_ut_eq(global.mp_team_last, -1, "followers from a guest are ignored");
    mp_team_on(1, mp_ut_go(b));
    mp_ut_eq(global.mp_team_last, 9, "from the host: taken");
    buffer_delete(b);
    ds_map_clear(global.mp_team_buf); global.mp_team_room = -1; global.mp_team_last = -1; global.mp_team_scene = false;
    mp_ut_clear();
}
