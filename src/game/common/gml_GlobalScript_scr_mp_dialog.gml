/// DeltaCoop — shared dialogue: one voice decides when the text moves on.
///
/// How DELTARUNE runs text (decompiled, all chapters): obj_dialoguer opens the box and
/// creates an obj_writer; the writer copies global.msg[] into its own pages and, in its
/// Draw event, reads button1_p() (Z: next page / close) and button2_h() (X: show the
/// whole page). Choices are obj_choicer_neo / obj_choicer_old, which read the arrows and
/// Z and finish in User Event 0 (global.choice = mychoice).
///
/// Rules in a session:
///   * The DIALOGUE AUTHORITY is the Kris player (the host when nobody plays Kris).
///     Only the authority's Z/X move text on. Everybody else's Z/X/C are taken out of
///     the game's input arrays while text is on screen.
///   * Every game names a writer by a hash of its pages (its KEY). When the authority's
///     writer turns a page, it sends ADV(key, page); a game with the same writer waiting
///     on that page gets exactly one Z press injected - the game's own code then turns
///     the page. Cutscenes that run in every game therefore stay in step page by page.
///   * A dialogue that only one game runs (someone checked an object) is MIRRORED: that
///     game sends the pages (DLG-BEGIN), and every other game opens the very same box
///     with the game's own obj_dialoguer, frozen until the authority moves it on. The
///     logic behind it (flags, items, plot) runs once, in the game that owns it, and its
///     results reach everybody through the shared state - nothing runs twice.
///   * Choices: the authority's pick is sent (CHOICE) and applied through the choice
///     box's own User Event 0 everywhere. With "story votes" enabled by the host, story
///     choices (not ones from checking an object) are decided by a host-counted vote
///     instead: majority wins, a tie goes to the Kris player's pick.
///
/// Game messages: 11 DLG-BEGIN, 12 DLG-ADV, 13 DLG-CHOICE, 14 VOTE (-> host),
///                15 VOTE-STATE (host -> all), 30 DLG-END.

function mp_dlg_init()
{
    global.mp_dlg_mirror   = noone;           // our mirror obj_dialoguer
    global.mp_dlg_mirror_key = "";
    global.mp_dlg_mirror_from = 0;
    global.mp_dlg_froze    = false;
    global.mp_dlg_tokens   = [];              // [{ key, page, kind, t }]  kind 0 next, 1 skip
    global.mp_dlg_choice   = ds_map_create(); // key -> chosen value (from the authority / vote)
    global.mp_dlg_cursor   = ds_map_create(); // key -> the authority's cursor (applied when our box appears)
    global.mp_dlg_known    = ds_map_create(); // key -> { n, t }: our OWN (non-mirror) boxes with this text not yet matched to an announcement
    global.mp_dlg_pending  = [];              // DLG-BEGINs waiting to become mirrors
    global.mp_dlg_tracked  = [];              // [{ inst, key, page, halt, begun }]
    global.mp_dlg_inter    = ds_map_create(); // key -> true: started by checking an object
    global.mp_dlg_auth_has = ds_map_create(); // key -> true: the authority runs this text too (shared scene)
    global.mp_dlg_at       = ds_map_create(); // pid -> { key, page, t }: the page each game is showing
    global.mp_dlg_barrier_t = -1;             // authority: since when the barrier holds the current page
    global.mp_dlg_kept_press = "";            // authority: a page turn waiting for the others ("key:page")
    global.mp_dlg_catch_t = 0;
    global.mp_dlg_auth_seen = ds_map_create(); // key -> furthest page the authority showed (999 = it closed that text)
    global.mp_dlg_skipsent = "";
    global.mp_vote_mine    = -1;
    global.mp_vote_mine_key = "";
    global.mp_vote_sent_t  = 0;
    global.mp_vote_open_t  = ds_map_create(); // host: key -> when the first vote came in
    global.mp_vote         = { key: "", active: 0, counts: [0, 0, 0, 0], voters: [], done: 0, result: -1 };
    global.mp_vote_h       = ds_map_create(); // host: key -> ds_map pid -> choice (open votes)
    global.mp_vote_closed  = ds_map_create(); // host: key -> time it closed (late votes are ignored)
    global.mp_vote_hsent   = "";
}

/// The dialogue lead: the Kris player while their game responds, else the host (playtest 2026-11-20:
/// a frozen guest could hold the host's text). Every game also takes page turns from the host.
function mp_dlg_authority()
{
    var k = mp_owner_of(1);
    if (k == 0 || !mp_present(k)) return 1;
    return k;
}

/// May `from` move text / pick choices? The lead, and always the host (host authority).
function mp_dlg_may_lead(from)
{
    return from == mp_dlg_authority() || from == 1;
}

/// Our own text that the lead is demonstrably NOT showing: its page reports name another text, newer
/// than ours, and we have waited 5 s. (Playtest 2026-11-20, story event 10: the two games' copies of a
/// scene took different branches; the guest's text could only wait for the 20 s fallback.)
function mp_dlg_diverged(e)
{
    if (e.wait <= 150) return false;
    var r = ds_map_find_value(global.mp_dlg_at, mp_dlg_authority());
    if (is_undefined(r) || r.key == e.key) return false;
    return r.t > e.open_t;
}

function mp_dlg_is_auth()
{
    if (!mp_active()) return true;
    return mp_dlg_authority() == global.mp_local_id;
}

function mp_votes_enabled()
{
    return mp_active() && (global.mp_lobby.options & 1) != 0;
}

/// 0.12 (playtest 2026-11-22): may player `pid` vote? Only a player whose character is in the party now
/// (global.char - the host's shared world, so every game gives the same answer). A watching player (no
/// character, or a character not in the story yet) does not vote; the threshold counts only eligible players.
/// Nobody eligible (cannot happen while Kris is in the party, but a party could be empty in a mod): the host votes.
function mp_vote_eligible(pid)
{
    var mem = mp_member(pid);
    if (is_undefined(mem)) return false;
    if (mem.char != 0 && mp_bt_slot_of(mem.char) >= 0) return true;
    return pid == 1 && mp_vote_eligible_count() == 0;
}

