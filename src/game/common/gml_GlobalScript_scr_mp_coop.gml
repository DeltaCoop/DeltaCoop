/// DeltaCoop — cooperative presence: what every player is doing right now, AFK
/// detection, personal visual settings and the on-screen player indicators.
///
/// Status is EVENT-based: each game computes its own status flags every frame and
/// sends them (reliable, game message 10) only when they change. Positions come from
/// the regular 20 Hz player state the sidecar already relays (mp_remote_upsert).
/// Personal settings are LOCAL: they are kept by the sidecar in
/// %LOCALAPPDATA%\DeltaCoop\prefs.json (never in the game's save folder) and never
/// sent to other players.

// status bits (also used by the HUD and by the other cooperative systems)
function MP_ST_DIALOG()   { return 1; }
function MP_ST_BATTLE()   { return 2; }
function MP_ST_MENU()     { return 4; }
function MP_ST_INTERACT() { return 8; }
function MP_ST_EXIT()     { return 16; }
function MP_ST_EXITOK()   { return 32; }
function MP_ST_AFK()      { return 64; }
function MP_ST_READY()    { return 128; }
function MP_ST_VOTE()     { return 256; }

function mp_coop_init()
{
    global.mp_prefs = { soul_alpha: 0.45, names: 1, markers: 1, hud: 1, hud_alpha: 0.85, afk_seconds: 60 };
    global.mp_pst = ds_map_create();            // pid -> { x, y, rm, t, flags, obj, ox, oy, ch }
    global.mp_st_flags = 0;
    global.mp_st_obj = "";
    global.mp_st_ox = 0;
    global.mp_st_oy = 0;
    global.mp_st_sent = "";
    global.mp_st_resend = 0;
    global.mp_last_input = 0;
    global.mp_interact_frame = -1000;
    global.mp_interact_inst = noone;
    global.mp_prefs_dirty = 0;
    global.mp_raw_z = false;
    global.mp_raw_c = false;
}

// ---------------------------------------------------------------- personal settings

function mp_prefs_receive(json)
{
    var p = undefined;
    try { p = json_parse(json); } catch (e) { p = undefined; }
    if (!is_struct(p)) exit;
    var names = variable_struct_get_names(global.mp_prefs);
    for (var i = 0; i < array_length(names); i++)
    {
        var k = names[i];
        if (variable_struct_exists(p, k) && is_real(variable_struct_get(p, k)))
            variable_struct_set(global.mp_prefs, k, variable_struct_get(p, k));
    }
    mp_prefs_clamp();
    mp_log("personal settings loaded");
}

/// Keep everything visible enough to play: the floors only stop "invisible by accident";
/// a whole element can still be switched off with its own toggle.
function mp_prefs_clamp()
{
    var p = global.mp_prefs;
    p.soul_alpha  = clamp(p.soul_alpha, 0.15, 1);
    p.hud_alpha   = clamp(p.hud_alpha, 0.3, 1);
    p.names       = p.names ? 1 : 0;
    p.markers     = p.markers ? 1 : 0;
    p.hud         = p.hud ? 1 : 0;
    p.afk_seconds = clamp(round(p.afk_seconds), 15, 600);
}

function mp_prefs_changed()
{
    mp_prefs_clamp();
    global.mp_prefs_dirty = 45;                    // save shortly after the last change
}

function mp_prefs_tick()
{
    if (global.mp_prefs_dirty <= 0) exit;
    global.mp_prefs_dirty -= 1;
    if (global.mp_prefs_dirty == 0) mp_link_cmd_str(0x0E, json_stringify(global.mp_prefs));
}

// ---------------------------------------------------------------- local status

/// The player pressed Z on an object (hook in scr_interact).
function mp_on_interact_do(inst)
{
    if (!mp_active()) exit;
    global.mp_interact_frame = global.mp_frames;
    global.mp_interact_inst = inst;
    global.mp_st_obj = mp_pretty_object(inst);
    // short world interactions that are safe to repeat: the same object reacts in the
    // other games too (playtest 2026-11-18: a dust pile busted in one game only)
    if (!global.mp_replaying_now && mp_replay_allowed(inst)) mp_replay_send(inst);
    // puzzle objects: shared through the host (scr_mp_prop)
    mp_prop_on_interact(inst);
    global.mp_st_ox = inst.x;
    global.mp_st_oy = inst.y;
    if (inst.sprite_index >= 0 || inst.mask_index >= 0)
    {
        global.mp_st_ox = (inst.bbox_left + inst.bbox_right) * 0.5;
        global.mp_st_oy = inst.bbox_top;
    }
}

