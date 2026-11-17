/// Example DeltaCoop add-on: "wave".
/// Press V to wave: every other player sees "<name> waves!" and a shared counter of
/// all waves in this session goes up for everyone (host-authoritative shared variable).
/// Shows: mod registration, a custom reliable event, a shared variable, session events.

function wave_init()
{
    global.wave_count = 0;                                  // shared between all players
    if (!mp_api_register("coop_wave", "1.0", 1)) exit;      // needs DeltaCoop API >= 1
    mp_shared_track("wave_count", 0);
    mp_event_on("wave", function(from, data)
    {
        mp_toast_show(mp_player_name(from) + " waves! (" + string(data.total) + " so far)");
    });
    mp_on("player_joined", function(pid) { mp_toast_show("Say hi to " + mp_player_name(pid) + " with V"); });
    // Host-side rule: the counter may only ever go up.
    mp_shared_filter(function(from, name, i, j, value)
    {
        if (name == "wave_count") return value >= global.wave_count;
        return true;
    });
}

function wave_step()
{
    if (!mp_active()) exit;
    if (keyboard_check_pressed(ord("V")))
    {
        global.wave_count += 1;                             // DeltaCoop notices and syncs this
        mp_event_send("wave", { total: global.wave_count });
        mp_toast_show("You wave as " + mp_char_name(mp_my_char()));
    }
}
