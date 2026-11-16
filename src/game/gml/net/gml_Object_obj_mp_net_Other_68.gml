/// obj_mp_net — Async Networking (Other event 68)
/// Receive sidecar -> game messages and drive remote player instances.
/// NOTE: this game's GML compiler does NOT support the [? ] ds_map accessor
/// (it compiles to array access and fails at runtime), so we use the explicit
/// ds_map_* functions throughout — matching DELTARUNE's own code style.

if (ds_map_find_value(async_load, "type") != network_type_data) exit;
if (ds_map_find_value(async_load, "id")   != mp_socket)        exit;

var buf  = ds_map_find_value(async_load, "buffer");
var size = ds_map_find_value(async_load, "size");
buffer_seek(buf, buffer_seek_start, 0);
if (size < 1) exit;

var op = buffer_read(buf, buffer_u8);

switch (op) {
case MP_S_WELCOME:
    global.mp_local_id = buffer_read(buf, buffer_u8);
    show_debug_message("[DeltaCoop] WELCOME, local id " + string(global.mp_local_id));
    break;

case MP_S_UPSERT:
    var pid     = buffer_read(buf, buffer_u8);
    var online  = buffer_read(buf, buffer_u8);
    var rx      = buffer_read(buf, buffer_f32);
    var ry      = buffer_read(buf, buffer_f32);
    var rroom   = buffer_read(buf, buffer_u16);
    var rface   = buffer_read(buf, buffer_u8);
    var rmove   = buffer_read(buf, buffer_u8);
    var rsprite = buffer_read(buf, buffer_u16);
    var rimage  = buffer_read(buf, buffer_f32);
    var rxscale = buffer_read(buf, buffer_f32);
    var ryscale = buffer_read(buf, buffer_f32);
    var rhp     = buffer_read(buf, buffer_u16);

    // Only show remotes that are in the SAME room as us (PoC = one shared room).
    var inst = ds_map_find_value(global.mp_remotes, pid);
    if (rroom == room && online) {
        if (is_undefined(inst) || !instance_exists(inst)) {
            inst = instance_create_depth(rx, ry, 0, obj_mp_remote);
            inst.pid = pid;
            ds_map_replace(global.mp_remotes, pid, inst);
        }
        inst.net_x = rx;  inst.net_y = ry;
        inst.target_facing = rface; inst.target_move = rmove;
        inst.net_sprite = rsprite;  inst.net_image = rimage;
        inst.net_xscale = rxscale;  inst.net_yscale = ryscale;
        inst.net_hp = rhp;          inst.online = true;
        inst.last_update = current_time;
    } else {
        // Different room or offline -> remove the local avatar.
        if (!is_undefined(inst) && instance_exists(inst)) instance_destroy(inst);
        ds_map_delete(global.mp_remotes, pid);
    }
    break;

case MP_S_REMOVE:
    var dpid = buffer_read(buf, buffer_u8);
    var di = ds_map_find_value(global.mp_remotes, dpid);
    if (!is_undefined(di) && instance_exists(di)) instance_destroy(di);
    ds_map_delete(global.mp_remotes, dpid);
    break;

case MP_S_LOBBY:
    // lobby id is a DECIMAL STRING (a 64-bit Steam id exceeds GM number precision).
    global.mp_lobby_id   = buffer_read(buf, buffer_string);
    global.mp_role       = buffer_read(buf, buffer_u8);
    global.mp_phase      = buffer_read(buf, buffer_u8);
    global.mp_self_ready = buffer_read(buf, buffer_u8);
    global.mp_self_id    = buffer_read(buf, buffer_u8);
    global.mp_self_name  = buffer_read(buf, buffer_string);
    var pcount = buffer_read(buf, buffer_u8);
    var plist = [];
    for (var i = 0; i < pcount; i++) {
        var ppid    = buffer_read(buf, buffer_u8);
        var ponline = buffer_read(buf, buffer_u8);
        var pready  = buffer_read(buf, buffer_u8);
        var pname   = buffer_read(buf, buffer_string);
        array_push(plist, { pid: ppid, online: ponline, ready: pready, name: pname });
    }
    global.mp_players = plist;
    break;

case MP_S_FRIENDS:
    var fcount = buffer_read(buf, buffer_u8);
    var flist = [];
    for (var j = 0; j < fcount; j++) {
        var fid    = buffer_read(buf, buffer_string);   // SteamID as decimal string
        var fname  = buffer_read(buf, buffer_string);
        var fonl   = buffer_read(buf, buffer_u8);
        array_push(flist, { id: fid, name: fname, online: fonl });
    }
    global.mp_friends = flist;
    break;
}
