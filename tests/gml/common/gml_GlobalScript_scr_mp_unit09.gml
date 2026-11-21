/// DeltaCoop - GML unit tests for the 0.9 changes (playtest 2026-11-20). DEVELOPMENT ONLY (tests/gml).
/// Framework and conventions: gml_GlobalScript_scr_mp_unit.gml. Registered in mp_unit_run.

/// A remote player's puppet in this room, as mp_remote_upsert would create it.
function mp_ut09_puppet(pid, px, py)
{
    var p = instance_create_depth(px, py, 0, obj_mp_remote);
    p.pid = pid; p.net_x = px; p.net_y = py; p.first = false; p.net_visible = 1; p.net_facing = 1;
    ds_map_replace(global.mp_remotes, pid, p);
    global.mp_lead_frame = -1;
    return p;
}

// ---------------------------------------------------------------- characters (issues 1, 10)

function mp_ut09_alpha()
{
    var o = instance_create_depth(10, 10, 0, obj_mp_remote);
    o.image_alpha = 0.7;
    with (o) mp_alpha_hide(true);
    mp_ut_eq(o.image_alpha, 0, "hidden by alpha");
    mp_ut_ok(o.visible, "the game's `visible` is untouched");
    with (o) { mp_ut_ok(mp_ah_hidden(), "draw guard reports hidden"); }
    o.visible = false;                                   // the game hides it itself meanwhile (a scene)
    with (o) mp_alpha_hide(false);
    mp_ut_eq(o.image_alpha, 0.7, "shown again with its own alpha");
    mp_ut_ok(!o.visible, "the game's own hide stays (no second Susie in a scene)");
    with (o) mp_alpha_hide(true);
    o.image_alpha = 0.5;                                 // the game fades it while we hide it
    with (o) mp_alpha_hide(true);
    mp_ut_eq(o.image_alpha, 0, "still hidden after the game changed its alpha");
    with (o) mp_alpha_hide(false);
    mp_ut_eq(o.image_alpha, 0.5, "the game's newer alpha is restored");
    with (o) { mp_ut_ok(!mp_ah_hidden(), "draw guard: shown"); }
    with (o) instance_destroy();
}

function mp_ut09_lead()
{
    var mx = obj_mainchara.x, my = obj_mainchara.y;
    global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "no session: the game's own leader");
    mp_ut_eq(mp_lead_x(), mx, "no session: x is obj_mainchara's");
    // we play Susie, P1 plays Kris and stands elsewhere in this room
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var k = mp_ut09_puppet(1, mx + 200, my + 40);
    mp_ut_eq(mp_lead_inst(), k, "the Kris player's puppet leads our followers");
    mp_ut_eq(mp_lead_x(), k.x, "lead x = Kris's x");
    mp_ut_eq(mp_lead_y(), k.y, "lead y = Kris's y");
    mp_ut_eq(mp_lead_facing(), 1, "lead facing = Kris's facing");
    k.first = true; global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "a puppet with no position yet does not lead");
    k.first = false; k.net_visible = 0; global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "an invisible Kris puppet does not lead");
    k.net_visible = 1;
    // a party scene: the game's own leader
    global.mp_ev_local = true; global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "during a scene the game leads");
    global.mp_ev_local = false;
    // we play Kris ourselves
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "the Kris player's own game leads by itself");
    // Kris offline: the game's leader
    mp_ut_session(2, 2, [[1, 1, false], [2, 2, true]]);
    global.mp_lead_frame = -1;
    mp_ut_eq(mp_lead_inst(), noone, "Kris's player offline: the game leads");
    // the leader switch lays the followers' trail again from the new leader
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_lead_last = noone;
    var f = instance_create_depth(mx, my, 0, obj_caterpillarchara);
    f.target = 12;
    global.mp_lead_frame = -1;
    mp_lead_step();
    mp_ut_eq(global.mp_lead_last, k, "the switch to Kris's puppet is noticed");
    mp_ut_eq(f.remx[0], k.x, "trail starts at the new leader");
    mp_ut_ok(abs(f.remx[f.target] - f.x) < 1, "and ends where the follower stands (no jump)");
    with (f) instance_destroy();
    with (k) instance_destroy();
    ds_map_clear(global.mp_remotes);
    global.mp_lead_last = noone;
}

function mp_ut09_standins()
{
    var o = asset_get_index("obj_npc_facing");
    if (o < 0) o = asset_get_index("obj_marker");
    if (o < 0) { mp_ut_ok(true, "no stand-in object in this chapter (skipped)"); exit; }
    var sus = global.mp_skin[2][1][0];
    var ral = global.mp_skin[3][1][0];
    var a = instance_create_depth(100, 100, 0, o);
    var b = instance_create_depth(140, 100, 0, o);
    a.sprite_index = sus; b.sprite_index = ral;
    mp_standins_step(false);
    mp_ut_ok(a.image_alpha > 0 && b.image_alpha > 0, "no session: nothing hidden");
    // we play Susie (here), nobody plays Ralsei
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_standins_step(false);
    mp_ut_eq(a.image_alpha, 0, "Susie's stand-in hidden while Susie's player is here");
    mp_ut_ok(b.image_alpha > 0, "Ralsei's stand-in stays (nobody plays Ralsei)");
    mp_standins_step(true);
    mp_ut_ok(a.image_alpha > 0, "during a scene the game's actors are shown");
    // Susie played by a remote player: only while their puppet is in this room
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_standins_step(false);
    mp_ut_ok(a.image_alpha > 0, "Susie's player not in this room: stand-in shown");
    var p = mp_ut09_puppet(2, 300, 300);
    mp_standins_step(false);
    mp_ut_eq(a.image_alpha, 0, "Susie's puppet here: stand-in hidden");
    mp_chars_restore();
    mp_ut_ok(a.image_alpha > 0, "session over: every stand-in shown again");
    with (p) instance_destroy();
    ds_map_clear(global.mp_remotes);
    with (a) instance_destroy();
    with (b) instance_destroy();
}

// ---------------------------------------------------------------- liveness and the dialogue lead (issue 9)

function mp_ut09_live()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, false]]);
    mp_ut_ok(mp_responsive(1), "we are always responsive");
    mp_ut_ok(!mp_responsive(3), "offline is never responsive");
    mp_ut_ok(mp_responsive(2), "a player who just came online gets a grace period");
    // heard from 2 s ago: fine; 5 s ago (and the grace is over): not responding
    ds_map_replace(global.mp_live_since, 2, current_time - 30000);
    ds_map_replace(global.mp_live_seen, 2, current_time - 2000);
    mp_ut_ok(mp_responsive(2), "heard from 2 s ago");
    mp_ut_ok(mp_present(2), "present = responsive");
    ds_map_replace(global.mp_live_seen, 2, current_time - 5000);
    mp_ut_ok(!mp_responsive(2), "silent for 5 s: not responding");
    // any game message counts (the receive path)
    var b = mp_ut_in(2, 51); buffer_write(b, buffer_u32, 77); mp_ut_deliver(b);
    mp_ut_ok(mp_responsive(2), "a heartbeat brings them back");
    ds_map_replace(global.mp_live_seen, 2, current_time - 5000);
    b = mp_ut_in(2, 10); buffer_write(b, buffer_u16, 0); buffer_write(b, buffer_string, ""); buffer_write(b, buffer_f32, 0); buffer_write(b, buffer_f32, 0); buffer_write(b, buffer_u16, room); mp_ut_deliver(b);
    mp_ut_ok(mp_responsive(2), "any game message counts as a sign of life");
    // never heard at all, grace over (P2 was seen responding before: the change is reported)
    ds_map_replace(global.mp_live_state, 2, true);
    ds_map_delete(global.mp_live_seen, 2);
    ds_map_replace(global.mp_live_since, 2, current_time - 30000);
    mp_ut_ok(!mp_responsive(2), "never heard from after the grace period: not responding");
    // our heartbeat: twice a second, unreliable, to everyone
    mp_ut_clear();
    for (var i = 0; i < 31; i++) mp_live_step();
    var hb = mp_ut_msgs(51);
    mp_ut_eq(array_length(hb), 2, "two heartbeats in 31 frames");
    mp_ut_eq(hb[0].rel, 0, "unreliable");
    mp_ut_eq(hb[0].target, 0, "to everybody");
    mp_ut_ok(string_pos("not responding", global.mp_toast) > 0, "we were told P2 stopped responding");
}

