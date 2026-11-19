/// DeltaCoop — pre-game lobby inside DELTARUNE's own chapter-select screen.
/// Adds a "Multiplayer" entry to the footer of the chapter list (next to Quit /
/// language). The lobby talks to the DeltaCoop sidecar over loopback UDP (same local
/// protocol as the chapters) and, when the host starts, launches the chosen chapter
/// through the launcher's ORIGINAL transition + game_change path on every player's
/// machine. The sidecar keeps the session alive across that switch.

function mpl_init()
{
    if (!variable_global_exists("mpl_socket"))
    {
        global.mpl_port = 27060;
        var envp = environment_get_variable("DELTACOOP_PORT");
        if (is_string(envp) && string_length(envp) > 0) global.mpl_port = real(envp);
        global.mpl_socket = network_create_socket(network_socket_udp);
        global.mpl_buf = buffer_create(256, buffer_grow, 1);
        global.mpl_linked = false;
        global.mpl_seen_nonce = -1;
        global.mpl_first = true;
        global.mpl_launched = false;
        global.mpl_friends = [];
        global.mpl_fscroll = 0;            // first friend row shown (the list scrolls)
        global.mpl_test = [];
        global.mpl_test_pc = 0;
        global.mpl_test_wait = 0;
        var t = environment_get_variable("DELTACOOP_LTEST");
        if (is_string(t) && string_length(t) > 0) global.mpl_test = string_split(t, ";");
        mpl_lobby_reset();
    }
    global.mpl_open = false;
    global.mpl_cursor = 0;
    global.mpl_sub = 0;                 // 0 main list, 1 friend list
    global.mpl_hello = 0;
    global.mpl_msg = "";
    global.mpl_msg_timer = 0;
    global.mpl_saves = [];
    global.mpl_saves_chapter = -1;
    global.mpl_items = [];
}

function mpl_lobby_reset()
{
    global.mpl_lobby = { id: "", role: 0, phase: 0, self: 0, chapter: 0, slot: -1, charmask: 14, partymask: 2,
                         kris_equip: false, perm: 1, started: false, nonce: 0, label: "", status: "", backend: "", members: [] };
}

function mpl_begin(op)
{
    var b = global.mpl_buf;
    buffer_seek(b, buffer_seek_start, 0);
    buffer_write(b, buffer_u8, op);
    return b;
}

function mpl_send()
{
    // GML unit tests (tests/gml, never shipped) capture what would be sent instead of sending it
    if (variable_global_exists("mpl_unit_cap") && is_array(global.mpl_unit_cap))
    {
        array_push(global.mpl_unit_cap, buffer_base64_encode(global.mpl_buf, 0, buffer_tell(global.mpl_buf)));
        exit;
    }
    network_send_udp(global.mpl_socket, "127.0.0.1", global.mpl_port, global.mpl_buf, buffer_tell(global.mpl_buf));
}

function mpl_cmd(op)        { mpl_begin(op); mpl_send(); }
function mpl_cmd_u8(op, v)  { var b = mpl_begin(op); buffer_write(b, buffer_u8, v); mpl_send(); }
function mpl_cmd_str(op, s) { var b = mpl_begin(op); buffer_write(b, buffer_string, s); mpl_send(); }

function mpl_say(s)
{
    global.mpl_msg = s;
    global.mpl_msg_timer = 150;
}

function mpl_log(s)
{
    show_debug_message("[DeltaCoop lobby] " + s);
    if (array_length(global.mpl_test) > 0)
    {
        var f = file_text_open_append("deltacoop_lobby_" + string(global.mpl_port) + ".log");
        file_text_write_string(f, s);
        file_text_writeln(f);
        file_text_close(f);
    }
}

// ---------------------------------------------------------------- saves of the chosen chapter

function mpl_charmask(chapter)
{
    // Kris, Susie, Ralsei everywhere; Noelle's walking sprites exist from Chapter 2 on
    // (verified against each chapter's data; the chapter re-checks its own sprites).
    return (chapter >= 2) ? 30 : 14;
}

