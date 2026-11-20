/// DeltaCoop — save points in a session (playtest 2026-11-20, item 2).
///
/// Rules:
///   * Only the HOST writes a save file. A guest choosing SAVE sends a request (game message 55); the host
///     saves its - authoritative - world through the game's own scr_save, at once if its game is free, else
///     as soon as it is (not in a battle or a running scene; at most 60 s), and answers (56).
///   * Duplicates: one request per press; a request within 3 s of the host's last save is answered with
///     that save; a repeated request (same sequence number) is not queued twice.
///   * A guest's own files are never touched: scr_save is stopped before it writes anything. (Before 0.9
///     only scr_saveprocess was stopped, and scr_save still wrote the slot's name / LV / time into the
///     guest's own dr.ini.) A guest's save menu shows what the host's save will contain - the shared world
///     (name, LV, time, room) - not the guest's own file.
///   * Everybody sees the save popup: the game whose player opened the SAVE menu reports it (54: open,
///     cursor, saved, closed, and what it shows); the others in the same room draw a read-only copy of it
///     on their screen. It does not take their controls - they can keep walking.
///
/// Game messages: 54 SAVE-MENU (actor -> all), 55 SAVE-REQ (guest -> host), 56 SAVE-DONE (host -> all).

function mp_save_init()
{
    global.mp_save_req_seq = 0;            // guest: last request sent
    global.mp_save_req_t = -100000;
    global.mp_save_wait = -1;              // guest: request waiting for the host's answer
    global.mp_save_last_t = -100000;       // host: when it last saved
    global.mp_save_pending = [];           // host: [{ from, seq, t }] waiting for the host's game to be free
    global.mp_save_hosting = false;        // host: saving for somebody (scr_save must run)
    global.mp_save_sent = "";              // actor: last state reported
    global.mp_save_menus = ds_map_create();   // pid -> { open, coord, rm, t, name, level, time, roome }
    global.mp_load_refused_t = -100000;    // guest: last refused load (log once per 2 s)
}

function mp_save_menu_obj() { return asset_get_index("obj_savemenu"); }

// ---------------------------------------------------------------- guest: request, host: save

/// scr_save (hook): may this game write the save? Guests ask the host instead and write nothing.
function mp_save_gate_do()
{
    if (global.mp_save_hosting) return false;                  // the host saving for a guest
    if (mp_active() && !mp_is_host())
    {
        mp_save_request();
        return true;
    }
    if (mp_save_blocked_do()) return true;                      // after a session as a guest: off
    if (mp_active() && mp_is_host())
    {
        global.mp_save_last_t = current_time;
        mp_log("save: the host saved at a save point");
    }
    return false;
}

/// Guest: ask the host to save (once per press).
function mp_save_request()
{
    if (global.mp_frames - global.mp_save_req_t < 90) exit;
    global.mp_save_req_seq = (global.mp_save_req_seq mod 60000) + 1;
    global.mp_save_req_t = global.mp_frames;
    global.mp_save_wait = global.mp_save_req_seq;
    var b = mp_msg_begin(55);
    buffer_write(b, buffer_u16, global.mp_save_req_seq);
    buffer_write(b, buffer_u16, room);
    mp_msg_send(1, 255);
    mp_log("save: asked the host to save (request " + string(global.mp_save_req_seq) + ")");
    mp_toast_show("Saving on the host...");
}

function mp_save_on_req(from, buf)
{
    var seq = buffer_read(buf, buffer_u16);
    var rm = buffer_read(buf, buffer_u16);
    if (!mp_is_host()) exit;
    var p = global.mp_save_pending;
    for (var i = 0; i < array_length(p); i++) if (p[i].from == from && p[i].seq == seq) exit;
    if (current_time - global.mp_save_last_t < 3000)
    {
        mp_log("save: P" + string(from) + "'s request " + string(seq) + " - just saved, answering with that save");
        mp_save_send_done(from, seq, 1);
        exit;
    }
    array_push(p, { from: from, seq: seq, t: current_time });
    global.mp_save_pending = p;
    mp_log("save: P" + string(from) + " asks the host to save (request " + string(seq) + ")");
}

/// Host: may the game save right now? (Not in a battle or a running scene; a player object exists.)
function mp_save_host_free()
{
    return instance_exists(obj_mainchara) && !mp_in_battle() && !mp_ev_busy();
}

