/// DeltaCoop — one shared battle, every player at the controls of their own character.
///
/// The original battle (decompiled, Chapter 1/2) is a deterministic state machine
/// driven by input and by GameMaker's random generator:
///   global.myfight 0 = command menu (global.charturn = the party slot choosing,
///   scr_nexthero moves on), 1 = attack timing (obj_attackpress), 2/3 = actions,
///   then global.mnfight 1/2 = the enemies' turn with the SOUL (obj_heart).
/// Every game in the party runs the SAME battle; DeltaCoop keeps the copies in step:
///   * START: whoever's game starts a battle tells the host (BT-START); the host gives
///     it an id and a random SEED (BT-GO) and every other game enters the same
///     encounter through the game's own code (the touched enemy's own event, or
///     obj_encounterbasic). Everybody re-seeds the random generator at the same
///     points (attack bars, start of each enemy turn), so bolt layouts, enemy choices
///     and bullet patterns come out the same.
///   * COMMANDS: during the menu, only the CONTROLLER of the current slot may press
///     anything: the player who owns that character (characters nobody plays belong to
///     the Kris player, as in single player). Their presses are sent (BT-IN, with the
///     exact frame gaps) and injected into the other games' input, so the game's own
///     menu code makes the same choice everywhere. Others cannot touch that slot.
///   * ATTACK TIMING: each player presses Z for their own bar only (the game's own
///     per-character bolt check, scr_boltcheck). The owner's game resolves that bar
///     and sends the points (BT-BOLT); the others hold the bar until the result is in.
///   * RUDE BUSTER: only Susie's player times the extra Z; the result (BT-BUST) is
///     applied to the same bolt everywhere before it explodes.
///   * SOULS: each player steers their own soul (the game's obj_heart on their own
///     screen) and sees the others' souls in their colours (BT-SOUL, 20 Hz). A hit on
///     your soul hurts YOUR character. TP gained by grazing is added up (BT-GRAZE).
///   * The host sends a checkpoint at each new turn (BT-SYNC: enemy HP and mercy), and
///     keeps a log of the battle so a player whose connection dropped catches up.
///   * A player who is gone: their character DEFENDS each turn (safe, predictable)
///     until they are back; nobody waits forever.

function mp_bt_init()
{
    global.mp_bt = mp_bt_fresh();
    global.mp_bt_go = undefined;            // pending { id, enc, seed, rm, inst, t } to join
    global.mp_bt_touch_inst = noone;
    global.mp_bt_touch_obj = -1;            // the touched enemy's object, noted at the touch (its event destroys it)
    global.mp_bt_touch_key = "";            // ...and its key, the same in every game (scr_mp_enemy, 0.12)
    global.mp_bt_touch_frame = -1000;
    global.mp_bt_hback = 255;               // host: the battle's backdrop (1 / 0, 255 = not known)
    global.mp_bt_hspecial = 255;            // host: the battle's global.specialbattle (255 = not known)
    global.mp_bt_remote_start = false;
    global.mp_bt_hcur = 0;                  // host: current battle id (0 = none)
    global.mp_bt_hnext = 0;
    global.mp_bt_hseed = 0;
    global.mp_bt_henc = -1;
    global.mp_bt_hinst = noone;
    global.mp_bt_hobj = -1;
    global.mp_bt_hroom = -1;
    global.mp_bt_hkey = "";                 // host: the enemy key the current battle started from ("" = none)
    global.mp_bt_log = [];                  // host: [{ from, type, data }] for catch-up
    global.mp_bt_souls = ds_map_create();   // pid -> { x, y, t, ch, vis }
    // 0.10 (tasks 7, 9): a guest never starts a fight by itself; every game starts on the host's GO and
    // waits before the arena for the host's BEGIN
    global.mp_bt_req_inst = noone;          // guest: the enemy we asked the host about
    global.mp_bt_req_t = -100000;
    global.mp_bt_begun = 0;                 // the battle id the host said BEGIN for
    global.mp_bt_hbegun = 0;                // host: BEGIN sent for this battle id
    global.mp_bt_hstart_t = 0;              // host: when the current battle was defined
    global.mp_bt_hold_t = -1;               // when our game reached the arena's hold point (ms)
    global.mp_bt_go_follow = 0;             // guest: battle id we went to the battle's room for
}

function mp_bt_fresh()
{
    return {
        active: false, id: 0, seed: 0, enc: -1, turn: 0,
        last_my: -99, last_mn: -99,
        inq: [], seq: 0, gapc: 0, injw: 0, lastgap: 0, injected: 0,
        seen: ds_map_create(), parts: ds_map_create(),
        bolts: ds_map_create(), bust: ds_map_create(), sync: undefined,
        t0: 0, tadd: 0, topen: false, host_turn: 0, last_mhp: "", deadframes: 0, gameover: false, soul_timer: 0, autot: 0,
        joined: false,
        // 0.12 (scr_mp_btturn): the talk -> attack release of each turn, ACT frames
        atk_rel: -1, atk_host_rel: -1, atk_skip: -1, atk_ask: -1, atk_wait_t: 0, last_mn_bta: -99, actf: 0, act_send_at: -1
    };
}

function mp_bt_reset()
{
    var b = global.mp_bt;
    ds_map_destroy(b.seen); ds_map_destroy(b.parts); ds_map_destroy(b.bolts); ds_map_destroy(b.bust);
    global.mp_bt = mp_bt_fresh();
    ds_map_clear(global.mp_bt_souls);
    if (variable_global_exists("mp_soulbuf")) { ds_map_clear(global.mp_soulbuf); ds_map_clear(global.mp_dmg_seen); }
}

/// Co-op battle rules apply (a session with someone else in it, and a battle on).
function mp_bt_coop_do()
{
    return mp_active() && global.mp_bt.active && global.mp_bt.id != 0;
}

/// Our copy of the battle is behind the host's (we are replaying what we missed).
function mp_bt_catching_up()
{
    var b = global.mp_bt;
    return !mp_is_host() && b.turn < b.host_turn;
}

function mp_bt_reseed_do(k)
{
    if (!mp_bt_coop()) exit;
    random_set_seed((global.mp_bt.seed + (global.mp_bt.turn * 7919) + (k * 104729)) mod 2147483647);
}

/// Party slot (0..2) of a character in the current party, -1 if not in it.
function mp_bt_slot_of(ch)
{
    if (ch == 0) return -1;
    for (var s = 0; s < 3; s++) if (global.char[s] == ch) return s;
    return -1;
}

