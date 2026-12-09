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
    # One player: first with no session at all, then a session with only the host.
    # Doors, text and battles must behave exactly as in the original game.
    "solo": dict(
        seconds=95, players=["A"],
        A="until:linked;dark:1;set:plot:10;party:1:2:3;arr:charauto:2:0;warp:room_field1;wait:60;dump:S0;touchdoor;wait:90;dump:S1;"
          "warp:room_field1;wait:60;host;until:phase:2;pick:1;wait:30;start;until:active;wait:60;dump:S2;touchdoor;wait:90;dump:S3;"
          "pref:soul_alpha:0.3;pref:names:0;wait:90;"
          "warp:room_field1;wait:60;talk:* Solo text./;until:dlg;wait:50;press:z;wait:40;dump:S4;"
          "battle:4;until:charturn:0;wait:20;press:z;wait:8;press:z;until:charturn:1;wait:20;press:z;wait:8;press:z;"
          "until:charturn:2;wait:20;press:z;wait:8;press:z;until:attack;wait:12;mash:z:60;wait:3;dump:S5;wait:200;mash:z:200;wait:200;dump:S7;wait:600",
    ),
    # Cooperative exit: proposal, gathering, AFK marker, confirmation, walking away resets
    # readiness, and the whole party goes through the door only after the last confirm.
    "exits": dict(
        seconds=110, players=["A", "B", "C"], prefs={"C": '{"afk_seconds": 15}'},
        # automatic exits (playtest 2026-11-18): nobody presses anything; the party goes once all are there
        A=P_A + "until:flag:605:1;wait:30;dump:E0;touchdoor;wait:5;dump:E1;walk:l:30;wait:10;dump:E1b;wait:1500;dump:E9",
        B=P_B + "dump:E0;until:proposal;wait:30;dump:Ep;neardoor;wait:45;dump:E2;awaydoor;wait:45;dump:E5;neardoor;wait:30;dump:E8;wait:1200;dump:E9",
        C=P_C + "flag:605:1;until:proposal;wait:420;dump:E6;neardoor;wait:400;dump:E9",
    ),
    # Shared dialogue: a text box Susie's player opened is mirrored to everybody, only the
    # Kris player moves it on; a story question is answered by Kris for everyone.
    "dialog": dict(
        seconds=75, players=["A", "B", "C"],
        A=P_A + "until:hasmirror;wait:20;dump:D1;until:waiting;wait:10;press:z;wait:30;dump:D2;until:waiting;wait:10;press:z;wait:45;dump:D3;"
                "wait:60;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:r;wait:60;dump:D4;wait:40;press:z;until:nochoice;wait:40;dump:D5;wait:900",
        B=P_B + "talk:* Hello from Susie./|* Second page./;until:dlg;wait:20;press:z;wait:20;dump:D1;until:nodlg;wait:10;dump:D3;"
                "until:choice;wait:20;press:l;wait:20;dump:D4;until:nochoice;wait:40;dump:D5;wait:900",
        C=P_C + "until:hasmirror;wait:10;press:z;wait:20;dump:D1;until:nodlg;wait:10;dump:D3;until:choice;wait:40;dump:D4;"
                "until:nochoice;wait:40;dump:D5;wait:900",
    ),
    # Chapter-independent co-op checks for chapters 2-5 (Dark World castle town, Kris + Susie players):
    # dialogue authority, a door gather, a shared battle (party with unplayed Ralsei, commanded by Kris)
    # with own commands / bars / souls. The battle is back in the first room because the next room
    # starts its own story scene. Without Ralsei some enemies stall even without DeltaCoop (ch3 Shuttah).
    "deep": dict(
        chapters=[2, 3, 4, 5], seconds=150, enc={2: 67, 3: 111, 4: 185, 5: 212},   # a native single-enemy encounter per chapter
        A="until:linked;dark:1;set:plot:10;party:1:2:0;warp:room_dw_castle_area_1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;"
          "until:hasmirror;wait:20;dump:D1;until:waiting;wait:10;press:z;wait:30;dump:D2;until:waiting;wait:10;press:z;wait:45;dump:D3;"
          "wait:60;dump:E0;touchdoor;wait:200;dump:E1;flag:610:1;wait:90;"
          "warp:room_dw_castle_area_1;wait:150;party:1:2:3;wait:90;arr:charauto:2:0;wait:30;battle:{ENC};until:charturn:0;wait:40;dump:B1;press:z;wait:10;press:z;"
          "until:charturn:2;wait:30;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;"
          "until:mnfight:2;wait:45;dump:B3;until:turn:2;wait:40;dump:B4;wait:2000",
        B="until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_dw_castle_area_1;wait:120;"
          "talk:* Hello from Susie./|* Second page./;until:dlg;wait:20;press:z;wait:20;dump:D1;until:nodlg;wait:10;dump:D3;"
          "wait:30;dump:E0;until:proposal;wait:5;neardoor;until:flag:610:1;dump:E1;"
          "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;dump:B1;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;"
          "until:mnfight:2;wait:20;dump:B3;until:turn:2;wait:40;dump:B4;wait:2000",
    ),
    # Control for "deep": the same battle in ONE game without any session (is a stall DeltaCoop's?).
    "battle_nosession": dict(
        chapters=[2, 3, 4, 5], seconds=70, players=["A"], enc={2: 67, 3: 111, 4: 185, 5: 212},
        A="until:linked;dark:1;set:plot:10;party:1:2:0;warp:room_dw_castle_area_1;wait:60;party:1:2:0;wait:30;arr:charauto:2:0;wait:30;battle:{ENC};"
          "until:charturn:0;wait:40;press:z;wait:10;press:z;until:charturn:1;wait:30;press:z;wait:10;press:z;wait:30;dump:N1;until:attack;wait:12;mash:z:60;wait:5;dump:N2;"
          "wait:600;dump:N3;wait:600",
    ),
    # Holding C (auto-text option on) to skip a long text (playtest 2026-11-18, item 1). The Kris
    # player's skip may only go as fast as the slowest game: the other game shows every page and the
    # text closes in both. The guest holds C too (it must do nothing there).
    "skip_hold_c": dict(
        seconds=80,
        A=Q_A + "arr:flag:10:1;wait:30;talk:* One./|* Two./|* Three./|* Four./|* Five./|* Six./|* Seven./|* Eight./;"
                "until:dlg;wait:5;hold:c:450;wait:20;dump:K1;until:nodlg;wait:30;dump:K2;wait:600",
        B=Q_B + "arr:flag:10:1;until:hasmirror;hold:c:300;wait:20;dump:K1;until:nodlg;wait:30;dump:K2;wait:600",
    ),
    # The same with the roles swapped: the GUEST plays Kris and holds C on the host's text.
    "skip_hold_c_guestkris": dict(
        seconds=80,
        A=Q_A.replace("pick:1;", "pick:2;") + "arr:flag:10:1;wait:30;talk:* One./|* Two./|* Three./|* Four./|* Five./|* Six./|* Seven./|* Eight./;"
                "until:dlg;wait:5;hold:c:300;wait:20;dump:K1;until:nodlg;wait:30;dump:K2;wait:600",
        B=Q_B.replace("pick:2;until:char:2:2;", "pick:1;until:char:2:1;") + "arr:flag:10:1;until:hasmirror;wait:5;hold:c:450;wait:20;dump:K1;until:nodlg;wait:30;dump:K2;wait:600",
    ),
    # Votes with two players (playtest 2026-11-18, item 2).
    # A watching guest (Susie not in the party): until 0.11 it voted; since 0.12 only players in the party vote.
    "vote_watcher": dict(
        seconds=90,
        A=Q_A.replace("party:1:2:0", "party:1:0:0") + "setopt:3;wait:90;ask:1;until:dlg;wait:70;press:z;until:choice;wait:40;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:600",
        B=Q_B + "wait:30;dump:V0;until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:600",
    ),
    # Both present: simultaneous casts, then the guest's vote decides a second question.
    "vote2": dict(
        seconds=110,
        A=Q_A + "setopt:3;wait:90;ask:1;until:dlg;wait:70;press:z;until:choice;wait:30;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;"
                "wait:90;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:600",
        B=Q_B + "until:choice;wait:30;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;"
                "until:choice;wait:90;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:600",
    ),
    # The guest never votes: after 30 s the host decides with the votes cast; nothing stays locked.
    "vote_timeout": dict(
        seconds=110,
        A=Q_A + "setopt:3;wait:90;ask:1;until:dlg;wait:70;press:z;until:choice;wait:30;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:600",
        B=Q_B + "until:choice;wait:20;dump:V0;until:nochoice;wait:30;dump:V1;wait:600",
    ),
    # Exit whose door has another instance id in the guest's game (the classroom exit is created at
    # run time - playtest 2026-11-18, item 5): both still go through together, nobody waits for a follow.
    "exit_runtime_door": dict(
        seconds=80,
        A=Q_A + "dump:E0;until:flag:606:1;wait:20;touchdoor;wait:150;dump:E1;wait:150;dump:E2;wait:600",
        B=Q_B + "recreatedoor;wait:10;flag:606:1;until:proposal;wait:20;neardoor;wait:200;dump:E1;wait:120;dump:E2;wait:600",
    ),
    # A dust pile busted in one game is busted in the other too (item 6) - both directions.
    "dustpile": dict(
        seconds=80,
        A=Q_A + "spawnobj:obj_dustpile:300:240;spawnobj:obj_dustpile:500:240;flag:607:1;until:flag:608:1;wait:60;logvar:obj_dustpile:bust;"
                "faceobj:obj_dustpile:1;wait:5;press:z;wait:30;flag:609:1;wait:600",
        B=Q_B + "until:flag:607:1;spawnobj:obj_dustpile:300:240;spawnobj:obj_dustpile:500:240;wait:30;faceobj:obj_dustpile:0;wait:5;press:z;"
                "wait:30;flag:608:1;until:flag:609:1;wait:60;logvar:obj_dustpile:bust;wait:600",
    ),
    # The host checks a save point: no copy of it in the guest's game, nobody waits (item 4).
    "savepoint": dict(
        seconds=90,
        A=Q_A + "warp:room_dark1a;wait:150;faceobj:obj_savepoint;wait:5;press:z;until:dlg;advance:240;wait:30;dump:S1;press:r;wait:5;press:z;wait:60;dump:S2;wait:600",
        B=Q_B + "until:room:room_dark1a;wait:150;dump:S0;wait:110;dump:S1;walk:r:10;wait:20;dump:S2;wait:600",
    ),
    # The guest checks a save point: its save is refused, the host gets no copy and does not wait.
    "savepoint_guest": dict(
        seconds=90,
        A=Q_A + "warp:room_dark1a;wait:150;dump:S0;wait:200;dump:S1;walk:r:10;wait:20;dump:S2;wait:600",
        B=Q_B + "until:room:room_dark1a;wait:150;faceobj:obj_savepoint;wait:5;press:z;until:dlg;advance:240;wait:30;dump:S1;press:z;wait:60;press:x;wait:10;press:x;wait:60;dump:S2;wait:600",
    ),
    # Story-choice voting: 3 voters (majority), then a tie after one player dropped out
    # (Kris decides).
    "vote": dict(
        seconds=95, players=["A", "B", "C"],
        A=P_A + "setopt:3;wait:60;until:hasmirror;wait:70;press:z;until:choice;wait:20;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:40;press:z;"
                "until:flag:601:1;until:hasmirror;wait:70;press:z;until:choice;wait:20;press:l;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:900",
        B=P_B + "wait:150;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:40;press:z;"
                "wait:300;flag:601:1;wait:60;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V2;wait:900",
        C=P_C + "until:choice;wait:20;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;blackout:1;wait:900;blackout:0;wait:900;dump:V3",
    ),
    # A shared battle: everyone picks their own command, presses their own attack bar,
    # steers their own soul; then Ralsei's player drops out (auto DEFEND) and comes back.
    "battle": dict(
        seconds=150, players=["A", "B", "C"],
        A=P_A + "arr:charauto:2:0;wait:30;dump:B0;battle:4;until:charturn:0;wait:40;dump:B1;"
                "press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;until:mnfight:2;wait:45;dump:B3;shot:souls;"
                "until:turn:2;wait:40;dump:B4;press:l;wait:8;press:z;until:mnfight:2;wait:20;dump:B5;until:turn:3;wait:60;dump:B7;wait:3000",
        B=P_B + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;dump:B1;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;"
                "until:mnfight:2;walk:r:14;wait:20;dump:B3;until:turn:2;wait:40;dump:B4;until:charturn:1;wait:20;press:l;wait:8;press:z;"
                "until:mnfight:2;wait:20;dump:B5;until:turn:3;wait:60;dump:B7;wait:3000",
        C=P_C + "arr:charauto:2:0;until:battle;until:charturn:0;wait:20;press:z;wait:10;press:r;wait:10;dump:B1;until:charturn:2;wait:30;"
                "press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;until:mnfight:2;walk:l:14;wait:20;dump:B3;"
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
        A=P_A + "arr:weapon:0:7;arr:item:2:0;arr:item:3:0;arr:item:4:0;wait:90;flag:600:1;wait:150;dump:I1;"
                "press:c;wait:20;press:r;wait:10;press:z;wait:15;dump:M1;press:r;wait:10;dump:M2;press:l;wait:10;dump:M3;press:x;wait:10;press:x;wait:10;press:x;wait:600",
        B=P_B + "until:flag:600:1;pickup:4;wait:6;swap:1:0;wait:120;dump:I1;"
                "press:c;wait:20;press:r;wait:10;press:z;wait:15;dump:M1;press:l;wait:10;dump:M2;press:r;wait:10;press:r;wait:10;dump:M3;press:x;wait:10;press:x;wait:10;press:x;wait:600",
        C=P_C + "until:flag:600:1;pickup:5;wait:6;swap:2:0;wait:120;dump:I1;wait:600",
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
    ck("walking into the exit only PROPOSES it (host still in the room, phase 1)",
       _f(A.get("E1"), "room") == "room_field1" and (_f(A.get("E1"), "ex") or "").startswith("1:"))
    ck("the others see the proposal and were not moved", (_f(B.get("Ep"), "ex") or "").startswith("1:") and _f(B.get("Ep"), "me") == _f(B.get("E0"), "me"))
    ck("with one player still far away the party does not go (phase 1)", (_f(B.get("E2"), "ex") or "").startswith("1:") and _f(B.get("E2"), "room") == "room_field1")
    ck("a player who stays idle is shown as AFK to the others", "AFK" in ta and "AFK" in tb)
    xy = lambda d: [float(v) for v in (_f(d, "me") or "(0,0)").strip("()").split(",")]
    ck("walking on into a waiting exit keeps the player at its edge (not out of the room)",
       _f(A.get("E1b"), "room") == "room_field1" and xy(A.get("E1b"))[0] >= xy(A.get("E1"))[0] - 2)
    ck("before the last player arrived nobody had left the room",
       _f(C.get("E6"), "room") == "room_field1" and "another room" not in _others(C.get("E6")) and _f(B.get("E5"), "room") == "room_field1")
    rooms = {_f(A.get("E9"), "room"), _f(B.get("E9"), "room"), _f(C.get("E9"), "room")}
    ck("when the last player arrived the whole party went through together - no button pressed",
       len(rooms) == 1 and None not in rooms and "room_field1" not in rooms)
    ck("exactly one GO for the proposal", ta.count("exit GO: everybody is at door") == 1)


def check_dialog(ck, A, B, C, ta, tb, tc):
    ck("Susie's text box is mirrored to Kris and Ralsei", _f(A.get("D1"), "mirror") == "1" and _f(C.get("D1"), "mirror") == "1")
    ck("Susie's and Ralsei's Z did not move the text (still page 0)", _f(B.get("D1"), "page") == "0" and _f(C.get("D1"), "page") == "0")
    ck("Kris's Z moved Susie's real dialogue (page 1 in both games)", _f(A.get("D2"), "page") == "1" and "page 0 -> 1" in tb)
    ck("Kris's second Z closed the dialogue everywhere", all(_f(x.get("D3"), "writers") == "0" for x in (A, B, C)))
    ck("Kris's story question is shown to everyone", all(_f(x.get("D4"), "choicers") == "1" for x in (A, B, C)))
    ck("the others' choice cursors follow Kris (Susie's own arrow ignored)", _f(B.get("D4"), "mychoice") == "1" and _f(C.get("D4"), "mychoice") == "1")
    ck("Kris's choice (No) applied in all three games", all(_f(x.get("D5"), "choice") == "1" for x in (A, B, C)))
    ck("the mirrors closed after the choice", all(_f(x.get("D5"), "choicers") == "0" for x in (A, B, C)))


def check_deep(ck, A, B, C, ta, tb, tc):
    ck("Susie's text is mirrored to Kris; Susie's Z did not move it", _f(A.get("D1"), "mirror") == "1" and _f(B.get("D1"), "page") == "0")
    ck("Kris's Z moved it (page 1) and the second closed it in both games",
       _f(A.get("D2"), "page") == "1" and _f(A.get("D3"), "writers") == "0" and _f(B.get("D3"), "writers") == "0")
    r0, ra, rb = _f(A.get("E0"), "room"), _f(A.get("E1"), "room"), _f(B.get("E1"), "room")
    ck("door gather: both went to the next room together", ra is not None and ra == rb and ra != r0)
    # (the next room runs its own story scene; the battle happens back in the first room)
    ck("back in the first room with Kris + Susie + Ralsei for the battle", "party=1,2,3" in (B.get("B1") or "") and _f(B.get("B1"), "room") == "room_dw_castle_area_1")
    ck("one battle joined by both games", _f(A.get("B1"), "parts") == "2" and _f(B.get("B1"), "parts") == "2")
    acts = [_f(x.get("B3"), "act") for x in (A, B)]
    ck("each chose FIGHT for their own character, Kris also for unplayed Ralsei; same in both", acts[0] == "1,1,1" and acts[0] == acts[1])
    # (a dump can land just after the attack phase ended in one game: bars are then gone there)
    bars = [x for x in (_f(A.get("B2"), "bars"), _f(B.get("B2"), "bars")) if x]
    ck("both attack bars scored, same points wherever captured",
       len(bars) > 0 and len(set(bars)) == 1 and all(v != "0" for v in bars[0].split(",")[:2]))
    ck("enemy turn: each game sees the other soul", _f(A.get("B3"), "souls") == "1" and _f(B.get("B3"), "souls") == "1")
    mhp = [_f(x.get("B4"), "mhp") for x in (A, B)]
    ck("same enemy HP after the attacks, turn 2 reached", mhp[0] is not None and mhp[0] == mhp[1] and _f(B.get("B4"), "turn") == "2")
    ck("no game errors", "ERROR in" not in ta + tb)


def check_battle_nosession(ck, A, B, C, ta, tb, tc):
    ck("single game, no session: the enemy turn starts (bullet phase or back to the menu)",
       _f(A.get("N3"), "mnfight") in ("2", "0") and _f(A.get("N3"), "turn") is not None)


def _pages(t, n):
    """every page turn 0->1 ... (n-1)->n of one text key appears in this log"""
    keys = {}
    for m in re.finditer(r"text (\w+) page (\d+) -> (\d+)", t):
        keys.setdefault(m.group(1), set()).add(int(m.group(2)))
    return any(all(p in v for p in range(n)) for v in keys.values())


def check_skip(ck, A, B, C, ta, tb, tc, kris="A"):
    K, O = (A, B) if kris == "A" else (B, A)
    tk, to = (ta, tb) if kris == "A" else (tb, ta)
    ck("the Kris player's held C went through all 8 pages", _pages(tk, 7))
    ck("the other game showed and turned every page too (nobody left behind)", _pages(to, 7))
    ck("the text closed in both games", _f(K.get("K2"), "writers") == "0" and _f(O.get("K2"), "writers") == "0")
    ck("skipping waited for the other game (page barrier used)", "waiting for the others to show page" in tk)
    ck("no 'still behind after 5 s' (the skip never outran the other game)", "still behind after 5 s" not in tk)
    ck("the non-Kris player's own C moved nothing (its game never led a page turn)",
       "catching up" not in tk)


def check_vote_watcher(ck, A, B, C, ta, tb, tc):
    # Until 0.11 a watching player's vote counted (playtest 2026-11-18). 0.12 (playtest 2026-11-22, on request):
    # only players whose character is in the party vote - the watcher is told so and the host counts Kris alone.
    ck("the guest was watching (Susie not in the party)", _f(B.get("V0"), "spec") == "1")
    ck("the watching guest's vote does not count (0.12): told it is watching, nothing counted", "Only players in the party vote" in tb and "vote: P2 -> option" not in ta)
    ck("Kris's vote alone decides: option 0", "vote: P1 -> option 0" in ta and "vote closed: option 0" in ta)
    ck("the result was applied in both games", _f(A.get("V1"), "choice") == "0" and _f(B.get("V1"), "choice") == "0")
    ck("no choice box left open", _f(A.get("V1"), "choicers") == "0" and _f(B.get("V1"), "choicers") == "0")


def check_vote2(ck, A, B, C, ta, tb, tc):
    ck("simultaneous casts: both counted, same option -> applied in both", "vote closed: option 1" in ta
       and _f(A.get("V1"), "choice") == "1" and _f(B.get("V1"), "choice") == "1")
    ck("second question: the guest's late vote completes it", ta.count("vote closed") == 2
       and _f(A.get("V2"), "choice") == "0" and _f(B.get("V2"), "choice") == "0")
    ck("no choice box left open", _f(A.get("V2"), "choicers") == "0" and _f(B.get("V2"), "choicers") == "0")


def check_vote_timeout(ck, A, B, C, ta, tb, tc):
    ck("the guest had the question but did not vote", _f(B.get("V0"), "choicers") == "1")
    ck("after 30 s the host decided with the votes cast", "30 s without 1 vote(s)" in ta and "vote closed: option 1" in ta)
    ck("the result was applied in both games, nothing left open",
       _f(A.get("V1"), "choice") == "1" and _f(B.get("V1"), "choice") == "1" and _f(B.get("V1"), "choicers") == "0")


def check_exit_runtime_door(ck, A, B, C, ta, tb, tc):
    ck("the guest's doors have other instance ids than the host's", "TEST recreatedoor" in tb)
    r0, ra, rb = _f(A.get("E0"), "room"), _f(A.get("E2"), "room"), _f(B.get("E2"), "room")
    ck("both went through the exit together into the same room", ra is not None and ra == rb and ra != r0)
    ck("the guest found the door by object and place and ran it itself", "exit GO: through door" in tb and "door not found" not in tb)
    ck("one GO for the proposal", ta.count("exit GO: everybody is at door") == 1)


def check_dustpile(ck, A, B, C, ta, tb, tc):
    ck("the guest's bust was replayed in the host's game", "replay: P2 checked obj_dustpile - same here" in ta)
    ck("host: pile 1 busted, pile 2 not yet", "TEST logvar obj_dustpile bust=1,0" in ta)
    ck("the host's bust was replayed in the guest's game", "replay: P1 checked obj_dustpile - same here" in tb)
    ck("guest: both piles busted", "TEST logvar obj_dustpile bust=1,1" in tb)
    ck("no party scene started for a dust pile", "story event" not in ta + tb)


def check_savepoint(ck, A, B, C, ta, tb, tc, who="host"):
    me, other = (ta, tb) if who == "host" else (tb, ta)
    ck("no party scene for the save point (no copy, no waiting)", "by checking obj_savepoint" not in ta + tb and "story event" not in ta + tb)
    ck("its text stayed with the player who checked it (not mirrored to the other game)", "mirroring P" not in (tb if who == "host" else ta))
    ck("the player who checked it turned its pages (no 20 s wait)", "no answer from the Kris player" not in me and "waiting for the others" not in me)
    ck("the other player can move while the save point is in use",
       ((A if who == "guest" else B).get("S2") or "") != "" and _f((A if who == "guest" else B).get("S1"), "interact") == "0")
    if who == "guest":
        # 0.9: a guest's SAVE is refused locally (nothing written in the guest's own save area) and becomes a
        # request the host carries out (playtest 2026-11-20, item 2) - stricter than the old toast check
        import os
        gsaves = [f for f in os.listdir(os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_coopB")) if f.startswith("filech")]
        ck("the guest's own save is refused (no file written in the guest's save area)", gsaves == [] and "save: asked the host to save" in tb)
        ck("the host saved instead", "save: the host saved (P2's request)" in ta)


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
    # With latency the two "simultaneous" actions may become sequential (a legal order, nothing refused);
    # the invariants below hold either way.
    ck("two pick-ups at once (same free slot): both items kept, same inventory everywhere",
       its[0] is not None and its[0] == its[1] == its[2] and "4" in its[0].split(",") and "5" in its[0].split(","))
    w = [(_f(x.get("I1"), "weapon0"), _f(x.get("I1"), "cw")) for x in (A, B, C)]
    def count7(t):
        if t[0] is None or t[1] is None: return -1
        return [t[0]].count("7") + t[1].split(",").count("7")
    def bag(t):
        if t[0] is None or t[1] is None: return None
        return sorted([t[0]] + t[1].split(","))
    ck("two players swapped for the same weapon: exactly one has it, nothing duplicated or lost, same everywhere",
       all(count7(t) == 1 for t in w) and w[0] == w[1] == w[2] and bag(w[0]) == ["1", "2", "3", "7"])
    ck("a refused player is told (when the host had to refuse)",
       ("refused P" not in ta) or ("Someone else got to it first" in tb + tc))
    ck("each player may equip only their own character", all(_f(x.get("I1"), "eqslots") == "1" for x in (A, B, C)))
    ck("EQUIP menu opened with C on Susie's game starts on Susie and arrows never leave her",
       _f(B.get("M1"), "submenu") == "10" and all(_f(B.get(k), "charselect") == "1" for k in ("M1", "M2", "M3")))
    ck("EQUIP menu on Kris's game stays on Kris (Ralsei belongs to his player)",
       _f(A.get("M1"), "submenu") == "10" and all(_f(A.get(k), "charselect") == "0" for k in ("M1", "M2", "M3")))


def check_collision(ck, A, B, C, ta, tb, tc):
    ck("Susie keeps Kris's collision box (same size, Kris's mask)", _f(A.get("K2"), "bbox") == _f(B.get("K2"), "bbox") and "kris" in (_f(B.get("K2"), "mask") or ""))
    ck("walking up from the same spot: Kris and Susie stop at the same place", _f(A.get("K2"), "me") == _f(B.get("K2"), "me") and _f(A.get("K2"), "me") != "(450,330)")
    ck("walking down from the same spot: same place too", _f(A.get("K3"), "me") == _f(B.get("K3"), "me") and _f(A.get("K3"), "me") != "(450,330)")
    ck("Susie's sprite is drawn up/left so her feet are on the collision box",
       (_f(B.get("K2"), "drawoff") or "0,0") != "0,0" and (_f(B.get("K2"), "drawoff") or "0,0").split(",")[1].startswith("-"))
    m = re.findall(r"sprite offset (\w+) \((\w+)\): (-?\d+),(-?\d+)", ta)
    ck("offsets computed for Susie and Ralsei in both worlds", len(m) >= 4)


def check_solo(ck, A, B, C, ta, tb, tc):
    import os, json
    pf = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "builds", "dev", "prefs_A.json")
    try: saved = json.load(open(pf))
    except Exception: saved = {}
    ck("personal settings changed in the game were stored by the sidecar (outside the save folder)",
       abs(saved.get("soul_alpha", 0) - 0.3) < 0.001 and saved.get("names") == 0)
    ck("no session: walking into a door changes the room at once (original behaviour)",
       _f(A.get("S0"), "room") == "room_field1" and _f(A.get("S1"), "room") not in (None, "room_field1"))
    ck("session with only the host: doors still work at once", _f(A.get("S2"), "active") == "1" and _f(A.get("S3"), "room") not in (None, "room_field1"))
    ck("the only player advances and closes text normally", _f(A.get("S4"), "writers") == "0" and "page 0 -> 1" in ta)
    ck("one player commands all three characters (Kris, Susie, Ralsei chose FIGHT)", _f(A.get("S5"), "act") == "1,1,1")
    ck("the attacks landed (enemy HP below its 120)", float((_f(A.get("S5"), "mhp") or "120").split(",")[0]) < 120)
    ck("the battle ended normally and the player is back in the room", _f(A.get("S7"), "bt") == "0/0" and _f(A.get("S7"), "room") == "room_field1" and "battle over" in ta)


SCENARIO_CHECKS = {"exit_runtime_door": check_exit_runtime_door, "dustpile": check_dustpile,
                   "savepoint": check_savepoint, "savepoint_guest": lambda *a: check_savepoint(*a, who="guest"),
                   "vote_watcher": check_vote_watcher, "vote2": check_vote2, "vote_timeout": check_vote_timeout,
                   "skip_hold_c": check_skip,
                   "skip_hold_c_guestkris": lambda *a: check_skip(*a, kris="B"),
                   "deep": check_deep, "battle_nosession": check_battle_nosession, "solo": check_solo, "exits": check_exits, "dialog": check_dialog, "vote": check_vote, "battle": check_battle,
                   "buster": check_buster, "items": check_items, "collision": check_collision}


# ---------------------------------------------------------------- disconnects, consecutive exits, ready check
_J = "until:linked;wait:{w};join:127.0.0.1:27050;until:members:{n};pick:{c};until:char:{pid}:{c};ready;until:world;until:room:room_field1;wait:120;"

NEW_SCENARIOS.update({
    # Dialogue with disconnects: the Kris player drops out (the host takes over moving the
    # text), then the player whose dialogue is mirrored drops out (the mirrors close).
    # Host plays Ralsei, P2 Kris, P3 Susie.
    "dialog2": dict(
        seconds=110, players=["A", "B", "C"],
        A="until:linked;dark:1;set:plot:10;party:1:2:3;warp:room_field1;wait:30;host;until:members:3;pick:3;until:allready;start;until:active;wait:150;"
          "until:hasmirror;wait:20;dump:X1;until:flag:602:1;wait:220;press:z;wait:40;dump:X2;wait:30;press:z;wait:40;dump:X3;"
          "until:hasmirror;wait:20;dump:X4;wait:450;dump:X5;wait:900",
        B=_J.format(w=60, n=2, c=1, pid=2) + "until:hasmirror;wait:30;dump:X1;flag:602:1;wait:10;blackout:1;wait:600;blackout:0;wait:700;dump:X6;wait:900",
        C=_J.format(w=90, n=3, c=2, pid=3) + "talk:* Hello from Susie./|* Second page./;until:dlg;wait:20;dump:X1;until:nodlg;wait:10;dump:X3;"
          "wait:60;talk:* Leaving soon./|* Bye./;until:dlg;wait:60;blackout:1;wait:600;blackout:0;wait:400;dump:X6;wait:900",
    ),
    # Exits with a disconnect, then a second exit right after: the party is not held
    # hostage by a player who left, and the returning player is brought to the party.
    "exits2": dict(
        seconds=120, players=["A", "B", "C"],
        # Ralsei's player drops out: the exit does not wait for an offline player (automatic exits)
        A=P_A + "wait:60;touchdoor;wait:420;dump:Y1;wait:60;touchdoor;wait:200;dump:Y2;wait:1100;dump:Y3",
        B=P_B + "until:proposal;neardoor;wait:420;dump:Y1;until:proposal;wait:20;neardoor;wait:200;dump:Y2;wait:1100;dump:Y3",
        C=P_C + "blackout:1;wait:900;blackout:0;wait:700;dump:Y3",
    ),
    # 0.12 (playtest 2026-11-22): no ready check before a scripted battle any more - it starts in every game
    # without anybody pressing Z, also with the old lobby option bit still set (setopt:5). Until 0.11 this
    # scenario tested the ready check itself (the battle waited for everyone); that check was removed on request.
    "ready": dict(
        seconds=80, players=["A", "B", "C"],
        A=P_A + "setopt:5;wait:60;battle:4;wait:20;dump:R0;until:battle;wait:30;dump:R3;wait:900",
        B=P_B + "until:battle;wait:30;dump:R3;wait:900",
        C=P_C + "until:battle;wait:30;dump:R3;wait:900",
    ),
})


def check_dialog2(ck, A, B, C, ta, tb, tc):
    ck("Susie's text is mirrored to the host (Ralsei) and Kris", _f(A.get("X1"), "mirror") == "1" and _f(B.get("X1"), "mirror") == "1")
    ck("Kris's player dropped out: the host moved the text on instead (page 1)", _f(A.get("X2"), "page") == "1" and "page 0 -> 1" in tc)
    ck("...and closed it everywhere", _f(A.get("X3"), "writers") == "0" and _f(C.get("X3"), "writers") == "0")
    ck("the next text of Susie's player is mirrored again", _f(A.get("X4"), "mirror") == "1")
    ck("Susie's player dropped out: the mirror closed and the host can move again",
       _f(A.get("X5"), "mirror") == "0" and _f(A.get("X5"), "interact") == "0" and "closing the mirrored dialogue of P3" in ta)
    ck("Kris's player is back as Kris", "P2:1" in (B.get("X6") or ""))


def check_exits2(ck, A, B, C, ta, tb, tc):
    r1 = (_f(A.get("Y1"), "room"), _f(B.get("Y1"), "room"))
    ck("a player who disconnected does not block the others' exit", r1[0] == r1[1] and r1[0] not in (None, "room_field1"))
    r2 = (_f(A.get("Y2"), "room"), _f(B.get("Y2"), "room"))
    ck("a second exit right after the first: again together", r2[0] == r2[1] and r2[0] not in (None, r1[0]))
    ck("the returning player is brought to the party's room", _f(C.get("Y3"), "room") == _f(A.get("Y3"), "room") and _f(A.get("Y3"), "room") is not None)
    ck("host log: two GOs", ta.count("exit GO: everybody is at door") == 2)


def check_ready(ck, A, B, C, ta, tb, tc):
    ck("no ready check is opened for the scripted battle (0.12)", "ready check opened" not in ta and (_f(A.get("R0"), "rd") or "0").startswith("0"))
    ck("nobody pressed anything: the battle started in all three games", all("myfight=" in (x.get("R3") or "") for x in (A, B, C)))
    ck("host log: the arena opened once every fighter's game joined", "BEGIN (every fighter is in)" in ta)
    ck("no game waited for a confirmation", "ready check passed" not in ta + tb + tc)


SCENARIO_CHECKS.update({"dialog2": check_dialog2, "exits2": check_exits2, "ready": check_ready})


# ---------------------------------------------------------------- screenshots of the multiplayer UI
# (the game saves its own frame with screen_save into its dev save area - never the desktop)
NEW_SCENARIOS.update({
    # (the enemy gets 9999 HP in all three games: the shot of the souls needs the enemy's turn - with
    # normal HP the three attacks won the battle first, 2026-11-19)
    "visual": dict(
        seconds=120, players=["A", "B", "C"], prefs={"C": '{"afk_seconds": 15}'},
        A=P_A + "touchdoor;wait:120;shot:exit;awaydoor;wait:60;f2;wait:30;shot:f2;f2;wait:30;setopt:3;wait:60;"
                "until:hasmirror;wait:70;press:z;until:choice;wait:30;press:l;wait:5;press:z;wait:40;shot:vote;"
                "until:nochoice;wait:40;press:z;wait:90;battle:4;until:charturn:0;arr:monsterhp:0:9999;wait:20;press:z;wait:8;press:z;"
                "until:attack;wait:12;mash:z:60;until:mnfight:2;wait:40;shot:souls;wait:2000",
        B=P_B + "until:proposal;wait:60;neardoor;wait:60;shot:exitb;awaydoor;wait:420;ask:1;until:dlg;wait:70;press:z;until:choice;wait:20;press:r;wait:5;press:z;"
                "until:battle;until:charturn:0;arr:monsterhp:0:9999;until:charturn:1;wait:20;press:z;wait:8;press:z;until:attack;wait:12;mash:z:60;until:mnfight:2;wait:40;shot:soulsb;wait:2000",
        C=P_C + "until:choice;wait:200;press:r;wait:5;press:z;"
                "until:battle;until:charturn:0;arr:monsterhp:0:9999;until:charturn:2;wait:20;press:z;wait:8;press:z;until:attack;wait:12;mash:z:60;until:mnfight:2;wait:2000",
    ),
})
SCENARIO_CHECKS.update({"visual": lambda ck, A, B, C, ta, tb, tc: ck("screenshots saved", "shot saved: shot_souls" in ta)})


# ---------------------------------------------------------------- reproductions of the 2026-11-17 Steam playtest
NEW_SCENARIOS.update({
    # Lancer scene: host = Kris walks into the trigger; guest = Susie elsewhere in the room.
    "repro_lancer": dict(
        seconds=70,
        A="until:linked;dark:1;set:plot:14;party:1:2:0;warp:room_dark_chase1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;"
          "dump:L0;pos:1080:530;wait:40;dump:L1;wait:60;dump:L2;shot:lancer_a1;wait:900",
        B="until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_dark_chase1;wait:120;"
          "dump:L0;wait:40;dump:L1;wait:60;dump:L2;shot:lancer_b1;wait:60;shot:lancer_b2;dump:L3;wait:900",
    ),
})
SCENARIO_CHECKS.update({"repro_lancer": lambda ck, A, B, C, ta, tb, tc: ck("ran", True)})


from coop_playtest import SCENARIOS as _PT, CHECKS as _PTC
NEW_SCENARIOS.update(_PT)
SCENARIO_CHECKS.update(_PTC)

# playtest 2026-11-20 (0.9 development)
from coop_scenarios09 import SCENARIOS as _S09, CHECKS as _C09
NEW_SCENARIOS.update(_S09)
SCENARIO_CHECKS.update(_C09)

# 0.10 development (multiplayer improvements brief)
from coop_scenarios10 import SCENARIOS as _S10, CHECKS as _C10
NEW_SCENARIOS.update(_S10)
SCENARIO_CHECKS.update(_C10)

# 0.10 development, continued (playtest 2026-11-20 evening: screenshots + the guest's log)
from coop_scenarios10b import SCENARIOS as _S10B, CHECKS as _C10B
NEW_SCENARIOS.update(_S10B)
SCENARIO_CHECKS.update(_C10B)

# 0.11 development (playtest 2026-11-21: milestones 40-44)
from coop_scenarios11 import SCENARIOS as _S11, CHECKS as _C11
NEW_SCENARIOS.update(_S11)
SCENARIO_CHECKS.update(_C11)

# 0.11.1 (the glow puzzle solved without Susie, her reunion skipped)
from coop_scenarios111 import SCENARIOS as _S111, CHECKS as _C111
NEW_SCENARIOS.update(_S111)
SCENARIO_CHECKS.update(_C111)

# 0.12.0-dev (playtest 2026-11-22: enemies, battle turns, ready check, votes, noclip, hearts)
from coop_scenarios12 import SCENARIOS as _S12, CHECKS as _C12
NEW_SCENARIOS.update(_S12)
SCENARIO_CHECKS.update(_C12)


# ---------------------------------------------------------------- network stress (simulated)
# <name>_lossy = the same scenario and checks with 10% packet loss and 60-120 ms latency.
_LOSSY = {"battle": 190, "story_susie": 200, "dialog": 100,
          "exits": 140, "exits2": 140, "vote": 125, "items": 110, "sdk_late": 150, "skip_hold_c": 120, "vote2": 150}
for _name, _secs in _LOSSY.items():
    _sc = dict(NEW_SCENARIOS[_name]); _sc["lag"] = "60,60"; _sc["loss"] = 10; _sc["seconds"] = _secs
    if _name == "dialog":
        # B's and C's cursor snapshots came ~0.7 s after Kris's arrow (runs 2026-11-20: C, then B, missed
        # it): one lost reliable message is resent after up to 1 s (Rto = 2.5 RTT). Look ~2 s later,
        # still well before Kris's Z (120 frames after the choice opened).
        assert "until:choice;wait:40;dump:D4" in _sc["C"] and "press:l;wait:20;dump:D4" in _sc["B"]
        _sc["C"] = _sc["C"].replace("until:choice;wait:40;dump:D4", "until:choice;wait:75;dump:D4")
        _sc["B"] = _sc["B"].replace("press:l;wait:20;dump:D4", "press:l;wait:55;dump:D4")
    NEW_SCENARIOS[_name + "_lossy"] = _sc
    SCENARIO_CHECKS[_name + "_lossy"] = SCENARIO_CHECKS[_name]

# <name>_harsh = 20% loss and 100-200 ms latency (a bad connection). The checks look at snapshots
# taken a fixed time after an action, so every scripted wait is doubled: they then test that the
# outcome arrives, not how fast.
import re as _re
for _name, _secs in {"battle": 300, "dialog": 200, "story_susie": 330, "exits": 260, "skip_hold_c": 160}.items():
    _sc = dict(NEW_SCENARIOS[_name]); _sc["lag"] = "100,100"; _sc["loss"] = 20; _sc["seconds"] = _secs
    for _t in ("A", "B", "C"):
        # battle waits are gameplay timing (when a bar is pressed decides the damage): not scaled
        if _t in _sc and _name != "battle": _sc[_t] = _re.sub(r"wait:(\d+)", lambda m: "wait:" + str(int(m.group(1)) * 2), _sc[_t])
    NEW_SCENARIOS[_name + "_harsh"] = _sc
    SCENARIO_CHECKS[_name + "_harsh"] = SCENARIO_CHECKS[_name]
