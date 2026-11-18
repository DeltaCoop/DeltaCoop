"""Regression scenarios for the 2026-11-17 two-PC Steam playtest (see docs/PLAYTEST_2026-11-17.md).

Host = A, guest = B. Every run uses separate patched copies of the game with their own test
save areas (never the real save folder). The original story content of Chapter 1 is used:
the Susie meeting (obj_dustpile_susie, started by checking an object, Susie not yet in the
party), the Lancer scene (obj_lancerchaseevent, started by Kris's position), the Legend.
"""
import re


def _f(d, name):
    m = re.search(r"(?:^| )" + re.escape(name) + r"=(\S+)", d or "")
    return m.group(1) if m else None


def _w(d, obj):
    m = re.search(re.escape(obj) + r"=([^ @]+)@", d or "")
    return m.group(1) if m else None


def _P2(room, plot, party, extra_a="", host_char=1, guest_char=2):
    a = ("until:linked;dark:1;set:plot:%d;party:%s;warp:%s;wait:30;host;until:members:2;pick:%d;"
         "until:allready;start;until:active;wait:150;%s") % (plot, party, room, host_char, extra_a)
    b = ("until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:%d;until:char:2:%d;ready;"
         "until:world;until:room:%s;wait:120;") % (guest_char, guest_char, room)
    return a, b


_sa, _sb = _P2("room_dark7", 12, "1:0:0", "watch:obj_dustpile_susie;")
_la, _lb = _P2("room_dark_chase1", 14, "1:0:0", "watch:obj_lancerchaseevent;")   # the real story: Susie left
_ra, _rb = _P2("room_dark_eyepuzzle", 12, "1:0:0")
_da, _db = _P2("room_field1", 14, "1:2:0")

# (dump L3 right after the scene in both games: afterwards the idle party stands in Lancer's chase and
#  may be caught - a synced game over - which is a different moment, not a scene result)
_LANCER_A = _la + "dump:L0;pos:1080:530;wait:50;dump:L1;mash:z:450;until:noevent;wait:60;dump:L3;wait:600"
_LANCER_B = _lb + "watch:obj_lancerchaseevent;dump:L0;until:event;wait:50;dump:L1;until:noevent;wait:60;dump:L3;wait:600"

