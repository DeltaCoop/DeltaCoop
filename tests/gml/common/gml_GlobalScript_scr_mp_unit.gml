/// DeltaCoop - GML unit tests (chapters). DEVELOPMENT ONLY: tests/gml is a separate mod root that
/// only tools/run_gml_unit.py builds into a test copy of the game; packages never contain it.
///
/// The tests call DeltaCoop's own functions directly inside the real GameMaker runtime (one test
/// copy of the game, no sidecar, no session over the network). Everything a function would send is
/// captured in memory instead (mp_link_send's unit-test seam), and incoming messages are fed through
/// the real receive path (mp_link_on_data). Sessions are simulated by filling in the lobby view the
/// sidecar would normally send. Results go to the test log as lines starting with "UNIT ".
///
/// Run by the test driver:  DELTACOOP_TEST="warp:room_krisroom;wait:60;call:mp_unit_run;wait:5;quit"
/// Contract fixtures (the same bytes the C# tests check): env DELTACOOP_UNIT_FIX (JSON).

// ================================================================ framework

function mp_ut_out(s) { mp_log("UNIT " + s); }

function mp_ut_num(v) { return is_real(v) || is_int32(v) || is_int64(v) || is_bool(v); }

function mp_ut_same(a, b)
{
    // instance ids are refs in this runtime; compare them the way the mod's code does (==)
    if (typeof(a) == "ref" || typeof(b) == "ref") return a == b;
    if (is_undefined(a) || is_undefined(b)) return is_undefined(a) && is_undefined(b);
    if (is_string(a) || is_string(b)) return is_string(a) && is_string(b) && a == b;
    if (mp_ut_num(a) && mp_ut_num(b)) return abs(a - b) < 0.0001;
    if (is_array(a) && is_array(b))
    {
        if (array_length(a) != array_length(b)) return false;
        for (var i = 0; i < array_length(a); i++) if (!mp_ut_same(a[i], b[i])) return false;
        return true;
    }
    return string(a) == string(b);
}

function mp_ut_ok(cond, what)
{
    if (cond) { global.mp_ut.pass += 1; mp_ut_out("PASS " + global.mp_ut.suite + ": " + what); }
    else { global.mp_ut.fail += 1; mp_ut_out("FAIL " + global.mp_ut.suite + ": " + what); }
}

function mp_ut_eq(got, want, what)
{
    if (mp_ut_same(got, want)) { global.mp_ut.pass += 1; mp_ut_out("PASS " + global.mp_ut.suite + ": " + what); }
    else { global.mp_ut.fail += 1; mp_ut_out("FAIL " + global.mp_ut.suite + ": " + what + " (got " + string(got) + ", want " + string(want) + ")"); }
}

/// Every module back to its start state, no session, nothing captured yet.
function mp_ut_fresh()
{
    with (obj_mp_remote) instance_destroy();
    // no text on screen (warping into a room may start its cutscene; the game quits after the tests)
    with (obj_choicer_neo) instance_destroy();
    with (obj_choicer_old) instance_destroy();
    with (obj_writer) instance_destroy();
    with (obj_dialoguer) instance_destroy();
    global.mp_unit_cap = [];
    global.mp_linked = false;
    global.mp_menu_open = false;
    global.mp_guest_tainted = false;
    global.mp_host_lost_t = -1;
    global.mp_local_id = 0;
    global.mp_toast = ""; global.mp_toast_timer = 0;
    mp_lobby_reset();
    mp_coop_init();
    mp_world_init();
    mp_exit_init();
    mp_dlg_init();
    mp_bt_init();
    mp_story_init();
    mp_api_init();
    mp_sdk_init();
    mp_replay_init();
    mp_live_init();
    mp_save_init();
    mp_prop_init();
    mp_bt09_init();
    mp_btturn_init();
    mp_enemy_init();
    global.mp_lead_frame = -1; global.mp_lead_cache = noone; global.mp_lead_last = noone;
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
    if (variable_global_exists("interact")) global.interact = 0;
    if (instance_exists(obj_mainchara)) { obj_mainchara.x = global.mp_ut_px; obj_mainchara.y = global.mp_ut_py; }
}

/// A started session as the sidecar would describe it. rows: [[pid, char, online, name], ...]
function mp_ut_session(me, role, rows)
{
    var mem = [];
    for (var i = 0; i < array_length(rows); i++)
        array_push(mem, { pid: rows[i][0], char: rows[i][1], ready: true, online: rows[i][2], name: (array_length(rows[i]) > 3) ? rows[i][3] : "" });
    global.mp_lobby = { id: "1", role: role, phase: (role == 1) ? 2 : 4, self: me, chapter: global.mp_chapter, slot: -1, charmask: 14, partymask: 14,
                        kris_equip: false, started: true, options: 0, nonce: 1, label: "", status: "", backend: "udp", members: mem };
    global.mp_local_id = me;
    global.mp_host_lost_t = -1;
    global.mp_world_ready = true;
    mp_world_reshadow();
    global.mp_unit_cap = [];
}

function mp_ut_clear() { global.mp_unit_cap = []; }

/// Captured game messages (op 0x0C) of one type (-1 = all): [{ rel, target, type, b }], b at the payload.
function mp_ut_msgs(type)
{
    var out = [];
    var cap = global.mp_unit_cap;
    for (var i = 0; i < array_length(cap); i++)
    {
        var b = buffer_base64_decode(cap[i]);
        buffer_seek(b, buffer_seek_start, 0);
        if (buffer_get_size(b) < 4 || buffer_read(b, buffer_u8) != 0x0C) { buffer_delete(b); continue; }
        var rel = buffer_read(b, buffer_u8);
        var tgt = buffer_read(b, buffer_u8);
        var ty = buffer_read(b, buffer_u8);
        if (type >= 0 && ty != type) { buffer_delete(b); continue; }
        array_push(out, { rel: rel, target: tgt, type: ty, b: b });
    }
    return out;
}

/// Captured link commands (not game messages) with this op: buffers positioned after the op byte.
function mp_ut_link(op)
{
    var out = [];
    var cap = global.mp_unit_cap;
    for (var i = 0; i < array_length(cap); i++)
    {
        var b = buffer_base64_decode(cap[i]);
        buffer_seek(b, buffer_seek_start, 0);
        if (buffer_read(b, buffer_u8) != op) { buffer_delete(b); continue; }
        array_push(out, b);
    }
    return out;
}

/// The captured bytes of the n-th send, as lowercase hex.
function mp_ut_cap_hex(n)
{
    var b = buffer_base64_decode(global.mp_unit_cap[n]);
    var s = mp_ut_hex_of(b, buffer_get_size(b));
    buffer_delete(b);
    return s;
}

function mp_ut_hex_of(b, len)
{
    var digits = "0123456789abcdef";
    var s = "";
    for (var i = 0; i < len; i++)
    {
        var v = buffer_peek(b, i, buffer_u8);
        s += string_char_at(digits, (v >> 4) + 1) + string_char_at(digits, (v & 15) + 1);
    }
    return s;
}

function mp_ut_buf_of_hex(h)
{
    var n = string_length(h) div 2;
    var b = buffer_create(max(1, n), buffer_fixed, 1);
    var digits = "0123456789abcdef";
    for (var i = 0; i < n; i++)
    {
        var hi = string_pos(string_char_at(h, i * 2 + 1), digits) - 1;
        var lo = string_pos(string_char_at(h, i * 2 + 2), digits) - 1;
        buffer_poke(b, i, buffer_u8, hi * 16 + lo);
    }
    return b;
}

/// Read several values IN ORDER. (GML evaluates the items of an array literal right to left:
/// never read a buffer twice inside one expression.) -1 = mp_r_val.
function mp_ut_rd(b, types)
{
    var out = [];
    for (var i = 0; i < array_length(types); i++) array_push(out, (types[i] == -1) ? mp_r_val(b) : buffer_read(b, types[i]));
    return out;
}

/// An incoming game message from `from`: write the payload into the returned buffer, then mp_ut_deliver.
function mp_ut_in(from, type)
{
    var b = buffer_create(64, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0x86);
    buffer_write(b, buffer_u8, from);
    buffer_write(b, buffer_u8, type);
    return b;
}

function mp_ut_deliver(b)
{
    var size = buffer_tell(b);
    mp_link_on_data(b, size);
    buffer_delete(b);
}

/// A plain payload buffer (for calling a handler directly), rewound before use.
function mp_ut_pb() { return buffer_create(64, buffer_grow, 1); }
function mp_ut_go(b) { buffer_seek(b, buffer_seek_start, 0); return b; }

function mp_ut_door(px, py) { return instance_create_depth(px, py, 0, obj_mp_remote); }