function mp_ut09_lead_dialog()
{
    // the guest P2 plays Kris: normally the lead
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    ds_map_replace(global.mp_live_since, 2, current_time - 30000);
    ds_map_replace(global.mp_live_seen, 2, current_time);
    mp_ut_eq(mp_dlg_authority(), 2, "the Kris player leads the dialogue");
    mp_ut_ok(!mp_dlg_is_auth(), "the host does not, while Kris answers");
    ds_map_replace(global.mp_live_seen, 2, current_time - 6000);
    mp_ut_eq(mp_dlg_authority(), 1, "Kris's game frozen: the host leads at once");
    mp_ut_ok(mp_dlg_is_auth(), "the host may turn the pages");
    // a guest's view: page turns and choices from the host are always taken
    mp_ut_session(3, 2, [[1, 2, true], [2, 1, true], [3, 3, true]]);
    ds_map_replace(global.mp_live_since, 2, current_time - 30000);
    ds_map_replace(global.mp_live_seen, 2, current_time);
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "kk"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 0);
    mp_dlg_on_adv(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(array_length(global.mp_dlg_tokens), 1, "the host's page turn is taken even while Kris answers");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "kk"); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 0);
    mp_dlg_on_adv(3, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(array_length(global.mp_dlg_tokens), 1, "a page turn from another guest is dropped");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "kk"); buffer_write(b, buffer_s8, 1); buffer_write(b, buffer_u8, 1);
    mp_dlg_on_choice(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(ds_map_find_value(global.mp_dlg_choice, "kk"), 1, "the host's choice is taken");
    // the page barrier does not wait for a frozen player in the room
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    ds_map_replace(global.mp_live_since, 2, current_time - 30000);
    ds_map_replace(global.mp_live_seen, 2, current_time - 6000);
    var ps = mp_pst_get(2); ps.rm = room;
    global.mp_dlg_barrier_t = -1;
    mp_ut_ok(!mp_present(2), "P2 frozen");
    // (no writer on screen: the barrier is open by definition; checked through the member loop)
    mp_ut_ok(mp_dlg_others_caught_up(), "nothing holds the page for a frozen player");
}

/// Our own text that the lead is demonstrably not showing (it reports another, newer text) continues
/// after 5 s instead of 20 s (playtest 2026-11-20, story event 10).
function mp_ut09_diverged()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var e = { inst: noone, key: "ours", page: 0, halt: 1, begun: true, wait: 160, at_sent: 0, at_t: 0, open_t: current_time - 9000 };
    ds_map_replace(global.mp_dlg_at, 1, { key: "theirs", page: 0, t: current_time - 1000 });
    mp_ut_ok(mp_dlg_diverged(e), "the lead shows another text, newer than ours: diverged");
    ds_map_replace(global.mp_dlg_at, 1, { key: "ours", page: 0, t: current_time - 1000 });
    mp_ut_ok(!mp_dlg_diverged(e), "the lead shows the same text: not diverged");
    ds_map_replace(global.mp_dlg_at, 1, { key: "theirs", page: 0, t: current_time - 20000 });
    mp_ut_ok(!mp_dlg_diverged(e), "the lead's report is older than our text: not proof");
    e.wait = 50;
    ds_map_replace(global.mp_dlg_at, 1, { key: "theirs", page: 0, t: current_time - 1000 });
    mp_ut_ok(!mp_dlg_diverged(e), "not before 5 s");

    // ...and it is really moved on: the catch-up presses Z for it (full run 2026-11-20, story_disconnect:
    // the gate gave the guest's stranded copy back to its player and skipped the catch-up, so it stayed)
    var w = instance_create_depth(-500, -500, 0, obj_mp_remote);
    w.halt = 1; w.msgno = 1; w.siner = 5; w.mp_mirror = false;
    var oldtr = global.mp_dlg_tracked;
    e = { inst: w, key: "ours", page: 1, halt: 1, begun: true, wait: 50, at_sent: 1, at_t: 0, open_t: current_time - 9000 };
    global.mp_dlg_tracked = [e];
    ds_map_replace(global.mp_dlg_at, 1, { key: "ours", page: 1, t: current_time - 100 });
    global.mp_dlg_catch_t = global.mp_frames - 20; global.input_pressed[4] = 0;
    mp_dlg_catch_up();
    mp_ut_eq(global.input_pressed[4], 0, "the lead shows our page: no press");
    e.wait = 160;
    ds_map_replace(global.mp_dlg_at, 1, { key: "theirs", page: 0, t: current_time - 100 });
    global.mp_dlg_catch_t = global.mp_frames - 20; global.input_pressed[4] = 0;
    mp_dlg_catch_up();
    mp_ut_eq(global.input_pressed[4], 1, "the lead shows another text: our copy is moved on (Z)");
    mp_ut_ok(variable_struct_exists(e, "dlog"), "logged once");
    global.input_pressed[4] = 0;
    global.mp_dlg_tracked = oldtr;
    instance_destroy(w);
}

/// Diagnostics for scene copies that take another branch: the held values are named in the log.
function mp_ut09_held_names()
{
    var tp = mp_track_id("plot"), tf = mp_track_id("flag");
    if (tp < 0 || tf < 0) { mp_ut_ok(false, "plot and flag are tracked"); exit; }
    var b = buffer_create(64, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_u8, tp); buffer_write(b, buffer_u16, 0); buffer_write(b, buffer_u8, 0); mp_w_val(b, 50);
    buffer_write(b, buffer_u8, tf); buffer_write(b, buffer_u16, 212); buffer_write(b, buffer_u8, 0); mp_w_val(b, 1);
    var set = { from: 1, type: 1, data: buffer_base64_encode(b, 0, buffer_tell(b)) };
    buffer_seek(b, buffer_seek_start, 0);
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 1);
    var cas = { from: 1, type: 1, data: buffer_base64_encode(b, 0, 2) };
    buffer_delete(b);
    mp_ut_eq(mp_ev_held_names([set]), "plot=50, flag[212]=1", "a value update names each value");
    mp_ut_eq(mp_ev_held_names([set, { from: 1, type: 2, data: "" }, cas]), "plot=50, flag[212]=1, snapshot, item change", "snapshots and item changes are named by kind");
    mp_ut_eq(mp_ev_held_names([]), "", "nothing held");
    mp_ut_eq(mp_ev_held_names([{ from: 1, type: 1, data: "AA==" }]), "", "a truncated update does not throw");
}

