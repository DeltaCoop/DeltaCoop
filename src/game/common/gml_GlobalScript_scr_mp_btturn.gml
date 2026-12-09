/// DeltaCoop — the battle turn under the host (0.12, playtest 2026-11-22).
///
/// Three things the host decides in a co-op battle, in every chapter:
///
/// 1. WHEN THE ENEMIES' SPEECH ENDS AND THEIR ATTACK BEGINS. The game's enemy turn starts with global.mnfight = 1:
///    each enemy says its line (a bubble, obj_writer) and counts `talktimer` up to `talkmax`; Z ends the bubbles
///    early (scr_blconskip: button1_p() && talktimer > N, or the enemy's own copy of that code); then mnfight = 2
///    (chapters 3-5: 1.5, then 2) and the attack starts. Each game did this with its OWN Z and its own timer, so
///    one game could be in the attack while the other still showed the bubble (the playtest's report).
///    Now, in a session: no game's Z touches the talk phase (taken out of the input, sent to the host as a
///    request); every game holds its talking enemies just before the end (talktimer <= talkmax - 2, clamped
///    each frame - the game's own code never sees its timer run out); the HOST releases the turn - when its
///    own timer would have ended the talk, or on a Z of a player in the battle (once the game's own skip
///    threshold of 15 frames is passed) - and tells everybody (BT-ATTACK, message 69: battle id + turn). Every
///    game applies the release for exactly that battle and turn, once: talktimer = talkmax, and the game's own
///    code ends the bubbles and starts the attack. A release that arrives early is kept for its turn; a late or
///    repeated one (an older turn, another battle) does nothing.
///    Enemies whose talk does not use talktimer (a boss's own scene, scr_blconskip(-1): "when the bubble is
///    gone") still end it by their own code; the host then sends the release at once so no game waits.
///
/// 2. THE RANDOM NUMBERS OF THE TURN. The game draws gameplay randomness from GameMaker's one generator: the
///    attack bars' layout (obj_attackpress Create - reseed 1, scr_mp_battle), the enemies' targets and lines at
///    the start of their turn, the attack's choice and bullet patterns, ACT outcomes. Since 0.7 every game
///    re-seeded at a few points from the battle's seed (BT-GO) - but the number of random calls BETWEEN those
///    points depended on how long each phase lasted in that game (a bubble skipped earlier, a menu choice made
///    a few frames later), so the attack could come out different. Now the generator is re-seeded
///    * at the release of the attack, in the same frame the game's own code starts it (seed + battle, turn, 3);
///    * every frame of a phase whose length differs between the games - the command menu (myfight 0), the
///      talk phase being held (mnfight 1), the action/ACT text (myfight 3) - with a value that only changes
///      with the turn and with the presses every game replays (menu presses), so the frame in which a game
///      leaves that phase starts from the same state everywhere, however long the phase took there.
///    Cosmetic randomness inside those phases repeats between presses (an idle effect redraws the same
///    random offsets) - no gameplay value depends on it. Single player: nothing is re-seeded.
///
/// 3. WHO PRESSES C DURING AN ACT (myfight 3). Several enemies' ACTs read the C key (chapter 1's Bloxer: "Press
///    [C] to choose: 1 HEAD, 2 BODY, 3 LEGS", chapters 2-4: Berdly, Queen, Rouxls, Ribbick, Guei...). The
///    battle-text rule of 0.11 (milestone 44) took C out of every game's input while a battle text was
///    showing - the Bloxer's text stays up during its puzzle, so NOBODY could press C (softlock, screenshot
///    02:56). Now C during an ACT belongs to the player commanding Kris (the ACT command's owner, the same
///    answer in every game): their C presses are sent with the ACT frame they happened on (BT-ACTKEY, message
///    68) and replayed in the other games at that same ACT frame (the puzzle's moving parts are drawn from the
///    frame count, so the same press picks the same part); everybody else's C is taken out.
///    The ACT itself starts a few frames apart in the games (the last menu press reaches each game at its own
///    time), so a replayed press can land on another frame of the minigame (measured: 4 ACT frames - the guest's
///    third part was not picked in its own game, the host's replay picked one). So during an ACT the actor's game
///    is also the authority for the enemies' state: 3 frames after each of its C presses, and twice a second, it
///    sends every enemy variable (numbers and number arrays) that changed since the ACT began (BT-ACTSTATE,
///    message 71); the other games apply them to the same enemy (its battle slot) - the parts chosen, the order,
///    the result are the actor's everywhere.