function mp_bt_in_battle(pid)
{
    if (pid == global.mp_local_id) return global.mp_bt.active;
    return ds_map_exists(global.mp_bt.parts, pid) && mp_present(pid);        // a frozen player's character DEFENDs
}

/// Who presses for party slot s, and whether it is the automatic safe state.
/// Same answer in every game: the lobby (ownership) + who joined this battle.
function mp_bt_ctl(s)
{
    var ch = global.char[s];
    var own = 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].char == ch && ch != 0) own = m[i].pid;
    if (own != 0 && mp_bt_in_battle(own)) return own;
    if (own == 0)
    {
        // nobody plays this character: the Kris player commands it, as in single player
        var k = mp_owner_of(1);
        if (k != 0 && mp_bt_in_battle(k)) return k;
        return 1;
    }
    return 1;                                   // the owner is away: the host runs the safe state
}

/// May player `pid` legitimately decide for party slot s? The owner (if in the
/// battle), the Kris player for characters nobody plays, or the host (the safe DEFEND /
/// fallback). Anything else is dropped, whatever the sender claims.
function mp_bt_may_command(pid, s)
{
    if (s < 0 || s > 2) return false;
    if (pid == 1) return true;
    var ch = global.char[s];
    var own = 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++) if (m[i].char == ch && ch != 0) own = m[i].pid;
    if (own != 0) return pid == own;
    return pid == mp_owner_of(1);
}

function mp_bt_auto(s)
{
    var ch = global.char[s];
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        if (m[i].char == ch && ch != 0) return !mp_bt_in_battle(m[i].pid);
    return false;
}

// ---------------------------------------------------------------- start / end

/// obj_chaseenemy / obj_overworldenemy_parent User Event 0 (hook): this enemy was touched in our game.
/// Returns true when the game's own event must NOT run now: a guest never starts a fight by itself - it asks
/// the host (BT-START) and its battle starts like everybody else's when the host's GO arrives (the join path
/// runs this enemy's own event then). Before 0.10 the guest started at once with no battle id and no seed;
/// if the host was already in another fight, the guest adopted that fight's id for a different encounter.
/// The host starts at once (it is the authority). Outside a session: the game's own event.
function mp_bt_touch_do(inst)
{
    global.mp_bt_touch_inst = inst;
    global.mp_bt_touch_obj = instance_exists(inst) ? inst.object_index : -1;
    global.mp_bt_touch_key = mp_en_key(inst);
    global.mp_bt_touch_frame = global.mp_frames;
    if (!mp_active() || mp_is_host() || global.mp_bt_remote_start || global.mp_bt.active) return false;
    if (!global.mp_world_ready) return false;
    // the host does not answer (lost / frozen): after 5 s the game's own event runs (never a softlock)
    if (global.mp_bt_req_inst == inst && current_time - global.mp_bt_req_t > 5000 && (mp_host_lost() || !mp_present(1)))
    {
        mp_log("battle: the host did not answer - starting encounter here");
        return false;
    }
    if (global.mp_bt_req_inst != inst || current_time - global.mp_bt_req_t > 2000)
    {
        global.mp_bt_req_inst = inst;
        global.mp_bt_req_t = current_time;
        var enc = mp_en_encounter(inst);
        mp_log("battle: asking the host to start encounter " + string(enc) + " (touched " + object_get_name(inst.object_index) + ")");
        var m = mp_msg_begin(31);
        buffer_write(m, buffer_s16, enc);
        buffer_write(m, buffer_u16, room);
        buffer_write(m, buffer_s32, inst);
        buffer_write(m, buffer_s16, inst.object_index);
        buffer_write(m, buffer_u8, 255);                 // backdrop / battle mode: not known before the fight begins
        buffer_write(m, buffer_u8, 255);
        buffer_write(m, buffer_string, global.mp_bt_touch_key);
        mp_msg_send(1, 255);
    }
    return true;
}

function mp_bt_step_begin()
{
    if (!mp_active()) exit;
    var b = global.mp_bt;
    if (!b.active || !instance_exists(obj_battlecontroller)) exit;
    var my = global.myfight;
    var mn = global.mnfight;
    if (my != b.last_my)
    {
        if (my == 0)
        {
            b.turn += 1;
            b.autot = 0;
            if (mp_is_host()) mp_bt_send_sync();
        }
        b.last_my = my;
    }
    if (mn != b.last_mn)
    {
        if (mn == 1) mp_bt_reseed(2);
        if (mn == 2) { b.t0 = global.tension; b.tadd = 0; b.topen = true; mp_bul_turn_start(); }
        if (b.last_mn == 2 && mn != 2)
        {
            // only what OUR soul grazed: TP the others sent during this turn is not ours to report
            var gain = global.tension - b.t0 - b.tadd;
            b.topen = false;
            if (gain > 0 && !mp_bt_catching_up())
            {
                var m = mp_msg_begin(26);
                buffer_write(m, buffer_u16, b.id);
                buffer_write(m, buffer_u16, b.turn);
                buffer_write(m, buffer_f32, gain);
                mp_msg_send(1, 0);
                mp_bt_log_own(26);
            }
        }
        b.last_mn = mn;
    }
    // Replaying turns we missed while disconnected: the others already lived through
    // them, so nothing that happens to our idle soul now may count (no damage, no TP).
    if (mp_bt_catching_up() && mn == 2) global.inv = max(global.inv, 5);
    // a player whose character is not in the story has no soul in this battle
    if (mp_spectating() && mn == 2) { global.inv = max(global.inv, 5); with (obj_heart) visible = false; }
    // host checkpoint for this turn
    if (!is_undefined(b.sync) && b.sync.turn == b.turn && my == 0 && !mp_is_host())
    {
        var sy = b.sync;
    // the host decides when the enemies' talk ends and the attack begins; the generator per phase (0.12)
    if (mp_bt_coop()) mp_bta_step(my, mn);
        for (var i = 0; i < 3; i++)
        {
            if (global.monster[i] && global.monsterhp[i] != sy.hp[i]) { mp_log("battle checkpoint: enemy " + string(i) + " hp " + string(global.monsterhp[i]) + " -> " + string(sy.hp[i])); global.monsterhp[i] = sy.hp[i]; }
            if (global.mercymod[i] != sy.mercy[i]) global.mercymod[i] = sy.mercy[i];
        }
        b.sync = undefined;
    }
}