// ---------------------------------------------------------------- saves (issue 2)

function mp_ut09_save()
{
    // a guest's save: nothing written here, a request to the host
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_clear();
    mp_ut_ok(mp_save_gate(), "a guest's scr_save is stopped before it writes anything (file or dr.ini)");
    var rq = mp_ut_msgs(55);
    mp_ut_eq(array_length(rq), 1, "one request to the host");
    mp_ut_eq(rq[0].target, 255, "to the host");
    mp_ut_eq(rq[0].rel, 1, "reliable");
    mp_ut_ok(mp_save_gate(), "the same press again");
    mp_ut_eq(array_length(mp_ut_msgs(55)), 1, "no second request for the same press");
    mp_ut_eq(global.mp_toast, "Saving on the host...", "the guest is told where it is saved");
    // the host: queues it, answers; a duplicate within 3 s is answered at once
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_save_last_t = current_time - 60000;
    var b = mp_ut_pb(); buffer_write(b, buffer_u16, 5); buffer_write(b, buffer_u16, room);
    mp_save_on_req(2, mp_ut_go(b));
    mp_ut_eq(array_length(global.mp_save_pending), 1, "the host queued P2's request");
    mp_save_on_req(2, mp_ut_go(b));
    mp_ut_eq(array_length(global.mp_save_pending), 1, "a duplicate request is not queued twice");
    buffer_delete(b);
    global.mp_save_last_t = current_time;
    var b2 = mp_ut_pb(); buffer_write(b2, buffer_u16, 6); buffer_write(b2, buffer_u16, room);
    mp_ut_clear();
    mp_save_on_req(2, mp_ut_go(b2)); buffer_delete(b2);
    var dn = mp_ut_msgs(56);
    mp_ut_eq(array_length(dn), 1, "just saved: answered at once with that save");
    mp_ut_eq(dn[0].target, 2, "to the guest who asked");
    mp_ut_eq(mp_ut_rd(dn[0].b, [buffer_u8, buffer_u16, buffer_u8]), [2, 6, 1], "answer: for P2, request 6, saved");
    // the host is in a battle: the request waits (and expires after 60 s with a "not saved")
    global.mp_save_pending = [{ from: 2, seq: 5, t: current_time - 61000 }];
    global.mp_ev_local = true;
    mp_ut_clear();
    mp_save_host_step();
    mp_ut_eq(array_length(global.mp_save_pending), 0, "an expired request is dropped");
    var ex = mp_ut_msgs(56);
    mp_ut_eq(array_length(ex), 1, "and answered");
    mp_ut_eq(mp_ut_rd(ex[0].b, [buffer_u8, buffer_u16, buffer_u8]), [2, 5, 0], "with 'not saved'");
    global.mp_ev_local = false;
    // the guest hears the answer
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_save_wait = 9;
    var d = mp_ut_in(1, 56); buffer_write(d, buffer_u8, 2); buffer_write(d, buffer_u16, 9); buffer_write(d, buffer_u8, 1); mp_ut_deliver(d);
    mp_ut_eq(global.mp_save_wait, -1, "the guest's request is answered");
    mp_ut_eq(global.mp_toast, "Saved on the host", "and the guest is told");
    global.mp_save_wait = 4;
    d = mp_ut_in(1, 56); buffer_write(d, buffer_u8, 3); buffer_write(d, buffer_u16, 4); buffer_write(d, buffer_u8, 1); mp_ut_deliver(d);
    mp_ut_eq(global.mp_save_wait, 4, "an answer for another player is not ours");
    d = mp_ut_in(3, 56); buffer_write(d, buffer_u8, 2); buffer_write(d, buffer_u16, 4); buffer_write(d, buffer_u8, 1); mp_ut_deliver(d);
    mp_ut_eq(global.mp_save_wait, 4, "only the host answers");
    // no session: the game saves as always
    mp_lobby_reset(); global.mp_local_id = 0;
    mp_ut_ok(!mp_save_gate(), "single player: scr_save runs");
}

function mp_ut09_save_menu()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_save_popup(), undefined, "nobody's save menu is open");
    var b = mp_ut_in(2, 54);
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, "Kris"); buffer_write(b, buffer_f64, 2); buffer_write(b, buffer_f64, 5400); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    var p = mp_save_popup();
    mp_ut_ok(!is_undefined(p) && p.pid == 2, "P2's save popup is shown here");
    mp_ut_eq(p.s.coord, 0, "cursor on SAVE");
    mp_ut_eq(p.s.level, 2, "with what P2's menu shows");
    mp_ut_eq(global.interact, 0, "it does not take this player's controls");
    b = mp_ut_in(2, 54);
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, "Kris"); buffer_write(b, buffer_f64, 2); buffer_write(b, buffer_f64, 5400); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    var pp = mp_save_popup();
    mp_ut_eq(pp.s.coord, 2, "then 'saved'");
    b = mp_ut_in(2, 54);
    buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, ""); buffer_write(b, buffer_f64, 0); buffer_write(b, buffer_f64, 0); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_eq(mp_save_popup(), undefined, "closed with P2's menu");
    // in another room: not shown
    b = mp_ut_in(2, 54);
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room + 1);
    buffer_write(b, buffer_string, "Kris"); buffer_write(b, buffer_f64, 2); buffer_write(b, buffer_f64, 5400); buffer_write(b, buffer_u16, room + 1);
    mp_ut_deliver(b);
    mp_ut_eq(mp_save_popup(), undefined, "a save menu in another room is not shown");
    // our own menu is reported (open + cursor), and once closed
    var o = mp_save_menu_obj();
    if (o < 0) exit;
    mp_ut_clear();
    var m = instance_create_depth(0, 0, 0, o);
    global.interact = 0;
    mp_save_step();
    var rep = mp_ut_msgs(54);
    mp_ut_eq(array_length(rep), 1, "our open save menu is reported");
    mp_ut_eq(mp_ut_rd(rep[0].b, [buffer_u8, buffer_u8]), [1, 0], "open, cursor on SAVE");
    mp_ut_clear();
    mp_save_step();
    mp_ut_eq(array_length(mp_ut_msgs(54)), 0, "not again while nothing changes");
    with (m) instance_destroy();
    mp_save_step();
    var cl = mp_ut_msgs(54);
    mp_ut_eq(mp_ut_rd(cl[0].b, [buffer_u8]), [0], "and reported closed");
    global.interact = 0;
}

// ---------------------------------------------------------------- puzzle props (issues 8, 11)