function mp_btturn_init()
{
    global.mp_btk_q = [];                   // ACT keys from the actor, not yet replayed: [{ bid, turn, f, mask, t }]
}

// ---------------------------------------------------------------- enemies talking

/// The enemies that are saying their line now (talked == 1 and a talk timer), in this game.
function mp_bta_talkers()
{
    var out = [];
    var mp = asset_get_index("obj_monsterparent");
    if (mp < 0) return out;
    with (mp)
    {
        if (!variable_instance_exists(id, "talked") || talked != 1) continue;
        if (!variable_instance_exists(id, "talktimer") || !variable_instance_exists(id, "talkmax")) continue;
        if (!is_real(talktimer) || !is_real(talkmax)) continue;
        array_push(out, id);
    }
    return out;
}

/// Is a battle text waiting for Z (a page that stops)? Then Z belongs to the shared dialogue, not to the talk.
function mp_bta_text_waits()
{
    var w = false;
    with (obj_writer) if (halt != 0) w = true;
    return w;
}

/// Begin Step of a co-op battle (mp_bt_step_begin), after the turn count: hold, release, re-seed.
function mp_bta_step(my, mn)
{
    var b = global.mp_bt;
    // the talk phase that a game ended by its own code (no talk timer): the host lets everybody go
    if (b.last_mn_bta == 1 && mn != 1 && mn >= 0 && b.atk_rel != b.turn)
    {
        b.atk_rel = b.turn;
        if (mp_is_host())
        {
            mp_bta_send(1, b.id, b.turn, 0);
            mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": attack started by the game's own code (no talk timer) - everybody goes");
        }
        else if (b.atk_host_rel < b.turn) mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": attack started here before the host's release (the enemy's own code)");
        mp_bt_reseed(3);
    }
    b.last_mn_bta = mn;
    if (mn == 1 && b.atk_rel != b.turn)
    {
        var tk = mp_bta_talkers();
        if (array_length(tk) > 0)
        {
            var ends = false, maxt = 0;
            for (var i = 0; i < array_length(tk); i++)
            {
                var e = tk[i];
                if (e.talktimer >= e.talkmax - 2) ends = true;
                maxt = max(maxt, e.talktimer);
            }
            var go = false;
            if (mp_is_host())
            {
                if (ends) go = true;
                else if (b.atk_skip == b.turn && maxt > 15) go = true;
                if (go)
                {
                    mp_bta_send(1, b.id, b.turn, 0);
                    mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": host releases the attack (" + (ends ? "talk over" : "skipped") + ")");
                }
            }
            else
            {
                if (b.atk_wait_t == 0) b.atk_wait_t = current_time;
                var waited = current_time - b.atk_wait_t;
                if (b.atk_host_rel >= b.turn) go = true;
                else if (mp_bt_catching_up()) go = true;             // replaying turns the others already lived
                else if (!ds_map_exists(b.parts, 1) && waited > 1500)
                {
                    // the host's game is not in this battle (cannot release it): our own timer decides
                    if (ends) { go = true; mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": the host is not in this battle - the talk ends here by itself"); }
                }
                else if (waited > 8000 && (mp_host_lost() || !mp_present(1))) { go = true; mp_log("battle: no attack release from the host in 8 s (host away) - going on here"); }
                else if (waited > 15000) { go = true; mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": no attack release from the host in 15 s - going on here (never a softlock)"); }
            }
            if (go)
            {
                b.atk_rel = b.turn;
                b.atk_wait_t = 0;
                mp_bt_reseed(3);
                var chk = irandom(999999);                   // the attack's first random number, for the log (then re-seeded)
                mp_bt_reseed(3);                             // same generator state as the attack starts everywhere
                mp_log("battle " + string(b.id) + " turn " + string(b.turn) + ": attack begins (random check " + string(chk) + ")");
                for (var i = 0; i < array_length(tk); i++) with (tk[i]) talktimer = talkmax;
                exit;
            }
            // held: the game's own code adds 1 this frame and must not reach talkmax
            for (var i = 0; i < array_length(tk); i++) with (tk[i]) talktimer = min(talktimer, talkmax - 2);
        }
    }
    // phases whose length differs between the games: the same generator state in every frame of them
    if (my == 0 && mn == 0) mp_bt_reseed_phase(10, b.seq + b.injected);
    else if (mn == 1 && b.atk_rel != b.turn) mp_bt_reseed_phase(11, 0);
    else if (my == 3) mp_bt_reseed_phase(12, 0);
}