SCENARIOS = {
    # Control: the Lancer chase in plain single player (no session at all), same warped state.
    "control_lancer_solo": dict(
        seconds=70, players=["A"],
        A="until:linked;dark:1;set:plot:14;party:1:0:0;warp:room_dark_chase1;wait:60;watch:obj_lancerchaseevent;pos:1080:530;wait:50;dump:C1;mash:z:1200;wait:30;dump:C2;wait:600",
    ),
    # The real Susie meeting: Susie NOT in the party (like the playtest save); the guest picked
    # her. Kris checks the dust pile; the scene must run in both games and Susie must only
    # appear when the story adds her.
    "story_susie": dict(
        seconds=170,
        A=_sa + "dump:S0;faceobj:obj_dustpile_susie;wait:20;press:z;wait:45;dump:S1;mash:z:1050;until:noevent;wait:30;dump:S2;"
                "pos:450:600;wait:10;mash:z:600;until:plot:14;wait:60;dump:S4;wait:600",
        B=_sb + "watch:obj_dustpile_susie;dump:S0;walk:r:20;wait:10;dump:SW;until:event;mash:z:40;wait:20;dump:S1;"
                "until:present;wait:20;dump:S2;until:plot:14;wait:90;dump:S3;wait:600",
    ),
    # The guest's connection drops in the middle of the Susie scene and comes back.
    "story_disconnect": dict(
        seconds=200,
        A=_sa + "faceobj:obj_dustpile_susie;wait:20;press:z;wait:45;mash:z:2400;until:noevent;wait:30;dump:D2;wait:900;dump:D4;wait:600",
        B=_sb + "watch:obj_dustpile_susie;until:event;wait:200;dump:D0;blackout:1;wait:330;blackout:0;wait:30;dump:D1;until:noevent;wait:60;dump:D3;wait:600",
    ),
    # The host vanishes in the middle of a battle and comes back 40 s later.
    "host_lost": dict(
        seconds=210,
        A=_da + "battle:4;until:charturn:0;wait:30;dump:H0;blackout:1;wait:2500;blackout:0;wait:900;dump:H2;wait:600",
        B=_db + "until:battle;until:charturn:0;wait:30;dump:B0;until:inactive;wait:30;dump:B1;mash:z:450;wait:30;dump:B2;"
                "save:0;wait:30;until:active;until:world;wait:90;dump:B3;wait:600",
    ),
    # SDK (API 3) with the example mod examples/coop_demo built in.
    "sdk_demo": dict(
        seconds=120, mods=["examples/coop_demo"],
        A=_da + "wait:30;call:demo_spawn;wait:60;call:demo_dump;call:demo_move;wait:40;call:demo_dump;flag:700:1;wait:20;call:demo_give;wait:60;flag:701:1;"
                "until:flag:702:1;wait:60;call:demo_dump;call:demo_scene;until:dlg;advance:600;wait:120;"
                "call:demo_dump;call:demo_hello;wait:30;call:demo_destroy;wait:60;call:demo_dump;flag:703:1;wait:600",
        B=_db.replace("until:linked;", "until:linked;call:demo_register_other_version;", 1)
                + "until:flag:700:1;wait:30;call:demo_dump;until:flag:701:1;wait:30;call:demo_move;wait:40;call:demo_dump;flag:702:1;"
                "until:dlg;wait:30;until:nodlg;wait:200;call:demo_dump;until:flag:703:1;wait:30;call:demo_dump;wait:600",
    ),
    # SDK: a guest that is away (10 s outage: the host sees it leave and rejoin) gets the current
    # synced objects - moved box, new owner, a box destroyed while away is gone.
    "sdk_late": dict(
        seconds=110, mods=["examples/coop_demo"],
        A=_da + "wait:30;call:demo_spawn;call:demo_spawn2;wait:60;call:demo_dump;flag:700:1;until:flag:701:1;wait:60;"
                "call:demo_far;call:demo_destroy2;wait:10;call:demo_give;wait:30;call:demo_dump;until:flag:702:1;wait:30;call:demo_dump;wait:600",
        B=_db + "until:flag:700:1;wait:30;call:demo_dump;flag:701:1;wait:30;blackout:1;wait:300;blackout:0;wait:240;call:demo_dump;"
                "call:demo_move;wait:60;call:demo_dump;flag:702:1;wait:600",
    ),
    # SDK: synced objects across room changes (box spawned in room 1, box2 in room 2, back to room 1,
    # box2 destroyed from room 1).
    "sdk_rooms": dict(
        seconds=150, mods=["examples/coop_demo"],
        A=_da + "wait:30;call:demo_spawn;wait:30;call:demo_move;call:demo_light;wait:60;call:demo_dump;flag:700:1;until:flag:701:1;"
                "touchdoor;wait:200;call:demo_dump;call:demo_spawn2;wait:60;call:demo_dump;flag:702:1;"
                "until:flag:703:1;touchdoor;wait:200;call:demo_dump;call:demo_destroy2;wait:60;call:demo_dump;flag:704:1;wait:600",
        B=_db + "until:flag:700:1;wait:20;call:demo_dump;flag:701:1;until:proposal;wait:20;neardoor;"
                "until:flag:702:1;wait:30;call:demo_dump;flag:703:1;until:proposal;wait:20;neardoor;"
                "wait:200;call:demo_dump;until:flag:704:1;wait:30;call:demo_dump;wait:600",
    ),
    # SDK scenes with a player offline: (1) the guest drops out while scene 1 runs and is back after it
    # finished; (2) scene 2 starts while the guest is offline and it returns while it still runs.
    "sdk_scene_offline": dict(
        seconds=150, mods=["examples/coop_demo"],
        A=_da + "wait:30;call:demo_scene;until:dlg;flag:700:1;wait:60;advance:600;wait:60;call:demo_dump;until:flag:701:1;wait:120;call:demo_dump;"
                "until:flag:703:1;wait:60;call:demo_scene;until:dlg;until:flag:704:1;wait:30;advance:900;wait:200;call:demo_dump;wait:600",
        B=_db + "until:flag:700:1;wait:10;blackout:1;wait:300;blackout:0;wait:150;flag:701:1;wait:100;call:demo_dump;"
                "flag:703:1;wait:30;blackout:1;wait:300;blackout:0;until:dlg;wait:30;flag:704:1;until:nodlg;wait:150;call:demo_dump;wait:600",
    ),
    # SDK usability: refused mistakes, a bound per-room object with a change callback, ownership requests
    # (granted / refused by the host's rule), the host writing an object while its owner is offline.
    "sdk_api": dict(
        seconds=120, mods=["examples/coop_demo"],
        A=_da + "wait:30;call:demo_spawn;wait:30;call:demo_mistakes;wait:30;call:demo_light;wait:60;call:demo_dump;flag:700:1;until:flag:701:1;wait:60;"
                "call:demo_dump;until:flag:702:1;wait:240;call:demo_far;wait:30;call:demo_dump;until:flag:703:1;wait:60;call:demo_dump;wait:600",
        B=_db + "until:flag:700:1;wait:20;call:demo_dump;call:demo_take;call:demo_take_marker;wait:60;call:demo_dump;flag:701:1;wait:30;"
                "flag:702:1;wait:30;blackout:1;wait:300;blackout:0;wait:240;call:demo_dump;call:demo_move;wait:30;flag:703:1;wait:600",
    ),
    # The Lancer scene starts from the position (obj_mainchara.x >= 1060) in Kris's game.
    "story_lancer": dict(seconds=120, A=_LANCER_A, B=_LANCER_B),
    # Same with 120-200 ms latency and reordering on every packet in both directions.
    "story_lancer_lag": dict(seconds=140, lag="120,80", A=_LANCER_A, B=_LANCER_B),
    # The Legend: the host skips with Z; the guest's own presses do not skip it.
    "legend": dict(
        seconds=70,
        A=_ra + "wait:60;warp:room_legend;until:obj:obj_legend;wait:150;dump:G0;press:z;wait:6;press:z;until:noobj:obj_legend;wait:20;dump:G1;wait:600",
        B=_rb + "wait:40;warp:room_legend;until:obj:obj_legend;wait:20;mash:z:60;wait:10;dump:G0;until:noobj:obj_legend;wait:20;dump:G1;wait:600",
    ),
    # Playtest crash: a non-door room change announced with an entrance whose marker the target
    # room does not have (obj_markerA in room_dark_wobbles).
    "follow_marker": dict(
        seconds=50,
        A=_ra + "dump:F0;until:room:room_dark_wobbles;wait:60;dump:F1;wait:600",
        B=_rb + "fakeroom:room_dark_wobbles:1:400:300;wait:600",
    ),
    # Presence before / after the story adds a character, and when it leaves again.
    "presence": dict(
        seconds=80,
        A=_ra + "dump:P0;wait:60;party:1:2:0;wait:90;dump:P1;wait:60;party:1:0:0;wait:90;dump:P2;wait:600",
        B=_rb + "dump:P0;until:present;wait:60;dump:P1;until:spectating;wait:60;dump:P2;wait:600",
    ),
    # Two identical text boxes in a row.
    "repeat_text": dict(
        seconds=80,
        A=_da + "talk:* Same line./;until:dlg;wait:60;dump:T1;press:z;until:nodlg;wait:3;talk:* Same line./;until:dlg;wait:60;dump:T2;press:z;until:nodlg;wait:40;dump:T3;wait:600",
        B=_db + "until:hasmirror;wait:5;dump:T1;until:nodlg;until:hasmirror;wait:5;dump:T2;until:nodlg;wait:40;dump:T3;wait:600",
    ),
}