function mp_save_host_step()
{
    if (!mp_is_host() || array_length(global.mp_save_pending) == 0) exit;
    var p = global.mp_save_pending;
    if (!mp_save_host_free())
    {
        var keep = [];
        for (var i = 0; i < array_length(p); i++)
        {
            if (current_time - p[i].t > 60000) { mp_log("save: request of P" + string(p[i].from) + " expired (the host was busy)"); mp_save_send_done(p[i].from, p[i].seq, 0); }
            else array_push(keep, p[i]);
        }
        global.mp_save_pending = keep;
        exit;
    }
    global.mp_save_hosting = true;
    try { scr_save(); }
    catch (e) { mp_error("mp_save_host", e); }
    global.mp_save_hosting = false;
    global.mp_save_last_t = current_time;
    mp_log("save: the host saved (P" + string(p[0].from) + "'s request)");
    for (var i = 0; i < array_length(p); i++) mp_save_send_done(p[i].from, p[i].seq, 1);
    global.mp_save_pending = [];
}

function mp_save_send_done(target, seq, ok)
{
    var b = mp_msg_begin(56);
    buffer_write(b, buffer_u8, target);
    buffer_write(b, buffer_u16, seq);
    buffer_write(b, buffer_u8, ok);
    mp_msg_send(1, target);
}

function mp_save_on_done(from, buf)
{
    var target = buffer_read(buf, buffer_u8);
    var seq = buffer_read(buf, buffer_u16);
    var ok = buffer_read(buf, buffer_u8);
    if (from != 1 || target != global.mp_local_id || seq != global.mp_save_wait) exit;
    global.mp_save_wait = -1;
    mp_log("save: the host " + (ok ? "saved" : "could not save") + " (request " + string(seq) + ")");
    mp_toast_show(ok ? "Saved on the host" : "The host could not save right now - try again");
}

// ---------------------------------------------------------------- the save menu

/// obj_savemenu Create (hook, instance scope): a guest's menu shows what the host's save will contain.
function mp_save_menu_created_do()
{
    if (!mp_active() || mp_is_host()) exit;
    name = variable_global_exists("truename") ? global.truename : name;
    level = global.lv;
    love = variable_global_exists("llv") ? global.llv : love;
    time = global.time;
    minutes = floor(time / 1800);
    seconds = round(((time / 1800) - minutes) * 60);
    if (seconds == 60) seconds = 59;
    if (seconds < 10) seconds = "0" + string(seconds);
    roome = room;
    scr_roomname(roome);
}

/// Every frame: the host's queued saves; report our own save menu (open / cursor / saved / closed).
function mp_save_step()
{
    mp_save_host_step();
    var o = mp_save_menu_obj();
    if (o < 0) exit;
    var st = "", cc = 0, nm = "", lv = 0, tm = 0, re = room;
    with (o)
    {
        cc = mp_save_menu_cursor();
        st = "1:" + string(cc);
        nm = variable_instance_exists(id, "name") ? string(name) : "";
        lv = variable_instance_exists(id, "level") ? level : 0;
        tm = variable_instance_exists(id, "time") ? time : 0;
        re = variable_instance_exists(id, "roome") ? roome : room;
    }
    if (st == global.mp_save_sent) exit;
    var was = global.mp_save_sent != "";
    global.mp_save_sent = st;
    if (st == "" && !was) exit;
    var b = mp_msg_begin(54);
    buffer_write(b, buffer_u8, (st != "") ? 1 : 0);
    buffer_write(b, buffer_u8, clamp(cc, 0, 255));
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, nm);
    buffer_write(b, buffer_f64, is_real(lv) ? lv : 0);
    buffer_write(b, buffer_f64, is_real(tm) ? tm : 0);
    buffer_write(b, buffer_u16, room_exists(re) ? re : room);
    mp_msg_send(1, 0);
}

/// Instance scope (obj_savemenu): 0 cursor on SAVE, 1 elsewhere, 2 saved. Chapter 1's menu has `coord`;
/// chapters 2+ have xcoord / ycoord and a `saved` flag.
function mp_save_menu_cursor()
{
    if (variable_instance_exists(id, "coord")) return clamp(coord, 0, 2);
    if (variable_instance_exists(id, "saved") && saved == 1) return 2;
    var xc = variable_instance_exists(id, "xcoord") ? xcoord : 0;
    var yc = variable_instance_exists(id, "ycoord") ? ycoord : 0;
    return (xc == 0 && yc == 0) ? 0 : 1;
}

