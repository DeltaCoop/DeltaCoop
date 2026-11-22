/// DeltaCoop — core: controller lifecycle, sidecar link, session/lobby view.
/// One persistent obj_mp_net instance calls these from its events. Everything is a
/// no-op for gameplay until a multiplayer session is active (mp_active()), so the
/// single-player game is untouched. Architecture: docs/ARCHITECTURE.md

// ---------------------------------------------------------------- lifecycle

function mp_init()
{
    global.mp_version      = "0.12.0-dev";
    global.mp_api_version  = 3;
    global.mp_chapter      = variable_global_exists("chapter") ? global.chapter : 1;
    global.mp_local_id     = 0;
    global.mp_remotes      = ds_map_create();          // pid -> obj_mp_remote instance
    global.mp_friends      = [];
    global.mp_menu_open    = false;
    global.mp_toast        = "";
    global.mp_toast_timer  = 0;
    global.mp_dbg          = (environment_get_variable("DELTACOOP_DEBUG") == "1");
    global.mp_frames       = 0;
    global.mp_autoload     = false;
    global.mp_host_lost_t  = -1;      // since when the host is unreachable (client; -1 = fine)
    global.mp_active_last  = false;
    global.mp_guest_tainted = false;  // we played as a guest in this run: the game holds the host's world
    mp_lobby_reset();

    // sidecar link (loopback UDP). Port: env DELTACOOP_PORT, else 27060.
    global.mp_port = 27060;
    var envp = environment_get_variable("DELTACOOP_PORT");
    if (is_string(envp) && string_length(envp) > 0) global.mp_port = real(envp);
    global.mp_socket      = network_create_socket(network_socket_udp);
    global.mp_buf         = buffer_create(256, buffer_grow, 1);
    global.mp_linked      = false;                     // heard from the sidecar at least once
    global.mp_hello_timer = 0;
    global.mp_send_accum  = 0;

    mp_coop_init();
    mp_chars_init();
    mp_world_init();
    mp_exit_init();
    mp_dlg_init();
    mp_bt_init();
    mp_story_init();
    mp_api_init();
    mp_sdk_init();
    mp_replay_init();
    mp_shop_init();
    mp_debug_init();
    mp_team_init();
    mp_bttext_init();
    mp_btturn_init();
    mp_enemy_init();
    mp_heart_init();
    mp_audio_init();
    mp_live_init();
    mp_save_init();
    mp_prop_init();
    mp_bt09_init();
    mp_test_init();
    mp_log("init: chapter " + string(global.mp_chapter) + ", sidecar port " + string(global.mp_port));
}

function mp_lobby_reset()
{
    global.mp_lobby = {
        id: "", role: 0, phase: 0, self: 0, chapter: 0, slot: -1, charmask: 14, partymask: 2,
        kris_equip: false, started: false, options: 0, nonce: 0, label: "", status: "", backend: "", members: []
    };
}

function mp_step_begin()
{
    // a time-based switch (host lost long enough): leave co-op cleanly
    var act = mp_active();
    if (global.mp_active_last && !act && mp_host_lost())
    {
        mp_log("the host is unreachable - playing on alone (saving stays off; the session resumes if the host returns)");
        mp_on_session_end();
        mp_toast_show("Lost the host - playing on alone (saving is off)");
        mp_api_fire("host_lost", 1);
    }
    global.mp_active_last = act;
    // (Re)announce ourselves until the sidecar answers; it may start after the game.
    global.mp_hello_timer -= 1;
    if (global.mp_hello_timer <= 0 && !global.mp_linked)
    {
        global.mp_hello_timer = 30;
        var b = mp_link_begin(0x01);
        buffer_write(b, buffer_u8, 2);                 // local protocol version
        buffer_write(b, buffer_u8, 1);                 // context: chapter
        buffer_write(b, buffer_u8, global.mp_chapter);
        mp_link_send();
    }
    if (mp_active()) mp_bt_step_begin();
    if (instance_exists(obj_mainchara)) { global.mp_ev_px = obj_mainchara.x; global.mp_ev_py = obj_mainchara.y; }
}

function mp_step()
{
    global.mp_frames += 1;
    mp_ui_step();
    mp_test_step();
    mp_prefs_tick();
    mp_api_fire("step", global.mp_frames);
    if (!mp_active()) exit;
    mp_host_autoload();
    mp_chars_step();
    mp_send_local_state();
}