function mp_pretty_object(inst)
{
    var n = object_get_name(inst.object_index);
    if (string_pos("obj_", n) == 1) n = string_delete(n, 1, 4);
    n = string_replace_all(n, "_", " ");
    return n;
}

function mp_in_dialogue()
{
    if (global.mp_dlg_mirror != noone && instance_exists(global.mp_dlg_mirror)) return true;
    var d = false;
    with (obj_writer) if (variable_instance_exists(id, "dialoguer") && dialoguer == 1) d = true;
    if (instance_exists(obj_choicer_neo) || instance_exists(obj_choicer_old)) d = true;
    return d;
}

function mp_in_battle()
{
    if (instance_exists(obj_battlecontroller)) return true;
    if (variable_global_exists("fighting") && global.fighting == 1) return true;
    return false;
}

function mp_in_menu()
{
    return variable_global_exists("interact") && global.interact == 5;
}

/// Inputs that count as "the player is here" (any key the game reads).
function mp_note_activity()
{
    for (var i = 0; i < 10; i++)
        if (global.input_held[i] || global.input_pressed[i]) { global.mp_last_input = global.mp_frames; break; }
}

function mp_status_compute()
{
    var f = 0;
    var dlg = mp_in_dialogue();
    var bat = mp_in_battle();
    var men = mp_in_menu();
    if (dlg) f |= MP_ST_DIALOG();
    if (bat) f |= MP_ST_BATTLE();
    if (men) f |= MP_ST_MENU();
    if (global.mp_frames - global.mp_interact_frame < 45 || (dlg && global.mp_frames - global.mp_interact_frame < 3000 && global.mp_interact_frame >= 0))
        f |= MP_ST_INTERACT();
    else global.mp_interact_frame = -1000;
    if (global.mp_ex_near) f |= MP_ST_EXIT();
    if (global.mp_ex_ready) f |= MP_ST_EXITOK();
    if (global.mp_rd_mine) f |= MP_ST_READY();
    if (global.mp_vote_mine >= 0) f |= MP_ST_VOTE();
    if (mp_spectating()) f |= MP_ST_SPECTATE();
    if (mp_ev_busy()) f |= MP_ST_EVENT();
    // AFK: no input for a while while free to act. Reading, menus, battles and
    // waiting for others never count (the timer is held there).
    if (dlg || bat || men || global.mp_menu_open) global.mp_last_input = global.mp_frames;
    if (global.mp_frames - global.mp_last_input > global.mp_prefs.afk_seconds * 30) f |= MP_ST_AFK();
    return f;
}

function mp_status_step()
{
    global.mp_st_flags = mp_status_compute();
    if ((global.mp_st_flags & MP_ST_INTERACT()) == 0) global.mp_st_obj = "";
    var sig = string(global.mp_st_flags) + "|" + global.mp_st_obj;
    global.mp_st_resend -= 1;
    if (sig == global.mp_st_sent && global.mp_st_resend > 0) exit;
    global.mp_st_sent = sig;
    global.mp_st_resend = 300;                    // refresh every 10 s (late joiners, lost state)
    var b = mp_msg_begin(10);
    buffer_write(b, buffer_u16, global.mp_st_flags);
    buffer_write(b, buffer_string, global.mp_st_obj);
    buffer_write(b, buffer_f32, global.mp_st_ox);
    buffer_write(b, buffer_f32, global.mp_st_oy);
    buffer_write(b, buffer_u16, room);
    mp_msg_send(1, 0);
}

function mp_pst_get(pid)
{
    var s = ds_map_find_value(global.mp_pst, pid);
    if (is_undefined(s))
    {
        s = { x: 0, y: 0, rm: -1, t: -100000, flags: 0, obj: "", ox: 0, oy: 0, srm: -1 };
        ds_map_replace(global.mp_pst, pid, s);
    }
    return s;
}

function mp_status_on_msg(from, buf)
{
    var s = mp_pst_get(from);
    s.flags = buffer_read(buf, buffer_u16);
    s.obj = buffer_read(buf, buffer_string);
    s.ox = buffer_read(buf, buffer_f32);
    s.oy = buffer_read(buf, buffer_f32);
    s.srm = buffer_read(buf, buffer_u16);
}

/// Every position update (also for players in other rooms) - used for distances.
function mp_pst_position(pid, x, y, rm)
{
    var s = mp_pst_get(pid);
    s.x = x; s.y = y; s.rm = rm; s.t = current_time;
}