/// Run every suite and report. Called by the test driver ("call:mp_unit_run").
function mp_unit_run()
{
    global.mp_ut = { suite: "", pass: 0, fail: 0, errors: 0, suites: 0 };
    // timeouts are tested with timestamps up to 31 s in the past: the game clock must be older than that
    if (current_time < 35000) { mp_ut_out("ERROR setup: the game has run only " + string(current_time) + " ms (needs 35 s) - start the tests later"); global.mp_ut.errors += 1; }
    global.mp_ut_px = instance_exists(obj_mainchara) ? obj_mainchara.x : 0;
    global.mp_ut_py = instance_exists(obj_mainchara) ? obj_mainchara.y : 0;
    global.mp_ut_fix = undefined;
    var fx = environment_get_variable("DELTACOOP_UNIT_FIX");
    if (is_string(fx) && fx != "") { try { global.mp_ut_fix = json_parse(fx); } catch (e) { global.mp_ut_fix = undefined; } }
    // saved game state the suites change (restored at the end)
    var keep_gold = global.gold, keep_plot = global.plot, keep_char = mp_copy1(global.char);
    var keep_item = mp_copy1(global.item), keep_weapon = mp_copy1(global.weapon), keep_flag500 = global.flag[500];
    var keep_hp = mp_copy1(global.hp);
    var suites = [
        ["core: session queries", mp_ut_core_queries],
        ["core: sidecar link in", mp_ut_core_link_in],
        ["core: sidecar link out", mp_ut_core_link_out],
        ["core: errors and toasts", mp_ut_core_errors],
        ["contract: local protocol fixtures", mp_ut_contract],
        ["coop: personal settings", mp_ut_coop_prefs],
        ["coop: status and presence", mp_ut_coop_status],
        ["coop: personal objects and replayed interactions", mp_ut_coop_replay],
        ["coop: input gate", mp_ut_coop_gate],
        ["world: values", mp_ut_world_values],
        ["world: change detection and flush", mp_ut_world_flush],
        ["world: host rules (plot, filters, sets)", mp_ut_world_rules],
        ["world: item batches (compare-and-swap)", mp_ut_world_cas],
        ["world: snapshot round trip", mp_ut_world_snapshot],
        ["world: room follow", mp_ut_world_room],
        ["world: saves and equipment permissions", mp_ut_world_perm],
        ["exit: gating and door identity", mp_ut_exit_doors],
        ["exit: host proposal and GO", mp_ut_exit_host],
        ["exit: client report and door touch", mp_ut_exit_client],
        ["exit: ready check", mp_ut_exit_ready],
        ["dialog: authority and tokens", mp_ut_dlg_tokens],
        ["dialog: announcements and choices", mp_ut_dlg_messages],
        ["dialog: votes", mp_ut_dlg_votes],
        ["story: presence and spectators", mp_ut_story_presence],
        ["story: host event lifecycle", mp_ut_story_events],
        ["story: held state during a scene copy", mp_ut_story_hold],
        ["story: pre-game input queue", mp_ut_story_pre],
        ["api: events, listeners, claims", mp_ut_api],
        ["sdk: players and synced objects", mp_ut_sdk_sync],
        ["sdk: spawn, destroy, ownership", mp_ut_sdk_spawn],
        ["sdk: mod scenes", mp_ut_sdk_scenes],
        ["ui: settings rows", mp_ut_ui],
        ["chars: sprites and skins", mp_ut_chars],
        ["battle: slots and command rights", mp_ut_battle],
        // 0.9 (playtest 2026-11-20): gml_GlobalScript_scr_mp_unit09.gml
        ["chars: hiding without touching visible", mp_ut09_alpha],
        ["chars: followers follow Kris", mp_ut09_lead],
        ["chars: stand-ins of played characters", mp_ut09_standins],
        ["equip: own armour in a session", mp_ut09_equip],
        ["menus: party dialogue closes the menu", mp_ut09_menu],
        ["live: heartbeats and responsiveness", mp_ut09_live],
        ["dialog: the host leads when Kris is frozen", mp_ut09_lead_dialog],
        ["dialog: diverged scene copies", mp_ut09_diverged],
        ["props: feet on chapter 2+ puzzles", mp_ut09_feet_meeting],
        ["story: held values named", mp_ut09_held_names],
        ["props: latching floor switches", mp_ut09_latch],
        ["props: host values wait for a running sequence", mp_ut09_prop_idle],
        ["props: keyboard puzzle typed by the host", mp_ut09_kbd],
        ["props: latch only where it latches", mp_ut09_latch_when],
        ["props: quiz tiles answered by Kris", mp_ut09_feet_kris],
        ["battle: yellow SOUL shots", mp_ut09_yshot],
        ["battle: aimed bullets aim at the nearest SOUL", mp_ut09_aim],
        ["story: scenes read Kris's movement", mp_ut09_kris_reads],
        ["save: guest requests, host saves", mp_ut09_save],
        ["save: the save menu, shared", mp_ut09_save_menu],
        ["props: actions, host order, state", mp_ut09_props],
        ["props: the suits puzzle everywhere", mp_ut09_props_suits],
        ["props: the others' feet press tiles", mp_ut09_props_feet],
        ["battle: damage reports, host HP", mp_ut09_dmg],
        ["battle: remote souls interpolated", mp_ut09_souls],
        // 0.10 (multiplayer improvements): gml_GlobalScript_scr_mp_unit10.gml
        ["battle: ready-up asks the fighters only", mp_ut10_ready_participants],
        ["stores: only Kris shops", mp_ut10_shop],
        ["ui: names stay inside the picture", mp_ut10_name_rect],
        ["save: the lobby chooses the save", mp_ut10_save_select],
        ["battle: bullets have identities", mp_ut10_bullets],
        ["battle: the host starts every fight", mp_ut10_battle_start],
        ["story: the watching camera", mp_ut10_spec_camera],
        ["f3: helper data, N/A when missing", mp_ut10_f3_diag],
        ["f3: warp to Kris, Omega-Warp", mp_ut10_f3_warps],
        ["f3: noclip and combinations", mp_ut10_f3_noclip],
        ["team: the host's followers", mp_ut10_team],
        ["chars: the followers' trail (Kris's network position)", mp_ut10b_trail],
        ["team: the Kris player's game keeps its followers", mp_ut10b_team_kris],
        ["ready: confirm while watching a scene", mp_ut10b_ready_watching],
        ["battle: the touched enemy, the backdrop, the mode", mp_ut10b_battle_enemy],
        ["story: a battle intro is not a scene", mp_ut10b_touch_not_scene],
        ["party: a character joins once", mp_ut10b_getchar],
        ["chars: a hidden player shows no SOUL in bullet areas", mp_ut10b_hidden_soul],
        ["story: room-entry scenes are scenes", mp_ut10b_room_entry_scene],
        ["battle: other players' hearts are spr_heart in their colour", mp_ut10b_remote_heart],
        ["battle: popup text X through the host", mp_ut10b_bt_text],
        ["stores: the shopper's presses through the host", mp_ut10b_shop_relay],
        ["stores: a mirrored store is a sandbox", mp_ut10b_shop_sandbox],
        ["audio: music and loops when DeltaCoop moves us", mp_ut10b_audio],
        ["story: a stranded scene copy does not hold us", mp_ut10b_stranded],
        ["story: the owner left the scene's room", mp_ut10b_owner_left],
        ["0.11.1: one body per party member on floor tiles", mp_ut111_bodies],
        ["0.11.1: the others' feet press tiles only for party members", mp_ut111_feet_step],
        ["0.11.1: only the host's glow puzzle wins a round", mp_ut111_round],
        ["0.11.1: Susie's reunion is never skipped", mp_ut111_susie],
        ["0.12: the host releases the enemies' attack", mp_ut12_attack_release],
        ["0.12: a guest's talk waits for the host's release", mp_ut12_attack_guest],
        ["0.12: Z in the talk phase goes through the host", mp_ut12_attack_skip],
        ["0.12: an attack started by the game's own code", mp_ut12_attack_own_code],
        ["0.12: the turn's random numbers", mp_ut12_rng],
        ["0.12: C during an ACT is the actor's", mp_ut12_act_key],
        ["0.12: no ready check before battles", mp_ut12_no_ready],
        ["0.12: only players in the party vote", mp_ut12_votes],
        ["0.12: noclip is not held back at exits", mp_ut12_noclip_door],
        ["0.12: SOULs are the game's own heart", mp_ut12_hearts],
        ["0.12: enemy keys", mp_ut12_enemy_keys],
        ["0.12: a guest shows the host's enemies", mp_ut12_enemy_state],
        ["0.12: the host's enemies and one battle per enemy", mp_ut12_enemy_host],
    ];
    for (var i = 0; i < array_length(suites); i++)
    {
        global.mp_ut.suite = suites[i][0];
        global.mp_ut.suites += 1;
        mp_ut_fresh();
        try { script_execute(suites[i][1]); }
        catch (e)
        {
            global.mp_ut.errors += 1;
            var msg = is_struct(e) && variable_struct_exists(e, "longMessage") ? e.longMessage : string(e);
            mp_ut_out("ERROR " + global.mp_ut.suite + ": " + string_replace_all(msg, chr(10), " | "));
        }
    }
    global.gold = keep_gold; global.plot = keep_plot; global.char = keep_char; global.item = keep_item;
    global.weapon = keep_weapon; global.flag[500] = keep_flag500; global.hp = keep_hp;
    mp_ut_fresh();
    global.mp_unit_cap = undefined;
    mp_ut_out("SUMMARY suites=" + string(global.mp_ut.suites) + " pass=" + string(global.mp_ut.pass) + " fail=" + string(global.mp_ut.fail) + " errors=" + string(global.mp_ut.errors));
}

// ================================================================ core

function mp_ut_core_queries()
{
    mp_ut_eq(mp_active(), false, "no session: inactive");
    mp_ut_eq(mp_is_host(), true, "no session: we are our own host");
    mp_ut_eq(mp_my_char(), 1, "no session: we play Kris");
    mp_ut_eq(mp_char_name(1) + mp_char_name(2) + mp_char_name(3) + mp_char_name(4) + mp_char_name(0), "KrisSusieRalseiNoelle---", "character names");
    mp_ut_session(2, 2, [[1, 1, true, "Ann"], [2, 2, true], [3, 3, false]]);
    mp_ut_eq(mp_active(), true, "started session with a player id: active");
    mp_ut_eq(mp_is_host(), false, "client is not the host");
    mp_ut_eq(mp_my_char(), 2, "we play Susie");
    mp_ut_eq(mp_char_of(3), 3, "char of P3");
    mp_ut_eq(mp_char_of(9), 0, "char of an unknown player");
    mp_ut_eq(mp_owner_of(1), 1, "owner of Kris");
    mp_ut_eq(mp_owner_of(3), 0, "an offline owner does not count");
    mp_ut_eq(mp_owner_of(0), 0, "nobody owns 'no character'");
    mp_ut_eq(mp_player_name(1), "Ann", "player name");
    mp_ut_eq(mp_player_name(2), "P2", "empty name falls back to P<n>");
    mp_ut_eq(mp_player_name(7), "P7", "unknown player name");
    global.mp_host_lost_t = current_time - 1000;
    mp_ut_eq(mp_host_lost(), true, "host lost flag");
    mp_ut_eq(mp_active(), true, "host lost for 1 s: still active");
    global.mp_host_lost_t = current_time - 16000;
    mp_ut_eq(mp_active(), false, "host lost for 16 s: play on alone");
    mp_ut_eq(mp_is_host(), true, "playing on alone: own authority");
    global.mp_host_lost_t = -1;
    global.mp_lobby.started = false;
    mp_ut_eq(mp_active(), false, "lobby not started: inactive");
    global.mp_lobby.started = true; global.mp_local_id = 0;
    mp_ut_eq(mp_active(), false, "no player id: inactive");
    mp_ut_session(3, 2, [[1, 1, true], [3, 0, true]]);
    mp_ut_eq(mp_my_char(), 1, "no character picked: plays Kris's object");
}

function mp_ut_lobby_bytes(role, phase, me, flags, rows)
{
    var b = buffer_create(128, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0x84);
    buffer_write(b, buffer_string, "90071992547409921");
    buffer_write(b, buffer_u8, role);
    buffer_write(b, buffer_u8, phase);
    buffer_write(b, buffer_u8, me);
    buffer_write(b, buffer_u8, 1);           // chapter
    buffer_write(b, buffer_s8, -1);          // slot
    buffer_write(b, buffer_u8, 14);
    buffer_write(b, buffer_u8, 6);
    buffer_write(b, buffer_u8, flags);
    buffer_write(b, buffer_u8, 3);           // nonce
    buffer_write(b, buffer_string, "label");
    buffer_write(b, buffer_string, "status");
    buffer_write(b, buffer_string, "udp");
    buffer_write(b, buffer_u8, array_length(rows));
    for (var i = 0; i < array_length(rows); i++)
    {
        buffer_write(b, buffer_u8, rows[i][0]);
        buffer_write(b, buffer_u8, rows[i][1]);
        buffer_write(b, buffer_u8, rows[i][2]);
        buffer_write(b, buffer_string, rows[i][3]);
    }
    return b;
}

function mp_ut_core_link_in()
{
    // welcome
    var b = buffer_create(4, buffer_grow, 1); buffer_write(b, buffer_u8, 0x81); buffer_write(b, buffer_u8, 3);
    mp_ut_deliver(b);
    mp_ut_eq(global.mp_local_id, 3, "0x81 welcome sets our player id");
    mp_ut_eq(global.mp_linked, true, "any datagram marks the sidecar as linked");
    // lobby: client P2, started (flag bit1), Kris-equips (bit0), story votes (option bit0 = flag bit2)
    mp_ut_deliver(mp_ut_lobby_bytes(2, 4, 2, 1 | 2 | 4, [[1, 1, 3, "Ann"], [2, 2, 3, "Bo"], [3, 3, 0, ""]]));
    var l = global.mp_lobby;
    mp_ut_eq(l.id, "90071992547409921", "lobby id stays a decimal string (64-bit ids)");
    mp_ut_eq(l.slot, -1, "save slot is signed");
    mp_ut_eq([l.kris_equip, l.started, l.options], [true, true, 1], "lobby flag bits");
    mp_ut_eq(array_length(l.members), 3, "member count");
    mp_ut_eq([l.members[0].ready, l.members[0].online, l.members[2].online], [true, true, false], "member flag bits");
    mp_ut_eq(l.members[1].name, "Bo", "member name");
    mp_ut_eq(mp_active(), true, "a started lobby with our id makes the session active");
    mp_ut_eq(global.mp_guest_tainted, true, "playing as a guest marks the game as holding the host's world");
    mp_ut_eq(global.mp_world_ready, false, "a guest waits for the host's snapshot");
    mp_ut_eq(array_length(mp_ut_msgs(45)), 1, "a guest announces its mods to the host on session start");
    // host lost (phase 5) and back
    mp_ut_deliver(mp_ut_lobby_bytes(2, 5, 2, 3, [[1, 1, 3, "Ann"], [2, 2, 3, "Bo"]]));
    mp_ut_ok(global.mp_host_lost_t >= 0, "phase 5 starts the host-lost clock");
    mp_ut_deliver(mp_ut_lobby_bytes(2, 4, 2, 3, [[1, 1, 3, "Ann"], [2, 2, 3, "Bo"]]));
    mp_ut_eq(global.mp_host_lost_t, -1, "the host is back");
    // a member going offline closes that member's mirrored dialogue / pending announcements
    array_push(global.mp_dlg_pending, { key: "k", from: 1, pages: [], due: 0, expire: 0, rm: room, inter: 0 });
    mp_ut_deliver(mp_ut_lobby_bytes(2, 4, 2, 3, [[1, 1, 1, "Ann"], [2, 2, 3, "Bo"]]));
    mp_ut_eq(array_length(global.mp_dlg_pending), 0, "an announcement of a player who went offline is dropped");
    // friends (chapter side parses the 0.8 layout with a status byte)
    b = buffer_create(32, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0x85); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_string, "11"); buffer_write(b, buffer_string, "Ann"); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_string, "22"); buffer_write(b, buffer_string, "Bo"); buffer_write(b, buffer_u8, 0);
    mp_ut_deliver(b);
    mp_ut_eq(array_length(global.mp_friends), 2, "friend count");
    mp_ut_eq([global.mp_friends[1].id, global.mp_friends[1].name, global.mp_friends[1].status], ["22", "Bo", 0], "second friend read after the first one's status byte");
    // game message dispatch: a toast from the host is shown, one from a guest is not
    b = mp_ut_in(3, 36); buffer_write(b, buffer_string, "from a guest"); mp_ut_deliver(b);
    mp_ut_ok(global.mp_toast != "from a guest", "toast (type 36) from a guest is ignored");
    b = mp_ut_in(1, 36); buffer_write(b, buffer_string, "from the host"); mp_ut_deliver(b);
    mp_ut_eq(global.mp_toast, "from the host", "toast (type 36) from the host is shown");
    // peer events
    b = buffer_create(4, buffer_grow, 1); buffer_write(b, buffer_u8, 0x87); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 0);
    mp_ut_deliver(b);
    mp_ut_eq(global.mp_toast, "Ann left", "peer left toast");
    // personal settings from the sidecar
    b = buffer_create(32, buffer_grow, 1); buffer_write(b, buffer_u8, 0x88); buffer_write(b, buffer_string, "{\"hud_alpha\":0.5}");
    mp_ut_deliver(b);
    mp_ut_eq(global.mp_prefs.hud_alpha, 0.5, "0x88 delivers personal settings");
    // session end when the lobby is no longer started
    mp_ut_deliver(mp_ut_lobby_bytes(0, 0, 0, 0, []));
    mp_ut_eq(mp_active(), false, "role 0: session over");
    mp_ut_eq(global.mp_local_id, 0, "role 0 clears our player id");
}