/// The lobby chose one of the host's save files: when the chapter comes up with the
/// session already started, the host loads that file through the game's own scr_load
/// (guests never load a file - they receive the host's state in memory).
function mp_host_autoload()
{
    if (!global.mp_autoload) exit;
    if (instance_exists(obj_mainchara)) { global.mp_autoload = false; exit; }
    if (global.mp_frames < 45) exit;
    global.mp_autoload = false;
    var slot = global.mp_lobby.slot;
    var fname = "filech" + string(global.mp_chapter) + "_" + string(slot);
    if (!file_exists(fname)) { mp_log("autoload: " + fname + " not found - starting without it"); exit; }
    mp_log("autoload: host loads " + fname);
    global.filechoice = slot;
    scr_load();
}

function mp_step_end()
{
    if (global.mp_toast_timer > 0) global.mp_toast_timer -= 1;
    if (!mp_active()) exit;
    mp_live_step();
    mp_spec_step();
    mp_susie_repair("step");
    mp_overworld_gameover();
    mp_ev_step();
    mp_ev_release_held();
    mp_omega_step();
    mp_team_send();
    mp_audio_step();
    mp_spec_follow();
    mp_chars_step_end();
    mp_world_step_end();
    mp_menu_interrupt_step();
    mp_dlg_step();
    mp_exit_step();
    mp_exit_host_step();
    mp_ready_step();
    mp_bt_step();
    mp_dmg_step();
    mp_yshot_step();
    mp_status_step();
    mp_enemy_step();                        // overworld enemies under the host (scr_mp_enemy, 0.12)
    mp_sync_step();
    mp_say_step();
    mp_replay_step();
    mp_save_step();
    mp_prop_step();
    mp_scene_host_step();
    mp_api_fire("step_end", global.mp_frames);
}

function mp_cleanup()
{
    if (global.mp_socket >= 0) network_destroy(global.mp_socket);
    if (buffer_exists(global.mp_buf)) buffer_delete(global.mp_buf);
    ds_map_destroy(global.mp_remotes);
}

// ---------------------------------------------------------------- session queries

/// A multiplayer game is running (lobby started and we have a player id).
function mp_active()
{
    if (!variable_global_exists("mp_lobby")) return false;
    if (!(global.mp_lobby.started && global.mp_local_id != 0)) return false;
    // The host has been unreachable for a while: play on alone (every co-op hold - scene
    // waits, battle turns, exit gathering - is released). It switches back on, with the
    // host's state, when the host returns.
    // In a battle or a running scene the copies are kept in step (catch-up after a drop),
    // so wait longer there before giving up on the host.
    if (global.mp_host_lost_t >= 0)
    {
        var patience = 15000;
        if (instance_exists(obj_battlecontroller) || (variable_global_exists("mp_ev_local") && global.mp_ev_local)) patience = 60000;
        if (current_time - global.mp_host_lost_t > patience) return false;
    }
    return true;
}

/// The session's host is unreachable right now (client side).
function mp_host_lost()
{
    return global.mp_host_lost_t >= 0;
}

/// True for the host, and also when no session is active (solo = its own authority).
function mp_is_host()
{
    return !mp_active() || global.mp_lobby.role == 1;
}

function mp_member(pid)
{
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        if (m[i].pid == pid) return m[i];
    return undefined;
}

/// Character id (1 Kris, 2 Susie, 3 Ralsei, 4 Noelle) a player owns; 0 = none.
function mp_char_of(pid)
{
    var m = mp_member(pid);
    if (is_undefined(m)) return 0;
    return m.char;
}

/// Player id that owns a character; 0 = nobody (the game's own AI drives it).
function mp_owner_of(ch)
{
    if (ch == 0) return 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        if (m[i].char == ch && m[i].online) return m[i].pid;
    return 0;
}

function mp_my_char()
{
    if (!mp_active()) return 1;
    var c = mp_char_of(global.mp_local_id);
    return (c == 0) ? 1 : c;
}

function mp_char_name(ch)
{
    switch (ch)
    {
        case 1: return "Kris";
        case 2: return "Susie";
        case 3: return "Ralsei";
        case 4: return "Noelle";
    }
    return "---";
}

function mp_player_name(pid)
{
    var m = mp_member(pid);
    if (is_undefined(m) || m.name == "") return "P" + string(pid);
    return m.name;
}