function mp_bt_step()
{
    if (!mp_active()) { if (global.mp_bt.active) mp_bt_reset(); exit; }
    var b = global.mp_bt;
    var inb = instance_exists(obj_battlecontroller) || instance_exists(obj_encounterbasic);
    if (inb && !b.active)
    {
        b.active = true;
        b.enc = global.encounterno;
        b.joined = false;
        // The touched enemy: its object as noted at the touch - by now its own event has usually destroyed it
        // (playtest 2026-11-20 evening: the host sent object -1, so no guest could run "the same enemy's own
        // event"; they started a bare obj_encounterbasic - no backdrop - and kept their copy of the enemy, which
        // then caught Kris's player and started the same fight a second time).
        var si = mp_bt_start_info();
        var inst = si.inst, obj = si.obj, back = si.back, special = si.special, key = si.key;
        if (!global.mp_bt_remote_start)
        {
            mp_log("battle started here (encounter " + string(b.enc) + ((key != "") ? ", enemy " + key : "") + ")");
            if (mp_is_host()) mp_bt_host_start(global.mp_local_id, b.enc, room, inst, obj, back, special, key, true);
            else
            {
                var m = mp_msg_begin(31);
                buffer_write(m, buffer_s16, b.enc);
                buffer_write(m, buffer_u16, room);
                buffer_write(m, buffer_s32, inst);
                buffer_write(m, buffer_s16, obj);
                buffer_write(m, buffer_u8, back);
                buffer_write(m, buffer_u8, special);
                buffer_write(m, buffer_string, key);
                mp_msg_send(1, 255);
            }
        }
        else if (mp_is_host() && global.mp_bt_hcur != 0 && global.mp_bt_hback == 255)
        {
            // the host joined a battle a guest asked for: now its own game knows the backdrop and the mode
            global.mp_bt_hback = back; global.mp_bt_hspecial = special;
        }
        global.mp_bt_remote_start = false;
        if (!is_undefined(global.mp_bt_go) && global.mp_bt_go.enc == b.enc) mp_bt_adopt(global.mp_bt_go);
    }
    else if (!inb && b.active)
    {
        global.mp_bt_hold_t = -1;
        global.mp_bt_req_inst = noone;
        mp_log("battle over (enemy hp " + string(b.last_mhp) + ", tp " + string(global.tension) + ")");
        if (mp_is_host()) { global.mp_bt_hcur = 0; global.mp_bt_log = []; }
        mp_bt_reset();
        global.mp_bt_go = undefined;
        exit;
    }
    // join a battle another game started
    var g = global.mp_bt_go;
    if (!is_undefined(g) && !b.active)
    {
        if (g.rm != room && mp_bt_participant(global.mp_local_id) && current_time - g.t <= 15000 && room_exists(g.rm))
        {
            // the fight is in another room: a fighter goes there (task 9) - the host's room, where the host stands
            if (global.mp_bt_go_follow != g.id && is_undefined(global.mp_follow) && !mp_follow_blocked())
            {
                global.mp_bt_go_follow = g.id;
                var hs = mp_pst_get(1);
                mp_log("battle " + string(g.id) + " is in room " + room_get_name(g.rm) + " - going there");
                global.mp_follow = { rm: g.rm, entrance: 0, dark: global.darkzone, x: hs.x, y: hs.y, facing: 0, from: 1 };
            }
        }
        else if (current_time - g.t > 15000 || g.rm != room) { mp_log("could not join battle " + string(g.id)); global.mp_bt_go = undefined; }
        else if (instance_exists(obj_mainchara) && global.interact == 0 && !mp_dlg_mirror_active())
        {
            mp_log("joining the party's battle (encounter " + string(g.enc) + ((g.key != "") ? ", enemy " + g.key : "") + ")");
            global.mp_bt_remote_start = true;
            // the same enemy: OUR copy with the same key (0.12 - instance ids of enemies created at run time
            // differ between the games); the instance id only for a battle that has no key
            var ei = mp_en_find(g.key);
            if (ei == noone && g.key == "" && g.inst != noone && instance_exists(g.inst) && g.inst.object_index == g.obj) ei = g.inst;
            if (ei != noone && mp_en_is(ei)) mp_en_join(ei, g);          // its own "touched" event (or the plain encounter); our copy gone
            else if (ei != noone) with (ei) event_user(0);               // another kind of enemy (as before 0.12)
            else mp_bt_join_plain(g);
        }
        else if (global.interact == 5 && (global.mp_frames mod 60) == 0) mp_toast_show("The party is in a battle - close the menu to join");
    }
    if (!b.active) exit;
    // tell everyone we are in (once we know the battle id)
    if (b.id != 0 && !b.joined)
    {
        b.joined = true;
        ds_map_replace(b.parts, global.mp_local_id, true);
        var m = mp_msg_begin(35);
        buffer_write(m, buffer_u16, b.id);
        mp_msg_send(1, 0);
        mp_bt_log_own(35);
    }
    mp_bt_begin_step();
    mp_bt_apply_bolts();
    mp_bt_souls_send();
    if (instance_exists(obj_battlecontroller)) b.last_mhp = string(global.monsterhp[0]) + "," + string(global.monsterhp[1]) + "," + string(global.monsterhp[2]);
    // everyone is down in our copy (a hit in another game may have done it): game over here too
    if (instance_exists(obj_battlecontroller) && !b.gameover)
    {
        var alive = false;
        for (var s = 0; s < 3; s++) if (global.char[s] != 0 && global.hp[global.char[s]] > 0) alive = true;
        if (!alive) b.deadframes += 1; else b.deadframes = 0;
        if (b.deadframes > 3) { b.gameover = true; mp_log("party defeated - game over"); scr_gameover(); }
    }
}

/// Host, every frame of a battle: open the arena (BEGIN) once every present fighter's game has joined this
/// battle - or after 4 s (a game that cannot join must not hold the others). Sent once per battle, logged
/// for players who catch up.
function mp_bt_begin_step()
{
    if (!mp_is_host() || global.mp_bt_hcur == 0 || global.mp_bt_hbegun == global.mp_bt_hcur) exit;
    var b = global.mp_bt;
    if (!b.active || b.id != global.mp_bt_hcur) exit;
    var all_in = true;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
    {
        var pid = m[i].pid;
        if (pid == global.mp_local_id || !mp_present(pid) || !mp_bt_participant(pid)) continue;
        if (!ds_map_exists(b.parts, pid)) all_in = false;
    }
    var waited = current_time - global.mp_bt_hstart_t;
    if (!all_in && waited < 4000) exit;
    global.mp_bt_hbegun = global.mp_bt_hcur;
    global.mp_bt_begun = global.mp_bt_hcur;
    mp_log("host: battle " + string(global.mp_bt_hcur) + " BEGIN" + (all_in ? " (every fighter is in)" : " (not everybody joined in 4 s)"));
    var mb = mp_msg_begin(61);
    buffer_write(mb, buffer_u16, global.mp_bt_hcur);
    mp_msg_send(1, 0);
    mp_bt_log_own(61);
}