function mp_ut09_props()
{
    var bo = asset_get_index("obj_pushableblock");
    if (bo < 0) { mp_ut_ok(true, "no pushable block in this chapter (skipped)"); exit; }
    var blk = instance_create_depth(400, 300, 0, bo);
    var key = mp_prop_key(blk);
    mp_ut_ok(string_pos("obj_pushableblock#", key) == 1, "a block is named by object and creation order");
    mp_ut_eq(mp_prop_find(key), blk, "and found again by that name");
    mp_ut_eq(mp_prop_find("obj_pushableblock#99"), noone, "an unknown index is nobody");
    mp_ut_eq(mp_prop_find("nonsense"), noone, "a malformed key is nobody");
    // a guest pushes: applied here (the game's own code ran), reported to the host only
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_ok(mp_prop_on_interact(blk), "a registered prop");
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "a Z on a box is not shared yet (it may not move)");
    mp_prop_push_detect();
    blk.movecourse = 1; blk.movedir = 1;                // the game's own push starts
    mp_prop_push_detect();
    var a = mp_ut_msgs(52);
    mp_ut_eq(array_length(a), 1, "one action message");
    mp_ut_eq(a[0].target, 255, "to the host");
    var r = mp_ut_rd(a[0].b, [buffer_u8, buffer_string, buffer_string, buffer_u8, buffer_u16]);
    mp_ut_eq(r, [2, key, "push", 1, room], "origin, prop, action, direction, room");
    mp_ut_ok(global.mp_replay_quiet > global.mp_frames, "a puzzle press is not a party scene");
    blk.movecourse = 0; mp_prop_push_detect();
    // the host receives it: applies the push here (8 px x 5 frames, nobody's controls taken), passes it on
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    global.interact = 0;
    var b = mp_ut_in(2, 52);
    buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "push"); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    for (var i = 0; i < 6; i++) mp_prop_push_step();
    mp_ut_eq(blk.x, 440, "the host's copy of the block moved 40 px right");
    mp_ut_eq(global.interact, 0, "the host's player was not frozen by it");
    var pass = mp_ut_msgs(52);
    mp_ut_eq(array_length(pass), 1, "passed on once (not back to the sender)");
    mp_ut_eq(pass[0].target, 3, "to the other guest");
    // a guest cannot report an action for somebody else
    mp_ut_clear();
    b = mp_ut_in(2, 52);
    buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "push"); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "an action claimed for another player is dropped");
    mp_ut_eq(blk.x, 440, "and not applied");
    // the host's puzzle state: sent when it changes, taken by the guests
    mp_ut_clear();
    global.mp_prop_state_sig = "";
    mp_prop_state_step();
    var st = mp_ut_msgs(53);
    mp_ut_eq(array_length(st), 1, "the host sends its puzzle state");
    mp_ut_clear();
    mp_prop_state_step();
    mp_ut_eq(array_length(mp_ut_msgs(53)), 0, "not again while nothing changed");
    // a guest whose block is elsewhere takes the host's position (no own push in flight)
    ds_map_clear(global.mp_prop_pred);
    var sig = json_stringify(mp_prop_collect());
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    blk.x = 300;
    b = mp_ut_in(1, 53); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, sig); mp_ut_deliver(b);
    mp_ut_eq(blk.x, 440, "reconciled to the host's position");
    // ... unless we moved it ourselves a moment ago (our action is on its way to the host)
    blk.x = 480;
    ds_map_replace(global.mp_prop_pred, key, current_time);
    b = mp_ut_in(1, 53); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, sig); mp_ut_deliver(b);
    mp_ut_eq(blk.x, 480, "our own fresh push is kept until the host's answer can arrive");
    // only the host's state counts
    ds_map_clear(global.mp_prop_pred);
    b = mp_ut_in(3, 53); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, sig); mp_ut_deliver(b);
    mp_ut_eq(blk.x, 480, "another guest's state is ignored");
    with (blk) instance_destroy();
}

function mp_ut09_props_suits()
{
    var so = asset_get_index("obj_suitspuzz");
    var bo = asset_get_index("obj_suitspuzz_button");
    if (so < 0 || bo < 0) { mp_ut_ok(true, "no suits puzzle in this chapter (skipped)"); exit; }
    var pz = instance_create_depth(100, 60, 0, so);
    with (pz) { max_suit = 3; sol[0] = 3; sol[1] = 4; sol[2] = 3; }
    var b0 = instance_create_depth(100, 200, 0, bo);
    var b1 = instance_create_depth(140, 200, 0, bo);
    var b2 = instance_create_depth(180, 200, 0, bo);
    // the guest pressed "spade" then "swap": the host replays both on the same buttons, in order
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var keys = [mp_prop_key(b0), mp_prop_key(b2)];
    for (var i = 0; i < 2; i++)
    {
        var b = mp_ut_in(2, 52);
        buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, keys[i]); buffer_write(b, buffer_string, "event0"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
        mp_ut_deliver(b);
    }
    mp_ut_eq(pz.suit[0], 3, "spade then swap: the first suit is a club in the host's game too");
    mp_ut_eq(pz.cur_s, 1, "one suit placed");
    // the state reaches a guest whose puzzle is behind
    var sig = json_stringify(mp_prop_collect());
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    pz.suit[0] = 0; pz.cur_s = 0;
    var b = mp_ut_in(1, 53); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, sig); mp_ut_deliver(b);
    mp_ut_eq(pz.suit[0], 3, "the guest's puzzle shows the host's suits");
    mp_ut_eq(pz.cur_s, 1, "and the same position in the row");
    with (b0) instance_destroy(); with (b1) instance_destroy(); with (b2) instance_destroy();
    with (pz) instance_destroy();
}

function mp_ut09_props_feet()
{
    var go = asset_get_index("obj_glowtile");
    if (go < 0) { mp_ut_ok(true, "no glow tiles in this chapter (skipped)"); exit; }
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var t = instance_create_depth(obj_mainchara.x + 300, obj_mainchara.y, 0, go);
    t.active = 1;
    var p = mp_ut09_puppet(2, t.x - 10, t.y - 30);
    mp_prop_feet_step();
    // the remote player's feet (Kris's box at their position) overlap the tile: stepped on
    var over = collision_rectangle(p.x + (obj_mainchara.bbox_left - obj_mainchara.x), p.y + (obj_mainchara.bbox_top - obj_mainchara.y),
                                   p.x + (obj_mainchara.bbox_right - obj_mainchara.x), p.y + (obj_mainchara.bbox_bottom - obj_mainchara.y), go, false, true);
    mp_ut_eq(t.stepped, (over != noone) ? 1 : 0, "a tile under another player's feet counts as stepped on here");
    p.x = t.x + 500; t.stepped = 0;
    mp_prop_feet_step();
    mp_ut_eq(t.stepped, 0, "not when they stand elsewhere");
    with (p) instance_destroy(); ds_map_clear(global.mp_remotes);
    with (t) instance_destroy();
}

/// Chapter 2+ puzzles test place_meeting(x, y, obj_mainchara) in their own Step: through the hook,
/// mp_feet_meeting also sees the other players' feet (Kris's box at their position).
function mp_ut09_feet_meeting()
{
    var go = asset_get_index("obj_ch2_blue_button");
    if (go < 0) go = asset_get_index("obj_glowtile");
    if (go < 0) { mp_ut_ok(true, "no floor puzzle object in this chapter (skipped)"); exit; }
    var t = instance_create_depth(obj_mainchara.x + 300, obj_mainchara.y + 200, 0, go);
    var m = obj_mainchara;
    var cx = (t.bbox_left + t.bbox_right) / 2, cy = (t.bbox_top + t.bbox_bottom) / 2;
    var ox = (m.bbox_left + m.bbox_right) / 2 - m.x, oy = (m.bbox_top + m.bbox_bottom) / 2 - m.y;
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var keep_party = [global.char[0], global.char[1], global.char[2]];
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 0;       // Kris, Susie (the player of P2)
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "nobody on it");
    var p = mp_ut09_puppet(2, cx - ox, cy - oy);
    with (t) mp_ut_ok(mp_feet_meeting(x, y), "another player stands on it: pressed here too");
    global.char[1] = 0;
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "0.11.1: not a player whose character is not in the party (watching)");
    global.char[1] = 2;
    p.net_visible = 0;
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "not a player who is not in this room (puppet hidden)");
    p.net_visible = 1; p.first = true;
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "not before the puppet's first position");
    p.first = false; p.x += 400; p.y += 400;
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "not when they stand elsewhere");
    p.x -= 400; p.y -= 400;
    with (t) mp_ut_ok(mp_feet_meeting(x, y), "(back on it)");
    global.char[0] = keep_party[0]; global.char[1] = keep_party[1]; global.char[2] = keep_party[2];
    global.mp_lobby.started = false;
    mp_ut_eq(mp_active(), false, "(no session now)");
    with (t) mp_ut_ok(!mp_feet_meeting(x, y), "outside a session only the local player counts (vanilla)");
    global.mp_lobby.started = true;
    with (p) instance_destroy(); ds_map_clear(global.mp_remotes);
    with (t) instance_destroy();
}