// ---------------------------------------------------------------- sidecar link

function mp_link_begin(op)
{
    var b = global.mp_buf;
    buffer_seek(b, buffer_seek_start, 0);
    buffer_write(b, buffer_u8, op);
    return b;
}

function mp_link_send()
{
    // GML unit tests (tests/gml, never shipped) capture what would be sent instead of sending it
    if (variable_global_exists("mp_unit_cap") && is_array(global.mp_unit_cap))
    {
        array_push(global.mp_unit_cap, buffer_base64_encode(global.mp_buf, 0, buffer_tell(global.mp_buf)));
        exit;
    }
    network_send_udp(global.mp_socket, "127.0.0.1", global.mp_port, global.mp_buf, buffer_tell(global.mp_buf));
}

function mp_link_cmd(op)                 { mp_link_begin(op); mp_link_send(); }
function mp_link_cmd_u8(op, v)           { var b = mp_link_begin(op); buffer_write(b, buffer_u8, v); mp_link_send(); }
function mp_link_cmd_str(op, s)          { var b = mp_link_begin(op); buffer_write(b, buffer_string, s); mp_link_send(); }

function mp_lobby_create()               { mp_link_cmd(0x03); }
function mp_lobby_join(idstr)            { mp_link_cmd_str(0x04, idstr); }
function mp_lobby_ready(r)               { mp_link_cmd_u8(0x05, r); }
function mp_lobby_invite(idstr)          { mp_link_cmd_str(0x06, idstr); }
function mp_lobby_pick(ch)               { mp_link_cmd_u8(0x08, ch); }
function mp_lobby_start()                { mp_link_cmd(0x0A); }
function mp_lobby_leave()                { mp_link_cmd(0x0B); }
function mp_lobby_config(chapter, slot, charmask, partymask, kris_equip, label)
{
    var b = mp_link_begin(0x09);
    buffer_write(b, buffer_u8, chapter);
    buffer_write(b, buffer_s8, slot);
    buffer_write(b, buffer_u8, charmask);
    buffer_write(b, buffer_u8, partymask);
    buffer_write(b, buffer_u8, kris_equip);              // bit0 Kris manages unplayed characters, bits1+ options
    buffer_write(b, buffer_string, label);
    mp_link_send();
}

/// Start a game message of the given type; write the payload to the returned buffer,
/// then call mp_msg_send(reliable, target). target: 0 = all others, 255 = host, else pid.
function mp_msg_begin(type)
{
    var b = mp_link_begin(0x0C);
    buffer_write(b, buffer_u8, 1);
    buffer_write(b, buffer_u8, 0);
    buffer_write(b, buffer_u8, type);
    return b;
}

function mp_msg_send(reliable, target)
{
    buffer_poke(global.mp_buf, 1, buffer_u8, reliable);
    buffer_poke(global.mp_buf, 2, buffer_u8, target);
    mp_link_send();
}

/// Local player -> sidecar, 20 Hz. The local player is this machine's obj_mainchara.
function mp_send_local_state()
{
    global.mp_send_accum += 1;
    if (global.mp_send_accum < 1.5) exit;             // 30 fps game -> 20 Hz
    global.mp_send_accum -= 1.5;
    if (!instance_exists(obj_mainchara)) exit;
    var p = obj_mainchara.id;
    var hp = 0;
    if (variable_global_exists("hp") && is_array(global.hp) && array_length(global.hp) > 1 && is_real(global.hp[1])) hp = global.hp[1];
    var b = mp_link_begin(0x02);
    buffer_write(b, buffer_f32, p.x);
    buffer_write(b, buffer_f32, p.y);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_u8, clamp(global.facing, 0, 3));
    // "move" byte carries visibility. A player whose object only stands in for Kris (watching, or
    // playing its copy of a scene as the protagonist) is not shown to the others: they would see
    // a second Kris (playtest 2026-11-18, "phantom Kris").
    var stand_in = (mp_my_char() != 1) && (mp_spectating() || mp_ev_busy());
    buffer_write(b, buffer_u8, (p.visible && p.image_alpha > 0 && !stand_in) ? 1 : 0);
    buffer_write(b, buffer_u16, max(0, p.sprite_index));
    buffer_write(b, buffer_f32, p.image_index);
    buffer_write(b, buffer_f32, p.image_xscale);
    buffer_write(b, buffer_f32, p.image_yscale);
    buffer_write(b, buffer_u16, clamp(hp, 0, 65535));
    mp_link_send();
}

