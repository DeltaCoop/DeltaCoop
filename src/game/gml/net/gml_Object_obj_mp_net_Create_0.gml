/// obj_mp_net — Create
/// DeltaCoop Phase 1 network manager (one persistent instance).
/// Talks to the local sidecar over loopback UDP using GM's built-in network_*.
/// The sidecar owns Steam/peer transport; this object only sends local player
/// state and receives remote player state.
///
/// [VALIDATION NEEDED] Confirm the DELTARUNE runner exposes network_* + the
/// Async Networking event (Other 68) when injected via ImportGML. This is the
/// one PoC-critical runtime check (see research/PHASE1_STEP1_FINDINGS.md §5).

// --- config (sidecar game-link port). Defaults match sidecar host/join. ---
global.mp_enabled   = true;
global.mp_local_id  = 0;                 // assigned by sidecar WELCOME
global.mp_hud_visible = false;           // diagnostics HUD hidden by default; F3 toggles
global.mp_game_port = 27060;             // default (host). Per-instance override below.

// Port resolution order (per-instance, so two instances on one PC differ):
//   1) environment variable DELTACOOP_PORT   (set by the launcher per instance)
//   2) mp_config.txt in the save dir         (GM file sandbox)
//   3) default 27060
var envp = environment_get_variable("DELTACOOP_PORT");
if (is_string(envp) && string_length(envp) > 0) {
    global.mp_game_port = real(envp);
} else if (file_exists("mp_config.txt")) {
    var f = file_text_open_read("mp_config.txt");
    if (!file_text_eof(f)) global.mp_game_port = real(file_text_read_string(f));
    file_text_close(f);
}

// --- local protocol opcodes (must match GameBridge.cs) ---
MP_G_HELLO   = 0x01;  MP_G_STATE    = 0x02;
MP_G_CREATE  = 0x03;  MP_G_JOIN     = 0x04;  MP_G_SETREADY = 0x05;
MP_G_INVITE  = 0x06;  MP_G_REFRESHFR= 0x07;
MP_S_WELCOME = 0x81;  MP_S_UPSERT   = 0x82;  MP_S_REMOVE   = 0x83;  MP_S_LOBBY = 0x84;  MP_S_FRIENDS = 0x85;
MP_LOCAL_PROTO = 1;

// --- lobby menu state (driven by the sidecar's steammenu mode) ---
global.mp_menu_open   = false;         // F2 toggles the lobby overlay
global.mp_lobby_id    = "";            // decimal string (NEVER a number: exceeds GM precision)
global.mp_role        = 0;             // 0 none, 1 host, 2 client
global.mp_phase       = 0;             // 0 idle,1 creating,2 hosting,3 joining,4 connected
global.mp_self_ready  = 0;
global.mp_self_id     = 0;
global.mp_self_name   = "";
global.mp_players     = [];            // array of structs {pid, online, ready, name}
global.mp_friends     = [];            // array of structs {id(string), name, online} (host only)
global.mp_status_msg  = "";            // transient feedback line

// one-shot requests the Step event forwards to the sidecar, then clears
global.mp_req_create  = false;
global.mp_req_join    = "";            // "" = none; otherwise a pasted lobby id
global.mp_req_ready   = -1;            // -1 none, 0/1 set
global.mp_req_invite  = "";            // "" = none; otherwise a friend SteamID (string)
mp_lobby_copied       = false;         // host: copied the id to clipboard once

// --- boot telemetry: write progress markers to the save dir so a headless
//     launch is observable (read %LOCALAPPDATA%\DELTARUNE\deltacoop_boot.txt).
//     Remove for release. ---
var _bf = file_text_open_write("deltacoop_boot.txt");
file_text_write_string(_bf, "1 create_entered port=" + string(global.mp_game_port)); file_text_writeln(_bf);

// --- remote registry: pid -> obj_mp_remote instance ---
global.mp_remotes = ds_map_create();
file_text_write_string(_bf, "2 dsmap_ok"); file_text_writeln(_bf);

// --- UDP socket + reusable send buffer ---
mp_socket  = network_create_socket(network_socket_udp);
file_text_write_string(_bf, "3 socket=" + string(mp_socket)); file_text_writeln(_bf);
mp_sendbuf = buffer_create(64, buffer_grow, 1);

send_rate   = 1/20;      // 20 Hz local state to sidecar
send_accum  = 0;

// --- PoC debug warp (no save touched): jump straight into an overworld room so
//     obj_mainchara exists and positions flow. Auto if DELTACOOP_AUTOWARP=1, or
//     press M at any time. Remove for release. ---
global.mp_autowarp = (environment_get_variable("DELTACOOP_AUTOWARP") == "1");
mp_warp_done  = false;
mp_warp_timer = 0;
mp_warp_room  = "room_krisroom";

// --- debug auto lobby (test hook, env-gated; no effect in normal play) ---
//     DELTACOOP_AUTOHOST=1  -> auto "host" shortly after boot
//     DELTACOOP_AUTOJOIN=<id> -> auto "join" that lobby id
mp_autohost    = (environment_get_variable("DELTACOOP_AUTOHOST") == "1");
mp_autojoin_id = environment_get_variable("DELTACOOP_AUTOJOIN");
mp_auto_done   = false;
mp_auto_timer  = 0;
if (environment_get_variable("DELTACOOP_MENUOPEN") == "1") global.mp_menu_open = true;

// Say hello so the sidecar learns our endpoint.
buffer_seek(mp_sendbuf, buffer_seek_start, 0);
buffer_write(mp_sendbuf, buffer_u8, MP_G_HELLO);
buffer_write(mp_sendbuf, buffer_u8, MP_LOCAL_PROTO);
var _sent = network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));
file_text_write_string(_bf, "4 hello_sent ret=" + string(_sent)); file_text_writeln(_bf);
file_text_close(_bf);

show_debug_message("[DeltaCoop] obj_mp_net up, sidecar port " + string(global.mp_game_port));