def _phantoms(t):
    """host state lines where P2's puppet wears a Kris sprite AND is visible (= a second Kris)"""
    bad = 0
    for line in re.findall(r"^\d+ DUMP .*$", t, re.M):
        m = re.search(r"remote\[P2\]=\S+ spr=(\S+)", line); v = re.search(r"rvis\[P2\]=(\d)", line)
        if m and v and "kris" in m.group(1) and v.group(1) == "1": bad += 1
    return bad


def check_story_susie(ck, A, B, C, ta, tb, tc):
    ck("no phantom Kris: the host never shows the watching / scene-copying guest as a visible Kris (playtest 2026-11-18)",
       _phantoms(ta) == 0)
    ck("save state: Susie not in the party in both games (1,0,0)", _f(A.get("S0"), "party") == "1,0,0" and _f(B.get("S0"), "party") == "1,0,0")
    ck("guest picked Susie but is not shown: watching, invisible, hidden on the host",
       _f(B.get("S0"), "spec") == "1" and _f(B.get("S0"), "vis") == "0" and "rvis[P2]=0" in (A.get("S0") or ""))
    ck("lobby ownership kept (guest still owns Susie)", "P2:2" in (B.get("S0") or ""))
    rk = re.search(r"remote\[P1\]=(\S+)", B.get("SW") or "")
    ck("a watching player cannot walk off on their own (stays with Kris)", rk is not None and _f(B.get("SW"), "me") == rk.group(1))
    ck("Kris checked the dust pile: the guest's game ran the same scene (not a mirror)",
       "by checking obj_dustpile_susie" in tb and _f(B.get("S1"), "mirror") == "0" and _f(B.get("S1"), "writers") == "1")
    ck("same text and speaker on both screens",
       _f(A.get("S1"), "wtext") == _f(B.get("S1"), "wtext") and _f(B.get("S1"), "wtext") is not None and _f(A.get("S1"), "fc") == _f(B.get("S1"), "fc"))
    pre = tb.split("DUMP S1")[0] if "DUMP S1" in tb else ""
    ck("the guest's Z did not move the text", "DUMP S1" in tb and "page 0 -> 1" not in pre)
    ck("the story added Susie in both games and the guest now plays her",
       _f(B.get("S2"), "party") == "1,2,0" and _f(B.get("S2"), "spec") == "0" and _f(B.get("S2"), "vis") == "1")
    ck("same story state afterwards (plot 14) in both games", _f(A.get("S4"), "plot") == "14" and _f(B.get("S3"), "plot") == "14")
    ck("scene ended in the same state in both games", _w(A.get("S4"), "obj_dustpile_susie") == _w(B.get("S3"), "obj_dustpile_susie"))
    ck("host: event closed only after both finished", "done (everyone finished)" in ta and "timeout" not in ta)
    ck("Susie added once in both games mid-scene (no duplicate execution: party 1,2,0, not 1,2,2)", _f(A.get("S2"), "party") == "1,2,0" and _f(B.get("S2"), "party") == "1,2,0")
    ck("same party at the end in both games (the story has Susie leave again)", _f(A.get("S4"), "party") == _f(B.get("S3"), "party") == "1,0,0")
    ck("the free-walk part of the scene: the second part ran in both games too", ta.count("host: story event ") >= 2 and tb.count("starting our copy") + tb.count("story event starts here") >= 2)