function mp_bt_on_begin(from, buf)
{
    if (from != 1) exit;
    var bid = buffer_read(buf, buffer_u16);
    if (global.mp_bt_begun == bid) exit;                      // repeated: nothing new
    global.mp_bt_begun = bid;
    mp_log("battle " + string(bid) + ": the host opened the arena");
}

/// Must our arena wait (obj_encounterbasic, just before the battle box)? Until we have the host's battle
/// (GO: id + seed) and the host's BEGIN for it. A guest that gets neither in 8 s goes on (logged).
function mp_bt_wait_begin()
{
    if (!mp_active()) return false;
    var b = global.mp_bt;
    if (!b.active) return false;
    if (global.mp_bt_hold_t < 0) global.mp_bt_hold_t = current_time;
    if (b.id != 0 && global.mp_bt_begun == b.id) return false;
    if (!mp_is_host() && current_time - global.mp_bt_hold_t > 8000)
    {
        if (global.mp_bt_begun != -1) mp_log("battle: no BEGIN from the host in 8 s - starting here");
        global.mp_bt_begun = -1;
        return false;
    }
    return true;
}

/// The battle that just began in our game: the touched enemy (instance and object, as noted at the touch, up
/// to 90 frames ago), whether the backdrop is up, and global.specialbattle.
function mp_bt_start_info()
{
    var recent = (global.mp_frames - global.mp_bt_touch_frame < 90);
    return { inst: recent ? global.mp_bt_touch_inst : noone, obj: recent ? global.mp_bt_touch_obj : -1, key: recent ? global.mp_bt_touch_key : "",
             back: mp_bt_has_backdrop() ? 1 : 0,
             special: variable_global_exists("specialbattle") ? clamp(global.specialbattle, 0, 254) : 255 };
}

/// Is a battle starting or on in our game (an enemy touched in the last 4 s, the encounter's intro, the battle)?
/// Scene detection leaves those to the battle system.
function mp_bt_starting()
{
    if (global.mp_frames - global.mp_bt_touch_frame < 120) return true;
    if (instance_exists(obj_encounterbasic) || mp_in_battle()) return true;
    return global.mp_bt.active;
}

/// Is the battle backdrop up (the grid the game's own battle starts create next to obj_encounterbasic)?
function mp_bt_has_backdrop()
{
    var bb = asset_get_index("obj_battleback");
    return bb >= 0 && instance_exists(bb);
}

/// Join the party's battle without the starter's enemy or scene (a scene's battle, or an enemy that is not in
/// our game): obj_encounterbasic, as the scene would create it - with the battle mode the starter's game had
/// (global.specialbattle: the end of the battle depends on it) and its backdrop (a scene creates obj_battleback
/// itself; without it the battle was fought over the bare room - playtest 2026-11-20 evening, 20:05).
/// back / special 255: not known (the starter's battle had not begun) - a backdrop, the mode left as it is.
function mp_bt_join_plain(g)
{
    global.encounterno = g.enc;
    if (g.special != 255) global.specialbattle = g.special;
    var bb = asset_get_index("obj_battleback");
    if (bb >= 0 && g.back != 0 && !instance_exists(bb)) instance_create_depth(0, 0, object_get_depth(bb), bb);
    instance_create_depth(0, 0, object_get_depth(obj_encounterbasic), obj_encounterbasic);
    mp_log("joined battle " + string(g.id) + " without its enemy (backdrop " + ((g.back == 0) ? "no" : "yes") + ", mode " + string(g.special) + ")");
}

function mp_bt_adopt(g)
{
    var b = global.mp_bt;
    if (b.id == g.id) exit;
    b.id = g.id;
    b.seed = g.seed;
    mp_log("battle " + string(g.id) + " seed " + string(g.seed));
}

/// Host: a game began a battle. The first one defines it; later ones get the same. A battle from an enemy that
/// already started one in this room visit (a late or repeated request, a copy that survived in another game)
/// is refused (0.12) - unless it is our own game's battle, which is already running (`here`).
function mp_bt_host_start(from, enc, rm, inst, obj, back = 255, special = 255, key = "", here = false)
{
    if (global.mp_bt_hcur == 0 && !here && !mp_en_may_start(rm, key))
    {
        mp_log("host: refused P" + string(from) + "'s battle from enemy " + key + " (encounter " + string(enc) + ") - that enemy already started a battle here");
        exit;
    }
    if (global.mp_bt_hcur == 0)
    {
        mp_en_mark_done(rm, key);
        global.mp_bt_hkey = key;
        global.mp_bt_hback = back;
        global.mp_bt_hspecial = special;
        global.mp_bt_hnext = (global.mp_bt_hnext mod 60000) + 1;
        global.mp_bt_hcur = global.mp_bt_hnext;
        global.mp_bt_hseed = irandom(2000000000) + 1;
        global.mp_bt_henc = enc;
        global.mp_bt_hinst = inst;
        global.mp_bt_hobj = obj;
        global.mp_bt_hroom = rm;
        global.mp_bt_hstart_t = current_time;
        global.mp_bt_log = [];
        mp_log("host: battle " + string(global.mp_bt_hcur) + " (encounter " + string(enc) + ", started by P" + string(from)
               + ", enemy " + ((obj >= 0 && object_exists(obj)) ? object_get_name(obj) : "none") + ((key != "") ? " " + key : "") + ")");
        mp_bt_send_go(0);
        mp_bt_on_go_local();
    }
    else mp_bt_send_go(from);
}

function mp_bt_send_go(target)
{
    var m = mp_msg_begin(32);
    buffer_write(m, buffer_u16, global.mp_bt_hcur);
    buffer_write(m, buffer_s16, global.mp_bt_henc);
    buffer_write(m, buffer_u32, global.mp_bt_hseed);
    buffer_write(m, buffer_u16, global.mp_bt_hroom);
    buffer_write(m, buffer_s32, global.mp_bt_hinst);
    buffer_write(m, buffer_s16, global.mp_bt_hobj);
    buffer_write(m, buffer_u8, global.mp_bt_hback);
    buffer_write(m, buffer_u8, global.mp_bt_hspecial);
    buffer_write(m, buffer_string, global.mp_bt_hkey);
    mp_msg_send(1, target);
}