/// Milestone 19: latching floor switches (chapter 2's blue button, mouse switches) under host authority.
/// A stand-in object registered as a latch, so it runs in every chapter.
function mp_ut09_latch()
{
    mp_prop_define("obj_mp_remote", { vars: ["pressed"], latch: "pressed" });
    var k = ds_map_find_value(global.mp_props, "obj_mp_remote");
    mp_ut_eq([k.act, k.feet, k.latch, k.idle], ["", false, "pressed", ""], "options not given get their defaults");
    var t = instance_create_depth(-900, -900, 0, obj_mp_remote);
    t.pressed = 0; t.first = true; t.net_visible = 0;
    var key = mp_prop_key(t);
    // a guest's own step presses it: reported to the host once
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_prop_latch_step();
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "nothing while it is up");
    t.pressed = 1;
    mp_prop_latch_step(); mp_prop_latch_step();
    var a = mp_ut_msgs(52);
    mp_ut_eq(array_length(a), 1, "pressed here: one report");
    if (array_length(a) == 1)
    {
        mp_ut_eq(a[0].target, 255, "to the host");
        mp_ut_eq(mp_ut_rd(a[0].b, [buffer_u8, buffer_string, buffer_string]), [2, key, "feet"], "origin, prop, 'feet'");
    }
    // the host's state never releases a latch
    mp_ut_clear();
    ds_map_clear(global.mp_prop_pred);
    var b = mp_ut_in(1, 53);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, json_stringify([[key, [0]]]));
    mp_ut_deliver(b);
    mp_ut_eq(t.pressed, 1, "the host's 0 does not release our press");
    // another player's press arrives (host relay): replayed as a forced feet contact, not as a value
    t.pressed = 0; t.mp_latch_prev = false;
    b = mp_ut_in(1, 52);
    buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "feet"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_eq(t.pressed, 0, "the value is not simply set (the object's own code must run)");
    with (t) mp_ut_ok(mp_feet_meeting(x, y), "its own Step now sees feet on it");
    t.pressed = 1;                                         // ...and its own code pressed it
    mp_prop_latch_step();
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "the replay is not reported again");
    mp_ut_ok(!t.mp_latch_quiet, "(quiet once)");
    // the host's state says pressed, ours is up (we missed it): replayed the same way
    t.pressed = 0; t.mp_latch_prev = false; t.mp_feet_force = -1;
    b = mp_ut_in(1, 53);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, json_stringify([[key, [1]]]));
    mp_ut_deliver(b);
    mp_ut_ok(t.mp_feet_force >= global.mp_frames, "the host's 1: a forced feet contact here");
    mp_ut_eq(t.pressed, 0, "(the object presses itself in its Step)");
    // already pressed: a further press changes nothing
    t.pressed = 1; t.mp_feet_force = -1;
    mp_prop_force_feet(t, k);
    mp_ut_eq(t.mp_feet_force, -1, "already on: no forced contact");
    // the host passes a guest's press on to everybody else
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    mp_ut_clear();
    t.pressed = 0; t.mp_feet_force = -1;
    b = mp_ut_in(2, 52);
    buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "feet"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_ok(t.mp_feet_force >= global.mp_frames, "host: the guest's press is replayed in the host's game");
    var pass = mp_ut_msgs(52);
    mp_ut_eq(array_length(pass), 1, "passed on once");
    if (array_length(pass) == 1) mp_ut_eq(pass[0].target, 3, "to the other guest");
    with (t) instance_destroy();
    ds_map_delete(global.mp_props, "obj_mp_remote");
    ds_map_clear(global.mp_prop_pred);
    mp_ut_clear();
}

/// The host's values wait while the object's own sequence runs (opts.idle), e.g. the keyboard puzzle's
/// fail / win animation.
function mp_ut09_prop_idle()
{
    mp_prop_define("obj_mp_remote", { vars: ["word"], idle: "con" });
    var t = instance_create_depth(-900, -900, 0, obj_mp_remote);
    t.word = "AG"; t.con = 11; t.first = true; t.net_visible = 0;
    var key = mp_prop_key(t);
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    ds_map_clear(global.mp_prop_pred);
    var b = mp_ut_in(1, 53);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, json_stringify([[key, ["AGR"]]]));
    mp_ut_deliver(b);
    mp_ut_eq(t.word, "AG", "a sequence runs here: the host's value waits");
    t.con = 0;
    b = mp_ut_in(1, 53);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, json_stringify([[key, ["AGR"]]]));
    mp_ut_deliver(b);
    mp_ut_eq(t.word, "AGR", "idle: the host's value is taken");
    with (t) instance_destroy();
    ds_map_delete(global.mp_props, "obj_mp_remote");
    mp_ut_clear();
}

/// Chapter 2's keyboard puzzle: only the host's game types; a guest's letter report is refused.
function mp_ut09_kbd()
{
    var co = asset_get_index("obj_ch2_keyboardpuzzle_controller");
    var to = asset_get_index("obj_ch2_keyboardpuzzle_tile");
    if (co < 0 || to < 0) { mp_ut_ok(true, "no keyboard puzzle in this chapter (skipped)"); exit; }
    var c = instance_create_depth(-900, -900, 0, co, { puzzle_id: 0 });
    var t = instance_create_depth(-800, -900, 0, to);
    with (c) { idealString = "AB"; idealLetter = ["A", "B"]; init = 1; letterCount = 0; currentString = ""; con = 0; }
    t.myString = "A";
    var key = mp_prop_key(t);
    // a guest's own tile press: no letter typed here, nothing sent (the host's game types)
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    c.addString = t.myString; with (t) mp_kbd_letter();
    mp_ut_eq(c.currentString, "", "guest: its own step types nothing");
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "guest: and sends nothing");
    // the host's letter arrives: typed here by the controller's own event
    var b = mp_ut_in(1, 52);
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "kbd"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_eq([c.currentString, c.letterCount], ["A", 1], "guest: the host's letter is typed");
    // the host types and sends
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_clear();
    with (c) { letterCount = 0; currentString = ""; }
    c.addString = t.myString; with (t) mp_kbd_letter();
    mp_ut_eq(c.currentString, "A", "host: typed");
    var a = mp_ut_msgs(52);
    mp_ut_eq(array_length(a), 1, "host: the letter is sent");
    if (array_length(a) == 1) mp_ut_eq(a[0].target, 0, "to everybody");
    // a guest cannot type through the host
    mp_ut_clear();
    b = mp_ut_in(2, 52);
    buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, key); buffer_write(b, buffer_string, "kbd"); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u16, room);
    mp_ut_deliver(b);
    mp_ut_eq(c.currentString, "A", "host: a guest's letter report is refused");
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "and not passed on");
    // alone: the game's own call
    global.mp_lobby.started = false;
    with (c) { letterCount = 0; currentString = ""; }
    c.addString = t.myString; with (t) mp_kbd_letter();
    mp_ut_eq(c.currentString, "A", "no session: vanilla");
    global.mp_lobby.started = true;
    with (t) instance_destroy();
    if (variable_instance_exists(c, "monitor") && instance_exists(c.monitor)) with (c.monitor) instance_destroy();
    with (c) instance_destroy();
    mp_ut_clear();
}

