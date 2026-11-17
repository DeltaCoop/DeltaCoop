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

function mp_test_init()
{
    global.mp_test = [];
    global.mp_test_pc = 0;
    global.mp_test_wait = 0;
    global.mp_test_walk = [-1, 0];
    global.mp_test_dump_timer = 0;
    var t = environment_get_variable("DELTACOOP_TEST");
    if (!is_string(t) || string_length(t) == 0) exit;
    global.mp_dbg = true;
    global.mp_test = string_split(t, ";");
    mp_event_on("test", function(from, data) { mp_log("EVENT test from P" + string(from) + ": " + string(data)); });
}

function mp_test_dir(s)
{
    switch (s) { case "d": return 0; case "r": return 1; case "u": return 2; case "l": return 3; }
    return 0;
}

/// Called right after the game sampled the keyboard (obj_time Begin Step hook).
function mp_after_input()
{
    if (global.mp_test_walk[1] <= 0) exit;
    global.mp_test_walk[1] -= 1;
    var d = global.mp_test_walk[0];
    if (global.input_held[d] == 0) global.input_pressed[d] = 1;
    global.input_held[d] = 1;
}

function mp_test_dump(tag)
{
    var s = "DUMP " + tag + " room=" + room_get_name(room) + " pid=" + string(global.mp_local_id)
          + " active=" + string(mp_active()) + " host=" + string(mp_is_host()) + " world=" + string(global.mp_world_ready)
          + " char=" + string(mp_my_char()) + " dark=" + string(global.darkzone) + " equip=" + string(mp_can_equip());
    if (variable_global_exists("plot")) s += " plot=" + string(global.plot) + " gold=" + string(global.gold);
    if (variable_global_exists("flag")) s += " flag500=" + string(global.flag[500]);
    if (variable_global_exists("item")) s += " item0=" + string(global.item[0]);
    if (variable_global_exists("char")) s += " party=" + string(global.char[0]) + "," + string(global.char[1]) + "," + string(global.char[2]);
    if (instance_exists(obj_mainchara))
        s += " me=(" + string(round(obj_mainchara.x)) + "," + string(round(obj_mainchara.y)) + ") spr=" + sprite_get_name(obj_mainchara.sprite_index)
           + " scale=" + string(obj_mainchara.image_xscale);
    s += " lobby=";
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        s += "P" + string(m[i].pid) + ":" + string(m[i].char) + (m[i].ready ? "r" : "") + (m[i].online ? "" : "x") + " ";
    s += "started=" + string(global.mp_lobby.started) + " status='" + global.mp_lobby.status + "'";
    with (obj_mp_remote)
        s += " remote[P" + string(pid) + "]=(" + string(round(net_x)) + "," + string(round(net_y)) + ") spr=" + ((net_sprite >= 0 && sprite_exists(net_sprite)) ? sprite_get_name(net_sprite) : "none")
           + " scale=" + string(net_xscale) + " depth=" + string(round(depth));
    var hid = 0; var vis = 0;
    with (obj_caterpillarchara) { if (visible) vis++; else hid++; }
    s += " followers=" + string(vis) + "v/" + string(hid) + "h";
    mp_log(s);
}

function mp_test_step()
{
    var n = array_length(global.mp_test);
    if (n == 0) exit;
    global.mp_test_dump_timer += 1;
    if (global.mp_test_dump_timer >= 60) { global.mp_test_dump_timer = 0; mp_test_dump("tick"); }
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
            case "party": global.char[0] = real(c[1]); global.char[1] = real(c[2]); global.char[2] = real(c[3]); break;
            case "event": mp_event_send(c[1], c[2]); break;
            case "claim":
                mp_claim(c[1], function(won, winner) { mp_log("CLAIM result won=" + string(won) + " winner=P" + string(winner)); });
                break;
            case "save":  scr_saveprocess(real(c[1])); break;
            case "dump":  mp_test_dump(c[1]); break;
            case "quit":  game_end(); break;
        }
    }
}