function mp_bt_on_go_local()
{
    var g = { id: global.mp_bt_hcur, enc: global.mp_bt_henc, seed: global.mp_bt_hseed, rm: global.mp_bt_hroom, inst: global.mp_bt_hinst, obj: global.mp_bt_hobj,
              back: global.mp_bt_hback, special: global.mp_bt_hspecial, key: global.mp_bt_hkey, t: current_time };
    mp_bt_got_go(g);
}

function mp_bt_on_go(from, buf)
{
    if (from != 1) exit;
    var g = {};
    g.id = buffer_read(buf, buffer_u16);
    g.enc = buffer_read(buf, buffer_s16);
    g.seed = buffer_read(buf, buffer_u32);
    g.rm = buffer_read(buf, buffer_u16);
    g.inst = buffer_read(buf, buffer_s32);
    g.obj = buffer_read(buf, buffer_s16);
    g.back = buffer_read(buf, buffer_u8);
    g.special = buffer_read(buf, buffer_u8);
    g.key = buffer_read(buf, buffer_string);
    g.t = current_time;
    mp_bt_got_go(g);
}

function mp_bt_got_go(g)
{
    var b = global.mp_bt;
    if (b.active) { mp_bt_adopt(g); exit; }
    global.mp_bt_go = g;
}

function mp_bt_on_start(from, buf)
{
    if (!mp_is_host()) exit;
    var enc = buffer_read(buf, buffer_s16);
    var rm = buffer_read(buf, buffer_u16);
    var inst = buffer_read(buf, buffer_s32);
    var obj = buffer_read(buf, buffer_s16);
    var back = buffer_read(buf, buffer_u8);
    var special = buffer_read(buf, buffer_u8);
    var key = buffer_read(buf, buffer_string);
    mp_bt_host_start(from, enc, rm, inst, obj, back, special, key);
}

function mp_bt_on_joined(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    if (bid != global.mp_bt.id && global.mp_bt.id != 0) exit;
    ds_map_replace(global.mp_bt.parts, from, true);
}

// ---------------------------------------------------------------- the command menu

function mp_bt_mask_local()
{
    var k = 0;
    for (var d = 0; d < 4; d++) if (global.input_pressed[d]) k |= (1 << d);
    if (global.input_pressed[4] || global.input_pressed[7]) k |= 16;
    if (global.input_pressed[5] || global.input_pressed[8]) k |= 32;
    return k;
}

function mp_bt_clear_input()
{
    for (var i = 0; i < 10; i++) { global.input_pressed[i] = 0; global.input_held[i] = 0; }
}

function mp_bt_inject(k)
{
    for (var d = 0; d < 4; d++) if (k & (1 << d)) { global.input_pressed[d] = 1; global.input_held[d] = 1; }
    if (k & 16) { global.input_pressed[4] = 1; global.input_held[4] = 1; }
    if (k & 32) { global.input_pressed[5] = 1; global.input_held[5] = 1; }
}

/// Input gate for battles (right after the game sampled the keyboard).
function mp_bt_input()
{
    if (!mp_bt_coop() || !instance_exists(obj_battlecontroller)) exit;
    var b = global.mp_bt;
    b.gapc += 1;
    if (global.myfight != 0) exit;
    var ct = global.charturn;
    if (ct < 0 || ct > 2) exit;
    var ctl = mp_bt_ctl(ct);
    // Catching up after a dropped connection: if somebody else already commanded this
    // slot in this turn (the safe DEFEND while we were away), their presses win.
    if (ctl == global.mp_local_id)
    {
        var q0 = b.inq;
        for (var i = 0; i < array_length(q0); i++)
            if (q0[i].turn == b.turn && q0[i].ct == ct && q0[i].from != global.mp_local_id) { ctl = q0[i].from; break; }
    }
    if (ctl == global.mp_local_id)
    {
        if (mp_bt_auto(ct))
        {
            // the owner is away: DEFEND, through the menu's own buttons
            mp_bt_clear_input();
            b.autot += 1;
            if (b.autot >= 8 && (b.autot mod 6) == 0)
            {
                var k = 0;
                if (global.bmenuno != 0) k = 32;
                else if (global.bmenucoord[0][ct] != 4) k = 8;
                else k = 16;
                mp_bt_inject(k);
            }
        }
        // no going back into a slot somebody else commands
        if ((global.input_pressed[5] || global.input_pressed[8]) && global.bmenuno == 0 && ct > 0)
        {
            var prev = ct - 1;
            if (prev >= 0 && mp_bt_ctl(prev) != global.mp_local_id) { global.input_pressed[5] = 0; global.input_pressed[8] = 0; }
        }
        var mask = mp_bt_mask_local();
        if (mask != 0)
        {
            b.seq += 1;
            var m = mp_msg_begin(21);
            buffer_write(m, buffer_u16, b.id);
            buffer_write(m, buffer_u16, b.turn);
            buffer_write(m, buffer_u8, ct);
            buffer_write(m, buffer_u16, b.seq);
            buffer_write(m, buffer_u8, min(b.gapc, 255));
            buffer_write(m, buffer_u8, mask);
            mp_msg_send(1, 0);
            mp_bt_log_own(21);
            b.gapc = 0;
        }
        exit;
    }
    // somebody else commands this slot: their presses only, at their pace
    mp_bt_clear_input();
    if (b.injw > 0) { b.injw -= 1; exit; }
    var q = b.inq;
    for (var i = 0; i < array_length(q); i++)
    {
        var e = q[i];
        if (e.turn != b.turn || e.ct != ct) continue;
        var need = (e.gap < 4) ? e.gap : 3;
        if (b.gapc < need) exit;
        mp_bt_inject(e.mask);
        array_delete(q, i, 1);
        b.inq = q;
        b.gapc = 0;
        b.injected += 1;
        exit;
    }
}

function mp_bt_on_input(from, buf)
{
    var b = global.mp_bt;
    var bid = buffer_read(buf, buffer_u16);
    var e = {};
    e.turn = buffer_read(buf, buffer_u16);
    e.ct = buffer_read(buf, buffer_u8);
    e.seq = buffer_read(buf, buffer_u16);
    e.gap = buffer_read(buf, buffer_u8);
    e.mask = buffer_read(buf, buffer_u8);
    e.from = from;
    if (b.id != 0 && bid != b.id) exit;
    if (!mp_bt_may_command(from, e.ct)) { mp_log("battle: dropped P" + string(from) + "'s command for slot " + string(e.ct) + " (not theirs)"); exit; }
    var key = string(from) + ":" + string(e.seq);
    if (ds_map_exists(b.seen, key)) exit;            // duplicate (catch-up replay)
    ds_map_replace(b.seen, key, true);
    if (e.turn < b.turn) exit;                       // a past turn
    array_push(b.inq, e);
}

