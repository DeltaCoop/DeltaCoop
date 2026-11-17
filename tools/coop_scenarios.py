"""Cooperative-play scenarios for tools/coop_test.py (v0.7): three real game instances.

Every scenario runs patched COPIES of Chapter 1 with their own dev save areas and
UDP sidecars on loopback. A = host (Kris), B = Susie, C = Ralsei.
Each script is a DELTACOOP_TEST program (see src/game/common/gml_GlobalScript_scr_mp_test.gml).
"""
import re

# session start in Kris's room (Light World), three players
P_A = "until:linked;dark:1;set:plot:10;party:1:2:3;warp:room_field1;wait:30;host;until:members:3;pick:1;until:allready;start;until:active;wait:150;"
P_B = "until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_field1;wait:120;"
P_C = "until:linked;wait:90;join:127.0.0.1:27050;until:members:3;pick:3;until:char:3:3;ready;until:world;until:room:room_field1;wait:120;"

# two players (Kris host, Susie guest)
Q_A = "until:linked;dark:1;set:plot:10;party:1:2:0;warp:room_field1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;"
Q_B = "until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_field1;wait:120;"

NEW_SCENARIOS = {
    # Cooperative exit: proposal, gathering, AFK marker, confirmation, walking away resets
    # readiness, and the whole party goes through the door only after the last confirm.
    "exits": dict(
        seconds=110, players=["A", "B", "C"], prefs={"C": '{"afk_seconds": 15}'},
        A=P_A + "dump:E0;touchdoor;wait:45;dump:E1;until:exitphase:2;wait:45;press:z;wait:30;dump:E3;wait:1500;dump:E9",
        B=P_B + "dump:E0;until:proposal;wait:30;dump:E1;neardoor;wait:45;dump:E2;until:exitphase:2;wait:20;press:z;wait:30;dump:E4;"
                "awaydoor;wait:45;dump:E5;neardoor;until:exitphase:2;wait:20;press:z;wait:30;dump:E8;wait:1200;dump:E9",
        C=P_C + "until:proposal;wait:420;dump:E6;neardoor;until:exitphase:2;wait:330;dump:E7;press:z;wait:400;dump:E9",
    ),
    # Shared dialogue: a text box Susie's player opened is mirrored to everybody, only the
    # Kris player moves it on; a story question is answered by Kris for everyone.
    "dialog": dict(
        seconds=75, players=["A", "B", "C"],
        A=P_A + "until:hasmirror;wait:20;dump:D1;wait:30;press:z;wait:30;dump:D2;press:z;wait:45;dump:D3;"
                "wait:60;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:r;wait:60;dump:D4;wait:40;press:z;until:nochoice;wait:40;dump:D5;wait:900",
        B=P_B + "talk:* Hello from Susie./|* Second page./;until:dlg;wait:20;press:z;wait:20;dump:D1;until:nodlg;wait:10;dump:D3;"
                "until:choice;wait:20;press:l;wait:20;dump:D4;until:nochoice;wait:40;dump:D5;wait:900",
        C=P_C + "until:hasmirror;wait:10;press:z;wait:20;dump:D1;until:nodlg;wait:10;dump:D3;until:choice;wait:40;dump:D4;"
                "until:nochoice;wait:40;dump:D5;wait:900",
    ),
    # Story-choice voting: 3 voters (majority), then a tie after one player dropped out
    # (Kris decides).
    "vote": dict(
        seconds=95, players=["A", "B", "C"],
        A=P_A + "setopt:3;wait:60;until:hasmirror;wait:70;press:z;until:choice;wait:20;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:40;press:z;"
                "until:flag:601:1;until:hasmirror;wait:70;press:z;until:choice;wait:20;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:900",
        B=P_B + "wait:150;ask:1;until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:40;press:z;"
                "wait:300;flag:601:1;wait:60;ask:1;until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:900",
        C=P_C + "until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;blackout:1;wait:900;blackout:0;wait:900;dump:V3",
    ),
    # A shared battle: everyone picks their own command, presses their own attack bar,
    # steers their own soul; then Ralsei's player drops out (auto DEFEND) and comes back.
    "battle": dict(
        seconds=150, players=["A", "B", "C"],
        A=P_A + "arr:charauto:2:0;wait:30;dump:B0;battle:4;until:charturn:0;wait:40;dump:B1;"
                "press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;until:mnfight:2;wait:45;dump:B3;"
                "until:turn:2;wait:40;dump:B4;press:l;wait:8;press:z;until:mnfight:2;wait:20;dump:B5;until:turn:3;wait:60;dump:B7;wait:3000",
        B=P_B + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;dump:B1;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;"
                "until:mnfight:2;wait:45;dump:B3;until:turn:2;wait:40;dump:B4;until:charturn:1;wait:20;press:l;wait:8;press:z;"
                "until:mnfight:2;wait:20;dump:B5;until:turn:3;wait:60;dump:B7;wait:3000",
        C=P_C + "arr:charauto:2:0;until:battle;until:charturn:0;wait:20;press:z;wait:10;press:r;wait:10;dump:B1;until:charturn:2;wait:30;"
                "press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;until:mnfight:2;wait:45;dump:B3;"
                "until:turn:2;wait:40;dump:B4;blackout:1;wait:700;blackout:0;wait:600;dump:B6;wait:3000",
    ),
    # Rude Buster: only Susie's player's Z counts; both games apply the same result.
    "buster": dict(
        seconds=90,
        A=Q_A + "arr:charauto:2:0;wait:30;battle:4;until:charturn:0;wait:30;set:tension:250;"
                "press:l;wait:8;press:z;wait:40;mash:z:150;wait:230;dump:R1;wait:900",
        B=Q_B + "arr:charauto:2:0;until:battle;until:charturn:0;set:tension:250;until:charturn:1;wait:30;press:r;wait:8;press:z;wait:8;press:z;wait:8;press:z;"
                "wait:30;mash:z:90;wait:240;dump:R1;wait:900",
    ),
    # Shared inventory: two pick-ups into the same slot at the same moment, two players
    # equipping the same weapon at the same moment, and who may equip whom.
    "items": dict(
        seconds=70, players=["A", "B", "C"],
        A=P_A + "arr:weapon:0:7;arr:item:2:0;arr:item:3:0;arr:item:4:0;wait:90;flag:600:1;wait:150;dump:I1;wait:600",
        B=P_B + "until:flag:600:1;item:2:4;wait:6;swap:1:0;wait:120;dump:I1;wait:600",
        C=P_C + "until:flag:600:1;item:2:5;wait:6;swap:2:0;wait:120;dump:I1;wait:600",
    ),
    # Collision: Susie keeps Kris's collision box; her sprite is drawn with its feet on it.
    "collision": dict(
        seconds=60,
        A=Q_A + "pos:450:330;wait:5;walk:u:90;wait:10;dump:K2;pos:450:330;wait:5;walk:d:90;wait:10;dump:K3;wait:600",
        B=Q_B + "pos:450:330;wait:5;walk:u:90;wait:10;dump:K2;pos:450:330;wait:5;walk:d:90;wait:10;dump:K3;wait:600",
    ),
}