/// Seed for a phase of this battle turn (battle seed, turn, phase, a count every game shares).
function mp_bt_reseed_phase(k, n)
{
    if (!mp_bt_coop()) exit;
    var b = global.mp_bt;
    random_set_seed((b.seed + (b.turn * 7919) + (k * 104729) + (n * 15485863)) mod 2147483647);
}

/// Input gate: Z during the talk phase is the host's to apply. A player in the battle asks for it.
function mp_bta_input()
{
    if (!mp_bt_coop() || !instance_exists(obj_battlecontroller)) exit;
    var b = global.mp_bt;
    if (global.mnfight != 1 || b.atk_rel == b.turn) exit;
    if (array_length(mp_bta_talkers()) == 0 || mp_bta_text_waits()) exit;
    var z = global.input_pressed[4] || global.input_pressed[7];
    global.input_pressed[4] = 0; global.input_pressed[7] = 0;
    if (!z || mp_spectating()) exit;
    if (b.atk_ask == b.turn) exit;                                   // asked once this turn
    b.atk_ask = b.turn;
    if (mp_is_host()) b.atk_skip = b.turn;
    else mp_bta_send(0, b.id, b.turn, 255);
}

/// Message 69 BT-ATTACK: u8 op (0 = a player asks the host to end the talk, 1 = the host's release), u16 battle,
/// u16 turn.
function mp_bta_send(op, bid, turn, target)
{
    var m = mp_msg_begin(69);
    buffer_write(m, buffer_u8, op);
    buffer_write(m, buffer_u16, bid);
    buffer_write(m, buffer_u16, turn);
    mp_msg_send(1, target);
    if (op == 1) mp_bt_log_own(69);                              // a returning player's catch-up replays it
}

function mp_bta_on(from, buf)
{
    var op = buffer_read(buf, buffer_u8);
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var b = global.mp_bt;
    if (b.id == 0 || bid != b.id) exit;                              // another battle (late, or not ours yet)
    if (op == 0)
    {
        if (!mp_is_host() || !mp_bt_participant(from) || turn != b.turn) exit;
        b.atk_skip = turn;
        exit;
    }
    if (from != 1 || mp_is_host()) exit;                             // releases come from the host only
    b.atk_host_rel = max(b.atk_host_rel, turn);                      // older / repeated: nothing changes
}

// ---------------------------------------------------------------- C during an ACT

/// The enemies' variables at the start of the ACT (actor's game): { "slot": { name: value } }.
function mp_btk_snap()
{
    global.mp_btk_base = {};
    var mo = asset_get_index("obj_monsterparent");
    if (mo < 0) exit;
    with (mo)
    {
        if (!variable_instance_exists(id, "myself")) continue;
        var vals = {};
        var names = variable_instance_get_names(id);
        for (var i = 0; i < array_length(names); i++)
        {
            var v = variable_instance_get(id, names[i]);
            if (mp_btk_sendable(v)) variable_struct_set(vals, names[i], mp_btk_copy(v));
        }
        variable_struct_set(global.mp_btk_base, string(myself), vals);
    }
}