/// Someone (re)joined: make sure they hear our status at once.
function mp_status_resend()
{
    global.mp_st_sent = "";
}

// ---------------------------------------------------------------- colours

/// Party colour of a character (DELTARUNE's own battle-panel colours).
function mp_char_color(ch)
{
    switch (ch)
    {
        case 1: return make_color_rgb(0, 162, 232);
        case 2: return make_color_rgb(234, 121, 200);
        case 3: return make_color_rgb(181, 230, 29);
        case 4: return make_color_rgb(255, 242, 0);
    }
    return c_white;
}

/// Soul colour of a character: Kris red, Susie purple, Ralsei green, Noelle yellow.
function mp_soul_color(ch)
{
    switch (ch)
    {
        case 1: return c_red;
        case 2: return make_color_rgb(190, 60, 255);
        case 3: return make_color_rgb(40, 210, 80);
        case 4: return make_color_rgb(255, 225, 40);
    }
    return c_red;
}

// ---------------------------------------------------------------- what to show about a player

function mp_status_text(pid)
{
    var m = mp_member(pid);
    if (is_undefined(m)) return "";
    if (!m.online) return "disconnected";
    if (!mp_responsive(pid)) return "not responding";
    var s = mp_pst_get(pid);
    var f = s.flags;
    if (f & MP_ST_SPECTATE()) return "watching (joins later)";
    if (f & MP_ST_AFK()) return "AFK";
    if (f & MP_ST_EVENT()) return "in a scene";
    if (f & MP_ST_BATTLE()) return "in battle";
    if (f & MP_ST_EXITOK()) return "ready to go";
    if (f & MP_ST_EXIT()) return "at the exit";
    if ((f & MP_ST_INTERACT()) && s.obj != "") return "checking " + s.obj;
    if (f & MP_ST_DIALOG()) return "in dialogue";
    if (f & MP_ST_MENU()) return "in the menu";
    if (current_time - s.t > 4000) return "connecting...";
    if (s.rm != room) return "in another room";
    if (!instance_exists(obj_mainchara)) return "";
    var d = point_distance(obj_mainchara.x, obj_mainchara.y, s.x, s.y) / ((global.darkzone == 1) ? 2 : 1);
    if (d < 70) return "nearby";
    if (d < 200) return "close";
    return "far away";
}

// ---------------------------------------------------------------- drawing

/// Room-space drawing (obj_mp_net Draw): who is interacting with what, and markers
/// for players that are off screen.
function mp_draw_world()
{
    if (!mp_active()) exit;
    var k = (global.darkzone == 1) ? 2 : 1;
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam);
    var vy = camera_get_view_y(cam);
    var vw = camera_get_view_width(cam);
    var vh = camera_get_view_height(cam);
    var m = global.mp_lobby.members;
    scr_84_set_draw_font("main");
    for (var i = 0; i < array_length(m); i++)
    {
        var pid = m[i].pid;
        if (pid == global.mp_local_id || !m[i].online) continue;
        var s = mp_pst_get(pid);
        var col = mp_char_color(m[i].char);
        // "!" over the object someone is checking
        if ((s.flags & MP_ST_INTERACT()) && s.srm == room && global.mp_prefs.markers)
        {
            var bob = sin(current_time / 150) * 2 * k;
            draw_set_halign(fa_center);
            draw_set_valign(fa_bottom);
            draw_set_color(c_black);
            draw_text_transformed(s.ox + k, s.oy - (2 * k) + bob + k, "!", k, k, 0);
            draw_set_color(col);
            draw_text_transformed(s.ox, s.oy - (2 * k) + bob, "!", k, k, 0);
        }
        // edge arrow for a same-room player outside the view (not for players who only watch)
        if (global.mp_prefs.markers && !(s.flags & MP_ST_SPECTATE()) && !mp_ev_busy() && s.rm == room && current_time - s.t < 3000)
        {
            var px = s.x + (10 * k);
            var py = s.y + (20 * k);
            if (px < vx || px > vx + vw || py < vy || py > vy + vh)
            {
                var ax = clamp(px, vx + (8 * k), vx + vw - (8 * k));
                var ay = clamp(py, vy + (8 * k), vy + vh - (8 * k));
                var dir = point_direction(vx + (vw / 2), vy + (vh / 2), px, py);
                var r = 6 * k;
                draw_set_color(col);
                draw_set_alpha(0.85);
                draw_triangle(ax + lengthdir_x(r, dir), ay + lengthdir_y(r, dir),
                              ax + lengthdir_x(r, dir + 140), ay + lengthdir_y(r, dir + 140),
                              ax + lengthdir_x(r, dir - 140), ay + lengthdir_y(r, dir - 140), false);
                draw_set_alpha(1);
            }
        }
    }
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);
    draw_set_color(c_white);
}

