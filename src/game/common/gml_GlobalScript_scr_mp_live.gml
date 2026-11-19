/// DeltaCoop — liveness: is another player's GAME still running (not only their sidecar)?
///
/// `online` in the lobby means the player's sidecar is connected. A game that froze behind a running
/// sidecar looked present for good: the sidecar keeps relaying its last state, so page barriers, votes,
/// scene completion and battle turns could wait for it (playtest 2026-11-20, item 9). Every game now sends
/// a small HEARTBEAT from its own step (game message 51, unreliable, twice a second); any game message
/// counts as a sign of life. A player is RESPONSIVE while online and heard from in the last few seconds.
/// Every co-op wait asks mp_present(pid) - an unresponsive player is skipped, never waited for; they keep
/// their character and slot, and are waited for again as soon as their game answers.

function MP_LIVE_TIMEOUT() { return 4000; }        // ms without a sign of life
function MP_LIVE_GRACE()   { return 8000; }        // ms after a player came online before we expect one

function mp_live_init()
{
    global.mp_live_seen = ds_map_create();          // pid -> current_time of the last message from their game
    global.mp_live_since = ds_map_create();         // pid -> current_time they (re)appeared online
    global.mp_live_state = ds_map_create();         // pid -> last logged state (true responsive)
    global.mp_live_sent = 0;
}

/// Any game message from `from` (mp_on_msg): their game is running.
function mp_live_heard(from)
{
    ds_map_replace(global.mp_live_seen, from, current_time);
}

/// Lobby update: remember when each player (re)appeared online (grace period before a first heartbeat).
function mp_live_lobby(old_members, new_members)
{
    for (var i = 0; i < array_length(new_members); i++)
    {
        var nm = new_members[i];
        if (!nm.online) continue;
        var was = false;
        for (var j = 0; j < array_length(old_members); j++) if (old_members[j].pid == nm.pid && old_members[j].online) was = true;
        if (!was || !ds_map_exists(global.mp_live_since, nm.pid)) ds_map_replace(global.mp_live_since, nm.pid, current_time);
    }
}

/// Is player pid's game running and answering? (Always true for ourselves; false when offline.)
function mp_responsive(pid)
{
    var m = mp_member(pid);
    if (is_undefined(m) || !m.online) return false;
    if (pid == global.mp_local_id) return true;
    var seen = ds_map_find_value(global.mp_live_seen, pid);
    if (!is_undefined(seen) && current_time - seen <= MP_LIVE_TIMEOUT()) return true;
    var since = ds_map_find_value(global.mp_live_since, pid);
    // just came online (or we just started): give their game time for a first sign of life
    if (is_undefined(since)) { ds_map_replace(global.mp_live_since, pid, current_time); return true; }
    return current_time - since <= MP_LIVE_GRACE() && (is_undefined(seen) || seen < since);
}

/// The one test every co-op wait uses.
function mp_present(pid)
{
    return mp_responsive(pid);
}

/// Every frame: our heartbeat, and a log line when another game stops / starts answering.
function mp_live_step()
{
    if (!mp_active()) exit;
    global.mp_live_sent += 1;
    if (global.mp_live_sent >= 15)
    {
        global.mp_live_sent = 0;
        var b = mp_msg_begin(51);
        buffer_write(b, buffer_u32, global.mp_frames);
        mp_msg_send(0, 0);
    }
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
    {
        var pid = m[i].pid;
        if (pid == global.mp_local_id || !m[i].online) { ds_map_delete(global.mp_live_state, pid); continue; }
        var r = mp_responsive(pid);
        var was = ds_map_find_value(global.mp_live_state, pid);
        if (is_undefined(was)) { ds_map_replace(global.mp_live_state, pid, r); continue; }
        if (was == r) continue;
        ds_map_replace(global.mp_live_state, pid, r);
        if (!r)
        {
            mp_log("P" + string(pid) + "'s game is not responding (" + string(MP_LIVE_TIMEOUT() div 1000) + " s) - nobody waits for it");
            mp_toast_show(mp_player_name(pid) + "'s game is not responding - carrying on");
            mp_api_fire("player_unresponsive", pid);
        }
        else
        {
            mp_log("P" + string(pid) + "'s game is responding again");
            mp_api_fire("player_responsive", pid);
        }
    }
}