/// How many present players may vote (their character is in the party).
function mp_vote_eligible_count()
{
    var n = 0;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
        if (mp_present(m[i].pid) && m[i].char != 0 && mp_bt_slot_of(m[i].char) >= 0) n++;
    return n;
}

/// How many pages a writer really has: global.msg is never cleared, so the pages after
/// the one that ends the message ("%") are leftovers of older dialogues.
function mp_writer_pages(w)
{
    var n = 0;
    with (w)
    {
        for (var i = 0; i < 40; i++)
        {
            if (!is_string(nstring[i]) || nstring[i] == "") break;
            n++;
            if (string_pos("%", nstring[i]) > 0) break;
        }
    }
    return n;
}

/// A writer's identity: the same text in every game gives the same key.
function mp_writer_key(w)
{
    var s = "";
    var n = min(mp_writer_pages(w), 6);
    with (w) { for (var i = 0; i < n; i++) s += nstring[i] + "|"; }
    return md5_string_utf8(s);
}

/// The battle menu has its own owner-based input routing (scr_mp_battle).
function mp_dlg_battle_menu()
{
    return instance_exists(obj_battlecontroller) && variable_global_exists("myfight") && global.myfight == 0;
}

function mp_dlg_any_text()
{
    return instance_exists(obj_writer) || instance_exists(obj_choicer_neo) || instance_exists(obj_choicer_old);
}

function mp_choicer_key()
{
    var k = "";
    with (obj_writer) if (variable_instance_exists(id, "mp_key") && halt == 5) k = mp_key;
    if (k == "" && global.mp_dlg_mirror_key != "") k = global.mp_dlg_mirror_key;
    return k;
}

function mp_dlg_vote_key()
{
    var k = mp_choicer_key();
    if (k == "" || !mp_votes_enabled()) return "";
    if (ds_map_exists(global.mp_dlg_inter, k)) return "";
    return k;
}

// ---------------------------------------------------------------- input gate

/// Right after the game sampled the keyboard (obj_time Begin Step).
function mp_dlg_input()
{
    if (!mp_active() || mp_dlg_battle_menu()) exit;
    if (!mp_dlg_any_text()) exit;
    // In battle, text only needs a press while a box is WAITING; the rest of the time the
    // buttons belong to the battle (attack bars, Rude Buster...).
    if (mp_in_battle() && !instance_exists(obj_choicer_neo) && !instance_exists(obj_choicer_old))
    {
        var waiting = false;
        with (obj_writer) if (halt != 0) waiting = true;
        if (!waiting) exit;
    }
    var choicing = instance_exists(obj_choicer_neo) || instance_exists(obj_choicer_old);
    var vkey = choicing ? mp_dlg_vote_key() : "";
    if (vkey != "")
    {
        // story vote: everybody moves their own cursor; Z casts the vote instead of choosing
        if (global.input_pressed[4] || global.input_pressed[7])
        {
            var c = mp_dlg_cur_choice();
            // (re)cast: pressing Z again re-sends the same vote (it may have been lost)
            if (!mp_vote_eligible(global.mp_local_id)) mp_toast_show("Only players in the party vote - you are watching");
            else if (c >= 0) mp_vote_cast(vkey, c);
        }
        global.input_pressed[4] = 0; global.input_pressed[7] = 0;
        global.input_pressed[5] = 0; global.input_pressed[8] = 0;
        global.input_held[5] = 0; global.input_held[8] = 0;
        exit;
    }
    if (mp_dlg_is_auth())
    {
        // Holding C ("auto text" option, global.flag[10]): the game's writer turns that into Z+X
        // every 2nd frame INSIDE its Draw event - past this gate and the page barrier, so the
        // authority raced ahead and the others froze (playtest 2026-11-18). Instead C becomes a
        // gated skip: finish typing (X, also sent to the others) and one Z per waiting page,
        // released by the same barrier as a normal press.
        if ((global.input_held[6] || global.input_pressed[6]) && variable_global_exists("flag") && global.flag[10] == 1)
        {
            global.input_held[6] = 0; global.input_pressed[6] = 0;
            global.input_held[5] = 1;
            if (mp_dlg_waiting_page() != "") global.input_pressed[4] = 1;
        }
        // Page barrier: Kris's press only turns a page once every other game that shows
        // this dialogue has the same page fully on screen (at most 5 s, offline players
        // and players not in this dialogue are not waited for).
        // the press is kept and applied as soon as everyone has the page on screen
        if (global.input_pressed[4] || global.input_pressed[7]) global.mp_dlg_kept_press = mp_dlg_waiting_page();
        if (global.mp_dlg_kept_press != "")
        {
            if (global.mp_dlg_kept_press != mp_dlg_waiting_page()) global.mp_dlg_kept_press = "";
            else if (mp_dlg_others_caught_up()) { global.input_pressed[4] = 1; global.mp_dlg_kept_press = ""; }
            else { global.input_pressed[4] = 0; global.input_pressed[7] = 0; }
        }
        // the authority plays normally; tell the others when it fast-forwards a page
        if (global.input_held[5] || global.input_held[8])
        {
            with (obj_writer)
                if (variable_instance_exists(id, "mp_key") && halt == 0)
                {
                    var sk = mp_key + ":" + string(msgno);
                    if (global.mp_dlg_skipsent != sk) { global.mp_dlg_skipsent = sk; mp_dlg_send_adv(mp_key, msgno, 1); }
                }
        }
        exit;
    }
    // A personal text (a save point we checked): ours alone - we move it on ourselves
    var only_personal = instance_exists(obj_writer);
    with (obj_writer) if (!variable_instance_exists(id, "mp_personal") || !mp_personal) only_personal = false;
    if (only_personal && !instance_exists(obj_choicer_neo) && !instance_exists(obj_choicer_old)) exit;
    // Safety valve: our OWN dialogue has waited 20 s without a word from the authority
    // (busy in a menu or a battle, or away): we may move it on ourselves, so nobody is stuck.
    var tr = global.mp_dlg_tracked;
    for (var i = 0; i < array_length(tr); i++)
    {
        if (tr[i].begun && tr[i].wait > 600 && instance_exists(tr[i].inst) && !ds_map_exists(global.mp_dlg_auth_has, tr[i].key))
        {
            if (tr[i].wait == 601) mp_log("dialogue: no answer from the Kris player for 20 s - you may continue this text yourself");
            exit;
        }
        // (a copy whose text the lead is not showing - mp_dlg_diverged - is moved on by
        // mp_dlg_catch_up below; an early exit here skipped that and left a guest that missed
        // the host's page turns during a disconnect on its page: story_disconnect, 0.9 run)
    }
    // not the authority: no own Z / X / C while text is up, arrows only outside choices
    global.input_pressed[4] = 0; global.input_pressed[5] = 0; global.input_pressed[6] = 0;
    global.input_pressed[7] = 0; global.input_pressed[8] = 0; global.input_pressed[9] = 0;
    global.input_held[4] = 0; global.input_held[5] = 0; global.input_held[6] = 0;
    global.input_held[7] = 0; global.input_held[8] = 0; global.input_held[9] = 0;
    if (choicing)
        for (var d = 0; d < 4; d++) { global.input_pressed[d] = 0; global.input_held[d] = 0; }
    // catching up: the authority already shows a later page of the same text (we missed
    // its page turns, e.g. our connection dropped), or it has left this text long ago
    mp_dlg_catch_up();
    // the authority's presses, one per waiting page
    var t = global.mp_dlg_tokens;
    for (var i = 0; i < array_length(t); i++)
    {
        var tk = t[i];
        with (obj_writer)
        {
            if (!variable_instance_exists(id, "mp_key") || mp_key != tk.key || msgno != tk.page) continue;
            if (tk.kind == 0 && halt != 0 && halt != 5 && siner > 0) global.input_pressed[4] = 1;
            // a page turn is waiting for us: show the page at once (the authority skipped ahead)
            if ((tk.kind == 1 || tk.kind == 0) && halt == 0) global.input_held[5] = 1;
        }
    }
}