function mp_ut_core_link_out()
{
    mp_lobby_config(2, -1, 30, 6, 5, "File 1");
    var c = mp_ut_link(0x09);
    mp_ut_eq(array_length(c), 1, "config command sent once");
    var b = c[0];
    mp_ut_eq(mp_ut_rd(b, [buffer_u8, buffer_s8, buffer_u8, buffer_u8, buffer_u8]), [2, -1, 30, 6, 5], "config: chapter, slot, char mask, party mask, permissions");
    mp_ut_eq(buffer_read(b, buffer_string), "File 1", "config: label");
    mp_ut_clear();
    mp_lobby_pick(3); mp_lobby_ready(1); mp_lobby_start(); mp_lobby_join("123");
    mp_ut_eq([mp_ut_cap_hex(0), mp_ut_cap_hex(1), mp_ut_cap_hex(2), mp_ut_cap_hex(3)], ["0803", "0501", "0a", "0431323300"], "pick / ready / start / join bytes");
    mp_ut_clear();
    b = mp_msg_begin(36); buffer_write(b, buffer_string, "hi"); mp_msg_send(1, 255);
    mp_ut_eq(mp_ut_cap_hex(0), "0c01ff24686900", "game message: op, reliable, target, type, payload");
    // local player state (20 Hz from a 30 fps game)
    mp_ut_session(2, 2, [[1, 1, true], [2, 1, true]]);
    global.mp_send_accum = 0;
    mp_send_local_state();
    mp_ut_eq(array_length(mp_ut_link(0x02)), 0, "state: not on every frame (20 Hz)");
    mp_send_local_state();
    var st = mp_ut_link(0x02);
    mp_ut_eq(array_length(st), 1, "state: sent on the second frame");
    if (array_length(st) > 0)
    {
        b = st[0];
        var st5 = mp_ut_rd(b, [buffer_f32, buffer_f32, buffer_u16, buffer_u8, buffer_u8]);
        var vis = st5[4];
        mp_ut_eq([st5[0], st5[1], st5[2]], [obj_mainchara.x, obj_mainchara.y, room], "state: position and room");
        mp_ut_eq(vis, (obj_mainchara.visible && obj_mainchara.image_alpha > 0) ? 1 : 0, "state: visibility of the Kris player");
        mp_ut_eq(buffer_get_size(b), 1 + 4 + 4 + 2 + 1 + 1 + 2 + 4 + 4 + 4 + 2, "state: size matches the sidecar's GState reader");
    }
    // a Susie player standing in for Kris while watching is invisible to the others (phantom Kris)
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_spec = true;
    global.mp_send_accum = 1.5;
    mp_send_local_state();
    st = mp_ut_link(0x02);
    if (array_length(st) > 0) { b = st[0]; buffer_seek(b, buffer_seek_start, 1 + 4 + 4 + 2 + 1); mp_ut_eq(buffer_read(b, buffer_u8), 0, "watching stand-in is sent invisible (no phantom Kris)"); }
    else mp_ut_ok(false, "watching stand-in state sent");
    global.mp_spec = false;
}

function mp_ut_core_errors()
{
    if (variable_global_exists("mp_errors")) ds_map_clear(global.mp_errors);
    mp_error("unit", "boom");
    mp_error("unit", "boom");
    mp_error("unit", "other");
    mp_ut_eq(ds_map_size(global.mp_errors), 2, "the same error is logged once per place and message");
    mp_toast_show("hello");
    mp_ut_eq([global.mp_toast, global.mp_toast_timer], ["hello", 120], "toast shown for 4 s");
}

/// The bytes both sides must agree on (tests/contracts/local_protocol.json, also checked by the C# tests).
function mp_ut_contract()
{
    var f = global.mp_ut_fix;
    if (is_undefined(f)) { mp_ut_ok(false, "fixtures were passed in (DELTACOOP_UNIT_FIX)"); exit; }
    // sidecar -> game: lobby
    var b = mp_ut_buf_of_hex(f.lobby.hex);
    buffer_seek(b, buffer_seek_end, 0);
    mp_link_on_data(b, buffer_get_size(b));
    buffer_delete(b);
    var l = global.mp_lobby, x_ = f.lobby.expect;
    mp_ut_eq([l.id, l.role, l.phase, l.self, l.chapter, l.slot, l.charmask, l.partymask], [x_.id, x_.role, x_.phase, x_.self, x_.chapter, x_.slot, x_.charmask, x_.partymask], "lobby fixture: header fields");
    mp_ut_eq([l.kris_equip, l.started, l.options, l.nonce, l.label, l.status, l.backend], [x_.kris_equip, x_.started, x_.options, x_.nonce, x_.label, x_.status, x_.backend], "lobby fixture: flags and texts");
    mp_ut_eq(array_length(l.members), array_length(x_.members), "lobby fixture: member count");
    for (var i = 0; i < min(array_length(l.members), array_length(x_.members)); i++)
        mp_ut_eq([l.members[i].pid, l.members[i].char, l.members[i].ready, l.members[i].online, l.members[i].name],
                 [x_.members[i].pid, x_.members[i].char, x_.members[i].ready, x_.members[i].online, x_.members[i].name], "lobby fixture: member " + string(i));
    // sidecar -> game: friends
    b = mp_ut_buf_of_hex(f.friends.hex);
    mp_link_on_data(b, buffer_get_size(b));
    buffer_delete(b);
    mp_ut_eq(array_length(global.mp_friends), array_length(f.friends.expect), "friends fixture: count");
    for (var i = 0; i < min(array_length(global.mp_friends), array_length(f.friends.expect)); i++)
        mp_ut_eq([global.mp_friends[i].id, global.mp_friends[i].name, global.mp_friends[i].status], f.friends.expect[i], "friends fixture: friend " + string(i));
    // sidecar -> game: a game message from the host (toast)
    b = mp_ut_buf_of_hex(f.gamemsg_in.hex);
    mp_link_on_data(b, buffer_get_size(b));
    buffer_delete(b);
    mp_ut_eq(global.mp_toast, f.gamemsg_in.expect, "game message fixture: delivered through the dispatch");
    // game -> sidecar
    mp_ut_clear();
    var a = f.config.args;
    mp_lobby_config(a[0], a[1], a[2], a[3], a[4], a[5]);
    mp_ut_eq(mp_ut_cap_hex(0), f.config.hex, "config fixture: the game writes the bytes the sidecar reads");
    mp_ut_clear();
    b = mp_msg_begin(f.gamemsg_out.type); buffer_write(b, buffer_string, f.gamemsg_out.text); mp_msg_send(f.gamemsg_out.reliable, f.gamemsg_out.target);
    mp_ut_eq(mp_ut_cap_hex(0), f.gamemsg_out.hex, "game message fixture: header + payload bytes");
    mp_ut_clear();
    mp_lobby_pick(f.pick.char);
    mp_ut_eq(mp_ut_cap_hex(0), f.pick.hex, "pick fixture");
}

// ================================================================ coop

function mp_ut_coop_prefs()
{
    mp_prefs_receive("{\"soul_alpha\":0.01,\"hud_alpha\":5,\"names\":7,\"markers\":0,\"afk_seconds\":3,\"bogus\":1}");
    var p = global.mp_prefs;
    mp_ut_eq([p.soul_alpha, p.hud_alpha, p.names, p.markers, p.afk_seconds], [0.15, 1, 1, 0, 15], "values are clamped to playable ranges");
    mp_ut_ok(!variable_struct_exists(p, "bogus"), "unknown keys are not taken over");
    mp_prefs_receive("{\"hud\":\"yes\"}");
    mp_ut_eq(p.hud, 1, "a non-number value is ignored");
    mp_prefs_receive("not json");
    mp_ut_eq(p.hud, 1, "broken JSON is ignored");
    mp_prefs_receive("[1,2]");
    mp_ut_eq(p.soul_alpha, 0.15, "a JSON array is ignored");
    p.afk_seconds = 1000; mp_prefs_changed();
    mp_ut_eq(p.afk_seconds, 600, "AFK time capped at 10 minutes");
    mp_ut_eq(global.mp_prefs_dirty, 45, "a change is saved 1.5 s later");
    for (var i = 0; i < 44; i++) mp_prefs_tick();
    mp_ut_eq(array_length(mp_ut_link(0x0E)), 0, "not saved before the delay");
    mp_prefs_tick();
    var sv = mp_ut_link(0x0E);
    mp_ut_eq(array_length(sv), 1, "saved once after the delay");
    if (array_length(sv) > 0) mp_ut_eq(json_parse(buffer_read(sv[0], buffer_string)).afk_seconds, 600, "the saved JSON holds the settings");
}

function mp_ut_coop_status()
{
    var bits = [MP_ST_DIALOG(), MP_ST_BATTLE(), MP_ST_MENU(), MP_ST_INTERACT(), MP_ST_EXIT(), MP_ST_EXITOK(), MP_ST_AFK(), MP_ST_READY(), MP_ST_VOTE(), MP_ST_SPECTATE(), MP_ST_EVENT()];
    var all_ = 0, distinct = true;
    for (var i = 0; i < array_length(bits); i++) { if (all_ & bits[i]) distinct = false; all_ |= bits[i]; }
    mp_ut_ok(distinct && all_ < 65536, "status bits are distinct and fit the u16 on the wire");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, false]]);
    var s = mp_pst_get(2);
    mp_ut_eq([s.rm, s.flags], [-1, 0], "unknown player status defaults");
    mp_ut_eq(mp_status_text(3), "disconnected", "offline player");
    mp_ut_eq(mp_status_text(9), "", "not a member");
    mp_ut_eq(mp_status_text(2), "connecting...", "no position yet");
    var b = mp_ut_pb();
    buffer_write(b, buffer_u16, MP_ST_INTERACT()); buffer_write(b, buffer_string, "bench"); buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 2); buffer_write(b, buffer_u16, room);
    mp_status_on_msg(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([s.flags, s.obj, s.srm], [MP_ST_INTERACT(), "bench", room], "status message read");
    mp_ut_eq(mp_status_text(2), "checking bench", "checking an object");
    // each line adds a more important status on top of the ones before
    var order = [[MP_ST_MENU(), "in the menu"], [MP_ST_DIALOG(), "in dialogue"], [MP_ST_INTERACT(), "checking bench"], [MP_ST_EXIT(), "at the exit"],
                 [MP_ST_EXITOK(), "ready to go"], [MP_ST_BATTLE(), "in battle"], [MP_ST_EVENT(), "in a scene"], [MP_ST_AFK(), "AFK"], [MP_ST_SPECTATE(), "watching (joins later)"]];
    var f = 0;
    for (var i = 0; i < array_length(order); i++)
    {
        f |= order[i][0];
        s.flags = f;
        mp_ut_eq(mp_status_text(2), order[i][1], "status priority: " + order[i][1]);
    }
    s.flags = 0;
    mp_pst_position(2, obj_mainchara.x + 10, obj_mainchara.y, room);
    var k = (global.darkzone == 1) ? 2 : 1;
    mp_ut_eq(mp_status_text(2), "nearby", "same room, close by");
    mp_pst_position(2, obj_mainchara.x + 120 * k, obj_mainchara.y, room);
    mp_ut_eq(mp_status_text(2), "close", "same room, some way off");
    mp_pst_position(2, obj_mainchara.x + 400 * k, obj_mainchara.y, room);
    mp_ut_eq(mp_status_text(2), "far away", "same room, far");
    mp_pst_position(2, 0, 0, room + 1);
    mp_ut_eq(mp_status_text(2), "in another room", "another room");
    // own status: AFK after the personal time without input, sent only on change
    global.mp_last_input = global.mp_frames - global.mp_prefs.afk_seconds * 30 - 5;
    mp_ut_ok((mp_status_compute() & MP_ST_AFK()) != 0, "AFK after the time without input");
    global.mp_last_input = global.mp_frames;
    mp_ut_ok((mp_status_compute() & MP_ST_AFK()) == 0, "not AFK right after input");
    global.mp_ex_near = true; global.mp_vote_mine = 1;
    var fl = mp_status_compute();
    mp_ut_ok((fl & MP_ST_EXIT()) && (fl & MP_ST_VOTE()), "exit and vote bits from the other systems");
    global.mp_ex_near = false; global.mp_vote_mine = -1;
    mp_ut_clear();
    mp_status_step(); mp_status_step();
    mp_ut_eq(array_length(mp_ut_msgs(10)), 1, "status sent once while unchanged");
    mp_status_resend(); mp_status_step();
    mp_ut_eq(array_length(mp_ut_msgs(10)), 2, "a (re)joining player makes us send it again");
    mp_ut_ok(mp_char_color(1) != mp_char_color(2) && mp_char_color(2) != mp_char_color(3) && mp_char_color(3) != mp_char_color(4), "party colours differ");
    mp_ut_eq(mp_soul_color(1), c_red, "Kris's soul is red");
    mp_ut_eq(mp_pretty_object(obj_mainchara), "mainchara", "object names are shown without obj_ and underscores");
}

