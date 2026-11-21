/// DeltaCoop — music and looping sounds when DeltaCoop moves a game to another room (milestone 42).
///
/// Playtest 2026-11-21 (06:48, room_castle_outskirts): the guest still heard the previous room's music and the
/// Lancer slide's looping sound. Room 43's slide scene (obj_lancerslideevent) ends with snd_stop(slidesfx),
/// snd_free(global.currentsong[0]) and room_goto_next(). The host's slide ended first and the host left; the
/// guest's slide was still running, and DeltaCoop's room follow moved the guest - skipping that cleanup. In the
/// next room the music object starts its song only `if (!snd_is_playing(global.currentsong[1]))` (every
/// chapter's obj_musicer_*), so the old song kept playing and the slide loop never stopped.
///
/// Lifecycle rules (only when DeltaCoop itself changes a game's room - the room follow, warps, a battle's room;
/// the game's own doors and scenes clean up themselves, single player is unchanged):
///   * LOOPING SOUNDS: loops started with the game's snd_loop() are remembered with the room they started in;
///     those of the room being left that still play are stopped (what the room's own exit would have done).
///     Music is not a snd_loop (it is a stream, mus_loop) and is never touched by this rule.
///   * MUSIC: the HOST announces which song it plays (game message 67 MUSIC: song file, volume, pitch; on every
///     change, again every 5 s). Songs are named by the file snd_init() opened. Leaving a room: a song that is
///     the host's song keeps playing (no restart across rooms); a different one is stopped and freed, so the
///     next room's own music object starts the right one.
///   * Settled in the host's room, no scene, battle or mirrored store, and our song still differs from the
///     host's for 3 s: ours is stopped and the host's song started (same file, volume, pitch). Never during a
///     scene copy (scenes play their own music at their own time).

function mp_audio_init()
{
    global.mp_snd_files = ds_map_create();    // stream -> song file (snd_init)
    global.mp_snd_loops = [];                 // [{ inst, rm }] loops started with snd_loop
    global.mp_mus_host = { known: false, seq: 0, rm: -1, file: "", vol: 1, pitch: 1 };   // guest: the host's song
    global.mp_mus_sent = "";                  // host: what we announced
    global.mp_mus_sent_t = 0;
    global.mp_mus_seq = 0;
    global.mp_mus_off_t = -1;                 // guest: since when our song differs from the host's (settled)
}

/// snd_init (hook): remember the file of a new stream.
function mp_snd_init_note(stream, file)
{
    try { if (variable_global_exists("mp_snd_files")) ds_map_replace(global.mp_snd_files, stream, string(file)); }
    catch (e) { mp_error("mp_snd_init_note", e); }
}

/// snd_loop (hook): remember a looping sound and its room; returns the sound instance unchanged.
function mp_snd_loop_note(inst)
{
    try
    {
        if (variable_global_exists("mp_snd_loops"))
        {
            var keep = [];
            for (var i = 0; i < array_length(global.mp_snd_loops); i++)
                if (audio_is_playing(global.mp_snd_loops[i].inst)) array_push(keep, global.mp_snd_loops[i]);
            array_push(keep, { inst: inst, rm: room });
            global.mp_snd_loops = keep;
        }
    }
    catch (e) { mp_error("mp_snd_loop_note", e); }
    return inst;
}

/// Our current song: its file, "" (nothing playing) or "?" (a song plays that was not opened with snd_init -
/// never stopped or replaced on its account).
function mp_mus_current()
{
    if (!variable_global_exists("currentsong") || !is_array(global.currentsong) || array_length(global.currentsong) < 2) return "";
    var inst = global.currentsong[1];
    if (!is_real(inst) && !is_int32(inst) && !is_int64(inst)) return "";
    if (!audio_is_playing(inst)) return "";
    var f = ds_map_find_value(global.mp_snd_files, global.currentsong[0]);
    return is_undefined(f) ? "?" : f;
}

function mp_mus_stop_ours(why)
{
    var f = mp_mus_current();
    if (variable_global_exists("currentsong") && is_array(global.currentsong) && array_length(global.currentsong) >= 2)
    {
        snd_stop(global.currentsong[1]);
        snd_free(global.currentsong[0]);
    }
    mp_log("audio: stopped our song " + ((f == "") ? "(unknown)" : f) + " - " + why);
}

// ---------------------------------------------------------------- DeltaCoop moves us to another room

