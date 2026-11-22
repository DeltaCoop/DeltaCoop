"""Scenarios for the 0.10 development (multiplayer improvements brief): real game instances on one PC.

Imported by coop_scenarios.py. A = host, B = first guest, C = second guest. Nothing here is a two-PC test.
"""
import hashlib
import os
import re

from coop_scenarios import P_A, P_B, P_C, Q_A, Q_B
from coop_scenarios09 import _A_K, _B_S, _f, _C2_A, _C2_B


def _rect(d):
    m = re.search(r"pic=(-?\d+),(-?\d+),(\d+)x(\d+)", d or "")
    return tuple(int(v) for v in m.groups()) if m else None


def _lbl(d, pid):
    m = re.search(r"lbl" + str(pid) + r"=(-?\d+),(-?\d+)", d or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


SCENARIOS = {
    # Task 1 (0.10): the fighters of a scripted battle are the players whose characters are in the party. Susie (B)
    # is not in the party. Until 0.11 a ready check asked only the fighters; 0.12 removed the ready check (playtest
    # 2026-11-22): the battle starts for Kris (A) and Ralsei (C) with nobody pressing anything, and the BEGIN waits
    # only for the fighters' games (B is not a fighter).
    "ready_fighters": dict(
        seconds=90, players=["A", "B", "C"],
        A=P_A + "party:1:3:0;wait:60;setopt:5;wait:60;battle:4;wait:20;dump:R0;until:battle;wait:30;dump:R3;wait:900",
        B=P_B + "wait:240;dump:R2;wait:900",
        C=P_C + "until:battle;wait:30;dump:R3;wait:900",
    ),
    # Task 2: chapter 1's store room (obj_shop1). The Kris player (A, host) buys; Susie's player (B) presses
    # keys in their own copy of the store - it stays frozen, nothing of A's is replayed into it, and the
    # purchase reaches B through the shared world (money).
    "shop": dict(
        seconds=75,
        A=_A_K + "set:gold:500;wait:60;warp:room_shop1;wait:180;dump:S0;press:z;wait:25;press:z;wait:25;press:z;wait:90;dump:S1;wait:900",
        B=_B_S + "wait:60;warp:room_shop1;wait:180;dump:S0;press:d;wait:10;press:z;wait:25;press:z;wait:25;dump:S1b;wait:90;dump:S1;wait:900",
    ),
    # Task 3: names inside the game's picture. The host's window gets another aspect ratio (black bars on
    # both sides); the guest's name must be inside the picture, and not drawn at all once the guest is
    # out of the host's view (before: drawn at GUI positions outside the picture, i.e. over the bars).
    # Needs normal (not minimized) windows: a minimized window has no size.
    "names_bars": dict(
        seconds=70,
        A=_A_K + "winsize:1280:600;wait:90;dump:W1;shot:names_wide;wait:260;dump:W2;shot:names_away;wait:900",
        B=_B_S + "walk:l:6;wait:150;pos:40:310;wait:150;dump:W2;wait:900",      # far left of the host's view, no exit there
    ),
    # Task 10: save selection. Full flow through the chapter select's lobby. The host has a file in slot 0
    # (plot 42, gold 321) but chooses NEW GAME in the lobby; the guest has its OWN file in slot 0 (plot 77,
    # gold 999). In the chapter both games come to the file menu: the host tries to continue its file
    # (refused - the lobby chose New Game); the guest's menu is frozen behind a panel, its keys and the
    # host's do nothing there, its file is never loaded. Then the host's game gets a player (stand-in for the
    # naming of a new file: a warp with the host's new values, plot 5 / gold 7) and the guest takes the
    # host's world and room.
    "lobby_newgame": dict(
        also_chapters=[2, 3, 4, 5], seconds=110, launcher=True, guest_save=(77, 999),
        LA="until:linked;wait:60;select;wait:30;open;create;until:phase:2;config:{CH}:-1;until:chapter:{CH};until:members:2;pick:1;until:allready;dump:LA;wait:30;start",
        LB="until:linked;wait:90;select;wait:30;open;join:127.0.0.1:27050;until:members:2;pick:1;wait:30;pick:2;wait:20;ready;wait:20;dump:LB",
        A="until:active;wait:150;skipintro;until:obj:DEVICE_MENU;wait:90;dump:C0;press:z;wait:20;press:z;wait:20;press:z;wait:90;dump:C1;"
          "set:plot:5;set:gold:7;warp:room_krisroom;wait:300;dump:C2;wait:900",
        B="gwatch:plot;gwatch:gold;until:obj:DEVICE_MENU;wait:60;dump:G0;press:z;wait:20;press:z;wait:20;press:z;wait:90;dump:G1;"
          "until:world;until:room:room_krisroom;wait:120;dump:G2;wait:900",
    ),
    # Task 8: duplicate projectiles. A shared battle (host Kris, guest Susie); in the enemy turn one bullet is
    # destroyed in the GUEST's game only (killbullet - what a hit on the guest's own SOUL does). Before
    # milestone 29 every later bullet on the guest was matched by its place in the list and pulled onto the
    # host's position of the bullet before it (two copies on top of each other).
    "bullets_dup": dict(
        seconds=110, enc={1: 4},
        A=Q_A + "arr:charauto:2:0;wait:30;battle:{ENC};until:charturn:0;wait:30;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
                "until:mnfight:2;wait:60;dump:K1;wait:20;dump:K2;wait:20;dump:K3;wait:20;dump:K4;wait:900",
        B=Q_B + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
                "until:mnfight:2;wait:40;dump:K0;killbullet;wait:20;dump:K1;killbullet;wait:20;dump:K2;wait:20;dump:K3;wait:20;dump:K4;wait:900",
    ),
    # Tasks 7 and 9: the guest (Susie) touches a chase enemy. Its game must not start the fight by itself:
    # it asks the host; the fight starts in both games from the host's GO, and both arenas open on the host's
    # BEGIN once both games have joined.
    "battle_guest_touch": dict(
        seconds=80,
        A=_A_K + "wait:60;until:battle;wait:60;dump:T1;wait:900",
        B=_B_S + "wait:30;dump:T0;spawnobj:obj_chaseenemy:520:330;wait:5;pos:520:330;until:battle;wait:60;dump:T1;wait:900",
    ),
    # Task 6: the watching player's camera. Susie is not in the party: her player watches, the camera follows
    # Kris. Kris walks right and back; the watching game logs where its camera anchor (its invisible player)
    # is every frame.
    "spec_camera": dict(
        seconds=70,
        A="until:linked;dark:1;set:plot:10;party:1:0:0;warp:room_field1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;"
          "wait:90;walk:r:45;wait:20;walk:l:45;wait:900",
        B=_B_S.replace("ready;until:world;", "ready;until:world;") + "until:spectating;wait:20;track:200;wait:900",
    ),
    # Task 4: F3. The guest (Susie) turns the overlay on (the helper's report must arrive: backend, RTT),
    # walks into a wall with and without noclip, warps to Kris (F3+P), wanders off and asks for an
    # Omega-Warp (F3+O): the host decides and brings it back. During a battle the Omega-Warp is refused.
    "f3_debug": dict(
        seconds=95,
        A=_A_K + "wait:780;battle:4;wait:60;dump:F9;wait:900",
        B=_B_S + "f3;wait:70;dump:F0;shot:f3_overlay;f3:B;f3:H;wait:5;shot:f3_hitboxes;f3:B;f3:H;"
                 "walk:u:40;wait:5;dump:F1;f3:N;walk:u:40;wait:5;dump:F2;f3:N;"
                 "pos:120:310;wait:20;dump:F3;f3:P;wait:20;dump:F4;"
                 "pos:120:310;wait:20;dump:F5;f3:O;wait:60;dump:F6;"
                 "until:battle;wait:30;f3:O;wait:60;dump:F10;wait:900",
    ),
    # Task 5: the team characters nobody plays follow the host's copy. Kris (host) walks a path with turns and
    # stops; Ralsei (nobody plays him) must stand at the same place, with the same sprite, in both games -
    # also with a delayed, irregular connection (team_follow_lag).
    "team_follow": dict(
        seconds=75,
        A=_A_K + "flag:620:0;flag:621:0;wait:30;walk:r:40;walk:d:25;walk:l:55;walk:u:20;wait:60;flag:620:1;wait:45;dump:T1;"
                 "walk:r:30;wait:60;flag:621:1;wait:45;dump:T3;wait:900",
        B=_B_S + "until:flag:620:1;wait:30;dump:T1;until:flag:621:1;wait:30;dump:T3;wait:900",
    ),
}
SCENARIOS["team_follow_lag"] = dict(SCENARIOS["team_follow"], lag="100,100", loss=20)
# the watching camera with an irregular connection (simulated: 100 ms latency, 100 ms jitter, 20% loss)
SCENARIOS["spec_camera_lag"] = dict(SCENARIOS["spec_camera"], lag="100,100", loss=20)
# the same in chapter 2's castle town with a chapter 2 encounter (denser bullet patterns)
_BD = SCENARIOS["bullets_dup"]
SCENARIOS["bullets_dup_ch2"] = dict(seconds=120, chapters=[2], enc={2: 67},
                                    A=_C2_A + _BD["A"][len(Q_A):], B=_C2_B + _BD["B"][len(Q_B):])


def _check_battle_guest_touch(ck, A, B, C, ta, tb, tc):
    ck("the guest asked the host instead of starting the fight", "battle: asking the host to start encounter 4" in tb)
    ck("the guest's game never started a fight by itself", "battle started here" not in tb)
    ck("the host defined the battle (started by P2)", re.search(r"host: battle \d+ \(encounter 4, started by P2[,)]", ta) is not None)
    ck("both games joined the host's battle", "joining the party's battle (encounter 4)" in tb and ("battle started here (encounter 4)" in ta or "joining the party's battle (encounter 4)" in ta))
    ck("the host opened the arena once both were in (BEGIN), the guest got it", "BEGIN (every fighter is in)" in ta and "the host opened the arena" in tb)
    ida = re.search(r"battle (\d+) seed (\d+)", ta); idb = re.search(r"battle (\d+) seed (\d+)", tb)
    ck("same battle id and seed in both games", ida is not None and idb is not None and ida.groups() == idb.groups())
    ck("both games are in the battle", all("myfight=" in (x.get("T1") or "") for x in (A, B)))


def _check_spec_camera(ck, A, B, C, ta, tb, tc):
    m = re.search(r"TRACK ([-\d.,]+)", tb)
    xs = [float(v) for v in m.group(1).strip(",").split(",")] if m else []
    mv = [abs(b - a) > 0.01 for a, b in zip(xs, xs[1:])]
    # stutter: a still frame between two moving frames (old behaviour: Kris's 20 Hz reports in a 30 fps game
    # left every third frame still); pauses of the walk itself are runs of still frames
    stutter = sum(1 for i in range(1, len(mv) - 1) if not mv[i] and mv[i - 1] and mv[i + 1])
    moving = sum(mv)
    big = max((abs(b - a) for a, b in zip(xs, xs[1:])), default=0)
    print(f"  spec_camera: {len(xs)} frames, {moving} moving, {stutter} single still frames between moving ones, biggest step {big:.1f}")
    ck("the watching player's camera followed Kris (it moved)", moving > 20)
    ck("smooth: at most 3 single still frames between moving ones (stutter)", stutter <= 3)
    ck("no jumps: no step larger than 12 px (Kris walks 4-6 px a frame here)", big <= 12)


def _xy10(d, name):
    m = re.search(r"(?:^| )" + re.escape(name) + r"=\((-?\d+),(-?\d+)\)", d or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


def _check_f3_debug(ck, A, B, C, ta, tb, tc):
    f0 = B.get("F0") or ""
    ck("F3: the overlay is on and the helper's report arrived (backend udp, a measured RTT)",
       (_f(f0, "f3") or "").startswith("1") and re.search(r"diag=udp/\d+ ms/1", f0) is not None)
    me0, me1, me2 = _xy10(B.get("F0"), "me"), _xy10(B.get("F1"), "me"), _xy10(B.get("F2"), "me")
    print(f"  f3_debug: walk up {me0} -> {me1}, with noclip -> {me2}; warp {_xy10(B.get('F3'), 'me')} -> {_xy10(B.get('F4'), 'me')} (Kris {_xy10(A.get('F9'), 'me')})")
    ck("noclip: walking up goes further with noclip than without (walls ignored)",
       me0 and me1 and me2 and (me1[1] - me2[1]) > (me0[1] - me1[1]) + 20)
    k = _xy10(B.get("F4"), "remote[P1]"); m4 = _xy10(B.get("F4"), "me")
    ck("F3+P: the guest stands at Kris after the warp", k is not None and m4 is not None and abs(k[0] - m4[0]) < 8 and abs(k[1] - m4[1]) < 8)
    ck("F3+O: the host sent an Omega-Warp and the guest is back at Kris",
       re.search(r"Omega-Warp #1 by P2: everybody to Kris", ta) is not None and "Omega-Warp #1 applied" in tb
       and _xy10(B.get("F6"), "me") is not None and _xy10(B.get("F6"), "remote[P1]") is not None
       and abs(_xy10(B.get("F6"), "me")[0] - _xy10(B.get("F6"), "remote[P1]")[0]) < 8)
    ck("F3+O during a battle: refused by the host", "Omega-Warp by P2 refused: a battle is on" in ta and _f(B.get("F10"), "omega") == "1")
    ck("hitboxes / labels / overlay screenshots taken", "shot saved: shot_f3_overlay" in tb.replace("TEST shot saved", "shot saved") or "shot_f3_overlay" in tb)


def _fol(d, ch):
    m = re.search(r"fol\[" + str(ch) + r"\]=\((-?\d+),(-?\d+)\)(v|h)", d or "")
    return (int(m.group(1)), int(m.group(2)), m.group(3)) if m else None


def _check_team_follow(ck, A, B, C, ta, tb, tc):
    ra, rb = _fol(A.get("T1"), 3), _fol(B.get("T1"), 3)
    ra3, rb3 = _fol(A.get("T3"), 3), _fol(B.get("T3"), 3)
    print(f"  team_follow: Ralsei after the walk host {ra} guest {rb}; after the second walk host {ra3} guest {rb3}; guest applied {_f(B.get('T3'), 'team')}")
    ck("Ralsei is shown in both games", ra and rb and ra[2] == "v" and rb[2] == "v")
    ck("the guest shows the host's followers (applied)", int(_f(B.get("T3"), "team") or 0) > 0)
    ck("after the walk Ralsei stands at the same place in both games (within 2 px)", ra and rb and abs(ra[0] - rb[0]) <= 2 and abs(ra[1] - rb[1]) <= 2)
    ck("...and again after a second walk", ra3 and rb3 and abs(ra3[0] - rb3[0]) <= 2 and abs(ra3[1] - rb3[1]) <= 2)


def _check_bullets_dup(ck, A, B, C, ta, tb, tc):
    ck("the enemy turn ran in both games with bullets on screen", all(int(_f(x.get("K1"), "bn") or 0) > 0 for x in (A, B)))
    ck("a bullet was destroyed in the guest's game only (twice)", tb.count("TEST killbullet obj_") == 2)
    host_stk = max(int(_f(A.get(k), "bstack") or 0) for k in ("K1", "K2", "K3", "K4"))
    guest_stk = [int(_f(B.get(k), "bstack") or 0) for k in ("K1", "K2", "K3", "K4")]
    print(f"  bullets_dup: host stacks {host_stk}, guest stacks {guest_stk}, guest bfix {_f(B.get('K4'), 'bfix')}, bn A/B {[_f(A.get(k), 'bn') for k in ('K1','K4')]}/{[_f(B.get(k), 'bn') for k in ('K1','K4')]}")
    ck("no bullet doubled on the guest's screen (no more same-kind pairs on top of each other than the host has)", max(guest_stk) <= host_stk)
    far = [int(_f(B.get(k), "bfar") or 0) for k in ("K0", "K1", "K2", "K3", "K4")]
    print(f"  bullets_dup: guest corrections of 20-160 px (K0..K4): {far}")
    # Diagnostics only (not a check): a wrong match pulls a bullet by the spacing of the pattern, but aimed
    # bullets also differ legitimately (each game aims at the SOULs it sees), so the count overlaps between the
    # old and the new matching in the real game (docs/DEV_PROGRESS.md, milestone 29). The exact behaviour is
    # in the GML unit test mp_ut10_bullets.
    ck("the guest's bullets were still corrected towards the host's (matching works)", int(_f(B.get("K4"), "bfix") or 0) > 0)


def _check_lobby_newgame(ck, A, B, C, ta, tb, tc):
    la = os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_coopA", "deltacoop_lobby_27160.log")
    lt = open(la, encoding="utf-8", errors="ignore").read() if os.path.exists(la) else ""
    ck("lobby: the host chose New Game (slot -1)", re.search(r"DUMP LA .*slot=-1 ", lt) is not None)
    ck("both games reached the chapter's file menu (the host has files, the guest has its own)", A.get("C0") is not None and B.get("G0") is not None)
    ck("the host's attempt to continue its existing file was refused (lobby: New Game)",
       "save selection: loading file 0 refused" in ta and _f(A.get("C1"), "plot") != "42")
    ck("the guest's own file was NEVER loaded (its plot 77 / gold 999 never appeared, watched every frame)",
       "GWATCH" in tb and re.search(r"GWATCH (plot \S+ -> 77|gold \S+ -> 999) ", tb) is None)
    ck("...and the guest did not leave the menu by itself (still no player before the host had one)", _f(B.get("G1"), "room") == _f(B.get("G0"), "room"))
    ck("the guest took the host's world: plot 5, gold 7 (not its own 77 / 999, not the host's file 42 / 321)",
       _f(B.get("G2"), "plot") == "5" and _f(B.get("G2"), "gold") == "7")
    ck("host and guest agree (plot, gold, room)", all(_f(A.get("C2"), k) == _f(B.get("G2"), k) for k in ("plot", "gold", "room")))
    gf = os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_coopB", "filech" + os.environ.get("DELTACOOP_TEST_CHAPTER", "1") + "_0")
    before = os.environ.get("DELTACOOP_GUEST_SAVE", "")
    ck("the guest's own save file is untouched (same bytes)", before != "" and os.path.exists(gf) and hashlib.sha256(open(gf, "rb").read()).hexdigest() == before)


def _check_ready_fighters(ck, A, B, C, ta, tb, tc):
    # 0.12: no ready check; the fighters (Kris A, Ralsei C) are in the battle without pressing anything
    ck("no ready check is opened (0.12)", "ready check opened" not in ta and all((_f(x.get(k), "rd") or "0").startswith("0") for x, k in ((A, "R0"), (B, "R2"))))
    ck("Kris's and Ralsei's games are in the battle, nobody pressed anything", all("myfight=" in (x.get("R3") or "") for x in (A, C)))
    ck("the host's BEGIN waited only for the fighters (Susie's player is not one)", "BEGIN (every fighter is in)" in ta)
    ck("Susie's player's game is still running and was never asked", B.get("R2") is not None and "ready check" not in tb)


def _check_shop(ck, A, B, C, ta, tb, tc):
    ck("both games show the store room (store open)", _f(A.get("S0"), "shop") == "1" and _f(B.get("S0"), "shop") == "1")
    ck("both name the Kris player (P1) as the shopper", _f(A.get("S0"), "shopper") == "1" and _f(B.get("S0"), "shopper") == "1")
    # (since milestone 40 the store shows the host's replayed steps, so the menu number moves; the guest's own
    # "down" would have put the main cursor on Sell - it stays on Buy: menuc[0] = 0)
    ck("Susie's player's keys do nothing in their store (her 'down' did not move the cursor)", ((_f(B.get("S1b"), "smenu") or "x:x").split(":") + ["x"])[1] == "0")
    # milestone 40 (playtest 2026-11-21) changed this on purpose: the host's (shopper's) presses ARE replayed into the
    # other store now - every game shows the same store (its purchases undone: sandbox). Until 0.10 the check was
    # "the host's keys were not replayed (menu still 0:0)", which was the frozen store the playtest reported.
    ck("...and it shows the shopper's store (the same menu: mirrored, milestone 40)", _f(B.get("S1"), "smenu") is not None and _f(B.get("S1"), "smenu") == _f(A.get("S1"), "smenu"))
    ga, gb = _f(A.get("S1"), "gold"), _f(B.get("S1"), "gold")
    ck("the Kris player bought something (money < 500)", ga is not None and ga.lstrip("-").isdigit() and int(ga) < 500)
    ck("the purchase reached the other game through the shared world (same money)", ga == gb)
    ck("guest log: the store is frozen there", "ours is frozen" in tb)


def _check_names_bars(ck, A, B, C, ta, tb, tc):
    w1 = A.get("W1")
    r = _rect(w1)
    ck("host dump has the picture rectangle", r is not None)
    gui, win = _f(w1, "gui"), _f(w1, "win")
    print(f"  names_bars: gui={gui} win={win} pic={r} lbl2={_lbl(w1, 2)} away={_lbl(A.get('W2'), 2)}")
    if r is not None:
        x, y, w, h = r
        l = _lbl(w1, 2)
        ck("the guest's name is drawn inside the picture", l is not None and x <= l[0] <= x + w and y <= l[1] <= y + h)
        if gui == win:
            ck("a wide window: the picture is narrower than the window (bars at the sides)", w < int(win.split("x")[0]))
    ck("the guest is really out of the host's view (more than 330 px away, same room)",
       _f(A.get("W2"), "room") == _f(B.get("W2"), "room") and abs(int((_f(A.get("W2"), "me") or "(0,").strip("(").split(",")[0]) - 40) > 330)
    ck("the guest out of the host's view: its name is not drawn (not over the bars)", _lbl(A.get("W2"), 2) is None)


CHECKS = {"team_follow": _check_team_follow, "team_follow_lag": _check_team_follow, "f3_debug": _check_f3_debug, "spec_camera": _check_spec_camera, "spec_camera_lag": _check_spec_camera, "battle_guest_touch": _check_battle_guest_touch, "bullets_dup": _check_bullets_dup, "bullets_dup_ch2": _check_bullets_dup, "lobby_newgame": _check_lobby_newgame, "ready_fighters": _check_ready_fighters, "shop": _check_shop, "names_bars": _check_names_bars}