function mp_ut_coop_replay()
{
    mp_ut_eq(mp_interact_personal(noone), false, "no instance is not personal");
    mp_ut_eq(mp_interact_personal(obj_mainchara.id), false, "the player object is not personal");
    var sp = asset_get_index("obj_savepoint");
    if (sp >= 0)
    {
        var inst = instance_create_depth(-500, -500, 0, sp);
        mp_ut_eq(mp_interact_personal(inst), true, "a save point is personal (never a party scene)");
        with (inst) instance_destroy();
    }
    else mp_ut_ok(false, "obj_savepoint exists in this chapter");
    mp_ut_eq(mp_replay_allowed(noone), false, "replay: nothing to replay without an instance");
    var t = mp_ut_door(100, 100);
    mp_ut_eq(mp_replay_allowed(t), false, "replay: objects are not replayed unless allowed");
    mp_replay_allow("obj_mp_remote");
    mp_ut_eq(mp_replay_allowed(t), true, "replay: allowed after mp_replay_allow");
    var dust = false;
    for (var i = 0; i < array_length(global.mp_replay_objs); i++) if (global.mp_replay_objs[i] == "obj_dustpile") dust = true;
    mp_ut_ok(dust, "the dust pile is allowed by default (playtest 2026-11-18)");
    // checking an allowed object in a session tells the others
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_on_interact_do(t);
    var m = mp_ut_msgs(50);
    mp_ut_eq(array_length(m), 1, "replay message sent");
    if (array_length(m) > 0)
    {
        var b = m[0].b;
        mp_ut_eq(mp_ut_rd(b, [buffer_string, buffer_u16, buffer_f32, buffer_f32]), ["obj_mp_remote", room, 100, 100], "replay message: object, room, position");
        mp_ut_eq([m[0].rel, m[0].target], [1, 0], "replay message: reliable, to everyone");
    }
    mp_ut_eq(global.mp_interact_inst, t, "the checked object is remembered");
    mp_ut_clear();
    global.mp_replaying_now = true; mp_on_interact_do(t); global.mp_replaying_now = false;
    mp_ut_eq(array_length(mp_ut_msgs(50)), 0, "a replayed check is not sent on again");
    // receiving: same object at the same place runs; elsewhere / too old is dropped; busy waits
    var b2 = mp_ut_pb(); buffer_write(b2, buffer_string, "obj_mp_remote"); buffer_write(b2, buffer_u16, room); buffer_write(b2, buffer_f32, 100.5); buffer_write(b2, buffer_f32, 100);
    mp_replay_on(2, mp_ut_go(b2));
    global.interact = 1;
    mp_replay_step();
    mp_ut_eq(array_length(global.mp_replay_queue), 1, "a replay waits while the player is busy");
    global.interact = 0;
    mp_replay_step();
    mp_ut_eq(array_length(global.mp_replay_queue), 0, "the replay ran once the player was free");
    mp_ut_ok(global.mp_replay_quiet > global.mp_frames, "a replayed check is never taken for a party scene");
    array_push(global.mp_replay_queue, { obj: "obj_mp_remote", rm: room + 1, x: 100, y: 100, from: 2, t: current_time });
    array_push(global.mp_replay_queue, { obj: "obj_mp_remote", rm: room, x: 100, y: 100, from: 2, t: current_time - 11000 });
    array_push(global.mp_replay_queue, { obj: "obj_mp_remote", rm: room, x: 300, y: 100, from: 2, t: current_time });
    mp_replay_step();
    mp_ut_eq(array_length(global.mp_replay_queue), 0, "other room, too old and not found here are all dropped");
    buffer_delete(b2);
}

function mp_ut_coop_gate()
{
    global.mp_menu_open = true;
    global.input_pressed[4] = 1; global.input_held[0] = 1;
    mp_input_gate();
    mp_ut_eq([global.input_pressed[4], global.input_held[0]], [0, 0], "the F2 panel takes every key from the game");
    global.mp_menu_open = false;
    global.input_pressed[4] = 1;
    mp_input_gate();
    mp_ut_eq([global.input_pressed[4], global.mp_raw_z], [1, true], "no session: input untouched, raw Z noted");
    global.input_pressed[4] = 0;
    global.mp_last_input = -1;
    global.input_held[2] = 1;
    mp_note_activity();
    mp_ut_eq(global.mp_last_input, global.mp_frames, "a held key counts as activity");
    global.input_held[2] = 0;
}

// ================================================================ world

function mp_ut_world_values()
{
    mp_ut_eq([mp_neq(1, 1), mp_neq(1, 2), mp_neq("a", "a"), mp_neq("a", 1), mp_neq(undefined, undefined), mp_neq(undefined, 0), mp_neq([1], [2])],
             [false, true, false, true, false, true, false], "mp_neq");
    var a = [1, 2, 3], c = mp_copy1(a);
    c[0] = 9;
    mp_ut_eq([a[0], c[0], array_length(c)], [1, 9, 3], "mp_copy1 is an independent copy");
    var b = mp_ut_pb();
    mp_w_val(b, 3.5); mp_w_val(b, "txt"); mp_w_val(b, true); mp_w_val(b, undefined); mp_w_val(b, int64(123456789));
    mp_ut_go(b);
    mp_ut_eq(mp_ut_rd(b, [-1, -1, -1, -1]), [3.5, "txt", 1, 0], "values on the wire: real, string, bool, undefined");
    mp_ut_ok(is_real(mp_r_val(b)), "an int64 comes back as a real");
    buffer_delete(b);
    mp_ut_eq([mp_world_family("weapon"), mp_world_family("charweapon"), mp_world_family("armor"), mp_world_family("chararmor2"), mp_world_family("item"), mp_world_family("gold")], [0, 0, 1, 1, 2, 2], "item families");
    mp_ut_eq([mp_world_is_bag("item"), mp_world_is_bag("gold"), mp_world_is_bag("charweapon")], [true, false, false], "inventory bags");
    mp_ut_eq(global.mp_track[global.mp_flag_id].name, "flag", "flags are tracked last");
    var n = array_length(global.mp_track);
    mp_shared_track("mp_ut_extra", 0);
    mp_ut_eq([array_length(global.mp_track), global.mp_track[global.mp_flag_id].name, global.mp_track[n - 1].name], [n + 1, "flag", "mp_ut_extra"], "mp_shared_track keeps flag last");
    mp_ut_eq(global.mp_track[global.mp_plot_id].name, "plot", "plot id");
    mp_ut_eq(global.mp_track[global.mp_char_id].name, "char", "party id");
}

function mp_ut_tid(name)
{
    for (var i = 0; i < array_length(global.mp_track); i++) if (global.mp_track[i].name == name) return i;
    return -1;
}

function mp_ut_world_flush()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_world_reshadow();
    mp_world_scan_all();
    mp_ut_eq(array_length(global.mp_out), 0, "no change right after taking the shadow");
    global.gold += 5;
    mp_world_scan_all();
    mp_ut_eq(array_length(global.mp_out), 1, "one changed value found");
    mp_ut_eq([global.mp_out[0][0], global.mp_out[0][3], global.mp_out[0][4]], [mp_ut_tid("gold"), global.gold, global.gold - 5], "change: id, new value, old value");
    mp_world_flush();
    var m = mp_ut_msgs(1);
    mp_ut_eq(array_length(m), 1, "host: one SET message");
    if (array_length(m) > 0)
    {
        var b = m[0].b;
        var hv = mp_ut_rd(b, [buffer_u8, buffer_u8, buffer_u8]);
        mp_ut_eq([m[0].target, hv[0], hv[1], hv[2]], [0, 0, 1, mp_ut_tid("gold")], "host: plain values to everyone");
    }
    // a guest sends money and items as compare-and-swap batches per family, plain values as plain
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_world_reshadow();
    global.gold += 1; global.plot += 1;
    global.item[0] += 1; global.weapon[0] += 1; global.chararmor1[0] += 1;
    mp_world_scan_all();
    mp_world_flush();
    m = mp_ut_msgs(1);
    var plain = 0, cas = 0, to_host = true;
    for (var i = 0; i < array_length(m); i++)
    {
        var fl = buffer_read(m[i].b, buffer_u8);
        if (fl & 1) cas++; else plain++;
        if (m[i].target != 255) to_host = false;
    }
    mp_ut_eq([plain, cas], [1, 3], "guest: plot plain, items+money / weapons / armour as three batches");
    mp_ut_ok(to_host, "guest changes go to the host");
    // a copy of someone else's scene never reports results
    mp_ut_clear();
    global.mp_ev_local = true; global.mp_ev = { id: 1, phase: 1, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.gold += 1;
    mp_world_scan_all(); mp_world_flush();
    mp_ut_eq(array_length(mp_ut_msgs(1)), 0, "our copy of the host's scene reports nothing");
    global.mp_ev_local = false;
}

function mp_ut_world_rules()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.plot = 50;
    mp_ut_eq(mp_world_allow(2, global.mp_plot_id, 0, 0, 40), false, "the story never moves backwards");
    mp_ut_eq(mp_world_allow(2, global.mp_plot_id, 0, 0, 60), true, "the story moves forwards");
    mp_shared_filter(function(from, name, i, j, val) { return !(name == "gold" && val > 99999); });
    mp_ut_eq(mp_world_allow(2, mp_ut_tid("gold"), 0, 0, 100000), false, "a mod filter can veto a change");
    mp_ut_eq(mp_world_allow(2, mp_ut_tid("gold"), 0, 0, 10), true, "the filter lets others through");
    // host receives a SET: applies what is allowed, broadcasts the truth for what is not
    global.mp_out = [];
    var b = mp_ut_pb();
    buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_u8, global.mp_plot_id); buffer_write(b, buffer_u16, 0); buffer_write(b, buffer_u8, 0); mp_w_val(b, 10);
    buffer_write(b, buffer_u8, global.mp_flag_id); buffer_write(b, buffer_u16, 500); buffer_write(b, buffer_u8, 0); mp_w_val(b, 7);
    mp_world_on_set(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([global.plot, global.flag[500]], [50, 7], "host: refused plot rewind, applied the flag");
    mp_ut_eq(array_length(global.mp_out), 2, "host: both values are broadcast back");
    mp_ut_eq(global.mp_out[0][3], 50, "host: the refused value is sent as the true one");
    // client: only the host's SET counts
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    global.mp_out = [];
    b = mp_ut_pb(); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 1);
    buffer_write(b, buffer_u8, global.mp_flag_id); buffer_write(b, buffer_u16, 500); buffer_write(b, buffer_u8, 0); mp_w_val(b, 11);
    mp_world_on_set(3, mp_ut_go(b));
    mp_ut_eq(global.flag[500], 7, "client: a SET from another guest is ignored");
    mp_world_on_set(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.flag[500], 11, "client: the host's SET is applied");
    mp_ut_eq(global.mp_shadow[global.mp_flag_id][500], 11, "client: applied into the shadow too (no echo back)");
    mp_ut_eq(array_length(global.mp_out), 0, "client: nothing queued to send");
    // an unknown track id is skipped, the rest still read
    b = mp_ut_pb(); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_u8, 250); buffer_write(b, buffer_u16, 0); buffer_write(b, buffer_u8, 0); mp_w_val(b, 1);
    buffer_write(b, buffer_u8, global.mp_flag_id); buffer_write(b, buffer_u16, 500); buffer_write(b, buffer_u8, 0); mp_w_val(b, 12);
    mp_world_on_set(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.flag[500], 12, "an unknown id (different mod build) does not break the rest");
}

function mp_ut_cas_msg(rows)
{
    var b = mp_ut_pb();
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, array_length(rows));
    for (var i = 0; i < array_length(rows); i++)
    {
        buffer_write(b, buffer_u8, mp_ut_tid(rows[i][0])); buffer_write(b, buffer_u16, rows[i][1]); buffer_write(b, buffer_u8, 0);
        mp_w_val(b, rows[i][2]); mp_w_val(b, rows[i][3]);
    }
    return mp_ut_go(b);
}

function mp_ut_world_cas()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.gold = 100;
    for (var i = 0; i < array_length(global.item); i++) global.item[i] = 0;
    global.mp_out = [];
    var b = mp_ut_cas_msg([["gold", 0, 80, 100], ["item", 0, 4, 0]]);
    mp_world_on_set(2, b); buffer_delete(b);
    mp_ut_eq([global.gold, global.item[0]], [80, 4], "a batch whose old values still hold is applied");
    mp_ut_eq(array_length(global.mp_out), 2, "and the outcome is broadcast");
    // somebody spent the money first: the whole batch is refused (the item is not given either)
    global.mp_out = []; mp_ut_clear();
    b = mp_ut_cas_msg([["gold", 0, 50, 100], ["item", 1, 6, 0]]);
    mp_world_on_set(2, b); buffer_delete(b);
    mp_ut_eq([global.gold, global.item[1]], [80, 0], "a stale batch is refused as a whole");
    var t = mp_ut_msgs(36);
    mp_ut_eq(array_length(t), 1, "the sender is told");
    if (array_length(t) > 0) mp_ut_eq(t[0].target, 2, "the toast goes to the sender only");
    // two pick-ups into the same free slot: the second goes to the next free slot
    global.mp_out = [];
    b = mp_ut_cas_msg([["item", 0, 9, 0]]);
    mp_world_on_set(2, b); buffer_delete(b);
    mp_ut_eq([global.item[0], global.item[1]], [4, 9], "a new item lands in the next free slot");
    var both = false;
    for (var i = 0; i < array_length(global.mp_out); i++) if (global.mp_out[i][1] == 0) both = true;
    mp_ut_ok(both && array_length(global.mp_out) == 2, "both the slot the sender wrote and the slot used are reported");
    // already so (a duplicate of an applied batch) is fine
    global.mp_out = [];
    b = mp_ut_cas_msg([["gold", 0, 80, 100]]);
    mp_world_on_set(2, b); buffer_delete(b);
    mp_ut_eq(global.gold, 80, "a repeated batch changes nothing");
    // a client reads a CAS batch but never applies it
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    b = mp_ut_cas_msg([["gold", 0, 1, 80]]);
    mp_world_on_set(1, b); buffer_delete(b);
    mp_ut_eq(global.gold, 80, "only the host judges a batch");
}