/// List the host's save files for a chapter: [{slot, label, partymask}], "New Game" first.
function mpl_scan_saves(chapter)
{
    var out = [{ slot: -1, label: "New Game", partymask: 2 }];
    for (var s = 0; s < 3; s++)
    {
        var fname = "filech" + string(chapter) + "_" + string(s);
        if (!file_exists(fname)) continue;
        var f = file_text_open_read(fname);
        var name = file_text_read_string(f);
        file_text_readln(f);
        // The file starts: name, 6 other names, then the party roster char[0..2].
        for (var i = 0; i < 6; i++) file_text_readln(f);
        var mask = 0;
        for (var i = 0; i < 3; i++)
        {
            var c = file_text_read_real(f);
            file_text_readln(f);
            if (c >= 1 && c <= 4) mask |= (1 << c);
        }
        file_text_close(f);
        if ((mask & 2) == 0) mask = 2;      // not a roster we understand: assume Kris only
        array_push(out, { slot: s, label: "File " + string(s + 1) + ": " + name, partymask: mask });
    }
    global.mpl_saves = out;
    global.mpl_saves_chapter = chapter;
}

/// perm: bit0 Kris equips characters nobody plays, bit1 party votes on story choices,
/// bit2 ready check before scripted battles.
function mpl_send_config(chapter, slot, perm)
{
    if (global.mpl_saves_chapter != chapter) mpl_scan_saves(chapter);
    var label = "New Game";
    var pmask = 2;
    var found = false;
    for (var i = 0; i < array_length(global.mpl_saves); i++)
        if (global.mpl_saves[i].slot == slot) { label = global.mpl_saves[i].label; pmask = global.mpl_saves[i].partymask; found = true; }
    if (!found) slot = -1;
    var b = mpl_begin(0x09);
    buffer_write(b, buffer_u8, chapter);
    buffer_write(b, buffer_s8, slot);
    buffer_write(b, buffer_u8, mpl_charmask(chapter));
    buffer_write(b, buffer_u8, pmask);
    buffer_write(b, buffer_u8, perm);
    buffer_write(b, buffer_string, label);
    mpl_send();
}

// ---------------------------------------------------------------- link

function mpl_async()
{
    if (ds_map_find_value(async_load, "type") != network_type_data) exit;
    if (ds_map_find_value(async_load, "id") != global.mpl_socket) exit;
    var buf = ds_map_find_value(async_load, "buffer");
    if (ds_map_find_value(async_load, "size") < 1) exit;
    mpl_on_data(buf);
}

/// One datagram from the sidecar (local protocol, docs/PROTOCOL.md).
function mpl_on_data(buf)
{
    buffer_seek(buf, buffer_seek_start, 0);
    global.mpl_linked = true;
    var op = buffer_read(buf, buffer_u8);
    if (op == 0x85)
    {
        var n = buffer_read(buf, buffer_u8);
        var fl = [];
        for (var i = 0; i < n; i++)
        {
            var fid = buffer_read(buf, buffer_string);
            var fname = buffer_read(buf, buffer_string);
            var fst = buffer_read(buf, buffer_u8);
            array_push(fl, { id: fid, name: fname, status: fst });
        }
        // the list refreshes every 2 s and may reorder: keep the cursor on the same friend
        var keep_id = "";
        if (global.mpl_sub == 1 && global.mpl_cursor < array_length(global.mpl_friends)) keep_id = global.mpl_friends[global.mpl_cursor].id;
        global.mpl_friends = fl;
        if (keep_id != "")
            for (var i = 0; i < array_length(fl); i++) if (fl[i].id == keep_id) { global.mpl_cursor = i; break; }
        mpl_friend_scroll();
        exit;
    }
    if (op != 0x84) exit;
    var l = {};
    l.id        = buffer_read(buf, buffer_string);
    l.role      = buffer_read(buf, buffer_u8);
    l.phase     = buffer_read(buf, buffer_u8);
    l.self      = buffer_read(buf, buffer_u8);
    l.chapter   = buffer_read(buf, buffer_u8);
    l.slot      = buffer_read(buf, buffer_s8);
    l.charmask  = buffer_read(buf, buffer_u8);
    l.partymask = buffer_read(buf, buffer_u8);
    var f       = buffer_read(buf, buffer_u8);
    l.kris_equip = (f & 1) != 0;
    l.started   = (f & 2) != 0;
    l.perm      = (f & 1) | (((f >> 2) & 1) << 1) | (((f >> 3) & 1) << 2);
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
    var was_role = global.mpl_lobby.role;
    global.mpl_lobby = l;

    if (global.mpl_first)
    {
        global.mpl_first = false;
        // First word from the sidecar in this launcher session. If a game is still
        // marked as running we came BACK from a chapter: the host returns the lobby
        // to "not started" instead of launching again.
        global.mpl_seen_nonce = l.started ? l.nonce : -1;
        if (l.started && l.role == 1) mpl_cmd(0x0D);
    }
    if (l.role == 1 && l.phase == 2 && l.chapter == 0) mpl_send_config(mpl_default_chapter(), -1, 5);
    if (was_role == 0 && l.role == 1 && l.id != "") { clipboard_set_text(l.id); mpl_say("Lobby created - ID copied to clipboard"); }
    if (l.started && l.chapter > 0 && l.self != 0 && l.nonce != global.mpl_seen_nonce && !global.mpl_launched) mpl_launch(l.chapter);
}