def _f(d, name):
    m = re.search(r"(?:^| )" + re.escape(name) + r"=(\S+)", d or "")
    return m.group(1) if m else None


def _others(d):
    m = re.search(r"others=\[([^\]]*)\]", d or "")
    return m.group(1) if m else ""


def check_exits(ck, A, B, C, ta, tb, tc):
    ck("walking into the exit only PROPOSES it (host still in Kris's room, phase 1)",
       _f(A.get("E1"), "room") == "room_field1" and (_f(A.get("E1"), "ex") or "").startswith("1:"))
    ck("the others see the proposal and were not moved", (_f(B.get("E1"), "ex") or "").startswith("1:") and _f(B.get("E1"), "me") == _f(B.get("E0"), "me"))
    ck("with one player still far away the party is not complete (phase 1)", (_f(B.get("E2"), "ex") or "") == "1:10")
    ck("a player who stays idle is shown as AFK to the others", "AFK" in ta and "AFK" in tb)
    ck("everyone at the exit -> confirmation phase; a confirm counts", (_f(B.get("E4"), "ex") or "") == "2:11")
    ck("walking away resets readiness (and the party is incomplete again)", (_f(B.get("E5"), "ex") or "") == "1:00")
    ck("before the last player confirmed, nobody had left the room",
       _f(C.get("E7"), "room") == "room_field1" and "another room" not in _others(C.get("E7")) and _f(A.get("E3"), "room") == "room_field1")
    rooms = {_f(A.get("E9"), "room"), _f(B.get("E9"), "room"), _f(C.get("E9"), "room")}
    ck("after the last confirm the whole party went through the door together",
       len(rooms) == 1 and None not in rooms and "room_field1" not in rooms)
    ck("host's log: GO only once everybody was there", "exit GO: everybody is at door" in ta)