// ---------------------------------------------------------------- attack timing

/// obj_attackpress Draw (hook, instance scope): our presses, for our bars only.
function mp_bt_attack_input_do()
{
    if (!button1_p()) exit;
    var best = -1, bestclose = 999;
    for (var s = 0; s < 3; s++)
    {
        if (havechar[s] != 1 || attacked[s] != 0 || mp_bt_ctl(s) != global.mp_local_id) continue;
        for (var i = 0; i < bolttotal; i++)
        {
            if (boltchar[i] != s || boltalive[i] != 1) continue;
            var cl = boltframe[i] - boltx;
            if (cl < 15 && cl > -5 && cl < bestclose) { bestclose = cl; best = s; }
        }
    }
    if (best >= 0) scr_boltcheck(best);
    else
    {
        // pressed early/late: the game's own miss feedback on our first bar
        for (var s = 0; s < 3; s++) if (havechar[s] == 1 && attacked[s] == 0 && mp_bt_ctl(s) == global.mp_local_id) { pressbuffer[global.char[s]] = 5; break; }
    }
}

/// May this game resolve bar s itself? (Otherwise it waits for the owner's result.)
function mp_bt_slot_local_do(s)
{
    if (!mp_bt_coop()) return true;
    return mp_bt_ctl(s) == global.mp_local_id;
}

/// Our bar s was resolved: send the points.
function mp_bt_resolved_do(s)
{
    if (!mp_bt_coop()) exit;
    var m = mp_msg_begin(22);
    buffer_write(m, buffer_u16, global.mp_bt.id);
    buffer_write(m, buffer_u16, global.mp_bt.turn);
    buffer_write(m, buffer_u8, s);
    buffer_write(m, buffer_f32, points[s]);
    mp_msg_send(1, 0);
    mp_bt_log_own(22);
}

function mp_bt_on_bolt(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var s = buffer_read(buf, buffer_u8);
    var p = buffer_read(buf, buffer_f32);
    if (global.mp_bt.id != 0 && bid != global.mp_bt.id) exit;
    if (!mp_bt_may_command(from, s)) { mp_log("battle: dropped P" + string(from) + "'s bar result for slot " + string(s)); exit; }
    ds_map_replace(global.mp_bt.bolts, string(turn) + ":" + string(s), p);
}

function mp_bt_apply_bolts()
{
    var b = global.mp_bt;
    if (ds_map_size(b.bolts) == 0 || !instance_exists(obj_attackpress)) exit;
    with (obj_attackpress)
    {
        for (var s = 0; s < 3; s++)
        {
            var key = string(b.turn) + ":" + string(s);
            var p = ds_map_find_value(b.bolts, key);
            if (is_undefined(p) || havechar[s] != 1 || attacked[s] != 0) continue;
            for (var i = 0; i < bolttotal; i++) if (boltchar[i] == s) boltalive[i] = 0;
            points[s] = p;
            attacked[s] = 1;
            target = s;
            event_user(1);
            ds_map_delete(b.bolts, key);
        }
    }
}

// ---------------------------------------------------------------- Rude Buster

function mp_bt_buster_slot()
{
    return mp_bt_slot_of(2);
}

/// obj_rudebuster_bolt Step (hook): Susie's player's Z only.
function mp_bt_buster_press_do()
{
    if (!mp_bt_coop()) return button1_p();
    var s = mp_bt_buster_slot();
    if (s < 0 || mp_bt_ctl(s) != global.mp_local_id) return false;
    return global.mp_raw_z;
}

/// obj_rudebuster_bolt Step (hook): may the bolt explode now? The owner sends its timing
/// first; the others wait (up to 2 s) for it so the damage is the same everywhere.
function mp_bt_buster_ready_do()
{
    if (!mp_bt_coop()) return true;
    var s = mp_bt_buster_slot();
    var key = string(global.mp_bt.turn);
    if (s < 0 || mp_bt_ctl(s) == global.mp_local_id)
    {
        if (!variable_instance_exists(id, "mp_sent"))
        {
            mp_sent = true;
            var m = mp_msg_begin(23);
            buffer_write(m, buffer_u16, global.mp_bt.id);
            buffer_write(m, buffer_u16, global.mp_bt.turn);
            buffer_write(m, buffer_s16, chosen_bolt);
            buffer_write(m, buffer_s16, bolt_timer);
            mp_msg_send(1, 0);
            mp_bt_log_own(23);
        }
        return true;
    }
    var v = ds_map_find_value(global.mp_bt.bust, key);
    if (!is_undefined(v))
    {
        chosen_bolt = v[0];
        bolt_timer = v[1];
        ds_map_delete(global.mp_bt.bust, key);
        return true;
    }
    if (!variable_instance_exists(id, "mp_wait")) mp_wait = 0;
    mp_wait += 1;
    return mp_wait > 60;
}

function mp_bt_on_bust(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var cb = buffer_read(buf, buffer_s16);
    var bt = buffer_read(buf, buffer_s16);
    if (global.mp_bt.id != 0 && bid != global.mp_bt.id) exit;
    if (!mp_bt_may_command(from, mp_bt_buster_slot())) exit;
    ds_map_replace(global.mp_bt.bust, string(turn), [cb, bt]);
    mp_log("buster timing from P" + string(from) + ": chosen " + string(cb) + " at " + string(bt));
}

// ---------------------------------------------------------------- souls

function mp_bt_souls_send()
{
    mp_bul_tag();                           // every game: the identities of this frame's new bullets
    mp_bul_send();                          // host: where its bullets are (scr_mp_bt09)
    if (!instance_exists(obj_heart) || global.mnfight != 2 || mp_spectating()) exit;
    mp_soul_send();                         // every frame, sequence numbered (playtest 2026-11-20, item 7)
}

function mp_bt_on_soul(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var sx = buffer_read(buf, buffer_f32);
    var sy = buffer_read(buf, buffer_f32);
    var ch = buffer_read(buf, buffer_u8);
    var seq = buffer_read(buf, buffer_u16);
    if (bid != global.mp_bt.id) exit;
    ds_map_replace(global.mp_bt_souls, from, { x: sx, y: sy, t: current_time, ch: ch });
    mp_soul_add(from, sx, sy, ch, seq, current_time);
}

