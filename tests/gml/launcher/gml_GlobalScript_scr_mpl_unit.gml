/// DeltaCoop - GML unit tests (chapter-select lobby). DEVELOPMENT ONLY (tests/gml, never shipped).
/// Run by the launcher test driver: DELTACOOP_LTEST="wait:60;call:mpl_unit_run;wait:5;quit".
/// Results are lines starting with "UNIT " in deltacoop_lobby_<port>.log.

function mpl_ut_ok(cond, what)
{
    if (cond) { global.mpl_ut.pass += 1; mpl_log("UNIT PASS " + global.mpl_ut.suite + ": " + what); }
    else { global.mpl_ut.fail += 1; mpl_log("UNIT FAIL " + global.mpl_ut.suite + ": " + what); }
}

function mpl_ut_eq(got, want, what)
{
    var same = string(got) == string(want) && typeof(got) == typeof(want);
    if (!same && (is_real(got) || is_int32(got) || is_int64(got) || is_bool(got)) && (is_real(want) || is_int32(want) || is_int64(want) || is_bool(want))) same = abs(got - want) < 0.0001;
    if (same) { global.mpl_ut.pass += 1; mpl_log("UNIT PASS " + global.mpl_ut.suite + ": " + what); }
    else { global.mpl_ut.fail += 1; mpl_log("UNIT FAIL " + global.mpl_ut.suite + ": " + what + " (got " + string(got) + ", want " + string(want) + ")"); }
}

function mpl_ut_hex(n)
{
    var b = buffer_base64_decode(global.mpl_unit_cap[n]);
    var digits = "0123456789abcdef", s = "";
    for (var i = 0; i < buffer_get_size(b); i++) { var v = buffer_peek(b, i, buffer_u8); s += string_char_at(digits, (v >> 4) + 1) + string_char_at(digits, (v & 15) + 1); }
    buffer_delete(b);
    return s;
}

function mpl_ut_buf_of_hex(h)
{
    var n = string_length(h) div 2;
    var b = buffer_create(max(1, n), buffer_fixed, 1);
    var digits = "0123456789abcdef";
    for (var i = 0; i < n; i++)
        buffer_poke(b, i, buffer_u8, (string_pos(string_char_at(h, i * 2 + 1), digits) - 1) * 16 + string_pos(string_char_at(h, i * 2 + 2), digits) - 1);
    return b;
}

function mpl_ut_friends(rows)
{
    var b = buffer_create(64, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0x85);
    buffer_write(b, buffer_u8, array_length(rows));
    for (var i = 0; i < array_length(rows); i++) { buffer_write(b, buffer_string, rows[i][0]); buffer_write(b, buffer_string, rows[i][1]); buffer_write(b, buffer_u8, rows[i][2]); }
    mpl_on_data(b);
    buffer_delete(b);
}

function mpl_unit_run()
{
    global.mpl_ut = { suite: "", pass: 0, fail: 0, errors: 0, suites: 0 };
    var suites = [["lobby: helpers", mpl_ut_helpers], ["lobby: friend list", mpl_ut_friend_list], ["lobby: sidecar link", mpl_ut_link], ["contract: local protocol fixtures (lobby side)", mpl_ut_contract]];
    var keep_friends = global.mpl_friends, keep_lobby = global.mpl_lobby, keep_first = global.mpl_first, keep_cursor = global.mpl_cursor, keep_sub = global.mpl_sub;
    for (var i = 0; i < array_length(suites); i++)
    {
        global.mpl_ut.suite = suites[i][0];
        global.mpl_ut.suites += 1;
        global.mpl_unit_cap = [];
        mpl_lobby_reset();
        global.mpl_first = false;            // never auto-launch or answer as a returning host here
        global.mpl_launched = true;
        try { script_execute(suites[i][1]); }
        catch (e)
        {
            global.mpl_ut.errors += 1;
            mpl_log("UNIT ERROR " + global.mpl_ut.suite + ": " + string_replace_all(is_struct(e) && variable_struct_exists(e, "longMessage") ? e.longMessage : string(e), chr(10), " | "));
        }
    }
    global.mpl_unit_cap = undefined;
    global.mpl_friends = keep_friends; global.mpl_lobby = keep_lobby; global.mpl_first = keep_first; global.mpl_cursor = keep_cursor; global.mpl_sub = keep_sub;
    global.mpl_launched = false;
    mpl_log("UNIT SUMMARY suites=" + string(global.mpl_ut.suites) + " pass=" + string(global.mpl_ut.pass) + " fail=" + string(global.mpl_ut.fail) + " errors=" + string(global.mpl_ut.errors));
}