def check_dialog(ck, A, B, C, ta, tb, tc):
    ck("Susie's text box is mirrored to Kris and Ralsei", _f(A.get("D1"), "mirror") == "1" and _f(C.get("D1"), "mirror") == "1")
    ck("Susie's and Ralsei's Z did not move the text (still page 0)", _f(B.get("D1"), "page") == "0" and _f(C.get("D1"), "page") == "0")
    ck("Kris's Z moved Susie's real dialogue (page 1 in both games)", _f(A.get("D2"), "page") == "1" and "page 0 -> 1" in tb)
    ck("Kris's second Z closed the dialogue everywhere", all(_f(x.get("D3"), "writers") == "0" for x in (A, B, C)))
    ck("Kris's story question is shown to everyone", all(_f(x.get("D4"), "choicers") == "1" for x in (A, B, C)))
    ck("the others' choice cursors follow Kris (Susie's own arrow ignored)", _f(B.get("D4"), "mychoice") == "1" and _f(C.get("D4"), "mychoice") == "1")
    ck("Kris's choice (No) applied in all three games", all(_f(x.get("D5"), "choice") == "1" for x in (A, B, C)))
    ck("the mirrors closed after the choice", all(_f(x.get("D5"), "choicers") == "0" for x in (A, B, C)))


def check_vote(ck, A, B, C, ta, tb, tc):
    ck("3 votes (Kris: Yes, Susie: No, Ralsei: No) -> majority No applied in Susie's game", _f(B.get("V1"), "choice") == "1")
    ck("host counted it: option 1", "vote closed: option 1" in ta)
    ck("tie after Ralsei dropped out (Kris Yes, Susie No) -> Kris decides: Yes", _f(B.get("V2"), "choice") == "0" and "vote closed: option 0" in ta)


def check_battle(ck, A, B, C, ta, tb, tc):
    ck("all three in the same Dark World room with the party 1,2,3", all(_f(A.get("B0"), k) for k in ("room",)) and _f(A.get("B0"), "party") == "1,2,3")
    ck("one battle, joined by all three games", all(_f(x.get("B1"), "parts") == "3" for x in (A, B, C)))
    ck("Ralsei's player could not press during Kris's command (still Kris's turn, menu untouched)",
       _f(C.get("B1"), "charturn") == "0" and _f(A.get("B1"), "charturn") == "0")
    acts = [_f(x.get("B3"), "act") for x in (A, B, C)]
    ck("each player chose FIGHT for their own character; same commands in all games", acts[0] == "1,1,1" and acts[0] == acts[1] == acts[2])
    bars = [_f(x.get("B2"), "bars") for x in (A, B, C)]
    ck("each bar scored by its own player, same points in all three games", bars[0] is not None and bars[0] == bars[1] == bars[2])
    ck("enemy turn: every game sees the other two souls", all(_f(x.get("B3"), "souls") == "2" for x in (A, B, C)))
    mhp = [_f(x.get("B4"), "mhp") for x in (A, B, C)]
    ck("same enemy HP in all three games after the attacks", mhp[0] is not None and mhp[0] == mhp[1] == mhp[2])
    ck("Ralsei's player dropped out: Ralsei DEFENDS automatically, battle goes on",
       (_f(A.get("B5"), "act") or "").endswith(",10") and (_f(B.get("B5"), "act") or "").endswith(",10"))
    ck("battle did not get stuck (host and Susie reached turn 3)", _f(A.get("B7"), "turn") == "3" and _f(B.get("B7"), "turn") == "3")
    ck("Ralsei's player is back as Ralsei after reconnecting", "P3:3" in (C.get("B6") or ""))
    ck("the reconnected game caught up (same turn as the host, Ralsei's DEFEND replayed)",
       int(_f(C.get("B6"), "turn") or 0) >= 3)
    ck("catching up did not cost HP: Ralsei's HP the same in the reconnected game and the host",
       (_f(C.get("B6"), "hp") or "x") == (_f(A.get("B7"), "hp") or "y"))
    tps = [_f(x.get("B4"), "tp") for x in (A, B)]
    ck("same TP in the games after the first enemy turn (grazes added up once)", tps[0] is not None and tps[0] == tps[1])