/// Milestone 20: a latch only for instances that latch (latch_when: chapters 4-5's one-time floor switches).
function mp_ut09_latch_when()
{
    mp_prop_define("obj_mp_remote", { vars: ["pressed"], latch: "pressed", latch_when: "pushonce" });
    var k = ds_map_find_value(global.mp_props, "obj_mp_remote");
    var t = instance_create_depth(-900, -900, 0, obj_mp_remote);
    t.pressed = 0; t.pushonce = false; t.first = true; t.net_visible = 0;
    var key = mp_prop_key(t);
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_prop_latch_step(); t.pressed = 1; mp_prop_latch_step();
    mp_ut_eq(array_length(mp_ut_msgs(52)), 0, "a momentary switch: a press is not reported (the feet decide)");
    mp_prop_force_feet(t, k);
    mp_ut_ok(!variable_instance_exists(t, "mp_feet_force"), "and never forced");
    t.pressed = 0;
    ds_map_clear(global.mp_prop_pred);
    var b = mp_ut_in(1, 53);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, json_stringify([[key, [1]]]));
    mp_ut_deliver(b);
    mp_ut_ok(!variable_instance_exists(t, "mp_feet_force") && t.pressed == 0, "nor replayed from the host's state");
    t.pushonce = true; t.pressed = 0; t.mp_latch_prev = false;
    mp_prop_latch_step(); t.pressed = 1; mp_prop_latch_step();
    mp_ut_eq(array_length(mp_ut_msgs(52)), 1, "a one-time switch: reported");
    with (t) instance_destroy();
    ds_map_delete(global.mp_props, "obj_mp_remote");
    ds_map_clear(global.mp_prop_pred);
    mp_ut_clear();
}

/// Milestone 20: chapter 3's quiz tiles answer the question - only the Kris player's feet, in every game.
function mp_ut09_feet_kris()
{
    var t = instance_create_depth(obj_mainchara.x + 300, obj_mainchara.y + 200, 0, obj_mp_remote);
    t.first = true; t.net_visible = 0;
    t.sprite_index = obj_mainchara.sprite_index; t.mask_index = obj_mainchara.sprite_index;   // a tile-sized box
    mp_ut_ok(t.bbox_right > t.bbox_left, "(the stand-in tile has a collision box)");
    var m = obj_mainchara;
    var cx = (t.bbox_left + t.bbox_right) / 2, cy = (t.bbox_top + t.bbox_bottom) / 2;
    var ox = (m.bbox_left + m.bbox_right) / 2 - m.x, oy = (m.bbox_top + m.bbox_bottom) / 2 - m.y;
    // we are Susie (P2), P1 plays Kris, P3 plays Ralsei
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    var kp = mp_ut09_puppet(1, cx - ox + 500, cy - oy);
    var rp = mp_ut09_puppet(3, cx - ox, cy - oy);
    with (t) mp_ut_ok(!mp_feet_kris(x, y), "Ralsei's player stands on it: no answer");
    kp.x -= 500;
    with (t) mp_ut_ok(mp_feet_kris(x, y), "Kris's player stands on it: answered here too");
    kp.net_visible = 0;
    with (t) mp_ut_ok(!mp_feet_kris(x, y), "Kris not in this room: not here");
    kp.net_visible = 1;
    // nobody plays Kris: the host's feet
    mp_ut_session(2, 2, [[1, 3, true], [2, 2, true], [3, 4, true]]);
    with (t) mp_ut_ok(mp_feet_kris(x, y), "no Kris player: the host's feet answer");
    // we are the Kris player: our own feet, not the others'
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    with (t) mp_ut_ok(!mp_feet_kris(x, y), "Kris's own game: the others' feet do not answer");
    global.mp_lobby.started = false;
    with (t) mp_ut_ok(!mp_feet_kris(x, y), "alone: the local player only (vanilla)");
    global.mp_lobby.started = true;
    with (kp) instance_destroy(); with (rp) instance_destroy(); ds_map_clear(global.mp_remotes);
    with (t) instance_destroy();
}

/// Milestone 22: the yellow SOUL's shots are run in every game (chapter 2 only).
function mp_ut09_yshot()
{
    var so = asset_get_index("obj_yheart_shot");
    if (so < 0) { mp_ut_ok(true, "no yellow SOUL in this chapter (skipped)"); exit; }
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_bt.active = true; global.mp_bt.id = 9;
    with (so) instance_destroy();
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam), vy = camera_get_view_y(cam);
    // our heart shoots (a big, charged shot)
    var mine = instance_create_depth(vx + 100, vy + 200, 0, so);
    mine.big = 1; mine.hspeed = 9; mine.friction = -0.4; mine.image_xscale = 0.1; mine.image_yscale = 2; mine.image_alpha = 0.5; mine.damage = 4;
    mp_yshot_step(); mp_yshot_step();
    var a = mp_ut_msgs(60);
    mp_ut_eq(array_length(a), 1, "our shot is sent once");
    if (array_length(a) == 1)
    {
        mp_ut_eq(a[0].target, 0, "to everybody");
        var r = mp_ut_rd(a[0].b, [buffer_u16, buffer_u16, buffer_f32, buffer_f32, buffer_u8, buffer_f32, buffer_f32]);
        mp_ut_eq([r[0], r[2], r[3], r[4], r[5], r[6]], [9, 100, 200, 1, 9, -0.4], "battle, place in the view, big, speed, friction");
        mp_ut_ok(r[1] > 0, "(numbered, milestone 29)");
    }
    mp_ut_eq(mp_yshot_own(), 1, "one shot of ours on screen");
    // another player's shot arrives: the same shot runs here, not sent back, not counted as ours
    mp_ut_clear();
    var b = mp_ut_in(1, 60);
    buffer_write(b, buffer_u16, 9); buffer_write(b, buffer_u16, 1); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_f32, 120); buffer_write(b, buffer_u8, 0);
    buffer_write(b, buffer_f32, 16); buffer_write(b, buffer_f32, 0); buffer_write(b, buffer_s16, mine.sprite_index);
    buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_f32, 1);
    mp_ut_deliver(b);
    mp_ut_eq(instance_number(so), 2, "the other player's shot runs here");
    var theirs = noone;
    with (so) if (variable_instance_exists(id, "mp_remote")) theirs = id;
    mp_ut_ok(theirs != noone, "(marked as theirs)");
    if (theirs != noone) mp_ut_eq([theirs.x - vx, theirs.y - vy, theirs.hspeed, theirs.big, theirs.mp_from], [50, 120, 16, 0, 1], "at their place, with their speed");
    mp_yshot_step();
    mp_ut_eq(array_length(mp_ut_msgs(60)), 0, "their shot is not sent back");
    mp_ut_eq(mp_yshot_own(), 1, "and does not count against our 3 shots");
    // a shot of another battle is dropped
    b = mp_ut_in(1, 60);
    buffer_write(b, buffer_u16, 8); buffer_write(b, buffer_u16, 2); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_f32, 120); buffer_write(b, buffer_u8, 0);
    buffer_write(b, buffer_f32, 16); buffer_write(b, buffer_f32, 0); buffer_write(b, buffer_s16, -1);
    buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_f32, 1);
    mp_ut_deliver(b);
    mp_ut_eq(instance_number(so), 2, "another battle's shot: dropped");
    with (so) instance_destroy();
    global.mp_bt.active = false; global.mp_bt.id = 0;
    mp_ut_clear();
}