def check_story_lancer(ck, A, B, C, ta, tb, tc):
    ck("scene triggered by Kris's position started in the guest's game too", "starting our copy at 1080" in tb)
    ck("the guest shows its own copy of the scene's text (no mirror), same text and speaker",
       _f(B.get("L1"), "mirror") == "0" and _f(B.get("L1"), "wtext") is not None
       and _f(A.get("L1"), "wtext") == _f(B.get("L1"), "wtext") and _f(B.get("L1"), "fc") == _f(A.get("L1"), "fc"))
    ck("the scene object ends in the same state in both games",
       _w(A.get("L3"), "obj_lancerchaseevent") is not None and _w(A.get("L3"), "obj_lancerchaseevent") == _w(B.get("L3"), "obj_lancerchaseevent"))
    ck("one event on the host (no duplicate, no bullet hit taken for a scene)", len(re.findall(r"host: story event \d+ by", ta)) == 1)
    ck("event closed after both finished", "done (everyone finished)" in ta)


def check_legend(ck, A, B, C, ta, tb, tc):
    ck("guest mashing Z did not skip the Legend", _f(B.get("G0"), "room") == "room_legend")
    ck("host's Z skipped it", _f(A.get("G1"), "room") not in (None, "room_legend"))
    ck("guest's game followed the host's skip to the same room", _f(B.get("G1"), "room") == _f(A.get("G1"), "room"))