function mp_ut_world_snapshot()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.gold = 321; global.plot = 42; global.flag[500] = 5; global.flag[501] = 0; global.item[2] = 7;
    mp_world_send_snapshot(2);
    var m = mp_ut_msgs(2);
    mp_ut_eq(array_length(m), 1, "host sends one snapshot");
    if (array_length(m) == 0) exit;
    mp_ut_eq([m[0].target, m[0].rel], [2, 1], "snapshot goes reliably to the joining player only");
    // the guest receives it
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_world_ready = false;
    global.gold = 0; global.plot = 0; global.flag[500] = 0; global.flag[501] = 3; global.item[2] = 0;
    var b = m[0].b;
    var at = buffer_tell(b);
    mp_world_on_snapshot(3, b);
    mp_ut_eq(global.mp_world_ready, false, "a snapshot from a guest is ignored");
    buffer_seek(b, buffer_seek_start, at);
    mp_world_on_snapshot(1, b);
    mp_ut_eq([global.gold, global.plot, global.flag[500], global.flag[501], global.item[2]], [321, 42, 5, 0, 7], "the host's world is taken over (sparse flags clear the rest)");
    mp_ut_eq(global.mp_world_ready, true, "the world is ready");
    mp_world_scan_all();
    mp_ut_eq(array_length(global.mp_out), 0, "a snapshot is the agreed state: nothing to send back");
    // a different mod build (other number of tracked values) is refused
    global.gold = 1;
    var bad = mp_ut_pb();
    buffer_write(bad, buffer_u16, room); buffer_write(bad, buffer_f32, 0); buffer_write(bad, buffer_f32, 0);
    buffer_write(bad, buffer_u8, 0); buffer_write(bad, buffer_u8, 0); buffer_write(bad, buffer_u8, 3);
    mp_world_on_snapshot(1, mp_ut_go(bad)); buffer_delete(bad);
    mp_ut_eq(global.gold, 1, "a snapshot with another layout changes nothing");
}

function mp_ut_room_msg(rm)
{
    var b = mp_ut_pb();
    buffer_write(b, buffer_u16, rm); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u8, 1);
    buffer_write(b, buffer_f32, 40); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_u8, 1);
    return mp_ut_go(b);
}

function mp_ut_world_room()
{
    var nxt = room_next(room);
    if (nxt < 0) nxt = room_previous(room);
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    var b = mp_ut_room_msg(nxt);
    mp_world_on_room(3, b);
    mp_ut_ok(is_undefined(global.mp_follow), "client: a room change from another guest is not followed");
    mp_world_on_room(1, mp_ut_go(b));
    mp_ut_ok(!is_undefined(global.mp_follow) && global.mp_follow.rm == nxt && global.mp_follow.from == 1, "client: follows the host's room change");
    global.mp_follow = undefined;
    mp_world_on_room(1, mp_ut_go(mp_ut_room_msg(room)));
    mp_ut_ok(is_undefined(global.mp_follow), "already in that room: nothing to follow");
    mp_world_on_room(1, mp_ut_go(mp_ut_room_msg(65000)));
    mp_ut_ok(is_undefined(global.mp_follow), "an unknown room is ignored");
    buffer_delete(b);
    // host: forwards a guest's room change to the nxt guests (not back to the sender)
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true], [4, 4, false]]);
    b = mp_ut_room_msg(nxt);
    mp_world_on_room(2, b); buffer_delete(b);
    var m = mp_ut_msgs(4);
    mp_ut_eq(array_length(m), 1, "host: one forward");
    if (array_length(m) > 0) mp_ut_eq([m[0].target, buffer_read(m[0].b, buffer_u16)], [3, nxt], "host: forwarded to the nxt online guest");
    mp_ut_ok(!is_undefined(global.mp_follow), "host: follows too");
    global.mp_follow = undefined;
    mp_ut_eq(mp_follow_blocked(), false, "nothing blocks a follow here");
    global.mp_ev_local = true;
    mp_ut_eq(mp_follow_blocked(), true, "a scene playing here blocks a follow");
    global.mp_ev_local = false;
}

function mp_ut_world_perm()
{
    global.char = [1, 2, 3];
    mp_ut_eq(mp_equip_slots(), [0, 1, 2], "no session: every party member");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_equip_slots(), [1], "a guest equips only their own character");
    mp_ut_eq(mp_can_equip_do(), true, "so the menu opens");
    global.char = [1, 0, 3];
    mp_ut_eq(mp_can_equip_do(), false, "own character not in the party: nothing to equip");
    global.char = [1, 2, 3];
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_equip_slots(), [0], "Kris without the option: only Kris");
    global.mp_lobby.kris_equip = true;
    mp_ut_eq(mp_equip_slots(), [0, 2], "Kris with the option also equips the unplayed Ralsei");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_save_blocked_do(), true, "a guest never writes a save");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_save_blocked_do(), false, "the host saves");
    mp_ut_fresh();
    global.mp_guest_tainted = true;
    mp_ut_eq(mp_save_blocked_do(), true, "after playing as a guest, saving stays off until a restart");
    global.mp_guest_tainted = false;
    mp_ut_eq(mp_save_blocked_do(), false, "single player saves normally");
}

// ================================================================ exits

function mp_ut_exit_doors()
{
    mp_ut_eq(mp_exit_gated(), false, "no session: exits are not cooperative");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_world_ready = false;
    mp_ut_eq(mp_exit_gated(), false, "not before the world is shared");
    global.mp_world_ready = true;
    mp_ut_eq(mp_exit_gated(), true, "two players online: cooperative");
    global.mp_lobby.members[1].online = false;
    mp_ut_eq(mp_exit_gated(), false, "the other player offline: not cooperative");
    var d1 = mp_ut_door(50, 60), d2 = mp_ut_door(200, 60);
    var dd = mp_door_desc(d1);
    mp_ut_eq([dd.id, dd.obj, dd.x, dd.y], [d1, obj_mp_remote, 50, 60], "door description");
    mp_ut_eq(mp_door_desc(noone).id, noone, "no door");
    var b = mp_ut_pb();
    mp_door_write(b, d2); mp_door_write(b, noone);
    mp_ut_go(b);
    mp_ut_eq(mp_door_read(b), d2, "the same door by id");
    mp_ut_eq(mp_door_read(b), noone, "no door reads as noone");
    buffer_delete(b);
    // a door the game created at run time has another id in the other game: found by object + place
    b = mp_ut_pb();
    buffer_write(b, buffer_s32, 987654); buffer_write(b, buffer_s32, obj_mp_remote); buffer_write(b, buffer_f32, 50.5); buffer_write(b, buffer_f32, 59.6);
    buffer_write(b, buffer_s32, 987654); buffer_write(b, buffer_s32, obj_mp_remote); buffer_write(b, buffer_f32, 55); buffer_write(b, buffer_f32, 60);
    buffer_write(b, buffer_s32, d2); buffer_write(b, buffer_s32, obj_mp_remote); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_f32, 60);
    buffer_write(b, buffer_s32, 987654); buffer_write(b, buffer_s32, 99999); buffer_write(b, buffer_f32, 50); buffer_write(b, buffer_f32, 60);
    mp_ut_go(b);
    mp_ut_eq(mp_door_read(b), d1, "another id: the same object at the same place (playtest 2026-11-18 classroom door)");
    mp_ut_eq(mp_door_read(b), noone, "another id and 5 px away: not that door");
    mp_ut_eq(mp_door_read(b), d1, "our id names another door now: matched by place, not by id");
    mp_ut_eq(mp_door_read(b), noone, "an object this game does not have");
    buffer_delete(b);
}

function mp_ut_exit_host()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var d1 = mp_ut_door(50, 60);
    mp_exit_host_report(2, d1, noone, room, 1, 0);
    var h = global.mp_ex_h;
    mp_ut_ok(!is_undefined(h) && h.door == d1 && h.init == 2, "a guest walking into an exit proposes it");
    mp_exit_host_step();
    mp_ut_eq(global.mp_ex.phase, 1, "phase 1: the others are on their way");
    var m = mp_ut_msgs(17);
    mp_ut_eq(array_length(m), 1, "the state is broadcast");
    mp_exit_host_step();
    mp_ut_eq(array_length(mp_ut_msgs(17)), 1, "and only when it changes");
    // the host arrives: after 10 frames together, GO (no confirmation press)
    mp_exit_host_report(1, noone, d1, room, true, false);
    for (var i = 0; i < 9; i++) mp_exit_host_step();
    mp_ut_ok(!is_undefined(global.mp_ex_h) && global.mp_ex.phase == 2, "9 frames together: still gathering (phase 2)");
    mp_exit_host_step();
    mp_ut_ok(is_undefined(global.mp_ex_h), "10 frames together: the proposal is done");
    mp_ut_eq(global.mp_ex.phase, 3, "phase 3 (GO) broadcast and applied by the host");
    mp_ut_eq(global.mp_ex_go_door, d1, "the host goes through that door itself");
    mp_ut_eq(global.mp_ex_transit, true, "a door transit is under way (the host announces its next room)");
    global.mp_ex_transit = false;
    // a GO seen twice is executed once
    var e = { phase: 3, door: d1, rm: room, init: 2, nonce: global.mp_ex.nonce, members: [] };
    global.mp_ex_go_door = noone;
    mp_exit_go(e);
    mp_ut_eq(global.mp_ex_go_door, noone, "the same GO again does nothing");
    // GO for another room: we follow the host instead of going through
    global.mp_ex_seen_go = -1;
    mp_exit_go({ phase: 3, door: d1, rm: room + 1, init: 2, nonce: 77, members: [] });
    mp_ut_eq(global.mp_ex_go_door, noone, "GO for another room is not executed here");
    global.mp_ex_transit = false;
    // nobody at the door for 1.5 s: dropped
    mp_exit_host_report(2, d1, noone, room, 1, 0);
    mp_exit_host_report(2, noone, d1, room, false, false);
    for (var i = 0; i < 46; i++) mp_exit_host_step();
    mp_ut_ok(is_undefined(global.mp_ex_h), "a proposal nobody stands at is dropped");
    // a watching player (character not in the story yet) is not waited for
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_pst_get(2).flags = MP_ST_SPECTATE();
    mp_exit_host_report(1, d1, noone, room, 1, 0);
    for (var i = 0; i < 10; i++) mp_exit_host_step();
    mp_ut_ok(is_undefined(global.mp_ex_h) && global.mp_ex.phase == 3, "a watcher does not hold the exit");
    global.mp_ex_transit = false;
    // a report from another room takes that player's presence back
    mp_pst_get(2).flags = 0;
    mp_exit_host_report(1, d1, noone, room, 1, 0);
    mp_exit_host_report(2, noone, d1, room, true, false);
    mp_exit_host_report(2, noone, d1, room + 1, true, false);
    mp_ut_eq(ds_map_find_value(global.mp_ex_h.near, 2), false, "a player in another room is not at the exit");
    // state round trip
    var b = mp_ut_pb();
    mp_exit_write_state(b, 2, global.mp_ex_h);
    mp_exit_read_state(mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([global.mp_ex.phase, global.mp_ex.door, global.mp_ex.init, array_length(global.mp_ex.members)], [2, d1, 1, 2], "exit state: phase, door, proposer, members");
    mp_ut_eq([global.mp_ex.members[0].near, global.mp_ex.members[1].near], [1, 0], "exit state: who is at the exit");
    b = mp_ut_pb(); mp_exit_write_state(b, 0, undefined);
    mp_exit_read_state(mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([global.mp_ex.phase, global.mp_ex.door, array_length(global.mp_ex.members)], [0, noone, 0], "exit state: nothing proposed");
    mp_exit_host_clear();
    // a host that is not in the proposal's room never creates one
    mp_exit_host_report(2, d1, noone, room + 1, 1, 0);
    mp_ut_ok(is_undefined(global.mp_ex_h), "a proposal from another room is not opened by the host");
}

function mp_ut_exit_client()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var d1 = mp_ut_door(50, 60);
    global.mp_ex_want = d1; global.mp_ex_touch = d1;
    mp_exit_step();
    var m = mp_ut_msgs(16);
    mp_ut_eq(array_length(m), 1, "walking into an exit reports it to the host");
    if (array_length(m) > 0)
    {
        mp_ut_eq(m[0].target, 255, "the report goes to the host");
        mp_ut_eq(mp_door_read(m[0].b), d1, "the report names the door");
    }
    mp_ut_clear();
    mp_exit_step();
    mp_ut_eq(array_length(mp_ut_msgs(16)), 1, "the 'no longer at it' report follows once");
    mp_exit_step();
    mp_ut_eq(array_length(mp_ut_msgs(16)), 1, "then nothing while nothing changes");
    // the host feeds the report through the real handler
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    var b = mp_ut_pb();
    mp_door_write(b, d1); mp_door_write(b, noone); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 0);
    mp_exit_on_report(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_ok(!is_undefined(global.mp_ex_h) && global.mp_ex_h.door == d1, "host: the guest's report opens the proposal");
    // walking into a waiting exit keeps the player at its threshold (no walking off the map)
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var ox = obj_mainchara.x, oy = obj_mainchara.y;
    obj_mainchara.xprevious = ox - 6; obj_mainchara.yprevious = oy;
    mp_door_touch_do(d1);
    mp_ut_eq([obj_mainchara.x, global.mp_ex_want], [ox - 6, d1], "the player stays at the threshold and the exit is wanted");
    obj_mainchara.x = ox; obj_mainchara.y = oy;
    mp_exit_room_start();
    mp_ut_eq([global.mp_ex_touch, global.mp_ex_go_door, global.mp_ex_sent], [noone, noone, ""], "room start clears the exit state");
}

