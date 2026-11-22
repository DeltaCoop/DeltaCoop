/// DeltaCoop — scripted test driver (development only; inert unless DELTACOOP_TEST is set).
/// GameMaker reads the real keyboard state, so automated runs cannot "press keys".
/// Instead a tiny script drives the mod's own entry points and the game's input
/// arrays, and the game dumps its state to deltacoop_<port>.log for the test runner.
///
///   DELTACOOP_TEST="warp:room_krisroom;host;until:members:2;pick:1;start;..."
/// commands (';'-separated, run in order):
///   wait:N              N frames
///   until:linked | until:phase:N | until:members:N | until:active | until:world | until:room:NAME | until:char:PID:C
///   host | join:ID | pick:C | ready | start | leave
///   warp:ROOMNAME       room_goto (dark:0/1 sets the world first)
///   dark:0|1
///   walk:DIR:N          hold a direction (d/r/u/l) for N frames via the game's input arrays
///   set:NAME:VALUE      global scalar          flag:I:V   global.flag[I] = V
///   item:I:V            global.item[I] = V     party:A:B:C  global.char = [A,B,C]
///   event:NAME:TEXT     mp_event_send          claim:KEY
///   save:SLOT           scr_saveprocess(SLOT) (dev save area only!)
///   dump:TAG            write a state line     quit
///   press:KEY           one press of z/x/c/d/r/u/l through the game's input arrays
///   talk:TEXT           open a text box as if this player checked an object (pages split by |)
///   ask:STORY           a two-option question (STORY 1 = story choice, 0 = from an object)
///   battle:ENC          start encounter ENC here (obj_encounterbasic)
///   setopt:N            host: lobby options (bit0 Kris manages unplayed chars, bit1 votes, bit2 boss ready)
///   swap:SLOT:INV       equip weapon INV from the shared inventory on party slot SLOT (like the EQUIP menu)
///   mash:KEY:N          press KEY every 3rd frame for N frames
///   pos:X:Y             put the player at X,Y      touchdoor | neardoor | awaydoor  (first exit in the room)
///   arr:NAME:I:V        global.NAME[I] = V         blackout:1|0  simulated network outage (test sidecars)
///   until:flag:I:V | until:hasmirror | until:proposal
///   until:dlg|nodlg|choice|nochoice|exitphase:N|battle|nobattle|myfight:N|charturn:N|mnfight:N|attack|rdactive|turn:N

function mp_test_init()
{
    global.mp_test = [];
    global.mp_test_pc = 0;
    global.mp_test_wait = 0;
    global.mp_test_walk = [-1, 0];
    global.mp_test_dump_timer = 0;
    global.mp_test_press = -1;
    global.mp_test_ask = false;
    global.mp_test_mash = [-1, 0];
    global.mp_test_hold = [-1, 0];
    global.mp_test_advance = 0;
    global.mp_test_autoz = 0;
    global.mp_test_watch = [];
    global.mp_test_gwatch = [];
    global.mp_test_track = 0;          // track:N - our player's position every frame for N frames, logged as TRACK
    global.mp_test_trk = "";        // gwatch:NAME - [name, last value]: every change of global.NAME is logged
    var t = environment_get_variable("DELTACOOP_TEST");
    if (!is_string(t) || string_length(t) == 0) exit;
    global.mp_dbg = true;
    global.mp_test = string_split(t, ";");
    mp_event_on("test", function(from, data) { mp_log("EVENT test from P" + string(from) + ": " + string(data)); });
}

function mp_test_dir(s)
{
    switch (s) { case "d": return 0; case "r": return 1; case "u": return 2; case "l": return 3; case "z": return 4; case "x": return 5; case "c": return 6; }
    return 0;
}

function mp_test_drawoff()
{
    var c = 1;
    with (obj_mainchara) if (variable_instance_exists(id, "mp_skin_char")) c = mp_skin_char;
    var off = global.mp_skin_off[c][(global.darkzone == 1) ? 1 : 0];
    return string(off[0] * obj_mainchara.image_xscale) + "," + string(off[1] * obj_mainchara.image_yscale);
}

function mp_test_texts(raw)
{
    var pages = string_split(raw, "|");
    for (var i = 0; i < array_length(pages); i++) global.msg[i] = pages[i];
    global.msg[array_length(pages)] = "%%";
}

/// Called right after the game sampled the keyboard (obj_time Begin Step hook).
function mp_after_input()
{
    if (global.mp_test_walk[1] > 0)
    {
        global.mp_test_walk[1] -= 1;
        var d = global.mp_test_walk[0];
        if (global.input_held[d] == 0) global.input_pressed[d] = 1;
        global.input_held[d] = 1;
    }
    if (global.mp_test_hold[1] > 0)
    {
        // hold:KEY:N - the key held down for N frames (pressed on the first)
        var hk = global.mp_test_hold[0];
        if (global.input_held[hk] == 0) global.input_pressed[hk] = 1;
        global.input_held[hk] = 1;
        global.mp_test_hold[1] -= 1;
    }
    if (global.mp_test_mash[1] > 0)
    {
        global.mp_test_mash[1] -= 1;
        if ((global.mp_test_mash[1] mod 3) == 0) { global.input_pressed[global.mp_test_mash[0]] = 1; global.input_held[global.mp_test_mash[0]] = 1; }
    }
    if (global.mp_test_autoz > 0)
    {
        // autoz:N - for N frames, press Z whenever a page is fully shown (across several texts; not blocking)
        global.mp_test_autoz -= 1;
        var awt = false;
        with (obj_writer) if (halt != 0 && halt != 5 && siner > 2) awt = true;
        if (awt && (global.mp_test_autoz mod 8) == 0) { global.input_pressed[4] = 1; global.input_held[4] = 1; }
    }
    if (global.mp_test_advance > 0)
    {
        // advance:N - press Z whenever a page is fully shown, until the text has closed
        global.mp_test_advance -= 1;
        var wt = false;
        with (obj_writer) if (halt != 0 && halt != 5 && siner > 2) wt = true;
        if (wt && (global.mp_test_advance mod 8) == 0) { global.input_pressed[4] = 1; global.input_held[4] = 1; }
        if (!instance_exists(obj_writer) && !instance_exists(obj_dialoguer)) global.mp_test_advance = 0;
    }
    if (global.mp_test_press >= 0)
    {
        global.input_pressed[global.mp_test_press] = 1;
        global.input_held[global.mp_test_press] = 1;
        global.mp_test_press = -1;
    }
    mp_input_gate();
}