def check_follow_marker(ck, A, B, C, ta, tb, tc):
    ck("following into a room without the announced entrance's marker: no crash, arrived", _f(A.get("F1"), "room") == "room_dark_wobbles")
    ck("placed at the mover's position", "placed at 400,300" in ta)


def check_presence(ck, A, B, C, ta, tb, tc):
    ck("not in the party: watching (hidden on the host)", _f(B.get("P0"), "spec") == "1" and "rvis[P2]=0" in (A.get("P0") or ""))
    ck("added to the party: playing, visible on the host, follower hidden",
       _f(B.get("P1"), "spec") == "0" and "rvis[P2]=1" in (A.get("P1") or "") and _f(A.get("P1"), "vfollow") == "0")
    ck("left the party: watching again", _f(B.get("P2"), "spec") == "1")
    ck("DeltaCoop changed no story state (party only as set)", _f(A.get("P2"), "party") == "1,0,0" and _f(B.get("P2"), "party") == "1,0,0")


def check_repeat_text(ck, A, B, C, ta, tb, tc):
    ck("guest showed BOTH identical boxes (two mirrors, neither swallowed)", tb.count("mirroring P1's dialogue") == 2)
    ck("host turned each box once", len(re.findall(r"text \w+ page 0 -> 1", ta)) == 2)
    ck("host waited for the guest to show the page before turning it", "waiting for the others to show page 0" in ta)
    ck("both closed everywhere", _f(A.get("T3"), "writers") == "0" and _f(B.get("T3"), "writers") == "0")


def check_story_disconnect(ck, A, B, C, ta, tb, tc):
    ck("host did not wait forever for the guest (event closed)", re.search(r"host: story event 1 done", ta) is not None)
    ck("guest's copy caught up after reconnecting", "catching up with the Kris player" in tb or "continuing it here" in tb)
    ck("guest's scene finished too (not stuck): same scene state as the host", _w(B.get("D3"), "obj_dustpile_susie") == _w(A.get("D2"), "obj_dustpile_susie") and B.get("D3") is not None)
    ck("same party in both games afterwards", _f(A.get("D4"), "party") == _f(B.get("D3"), "party"))


def check_host_lost(ck, A, B, C, ta, tb, tc):
    import os
    ck("guest noticed the host was gone and played on alone", "playing on alone" in tb and _f(B.get("B1"), "active") == "0")
    ck("the battle went on in the guest's game under single-player control (won: gold went up)",
       "myfight=" not in (B.get("B2") or "myfight=") and float(_f(B.get("B2"), "gold") or 0) > float(_f(B.get("B1"), "gold") or 0))
    ck("host's world wins on return (what the guest did alone is discarded: gold back to the host's)", _f(B.get("B3"), "gold") == _f(A.get("H2"), "gold"))
    gdir = os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_coopB")
    ck("saving stayed off for the guest (no save file written)", not any(f.startswith("filech") for f in os.listdir(gdir)))
    ck("when the host came back the guest rejoined with the host's world", "the host is back" in tb and _f(B.get("B3"), "active") == "1" and _f(B.get("B3"), "world") == "1")