function mpl_default_chapter()
{
    var c = 1;
    with (obj_screen_select_list) c = _chapters[_chapter_index].get_chapter();
    return c;
}

/// Start the chosen chapter through the launcher's own transition (sound, fade,
/// game_change), exactly as if the player had picked it from the list.
function mpl_launch(chapter)
{
    global.mpl_launched = true;
    global.mpl_open = false;
    mpl_log("LAUNCH chapter " + string(chapter));
    with (obj_CHAPTER_SELECT)
    {
        _target_chapter = chapter;
        show_transition();
    }
}

// ---------------------------------------------------------------- open / close

function mpl_open()
{
    global.mpl_open = true;
    global.mpl_cursor = 0;
    global.mpl_sub = 0;
    with (obj_screen_select_list) disable_input();
    with (obj_screen_select_footer) disable_input();
    audio_play_sound(4, 50, 0);
}

function mpl_close()
{
    global.mpl_open = false;
    with (obj_screen_select_footer) { reset(); highlight(); enable_input(); }
}

function mpl_member(pid)
{
    var m = global.mpl_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].pid == pid) return m[i];
    return undefined;
}

function mpl_owner(ch)
{
    var m = global.mpl_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].char == ch && m[i].online) return m[i];
    return undefined;
}

function mpl_char_name(c)
{
    switch (c) { case 1: return "KRIS"; case 2: return "SUSIE"; case 3: return "RALSEI"; case 4: return "NOELLE"; }
    return "---";
}

function mpl_name(m)
{
    return (m.name == "") ? ("PLAYER " + string(m.pid)) : m.name;
}

// ---------------------------------------------------------------- menu model

/// Build the list of selectable rows for the current state: [{kind, text, value}].
function mpl_build_items()
{
    var l = global.mpl_lobby;
    var it = [];
    if (global.mpl_sub == 1)
    {
        for (var i = 0; i < array_length(global.mpl_friends); i++)
            array_push(it, { kind: "friend", text: global.mpl_friends[i].name, value: i });
        array_push(it, { kind: "friends_back", text: "Back", value: 0 });
    }
    else if (l.role == 0)
    {
        array_push(it, { kind: "create", text: "Create Lobby", value: 0 });
        array_push(it, { kind: "join", text: "Join Lobby (ID from clipboard)", value: 0 });
        array_push(it, { kind: "back", text: "Back", value: 0 });
    }
    else
    {
        var host = (l.role == 1);
        if (host)
        {
            array_push(it, { kind: "chapter", text: "Chapter", value: 0 });
            array_push(it, { kind: "save", text: "Save", value: 0 });
            array_push(it, { kind: "perm", text: "Party votes on story choices", value: 2 });
            array_push(it, { kind: "perm", text: "Ready check before big battles", value: 4 });
            array_push(it, { kind: "perm", text: "Kris equips unplayed characters", value: 1 });
        }
        for (var c = 1; c <= 4; c++) array_push(it, { kind: "char", text: mpl_char_name(c), value: c });
        array_push(it, { kind: "char", text: "(no character)", value: 0 });
        if (host) array_push(it, { kind: "start", text: "START GAME", value: 0 });
        else      array_push(it, { kind: "ready", text: "Ready", value: 0 });
        if (host && l.backend == "steam") array_push(it, { kind: "invite", text: "Invite a friend", value: 0 });
        if (host) array_push(it, { kind: "copy", text: "Copy lobby ID", value: 0 });
        array_push(it, { kind: "leave", text: "Leave lobby", value: 0 });
    }
    global.mpl_items = it;
    if (global.mpl_cursor >= array_length(it)) global.mpl_cursor = array_length(it) - 1;
    if (global.mpl_cursor < 0) global.mpl_cursor = 0;
}