/// Room draw (obj_mp_net, on top): our soul in our colour, the others' souls dimmed.
/// How another player's SOUL is drawn (0.12): the game's own SOUL sprite (obj_heart's, spr_dodgeheart - the
/// heart and its black outline; `fallback` only if a build had none) with its red recoloured in the character's
/// SOUL colour (scr_mp_heart: Kris the original red, Susie purple, Ralsei green, Noelle yellow). Until 0.11 it
/// was spr_heart fogged in the NAME colour - Kris's SOUL was blue (playtest 2026-11-22). `spr` is the sprite to
/// draw as it is (no fog); `col` the soul colour it carries. Our own SOUL is not drawn by this.
function mp_remote_heart(ch, fallback)
{
    var base = mp_heart_base();
    if (base < 0) base = fallback;
    return { spr: mp_heart_sprite(base, ch), base: base, col: mp_heart_color(ch) };
}

function mp_bt_draw_souls()
{
    if (!mp_bt_coop() || !instance_exists(obj_heart) || global.mnfight != 2) exit;
    var h = obj_heart;
    var spr = h.sprite_index;
    if (spr < 0) exit;
    var plain = !variable_instance_exists(h, "color") || h.color == 0;
    var cam = view_camera[0];
    var vx = camera_get_view_x(cam);
    var vy = camera_get_view_y(cam);
    var a = global.mp_prefs.soul_alpha;
    var k = ds_map_find_first(global.mp_bt_souls);
    while (!is_undefined(k))
    {
        var s = ds_map_find_value(global.mp_bt_souls, k);
        var mem = mp_member(k);
        var e = ds_map_find_value(global.mp_soulbuf, k);
        var pos = is_undefined(e) ? undefined : mp_soul_pos(e, current_time);    // interpolated (scr_mp_bt09)
        if (!is_undefined(pos) && !is_undefined(mem) && mem.online)
        {
            // the game's own SOUL sprite in that player's SOUL colour (0.12; Kris red) - not whatever our obj_heart
            // wears (a yellow SOUL's shooter, a special form). Positions are their obj_heart's x / y (origin 0,0).
            var rh = mp_remote_heart(s.ch, spr);
            draw_sprite_ext(rh.spr, 0, vx + pos[0], vy + pos[1], h.image_xscale, h.image_yscale, 0, c_white, a);
        }
        k = ds_map_find_next(global.mp_bt_souls, k);
    }
    // our own soul in our character's colour (Kris keeps the original red): the SAME sprite and frame as the
    // game's heart with only its red recoloured, drawn exactly over it (0.12 - the fogged copy also painted the
    // black outline: a thicker, rounder heart)
    var me = mp_my_char();
    if (plain && me != 1 && h.visible)
    {
        var mine = mp_heart_sprite(spr, me);
        if (mine != spr) draw_sprite_ext(mine, h.image_index, h.x, h.y, h.image_xscale, h.image_yscale, h.image_angle, c_white, h.image_alpha);
    }
}

/// scr_damage / scr_damage_all (hook, bullet scope): a hit on OUR soul hurts OUR
/// character. If ours is down (or not in the party), the game's own retargeting applies,
/// but never onto a character another player is protecting.
function mp_bt_retarget_do()
{
    var mine = mp_bt_slot_of(mp_my_char());
    if (!mp_slot_hittable(mine)) mine = -1;
    if (mine >= 0 && global.hp[global.char[mine]] > 0) { target = mine; exit; }
    var best = -1;
    for (var s = 0; s < 3; s++)
    {
        var ch = global.char[s];
        if (ch == 0 || global.hp[ch] <= 0 || !mp_slot_hittable(s)) continue;
        var own = mp_owner_of(ch);
        if (own == 0 || own == global.mp_local_id) { best = s; break; }
    }
    if (best >= 0) target = best;
    else if (mine >= 0) target = mine;
}

function mp_bt_on_graze(from, buf)
{
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var gain = buffer_read(buf, buffer_f32);
    if (bid != global.mp_bt.id || !mp_bt_coop()) exit;
    var key = "g" + string(from) + ":" + string(turn);
    if (ds_map_exists(global.mp_bt.seen, key)) exit;
    ds_map_replace(global.mp_bt.seen, key, true);
    var mx = variable_global_exists("maxtension") ? global.maxtension : 250;
    var before = global.tension;
    global.tension = min(global.tension + gain, mx);
    if (global.mp_bt.topen) global.mp_bt.tadd += global.tension - before;
}

// ---------------------------------------------------------------- host checkpoint + catch-up

function mp_bt_send_sync()
{
    var b = global.mp_bt;
    var m = mp_msg_begin(25);
    buffer_write(m, buffer_u16, b.id);
    buffer_write(m, buffer_u16, b.turn);
    for (var i = 0; i < 3; i++) buffer_write(m, buffer_f32, global.monsterhp[i]);
    for (var i = 0; i < 3; i++) buffer_write(m, buffer_f32, global.mercymod[i]);
    mp_msg_send(1, 0);
}

function mp_bt_on_sync(from, buf)
{
    if (from != 1) exit;
    var bid = buffer_read(buf, buffer_u16);
    var s = { turn: buffer_read(buf, buffer_u16), hp: [0, 0, 0], mercy: [0, 0, 0] };
    for (var i = 0; i < 3; i++) s.hp[i] = buffer_read(buf, buffer_f32);
    for (var i = 0; i < 3; i++) s.mercy[i] = buffer_read(buf, buffer_f32);
    if (bid != global.mp_bt.id) exit;
    global.mp_bt.sync = s;
    global.mp_bt.host_turn = max(global.mp_bt.host_turn, s.turn);
}

/// Host: remember every battle message so a player who drops out can catch up.
/// Incoming: [0x86, from, type, payload...]; our own outgoing: [0x0C, rel, target, type, payload...].
function mp_bt_log_msg(from, type, buf, size)
{
    if (!mp_is_host() || global.mp_bt_hcur == 0) exit;
    if (type != 21 && type != 22 && type != 23 && type != 26 && type != 35 && type != 61) exit;
    var len = size - 3;
    if (len <= 0) exit;
    array_push(global.mp_bt_log, { from: from, type: type, data: buffer_base64_encode(buf, 3, len) });
}

function mp_bt_log_own(type)
{
    if (!mp_is_host() || global.mp_bt_hcur == 0) exit;
    var len = buffer_tell(global.mp_buf) - 4;
    if (len <= 0) exit;
    array_push(global.mp_bt_log, { from: global.mp_local_id, type: type, data: buffer_base64_encode(global.mp_buf, 4, len) });
}