/// Milestone 23: aimed bullets aim at the nearest player's SOUL (view-relative remote souls).
function mp_ut09_aim()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    ds_map_clear(global.mp_soulbuf);
    var now = 500000;
    // our SOUL at (100, 100); P2's at view (300, 100); P3's at view (100, 300); the view at (1000, 0)
    for (var i = 0; i < 4; i++) { mp_soul_add(2, 300, 100, 2, i + 1, now - 150 + (i * 33)); mp_soul_add(3, 100, 300, 3, i + 1, now - 150 + (i * 33)); }
    var vx = 1000, vy = 0;
    mp_ut_eq(mp_aim_choose(1105, 108, 1100, 100, vx, vy, now), [1100, 100], "a bullet next to our SOUL aims at ours");
    mp_ut_eq(mp_aim_choose(1290, 110, 1100, 100, vx, vy, now), [1300, 100], "next to P2's SOUL: at P2's");
    mp_ut_eq(mp_aim_choose(1100, 290, 1100, 100, vx, vy, now), [1100, 300], "next to P3's SOUL: at P3's");
    mp_ut_eq(mp_aim_choose(1100, 290, 1100, 100, vx, vy, now + 2000), [1100, 100], "a SOUL not seen for 0.6 s is not aimed at");
    var m = global.mp_lobby.members; m[2].online = false;
    mp_ut_eq(mp_aim_choose(1100, 290, 1100, 100, vx, vy, now), [1100, 100], "an offline player is not aimed at");
    m[2].online = true;
    // the same distance to two remote SOULs: the lower player id, in every game
    ds_map_clear(global.mp_soulbuf);
    for (var i = 0; i < 4; i++) { mp_soul_add(3, 300, 0, 3, i + 1, now - 150 + (i * 33)); mp_soul_add(2, 300, 200, 2, i + 1, now - 150 + (i * 33)); }
    mp_ut_eq(mp_aim_choose(1308, 108, 1100, 500, vx, vy, now), [1300, 200], "a tie: the lower player id (P2)");
    ds_map_clear(global.mp_soulbuf);
    mp_ut_eq(mp_aim_choose(1300, 100, 1100, 500, vx, vy, now), [1100, 500], "no other SOULs: our own (vanilla)");
}

/// Milestone 24: scenes that react to Kris's movement read the Kris player's puppet in a guest's game.
function mp_ut09_kris_reads()
{
    var m = obj_mainchara;
    var keep_px = variable_instance_exists(m, "px") ? m.px : 0;
    m.px = 0;
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var k = mp_ut09_puppet(1, m.x + 40, m.y - 20);
    mp_ut_eq(mp_kris_inst(), k, "a guest's game: Kris is the Kris player's puppet");
    mp_ut_eq([mp_kris_x(), mp_kris_y()], [k.x, k.y], "Kris's position");
    // the puppet runs: one step of its own movement (easing towards the network position)
    k.last_update = current_time; k.net_sprite = -1; k.net_yscale = 1;
    k.net_x = k.x + 12; k.net_y = k.y;
    with (k) mp_remote_step();
    mp_ut_eq(mp_kris_px(), 6, "Kris's speed this frame (half the way to the network position)");
    mp_ut_eq(mp_kris_py(), 0, "(not moving up or down)");
    mp_ut_eq(m.px, 0, "not our own (standing) character's");
    k.net_visible = 0;
    mp_ut_eq(mp_kris_x(), m.x, "Kris not in this room: our own player");
    k.net_visible = 1;
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_kris_inst(), noone, "we play Kris: our own player");
    mp_ut_eq(mp_kris_px(), m.px, "(our own speed)");
    global.mp_lobby.started = false;
    mp_ut_eq(mp_kris_inst(), noone, "alone: vanilla");
    global.mp_lobby.started = true;
    with (k) instance_destroy(); ds_map_clear(global.mp_remotes);
    m.px = keep_px;
}

// ---------------------------------------------------------------- battles (issues 6, 7)

function mp_ut09_dmg()
{
    var keep_hp = mp_copy1(global.hp);
    var keep_char = mp_copy1(global.char);
    global.char[0] = 1; global.char[1] = 2; global.char[2] = 3;
    // the host: P2 (Susie) reports a hit on its own soul
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 4, true]]);
    global.mp_bt.active = true; global.mp_bt.id = 7;
    global.hp[2] = 100;
    var b = mp_ut_in(2, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 1); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_f32, -12); buffer_write(b, buffer_f32, 100);
    mp_ut_deliver(b);
    mp_ut_eq(global.hp[2], 88, "the host applies P2's reported hit to Susie");
    var hp = mp_ut_msgs(58);
    mp_ut_eq(array_length(hp), 1, "and tells everybody the authoritative HP");
    mp_ut_eq(mp_ut_rd(hp[0].b, [buffer_u16, buffer_u8, buffer_f32]), [7, 2, 88], "battle, character, HP");
    // the same report again (a resend): nothing
    b = mp_ut_in(2, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 1); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_f32, -12); buffer_write(b, buffer_f32, 100);
    mp_ut_deliver(b);
    mp_ut_eq(global.hp[2], 88, "a duplicate report is not applied twice");
    // two players hitting unplayed Ralsei: both count (no lost hit)
    global.hp[3] = 70;
    b = mp_ut_in(2, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 2); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_f32, -10); buffer_write(b, buffer_f32, 70); mp_ut_deliver(b);
    b = mp_ut_in(3, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 1); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_f32, -15); buffer_write(b, buffer_f32, 70); mp_ut_deliver(b);
    mp_ut_eq(global.hp[3], 45, "both hits on Ralsei count: 70 - 10 - 15");
    // nobody may damage another player's character from their game
    b = mp_ut_in(3, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 2); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_f32, -30); buffer_write(b, buffer_f32, 88); mp_ut_deliver(b);
    mp_ut_eq(global.hp[2], 88, "P3 cannot damage Susie (P2's heart)");
    b = mp_ut_in(2, 57); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u16, 3); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_f32, 20); buffer_write(b, buffer_f32, 88); mp_ut_deliver(b);
    mp_ut_eq(global.hp[2], 88, "a 'damage' that heals is refused");
    b = mp_ut_in(2, 57); buffer_write(b, buffer_u16, 6); buffer_write(b, buffer_u16, 4); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_f32, -5); buffer_write(b, buffer_f32, 88); mp_ut_deliver(b);
    mp_ut_eq(global.hp[2], 88, "a report from another battle is ignored");
    // a guest takes the host's HP and never sends its own HP as a plain value in a shared battle
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_bt.active = true; global.mp_bt.id = 7;
    global.hp[3] = 60;
    b = mp_ut_in(1, 58); buffer_write(b, buffer_u16, 7); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_f32, 45); mp_ut_deliver(b);
    mp_ut_eq(global.hp[3], 45, "the guest takes the host's HP for Ralsei");
    mp_ut_clear();
    global.hp[2] = 50;
    mp_world_scan_all(); mp_world_flush();
    var sets = mp_ut_msgs(1);
    var hp_sent = false;
    for (var i = 0; i < array_length(sets); i++)
    {
        var sb = sets[i].b;
        var fl = buffer_read(sb, buffer_u8); var cnt = buffer_read(sb, buffer_u8);
        for (var k = 0; k < cnt; k++)
        {
            var tid = buffer_read(sb, buffer_u8); buffer_read(sb, buffer_u16); buffer_read(sb, buffer_u8); mp_r_val(sb);
            if (fl & 1) mp_r_val(sb);
            if (global.mp_track[tid].name == "hp") hp_sent = true;
        }
    }
    mp_ut_ok(!hp_sent, "in a shared battle a guest's HP goes to the host only as damage reports");
    // our own soul's hit: reported as a delta with a sequence number
    mp_ut_clear();
    global.hp[2] = 50;
    mp_dmg_before(1);
    global.hp[2] = 41;
    mp_dmg_step();
    var dm = mp_ut_msgs(57);
    mp_ut_eq(array_length(dm), 1, "one damage report");
    mp_ut_eq(dm[0].target, 255, "to the host");
    var dr = mp_ut_rd(dm[0].b, [buffer_u16, buffer_u16, buffer_u8, buffer_f32]);
    mp_ut_eq([dr[0], dr[2], dr[3]], [7, 2, -9], "battle 7, Susie, -9 HP");
    global.mp_bt.active = false; global.mp_bt.id = 0;
    global.hp = keep_hp; global.char = keep_char;
}