function mpl_activate(item, dir)
{
    var l = global.mpl_lobby;
    var me = mpl_member(l.self);
    switch (item.kind)
    {
        case "create": mpl_cmd(0x03); mpl_say("Creating lobby..."); break;
        case "join":
            if (clipboard_has_text()) { mpl_cmd_str(0x04, clipboard_get_text()); mpl_say("Joining..."); }
            else mpl_say("Clipboard is empty. Copy the host's lobby ID first.");
            break;
        case "back": mpl_close(); break;
        case "chapter":
            var ch = l.chapter + ((dir == 0) ? 1 : dir);
            if (ch > 5) ch = 1;
            if (ch < 1) ch = 5;
            mpl_send_config(ch, -1, l.perm);
            break;
        case "save":
            if (global.mpl_saves_chapter != l.chapter) mpl_scan_saves(l.chapter);
            var idx = 0;
            for (var i = 0; i < array_length(global.mpl_saves); i++) if (global.mpl_saves[i].slot == l.slot) idx = i;
            idx = (idx + ((dir == 0) ? 1 : dir) + array_length(global.mpl_saves)) mod array_length(global.mpl_saves);
            mpl_send_config(l.chapter, global.mpl_saves[idx].slot, l.perm);
            break;
        case "perm": mpl_send_config(l.chapter, l.slot, l.perm ^ item.value); break;
        case "char":
            if (item.value != 0 && (l.charmask & (1 << item.value)) == 0) { mpl_say(mpl_char_name(item.value) + " is not available in this chapter."); break; }
            var o = mpl_owner(item.value);
            if (item.value != 0 && !is_undefined(o) && o.pid != l.self) { mpl_say(mpl_char_name(item.value) + " is already taken by " + mpl_name(o) + "."); break; }
            mpl_cmd_u8(0x08, item.value);
            break;
        case "ready":
            if (is_undefined(me) || me.char == 0) mpl_say("Choose a character first.");
            else mpl_cmd_u8(0x05, me.ready ? 0 : 1);
            break;
        case "start": mpl_cmd(0x0A); break;
        case "invite": global.mpl_sub = 1; global.mpl_cursor = 0; global.mpl_fscroll = 0; break;
        case "friend": mpl_cmd_str(0x06, global.mpl_friends[item.value].id); mpl_say("Invited " + global.mpl_friends[item.value].name); break;
        case "friends_back": global.mpl_sub = 0; global.mpl_cursor = 0; break;
        case "copy": clipboard_set_text(l.id); mpl_say("Lobby ID copied to clipboard"); break;
        case "leave": mpl_cmd(0x0B); mpl_say("Left the lobby"); global.mpl_cursor = 0; break;
    }
}

function mpl_step()
{
    // keep knocking until the sidecar answers
    global.mpl_hello -= 1;
    if (global.mpl_hello <= 0 && !global.mpl_linked)
    {
        global.mpl_hello = 30;
        var b = mpl_begin(0x01);
        buffer_write(b, buffer_u8, 2);
        buffer_write(b, buffer_u8, 0);      // context: launcher
        buffer_write(b, buffer_u8, 0);
        mpl_send();
    }
    if (global.mpl_msg_timer > 0) global.mpl_msg_timer -= 1;
    mpl_test_step();
    if (!global.mpl_open || global.mpl_launched) exit;

    mpl_build_items();
    var it = global.mpl_items;
    var n = array_length(it);
    if (n == 0) exit;
    if (down_p()) { global.mpl_cursor = (global.mpl_cursor + 1) mod n; audio_play_sound(7, 50, 0); }
    if (up_p())   { global.mpl_cursor = (global.mpl_cursor + n - 1) mod n; audio_play_sound(7, 50, 0); }
    if (global.mpl_sub == 1)
    {
        // page through a long friend list
        if (right_p()) { global.mpl_cursor = min(n - 1, global.mpl_cursor + mpl_friend_rows()); audio_play_sound(7, 50, 0); }
        if (left_p())  { global.mpl_cursor = max(0, global.mpl_cursor - mpl_friend_rows()); audio_play_sound(7, 50, 0); }
        mpl_friend_scroll();
    }
    var cur = it[global.mpl_cursor];
    if (cur.kind == "chapter" || cur.kind == "save")
    {
        if (right_p()) { mpl_activate(cur, 1); audio_play_sound(7, 50, 0); }
        if (left_p())  { mpl_activate(cur, -1); audio_play_sound(7, 50, 0); }
    }
    if (button1_p()) { audio_play_sound(4, 50, 0); mpl_activate(cur, 0); }
    else if (button2_p())
    {
        if (global.mpl_sub == 1) { global.mpl_sub = 0; global.mpl_cursor = 0; }
        else if (global.mpl_lobby.role == 0) mpl_close();
        else mpl_say("Choose \"Leave lobby\" to exit the lobby.");
    }
}