function mp_dlg_cur_choice()
{
    var c = -1;
    with (obj_choicer_neo) c = mychoice;
    with (obj_choicer_old) c = mychoice;
    return c;
}

// ---------------------------------------------------------------- per frame

function mp_dlg_step()
{
    if (!mp_active())
    {
        if (array_length(global.mp_dlg_tracked) > 0) global.mp_dlg_tracked = [];
        exit;
    }
    var auth = mp_dlg_is_auth();
    // 1) writers that appeared, turned a page or went away
    with (obj_writer)
    {
        if (!variable_instance_exists(id, "mp_key"))
        {
            mp_key = mp_writer_key(id);
            mp_page = msgno;
            mp_mirror = (global.mp_dlg_mirror != noone && instance_exists(global.mp_dlg_mirror) && global.mp_dlg_mirror.writer == id);
            if (!mp_mirror)
            {
                var kn = ds_map_find_value(global.mp_dlg_known, mp_key);
                if (is_undefined(kn) || global.mp_frames - kn.t > 400) kn = { n: 0, t: 0 };
                kn.n += 1; kn.t = global.mp_frames;
                ds_map_replace(global.mp_dlg_known, mp_key, kn);
            }
            mp_personal = !mp_mirror && mp_dlg_personal_now();
            if (!mp_mirror)
                mp_log("text " + string_copy(mp_key, 1, 6) + " opens (last checked: " + (instance_exists(global.mp_interact_inst) ? object_get_name(global.mp_interact_inst.object_index) : "-")
                    + ", " + string(global.mp_frames - global.mp_interact_frame) + " frames ago" + (mp_personal ? ", personal" : "") + ")");
            var entry = { inst: id, key: mp_key, page: msgno, halt: halt, begun: false, wait: 0, at_sent: -1, at_t: 0, open_t: current_time };
            if (dialoguer == 1 && !mp_mirror && !mp_personal && !mp_dlg_battle_menu())
            {
                entry.begun = true;
                mp_dlg_send_begin(id);
            }
            array_push(global.mp_dlg_tracked, entry);
        }
    }
    var tr = global.mp_dlg_tracked;
    var keep = [];
    for (var i = 0; i < array_length(tr); i++)
    {
        var e = tr[i];
        if (instance_exists(e.inst))
        {
            var w = e.inst;
            if (w.msgno > e.page)
            {
                mp_log("text " + string_copy(e.key, 1, 6) + " page " + string(e.page) + " -> " + string(w.msgno));
                if (auth && !w.mp_personal) mp_dlg_send_adv(e.key, e.page, 0);
                mp_dlg_consume_token(e.key, e.page);
                e.page = w.msgno;
            }
            e.halt = w.halt;
            // tell the others which page we show once it is fully on screen
            if (w.halt != 0 && w.halt != 5 && (e.at_sent != e.page || global.mp_frames - e.at_t > 60))
            {
                // (repeated every 2 s while waiting: a player who reconnects learns it)
                e.at_sent = e.page; e.at_t = global.mp_frames;
                mp_dlg_send_at(e.key, e.page);
            }
            if (w.halt != 0 && w.halt != 5) e.wait += 1; else e.wait = 0;
            array_push(keep, e);
        }
        else
        {
            // closed: by the authority's Z (it was waiting) - tell the others to close too;
            // closed while still typing (skipped, or closed by the game): say it is closed
            if (auth && e.halt != 0 && e.halt != 5) mp_dlg_send_adv(e.key, e.page, 0);
            else if (auth && e.halt == 0) mp_dlg_send_adv(e.key, e.page, 2);
            if (e.begun) mp_dlg_send_end(e.key);
            if (e.halt != 0 && e.halt != 5) mp_dlg_consume_token(e.key, e.page);
        }
    }
    global.mp_dlg_tracked = keep;

    // 2) choices
    mp_dlg_choice_step(auth);

    // 3) mirrors for dialogues only another game runs
    mp_dlg_mirror_step();

    // 4) stale tokens
    var t = global.mp_dlg_tokens;
    var nt = [];
    for (var i = 0; i < array_length(t); i++) if (current_time - t[i].t < 60000) array_push(nt, t[i]);
    global.mp_dlg_tokens = nt;

    mp_vote_host_step();
    mp_vote_client_step();
}