def _demos(t):
    return re.findall(r"DEMO (.*)", t)


def check_sdk_demo(ck, A, B, C, ta, tb, tc):
    da, db = _demos(ta), _demos(tb)
    ck("demo dumps present in both games", len(da) >= 5 and len(db) >= 4)
    if len(da) < 5 or len(db) < 4: return
    bx = lambda d: (re.search(r"box=(\S+)", d) or [None, None])[1]
    ck("host spawned the box; the guest has it too", bx(da[0]) not in (None, "none") and bx(db[0]) not in (None, "none"))
    ck("owner's move (host) reached the guest: same position, new colour", bx(da[1]) == bx(db[0]) and "colour=" + str(0x40a0ff) in db[0])
    ck("ownership handed to the guest", "owner=2" in da[2] and "mine=0" in da[2] and "owner=2 mine=1" in db[1])
    ck("the new owner's move reached the host", bx(db[1]) == bx(da[2]))
    ck("mod scene ran in both games and finished for the party", "demo: scene runs here" in ta and "demo: scene runs here" in tb
       and "scene finished for the whole party" in ta and "scene finished for the whole party" in tb and "scene_done=1" in da[3])
    ck("mod event delivered", "demo: hello from P1" in tb)
    ck("destroyed everywhere", "box=none" in da[4] and "box=none" in db[-1])
    ck("host noticed the guest's different mod list", "coop_demo_extra only on their side" in ta)
    ck("no error from mod callbacks", "ERROR in mod" not in ta + tb)


def check_sdk_late(ck, A, B, C, ta, tb, tc):
    da, db = _demos(ta), _demos(tb)
    ck("demo dumps present", len(da) >= 3 and len(db) >= 3)
    if len(da) < 3 or len(db) < 3: return
    bx = lambda d: (re.search(r"box=(\S+)", d) or [None, None])[1]
    ck("guest had both boxes before the outage", "box2=yes" in db[0] and bx(db[0]) not in (None, "none"))
    ck("host saw the guest leave and rejoin", "P2 left" in ta and ta.count("P2 joined") >= 2)
    ck("after rejoining: the moved box is where the host has it, red", bx(db[1]) == bx(da[1]) and "colour=255 " in db[1])
    ck("after rejoining: the guest owns it", "owner=2 mine=1" in db[1])
    ck("after rejoining: the box destroyed while away is gone", "box2=none" in db[1])
    ck("the guest's move as the new owner reaches the host", bx(db[2]) == bx(da[2]) and bx(da[2]) != bx(da[1]))


def check_sdk_rooms(ck, A, B, C, ta, tb, tc):
    da, db = _demos(ta), _demos(tb)
    ck("demo dumps present", len(da) >= 5 and len(db) >= 4)
    if len(da) < 5 or len(db) < 4: return
    f = lambda d, k: (re.search(k + r"=(\S+)", d) or [None, None])[1]
    r1, r2 = f(da[0], "room"), f(da[1], "room")
    ck("both went through the door together", r1 != r2 and f(db[1], "room") == r2 and f(da[3], "room") == r1 and f(db[2], "room") == r1)
    ck("room 1 box is not shown in room 2", f(da[1], "box") == "none" and f(db[1], "box") == "none")
    ck("box2 spawned in room 2 is in both games", f(da[2], "box2") == "yes" and f(db[1], "box2") == "yes")
    ck("back in room 1: the box is re-created at its last position and colour (host)", f(da[3], "box") == f(da[0], "box") and f(da[3], "colour") == f(da[0], "colour"))
    ck("back in room 1: the same on the guest", f(db[2], "box") == f(da[0], "box") and f(db[2], "colour") == f(da[0], "colour"))
    ck("box2 is not shown in room 1", f(da[3], "box2") == "none" and f(db[2], "box2") == "none")
    ck("box2 destroyed from another room is forgotten everywhere", f(da[4], "known2") == "0" and f(db[3], "known2") == "0")
    ck("bound marker: re-bound in room 2 as its own (unlit) object in both games",
       f(da[1], "marker") == "0" and f(db[1], "marker") == "0" and f(db[1], "mkowner") == "1")
    ck("bound marker: back in room 1 it is lit again in both games (state kept per room)",
       f(da[0], "marker") == "1" and f(da[3], "marker") == "1" and f(db[2], "marker") == "1")