// ---------------------------------------------------------------- drawing (DELTARUNE menu style)

function mpl_box(x1, y1, x2, y2)
{
    draw_set_color(c_black);
    draw_rectangle(x1, y1, x2, y2, false);
    draw_set_color(c_white);
    draw_rectangle(x1, y1, x2, y2, true);
    draw_rectangle(x1 + 1, y1 + 1, x2 - 1, y2 - 1, true);
    draw_rectangle(x1 + 2, y1 + 2, x2 - 2, y2 - 2, true);
}

/// Draw GUI event. The chapter select runs in a 1x or a 2x room depending on the
/// player's display settings, so the lobby is drawn on the GUI layer in a virtual
/// 640x480 canvas (the game's native layout), scaled and centred to the window.
function mpl_draw()
{
    if (!global.mpl_open && global.mpl_msg_timer <= 0) exit;
    var gw = display_get_gui_width();
    var gh = display_get_gui_height();
    var sc = min(gw / 640, gh / 480);
    var ox = (gw - (640 * sc)) * 0.5;
    var oy = (gh - (480 * sc)) * 0.5;
    if (global.mpl_open)
    {
        draw_set_alpha(1);
        draw_set_color(c_black);
        draw_rectangle(0, 0, gw, gh, false);
    }
    matrix_set(matrix_world, matrix_build(ox, oy, 0, 0, 0, 0, sc, sc, 1));
    mpl_draw_canvas();
    matrix_set(matrix_world, matrix_build_identity());
}