/// Async Networking event: everything the sidecar tells us.
function mp_async()
{
    if (ds_map_find_value(async_load, "type") != network_type_data) exit;
    if (ds_map_find_value(async_load, "id") != global.mp_socket) exit;
    var buf  = ds_map_find_value(async_load, "buffer");
    var size = ds_map_find_value(async_load, "size");
    if (size < 1) exit;
    mp_link_on_data(buf, size);
}

/// One datagram from the sidecar (local protocol, docs/PROTOCOL.md).
function mp_link_on_data(buf, size)
{
    buffer_seek(buf, buffer_seek_start, 0);
    global.mp_linked = true;
    var op = buffer_read(buf, buffer_u8);
    switch (op)
    {
        case 0x81:
            global.mp_local_id = buffer_read(buf, buffer_u8);
            mp_log("we are P" + string(global.mp_local_id));
            break;

        case 0x82: mp_remote_upsert(buf); break;

        case 0x83:
            mp_remote_remove(buffer_read(buf, buffer_u8));
            break;

        case 0x84: mp_lobby_read(buf); break;

        case 0x85:
            var fcount = buffer_read(buf, buffer_u8);
            var flist = [];
            for (var j = 0; j < fcount; j++)
            {
                var fid = buffer_read(buf, buffer_string);
                var fname = buffer_read(buf, buffer_string);
                var fst = buffer_read(buf, buffer_u8);
                array_push(flist, { id: fid, name: fname, status: fst });
            }
            global.mp_friends = flist;
            break;

        case 0x86:
            var from = buffer_read(buf, buffer_u8);
            var type = buffer_read(buf, buffer_u8);
            mp_on_msg(from, type, buf, size);
            break;

        case 0x87:
            var ppid = buffer_read(buf, buffer_u8);
            var joined = buffer_read(buf, buffer_u8);
            mp_on_peer(ppid, joined);
            break;

        case 0x88: mp_prefs_receive(buffer_read(buf, buffer_string)); break;
        case 0x89: mp_diag_on(buf); break;
    }
}

function mp_lobby_read(buf)
{
    var was_active = mp_active();
    var old_nonce = global.mp_lobby.nonce;
    var old_phase = global.mp_lobby.phase;
    var l = {};
    l.id        = buffer_read(buf, buffer_string);     // decimal STRING: a 64-bit id exceeds GM precision
    l.role      = buffer_read(buf, buffer_u8);
    l.phase     = buffer_read(buf, buffer_u8);
    l.self      = buffer_read(buf, buffer_u8);
    l.chapter   = buffer_read(buf, buffer_u8);
    l.slot      = buffer_read(buf, buffer_s8);
    l.charmask  = buffer_read(buf, buffer_u8);
    l.partymask = buffer_read(buf, buffer_u8);
    var fl      = buffer_read(buf, buffer_u8);
    l.kris_equip = (fl & 1) != 0;
    l.started   = (fl & 2) != 0;
    l.options   = fl >> 2;                               // bit0 story votes, bit1 ready-check before scripted battles
    l.nonce     = buffer_read(buf, buffer_u8);
    l.label     = buffer_read(buf, buffer_string);
    l.status    = buffer_read(buf, buffer_string);
    l.backend   = buffer_read(buf, buffer_string);
    var n = buffer_read(buf, buffer_u8);
    l.members = [];
    for (var i = 0; i < n; i++)
    {
        var m = {};
        m.pid = buffer_read(buf, buffer_u8);
        m.char = buffer_read(buf, buffer_u8);
        var mf = buffer_read(buf, buffer_u8);
        m.ready = (mf & 1) != 0;
        m.online = (mf & 2) != 0;
        m.name = buffer_read(buf, buffer_string);
        array_push(l.members, m);
    }
    // players going offline / coming back (clients only hear about the host directly)
    var old = global.mp_lobby.members;
    for (var i = 0; i < array_length(l.members); i++)
    {
        var nm = l.members[i];
        for (var j = 0; j < array_length(old); j++)
        {
            if (old[j].pid != nm.pid) continue;
            if (old[j].online && !nm.online && nm.pid != l.self) mp_dlg_on_player_left(nm.pid);
        }
    }
    mp_live_lobby(old, l.members);
    global.mp_lobby = l;
    // host reachability (client): phase 5 = lost the host, retrying
    if (l.role == 2 && l.phase == 5) { if (old_phase != 5 || global.mp_host_lost_t < 0) { global.mp_host_lost_t = current_time; mp_log("lost the host - waiting for it"); } }
    else if (global.mp_host_lost_t >= 0) { mp_log("the host is back"); global.mp_host_lost_t = -1; }
    if (l.self != 0) global.mp_local_id = l.self;
    if (l.role == 0) global.mp_local_id = 0;
    var now_active = mp_active();
    if (now_active && (!was_active || old_nonce != l.nonce)) mp_on_session_start();
    if (!now_active && was_active) mp_on_session_end();
    global.mp_active_last = now_active;
}