function mp_test_dump(tag)
{
    var s = "DUMP " + tag + " room=" + room_get_name(room) + " pid=" + string(global.mp_local_id)
          + " active=" + string(mp_active()) + " host=" + string(mp_is_host()) + " world=" + string(global.mp_world_ready)
          + " char=" + string(mp_my_char()) + " dark=" + string(global.darkzone) + " equip=" + string(mp_can_equip());
    if (variable_global_exists("plot")) s += " plot=" + string(global.plot) + " gold=" + string(global.gold);
    if (variable_global_exists("flag")) s += " flag500=" + string(global.flag[500]);
    if (variable_global_exists("item")) s += " item0=" + string(global.item[0]);
    var gr = mp_game_rect();
    s += " gui=" + string(display_get_gui_width()) + "x" + string(display_get_gui_height()) + " win=" + string(window_get_width()) + "x" + string(window_get_height())
       + " pic=" + string(round(gr[0])) + "," + string(round(gr[1])) + "," + string(round(gr[2])) + "x" + string(round(gr[3]));
    with (obj_mp_remote) if (variable_instance_exists(id, "mp_lbl_f") && global.mp_frames - mp_lbl_f < 3) s += " lbl" + string(pid) + "=" + string(round(mp_lbl_x)) + "," + string(round(mp_lbl_y));
    if (variable_global_exists("char")) s += " party=" + string(global.char[0]) + "," + string(global.char[1]) + "," + string(global.char[2]);
    // 0.11.1: the glow puzzle (rounds won / active / lit tiles stepped) and the getsusie scene's state
    var gpo = asset_get_index("obj_glowtilepuzz");
    if (gpo >= 0 && instance_exists(gpo)) with (gpo) { var gst = 0; for (var q = 0; q < tiletotal; q++) if (tileid[q].stepped == 1) gst++; s += " glow=" + string(wonamt) + "/" + string(active) + "/" + string(gst); }
    var gso = asset_get_index("obj_getsusieevent");
    if (gso >= 0 && instance_exists(gso)) with (gso) s += " gsu=" + string(con);
    // 0.12: overworld enemies (key@x,y), the battle turn's release, the Bloxer's part puzzle
    var enl = mp_en_list();
    s += " en=" + string(array_length(enl)) + ":";
    for (var q = 0; q < array_length(enl); q++) s += enl[q].mp_ekey + "@" + string(round(enl[q].x)) + "," + string(round(enl[q].y)) + "|";
    s += " enf=" + string(mp_en_following() ? 1 : 0) + " ent=";
    var etk = ds_map_find_first(global.mp_en_tgt);
    while (!is_undefined(etk)) { var etv = ds_map_find_value(global.mp_en_tgt, etk); s += etk + "@" + string(round(etv.x)) + "," + string(round(etv.y)) + "|"; etk = ds_map_find_next(global.mp_en_tgt, etk); }
    if (variable_global_exists("mp_bt")) s += " btturn=" + string(global.mp_bt.turn) + " atkrel=" + string(global.mp_bt.atk_rel) + " actf=" + string(global.mp_bt.actf);
    var blo = asset_get_index("obj_bloxer_enemy");
    if (blo >= 0 && instance_exists(blo)) with (blo) s += " blox" + string(myself) + "=" + (variable_instance_exists(id, "swaptime") ? string(swaptime) : "-") + "/" + (variable_instance_exists(id, "selecttotal") ? string(selecttotal) : "-")
        + "/" + (variable_instance_exists(id, "selectpart") && is_array(selectpart) ? string_replace_all(string(selectpart), " ", "") : "-") + "/" + (variable_instance_exists(id, "part") && is_array(part) ? string(part[1]) + string(part[2]) + string(part[3]) : "-")
        + "/" + (variable_instance_exists(id, "floatsin") ? string(floatsin) : "-");
    if (instance_exists(obj_mainchara))
        s += " me=(" + string(round(obj_mainchara.x)) + "," + string(round(obj_mainchara.y)) + ") spr=" + sprite_get_name(obj_mainchara.sprite_index)
           + " scale=" + string(obj_mainchara.image_xscale)
           + " bbox=" + string(obj_mainchara.bbox_right - obj_mainchara.bbox_left) + "x" + string(obj_mainchara.bbox_bottom - obj_mainchara.bbox_top)
           + " mask=" + ((obj_mainchara.mask_index >= 0) ? sprite_get_name(obj_mainchara.mask_index) : "self")
           + " drawoff=" + mp_test_drawoff();
    s += " lobby=";
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        s += "P" + string(m[i].pid) + ":" + string(m[i].char) + (m[i].ready ? "r" : "") + (m[i].online ? "" : "x") + " ";
    s += "started=" + string(global.mp_lobby.started) + " status='" + global.mp_lobby.status + "'";
    with (obj_mp_remote)
        s += " remote[P" + string(pid) + "]=(" + string(round(net_x)) + "," + string(round(net_y)) + ") spr=" + ((net_sprite >= 0 && sprite_exists(net_sprite)) ? sprite_get_name(net_sprite) : "none")
           + " scale=" + string(net_xscale) + " depth=" + string(round(depth));
    // audio (milestone 42): our song and whether the test's loop still plays
    s += " mus=" + mp_mus_current() + " musi=" + string((variable_global_exists("currentsong") && is_array(global.currentsong)) ? global.currentsong[1] : -1) + " loop=" + string((variable_global_exists("mp_test_loop") && audio_is_playing(global.mp_test_loop)) ? 1 : 0);
    // scenes and the ready check (milestone 35), battles started from the world (milestone 36)
    var ceo = asset_get_index("obj_chaseenemy");
    var bbo = asset_get_index("obj_battleback");
    s += " chase=" + string((ceo >= 0) ? instance_number(ceo) : -1) + " bb=" + string((bbo >= 0 && instance_exists(bbo)) ? 1 : 0)
       + " ev=" + string(global.mp_ev.phase) + string(global.mp_ev_local ? 1 : 0) + string(global.mp_ev_watch ? 1 : 0)
       + " rd=" + string(global.mp_rd.active) + string(global.mp_rd_mine ? 1 : 0)
       + " it=" + (variable_global_exists("interact") ? string(global.interact) : "-");
    // real rooms (milestone 39): chapter 1's eye-lever puzzle (room_dark_eyepuzzle) - the three eyes, the glass
    // block - and the heroes of a battle
    var dep = asset_get_index("obj_darkeyepuzzle");
    if (dep >= 0 && instance_exists(dep)) with (dep) s += " eyes=" + string(eye[0]) + string(eye[1]) + string(eye[2]) + " econ=" + string(con) + " eblock=" + string(variable_instance_exists(id, "block") && instance_exists(block) ? 1 : 0);
    if (instance_exists(obj_battlecontroller)) { var hp_ = asset_get_index("obj_heroparent"); s += " heroes=" + string((hp_ >= 0) ? instance_number(hp_) : -1); }
    // battle text (milestone 44): every writer - its text key, page, fully typed (1) or typing (0), waiting
    if (instance_exists(obj_battlecontroller))
    {
        s += " bw=";
        with (obj_writer) s += (variable_instance_exists(id, "mp_key") ? string_copy(mp_key, 1, 6) : "?") + ":" + string(msgno) + ":" + string((pos >= length) ? 1 : 0) + ":" + string(halt) + ",";
        s += " mnf=" + string(global.mnfight) + " myf=" + string(global.myfight);
    }
    var hid = 0; var vis = 0;
    with (obj_caterpillarchara) { if (visible && image_alpha > 0) vis++; else hid++; }
    s += " followers=" + string(vis) + "v/" + string(hid) + "h";
    s += " ex=" + string(global.mp_ex.phase) + ":" + string(global.mp_ex_near) + string(global.mp_ex_ready);
    s += " st=" + string(global.mp_st_flags);
    var others = "";
    var mm = global.mp_lobby.members;
    for (var i = 0; i < array_length(mm); i++) if (mm[i].pid != global.mp_local_id) others += string(mm[i].pid) + ":" + string(mp_pst_get(mm[i].pid).flags) + "/" + mp_status_text(mm[i].pid) + ",";
    s += " others=[" + others + "]";
    var wr = 0; var pg = -1;
    with (obj_writer) { wr++; pg = msgno; }
    s += " writers=" + string(wr) + " page=" + string(pg) + " mirror=" + string(mp_dlg_mirror_active()) + " choice=" + string(variable_global_exists("choice") ? global.choice : -9);
    with (obj_writer) s += " wtext='" + string_copy(string_replace_all(string(mystring), " ", "_"), 1, 40) + "' wpos=" + string(pos) + " wlen=" + string(length) + " halt=" + string(halt) + " typer=" + string(global.typer);
    if (variable_global_exists("fc")) s += " fc=" + string(global.fc);
    with (obj_dialoguer) s += " dlgside=" + string(side) + " dlgwriter=" + string(writer);
    s += " choicers=" + string(instance_number(obj_choicer_neo) + instance_number(obj_choicer_old)) + " vote=" + string(global.mp_vote_mine) + ":" + string(global.mp_vote.result);
    s += " mychoice=" + string(mp_dlg_cur_choice());
    // (in some chapters these globals are declared but not yet set, so exists() alone is not enough)
    try { if (variable_global_exists("menuno") && variable_global_exists("submenu") && variable_global_exists("charselect")) s += " menuno=" + string(global.menuno) + " submenu=" + string(global.submenu) + " charselect=" + string(global.charselect); }
    catch (e) { }
    s += " interact=" + string(global.interact) + " eqslots=" + string(array_length(mp_equip_slots()));
    if (variable_global_exists("hp")) s += " hp=" + string(global.hp[1]) + "," + string(global.hp[2]) + "," + string(global.hp[3]) + ((array_length(global.hp) > 4) ? ("," + string(global.hp[4])) : "");
    if (variable_global_exists("weapon")) s += " weapon0=" + string(global.weapon[0]) + " cw=" + string(global.charweapon[1]) + "," + string(global.charweapon[2]) + "," + string(global.charweapon[3]);
    if (variable_global_exists("item")) s += " items=" + string(global.item[0]) + "," + string(global.item[1]) + "," + string(global.item[2]) + "," + string(global.item[3]);
    if (variable_global_exists("chararmor1"))
        s += " ca1=" + string(global.chararmor1[1]) + "," + string(global.chararmor1[2]) + "," + string(global.chararmor1[3])
           + " armors=" + string(global.armor[0]) + "," + string(global.armor[1]) + "," + string(global.armor[2]);
    var b = global.mp_bt;
    s += " bt=" + string(b.active) + "/" + string(b.id) + " turn=" + string(b.turn);
    if (instance_exists(obj_battlecontroller))
        s += " myfight=" + string(global.myfight) + " mnfight=" + string(global.mnfight) + " charturn=" + string(global.charturn)
           + " act=" + string(global.charaction[0]) + "," + string(global.charaction[1]) + "," + string(global.charaction[2])
           + " mhp=" + string(global.monsterhp[0]) + "," + string(global.monsterhp[1]) + "," + string(global.monsterhp[2])
           + " tp=" + string(global.tension) + " inj=" + string(b.injected) + " souls=" + string(ds_map_size(global.mp_bt_souls))
           + " yshot=" + string(global.mp_yshot_sent) + "/" + string(global.mp_yshot_got)
           + " aimo=" + string(global.mp_aim_other)
           + " parts=" + string(ds_map_size(b.parts)) + " bfix=" + string(global.mp_bul_fix);
    var bpo = asset_get_index("obj_bulletparent");
    if (bpo >= 0 && instance_exists(bpo))
    {
        // bullets, and pairs of the same kind on top of each other (two copies of one bullet)
        var bstk = 0;
        with (bpo) { var bme = id; with (bpo) if (real(id) > real(bme) && object_index == bme.object_index && point_distance(x, y, bme.x, bme.y) < 3) bstk++; }
        s += " bn=" + string(instance_number(bpo)) + " bstack=" + string(bstk);
        var bkinds = "";
        with (bpo) if (string_pos(object_get_name(object_index), bkinds) == 0) bkinds += object_get_name(object_index) + ",";
        s += " bkinds=" + bkinds;
    }
    var dg = mp_diag_fresh();
    s += " f3=" + string(global.mp_f3.overlay) + string(global.mp_f3.hit) + string(global.mp_f3.noclip) + string(global.mp_f3.tags) + string(global.mp_f3.help)
       + " diag=" + (is_undefined(dg) ? "none" : dg.backend + "/" + mp_diag_rtt_text() + "/" + string(array_length(dg.peers))) + " omega=" + string(global.mp_omega_seen);
    if (variable_global_exists("mp_bul_gone")) s += " bgone=" + string(global.mp_bul_gone) + " bstale=" + string(global.mp_bul_stale) + " bfar=" + string(global.mp_bul_far);
    if (instance_exists(obj_attackpress)) with (obj_attackpress) s += " bars=" + string(points[0]) + "," + string(points[1]) + "," + string(points[2]) + " atk=" + string(attacked[0]) + string(attacked[1]) + string(attacked[2]);
    s += " rd=" + string(global.mp_rd.active) + ":" + global.mp_rd.key;
    var rdm = "";
    for (var i = 0; i < array_length(global.mp_rd.members); i++) rdm += ((i > 0) ? "," : "") + string(global.mp_rd.members[i].pid);
    s += " rdm=" + ((rdm == "") ? "-" : rdm) + " rdme=" + string(global.mp_rd_mine);
    if (mp_shop_open())
    {
        s += " shop=1 shopper=" + string(mp_shopper());
        var so = mp_shop_obj("obj_shop1");
        if (so >= 0 && instance_exists(so)) s += " smenu=" + string(so.menu) + ":" + string(so.menuc[0]) + ":" + string(so.menuc[1]);
    }
    s += " spec=" + string(mp_spectating()) + " ev=" + string(global.mp_ev.id) + ":" + string(global.mp_ev.phase) + ":" + string(global.mp_ev_local) + ":" + string(global.mp_ev_watch);
    if (instance_exists(obj_mainchara)) s += " vis=" + string(obj_mainchara.visible && obj_mainchara.image_alpha > 0) + " gvis=" + string(obj_mainchara.visible) + " skin=" + string(variable_instance_exists(obj_mainchara, "mp_skin_char") ? obj_mainchara.mp_skin_char : -1);
    with (obj_mp_remote) s += " rvis[P" + string(pid) + "]=" + string(net_visible);
    for (var wi = 0; wi < array_length(global.mp_test_watch); wi++)
    {
        var wo = asset_get_index(global.mp_test_watch[wi]);
        if (wo < 0) continue;
        with (wo) s += " " + object_get_name(object_index) + "=" + (variable_instance_exists(id, "con") ? string(con) : "?") + "@" + string(round(x)) + "," + string(round(y));
    }
    var nsu = 0;
    with (obj_caterpillarchara) if (visible && image_alpha > 0) nsu++;
    s += " vfollow=" + string(nsu);
    // followers / stand-ins: who stands where, shown or hidden (playtest 2026-11-20: Ralsei followed the
    // local Susie; two Susies)
    s += " team=" + string(global.mp_team_applied);
    with (obj_caterpillarchara) s += " fol[" + string(variable_instance_exists(id, "mp_char") ? mp_char : mp_char_from_sprite(dsprite)) + "]=(" + string(round(x)) + "," + string(round(y)) + ")" + ((visible && image_alpha > 0) ? "v" : "h");
    var sn = mp_standins_names();
    for (var si = 0; si < array_length(sn); si++)
    {
        var so = asset_get_index(sn[si]);
        if (so >= 0) with (so) { var sc = mp_char_from_sprite(sprite_index); if (sc >= 2) s += " sin[" + string(sc) + "]=" + ((visible && image_alpha > 0) ? "v" : "h"); }
    }
    var ld = mp_lead_inst();
    s += " lead=" + ((ld != noone) ? ("P" + string(ld.pid)) : "self");
    // the game's interface is up: name labels and the player list are not drawn over it
    s += " ui=" + string(mp_game_ui_up());
    // save menus: ours open? the other player's popup shown here (pid:cursor)
    var smo = mp_save_menu_obj();
    s += " savemenu=" + string((smo >= 0 && instance_exists(smo)) ? 1 : 0);
    var spp = mp_save_popup();
    s += " savepop=" + (is_undefined(spp) ? "-" : (string(spp.pid) + ":" + string(spp.s.coord)));
    mp_log(s);
}

