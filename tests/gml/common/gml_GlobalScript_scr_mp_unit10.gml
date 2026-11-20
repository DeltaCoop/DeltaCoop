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