def check_sdk_scene_offline(ck, A, B, C, ta, tb, tc):
    da, db = _demos(ta), _demos(tb)
    ck("demo dumps present", len(da) >= 3 and len(db) >= 2)
    if len(da) < 3 or len(db) < 2: return
    ck("scene 1 finished on the host while the guest was away", "scene_done=1" in da[0] and "running=0" in da[0])
    ck("returning guest: scene 1 closed (done once, not running, no text left)", "scene_done=1" in db[0] and "running=0" in db[0] and "text=0" in db[0])
    ck("guest offline at the start of scene 2 plays it on return; host waited for it", "rejoined during mod scene" in ta
       and tb.count("demo: scene runs here") == 2)
    ck("scene 2 finished for both, done called exactly twice each", "scene_done=2" in da[2] and "scene_done=2" in db[1] and "running=0" in db[1])
    ck("no mod errors", "ERROR in mod" not in ta + tb)


def check_sdk_api(ck, A, B, C, ta, tb, tc):
    da, db = _demos(ta), _demos(tb)
    ck("demo dumps present", len(da) >= 4 and len(db) >= 3)
    if len(da) < 4 or len(db) < 3: return
    f = lambda d, k: (re.search(k + r"=(\S+)", d) or [None, None])[1]
    ck("all 8 deliberate API mistakes refused (and logged)", "DEMO-MISTAKES refused=8/8" in ta and ta.count("SDK: ") >= 8)
    ck("bound per-room marker: the host's change reached the guest, change callback ran",
       f(db[0], "marker") == "1" and "demo: change demo:marker@room_field1" in tb)
    ck("guest's ownership request for the box granted", f(db[1], "owner") == "2" and f(db[1], "mine") == "1")
    ck("guest's request for a marker refused by the host's rule", f(db[1], "mkowner") == "1" and "may not take demo:marker" in ta)
    bx = lambda d: [int(v) for v in f(d, "box").split(",")] if f(d, "box") not in (None, "none") else None
    a1, a2, a3, b2 = bx(da[1]), bx(da[2]), bx(da[3]), bx(db[2])
    ck("owner offline: the host moved the box (it still belongs to the guest)",
       a1 and a2 and a2[0] == a1[0] + 100 and f(da[2], "colour") == "255" and f(da[2], "owner") == "2")
    ck("owner back: it has the host's position and owns the box again", b2 == a2 and f(db[2], "owner") == "2" and f(db[2], "mine") == "1")
    ck("its next move reaches the host", a3 and a2 and a3[0] == a2[0] + 30)
    ck("no mod errors", "ERROR in mod" not in ta + tb)


CHECKS = {"sdk_demo": check_sdk_demo, "sdk_api": check_sdk_api, "sdk_scene_offline": check_sdk_scene_offline, "sdk_rooms": check_sdk_rooms, "sdk_late": check_sdk_late, "host_lost": check_host_lost, "story_disconnect": check_story_disconnect, "control_lancer_solo": lambda ck, A, B, C, ta, tb, tc: ck("scene reached its end", _w(A.get("C2"), "obj_lancerchaseevent") is not None),
          "story_susie": check_story_susie, "story_lancer": check_story_lancer, "story_lancer_lag": check_story_lancer,
          "legend": check_legend, "follow_marker": check_follow_marker, "presence": check_presence, "repeat_text": check_repeat_text}