/// Has the host counted our vote (its state lists us)?
function mp_vote_counted()
{
    var v = global.mp_vote;
    if (v.key != global.mp_vote_mine_key) return false;
    for (var j = 0; j < array_length(v.voters); j++) if (v.voters[j] == global.mp_local_id) return true;
    return false;
}

/// Guest: a vote not yet counted by the host is sent again every second.
function mp_vote_client_step()
{
    if (mp_is_host() || global.mp_vote_mine < 0 || global.mp_vote_mine_key == "") exit;
    if (mp_dlg_vote_key() != global.mp_vote_mine_key) exit;
    if (mp_vote_counted() || global.mp_frames - global.mp_vote_sent_t < 30) exit;
    global.mp_vote_sent_t = global.mp_frames;
    mp_log("vote: not counted yet - sending it again");
    mp_vote_send(global.mp_vote_mine_key, global.mp_vote_mine);
}

function mp_dlg_drop_tokens(key, upto_page)
{
    var t = global.mp_dlg_tokens;
    var nt = [];
    for (var i = 0; i < array_length(t); i++)
        if (!(t[i].key == key && t[i].page < upto_page)) array_push(nt, t[i]);
    global.mp_dlg_tokens = nt;
}

// ---------------------------------------------------------------- messages

function mp_dlg_send_adv(key, page, kind)
{
    var b = mp_msg_begin(12);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_u8, page);
    buffer_write(b, buffer_u8, kind);
    mp_msg_send(1, 0);
}

function mp_dlg_on_adv(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    var page = buffer_read(buf, buffer_u8);
    var kind = buffer_read(buf, buffer_u8);
    if (!mp_dlg_may_lead(from)) exit;                  // only the lead (or the host) moves text
    if (kind == 2) { ds_map_replace(global.mp_dlg_auth_seen, key, 999); exit; }   // it closed this text
    array_push(global.mp_dlg_tokens, { key: key, page: page, kind: kind, t: current_time });
    var seen = ds_map_find_value(global.mp_dlg_auth_seen, key);
    if (kind == 0 && (is_undefined(seen) || page + 1 > seen)) ds_map_replace(global.mp_dlg_auth_seen, key, page + 1);
}

function mp_dlg_send_begin(w)
{
    var b = mp_msg_begin(11);
    var key = w.mp_key;
    var inter = (global.mp_frames - global.mp_interact_frame) < 90;
    if (inter) ds_map_replace(global.mp_dlg_inter, key, true);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_u8, inter);
    buffer_write(b, buffer_s16, variable_global_exists("typer") ? global.typer : 0);
    buffer_write(b, buffer_s16, variable_global_exists("fc") ? global.fc : 0);
    buffer_write(b, buffer_s16, variable_global_exists("fe") ? global.fe : 0);
    buffer_write(b, buffer_u16, room);
    var n = mp_writer_pages(w);
    buffer_write(b, buffer_u8, n);
    with (w) { for (var i = 0; i < n; i++) buffer_write(b, buffer_string, nstring[i]); }
    mp_msg_send(1, 0);
}

function mp_dlg_send_end(key)
{
    var b = mp_msg_begin(30);
    buffer_write(b, buffer_string, key);
    mp_msg_send(1, 0);
}

function mp_dlg_on_begin(from, buf)
{
    var d = {};
    d.key = buffer_read(buf, buffer_string);
    d.inter = buffer_read(buf, buffer_u8);
    d.typer = buffer_read(buf, buffer_s16);
    d.fc = buffer_read(buf, buffer_s16);
    d.fe = buffer_read(buf, buffer_s16);
    d.rm = buffer_read(buf, buffer_u16);
    var n = buffer_read(buf, buffer_u8);
    d.pages = [];
    for (var i = 0; i < n; i++) array_push(d.pages, buffer_read(buf, buffer_string));
    d.from = from;
    d.due = global.mp_frames + 20;          // give our own cutscene a moment to show the same text
    d.expire = global.mp_frames + 1800;     // the authority may be busy (menu, battle) for a while
    if (d.inter) ds_map_replace(global.mp_dlg_inter, d.key, true);
    if (from == mp_dlg_authority()) ds_map_replace(global.mp_dlg_auth_has, d.key, true);
    array_push(global.mp_dlg_pending, d);
}

function mp_dlg_on_end(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    if (from == mp_dlg_authority()) ds_map_replace(global.mp_dlg_auth_seen, key, 999);
    // the choice and the close can arrive together: apply the choice before closing
    var pend = ds_map_find_value(global.mp_dlg_choice, key);
    if (!is_undefined(pend))
    {
        with (obj_choicer_neo) if (choiced == 0) { mychoice = pend; canchoose = 1; event_user(0); }
        with (obj_choicer_old) if (choiced == 0) { mychoice = pend; canchoose = 1; event_user(0); }
        ds_map_delete(global.mp_dlg_choice, key);
        mp_log("choice " + string(pend) + " applied (Kris) before the text closed");
    }
    if (global.mp_dlg_mirror_key == key) mp_dlg_mirror_close();
    var p = global.mp_dlg_pending;
    var np = [];
    for (var i = 0; i < array_length(p); i++) if (p[i].key != key) array_push(np, p[i]);
    global.mp_dlg_pending = np;
}

// ---------------------------------------------------------------- mirrors

function mp_dlg_mirror_active()
{
    return global.mp_dlg_mirror != noone && instance_exists(global.mp_dlg_mirror);
}