function mp_btk_sendable(v)
{
    if (is_real(v) || is_int32(v) || is_int64(v) || is_bool(v)) return true;
    if (!is_array(v) || array_length(v) > 64) return false;
    for (var i = 0; i < array_length(v); i++) if (!(is_real(v[i]) || is_int32(v[i]) || is_int64(v[i]) || is_bool(v[i]))) return false;
    return true;
}

function mp_btk_copy(v)
{
    if (!is_array(v)) return v;
    var o = array_create(array_length(v));
    array_copy(o, 0, v, 0, array_length(v));
    return o;
}

function mp_btk_same(a, b)
{
    if (is_array(a) != is_array(b)) return false;
    if (!is_array(a)) return a == b;
    if (array_length(a) != array_length(b)) return false;
    for (var i = 0; i < array_length(a); i++) if (a[i] != b[i]) return false;
    return true;
}

/// Actor's game: every enemy variable that changed since the ACT began (message 71).
function mp_btk_send_state()
{
    if (!variable_global_exists("mp_btk_base")) exit;
    var mo = asset_get_index("obj_monsterparent");
    if (mo < 0) exit;
    var b = global.mp_bt;
    var m = mp_msg_begin(71);
    buffer_write(m, buffer_u16, b.id);
    buffer_write(m, buffer_u16, b.turn);
    var nmon = 0;
    var pos_n = buffer_tell(m);
    buffer_write(m, buffer_u8, 0);
    with (mo)
    {
        if (!variable_instance_exists(id, "myself")) continue;
        var base = variable_struct_exists(global.mp_btk_base, string(myself)) ? variable_struct_get(global.mp_btk_base, string(myself)) : {};
        var names = variable_instance_get_names(id);
        var ch = [];
        for (var i = 0; i < array_length(names); i++)
        {
            var v = variable_instance_get(id, names[i]);
            if (!mp_btk_sendable(v)) continue;
            if (variable_struct_exists(base, names[i]) && mp_btk_same(variable_struct_get(base, names[i]), v)) continue;
            array_push(ch, names[i]);
        }
        if (array_length(ch) == 0) continue;
        nmon++;
        buffer_write(m, buffer_u8, myself);
        buffer_write(m, buffer_u8, min(array_length(ch), 255));
        for (var i = 0; i < min(array_length(ch), 255); i++)
        {
            var v = variable_instance_get(id, ch[i]);
            buffer_write(m, buffer_string, ch[i]);
            if (is_array(v))
            {
                buffer_write(m, buffer_u8, 1);
                buffer_write(m, buffer_u8, array_length(v));
                for (var j = 0; j < array_length(v); j++) buffer_write(m, buffer_f64, v[j]);
            }
            else { buffer_write(m, buffer_u8, 0); buffer_write(m, buffer_f64, v); }
        }
    }
    if (nmon == 0) { buffer_seek(global.mp_buf, buffer_seek_start, 0); exit; }      // nothing changed: nothing sent
    buffer_poke(m, pos_n, buffer_u8, nmon);
    mp_msg_send(1, 0);
}

/// Another game: the actor's enemy state for this ACT, applied to the same enemies (by battle slot).
function mp_btk_on_state(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var nmon = buffer_read(buf, buffer_u8);
    var b = global.mp_bt;
    var ok = (from == mp_btk_actor()) && (b.id != 0 && bid == b.id) && turn == b.turn && global.myfight == 3 && from != global.mp_local_id;
    var mo = asset_get_index("obj_monsterparent");
    var applied = 0;
    for (var k = 0; k < nmon; k++)
    {
        var slot = buffer_read(buf, buffer_u8);
        var n = buffer_read(buf, buffer_u8);
        var inst = noone;
        if (ok && mo >= 0) with (mo) if (variable_instance_exists(id, "myself") && myself == slot) inst = id;
        for (var i = 0; i < n; i++)
        {
            var nm = buffer_read(buf, buffer_string);
            var kind = buffer_read(buf, buffer_u8);
            var v;
            if (kind == 1)
            {
                var len = buffer_read(buf, buffer_u8);
                v = array_create(len);
                for (var j = 0; j < len; j++) v[j] = buffer_read(buf, buffer_f64);
            }
            else v = buffer_read(buf, buffer_f64);
            if (inst != noone) { variable_instance_set(inst, nm, v); applied++; }
        }
    }
    if (!ok && from != mp_btk_actor()) mp_log("battle: dropped P" + string(from) + "'s ACT state (not the actor)");
}

