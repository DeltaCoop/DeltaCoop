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
global.mp_game_port = 27060;             // overridden by mp_config.txt if present

// Optional config file next to the save data: a single integer = game port.
var cfgname = "mp_config.txt";
if (file_exists(cfgname)) {
    var f = file_text_open_read(cfgname);
    if (!file_text_eof(f)) global.mp_game_port = real(file_text_read_string(f));
    file_text_close(f);
}

// --- local protocol opcodes (must match GameBridge.cs) ---
MP_G_HELLO  = 0x01;  MP_G_STATE  = 0x02;
MP_S_WELCOME= 0x81;  MP_S_UPSERT = 0x82;  MP_S_REMOVE = 0x83;
MP_LOCAL_PROTO = 1;

// --- remote registry: pid -> obj_mp_remote instance ---
global.mp_remotes = ds_map_create();

// --- UDP socket + reusable send buffer ---
mp_socket  = network_create_socket(network_socket_udp);
mp_sendbuf = buffer_create(64, buffer_grow, 1);

send_rate   = 1/20;      // 20 Hz local state to sidecar
send_accum  = 0;

// Say hello so the sidecar learns our endpoint.
buffer_seek(mp_sendbuf, buffer_seek_start, 0);
buffer_write(mp_sendbuf, buffer_u8, MP_G_HELLO);
buffer_write(mp_sendbuf, buffer_u8, MP_LOCAL_PROTO);
network_send_udp(mp_socket, "127.0.0.1", global.mp_game_port, mp_sendbuf, buffer_tell(mp_sendbuf));

show_debug_message("[DeltaCoop] obj_mp_net up, sidecar port " + string(global.mp_game_port));