function mp_dlg_mirror_step()
{
    if (global.mp_dlg_mirror != noone && !instance_exists(global.mp_dlg_mirror))
    {
        global.mp_dlg_mirror = noone;
        global.mp_dlg_mirror_key = "";
        if (global.mp_dlg_froze && global.interact == 1) global.interact = 0;
        global.mp_dlg_froze = false;
    }
    var p = global.mp_dlg_pending;
    if (array_length(p) == 0) exit;
    var np = [];
    for (var i = 0; i < array_length(p); i++)
    {
        var d = p[i];
        // we show this very text box ourselves (one of our own boxes per announcement:
        // two identical lines in a row are two boxes)
        var kn = ds_map_find_value(global.mp_dlg_known, d.key);
        if (!is_undefined(kn) && kn.n > 0 && global.mp_frames - kn.t < 400) { kn.n -= 1; continue; }
        if (global.mp_frames > d.expire) continue;
        // a party story event is starting our own copy of this scene: its text will be ours,
        // not a mirror (unless our game could not start the scene - then we watch)
        var ev_here = global.mp_ev.phase == 1 && global.mp_ev.rm == room && !global.mp_ev_watch;
        if (global.mp_frames < d.due || ev_here || mp_dlg_mirror_active() || instance_exists(obj_dialoguer) || mp_in_battle()
            || !instance_exists(obj_mainchara) || d.rm != room || global.interact != 0)
        {
            if (d.rm == room || global.mp_frames < d.due) array_push(np, d);
            continue;
        }
        mp_dlg_mirror_open(d);
    }
    global.mp_dlg_pending = np;
}

function mp_dlg_mirror_open(d)
{
    for (var i = 0; i < array_length(d.pages); i++) global.msg[i] = d.pages[i];
    global.msg[array_length(d.pages)] = "%%";
    global.typer = d.typer;
    global.fc = d.fc;
    global.fe = d.fe;
    global.interact = 1;
    global.mp_dlg_froze = true;
    var dl = instance_create_depth(0, 0, object_get_depth(obj_dialoguer), obj_dialoguer);
    dl.free = 1;                                          // the game's own clean-up resets interact
    global.mp_dlg_mirror = dl;
    global.mp_dlg_mirror_key = d.key;
    global.mp_dlg_mirror_from = d.from;
    // (a mirror is not "our own" box: it never counts as already shown)
    mp_log("mirroring P" + string(d.from) + "'s dialogue (" + string(array_length(d.pages)) + " pages)");
}

function mp_dlg_mirror_close()
{
    if (!mp_dlg_mirror_active()) exit;
    with (global.mp_dlg_mirror)
    {
        with (writer) instance_destroy();
        instance_destroy();
    }
    with (obj_choicer_neo) instance_destroy();
    with (obj_choicer_old) instance_destroy();
}

// ---------------------------------------------------------------- choices

function mp_dlg_choice_step(auth)
{
    var key = mp_choicer_key();
    var vkey = mp_dlg_vote_key();
    var mirror = mp_dlg_mirror_active();
    var chosen = undefined;
    if (key != "") chosen = ds_map_find_value(global.mp_dlg_choice, key);
    var done_now = false;
    with (obj_choicer_neo) done_now = mp_dlg_choicer_tick(id, key, vkey, auth, chosen) || done_now;
    with (obj_choicer_old) done_now = mp_dlg_choicer_tick(id, key, vkey, auth, chosen) || done_now;
    if (done_now && mirror)
    {
        // the real dialogue continues in the game that owns it; ours just closes
        with (obj_choicer_neo) instance_destroy();
        with (obj_choicer_old) instance_destroy();
        mp_dlg_mirror_close();
    }
    if (!instance_exists(obj_choicer_neo) && !instance_exists(obj_choicer_old))
    {
        global.mp_vote_mine = -1;
        if (global.mp_vote.active) global.mp_vote = { key: "", active: 0, counts: [0, 0, 0, 0], voters: [], done: 0, result: -1 };
    }
}

/// One choice box this frame. Returns true when it was decided this frame.
function mp_dlg_choicer_tick(c, key, vkey, auth, chosen)
{
    if (!variable_instance_exists(c, "mp_sent")) { c.mp_sent = false; c.mp_cur = -2; }
    if (c.choiced == 1)
    {
        if (!c.mp_sent)
        {
            c.mp_sent = true;
            if (auth && vkey == "" && key != "")
            {
                var b = mp_msg_begin(13);
                buffer_write(b, buffer_string, key);
                buffer_write(b, buffer_s8, c.mychoice);
                buffer_write(b, buffer_u8, 1);
                mp_msg_send(1, 0);
            }
            if (key != "") ds_map_delete(global.mp_dlg_choice, key);
            return true;
        }
        return false;
    }
    if (auth && vkey == "" && c.mychoice != c.mp_cur && key != "")
    {
        c.mp_cur = c.mychoice;
        var b = mp_msg_begin(13);
        buffer_write(b, buffer_string, key);
        buffer_write(b, buffer_s8, c.mychoice);
        buffer_write(b, buffer_u8, 0);
        mp_msg_send(1, 0);          // reliable: rare, and a lost one would leave a wrong cursor
    }
    // the authority's cursor, also when it moved before our box appeared
    if (!auth && vkey == "" && key != "")
    {
        var cur = ds_map_find_value(global.mp_dlg_cursor, key);
        if (!is_undefined(cur) && c.mychoice != cur) c.mychoice = cur;
    }
    if (!is_undefined(chosen) && c.canchoose == 1)
    {
        c.mychoice = chosen;
        with (c) event_user(0);
        mp_log("choice " + string(chosen) + " applied (" + ((vkey != "") ? "vote" : "Kris") + ")");
        return mp_dlg_choicer_tick(c, key, vkey, auth, undefined);
    }
    return false;
}

function mp_dlg_on_choice(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    var v = buffer_read(buf, buffer_s8);
    var final = buffer_read(buf, buffer_u8);
    if (!mp_dlg_may_lead(from)) exit;
    if (final) { ds_map_replace(global.mp_dlg_choice, key, v); exit; }
    ds_map_replace(global.mp_dlg_cursor, key, v);
    if (mp_choicer_key() != key) exit;
    with (obj_choicer_neo) if (choiced == 0) mychoice = v;
    with (obj_choicer_old) if (choiced == 0) mychoice = v;
}