function mp_ut_exit_ready()
{
    mp_ut_eq(mp_ready_done("x"), true, "no session: nothing to wait for");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ready_begin("boss", "Boss battle");
    mp_ut_ok(!is_undefined(global.mp_rd_h), "host opens a ready check");
    mp_ready_step();
    mp_ut_eq([global.mp_rd.active, global.mp_rd.key], [1, "boss"], "the check is shown to everyone");
    mp_ut_eq(mp_ready_done("boss"), false, "not done while players are not ready");
    global.mp_rd_mine = true;
    mp_ready_step();
    mp_ut_eq(mp_ready_done("boss"), false, "the host alone is not enough");
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "boss"); buffer_write(b, buffer_u8, 1);
    mp_ready_on_set(2, mp_ut_go(b)); buffer_delete(b);
    mp_ready_step();
    mp_ut_eq(mp_ready_done("boss"), true, "everyone ready: done");
    mp_ut_ok(is_undefined(global.mp_rd_h), "the host closes the check");
    mp_ready_begin("boss", "again");
    mp_ut_ok(is_undefined(global.mp_rd_h), "a passed check is not opened again");
    // client sends its confirmation to the host
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    // (the host's state lists the players it asks: this guest among them)
    global.mp_rd = { active: 1, key: "k2", label: "", members: [{ pid: 1, ready: 0 }, { pid: 2, ready: 0 }], done: 0, nonce: 1 };
    global.mp_rd_mine = false;
    global.input_pressed[4] = 1;
    mp_ready_input();
    mp_ut_eq([global.mp_rd_mine, global.input_pressed[4]], [true, 0], "Z confirms (and is taken from the game)");
    mp_ready_step();
    var m = mp_ut_msgs(18);
    mp_ut_eq(array_length(m), 1, "the confirmation is sent");
    if (array_length(m) > 0) { var rv = mp_ut_rd(m[0].b, [buffer_string, buffer_u8]); mp_ut_eq([m[0].target, rv[0], rv[1]], [255, "k2", 1], "to the host, with the key"); }
    global.input_pressed[5] = 1;
    mp_ready_input();
    mp_ut_eq(global.mp_rd_mine, false, "X takes it back");
}

// ================================================================ dialogue

function mp_ut_adv(from, key, page, kind)
{
    var b = mp_ut_pb(); buffer_write(b, buffer_string, key); buffer_write(b, buffer_u8, page); buffer_write(b, buffer_u8, kind);
    mp_dlg_on_adv(from, mp_ut_go(b)); buffer_delete(b);
}

function mp_ut_dlg_tokens()
{
    mp_ut_eq(mp_dlg_is_auth(), true, "no session: we move our own text");
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true]]);
    mp_ut_eq(mp_dlg_authority(), 2, "the Kris player is the dialogue authority");
    mp_ut_eq(mp_dlg_is_auth(), false, "the host is not when somebody else plays Kris");
    global.mp_lobby.members[1].online = false;
    mp_ut_eq(mp_dlg_authority(), 1, "the Kris player offline: the host decides");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    mp_ut_eq(mp_votes_enabled(), false, "votes off by default");
    global.mp_lobby.options = 1;
    mp_ut_eq(mp_votes_enabled(), true, "votes on with option bit 0");
    mp_ut_adv(3, "k", 0, 0);
    mp_ut_eq(array_length(global.mp_dlg_tokens), 0, "only the authority moves text");
    mp_ut_adv(1, "k", 3, 0);
    mp_ut_eq(array_length(global.mp_dlg_tokens), 1, "a page turn of the authority becomes a token");
    mp_ut_eq(ds_map_find_value(global.mp_dlg_auth_seen, "k"), 4, "the authority has seen the next page");
    mp_ut_adv(1, "k", 1, 0);
    mp_ut_eq(ds_map_find_value(global.mp_dlg_auth_seen, "k"), 4, "an older page turn does not move it back");
    mp_ut_adv(1, "k", 3, 1);
    mp_ut_eq([array_length(global.mp_dlg_tokens), ds_map_find_value(global.mp_dlg_auth_seen, "k")], [3, 4], "a skip is a token but no page turn");
    mp_ut_adv(1, "k", 5, 2);
    mp_ut_eq([array_length(global.mp_dlg_tokens), ds_map_find_value(global.mp_dlg_auth_seen, "k")], [3, 999], "closed while typing: no token, the text is marked closed");
    // one page turn consumes one press; skips of that page go with it
    global.mp_dlg_tokens = [ { key: "k", page: 3, kind: 0, t: current_time }, { key: "k", page: 3, kind: 0, t: current_time },
                             { key: "k", page: 3, kind: 1, t: current_time }, { key: "k", page: 4, kind: 1, t: current_time }, { key: "j", page: 3, kind: 0, t: current_time } ];
    mp_dlg_consume_token("k", 3);
    var t = global.mp_dlg_tokens;
    mp_ut_eq(array_length(t), 3, "one press and the page's skips consumed");
    mp_ut_eq([t[0].page, t[0].kind, t[1].page, t[2].key], [3, 0, 4, "j"], "identical repeated lines keep their own press; other pages and texts untouched");
    mp_dlg_drop_tokens("k", 4);
    mp_ut_eq(array_length(global.mp_dlg_tokens), 2, "drop tokens below a page");
    // token gaps: the authority is past this page
    global.mp_dlg_tokens = [ { key: "k", page: 5, kind: 0, t: 0 }, { key: "j", page: 2, kind: 0, t: 0 } ];
    mp_ut_eq([has_token_gap("k", 3), has_token_gap("k", 5), has_token_gap("j", 1), has_token_gap("z", 0)], [true, false, true, false], "has_token_gap");
    array_push(global.mp_dlg_tokens, { key: "k", page: 3, kind: 0, t: 0 });
    mp_ut_eq(has_token_gap("k", 3), false, "no gap while this page's press is still there");
    // page reports
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "k2"); buffer_write(b, buffer_u8, 6);
    mp_dlg_on_at(1, mp_ut_go(b));
    mp_ut_eq(ds_map_find_value(global.mp_dlg_auth_seen, "k2"), 6, "the authority's page report counts as seen");
    mp_dlg_on_at(3, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(ds_map_find_value(global.mp_dlg_at, 3).page, 6, "any player's page report is kept for the barrier");
    mp_ut_eq(mp_dlg_others_caught_up(), true, "no text waiting: the barrier is open");
    mp_ut_eq(mp_dlg_waiting_page(), "", "no waiting page");
    mp_dlg_send_adv("kk", 2, 1);
    var m = mp_ut_msgs(12);
    mp_ut_eq(array_length(m), 1, "page turn message");
    if (array_length(m) > 0) { var av = mp_ut_rd(m[0].b, [buffer_string, buffer_u8, buffer_u8]); mp_ut_eq([m[0].rel, m[0].target, av[0], av[1], av[2]], [1, 0, "kk", 2, 1], "page turn: reliable to all, key, page, kind"); }
}

function mp_ut_dlg_messages()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    var b = mp_ut_pb();
    buffer_write(b, buffer_string, "key1"); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_s16, 4); buffer_write(b, buffer_s16, 0); buffer_write(b, buffer_s16, 0);
    buffer_write(b, buffer_u16, room); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, "* One/"); buffer_write(b, buffer_string, "* Two/%");
    mp_dlg_on_begin(1, mp_ut_go(b)); buffer_delete(b);
    var p = global.mp_dlg_pending;
    mp_ut_eq(array_length(p), 1, "an announced dialogue waits to become a mirror");
    mp_ut_eq([p[0].key, p[0].pages, p[0].from, p[0].rm], ["key1", ["* One/", "* Two/%"], 1, room], "announcement: key, pages, sender, room");
    mp_ut_eq([ds_map_exists(global.mp_dlg_inter, "key1"), ds_map_exists(global.mp_dlg_auth_has, "key1")], [true, true], "started by checking an object; the authority runs it");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "key1");
    mp_dlg_on_end(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([array_length(global.mp_dlg_pending), ds_map_find_value(global.mp_dlg_auth_seen, "key1")], [0, 999], "the end of a text drops its announcement");
    // choices: the authority's cursor and final pick
    b = mp_ut_pb(); buffer_write(b, buffer_string, "q"); buffer_write(b, buffer_s8, 1); buffer_write(b, buffer_u8, 0);
    mp_dlg_on_choice(3, mp_ut_go(b));
    mp_ut_ok(!ds_map_exists(global.mp_dlg_cursor, "q"), "a guest's cursor is ignored");
    mp_dlg_on_choice(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(ds_map_find_value(global.mp_dlg_cursor, "q"), 1, "the authority's cursor is kept");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "q"); buffer_write(b, buffer_s8, 0); buffer_write(b, buffer_u8, 1);
    mp_dlg_on_choice(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(ds_map_find_value(global.mp_dlg_choice, "q"), 0, "the authority's final pick is applied when our box can take it");
    // a player who left: their announcements go
    array_push(global.mp_dlg_pending, { key: "a", from: 3 }, { key: "b", from: 1 });
    mp_dlg_on_player_left(3);
    mp_ut_eq(array_length(global.mp_dlg_pending), 1, "a departed player's announcement is dropped");
    mp_ut_eq(mp_dlg_personal_now(), false, "nothing was checked: not a personal text");
}

function mp_ut_vote(pid, key, c)
{
    var b = mp_ut_pb(); buffer_write(b, buffer_string, key); buffer_write(b, buffer_s8, c);
    mp_vote_on_cast(pid, mp_ut_go(b)); buffer_delete(b);
}

function mp_ut_dlg_votes()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    mp_ut_vote(2, "v", 1);
    mp_vote_host_step();
    var v = global.mp_vote;
    mp_ut_eq([v.key, v.counts, v.done, v.voters], ["v", [0, 1, 0, 0], 0, [2]], "the host counts a vote and shows it to everyone");
    mp_ut_eq(array_length(mp_ut_msgs(15)), 1, "vote state broadcast");
    mp_vote_host_step();
    mp_ut_eq(array_length(mp_ut_msgs(15)), 1, "no repeat while nothing changed");
    mp_ut_vote(2, "v", 0);
    mp_vote_host_add(1, "v", 0);
    mp_ut_vote(3, "v", 1);
    mp_vote_host_step();
    v = global.mp_vote;
    mp_ut_eq([v.done, v.result, v.counts[0], v.counts[1]], [1, 0, 2, 1], "a changed vote replaces the old one; majority decides");
    mp_ut_eq(ds_map_find_value(global.mp_dlg_choice, "v"), 0, "the result is applied as the choice");
    mp_ut_ok(!ds_map_exists(global.mp_vote_h, "v"), "the count closes");
    mp_ut_vote(2, "v", 1);
    mp_ut_ok(!ds_map_exists(global.mp_vote_h, "v"), "a late vote right after closing is ignored");
    // tie: the Kris player's pick decides
    mp_ut_session(1, 1, [[1, 2, true], [2, 1, true], [3, 3, false]]);
    mp_vote_host_add(1, "t", 0);
    mp_ut_vote(2, "t", 1);
    mp_vote_host_step();
    mp_ut_eq([global.mp_vote.done, global.mp_vote.result], [1, 1], "tie: the Kris player's vote decides; offline players are not waited for");
    // a player who does not vote no longer holds everyone after 30 s
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_vote(2, "w", 1);
    mp_vote_host_step();
    mp_ut_eq(global.mp_vote.done, 0, "waiting for the missing vote");
    ds_map_replace(global.mp_vote_open_t, "w", current_time - 31000);
    mp_vote_host_step();
    mp_ut_eq([global.mp_vote.done, global.mp_vote.result], [1, 1], "after 30 s the votes cast decide (playtest 2026-11-18 softlock)");
    // nothing cast at all never closes by time
    ds_map_replace(global.mp_vote_h, "e", ds_map_create());
    ds_map_replace(global.mp_vote_open_t, "e", current_time - 60000);
    mp_vote_host_step();
    mp_ut_ok(ds_map_exists(global.mp_vote_h, "e"), "a vote nobody cast stays open");
    mp_vote_host_add(2, "x", 7); mp_vote_host_add(2, "x2", -1);
    mp_ut_ok(!ds_map_exists(global.mp_vote_h, "x") && !ds_map_exists(global.mp_vote_h, "x2"), "out-of-range options are ignored");
    // guests: the vote goes to the host; counted when the host's state lists us
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_vote_cast("g", 1);
    var m = mp_ut_msgs(14);
    mp_ut_eq(array_length(m), 1, "a guest's vote is sent");
    if (array_length(m) > 0) { var gv = mp_ut_rd(m[0].b, [buffer_string, buffer_s8]); mp_ut_eq([m[0].target, gv[0], gv[1]], [255, "g", 1], "to the host: key and option"); }
    mp_ut_eq(mp_vote_counted(), false, "not counted before the host says so");
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "g"); for (var j = 0; j < 4; j++) buffer_write(b, buffer_u8, (j == 1) ? 1 : 0);
    buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_s8, -1); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 2);
    mp_vote_on_state(3, mp_ut_go(b));
    mp_ut_eq(mp_vote_counted(), false, "a vote state from a guest is ignored");
    mp_vote_on_state(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(mp_vote_counted(), true, "counted once the host lists us");
}