/// GUI: compact player list (top right) + the exit / ready / vote panels.
/// The game's own interface is on screen (a text box, a choice, the item / equipment menu, the save
/// menu, a shop, a battle). DeltaCoop's overlays that sit on the game world - name labels, the player
/// list - are not drawn over it (playtest 2026-11-20: a player's name over the EQUIP menu, the player
/// list over the top text box). Panels that ARE about the interface (votes, exits) stay.
function mp_game_ui_up()
{
    if (mp_in_battle() || mp_in_menu() || mp_dlg_any_text()) return true;
    if (instance_exists(obj_dialoguer)) return true;
    var sm = mp_save_menu_obj();
    if (sm >= 0 && instance_exists(sm)) return true;
    return mp_shop_open();
}

function mp_draw_coop_gui(s)
{
    if (!mp_active()) exit;
    var ui = mp_game_ui_up();
    if (!ui) mp_draw_name_labels(s);
    var gw = display_get_gui_width();
    var k = s * 0.5;
    var a = global.mp_prefs.hud_alpha;
    if (global.mp_prefs.hud && !ui)
    {
        var m = global.mp_lobby.members;
        var rows = 0;
        for (var i = 0; i < array_length(m); i++) if (m[i].pid != global.mp_local_id) rows++;
        if (rows > 0)
        {
            var w = 168 * s;
            var x0 = gw - w - (6 * s);
            var y0 = 6 * s;
            var lh = 12 * s;
            draw_set_alpha(0.55 * a);
            draw_set_color(c_black);
            draw_rectangle(x0, y0, x0 + w, y0 + (rows * lh) + (4 * s), false);
            draw_set_alpha(a);
            var yy = y0 + (2 * s);
            for (var i = 0; i < array_length(m); i++)
            {
                var pid = m[i].pid;
                if (pid == global.mp_local_id) continue;
                var col = mp_char_color(m[i].char);
                var st = mp_status_text(pid);
                if (!m[i].online) col = c_gray;
                draw_set_color(col);
                draw_rectangle(x0 + (4 * s), yy + (3 * s), x0 + (9 * s), yy + (8 * s), false);
                var nm = mp_char_name(m[i].char);
                if (global.mp_prefs.names) nm += " (" + mp_player_name(pid) + ")";
                if (string_length(nm) > 22) nm = string_copy(nm, 1, 21) + ".";
                mp_ui_text(x0 + (13 * s), yy, nm, k, col);
                var scol = c_ltgray;
                if (st == "AFK" || st == "disconnected" || st == "not responding") scol = c_orange;
                else if (st == "ready to go") scol = c_lime;
                draw_set_halign(fa_right);
                mp_ui_text(x0 + w - (4 * s), yy, st, k, scol);
                draw_set_halign(fa_left);
                yy += lh;
            }
            draw_set_alpha(1);
        }
    }
    if (global.mp_ev.phase == 1 && global.mp_ev.rm == room && !global.mp_ev_local && !mp_in_battle())
    {
        draw_set_halign(fa_center);
        mp_ui_text(gw * 0.5, display_get_gui_height() - (30 * s), global.mp_ev_watch ? "Watching the scene..." : "Waiting for the others to finish the scene...", k, c_ltgray);
        draw_set_halign(fa_left);
    }
    if (!ui) mp_save_draw_gui(s);
    mp_exit_draw_gui(s);
    mp_ready_draw_gui(s);
    mp_vote_draw_gui(s);
    mp_shop_draw_gui(s);
}

// ---------------------------------------------------------------- input pipeline