function mp_save_on_menu(from, buf)
{
    var s = {};
    s.open = buffer_read(buf, buffer_u8);
    s.coord = buffer_read(buf, buffer_u8);
    s.rm = buffer_read(buf, buffer_u16);
    s.name = buffer_read(buf, buffer_string);
    s.level = buffer_read(buf, buffer_f64);
    s.time = buffer_read(buf, buffer_f64);
    s.roome = buffer_read(buf, buffer_u16);
    s.t = current_time;
    if (s.open && s.rm == room && from != global.mp_local_id) mp_log("save: " + mp_player_name(from) + "'s save menu " + ((s.coord == 2) ? "saved" : "open"));
    ds_map_replace(global.mp_save_menus, from, s);
}

/// The other player's save popup to show here: { pid, s } or undefined.
function mp_save_popup()
{
    var k = ds_map_find_first(global.mp_save_menus);
    while (!is_undefined(k))
    {
        var s = ds_map_find_value(global.mp_save_menus, k);
        if (k != global.mp_local_id && s.open && s.rm == room && current_time - s.t < 60000 && !mp_in_battle()) return { pid: k, s: s };
        k = ds_map_find_next(global.mp_save_menus, k);
    }
    return undefined;
}

/// GUI: a read-only copy of another player's save popup (it never takes this player's controls).
function mp_save_draw_gui(sc)
{
    var p = mp_save_popup();
    if (is_undefined(p)) exit;
    var s = p.s;
    var gw = display_get_gui_width(), gh = display_get_gui_height();
    var w = 210 * sc, h = 86 * sc;
    var x0 = (gw - w) * 0.5, y0 = gh * 0.22;
    var k = sc * 0.5;
    draw_set_alpha(0.9);
    draw_set_color(c_black);
    draw_rectangle(x0, y0, x0 + w, y0 + h, false);
    draw_set_alpha(1);
    draw_set_color(c_white);
    for (var i = 0; i < 2; i++) draw_rectangle(x0 + i * sc, y0 + i * sc, x0 + w - i * sc, y0 + h - i * sc, true);
    var mem = mp_member(p.pid);
    var col = is_undefined(mem) ? c_white : mp_char_color(mem.char);
    draw_set_halign(fa_center);
    mp_ui_text(x0 + w * 0.5, y0 + 4 * sc, mp_player_name(p.pid) + " is at the SAVE point", k, col);
    draw_set_halign(fa_left);
    var mins = floor(s.time / 1800);
    var secs = round(((s.time / 1800) - mins) * 60);
    if (secs == 60) secs = 59;
    var ts = string(mins) + ":" + ((secs < 10) ? "0" : "") + string(secs);
    mp_ui_text(x0 + 10 * sc, y0 + 22 * sc, s.name + "   LV " + string(s.level) + "   " + ts, k, c_white);
    var rn = room_exists(s.roome) ? room_get_name(s.roome) : "";
    roomname = rn;
    try { scr_roomname(s.roome); } catch (e) { roomname = rn; }
    mp_ui_text(x0 + 10 * sc, y0 + 38 * sc, string(roomname), k, c_ltgray);
    if (s.coord == 2) mp_ui_text(x0 + 10 * sc, y0 + 60 * sc, "File saved.", k, c_yellow);
    else
    {
        mp_ui_text(x0 + 30 * sc, y0 + 60 * sc, "Save", k, (s.coord == 0) ? c_yellow : c_white);
        mp_ui_text(x0 + 120 * sc, y0 + 60 * sc, "Return", k, (s.coord == 1) ? c_yellow : c_white);
    }
    draw_set_color(c_white);
}

function mp_save_gate()
{
    try { return mp_save_gate_do(); }
    catch (e) { mp_error("mp_save_gate", e); return false; }
}

function mp_save_menu_created()
{
    try { mp_save_menu_created_do(); }
    catch (e) { mp_error("mp_save_menu_created", e); }
}

