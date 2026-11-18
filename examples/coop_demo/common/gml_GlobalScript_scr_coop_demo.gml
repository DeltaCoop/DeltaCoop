/// Example DeltaCoop SDK mod (API 3): "coop_demo". Everything an SDK mod usually needs:
/// - a spawned synced object: a coloured box the host creates in every game; its owner moves it;
/// - ownership: the host hands it over (mp_sync_set_owner) or a player asks (mp_sync_request_owner),
///   with a host-side rule deciding requests;
/// - a bound object: a per-room marker every game creates itself (like a room-placed object),
///   adopted again in every room (mp_sync_bind) and reported with a change callback;
/// - a mod scene: every game shows the same text at once (mp_say), the scene ends by itself when
///   the text closes (end_scene), and a callback runs once the whole party has finished;
/// - lifecycle callbacks instead of hooks, a custom event, compatibility registration.
/// The test driver calls the demo_* functions with "call:NAME"; a real mod would bind keys.

function demo_init()
{
    if (!mp_api_register("coop_demo", "1.1", 3)) { mp_log("coop_demo needs DeltaCoop API 3"); exit; }
    global.demo_scene_runs = 0;
    global.demo_scene_done = 0;
    global.demo_changes = 0;

    mp_scene_on("demo_scene", function(data)
    {
        global.demo_scene_runs += 1;
        mp_log("demo: scene runs here (" + string(data.line) + ")");
        mp_say([data.line, "* The whole party sees this."], { face: 0, end_scene: true });
    });
    mp_scene_on_done("demo_scene", function(data)
    {
        global.demo_scene_done += 1;
        mp_log("demo: scene finished for the whole party");
    });

    // a marker each game creates in every room (stands in for a room-placed object)
    mp_on("room_start", function(rm)
    {
        if (!instance_exists(obj_demo_marker)) instance_create_depth(40, 40, -500, obj_demo_marker);
    });
    if (!instance_exists(obj_demo_marker)) instance_create_depth(40, 40, -500, obj_demo_marker);
    mp_sync_bind("obj_demo_marker", "demo:marker@{room}", ["lit"]);
    mp_sync_on_change("*", function(key, changed)
    {
        global.demo_changes += 1;
        if (string_pos("demo:marker", key) == 1) mp_log("demo: change " + key + " " + json_stringify(changed));
    });

    // host rule: anybody may take the box, nobody may take a marker
    mp_sync_owner_rule(function(pid, key) { return string_pos("demo:marker", key) != 1; });

    mp_event_on("demo_hello", function(from, data) { mp_log("demo: hello from P" + string(from) + ": " + string(data.text)); });
}

function demo_spawn()
{
    var x0 = instance_exists(obj_mainchara) ? obj_mainchara.x : 100;
    var y0 = instance_exists(obj_mainchara) ? obj_mainchara.y : 100;
    mp_sync_spawn("obj_demo_box", "demo:box", x0 + 40, y0, { colour: c_lime, label: "box" });
}

function demo_move()
{
    var b = mp_sync_get("demo:box");
    if (b == noone) { mp_log("demo: no box here"); exit; }
    if (!mp_sync_is_mine("demo:box")) { mp_log("demo: not my box - moving it locally only (will be corrected)"); }
    b.x += 30;
    b.colour = c_orange;
}

function demo_spawn2() { mp_sync_spawn("obj_demo_box", "demo:box2", 300, 300, { colour: c_aqua }); }
function demo_destroy2() { mp_sync_destroy("demo:box2"); }
function demo_far() { var b = mp_sync_get("demo:box"); if (b != noone) { b.x += 100; b.colour = c_red; } }

function demo_give()  { mp_sync_set_owner("demo:box", 2); }
function demo_take()  { mp_sync_request_owner("demo:box"); }
function demo_take_marker() { mp_sync_request_owner("demo:marker@" + room_get_name(room)); }
function demo_light() { with (obj_demo_marker) lit += 1; }
function demo_scene() { mp_scene_start("demo_scene", { line: "* Hello from the demo scene." }); }
function demo_hello() { mp_event_send("demo_hello", { text: "hi" }); }
function demo_destroy() { mp_sync_destroy("demo:box"); }
function demo_register_other_version() { array_push(global.mp_mods, { name: "coop_demo_extra", version: "2.0" }); }

/// Deliberate mistakes: every call must refuse (return false / undefined) and log why.
function demo_mistakes()
{
    var r = [
        mp_sync_spawn("obj_does_not_exist", "demo:bad1", 0, 0),
        mp_sync_spawn("obj_demo_box", "", 0, 0),
        mp_sync_spawn("obj_demo_box", "demo:box", 0, 0),                 // already exists
        mp_sync_destroy("demo:nothing"),
        mp_sync_set_owner("demo:nothing", 2),
        mp_sync_request_owner("demo:nothing"),
        mp_sync_bind("obj_does_not_exist", "demo:bad2", ["x"]),
        is_undefined(mp_sync_register(noone, "demo:bad3", ["x"])) ? false : true,
    ];
    var refused = 0;
    for (var i = 0; i < array_length(r); i++) if (r[i] == false) refused += 1;
    mp_log("DEMO-MISTAKES refused=" + string(refused) + "/" + string(array_length(r)));
}

function demo_dump()
{
    var b = mp_sync_get("demo:box");
    var mk = mp_sync_get("demo:marker@" + room_get_name(room));
    var s = "DEMO box=" + ((b == noone) ? "none" : (string(round(b.x)) + "," + string(round(b.y)) + " colour=" + string(b.colour)))
          + " owner=" + string(mp_sync_owner("demo:box")) + " mine=" + string(mp_sync_is_mine("demo:box"))
          + " scene_runs=" + string(global.demo_scene_runs) + " scene_done=" + string(global.demo_scene_done)
          + " players=" + string(array_length(mp_players()))
          + " box2=" + ((mp_sync_get("demo:box2") == noone) ? "none" : "yes")
          + " known2=" + string(!is_undefined(mp_sync_entry("demo:box2"))) + " room=" + room_get_name(room)
          + " running=" + string(mp_scene_running("demo_scene")) + " text=" + string(instance_exists(obj_writer))
          + " marker=" + ((mk == noone) ? "none" : string(mk.lit)) + " mkowner=" + string(mp_sync_owner("demo:marker@" + room_get_name(room)))
          + " changes=" + string(global.demo_changes);
    mp_log(s);
}

function demo_box_draw()
{
    if (!variable_instance_exists(id, "colour")) colour = c_white;
    draw_set_color(colour);
    draw_rectangle(x, y, x + 24, y + 24, false);
    draw_set_color(c_white);
}

function demo_marker_draw()
{
    draw_set_color((variable_instance_exists(id, "lit") && lit > 0) ? c_yellow : c_gray);
    draw_circle(x, y, 6, false);
    draw_set_color(c_white);
}