function mp_test_step()
{
    var n = array_length(global.mp_test);
    if (n == 0) exit;
    if (global.mp_test_ask && (instance_exists(obj_choicer_neo) || instance_exists(obj_choicer_old)))
    {
        // what the dialogue continues with after the choice (scr_text has no test case)
        global.mp_test_ask = false;
        global.msg[0] = "* Noted./%";
        global.msg[1] = "%%";
    }
    global.mp_test_dump_timer += 1;
    if (global.mp_test_dump_timer >= 60) { global.mp_test_dump_timer = 0; mp_test_dump("tick"); }
    if (global.mp_test_track > 0 && instance_exists(obj_mainchara))
    {
        global.mp_test_trk += string(round(obj_mainchara.x * 10) / 10) + ",";
        global.mp_test_track -= 1;
        if (global.mp_test_track == 0) mp_log("TRACK " + global.mp_test_trk);
    }
    for (var gi = 0; gi < array_length(global.mp_test_gwatch); gi++)
    {
        var gw = global.mp_test_gwatch[gi];
        var gv = variable_global_exists(gw[0]) ? variable_global_get(gw[0]) : undefined;
        if (mp_neq(gv, gw[1])) { mp_log("GWATCH " + gw[0] + " " + string(gw[1]) + " -> " + string(gv) + " room=" + room_get_name(room)); global.mp_test_gwatch[gi][1] = gv; }
    }
    if (global.mp_test_wait > 0) { global.mp_test_wait -= 1; exit; }
    var guard = 0;
    while (global.mp_test_pc < n && guard < 20)
    {
        guard++;
        var c = string_split(global.mp_test[global.mp_test_pc], ":");
        var op = c[0];
        var l = global.mp_lobby;
        if (op == "until")
        {
            var ok = false;
            switch (c[1])
            {
                case "linked":  ok = global.mp_linked; break;
                case "phase":   ok = (l.phase == real(c[2])); break;
                case "members": ok = (array_length(l.members) >= real(c[2])); break;
                case "active":  ok = mp_active(); break;
                case "world":   ok = mp_active() && global.mp_world_ready; break;
                case "room":    ok = (room_get_name(room) == c[2]); break;
                case "char":    ok = (mp_char_of(real(c[2])) == real(c[3])); break;
                case "dlg":      ok = instance_exists(obj_writer); break;
                case "nodlg":    ok = !instance_exists(obj_writer) && !instance_exists(obj_dialoguer); break;
                case "choice":   ok = instance_exists(obj_choicer_neo) || instance_exists(obj_choicer_old); break;
                case "nochoice": ok = !instance_exists(obj_choicer_neo) && !instance_exists(obj_choicer_old); break;
                case "exitphase": ok = (global.mp_ex.phase == real(c[2])); break;
                case "battle":   ok = instance_exists(obj_battlecontroller); break;
                case "nobattle": ok = !instance_exists(obj_battlecontroller) && !instance_exists(obj_encounterbasic); break;
                case "myfight":  ok = instance_exists(obj_battlecontroller) && global.myfight == real(c[2]); break;
                case "charturn": ok = instance_exists(obj_battlecontroller) && global.myfight == 0 && global.charturn == real(c[2]); break;
                case "mnfight":  ok = instance_exists(obj_battlecontroller) && global.mnfight == real(c[2]); break;
                case "attack":   ok = instance_exists(obj_attackpress); break;
                case "rdactive": ok = global.mp_rd.active == 1; break;
                case "turn":     ok = global.mp_bt.turn >= real(c[2]); break;
                case "flag":     ok = variable_global_exists("flag") && global.flag[real(c[2])] == real(c[3]); break;
                case "hasmirror": ok = mp_dlg_mirror_active(); break;
                case "proposal": ok = global.mp_ex.phase > 0; break;
                case "obj":      ok = asset_get_index(c[2]) >= 0 && instance_exists(asset_get_index(c[2])); break;
                case "var":
                    // until:var:OBJ:VAR:VALUE - the first OBJ's VAR reads VALUE (a scene's own state)
                    var uvo = asset_get_index(c[2]);
                    ok = uvo >= 0 && instance_exists(uvo) && variable_instance_exists(instance_find(uvo, 0), c[3]) && string(variable_instance_get(instance_find(uvo, 0), c[3])) == c[4];
                    break;
                case "noobj":    ok = asset_get_index(c[2]) < 0 || !instance_exists(asset_get_index(c[2])); break;
                case "spectating": ok = mp_spectating(); break;
                case "inactive": ok = !mp_active(); break;
                case "waiting":  ok = false; with (obj_writer) if (halt != 0) ok = true; break;
                case "present":  ok = mp_active() && instance_exists(obj_mainchara) && !mp_spectating(); break;
                case "event":    ok = mp_ev_busy(); break;
                case "noevent":  ok = !mp_ev_busy() && global.mp_ev.phase == 0; break;
                case "plot":     ok = variable_global_exists("plot") && global.plot >= real(c[2]); break;
                case "mainchara": ok = instance_exists(obj_mainchara); break;
                case "notroom":  ok = (room_get_name(room) != c[2]); break;
                case "allready":
                    ok = array_length(l.members) > 1;
                    for (var i = 0; i < array_length(l.members); i++)
                        if (l.members[i].pid != 1 && !l.members[i].ready) ok = false;
                    break;
            }
            if (!ok) exit;
            global.mp_test_pc += 1;
            continue;
        }
        global.mp_test_pc += 1;
        mp_log("TEST " + global.mp_test[global.mp_test_pc - 1]);
        switch (op)
        {
            case "wait":  global.mp_test_wait = real(c[1]); exit;
            case "host":  mp_lobby_create(); break;
            case "join":  mp_lobby_join(c[1] + ((array_length(c) > 2) ? (":" + c[2]) : "")); break;
            case "pick":  mp_lobby_pick(real(c[1])); break;
            case "ready": mp_lobby_ready(1); break;
            case "start": mp_lobby_start(); break;
            case "leave": mp_lobby_leave(); break;
            case "dark":  global.darkzone = real(c[1]); break;
            case "doorwarp":
                // doorwarp:ROOM:ENTRANCE - enter a room the way a door does (interact 3, the entrance's marker):
                // room-entry scenes take control in their Create (milestone 39)
                var drid = asset_get_index(c[1]);
                if (drid >= 0) { global.interact = 3; global.entrance = real(c[2]); room_goto(drid); }
                global.mp_test_wait = 20;
                exit;
            case "warp":
                var rid = asset_get_index(c[1]);
                if (rid >= 0) { global.interact = 0; global.entrance = 0; room_goto(rid); }
                global.mp_test_wait = 20;
                exit;
            case "walk":
                global.mp_test_walk = [mp_test_dir(c[1]), real(c[2])];
                global.mp_test_wait = real(c[2]) + 2;
                exit;
            case "set":   variable_global_set(c[1], real(c[2])); break;
            case "flag":  global.flag[real(c[1])] = real(c[2]); break;
            case "item":  global.item[real(c[1])] = real(c[2]); break;
            case "pickup":                       // like the game's own pick-up: the first free slot
                for (var q = 0; q < array_length(global.item); q++) if (global.item[q] == 0) { global.item[q] = real(c[1]); break; }
                break;
            case "party": global.char[0] = real(c[1]); global.char[1] = real(c[2]); global.char[2] = real(c[3]); break;
            case "event": mp_event_send(c[1], c[2]); break;
            case "claim":
                mp_claim(c[1], function(won, winner) { mp_log("CLAIM result won=" + string(won) + " winner=P" + string(winner)); });
                break;
            case "save":  scr_saveprocess(real(c[1])); break;
            case "dump":  mp_test_dump(c[1]); break;
            case "shot":  screen_save("shot_" + c[1] + ".png"); mp_log("TEST shot saved: shot_" + c[1] + ".png"); break;
            case "winsize": window_set_size(real(c[1]), real(c[2])); break;     // a window of another aspect ratio (black bars)
            case "f2":    global.mp_menu_open = !global.mp_menu_open; break;
            case "watch": array_push(global.mp_test_watch, c[1]); break;
            case "track": global.mp_test_track = real(c[1]); global.mp_test_trk = ""; break;
            case "killbullet":
                // a bullet destroyed in THIS game only (as a hit on this game's own SOUL does): the oldest moving one
                var kbo = asset_get_index("obj_bulletparent");
                var kb = noone;
                if (kbo >= 0) with (kbo) if (string_pos("maker", object_get_name(object_index)) == 0 && string_pos("controller", object_get_name(object_index)) == 0 && (kb == noone || real(id) < real(kb))) kb = id;
                if (kb == noone) mp_log("TEST killbullet: no bullet here");
                if (kb != noone) { mp_log("TEST killbullet " + object_get_name(kb.object_index) + (variable_instance_exists(kb, "mp_bid") ? " #" + string(kb.mp_bid) : "")); with (kb) instance_destroy(); }
                break;
            case "skipintro":
                // the chapter's logo intro (obj_intro_chN) skips with Z; chapter 5's waits for its music's position,
                // which does not advance in the test copies
                var sio = asset_get_index("obj_intro_ch" + string(global.chapter));
                if (sio >= 0 && instance_exists(sio)) global.mp_test_press = 4;
                break;
            case "gwatch": array_push(global.mp_test_gwatch, [c[1], variable_global_exists(c[1]) ? variable_global_get(c[1]) : undefined]); break;
            case "f3":
                // f3 = the F3 key alone (the overlay); f3:Q / B / N / H / P / O = F3 + that key (the real key cannot be held by a script)
                if (array_length(c) > 1) mp_debug_combo(c[1]); else global.mp_f3.overlay = !global.mp_f3.overlay;
                break;
            case "btpopup":
                // btpopup:PAGE|PAGE - a battle popup as the game's own (obj_writer at the battle box): every page ends
                // with "%" (no stop) - it moves on by itself once fully shown (milestone 44)
                var bpp = string_split(c[1], "|");
                for (var bpi = 0; bpi < array_length(bpp); bpi++) global.msg[bpi] = bpp[bpi] + "%";
                global.msg[array_length(bpp)] = "%%";
                global.typer = 4; global.fc = 0;
                instance_create_depth(30, 270, 0, obj_writer);
                break;
            case "sndloop":
                // sndloop:SOUND - the game's own snd_loop (a looping sound effect, as scenes start them)
                var slo = asset_get_index(c[1]);
                if (slo >= 0) { global.mp_test_loop = snd_loop(slo); mp_log("TEST sndloop " + c[1]); }
                break;
            case "music":
                // music:FILE - start a song the way the game's music objects do (snd_init + mus_loop_ext)
                if (variable_global_exists("currentsong")) { snd_stop(global.currentsong[1]); snd_free(global.currentsong[0]); }
                global.currentsong[0] = snd_init(c[1]);
                global.currentsong[1] = mus_loop_ext(global.currentsong[0], 1, 1);
                mp_log("TEST music " + c[1] + ": stream " + string(global.currentsong[0]) + " sound " + string(global.currentsong[1])
                       + " array " + string(is_array(global.currentsong)) + " exists " + string(variable_global_exists("currentsong")) + " now " + mp_mus_current());
                break;
            case "getchar":
                // getchar:N - the game's own scr_getchar(N), as a scene adding a party member runs it
                scr_getchar(real(c[1]));
                break;
            case "call":
                var fnc = asset_get_index(c[1]);
                if (fnc >= 0) script_execute(fnc); else mp_log("TEST call: no function " + c[1]);
                break;
            case "faceobjn":
                // faceobjn:OBJ:X:u|d - the instance of OBJ nearest to x = X; stand where the player's own check
                // rectangle covers it: below it facing up (u) or above it facing down (d). Puzzles in real rooms.
                var fno = asset_get_index(c[1]);
                var fnt = noone; var fnd = 1000000;
                if (fno >= 0) with (fno) { var fdx = abs(((bbox_left + bbox_right) / 2) - real(c[2])); if (fdx < fnd) { fnd = fdx; fnt = id; } }
                if (fnt != noone && instance_exists(obj_mainchara))
                {
                    var fpm = obj_mainchara;
                    var fdd = global.darkzone + 1;
                    fpm.x = ((fnt.bbox_left + fnt.bbox_right) / 2) - (fpm.sprite_width / 2);
                    if (c[3] == "u") { fpm.y = fnt.bbox_bottom - (10 * fdd); global.facing = 2; }
                    else { fpm.y = fnt.bbox_top - fpm.sprite_height - (15 * fdd) + (6 * fdd); global.facing = 0; }
                    mp_log("TEST faceobjn " + c[1] + " at " + string(round(fnt.x)) + "," + string(round(fnt.y)) + " bbox " + string(fnt.bbox_left) + "," + string(fnt.bbox_top) + "-" + string(fnt.bbox_right) + "," + string(fnt.bbox_bottom)
                           + " player " + string(round(fpm.x)) + "," + string(round(fpm.y)));
                }
                else mp_log("TEST faceobjn " + c[1] + ": none here");
                break;
            case "faceobj":
                // stand just above the first instance of an object, facing down, so the
                // player's own "check" rectangle (obj_mainchara Step, facing 0) covers it
                var fo = asset_get_index(c[1]);
                var ft = (fo >= 0) ? instance_find(fo, (array_length(c) > 2) ? real(c[2]) : 0) : noone;
                if (ft != noone && instance_exists(obj_mainchara))
                {
                    var pm = obj_mainchara;
                    var dd = global.darkzone + 1;
                    pm.x = ((ft.bbox_left + ft.bbox_right) / 2) - (pm.sprite_width / 2);
                    pm.y = ft.bbox_top - pm.sprite_height - (15 * dd) + (6 * dd);
                    global.facing = 0;
                    mp_log("TEST faceobj " + c[1] + " bbox " + string(ft.bbox_left) + "," + string(ft.bbox_top) + "-" + string(ft.bbox_right) + "," + string(ft.bbox_bottom) + " player " + string(pm.x) + "," + string(pm.y));
                }
                break;
            case "fakeroom":
                // what a mover's game announces after a non-door room change (test only)
                var fr = asset_get_index(c[1]);
                var fb = mp_msg_begin(4);
                buffer_write(fb, buffer_u16, fr);
                buffer_write(fb, buffer_u8, real(c[2]));
                buffer_write(fb, buffer_u8, global.darkzone);
                buffer_write(fb, buffer_f32, real(c[3]));
                buffer_write(fb, buffer_f32, real(c[4]));
                buffer_write(fb, buffer_u8, 0);
                mp_msg_send(1, mp_is_host() ? 0 : 255);
                break;
            case "pref":  variable_struct_set(global.mp_prefs, c[1], real(c[2])); mp_prefs_changed(); break;
            case "press": global.mp_test_press = mp_test_dir(c[1]); break;
            case "advance": global.mp_test_advance = real(c[1]); global.mp_test_wait = real(c[1]); exit;
            case "autoz": global.mp_test_autoz = real(c[1]); break;
            case "hold":
                global.mp_test_hold = [mp_test_dir(c[1]), real(c[2])];
                break;
            case "mash":
                global.mp_test_mash = [mp_test_dir(c[1]), real(c[2])];
                global.mp_test_wait = real(c[2]) + 1;
                exit;
            case "pos": obj_mainchara.x = real(c[1]); obj_mainchara.y = real(c[2]); break;
            case "heartcolor":
                // heartcolor:N - the battle SOUL's colour (0 red, 1 yellow: shoots with Z), as the game's scr_heartcolor
                var hcf = asset_get_index("scr_heartcolor");
                if (hcf >= 0) script_execute(hcf, real(c[1]));
                break;
            case "glowround":
                // glowround:N - the glow puzzle runs its round N+1 now (N rounds won): its lit tiles, timer from 0
                var gro = asset_get_index("obj_glowtilepuzz");
                if (gro >= 0) with (gro) { wonamt = real(c[1]); active = 1; failtimer = 0; image_index = 0; sprite_index = 244; event_user(2); }
                break;
            case "glowon":
            case "glowfol":
                // glowon:K - our player on the K-th lit glow tile; glowfol:K:CH - the game's follower of character
                // CH (also a hidden one) on it (it stays while its leader stands still)
                var glo = asset_get_index("obj_glowtilepuzz");
                var glt = noone;
                if (glo >= 0 && instance_exists(glo)) with (glo) { var gk = 0; for (var q = 0; q < tiletotal; q++) if (tileid[q].active == 1) { if (gk == real(c[1])) glt = tileid[q]; gk++; } }
                var glb = noone;
                if (c[0] == "glowon") glb = instance_exists(obj_mainchara) ? obj_mainchara.id : noone;
                else with (obj_caterpillarchara) if (variable_instance_exists(id, "mp_char") && mp_char == real(c[2])) glb = id;
                if (glt != noone && glb != noone)
                {
                    glb.x = (glt.bbox_left + glt.bbox_right) / 2 - ((glb.bbox_left + glb.bbox_right) / 2 - glb.x);
                    glb.y = (glt.bbox_top + glt.bbox_bottom) / 2 - ((glb.bbox_top + glb.bbox_bottom) / 2 - glb.y);
                    mp_log("TEST " + c[0] + " " + object_get_name(glb.object_index) + " on tile " + string(glt));
                }
                else mp_log("TEST " + c[0] + ": no lit tile " + c[1] + " or no body");
                break;
            case "standon":
                // standon:OBJ[:VAR:VALUE] - put the player's collision box on the centre of the first OBJ
                // (whose VAR reads VALUE, e.g. a keyboard tile's letter) - floor puzzles
                var sno = asset_get_index(c[1]);
                var snt = noone;
                if (sno >= 0)
                    with (sno)
                        if (snt == noone && (array_length(c) < 4 || (variable_instance_exists(id, c[2]) && string(variable_instance_get(id, c[2])) == c[3]))) snt = id;
                if (snt != noone && instance_exists(obj_mainchara))
                {
                    var snm = obj_mainchara;
                    snm.x = (snt.bbox_left + snt.bbox_right) / 2 - ((snm.bbox_left + snm.bbox_right) / 2 - snm.x);
                    snm.y = (snt.bbox_top + snt.bbox_bottom) / 2 - ((snm.bbox_top + snm.bbox_bottom) / 2 - snm.y);
                }
                break;
            case "setvar":
                // setvar:OBJ:VAR:VALUE - an instance variable on every instance of OBJ (test setup)
                var svo = asset_get_index(c[1]);
                if (svo >= 0) with (svo) variable_instance_set(id, c[2], real(c[3]));
                break;
            case "recreatedoor":
                // every door replaced by an identical copy (same object, place, scale, variables):
                // the doors then have other ids than in the other games, like a door the game
                // creates at run time (playtest 2026-11-18, classroom exit)
                var olds = [];
                with (obj_doorparent) array_push(olds, id);
                for (var q = 0; q < array_length(olds); q++)
                {
                    var od = olds[q];
                    var names = variable_instance_get_names(od);
                    var vals = [];
                    for (var v = 0; v < array_length(names); v++) array_push(vals, variable_instance_get(od, names[v]));
                    var nd = instance_create_depth(od.x, od.y, od.depth, od.object_index);
                    nd.image_xscale = od.image_xscale; nd.image_yscale = od.image_yscale;
                    for (var v = 0; v < array_length(names); v++) variable_instance_set(nd, names[v], vals[v]);
                    mp_log("TEST recreatedoor " + object_get_name(od.object_index) + " " + string(od) + " -> " + string(nd));
                    with (od) instance_destroy();
                }
                break;
            case "spawnobj":
                var so = asset_get_index(c[1]);
                if (so >= 0)
                {
                    var sinst = instance_create_depth(real(c[2]), real(c[3]), object_get_depth(so), so);
                    // optional 4th part: the sprite it wears (a story actor standing in for a character)
                    if (array_length(c) > 4 && asset_get_index(c[4]) >= 0)
                    {
                        var sspr = asset_get_index(c[4]);
                        sinst.sprite_index = sspr; sinst.image_xscale = 2; sinst.image_yscale = 2;
                        // NPCs pick their sprite from these every step (scr_npcdir)
                        with (sinst) if (variable_instance_exists(id, "dtsprite")) { dtsprite = sspr; rtsprite = sspr; ltsprite = sspr; utsprite = sspr; }
                    }
                }
                break;
            case "hang":
                // a real freeze of this game (busy loop): its sidecar stays connected and keeps
                // relaying - the way a hung game looks to the others (playtest 2026-11-20, item 9)
                mp_log("TEST hang " + c[1] + " ms");
                var hend = get_timer() + (real(c[1]) * 1000);
                while (get_timer() < hend) { }
                break;
            case "logvar":
                var lo = asset_get_index(c[1]);
                var lv = "";
                if (lo >= 0) with (lo) lv += ((lv == "") ? "" : ",") + (variable_instance_exists(id, c[2]) ? string(variable_instance_get(id, c[2])) : "?");
                mp_log("TEST logvar " + c[1] + " " + c[2] + "=" + lv);
                break;
            case "touchdoor": case "neardoor": case "awaydoor":
                var dr = instance_find(obj_doorparent, 0);
                if (dr != noone && instance_exists(obj_mainchara))
                {
                    var p = obj_mainchara;
                    var dcx = (dr.bbox_left + dr.bbox_right) * 0.5, dcy = (dr.bbox_top + dr.bbox_bottom) * 0.5;
                    var pcx = (p.bbox_left + p.bbox_right) * 0.5, pcy = (p.bbox_top + p.bbox_bottom) * 0.5;
                    var tx = dcx, ty = dcy;
                    if (op != "touchdoor")
                    {
                        var dir = point_direction(dcx, dcy, room_width / 2, room_height / 2);
                        // walk out of the door's box towards the room centre until the
                        // player's box is just clear of it (near) or well away (away)
                        var hw = (p.bbox_right - p.bbox_left) / 2, hh = (p.bbox_bottom - p.bbox_top) / 2;
                        var gap = (op == "neardoor") ? 6 * ((global.darkzone == 1) ? 2 : 1) : 220;
                        var t = 0;
                        while (t < 2000)
                        {
                            tx = dcx + lengthdir_x(t, dir); ty = dcy + lengthdir_y(t, dir);
                            if (tx - hw > dr.bbox_right + gap || tx + hw < dr.bbox_left - gap || ty - hh > dr.bbox_bottom + gap || ty + hh < dr.bbox_top - gap) break;
                            t += 2;
                        }
                    }
                    p.x += tx - pcx; p.y += ty - pcy;
                    mp_log("TEST " + op + ": door " + string(dr) + " at " + string(dcx) + "," + string(dcy) + " player now " + string(p.x) + "," + string(p.y));
                }
                break;
            case "arr":
                var a = variable_global_get(c[1]);
                a[real(c[2])] = real(c[3]);
                variable_global_set(c[1], a);
                break;
            case "blackout":
                if (real(c[1]) == 1) { var fb = file_text_open_write("blackout.flag"); file_text_write_string(fb, "x"); file_text_close(fb); }
                else file_delete("blackout.flag");
                break;
            case "talk":
                mp_on_interact(obj_mainchara.id);
                mp_test_texts(c[1]);
                global.typer = 2; global.fc = 0;
                global.interact = 1;
                var dl = instance_create_depth(0, 0, object_get_depth(obj_dialoguer), obj_dialoguer);
                dl.free = 1;
                break;
            case "ask":
                if (real(c[1]) == 0) mp_on_interact(obj_mainchara.id);
                global.choicemsg[0] = "#Yes"; global.choicemsg[1] = "#No"; global.choicemsg[2] = " "; global.choicemsg[3] = " ";
                mp_test_texts("* A test question./|\\C2 ");
                global.msc = 0;
                global.typer = 2; global.fc = 0;
                global.interact = 1;
                global.mp_test_ask = true;
                var dq = instance_create_depth(0, 0, object_get_depth(obj_dialoguer), obj_dialoguer);
                dq.free = 1;
                break;
            case "battle":
                global.encounterno = real(c[1]);
                instance_create_depth(0, 0, object_get_depth(obj_encounterbasic), obj_encounterbasic);
                break;
            case "setopt":
                var lo = global.mp_lobby;
                mp_lobby_config(lo.chapter, lo.slot, lo.charmask, lo.partymask, real(c[1]), lo.label);
                break;
            case "swap":
                var ps = real(c[1]); var inv = real(c[2]);
                var who = global.char[ps];
                var tmp = global.charweapon[who];
                global.charweapon[who] = global.weapon[inv];
                global.weapon[inv] = tmp;
                break;
            case "quit":  game_end(); break;
        }
    }
}