// ================================================================ story

function mp_ut_story_presence()
{
    global.char = [1, 2, 0];
    mp_ut_eq([mp_char_present(1), mp_char_present(2), mp_char_present(3), mp_char_present(4)], [true, true, false, false], "who is in the story (party array)");
    global.char = [0, 0, 0];
    mp_ut_eq(mp_char_present(1), true, "Kris always is");
    mp_ut_session(2, 2, [[1, 1, true], [2, 3, true]]);
    global.char = [1, 2, 0];
    mp_spec_step();
    mp_ut_eq(mp_spectating(), true, "Ralsei's player watches while Ralsei is not in the party");
    global.input_pressed[0] = 1; global.input_pressed[4] = 1; global.input_pressed[5] = 1; global.input_held[7] = 1;
    mp_spec_input();
    mp_ut_eq([global.input_pressed[0], global.input_pressed[4], global.input_pressed[5], global.input_held[7]], [0, 0, 1, 0], "a watcher does not walk or check things (X still works)");
    global.char = [1, 3, 0];
    mp_spec_step();
    mp_ut_eq(mp_spectating(), false, "playing once Ralsei joins");
    global.input_pressed[0] = 1;
    mp_spec_input();
    mp_ut_eq(global.input_pressed[0], 1, "a player who plays keeps their input");
    global.input_pressed[0] = 0; global.input_pressed[5] = 0;
    mp_ut_eq(mp_ev_busy(), false, "no scene running");
    global.mp_ev = { id: 3, phase: 1, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    mp_ut_eq(mp_ev_busy(), true, "the party's scene in our room keeps us busy");
    global.input_pressed[1] = 1; global.input_held[1] = 1;
    mp_ev_input();
    mp_ut_eq([global.input_pressed[1], global.input_held[1]], [0, 0], "nobody walks off while the party's scene is not over everywhere");
    global.mp_ev.rm = room + 1;
    mp_ut_eq(mp_ev_busy(), false, "a scene in another room does not");
}

function mp_ut_story_events()
{
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true], [3, 3, true]]);
    mp_pst_get(2).rm = room;
    mp_pst_get(3).rm = room + 1;
    mp_ev_host_start(2, room, 123, 45, 1, noone, -1);
    var h = global.mp_ev_h;
    mp_ut_ok(!is_undefined(h), "a guest's scene becomes a party event");
    mp_ut_eq([h.owner, h.parts], [2, [1, 2]], "owner and the players in that room");
    var first = h.id;
    mp_ev_host_start(1, room, 0, 0, 0, noone, -1);
    mp_ut_eq(global.mp_ev_h.id, first, "the same scene reached by another player is not a new event");
    mp_ev_host_step();
    mp_ut_eq([global.mp_ev.phase, global.mp_ev.owner, global.mp_ev.id], [1, 2, first], "event state broadcast and applied by the host");
    mp_ut_eq(array_length(mp_ut_msgs(39)), 1, "one state message");
    mp_ut_eq([obj_mainchara.x, global.mp_ev_follow], [123, 0], "the host starts its own copy where the scene took control");
    mp_ev_host_end(2, first);
    mp_ev_host_step();
    mp_ut_ok(!is_undefined(global.mp_ev_h), "still running while a participant has not finished");
    var b = mp_ut_pb(); buffer_write(b, buffer_u16, first); buffer_write(b, buffer_u8, 1);
    mp_ev_on_end(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.mp_ev_h.watchers, [1], "a player who could only watch is remembered");
    mp_ev_host_step();
    mp_ut_ok(is_undefined(global.mp_ev_h), "everyone finished: the event closes");
    mp_ut_eq(global.mp_ev.phase, 0, "closed for the host too");
    mp_ev_host_start(1, room, 0, 0, 0, noone, -1);
    mp_ut_ok(is_undefined(global.mp_ev_h), "the watcher's late copy of the same scene is not a new event");
    mp_ev_host_start(2, room, 0, 0, 0, noone, -1);
    mp_ut_ok(!is_undefined(global.mp_ev_h), "the next scene by someone else is");
    global.mp_ev_h.owner_done_t = current_time - 21000;
    mp_ev_host_step();
    mp_ut_ok(is_undefined(global.mp_ev_h), "20 s after the owner finished, nobody is held any longer");
    mp_ev_host_start(2, room, 0, 0, 0, noone, -1);
    global.mp_lobby.members[0].online = true;
    mp_ev_host_end(2, global.mp_ev_h.id);
    global.mp_lobby.members[0].online = false;
    mp_ev_host_step();
    mp_ut_ok(is_undefined(global.mp_ev_h), "an offline participant is not waited for");
    obj_mainchara.x = global.mp_ut_px;
    // a guest's copy: state messages only from the host
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    b = mp_ut_pb();
    buffer_write(b, buffer_u16, 9); buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_f32, 1); buffer_write(b, buffer_f32, 2); buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_s32, noone); buffer_write(b, buffer_s16, -1);
    mp_ev_on_state(3, mp_ut_go(b));
    mp_ut_eq(global.mp_ev.phase, 0, "an event state from a guest is ignored");
    mp_ev_on_state(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([global.mp_ev.id, global.mp_ev.phase, global.mp_ev_follow], [9, 1, -1], "our own event: no copy to start");
}

function mp_ut_story_hold()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.flag[500] = 0;
    global.mp_ev = { id: 4, phase: 1, owner: 1, rm: room, x: 0, y: 0, facing: 0, inst: noone, obj: -1 };
    global.mp_ev_local = true;
    mp_ut_eq(mp_ev_copy_running(), true, "our copy of the host's scene is running");
    var b = mp_ut_in(1, 1);
    buffer_write(b, buffer_u8, 0); buffer_write(b, buffer_u8, 1);
    buffer_write(b, buffer_u8, global.mp_flag_id); buffer_write(b, buffer_u16, 500); buffer_write(b, buffer_u8, 0); mp_w_val(b, 8);
    mp_ut_deliver(b);
    mp_ut_eq([global.flag[500], array_length(global.mp_ev_held)], [0, 1], "the host's update is held while our copy plays (no double effects)");
    mp_ev_release_held();
    mp_ut_eq(global.flag[500], 0, "not released while the copy still runs");
    global.mp_ev_local = false;
    mp_ev_release_held();
    mp_ut_eq([global.flag[500], array_length(global.mp_ev_held)], [8, 0], "applied when our copy ends");
}

function mp_ut_pre_msg(seq, rm)
{
    var b = mp_ut_pb(); buffer_write(b, buffer_u16, seq); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u16, 16); buffer_write(b, buffer_u16, rm);
    return mp_ut_go(b);
}

function mp_ut_story_pre()
{
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    var b = mp_ut_pre_msg(1, room);
    mp_pre_on_input(2, b);
    mp_ut_eq(array_length(global.mp_pre_q), 0, "pre-game presses only from the host");
    mp_pre_on_input(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([array_length(global.mp_pre_q), global.mp_pre_q[0].mask], [1, 16], "the host's press is queued");
    b = mp_ut_pre_msg(2, 65000);
    mp_pre_on_input(1, b); buffer_delete(b);
    mp_ut_eq(array_length(global.mp_pre_q), 1, "an unknown room is ignored");
    for (var i = 0; i < 700; i++) { b = mp_ut_pre_msg(i, room); mp_pre_on_input(1, b); buffer_delete(b); }
    mp_ut_ok(array_length(global.mp_pre_q) <= 601, "the queue never grows without bound");
    mp_ut_eq(mp_pre_active(), false, "with a player object there is no pre-game sequence");
}

// ================================================================ API

function mp_ut_api()
{
    mp_ut_eq(mp_api_register("unitmod", "1.0", 3), true, "a mod needing API 3 is accepted");
    mp_ut_eq(mp_api_register("future", "1.0", 99), false, "a mod needing a newer API is told");
    mp_ut_eq(array_length(global.mp_mods), 2, "both are listed");
    global.mp_ut_hits = 0;
    mp_on("unit_evt", function(arg) { global.mp_ut_hits += arg; });
    mp_on("unit_evt", function(arg) { throw "mod bug"; });
    mp_on("unit_evt", function(arg) { global.mp_ut_hits += 10 * arg; });
    mp_api_fire("unit_evt", 2);
    mp_ut_eq(global.mp_ut_hits, 22, "every listener runs; a failing one does not stop the others");
    mp_api_fire("nobody_listens", 1);
    mp_ut_eq(mp_event_send("e", 1), false, "no session: custom events are not sent");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_event_send("e", { a: 5 }, 2, false), true, "custom event sent");
    var m = mp_ut_msgs(7);
    mp_ut_eq(array_length(m), 1, "one event message");
    if (array_length(m) > 0)
    {
        mp_ut_eq([m[0].rel, m[0].target, buffer_read(m[0].b, buffer_string)], [0, 2, "e"], "event: reliability flag, target, name");
        mp_ut_eq(json_parse(buffer_read(m[0].b, buffer_string)).v.a, 5, "event: data as JSON");
    }
    global.mp_ut_got = undefined;
    mp_event_on("e", function(from, data) { global.mp_ut_got = [from, data.a]; });
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "e"); buffer_write(b, buffer_string, "{\"v\":{\"a\":6}}");
    mp_api_on_event(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.mp_ut_got, [2, 6], "event delivered to the mod with the sender");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "e"); buffer_write(b, buffer_string, "{broken");
    mp_api_on_event(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.mp_ut_got, [2, 6], "a broken payload is not delivered");
    // claims: the first one wins, everybody learns the winner once
    global.mp_ut_claim = [];
    mp_claim("chest", function(won, who) { array_push(global.mp_ut_claim, [won, who]); });
    mp_ut_eq(global.mp_ut_claim, [[true, 1]], "host claims first: wins");
    mp_ut_eq(array_length(mp_ut_msgs(9)), 1, "the result is broadcast");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "chest");
    mp_api_on_claim_req(2, mp_ut_go(b)); buffer_delete(b);
    var r = mp_ut_msgs(9);
    var cv = mp_ut_rd(r[array_length(r) - 1].b, [buffer_string, buffer_u8]);
    mp_ut_eq(cv[0] + string(cv[1]), "chest1", "a later claim gets the same winner");
    mp_claim("chest", function(won, who) { array_push(global.mp_ut_claim, [won, who]); });
    mp_ut_eq(global.mp_ut_claim[1], [true, 1], "an already decided claim answers at once");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    global.mp_ut_claim = [];
    mp_claim("key", function(won, who) { array_push(global.mp_ut_claim, [won, who]); });
    mp_ut_eq([array_length(mp_ut_msgs(8)), array_length(global.mp_ut_claim)], [1, 0], "a guest asks the host and waits");
    b = mp_ut_pb(); buffer_write(b, buffer_string, "key"); buffer_write(b, buffer_u8, 2);
    mp_api_on_claim_res(3, mp_ut_go(b));
    mp_ut_eq(array_length(global.mp_ut_claim), 0, "a result from a guest is ignored");
    mp_api_on_claim_res(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(global.mp_ut_claim, [[true, 2]], "the host's result: we won");
    mp_ut_fresh();
    global.mp_ut_claim = [];
    mp_claim("solo", function(won, who) { array_push(global.mp_ut_claim, [won, who]); });
    mp_ut_eq(global.mp_ut_claim, [[true, 0]], "no session: a claim is always won");
}

// ================================================================ SDK