function mpl_draw_canvas()
{
    if (global.mpl_msg_timer > 0 && !global.mpl_open)
    {
        draw_set_font(2); draw_set_halign(fa_center); draw_set_color(c_yellow);
        draw_text(320, 388, global.mpl_msg);
        draw_set_halign(fa_left); draw_set_color(c_white);
    }
    if (!global.mpl_open) exit;
    var l = global.mpl_lobby;
    draw_set_alpha(1);
    draw_set_font(2);
    draw_set_halign(fa_left);
    draw_set_valign(fa_top);

    draw_set_color(c_white);
    draw_text_transformed(40, 22, "MULTIPLAYER", 2, 2, 0);

    var status = "";
    if (!global.mpl_linked) status = "DeltaCoop helper is not running - start the game with the DeltaCoop launcher.";
    else if (l.phase == 1) status = "Creating lobby...";
    else if (l.phase == 3) status = "Connecting to the host...";
    else if (l.phase == 5) status = "Lost connection to the host - retrying...";
    else if (l.role == 1) status = "You are the host.  Lobby ID: " + l.id;
    else if (l.role == 2) status = "Connected.";
    else status = "Play together over Steam. Every player needs their own copy.";
    draw_set_color(c_gray);
    draw_text(40, 62, status);

    var it = global.mpl_items;
    var ix = 70;
    var iy = 96;
    // the list fits above the status line whatever its length (host options added rows)
    var lh = min(24, floor((380 - iy) / max(1, array_length(global.mpl_items))));
    if (global.mpl_sub == 1) { mpl_draw_friends(ix, iy); exit; }

    if (l.role != 0 && global.mpl_sub == 0)
    {
        // right-hand panel: who is here
        mpl_box(396, 92, 612, 250);
        draw_set_color(c_white);
        draw_text(410, 100, "PLAYERS");
        var mm = l.members;
        for (var i = 0; i < array_length(mm); i++)
        {
            var m = mm[i];
            var yy = 128 + (i * 28);
            draw_set_color((m.pid == l.self) ? c_yellow : c_white);
            draw_text(410, yy, string_copy(mpl_name(m), 1, 14));
            draw_set_color(c_gray);
            var sub = (m.pid == 1) ? "HOST" : (m.ready ? "READY" : "NOT READY");
            draw_text(410, yy + 13, mpl_char_name(m.char) + "  " + sub);
        }
        mpl_box(396, 262, 612, 330);
        draw_set_color(c_gray);
        draw_text(410, 270, "CHAPTER " + string(l.chapter));
        draw_text(410, 286, string_copy(l.label, 1, 22));
        draw_text(410, 302, "Votes: " + ((l.perm & 2) ? "on" : "off") + "  Boss ready: " + ((l.perm & 4) ? "on" : "off"));
    }

    for (var i = 0; i < array_length(it); i++)
    {
        var e = it[i];
        var sel = (i == global.mpl_cursor);
        var txt = e.text;
        var col = c_white;
        if (e.kind == "chapter") txt = "Chapter:  < " + string(l.chapter) + " >";
        else if (e.kind == "save") txt = "Save:  < " + l.label + " >";
        else if (e.kind == "perm") txt = e.text + ":  " + ((l.perm & e.value) ? "ON" : "OFF");
        else if (e.kind == "char" && e.value != 0)
        {
            var o = mpl_owner(e.value);
            if ((l.charmask & (1 << e.value)) == 0) { txt += "   - not in this chapter -"; col = c_dkgray; }
            else if (is_undefined(o)) txt += "   - free -";
            else { txt += "   " + string_copy(mpl_name(o), 1, 12); if (o.pid != l.self) col = c_gray; }
            if ((l.charmask & (1 << e.value)) != 0 && (l.partymask & (1 << e.value)) == 0) txt += "  (joins later)";
        }
        else if (e.kind == "ready")
        {
            var me = mpl_member(l.self);
            txt = (!is_undefined(me) && me.ready) ? "Ready:  YES" : "Ready:  NO";
        }
        if (sel) { col = c_yellow; draw_sprite_ext(4, 0, ix - 28, iy + (i * lh) + 2, 1, 1, 0, c_white, 1); }
        draw_set_color(col);
        draw_text(ix, iy + (i * lh), txt);
    }

    draw_set_color(c_gray);
    var hint = "[Z] select   [X] back";
    if (l.role == 1 && global.mpl_sub == 0) hint = "[Z] select   [LEFT/RIGHT] change chapter and save";
    draw_text(40, 410, hint);
    var line = (global.mpl_msg_timer > 0) ? global.mpl_msg : l.status;
    if (line != "")
    {
        draw_set_color(c_yellow);
        draw_text(40, 388, line);
    }
    draw_set_color(c_white);
}

// ---------------------------------------------------------------- scripted test driver (dev only)