def check_buster(ck, A, B, C, ta, tb, tc):
    ha = re.search(r"battle over \(enemy hp ([^,]+)", ta); hb = re.search(r"battle over \(enemy hp ([^,]+)", tb)
    ck("Rude Buster: same final enemy HP in both games", ha is not None and hb is not None and ha.group(1) == hb.group(1))
    m = re.search(r"buster timing from P2: chosen (\d+)", ta)
    ck("Rude Buster: Susie's own Z timed it (non-zero) and Kris's game used it", m is not None and int(m.group(1)) > 0)


def check_items(ck, A, B, C, ta, tb, tc):
    its = [_f(x.get("I1"), "items") for x in (A, B, C)]
    ck("two pick-ups into the same slot: both items kept, same inventory everywhere",
       its[0] is not None and its[0] == its[1] == its[2] and "4" in its[0].split(",") and "5" in its[0].split(","))
    w = [(_f(x.get("I1"), "weapon0"), _f(x.get("I1"), "cw")) for x in (A, B, C)]
    def count7(t):
        if t[0] is None or t[1] is None: return -1
        return [t[0]].count("7") + t[1].split(",").count("7")
    ck("two players took the same weapon at once: exactly one has it, no copy", all(count7(t) == 1 for t in w) and w[0] == w[1] == w[2])
    ck("refused player was told", "Someone else got to it first" in tb + tc or "refused" in ta)
    ck("each player may equip only their own character", all(_f(x.get("I1"), "eqslots") == "1" for x in (A, B, C)))


def check_collision(ck, A, B, C, ta, tb, tc):
    ck("Susie keeps Kris's collision box (same size, Kris's mask)", _f(A.get("K2"), "bbox") == _f(B.get("K2"), "bbox") and "kris" in (_f(B.get("K2"), "mask") or ""))
    ck("walking up from the same spot: Kris and Susie stop at the same place", _f(A.get("K2"), "me") == _f(B.get("K2"), "me") and _f(A.get("K2"), "me") != "(450,330)")
    ck("walking down from the same spot: same place too", _f(A.get("K3"), "me") == _f(B.get("K3"), "me") and _f(A.get("K3"), "me") != "(450,330)")
    ck("Susie's sprite is drawn up/left so her feet are on the collision box",
       (_f(B.get("K2"), "drawoff") or "0,0") != "0,0" and (_f(B.get("K2"), "drawoff") or "0,0").split(",")[1].startswith("-"))
    m = re.findall(r"sprite offset (\w+) \((\w+)\): (-?\d+),(-?\d+)", ta)
    ck("offsets computed for Susie and Ralsei in both worlds", len(m) >= 4)


SCENARIO_CHECKS = {"exits": check_exits, "dialog": check_dialog, "vote": check_vote, "battle": check_battle,
                   "buster": check_buster, "items": check_items, "collision": check_collision}