// ================================================================ save SELECTION (brief task 10)
//
// The lobby's choice is the only save choice of a session. Before this the lobby chose one of the
// host's files ("New Game" = slot -1) and the host loaded it at boot (mp_host_autoload) - but with New
// Game nothing was loaded, the chapter went on to its own file menu (DEVICE_MENU) in every game, and
// the guests' menus followed the host's keys (pre-game rule) on the guests' OWN files: a guest with a
// file in that slot loaded it, and its own progression (scr_load overwrites every global) then flowed
// into the session as "changes" (playtest report: host New Game, guest continued their own save).
// Rules now, multiplayer only (no lobby session: the menu and scr_load are untouched):
//   * GUEST: never loads a file of its own. Its file menu is frozen behind a panel ("the host is
//     starting the game"); scr_load / scr_load_chapterN refuse and mark the world as not received, so
//     the guest asks the host for the world (snapshot) - which the host answers once its game has a
//     player - and follows the host into its room. The guest's own files are never read or written.
//   * HOST: a lobby file (slot >= 0) is loaded at boot (mp_host_autoload), the menu never appears.
//     New Game: the host's menu may start a new game (an empty file, or the previous chapter's
//     completion save) but refuses to continue an existing file of this chapter; a file other than
//     the lobby's is refused too.

/// A lobby session (started from the chapter select's lobby), also before the link says "active".
function mp_lobby_session() { return global.mp_lobby.role != 0 && global.mp_lobby.started; }

/// The guest's file menu is frozen (DEVICE_MENU Step hook: exit at once).
function mp_devmenu_hold_do()
{
    return mp_lobby_session() && global.mp_lobby.role == 2;
}

/// DEVICE_MENU, the player chose to LOAD file `slot` of this chapter (`exists`: the file is there).
/// True = refused (the menu plays its error sound / stays where it is).
function mp_devmenu_refused_do(slot, exists, sound)
{
    if (!exists || !mp_lobby_session()) return false;
    var want = global.mp_lobby.slot;
    if (global.mp_lobby.role == 1 && want == slot) return false;
    var msg = (want < 0) ? "The lobby chose New Game - choose an empty file" : "The lobby chose File " + string(want + 1);
    if (global.mp_lobby.role != 1) msg = "The host chooses the save in a multiplayer game";
    mp_toast_show(msg);
    mp_log("save selection: loading file " + string(slot) + " refused (lobby slot " + string(want) + ")");
    if (sound) snd_play_safe("snd_error");
    return true;
}

/// scr_load / scr_load_chapterN (hook): a guest never loads its own file - it takes the host's world.
function mp_load_refused_do(what)
{
    if (!mp_lobby_session() || global.mp_lobby.role != 2) return false;
    if (current_time - global.mp_load_refused_t > 2000)
    {
        global.mp_load_refused_t = current_time;
        mp_log("save selection: " + what + " refused - a guest takes the host's world, never its own file");
    }
    global.mp_world_ready = false;              // ask the host for its world again (snapshot), then follow it
    global.mp_snapreq_timer = 0;
    return true;
}

/// GUI: the guest's frozen file menu is covered - the host is choosing.
function mp_devmenu_draw_gui(gw, gh, s)
{
    if (!mp_devmenu_hold_do()) exit;
    var dm = asset_get_index("DEVICE_MENU");
    if (dm < 0 || !instance_exists(dm)) exit;
    draw_set_color(c_black);
    draw_rectangle(0, 0, gw, gh, false);
    draw_set_halign(fa_center);
    var l = global.mp_lobby;
    mp_ui_text(gw * 0.5, gh * 0.42, "The host is starting the game", s * 0.75, c_white);
    mp_ui_text(gw * 0.5, gh * 0.42 + (24 * s), "Save: " + ((l.slot < 0) ? "New Game" : (l.label != "" ? l.label : "File " + string(l.slot + 1))) + " (chosen in the lobby)", s * 0.5, c_ltgray);
    mp_ui_text(gw * 0.5, gh * 0.42 + (40 * s), "Your own save files are not used.", s * 0.5, c_gray);
    draw_set_halign(fa_left);
}

function mp_devmenu_hold()
{
    try { return mp_devmenu_hold_do(); }
    catch (e) { mp_error("mp_devmenu_hold", e); return false; }
}

function mp_devmenu_refused(slot, exists, sound)
{
    try { return mp_devmenu_refused_do(slot, exists, sound); }
    catch (e) { mp_error("mp_devmenu_refused", e); return false; }
}

function mp_load_refused(what)
{
    try { return mp_load_refused_do(what); }
    catch (e) { mp_error("mp_load_refused", e); return false; }
}