function mpl_ut_helpers()
{
    mpl_ut_eq([mpl_charmask(1), mpl_charmask(2), mpl_charmask(5)], [14, 30, 30], "Noelle is selectable from Chapter 2 on");
    mpl_ut_eq(mpl_char_name(1) + mpl_char_name(4) + mpl_char_name(0), "KRISNOELLE---", "character names");
    mpl_ut_eq([mpl_name({ pid: 3, name: "" }), mpl_name({ pid: 3, name: "Ann" })], ["PLAYER 3", "Ann"], "player names");
    global.mpl_lobby = { members: [{ pid: 1, char: 1, online: true }, { pid: 2, char: 2, online: false }] };
    mpl_ut_eq(mpl_member(2).char, 2, "member by id");
    mpl_ut_ok(is_undefined(mpl_member(5)), "no such member");
    mpl_ut_eq(mpl_owner(1).pid, 1, "owner of Kris");
    mpl_ut_ok(is_undefined(mpl_owner(2)), "an offline owner does not count");
}

function mpl_ut_friend_list()
{
    var rows = [];
    for (var i = 0; i < 30; i++) array_push(rows, [string(100 + i), "F" + string(i), (i < 3) ? 2 : 0]);
    global.mpl_sub = 1; global.mpl_cursor = 0; global.mpl_fscroll = 0;
    mpl_ut_friends(rows);
    mpl_ut_eq([array_length(global.mpl_friends), global.mpl_friends[0].status, global.mpl_friends[29].name], [30, 2, "F29"], "30 friends with their status");
    mpl_ut_eq(mpl_friend_rows(), 13, "13 rows visible");
    global.mpl_cursor = 20; mpl_friend_scroll();
    mpl_ut_eq(global.mpl_fscroll, 8, "scrolls down so the cursor is the last visible row");
    global.mpl_cursor = 5; mpl_friend_scroll();
    mpl_ut_eq(global.mpl_fscroll, 5, "scrolls up to the cursor");
    global.mpl_cursor = 30; mpl_friend_scroll();
    mpl_ut_eq(global.mpl_fscroll, 17, "the Back row does not scroll past the last friend");
    // the list refreshes and reorders: the cursor stays on the same friend
    global.mpl_cursor = 4;
    var moved = [];
    array_push(moved, ["104", "F4", 2]);
    for (var i = 0; i < 30; i++) if (i != 4) array_push(moved, rows[i]);
    mpl_ut_friends(moved);
    mpl_ut_eq([global.mpl_cursor, global.mpl_friends[global.mpl_cursor].id], [0, "104"], "the cursor follows its friend after a refresh");
    // fewer friends than rows: no scrolling at all
    global.mpl_cursor = 2;
    mpl_ut_friends([["1", "a", 1], ["2", "b", 1], ["3", "c", 0]]);
    mpl_ut_eq(global.mpl_fscroll, 0, "a short list never scrolls");
    mpl_ut_friends([]);
    mpl_ut_eq(array_length(global.mpl_friends), 0, "an empty list");
    global.mpl_sub = 0;
}