function mp_ut09_souls()
{
    var e = { s: [], ch: 2, jit: 0, last_t: 0 };
    ds_map_replace(global.mp_soulbuf, 2, e);
    var t0 = 100000;
    for (var i = 0; i < 6; i++) mp_soul_add(2, i * 10, 50, 2, i + 1, t0 + (i * 33));
    e = ds_map_find_value(global.mp_soulbuf, 2);
    mp_ut_eq(array_length(e.s), 6, "six samples kept");
    var p = mp_soul_pos(e, t0 + (5 * 33) + 50);
    mp_ut_ok(p[0] > 40 && p[0] < 50, "drawn between the last samples, ~50 ms behind (x " + string(p[0]) + ")");
    mp_ut_eq(p[1], 50, "y interpolated too");
    // an old or repeated sample is dropped
    mp_soul_add(2, 999, 999, 2, 3, t0 + 300);
    mp_soul_add(2, 999, 999, 2, 6, t0 + 300);
    mp_ut_eq(array_length(e.s), 6, "out-of-order and duplicate samples are dropped");
    // late samples: carry on along the movement for a moment, never far
    var q = mp_soul_pos(e, t0 + (5 * 33) + 200);
    mp_ut_ok(q[0] > 50 && q[0] <= 50 + 20, "behind on samples: a short extrapolation (x " + string(q[0]) + ")");
    // a teleport is not slid across
    mp_soul_add(2, 400, 50, 2, 7, t0 + 6 * 33);
    var r = mp_soul_pos(e, t0 + 6 * 33 + 10);
    mp_ut_ok(r[0] == 400 || r[0] <= 50, "no sliding across a jump");
    // stale: nothing to draw
    mp_ut_eq(mp_soul_pos(e, t0 + 6 * 33 + 700), undefined, "a soul not heard from for 0.6 s is not drawn");
    // irregular arrival grows the render delay (smooth), within bounds
    var j = { s: [], ch: 2, jit: 0, last_t: 0 };
    ds_map_replace(global.mp_soulbuf, 3, j);
    var tt = 200000;
    for (var i = 0; i < 12; i++) { tt += ((i mod 2) == 0) ? 10 : 90; mp_soul_add(3, i * 5, 0, 2, i + 1, tt); }
    j = ds_map_find_value(global.mp_soulbuf, 3);
    mp_ut_ok(j.jit > 10, "jitter measured (" + string(j.jit) + " ms)");
    ds_map_clear(global.mp_soulbuf);
}

// ---------------------------------------------------------------- equipment and menus (issues 3, 4, 5)

function mp_ut09_equip()
{
    var keep_armor = mp_copy1(global.armor);
    // (declared but not yet set outside the menus in some rooms)
    var keep_sub = 0, keep_coord = 0;
    try { keep_sub = global.submenu; } catch (e) { keep_sub = 0; }
    try { keep_coord = global.submenucoord[13]; } catch (e) { keep_coord = 0; }
    global.submenu = 13;
    global.submenucoord[13] = 0;
    global.armor[0] = 0;                        // the "take it off" entry
    wmsg = "Hey, hands off!";
    mp_ut_ok(!mp_equip_own_off(2), "no session: the game's rule (Susie refuses)");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_ok(mp_equip_own_off(2), "Susie's player may take off Susie's armour");
    mp_ut_eq(wmsg, " ", "without Susie's complaint");
    mp_ut_ok(!mp_equip_own_off(3), "not another character's");
    global.armor[0] = 2;
    mp_ut_ok(!mp_equip_own_off(2), "only the take-off entry (wearing rules stay the game's)");
    global.armor[0] = 0;
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_ok(!mp_equip_own_off(2), "the Kris player cannot strip Susie");
    global.armor = keep_armor; global.submenu = keep_sub; global.submenucoord[13] = keep_coord;
}

function mp_ut09_menu()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.interact = 5; global.menuno = 2; global.submenu = 10;
    mp_menu_interrupt_step();
    mp_ut_eq(global.interact, 5, "no dialogue waiting: the menu stays");
    // a guest's dialogue is announced for this room (mirror pending, due)
    array_push(global.mp_dlg_pending, { key: "k", rm: room, due: 0, expire: global.mp_frames + 999, from: 2, pages: ["* Hi./%"], inter: 1, typer: 6, fc: 0, fe: 0 });
    mp_ut_ok(mp_party_text_waiting(), "a dialogue is waiting for us");
    mp_ut_ok(mp_game_ui_up(), "the menu counts as the game's interface");
    mp_menu_interrupt_step();
    mp_ut_eq(global.interact, 0, "the menu is closed");
    mp_ut_eq(global.menuno, -1, "back to no menu (like the game's own X)");
    mp_ut_ok(string_pos("Menu closed", global.mp_toast) == 1, "the player is told why");
    // and it cannot be opened again while the dialogue waits
    global.input_pressed[6] = 1;
    mp_menu_gate();
    mp_ut_eq(global.input_pressed[6], 0, "C does not open the menu while a party dialogue waits");
    global.mp_dlg_pending = [];
    global.input_pressed[6] = 1;
    mp_menu_gate();
    mp_ut_eq(global.input_pressed[6], 1, "C works again afterwards");
    global.input_pressed[6] = 0;
    // the party's scene in our room that our game has not started
    global.interact = 5;
    global.mp_ev = { id: 7, phase: 1, owner: 2, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    mp_menu_interrupt_step();
    mp_ut_eq(global.interact, 0, "a party scene closes the menu too");
    global.mp_ev = { id: 0, phase: 0, owner: 0, rm: -1, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    mp_ut_ok(!mp_game_ui_up(), "nothing of the game's interface up now");
}