// ---------------------------------------------------------------- votes (host counts)

function mp_vote_cast(key, c)
{
    global.mp_vote_mine = c;
    global.mp_vote_mine_key = key;
    global.mp_vote_sent_t = global.mp_frames;
    snd_play_safe("snd_select");
    mp_vote_send(key, c);
}

function mp_vote_send(key, c)
{
    if (mp_is_host()) mp_vote_host_add(global.mp_local_id, key, c);
    else
    {
        var b = mp_msg_begin(14);
        buffer_write(b, buffer_string, key);
        buffer_write(b, buffer_s8, c);
        mp_msg_send(1, 255);
    }
}

function mp_vote_on_cast(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    var c = buffer_read(buf, buffer_s8);
    if (mp_is_host()) mp_vote_host_add(from, key, c);
}

function mp_vote_host_add(pid, key, c)
{
    if (c < 0 || c > 3) exit;
    // only players whose character is in the party (0.12) - whatever the message says
    if (!mp_vote_eligible(pid)) { mp_log("vote: P" + string(pid) + " ignored - their character is not in the party"); exit; }
    // the same question can come again later (same text); only the last 2 s count as "late"
    var ct = ds_map_find_value(global.mp_vote_closed, key);
    if (!is_undefined(ct) && current_time - ct < 2000) exit;
    var v = ds_map_find_value(global.mp_vote_h, key);
    if (is_undefined(v)) { v = ds_map_create(); ds_map_replace(global.mp_vote_h, key, v); ds_map_replace(global.mp_vote_open_t, key, current_time); }
    mp_log("vote: P" + string(pid) + " -> option " + string(c));
    ds_map_replace(v, pid, c);              // one vote per player; a new one replaces it until the count closes
}

function mp_vote_host_step()
{
    if (!mp_is_host()) exit;
    var k = ds_map_find_first(global.mp_vote_h);
    while (!is_undefined(k))
    {
        var nk = ds_map_find_next(global.mp_vote_h, k);
        var v = ds_map_find_value(global.mp_vote_h, k);
        var counts = [0, 0, 0, 0];
        var m = global.mp_lobby.members;
        var missing = 0;
        var voters = [];
        for (var i = 0; i < array_length(m); i++)
        {
            if (!mp_present(m[i].pid)) continue;            // offline or frozen: not waited for
            // not in the party (any more): neither waited for nor counted - eligibility is read every frame, so a
            // character leaving or joining the party recounts the open vote (0.12)
            if (!mp_vote_eligible(m[i].pid)) { if (ds_map_exists(v, m[i].pid)) ds_map_delete(v, m[i].pid); continue; }
            var c = ds_map_find_value(v, m[i].pid);
            if (is_undefined(c)) { missing++; continue; }
            counts[c] += 1;
            array_push(voters, m[i].pid);
        }
        var done = (missing == 0 && array_length(voters) > 0);
        // never open for good: after 30 s the votes cast decide (a player who cannot or does
        // not vote no longer holds everybody)
        var ot = ds_map_find_value(global.mp_vote_open_t, k);
        if (!done && array_length(voters) > 0 && !is_undefined(ot) && current_time - ot > 30000)
        {
            mp_log("vote: 30 s without " + string(missing) + " vote(s) - deciding with the votes cast");
            done = true;
        }
        var result = -1;
        if (done)
        {
            var best = -1;
            for (var j = 0; j < 4; j++) if (counts[j] > best) best = counts[j];
            var tied = [];
            for (var j = 0; j < 4; j++) if (counts[j] == best) array_push(tied, j);
            result = tied[0];
            if (array_length(tied) > 1)
            {
                // tie: the Kris player's vote decides (if it is one of the tied options)
                var kc = ds_map_find_value(v, mp_owner_of(1));
                if (!is_undefined(kc)) for (var j = 0; j < array_length(tied); j++) if (tied[j] == kc) result = kc;
            }
        }
        var sig = k + string(counts[0]) + string(counts[1]) + string(counts[2]) + string(counts[3]) + string(done) + string(array_length(voters));
        if (sig != global.mp_vote_hsent)
        {
            global.mp_vote_hsent = sig;
            var b = mp_msg_begin(15);
            buffer_write(b, buffer_string, k);
            for (var j = 0; j < 4; j++) buffer_write(b, buffer_u8, counts[j]);
            buffer_write(b, buffer_u8, done);
            buffer_write(b, buffer_s8, result);
            buffer_write(b, buffer_u8, array_length(voters));
            for (var j = 0; j < array_length(voters); j++) buffer_write(b, buffer_u8, voters[j]);
            mp_msg_send(1, 0);
            buffer_seek(b, buffer_seek_start, 4);
            mp_vote_read_state(b);
        }
        if (done)
        {
            ds_map_destroy(v);
            ds_map_delete(global.mp_vote_h, k);
            ds_map_delete(global.mp_vote_open_t, k);
            ds_map_replace(global.mp_vote_closed, k, current_time);
            global.mp_vote_hsent = "";
            mp_log("vote closed: option " + string(result));
        }
        k = nk;
    }
}

function mp_vote_read_state(buf)
{
    var s = {};
    s.key = buffer_read(buf, buffer_string);
    s.counts = [0, 0, 0, 0];
    for (var j = 0; j < 4; j++) s.counts[j] = buffer_read(buf, buffer_u8);
    s.done = buffer_read(buf, buffer_u8);
    s.result = buffer_read(buf, buffer_s8);
    var n = buffer_read(buf, buffer_u8);
    s.voters = [];
    for (var j = 0; j < n; j++) array_push(s.voters, buffer_read(buf, buffer_u8));
    s.active = 1;
    global.mp_vote = s;
    if (s.done && s.result >= 0) ds_map_replace(global.mp_dlg_choice, s.key, s.result);
}