/// Host: a player (re)joined during a battle - send them the battle so far.
function mp_bt_catch_up(pid)
{
    if (!mp_is_host() || global.mp_bt_hcur == 0) exit;
    mp_bt_send_go(pid);
    var lg = global.mp_bt_log;
    for (var i = 0; i < array_length(lg); i++)
    {
        var e = lg[i];
        var tmp = buffer_base64_decode(e.data);
        var m = mp_msg_begin(34);
        buffer_write(m, buffer_u8, e.from);
        buffer_write(m, buffer_u8, e.type);
        var n = buffer_get_size(tmp);
        for (var j = 0; j < n; j++) buffer_write(m, buffer_u8, buffer_peek(tmp, j, buffer_u8));
        buffer_delete(tmp);
        mp_msg_send(1, pid);
    }
    // and where the host is now: the returning game knows it is replaying until it gets there
    if (global.mp_bt.active && global.mp_bt.id == global.mp_bt_hcur) mp_bt_send_sync();
    mp_log("battle catch-up: " + string(array_length(lg)) + " messages to P" + string(pid));
}

function mp_bt_on_replay(from, buf, size)
{
    if (from != 1) exit;
    var ofrom = buffer_read(buf, buffer_u8);
    var otype = buffer_read(buf, buffer_u8);
    if (ofrom == global.mp_local_id) exit;
    mp_on_msg(ofrom, otype, buf, size);
}


/// obj_encounterbasic Step (hook): the arena waits for the host's battle (GO) and its BEGIN (0.10) - nothing
/// else. 0.12 (playtest 2026-11-22): the ready check before scripted battles ("A big battle is starting",
/// every fighter pressing Z) is gone - the players whose characters are in the party fight, as the game's own
/// party does (mp_bt_participant: the host's party decides, the same answer in every game); the BEGIN already
/// waits for every present fighter's game to join (mp_bt_begin_step) and never longer than 4 s.
function mp_bt_hold_do()
{
    return mp_bt_wait_begin();
}

/// Host: does player `pid` take part in the battle that is starting? Decided from the HOST's party
/// (global.char[], the authoritative world), not from who is connected: the Kris player always (Kris
/// is in every fight and commands the characters nobody plays); another player only while their
/// character is in the party. Nobody plays Kris: the host decides for Kris, so the host is asked.
function mp_bt_participant(pid)
{
    var mem = mp_member(pid);
    if (is_undefined(mem)) return false;
    if (mem.char == 1) return true;
    if (pid == 1 && mp_owner_of(1) == 0) return true;
    if (mem.char == 0) return false;
    return mp_bt_slot_of(mem.char) >= 0;
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_reseed(k)
{
    try { mp_bt_reseed_do(k); }
    catch (e) { mp_error("mp_bt_reseed", e);  }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_coop()
{
    try { return mp_bt_coop_do(); }
    catch (e) { mp_error("mp_bt_coop", e); return false; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_attack_input()
{
    try { mp_bt_attack_input_do(); }
    catch (e) { mp_error("mp_bt_attack_input", e); if (button1_p()) scr_boltcheck_onebutton(0); }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_slot_local(s)
{
    try { return mp_bt_slot_local_do(s); }
    catch (e) { mp_error("mp_bt_slot_local", e); return true; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_resolved(s)
{
    try { mp_bt_resolved_do(s); }
    catch (e) { mp_error("mp_bt_resolved", e);  }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_buster_press()
{
    try { return mp_bt_buster_press_do(); }
    catch (e) { mp_error("mp_bt_buster_press", e); return button1_p(); }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_buster_ready()
{
    try { return mp_bt_buster_ready_do(); }
    catch (e) { mp_error("mp_bt_buster_ready", e); return true; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_retarget()
{
    try { mp_bt_retarget_do(); }
    catch (e) { mp_error("mp_bt_retarget", e);  }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_touch(inst)
{
    try { return mp_bt_touch_do(inst); }
    catch (e) { mp_error("mp_bt_touch", e); return false; }
}

/// Called from the game's own code (common.hooks): a DeltaCoop failure is logged and the
/// original behaviour is used instead, so the game never stops on our account.
function mp_bt_hold()
{
    try { return mp_bt_hold_do(); }
    catch (e) { mp_error("mp_bt_hold", e); return false; }
}


/// Can a hit be applied to party slot s here? The damage code uses the slot's battle /
/// overworld instance (global.charinstance[s]); in overworld bullet sections only the
/// characters the game set up have one (the Lancer chase: Kris only).
function mp_slot_hittable(s)
{
    if (s < 0 || s > 2 || global.char[s] == 0) return false;
    if (!variable_global_exists("charinstance") || !is_array(global.charinstance)) return false;
    if (s >= array_length(global.charinstance)) return false;
    return instance_exists(global.charinstance[s]);
}

function mp_party_all_down()
{
    for (var s = 0; s < 3; s++) if (global.char[s] != 0 && global.hp[global.char[s]] > 0) return false;
    return true;
}

/// scr_damage / scr_damage_all (hook, bullet scope), in battles AND overworld bullet
/// sections. Playtest 2026-11-17 (Lancer chase): every game's player object was hit "as
/// Kris", the shared HP fell twice as fast, reached 0 through the sync (so the game's own
/// game-over check never ran) and the next hit made the original code index
/// charinstance[3] -> GameMaker error. Now: a hit on YOUR avatar hurts YOUR character
/// (only slots that exist here); a player who only watches is not hit; with nobody left
/// standing the hit is ignored and each game runs its own game over (mp_overworld_gameover).
function mp_damage_gate_do()
{
    if (!mp_active()) exit;
    if (mp_spectating() || mp_party_all_down()) { global.inv = max(global.inv, 2); exit; }
    if (mp_bt_coop() || !mp_in_battle()) mp_bt_retarget();
    mp_dmg_before();                       // our soul's hit: reported to the host as a delta (scr_mp_bt09)
    // nothing valid to hit here: skip this hit rather than let the original index a slot
    // that does not exist
    if (!is_real(target) || (target < 3 && !mp_slot_hittable(target))) global.inv = max(global.inv, 2);
}

/// The party is down in OUR game (also when the last hit came in from another game).
function mp_overworld_gameover()
{
    if (!mp_active() || mp_in_battle() || !instance_exists(obj_mainchara)) { global.mp_ow_down = 0; exit; }
    if (!variable_global_exists("mp_ow_down")) global.mp_ow_down = 0;
    if (mp_party_all_down()) global.mp_ow_down += 1; else global.mp_ow_down = 0;
    if (global.mp_ow_down == 4) { mp_log("party defeated (overworld) - game over here"); scr_gameover(); }
}

function mp_damage_gate()
{
    try { mp_damage_gate_do(); }
    catch (e) { mp_error("mp_damage_gate", e); }
}
