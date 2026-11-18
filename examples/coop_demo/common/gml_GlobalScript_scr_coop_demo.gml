/// Example DeltaCoop SDK mod (API 3): "coop_demo".
/// - a synced object: a coloured box the host spawns; its owner moves it, every game shows it;
/// - ownership hand-over to another player;
/// - a mod scene: every game shows the same text at once, the party finishes it together;
/// - lifecycle callbacks instead of hooks, events, compatibility registration.
/// The test driver calls the demo_* functions with "call:NAME"; a real mod would bind keys.

function demo_init()
{
    if (!mp_api_register("coop_demo", "1.0", 3)) { mp_log("coop_demo needs DeltaCoop API 3"); exit; }
    global.demo_scene_runs = 0;
    global.demo_scene_done = 0;
    mp_scene_on("demo_scene", function(data)
    {
        global.demo_scene_runs += 1;
        mp_log("demo: scene runs here (" + string(data.line) + ")");
        mp_say([data.line, "* The whole party sees this."], { face: 0 });
    });
    mp_scene_on_done("demo_scene", function(data)
    {
        global.demo_scene_done += 1;
        mp_log("demo: scene finished for the whole party");
    });
    mp_on("step", function(frame)
    {
        // a scene ends in this game when its text has closed
        if (mp_scene_running("demo_scene") && global.mp_scene.ended == false && frame mod 5 == 0
            && !instance_exists(obj_dialoguer) && !instance_exists(obj_writer) && global.mp_scene_t > 10)
            mp_scene_end("demo_scene");
        if (mp_scene_running("demo_scene")) global.mp_scene_t += 1; else global.mp_scene_t = 0;
    });
    global.mp_scene_t = 0;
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
function demo_scene() { mp_scene_start("demo_scene", { line: "* Hello from the demo scene." }); }
function demo_hello() { mp_event_send("demo_hello", { text: "hi" }); }
function demo_destroy() { mp_sync_destroy("demo:box"); }
function demo_register_other_version() { array_push(global.mp_mods, { name: "coop_demo_extra", version: "2.0" }); }

function demo_dump()
{
    var b = mp_sync_get("demo:box");
    var s = "DEMO box=" + ((b == noone) ? "none" : (string(round(b.x)) + "," + string(round(b.y)) + " colour=" + string(b.colour)))
          + " owner=" + string(mp_sync_owner("demo:box")) + " mine=" + string(mp_sync_is_mine("demo:box"))
          + " scene_runs=" + string(global.demo_scene_runs) + " scene_done=" + string(global.demo_scene_done)
          + " players=" + string(array_length(mp_players()))
          + " box2=" + ((mp_sync_get("demo:box2") == noone) ? "none" : "yes")
          + " known2=" + string(!is_undefined(mp_sync_entry("demo:box2"))) + " room=" + room_get_name(room)
          + " running=" + string(mp_scene_running("demo_scene")) + " text=" + string(instance_exists(obj_writer));
    mp_log(s);
}

function demo_box_draw()
{
    if (!variable_instance_exists(id, "colour")) colour = c_white;
    draw_set_color(colour);
    draw_rectangle(x, y, x + 24, y + 24, false);
    draw_set_color(c_white);
}
