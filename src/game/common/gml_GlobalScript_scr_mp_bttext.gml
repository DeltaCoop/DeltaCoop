/// DeltaCoop — battle text that is still typing: X (skip) is decided by the host (milestone 44).
///
/// DELTARUNE's writer (obj_writer, all chapters) reads X with button2_h(): while a page is still typing, X shows the
/// whole page at once (skipme). Battle popups (enemy speech bubbles, messages during an action) often end with "%"
/// and no "/": such a page moves on BY ITSELF as soon as it is fully shown. A local X therefore ended a popup early
/// in one game only, and that game's battle went ahead of the others (playtest report, 2026-11-21).
/// The shared dialogue (scr_mp_dialog) only gates text that WAITS for Z; typing text in a battle was free.
///
/// Rules in a session, in a battle outside the command menu, while a battle text is typing:
///   * no game uses its own X / C on battle text: they are taken out of the game's input;
///   * an X press of ANY player (host or guest) becomes a request for the pages it would have skipped
///     (writer key + page, the same names the shared dialogue uses), sent to the host;
///   * the host grants each page of each turn ONCE (simultaneous, repeated or late requests do nothing more)
///     and sends the grant to everybody (and takes it itself);
///   * every game applies a grant when its own writer shows that page and is still typing - the game's own
///     code then skips it, so every game ends that popup at the same point of the text. A grant is used once
///     and forgotten after 10 s (a page already passed never matches again).
/// Z (pages that wait) stays with the shared dialogue (the Kris player, page barrier); the command menu stays
/// with the battle's own routing. Outside a session nothing here runs.
/// Game message 66 BT-SKIP: u8 op (0 = request to the host, 1 = grant from the host), u16 battle, u16 turn,
/// string key, u8 page.

function mp_bttext_init()
{
    global.mp_bts_grants = [];                 // [{ bid, turn, key, page, t }] grants from the host, not yet used
    global.mp_bts_done = ds_map_create();      // host: "bid:turn:key:page" -> true (granted once)
    global.mp_bts_asked = "";                  // our last request (one per page)
}

/// Writers of a battle text that are still typing: [{ key, page }]. Writers DeltaCoop has not named yet are
/// left out (named by mp_dlg_step).
function mp_bts_typing()
{
    var out = [];
    with (obj_writer)
    {
        if (!variable_instance_exists(id, "mp_key")) continue;
        if (halt != 0 || skippable != 1 || pos >= length) continue;
        array_push(out, { key: mp_key, page: msgno });
    }
    return out;
}

/// Does the battle-text rule apply now?
function mp_bts_active()
{
    if (!mp_active() || !mp_in_battle() || mp_dlg_battle_menu()) return false;
    return instance_exists(obj_writer);
}

/// Input gate (before the shared dialogue): take X / C away from battle text; an X press asks the host;
/// a grant for a page we show is applied (X for this one frame, which the writer turns into its skip).
function mp_bt_text_input()
{
    if (!mp_bts_active()) exit;
    var b = global.mp_bt;
    var want = global.input_pressed[5] || global.input_held[5] || global.input_pressed[8] || global.input_held[8];
    global.input_pressed[5] = 0; global.input_held[5] = 0; global.input_pressed[8] = 0; global.input_held[8] = 0;
    // C (auto text) too - except during an ACT (myfight 3): C is the ACT's key there (chapter 1's Bloxer "Press [C]
    // to choose" keeps its text up while the player picks: taking C away soft-locked it, playtest 2026-11-22
    // 02:56); the actor's C is replayed into every game by scr_mp_btturn
    if (global.myfight != 3) { global.input_pressed[6] = 0; global.input_held[6] = 0; global.input_pressed[9] = 0; global.input_held[9] = 0; }
    var w = mp_bts_typing();
    if (want)
        for (var i = 0; i < array_length(w); i++)
        {
            var sig = string(b.id) + ":" + string(b.turn) + ":" + w[i].key + ":" + string(w[i].page);
            if (global.mp_bts_asked == sig) continue;
            global.mp_bts_asked = sig;
            if (mp_is_host()) mp_bts_grant(b.id, b.turn, w[i].key, w[i].page, global.mp_local_id);
            else mp_bts_send(0, b.id, b.turn, w[i].key, w[i].page, 255);
        }
    if (mp_bts_take(b.id, b.turn, w)) global.input_held[5] = 1;
}