function mpl_test_step()
{
    var n = array_length(global.mpl_test);
    if (n == 0 || global.mpl_test_pc >= n) exit;
    if (global.mpl_test_wait > 0) { global.mpl_test_wait -= 1; exit; }
    var l = global.mpl_lobby;
    var c = string_split(global.mpl_test[global.mpl_test_pc], ":");
    if (c[0] == "until")
    {
        var ok = false;
        if (c[1] == "linked") ok = global.mpl_linked;
        else if (c[1] == "select") ok = instance_exists(obj_screen_select_footer);
        else if (c[1] == "phase") ok = (l.phase == real(c[2]));
        else if (c[1] == "members") ok = (array_length(l.members) >= real(c[2]));
        else if (c[1] == "chapter") ok = (l.chapter == real(c[2]));
        else if (c[1] == "allready")
        {
            ok = array_length(l.members) > 1;
            for (var i = 0; i < array_length(l.members); i++) if (l.members[i].pid != 1 && !l.members[i].ready) ok = false;
        }
        if (!ok) exit;
        global.mpl_test_pc += 1;
        exit;
    }
    global.mpl_test_pc += 1;
    mpl_log("TEST " + global.mpl_test[global.mpl_test_pc - 1]);
    switch (c[0])
    {
        case "wait":   global.mpl_test_wait = real(c[1]); break;
        case "select": with (obj_CHAPTER_SELECT) change_state(4); break;
        case "open":   mpl_open(); break;
        case "create": mpl_cmd(0x03); break;
        case "join":   mpl_cmd_str(0x04, c[1] + ":" + c[2]); break;
        case "config": mpl_send_config(real(c[1]), real(c[2]), (array_length(c) > 3) ? real(c[3]) : 5); break;
        case "pick":   mpl_cmd_u8(0x08, real(c[1])); break;
        case "ready":  mpl_cmd_u8(0x05, 1); break;
        case "start":  mpl_cmd(0x0A); break;
        case "shot": screen_save("shot_" + c[1] + ".png"); break;
        case "call":
            var fnc = asset_get_index(c[1]);
            if (fnc >= 0) script_execute(fnc); else mpl_log("TEST call: no function " + c[1]);
            break;
        case "quit": game_end(); break;
        case "dump":
            var s = "DUMP " + c[1] + " open=" + string(global.mpl_open) + " role=" + string(l.role) + " phase=" + string(l.phase) + " chapter=" + string(l.chapter)
                  + " slot=" + string(l.slot) + " label='" + l.label + "' started=" + string(l.started) + " status='" + l.status + "' saves=" + string(array_length(global.mpl_saves)) + " members=";
            for (var i = 0; i < array_length(l.members); i++) s += "P" + string(l.members[i].pid) + ":" + string(l.members[i].char) + (l.members[i].ready ? "r" : "") + " ";
            mpl_log(s);
            break;
    }
}


// ---------------------------------------------------------------- friend list (scrolls)

/// Friend rows that fit on screen (plus the Back row, which is always shown).
function mpl_friend_rows() { return 13; }

/// Keep the cursor inside the shown window.
function mpl_friend_scroll()
{
    var rows = mpl_friend_rows();
    var nf = array_length(global.mpl_friends);
    var c = min(global.mpl_cursor, max(0, nf - 1));      // the Back row does not scroll
    if (c < global.mpl_fscroll) global.mpl_fscroll = c;
    if (c >= global.mpl_fscroll + rows) global.mpl_fscroll = c - rows + 1;
    global.mpl_fscroll = clamp(global.mpl_fscroll, 0, max(0, nf - rows));
}

function mpl_draw_friends(ix, iy)
{
    var fl = global.mpl_friends;
    var nf = array_length(fl);
    var rows = mpl_friend_rows();
    var lh = 20;
    draw_set_color(c_white);
    draw_text(40, iy - 18, "INVITE A FRIEND  (" + string(nf) + ")");
    if (nf == 0) { draw_set_color(c_gray); draw_text(ix, iy, "No friends found."); }
    var top = global.mpl_fscroll;
    for (var r = 0; r < rows && top + r < nf; r++)
    {
        var i = top + r;
        var f = fl[i];
        var yy = iy + (r * lh);
        var sel = (i == global.mpl_cursor);
        if (sel) draw_sprite_ext(4, 0, ix - 28, yy + 2, 1, 1, 0, c_white, 1);
        var col = (f.status == 0) ? c_dkgray : c_white;
        if (sel) col = c_yellow;
        draw_set_color(col);
        draw_text(ix, yy, string_copy(f.name, 1, 24));
        var tag = (f.status == 2) ? "playing" : ((f.status == 1) ? "online" : "offline");
        draw_set_color((f.status == 2) ? c_lime : ((f.status == 1) ? c_white : c_dkgray));
        draw_text(ix + 300, yy, tag);
    }
    draw_set_color(c_gray);
    if (top > 0) draw_text(ix + 420, iy, "^ more");
    if (top + rows < nf) draw_text(ix + 420, iy + ((rows - 1) * lh), "v more");
    // the Back row, always visible below the list
    var by = iy + (rows * lh) + 4;
    var bsel = (global.mpl_cursor == nf);
    if (bsel) draw_sprite_ext(4, 0, ix - 28, by + 2, 1, 1, 0, c_white, 1);
    draw_set_color(bsel ? c_yellow : c_white);
    draw_text(ix, by, "Back");
    draw_set_color(c_gray);
    draw_text(40, 410, "[Z] invite   [X] back   [LEFT/RIGHT] page");
}