function mp_vote_on_state(from, buf)
{
    if (from != 1) exit;
    mp_vote_read_state(buf);
}

function mp_vote_draw_gui(s)
{
    var vkey = mp_dlg_vote_key();
    if (vkey == "") exit;
    var v = global.mp_vote;
    var gw = display_get_gui_width();
    var k = s * 0.5;
    var a = global.mp_prefs.hud_alpha;
    var w = 260 * s;
    var lh = 12 * s;
    var x0 = (gw - w) * 0.5;
    var y0 = 8 * s;
    var nopt = 2;
    with (obj_choicer_neo) nopt = choicetotal + 1;
    draw_set_alpha(0.8 * a);
    draw_set_color(c_black);
    draw_rectangle(x0, y0, x0 + w, y0 + ((nopt + 2) * lh) + (4 * s), false);
    draw_set_alpha(a);
    draw_set_color(c_white);
    draw_rectangle(x0, y0, x0 + w, y0 + ((nopt + 2) * lh) + (4 * s), true);
    draw_set_halign(fa_center);
    var title = "Party vote - choose, then [Z]";
    if (global.mp_vote_mine >= 0) title = mp_vote_counted() ? "Vote cast - waiting for the others" : "Sending your vote...";
    if (!mp_vote_eligible(global.mp_local_id)) title = "Party vote - you are watching (not in the party)";
    mp_ui_text(x0 + (w * 0.5), y0 + (2 * s), title, k, c_yellow);
    draw_set_halign(fa_left);
    var yy = y0 + (2 * s) + (lh * 1.2);
    for (var j = 0; j < nopt; j++)
    {
        var label = "Option " + string(j + 1);
        if (variable_global_exists("choicemsg") && is_array(global.choicemsg) && j < array_length(global.choicemsg) && is_string(global.choicemsg[j]))
            label = string_replace_all(global.choicemsg[j], "#", " ");
        var cnt = (v.key == vkey) ? v.counts[j] : 0;
        var col = (global.mp_vote_mine == j) ? c_yellow : c_white;
        mp_ui_text(x0 + (10 * s), yy, label, k, col);
        draw_set_halign(fa_right);
        mp_ui_text(x0 + w - (10 * s), yy, string(cnt), k, col);
        draw_set_halign(fa_left);
        yy += lh;
    }
    // who still has to vote
    var waiting = "";
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
    {
        if (!mp_present(m[i].pid) || !mp_vote_eligible(m[i].pid)) continue;
        var voted = false;
        if (v.key == vkey) for (var j = 0; j < array_length(v.voters); j++) if (v.voters[j] == m[i].pid) voted = true;
        if (!voted) waiting += ((waiting == "") ? "" : ", ") + mp_char_name(m[i].char);
    }
    if (waiting != "") mp_ui_text(x0 + (10 * s), yy, "Waiting: " + waiting + " (tie: Kris decides)", k * 0.9, c_ltgray);
    draw_set_alpha(1);
}


// ---------------------------------------------------------------- menus give way to party dialogue

/// Is a party dialogue or scene waiting for THIS player in this room (a mirrored text announced for
/// us, or the party's story event that our game has not started)?
function mp_party_text_waiting()
{
    if (!mp_active()) return false;
    var p = global.mp_dlg_pending;
    for (var i = 0; i < array_length(p); i++) if (p[i].rm == room && global.mp_frames >= p[i].due) return true;
    var e = global.mp_ev;
    return e.phase == 1 && e.rm == room && !global.mp_ev_local && e.owner != global.mp_local_id && !global.mp_ev_watch;
}

/// Take this player out of the item / equipment menu the way the game's own X does
/// (obj_darkcontroller: menuno -1, interact 0, charcon 0; the light-world menu uses the same globals).
function mp_menu_force_close(why)
{
    if (variable_global_exists("menuno")) global.menuno = -1;
    if (variable_global_exists("submenu")) global.submenu = 0;
    with (obj_darkcontroller)
    {
        if (variable_instance_exists(id, "charcon")) charcon = 0;
        if (variable_instance_exists(id, "deschaver")) deschaver = 0;
    }
    with (obj_mainchara) { twobuffer = 2; threebuffer = 2; }
    global.interact = 0;
    mp_log("menu closed: " + why);
    mp_toast_show("Menu closed - the party is talking");
}

/// Every frame: a dialogue that needs everybody wins over a menu (playtest 2026-11-20: a guest started a
/// dialogue while the Kris player was in EQUIP; the others waited on someone stuck in a menu). The menu
/// closes, then the mirrored text / our copy of the scene opens in the usual order - the same in every game.
function mp_menu_interrupt_step()
{
    if (!mp_active() || !mp_in_menu() || mp_in_battle()) exit;
    if (mp_party_text_waiting()) mp_menu_force_close("a party dialogue started");
}

/// Input gate: no opening the menu (C) while a party dialogue is waiting for us or a scene runs here.
function mp_menu_gate()
{
    if (!mp_active() || mp_in_menu() || mp_in_battle()) exit;
    if (!mp_party_text_waiting() && !mp_ev_busy()) exit;
    global.input_pressed[6] = 0; global.input_pressed[9] = 0;
}

/// A player left: their dialogue can no longer move on - close our mirror of it, and
/// forget their announced dialogues. (The authority falls back to the host by itself:
/// mp_owner_of only counts players who are online.)
function mp_dlg_on_player_left(pid)
{
    if (mp_dlg_mirror_active() && global.mp_dlg_mirror_from == pid)
    {
        mp_log("closing the mirrored dialogue of P" + string(pid) + " (disconnected)");
        mp_dlg_mirror_close();
    }
    var p = global.mp_dlg_pending;
    var np = [];
    for (var i = 0; i < array_length(p); i++) if (p[i].from != pid) array_push(np, p[i]);
    global.mp_dlg_pending = np;
}