/// Is there a grant for one of these typing pages? It is used up.
function mp_bts_take(bid, turn, w)
{
    var g = global.mp_bts_grants;
    var hit = false;
    var keep = [];
    for (var i = 0; i < array_length(g); i++)
    {
        var e = g[i];
        if (current_time - e.t > 10000) continue;                       // forgotten
        var match = false;
        if (e.bid == bid && e.turn == turn)
            for (var j = 0; j < array_length(w); j++) if (w[j].key == e.key && w[j].page == e.page) match = true;
        if (match) { hit = true; continue; }                            // used once
        array_push(keep, e);
    }
    global.mp_bts_grants = keep;
    return hit;
}

function mp_bts_send(op, bid, turn, key, page, target)
{
    var m = mp_msg_begin(66);
    buffer_write(m, buffer_u8, op);
    buffer_write(m, buffer_u16, bid);
    buffer_write(m, buffer_u16, turn);
    buffer_write(m, buffer_string, key);
    buffer_write(m, buffer_u8, page);
    mp_msg_send(1, target);
}

/// Host: grant a skip of this page once (asked by `who`), to everybody and to ourselves.
function mp_bts_grant(bid, turn, key, page, who)
{
    if (!mp_is_host()) exit;
    var sig = string(bid) + ":" + string(turn) + ":" + key + ":" + string(page);
    if (ds_map_exists(global.mp_bts_done, sig)) exit;                   // already granted (simultaneous / repeated)
    ds_map_replace(global.mp_bts_done, sig, true);
    if (ds_map_size(global.mp_bts_done) > 400) { ds_map_clear(global.mp_bts_done); ds_map_replace(global.mp_bts_done, sig, true); }
    array_push(global.mp_bts_grants, { bid: bid, turn: turn, key: key, page: page, t: current_time });
    mp_bts_send(1, bid, turn, key, page, 0);
    mp_log("battle text: skip of " + string_copy(key, 1, 6) + " page " + string(page) + " (turn " + string(turn) + ") granted - asked by P" + string(who));
}

function mp_bts_on(from, buf)
{
    var op = buffer_read(buf, buffer_u8);
    var bid = buffer_read(buf, buffer_u16);
    var turn = buffer_read(buf, buffer_u16);
    var key = buffer_read(buf, buffer_string);
    var page = buffer_read(buf, buffer_u8);
    if (op == 0)
    {
        // a request: the host decides; only from a player in this battle
        if (!mp_is_host() || !mp_bt_participant(from) || (global.mp_bt.id != 0 && bid != global.mp_bt.id)) exit;
        mp_bts_grant(bid, turn, key, page, from);
        exit;
    }
    if (from != 1 || mp_is_host()) exit;                                 // grants come from the host only
    var g = global.mp_bts_grants;
    for (var i = 0; i < array_length(g); i++) if (g[i].bid == bid && g[i].turn == turn && g[i].key == key && g[i].page == page) exit;   // repeated
    array_push(g, { bid: bid, turn: turn, key: key, page: page, t: current_time });
    if (array_length(g) > 40) array_delete(g, 0, 1);
    global.mp_bts_grants = g;
}

/// Called from the input gate: a DeltaCoop failure is logged and the game's own behaviour is kept.
function mp_bt_text_gate()
{
    try { mp_bt_text_input(); }
    catch (e) { mp_error("mp_bt_text_input", e); }
}