function mp_on_session_start()
{
    mp_log("session ACTIVE: we are P" + string(global.mp_local_id) + " as " + mp_char_name(mp_my_char()) + (mp_is_host() ? " (host)" : ""));
    mp_world_session_start();
    if (!mp_is_host()) global.mp_guest_tainted = true;
    mp_mods_announce();
    // Only when the chapter was launched by the lobby (the session is already running
    // as the chapter boots) - never in the middle of a game.
    global.mp_autoload = mp_is_host() && global.mp_lobby.slot >= 0 && global.mp_frames < 600 && !instance_exists(obj_mainchara);
    mp_api_fire("session_start", global.mp_local_id);
}

function mp_on_session_end()
{
    mp_log("session ended");
    with (obj_mp_remote) instance_destroy();
    ds_map_clear(global.mp_remotes);
    mp_chars_restore();
    mp_api_fire("session_end", global.mp_local_id);
}

function mp_on_peer(pid, joined)
{
    mp_log("P" + string(pid) + (joined ? " joined" : " left"));
    if (joined) mp_toast_show(mp_player_name(pid) + " joined");
    else        mp_toast_show(mp_player_name(pid) + " left");
    if (joined) mp_status_resend();
    else mp_dlg_on_player_left(pid);
    if (joined && mp_active() && mp_is_host()) { mp_world_send_snapshot(pid); mp_bt_catch_up(pid); mp_sync_send_all(pid); mp_scene_catch_up(pid); }
    mp_api_fire(joined ? "player_joined" : "player_left", pid);
}

// ---------------------------------------------------------------- diagnostics

function mp_log(s)
{
    show_debug_message("[DeltaCoop] " + s);
    // also into the sidecar's log (%LOCALAPPDATA%\DeltaCoop\logs) - players send those files
    if (variable_global_exists("mp_linked") && global.mp_linked && string_pos("DUMP ", s) != 1)
    {
        var lb = buffer_create(16, buffer_grow, 1);
        buffer_write(lb, buffer_u8, 0x0F);
        buffer_write(lb, buffer_string, string_copy(s, 1, 900));
        network_send_udp(global.mp_socket, "127.0.0.1", global.mp_port, lb, buffer_tell(lb));
        buffer_delete(lb);
    }
    if (global.mp_dbg)
    {
        var f = file_text_open_append("deltacoop_" + string(global.mp_port) + ".log");
        file_text_write_string(f, string(current_time) + " " + s);
        file_text_writeln(f);
        file_text_close(f);
    }
}

/// A DeltaCoop bug must never stop the game: entry points catch, log (once per place
/// and message) and carry on. The game's own code is not affected.
function mp_error(where, e)
{
    var msg = is_struct(e) ? (variable_struct_exists(e, "longMessage") ? e.longMessage : string(e)) : string(e);
    if (!variable_global_exists("mp_errors")) global.mp_errors = ds_map_create();
    var key = where + ":" + string_copy(msg, 1, 120);
    if (ds_map_exists(global.mp_errors, key)) exit;
    ds_map_replace(global.mp_errors, key, true);
    // logged (sidecar log; debug builds also the local file) - never into the save folder
    // of a normal install
    mp_log("ERROR in " + where + ": " + string_replace_all(msg, chr(10), " | "));
}

function mp_toast_show(s)
{
    if (global.mp_toast != s || global.mp_toast_timer <= 0) mp_log("toast: " + s);
    global.mp_toast = s;
    global.mp_toast_timer = 120;
}