/// One page turn consumes exactly one press from the authority (identical repeated lines
/// each keep their own).
function mp_dlg_consume_token(key, page)
{
    var t = global.mp_dlg_tokens;
    for (var i = 0; i < array_length(t); i++)
        if (t[i].key == key && t[i].page == page && t[i].kind == 0) { array_delete(t, i, 1); break; }
    // a skip token for a page we already left is useless
    for (var i = array_length(t) - 1; i >= 0; i--)
        if (t[i].key == key && t[i].page == page && t[i].kind == 1) array_delete(t, i, 1);
    global.mp_dlg_tokens = t;
}

function mp_dlg_send_at(key, page)
{
    var b = mp_msg_begin(41);
    buffer_write(b, buffer_string, key);
    buffer_write(b, buffer_u8, page);
    mp_msg_send(1, 0);
}

function mp_dlg_on_at(from, buf)
{
    var key = buffer_read(buf, buffer_string);
    var page = buffer_read(buf, buffer_u8);
    ds_map_replace(global.mp_dlg_at, from, { key: key, page: page, t: current_time });
    if (from == mp_dlg_authority())
    {
        var seen = ds_map_find_value(global.mp_dlg_auth_seen, key);
        if (is_undefined(seen) || page > seen) ds_map_replace(global.mp_dlg_auth_seen, key, page);
    }
}

/// Authority: may the waiting page be turned (has everyone who shows this text caught up)?
function mp_dlg_others_caught_up()
{
    var w = noone;
    with (obj_writer) if (variable_instance_exists(id, "mp_key") && halt != 0 && halt != 5) w = id;
    if (w == noone) { global.mp_dlg_barrier_t = -1; return true; }
    if (variable_instance_exists(w, "mp_personal") && w.mp_personal) { global.mp_dlg_barrier_t = -1; return true; }
    var key = w.mp_key, page = w.msgno;
    var behind = false;
    var m = global.mp_lobby.members;
    for (var i = 0; i < array_length(m); i++)
    {
        var pid = m[i].pid;
        if (pid == global.mp_local_id || !mp_present(pid)) continue;       // offline or frozen: not waited for
        if (mp_pst_get(pid).rm != room) continue;                  // elsewhere: not part of this text
        var r = ds_map_find_value(global.mp_dlg_at, pid);
        // everyone in the room shows this text (their own copy or a mirror): wait until
        // they have this page fully on screen
        if (is_undefined(r) || r.key != key || r.page < page) behind = true;
    }
    if (!behind) { global.mp_dlg_barrier_t = -1; return true; }
    if (global.mp_dlg_barrier_t < 0) { global.mp_dlg_barrier_t = current_time; mp_log("dialogue: waiting for the others to show page " + string(page) + " before turning it"); }
    if (current_time - global.mp_dlg_barrier_t > 5000) { mp_log("dialogue: a player is still behind after 5 s - continuing"); global.mp_dlg_barrier_t = -1; return true; }
    return false;
}


/// "key:page" of the page waiting for a press in our game ("" if none).
function mp_dlg_waiting_page()
{
    var r = "";
    with (obj_writer) if (variable_instance_exists(id, "mp_key") && halt != 0 && halt != 5) r = mp_key + ":" + string(msgno);
    return r;
}


/// Non-authority, every frame while text is up: never stay behind for good.
function mp_dlg_catch_up()
{
    if (global.mp_frames - global.mp_dlg_catch_t < 10) exit;
    var r = ds_map_find_value(global.mp_dlg_at, mp_dlg_authority());
    var tr = global.mp_dlg_tracked;
    for (var i = 0; i < array_length(tr); i++)
    {
        var e = tr[i];
        if (!instance_exists(e.inst)) continue;
        var w = e.inst;
        if (w.halt == 5) continue;
        var seen = ds_map_find_value(global.mp_dlg_auth_seen, e.key);
        var behind = (!is_undefined(r) && r.key == e.key && r.page > w.msgno) || (!is_undefined(seen) && seen > w.msgno);
        // behind the authority: show the page at once, then turn it
        if (behind && w.halt == 0) { global.input_held[5] = 1; continue; }
        if (w.halt == 0 || w.siner <= 0) continue;
        var ahead = (!is_undefined(r) && r.key == e.key && r.page > w.msgno) || (!is_undefined(seen) && seen > w.msgno && (e.wait > 30 || seen == 999 || has_token_gap(e.key, w.msgno)));
        var moved_on = e.wait > 600 && (is_undefined(r) || r.key != e.key || current_time - r.t > 10000);
        if (e.begun == false) moved_on = moved_on && e.wait > 600;
        // our copy of a scene took another branch than the lead's: nothing to wait for
        if (!w.mp_mirror && mp_dlg_diverged(e))
        {
            moved_on = true;
            if (!variable_struct_exists(e, "dlog")) { e.dlog = true; mp_log("dialogue: the Kris player is showing another text - continuing this one here"); }
        }
        if (ahead || moved_on)
        {
            global.input_pressed[4] = 1;
            global.mp_dlg_catch_t = global.mp_frames;
            if (moved_on && e.wait == 601) mp_log("dialogue: the Kris player left this text 20 s ago - continuing it here");
            if (ahead) mp_log("dialogue: catching up with the Kris player (we show page " + string(w.msgno) + " of a text they already passed)");
            exit;
        }
    }
}


/// The authority turned pages after this one (tokens queued for later pages) but the token for
/// this page is gone: we are behind, no need to wait.
function has_token_gap(key, page)
{
    var t = global.mp_dlg_tokens;
    var later = false, here = false;
    for (var i = 0; i < array_length(t); i++)
    {
        if (t[i].key != key || t[i].kind != 0) continue;
        if (t[i].page == page) here = true;
        if (t[i].page > page) later = true;
    }
    return later && !here;
}


/// Was the text that is opening now started by checking a personal object (a save point)?
/// Such text is not shown to the others, does not wait for them, and its reader turns the pages.
function mp_dlg_personal_now()
{
    return global.mp_frames - global.mp_interact_frame <= 30 && instance_exists(global.mp_interact_inst)
        && mp_interact_personal(global.mp_interact_inst);
}