function mpl_ut_link()
{
    // lobby flags: bit0 Kris equips, bit1 started, bit2 votes, bit3 ready check -> perm bits 1/2/4
    var b = buffer_create(64, buffer_grow, 1);
    buffer_write(b, buffer_u8, 0x84);
    buffer_write(b, buffer_string, "42"); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u8, 4); buffer_write(b, buffer_u8, 2);
    buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_s8, 1); buffer_write(b, buffer_u8, 30); buffer_write(b, buffer_u8, 6);
    buffer_write(b, buffer_u8, 1 | 4 | 8); buffer_write(b, buffer_u8, 7);
    buffer_write(b, buffer_string, "File 2"); buffer_write(b, buffer_string, "ok"); buffer_write(b, buffer_string, "steam");
    buffer_write(b, buffer_u8, 1); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u8, 2); buffer_write(b, buffer_u8, 3); buffer_write(b, buffer_string, "Bo");
    mpl_on_data(b);
    buffer_delete(b);
    var l = global.mpl_lobby;
    mpl_ut_eq([l.id, l.role, l.phase, l.self, l.chapter, l.slot, l.charmask, l.partymask, l.nonce], ["42", 2, 4, 2, 3, 1, 30, 6, 7], "lobby header");
    mpl_ut_eq([l.kris_equip, l.started, l.perm], [true, false, 1 | 2 | 4], "lobby flags to permission bits");
    mpl_ut_eq([l.label, l.status, l.backend], ["File 2", "ok", "steam"], "lobby texts");
    mpl_ut_eq([array_length(l.members), l.members[0].pid, l.members[0].char, l.members[0].ready, l.members[0].online, l.members[0].name], [1, 2, 2, true, true, "Bo"], "lobby member (ready + online flag bits)");
    // commands
    global.mpl_unit_cap = [];
    mpl_cmd(0x03); mpl_cmd_u8(0x08, 2); mpl_cmd_str(0x04, "1.2.3.4:27050");
    mpl_ut_eq([mpl_ut_hex(0), mpl_ut_hex(1)], ["03", "0802"], "create / pick bytes");
    mpl_ut_eq(mpl_ut_hex(2), "04312e322e332e343a323730353000", "join with an address (NUL-terminated string)");
}

function mpl_ut_contract()
{
    var fx = environment_get_variable("DELTACOOP_UNIT_FIX");
    var f = undefined;
    if (is_string(fx) && fx != "") { try { f = json_parse(fx); } catch (e) { f = undefined; } }
    if (is_undefined(f)) { mpl_ut_ok(false, "fixtures were passed in (DELTACOOP_UNIT_FIX)"); exit; }
    var b = mpl_ut_buf_of_hex(f.friends.hex);
    mpl_on_data(b); buffer_delete(b);
    mpl_ut_eq(array_length(global.mpl_friends), array_length(f.friends.expect), "friends fixture: count");
    for (var i = 0; i < min(array_length(global.mpl_friends), array_length(f.friends.expect)); i++)
        mpl_ut_eq([global.mpl_friends[i].id, global.mpl_friends[i].name, global.mpl_friends[i].status], f.friends.expect[i], "friends fixture: friend " + string(i));
    b = mpl_ut_buf_of_hex(f.lobby.hex);
    mpl_on_data(b); buffer_delete(b);
    var l = global.mpl_lobby, x_ = f.lobby.expect;
    mpl_ut_eq([l.id, l.role, l.phase, l.self, l.chapter, l.slot, l.nonce, l.label, l.status, l.backend], [x_.id, x_.role, x_.phase, x_.self, x_.chapter, x_.slot, x_.nonce, x_.label, x_.status, x_.backend], "lobby fixture");
    mpl_ut_eq(array_length(l.members), array_length(x_.members), "lobby fixture: members");
    global.mpl_unit_cap = [];
    mpl_cmd_u8(0x08, f.pick.char);
    mpl_ut_eq(mpl_ut_hex(0), f.pick.hex, "pick fixture");
}