/// Who presses for an ACT: the player commanding Kris (ACT is Kris's command; nobody plays Kris: the host).
function mp_btk_actor()
{
    var s = mp_bt_slot_of(1);
    if (s < 0) return 1;
    return mp_bt_ctl(s);
}

/// Input gate (last): during an ACT only the actor's C reaches the game, in every game at the same ACT frame.
function mp_btk_input()
{
    if (!mp_bt_coop() || !instance_exists(obj_battlecontroller)) exit;
    var b = global.mp_bt;
    if (global.myfight != 3) { b.actf = 0; exit; }
    b.actf += 1;
    var actor = mp_btk_actor();
    if (actor == global.mp_local_id)
    {
        if (b.actf == 1) mp_btk_snap();
        if (b.actf == b.act_send_at || (b.actf mod 15) == 0) mp_btk_send_state();
        if (global.mp_raw_c)
        {
            b.act_send_at = b.actf + 3;
            // ours: the game gets it (an earlier gate may have taken it as a text key) and the others replay it
            global.input_pressed[6] = 1; global.input_held[6] = 1;
            var m = mp_msg_begin(68);
            buffer_write(m, buffer_u16, b.id);
            buffer_write(m, buffer_u16, b.turn);
            buffer_write(m, buffer_u16, min(b.actf, 65535));
            buffer_write(m, buffer_u8, 1);
            mp_msg_send(1, 0);
            mp_log("battle: our ACT key at ACT frame " + string(b.actf));
        }
        exit;
    }
    global.input_pressed[6] = 0; global.input_held[6] = 0; global.input_pressed[9] = 0; global.input_held[9] = 0;
    var q = global.mp_btk_q;
    var keep = [];
    var done = false;
    for (var i = 0; i < array_length(q); i++)
    {
        var e = q[i];
        if (e.bid != b.id || e.turn < b.turn || current_time - e.t > 15000) continue;      // another battle / turn: dropped
        if (!done && e.turn == b.turn && b.actf >= e.f)
        {
            global.input_pressed[6] = 1; global.input_held[6] = 1;                          // one press per frame, in order
            done = true;
            mp_log("battle: the actor's ACT key (ACT frame " + string(e.f) + ") replayed at ACT frame " + string(b.actf));
            continue;
        }
        array_push(keep, e);
    }
    global.mp_btk_q = keep;
}

function mp_btk_on(from, buf)
{
    // one read per statement (a struct literal's fields are not read in order)
    var e = {};
    e.bid = buffer_read(buf, buffer_u16);
    e.turn = buffer_read(buf, buffer_u16);
    e.f = buffer_read(buf, buffer_u16);
    e.mask = buffer_read(buf, buffer_u8);
    e.t = current_time;
    if (from != mp_btk_actor()) { mp_log("battle: dropped P" + string(from) + "'s ACT key (not the actor)"); exit; }
    var b = global.mp_bt;
    if (b.id != 0 && e.bid != b.id) exit;
    if (e.turn < b.turn) exit;
    array_push(global.mp_btk_q, e);
    if (array_length(global.mp_btk_q) > 60) array_delete(global.mp_btk_q, 0, 1);
}

/// Called from the input gate: a DeltaCoop failure is logged and the game's own behaviour is kept.
function mp_btturn_gate()
{
    try { mp_bta_input(); }
    catch (e) { mp_error("mp_bta_input", e); }
}

function mp_btturn_gate_last()
{
    try { mp_btk_input(); }
    catch (e) { mp_error("mp_btk_input", e); }
}