/// Called right before DeltaCoop's own room_goto (the room follow): clean up what the room's own exit would have.
function mp_audio_leaving(dest)
{
    if (!mp_active()) exit;
    // looping sounds of this room
    var keep = [];
    var stopped = 0;
    for (var i = 0; i < array_length(global.mp_snd_loops); i++)
    {
        var l = global.mp_snd_loops[i];
        if (!audio_is_playing(l.inst)) continue;
        if (l.rm == room) { audio_stop_sound(l.inst); stopped++; } else array_push(keep, l);
    }
    global.mp_snd_loops = keep;
    if (stopped > 0) mp_log("audio: stopped " + string(stopped) + " looping sound(s) of " + room_get_name(room) + " (we were moved to another room)");
    // music: keep the host's song, stop another one so the next room starts its own
    if (mp_is_host()) exit;
    var h = global.mp_mus_host;
    var mine = mp_mus_current();
    if (h.known && h.file != "?" && mine != "" && mine != "?" && mine != h.file) mp_mus_stop_ours("the host plays " + ((h.file == "") ? "no song" : h.file) + " (moved to " + room_get_name(dest) + ")");
}

// ---------------------------------------------------------------- the host's song

/// Host, every frame: announce our song when it changes (and every 5 s).
function mp_mus_host_step()
{
    if (!mp_active() || !mp_is_host()) exit;
    var f = mp_mus_current();
    var vol = 1, pitch = 1;
    if (f != "" && f != "?")
    {
        var inst = global.currentsong[1];
        var mv = (variable_global_exists("flag") && global.flag[16] > 0.01) ? global.flag[16] : 1;
        vol = audio_sound_get_gain(inst) / mv;
        pitch = audio_sound_get_pitch(inst);
    }
    var sig = string(room) + "|" + f;
    if (sig == global.mp_mus_sent && current_time - global.mp_mus_sent_t < 5000) exit;
    global.mp_mus_sent = sig;
    global.mp_mus_sent_t = current_time;
    global.mp_mus_seq = (global.mp_mus_seq mod 65000) + 1;
    var b = mp_msg_begin(67);
    buffer_write(b, buffer_u16, global.mp_mus_seq);
    buffer_write(b, buffer_u16, room);
    buffer_write(b, buffer_string, f);
    buffer_write(b, buffer_f32, clamp(vol, 0, 2));
    buffer_write(b, buffer_f32, pitch);
    mp_msg_send(1, 0);
}

function mp_mus_on(from, buf)
{
    var seq = buffer_read(buf, buffer_u16);
    var rm = buffer_read(buf, buffer_u16);
    var f = buffer_read(buf, buffer_string);
    var vol = buffer_read(buf, buffer_f32);
    var pitch = buffer_read(buf, buffer_f32);
    mp_mus_take(from, seq, rm, f, vol, pitch);
}

/// The host's song (testable without a buffer). Older numbers (late) are dropped.
function mp_mus_take(from, seq, rm, f, vol, pitch)
{
    if (from != 1 || mp_is_host()) return false;
    var h = global.mp_mus_host;
    if (h.known && seq <= h.seq && h.seq - seq < 30000) return false;
    global.mp_mus_host = { known: true, seq: seq, rm: rm, file: f, vol: vol, pitch: pitch };
    return true;
}

/// Guest, every frame: settled in the host's room and our song still differs for 3 s - take the host's.
function mp_mus_guest_step()
{
    if (!mp_active() || mp_is_host()) exit;
    var h = global.mp_mus_host;
    var settled = h.known && h.rm == room && global.mp_world_ready && instance_exists(obj_mainchara)
                  && !mp_ev_busy() && !mp_in_battle() && !global.mp_sbx.on && mp_present(1);
    var mine = mp_mus_current();
    if (!settled || mine == h.file || mine == "?" || h.file == "?") { global.mp_mus_off_t = -1; exit; }
    if (global.mp_mus_off_t < 0) { global.mp_mus_off_t = current_time; exit; }
    if (current_time - global.mp_mus_off_t < 3000) exit;
    global.mp_mus_off_t = -1;
    if (mine != "") mp_mus_stop_ours("the host plays " + ((h.file == "") ? "no song" : h.file) + " here");
    if (h.file != "")
    {
        global.currentsong[0] = snd_init(h.file);
        global.currentsong[1] = mus_loop_ext(global.currentsong[0], h.vol, h.pitch);
        mp_log("audio: playing the host's song " + h.file);
    }
}

function mp_audio_step()
{
    try { mp_mus_host_step(); mp_mus_guest_step(); }
    catch (e) { mp_error("mp_audio_step", e); }
}