/// Runs right after the game sampled the keyboard (obj_time Begin Step hook), before any
/// object reads input. Each cooperative system may take presses away from this player
/// (somebody else decides here) or inject the deciding player's presses.
function mp_input_gate()
{
    mp_debug_input();                       // F3 and its combinations (scr_mp_debug)
    mp_note_activity();
    // this player's own Z, before any gate: character mechanics that belong to this
    // player (Rude Buster timing) read it even while text is on screen
    global.mp_raw_z = global.input_pressed[4] || global.input_pressed[7];
    global.mp_raw_c = global.input_pressed[6] || global.input_pressed[9];      // the ACT key (scr_mp_btturn)
    if (global.mp_menu_open)
    {
        // the F2 panel has the keyboard; the game sees nothing
        for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
        exit;
    }
    if (!mp_active()) exit;
    // a store: only the Kris player shops (scr_mp_shop) - before the pre-game rule (store rooms have no player)
    if (mp_shop_gate()) exit;
    // before there is a player (Legend, intros): the host plays, everyone follows
    if (mp_pre_active()) { mp_pre_input(); exit; }
    // the ready check first: a fighter who is watching the party's scene must still be able to confirm
    // (playtest 2026-11-20 evening: the scene gate below took Z every frame - "can't press Z for ready",
    // softlock). It takes only Z / X, only while a check that asks us is on screen.
    mp_ready_input();
    mp_spec_input();
    mp_menu_gate();
    mp_ev_input();
    mp_bt_input();
    mp_btturn_gate();                       // the enemies' talk: Z through the host (scr_mp_btturn, 0.12)
    mp_bt_text_gate();                      // battle text that is typing: X through the host (scr_mp_bttext)
    mp_dlg_input();
    mp_equip_input();
    mp_exit_input();
    mp_btturn_gate_last();                  // C during an ACT: the actor's, replayed at the same ACT frame (0.12)
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_on_interact(inst)
{
    try { mp_on_interact_do(inst); }
    catch (e) { mp_error("mp_on_interact", e);  }
}


// ================================================================ personal / replayed interactions

/// A save point (or one of its kind): each player's own business, never a party scene.
function mp_interact_personal(inst)
{
    if (!instance_exists(inst)) return false;
    var sp = asset_get_index("obj_savepoint");
    return sp >= 0 && (inst.object_index == sp || object_is_ancestor(inst.object_index, sp));
}

function mp_replay_init()
{
    // objects whose check is pure world effect (no items, money, flags or text) and safe to run
    // in every game; mods add theirs with mp_replay_allow("obj_name")
    global.mp_replay_objs = ["obj_dustpile"];
    global.mp_replay_queue = [];
    global.mp_replay_quiet = 0;
    global.mp_replaying_now = false;
}

function mp_replay_allow(object_name)
{
    array_push(global.mp_replay_objs, object_name);
}

function mp_replay_allowed(inst)
{
    if (!instance_exists(inst)) return false;
    var n = object_get_name(inst.object_index);
    for (var i = 0; i < array_length(global.mp_replay_objs); i++) if (global.mp_replay_objs[i] == n) return true;
    return false;
}

function mp_replay_send(inst)
{
    var b = mp_msg_begin(50);
    buffer_write(b, buffer_string, object_get_name(inst.object_index));
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_f32, inst.x);
    buffer_write(b, buffer_f32, inst.y);
    mp_msg_send(1, 0);
}

function mp_replay_on(from, buf)
{
    var n = buffer_read(buf, buffer_string);
    var rm = buffer_read(buf, buffer_u16);
    var rx = buffer_read(buf, buffer_f32);
    var ry = buffer_read(buf, buffer_f32);
    array_push(global.mp_replay_queue, { obj: n, rm: rm, x: rx, y: ry, from: from, t: current_time });
}

/// Every frame: run queued interactions on our instance of the same object at the same place,
/// once this player is free (the object's own code takes control for a moment).
function mp_replay_step()
{
    var q = global.mp_replay_queue;
    if (array_length(q) == 0) exit;
    var keep = [];
    for (var i = 0; i < array_length(q); i++)
    {
        var r = q[i];
        if (r.rm != room || current_time - r.t > 10000) continue;           // elsewhere or too old
        if (!variable_global_exists("interact") || global.interact != 0 || mp_dlg_any_text()) { array_push(keep, r); continue; }
        var o = asset_get_index(r.obj);
        var target = noone;
        if (o >= 0) with (o) if (target == noone && abs(x - r.x) < 2 && abs(y - r.y) < 2) target = id;
        if (target == noone) { mp_log("replay: no " + r.obj + " at " + string(round(r.x)) + "," + string(round(r.y)) + " here"); continue; }
        mp_log("replay: P" + string(r.from) + " checked " + r.obj + " - same here");
        global.mp_replay_quiet = global.mp_frames + 20;      // not a party scene
        global.mp_replaying_now = true;
        with (target) event_user(0);
        global.mp_replaying_now = false;
    }
    global.mp_replay_queue = keep;
}