function mp_ut_sdk_sync()
{
    mp_ut_session(2, 2, [[1, 1, true, "Ann"], [2, 2, true], [3, 3, false]]);
    var ps = mp_players();
    mp_ut_eq(array_length(ps), 3, "every member");
    mp_ut_eq([ps[0].name, ps[0].host, ps[1].me, ps[2].online], ["Ann", true, true, false], "player fields");
    mp_ut_eq([mp_local_pid(), mp_host_pid()], [2, 1], "local and host ids");
    var t = mp_ut_door(10, 10);
    mp_ut_ok(is_undefined(mp_sync_register(t, "", ["a"])), "an empty key is refused");
    mp_ut_ok(is_undefined(mp_sync_register(noone, "k", ["a"])), "a missing instance is refused");
    mp_ut_ok(is_undefined(mp_sync_register(t, "k", "a")), "vars must be an array");
    var e = mp_sync_register(t, "box", ["hp"], 3);
    mp_ut_ok(!is_undefined(e), "registered");
    mp_ut_eq([mp_sync_owner("box"), mp_sync_writer("box"), mp_sync_is_mine("box")], [3, 1, false], "an offline owner: the host writes meanwhile");
    global.mp_lobby.members[2].online = true;
    mp_ut_eq(mp_sync_writer("box"), 3, "the owner back: they write again");
    e.owner = 2;
    mp_ut_eq(mp_sync_is_mine("box"), true, "our own object");
    mp_ut_eq(mp_sync_get("box"), t, "mp_sync_get");
    mp_ut_eq(mp_sync_keys(), ["box"], "known keys");
    // the owner sends what changed (at most every 2nd frame), unreliable; a full refresh every 2 s
    t.hp = 5;
    mp_sync_step();
    mp_ut_eq(array_length(mp_ut_msgs(42)), 0, "not on the first frame");
    mp_sync_step();
    var m = mp_ut_msgs(42);
    mp_ut_eq(array_length(m), 1, "changed values sent");
    if (array_length(m) > 0)
    {
        var sv = mp_ut_rd(m[0].b, [buffer_string, buffer_u16]);
        mp_ut_eq([m[0].rel, sv[0], sv[1]], [0, "box", room], "sync message: unreliable, key, room");
        mp_ut_eq(json_parse(buffer_read(m[0].b, buffer_string)).hp, 5, "sync message: the changed variable");
    }
    mp_ut_clear();
    mp_sync_step(); mp_sync_step();
    mp_ut_eq(array_length(mp_ut_msgs(42)), 0, "nothing while nothing changes");
    // values from the writer are applied; anyone else's are not
    e.owner = 3;
    global.mp_ut_changed = "";
    mp_sync_on_change("box", function(key, vals) { global.mp_ut_changed = key + ":" + string(vals.hp); });
    var b = mp_ut_pb(); buffer_write(b, buffer_string, "box"); buffer_write(b, buffer_u16, room); buffer_write(b, buffer_string, "{\"hp\":9}");
    mp_sync_on_vars(1, mp_ut_go(b));
    mp_ut_eq(t.hp, 5, "values from someone who does not write it are ignored");
    mp_sync_on_vars(3, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq([t.hp, global.mp_ut_changed], [9, "box:9"], "the writer's values are applied and the mod is told");
    mp_ut_eq([mp_sync_has(t, "x"), mp_sync_has(t, "hp"), mp_sync_has(t, "nope")], [true, true, false], "mp_sync_has");
}

function mp_ut_sdk_spawn()
{
    mp_ut_eq(mp_sync_spawn("obj_mp_remote", "", 0, 0), false, "spawn: key required");
    mp_ut_eq(mp_sync_spawn("obj_no_such", "s", 0, 0), false, "spawn: unknown object");
    mp_ut_eq(mp_sync_spawn("obj_mp_remote", "s", 0, 0, 5), false, "spawn: vars must be a struct");
    mp_ut_eq(mp_sync_spawn("obj_mp_remote", "s", 30, 40, { hp: 3 }), true, "no session: spawned locally");
    var inst = mp_sync_get("s");
    mp_ut_ok(instance_exists(inst) && inst.x == 30 && inst.y == 40 && inst.hp == 3, "the object exists with its place and variables");
    mp_ut_eq(mp_sync_spawn("obj_mp_remote", "s", 0, 0), false, "the same key twice is refused");
    mp_ut_eq(mp_sync_destroy("s"), true, "destroyed");
    mp_ut_ok(!instance_exists(inst) && is_undefined(mp_sync_entry("s")), "gone everywhere it was");
    mp_ut_eq(mp_sync_destroy("s"), false, "destroying an unknown key is a mistake");
    // a guest asks the host
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_sync_spawn("obj_mp_remote", "g", 1, 2), true, "guest spawn request");
    var m = mp_ut_msgs(49);
    mp_ut_eq(array_length(m), 1, "sent to the host");
    if (array_length(m) > 0) { var qv = mp_ut_rd(m[0].b, [buffer_u8, buffer_string]); mp_ut_eq([m[0].target, qv[0], qv[1]], [255, 1, "g"], "spawn request: op 1 and key"); }
    mp_ut_ok(is_undefined(mp_sync_entry("g")), "nothing exists until the host says so");
    var t = mp_ut_door(0, 0);
    mp_sync_register(t, "own", ["hp"]);
    mp_ut_eq(mp_sync_set_owner("own", 2), false, "only the host hands objects over");
    // host side
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq(mp_sync_set_owner("own", 9), false, "no such player");
    mp_ut_eq(mp_sync_set_owner("own", 2), true, "handed to P2");
    mp_ut_eq(mp_sync_owner("own"), 2, "P2 owns it");
    mp_sync_owner_rule(function(pid, key) { return false; });
    var b = mp_ut_pb(); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_string, "own"); buffer_write(b, buffer_string, "{}");
    mp_sync_on_req(1, mp_ut_go(b)); buffer_delete(b);
    mp_ut_eq(mp_sync_owner("own"), 2, "the mod's owner rule can refuse a request");
    mp_sync_spawn("obj_mp_remote", "hs", 5, 5, {});
    b = mp_ut_pb(); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_string, "hs"); buffer_write(b, buffer_string, "{}");
    mp_sync_on_req(2, mp_ut_go(b)); buffer_delete(b);
    mp_ut_ok(!is_undefined(mp_sync_entry("hs")), "a guest may not destroy what it does not own");
    // a returning player: spawned objects destroyed meanwhile go, registered ones stay
    mp_sync_ctrl_apply(4, "", { keys: ["own"] });
    mp_ut_ok(is_undefined(mp_sync_entry("hs")) && !is_undefined(mp_sync_entry("own")), "live-key list: stale spawned objects are removed");
    mp_ut_clear();
    mp_sync_send_all(2);
    m = mp_ut_msgs(43);
    mp_ut_eq(array_length(m), 2, "a (re)joining player gets the key list and every object");
    mp_ut_ok(array_length(m) > 0 && m[0].target == 2, "only that player");
}

function mp_ut_sdk_scenes()
{
    global.mp_ut_scene = "";
    mp_scene_on("s1", function(data) { global.mp_ut_scene += "start" + string(data.n); });
    mp_scene_on_done("s1", function(data) { global.mp_ut_scene += ",done"; });
    mp_scene_start("s1", { n: 1 });
    mp_ut_eq([global.mp_ut_scene, mp_scene_running("s1")], ["start1", true], "no session: the scene plays here");
    mp_scene_end("s1");
    mp_ut_eq([global.mp_ut_scene, mp_scene_running("s1")], ["start1,done", false], "and ends here");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_ut_scene = "";
    mp_scene_start("s1", { n: 2 });
    mp_ut_eq([global.mp_ut_scene, global.mp_scene_h.parts], ["start2", [1, 2]], "host: the party's scene starts here too");
    mp_ut_eq(array_length(mp_ut_msgs(47)), 1, "scene start broadcast");
    mp_scene_start("other", {});
    mp_ut_eq(global.mp_scene_h.name, "s1", "a second scene waits until the first ends");
    mp_scene_end("s1");
    mp_scene_host_step();
    mp_ut_ok(!is_undefined(global.mp_scene_h), "not over until every player finished");
    mp_scene_host_end(2, global.mp_scene_h.id);
    mp_scene_host_step();
    mp_ut_ok(is_undefined(global.mp_scene_h), "everyone finished");
    mp_ut_eq(global.mp_ut_scene, "start2,done", "the done callback ran");
    mp_ut_eq(global.mp_scene_last.name, "s1", "kept for players who rejoin");
}

// ================================================================ UI, characters, battle

function mp_ut_ui()
{
    var rows = mp_ui_rows();
    // 0.12: 8 rows - the "Ready check before scripted battles" row was removed with the ready check itself
    mp_ut_eq(array_length(rows), 8, "settings rows");
    var rdrow = false;
    for (var i = 0; i < array_length(rows); i++) if (string_pos("Ready check", rows[i][0]) > 0) rdrow = true;
    mp_ut_eq(rdrow, false, "no ready-check option any more (0.12)");
    mp_ut_eq([mp_ui_row_value(rows[0]), mp_ui_row_value(rows[1]), mp_ui_row_value(rows[5])], ["45%", "ON", "60 s"], "row values");
    mp_ui_row_change(rows[0], 1);
    mp_ut_eq([global.mp_prefs.soul_alpha, global.mp_prefs_dirty], [0.5, 45], "a step up, saved later");
    mp_ui_row_change(rows[1], 1);
    mp_ut_eq(global.mp_prefs.names, 0, "a toggle");
    for (var i = 0; i < 40; i++) mp_ui_row_change(rows[5], -1);
    mp_ut_eq(global.mp_prefs.afk_seconds, 15, "AFK time never below 15 s");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ui_row_change(rows[6], 1);
    mp_ut_eq([global.mp_toast, array_length(mp_ut_link(0x09))], ["Only the host changes this", 0], "lobby options are the host's");
    mp_ut_session(1, 1, [[1, 1, true], [2, 2, true]]);
    global.mp_lobby.options = 2;
    global.mp_lobby.kris_equip = true;
    mp_ut_eq(mp_lobby_perm(), 1 | 4, "permission bits: Kris equips + ready check");
    mp_ui_row_change(rows[6], 1);
    var c = mp_ut_link(0x09);
    mp_ut_eq(array_length(c), 1, "the host's change goes to the sidecar");
    if (array_length(c) > 0) { buffer_seek(c[0], buffer_seek_start, 5); mp_ut_eq(buffer_read(c[0], buffer_u8), 1 | 2 | 4, "votes switched on, the rest kept"); }
    global.char = [1, 2, 0];
    mp_ut_eq(mp_party_mask(), 2 | 4, "party mask from the party array");
}

function mp_ut_chars()
{
    mp_ut_eq([mp_skin_ok(0, 0), mp_skin_ok(5, 0)], [false, false], "only characters 1-4 have skins");
    mp_ut_ok(mp_skin_ok(1, 0) && mp_skin_ok(1, 1), "Kris has light and dark world sprites");
    mp_ut_eq(mp_skin_offset(1, 0), [0, 0], "Kris needs no offset");
    for (var ch = 1; ch <= 3; ch++)
        for (var w = 0; w <= 1; w++)
            if (mp_skin_ok(ch, w)) mp_ut_eq(mp_char_from_sprite(global.mp_skin[ch][w][0]), ch, "a " + mp_char_name(ch) + (w ? " dark" : " light") + " sprite is recognised");
    mp_ut_eq([mp_char_from_sprite(-1), mp_char_from_sprite(999999)], [0, 0], "no sprite");
    mp_ut_eq([mp_sprite_named("spr_mp_no_such"), mp_sprite_named("obj_mainchara")], [-1, -1], "only existing sprites by name");
}

function mp_ut_battle()
{
    global.char = [1, 2, 3];
    mp_ut_eq([mp_bt_slot_of(1), mp_bt_slot_of(3), mp_bt_slot_of(4), mp_bt_slot_of(0)], [0, 2, -1, -1], "party slot of a character");
    mp_ut_session(2, 2, [[1, 1, true], [2, 2, true]]);
    mp_ut_eq([mp_bt_may_command(1, 1), mp_bt_may_command(2, 1), mp_bt_may_command(2, 0), mp_bt_may_command(2, 2), mp_bt_may_command(1, 3)],
             [true, true, false, false, false], "command rights: host always, owner own slot, unplayed Ralsei = Kris player, bad slot");
    global.mp_bt.active = true;
    ds_map_replace(global.mp_bt.parts, 1, true);
    mp_ut_eq([mp_bt_ctl(0), mp_bt_ctl(1), mp_bt_ctl(2)], [1, 2, 1], "who commands each slot");
    mp_ut_eq(mp_bt_auto(1), false, "a present owner is not on autopilot");
    global.mp_bt.active = false;
    mp_ut_eq([mp_bt_ctl(1), mp_bt_auto(1)], [1, true], "an owner not in the battle: the host runs the safe state");
    var keep = mp_copy1(global.hp);
    global.hp[1] = 0; global.hp[2] = 0; global.hp[3] = 5;
    mp_ut_eq(mp_party_all_down(), false, "one standing: not all down");
    global.hp[3] = 0;
    mp_ut_eq(mp_party_all_down(), true, "all down");
    global.hp = keep;
    global.char = [1, 0, 0];
    mp_ut_eq(mp_slot_hittable(1), false, "an empty slot is never hit");
}
