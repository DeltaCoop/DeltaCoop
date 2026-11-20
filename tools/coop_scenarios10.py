"""Scenarios for the 0.10 development (multiplayer improvements brief): real game instances on one PC.

Imported by coop_scenarios.py. A = host, B = first guest, C = second guest. Nothing here is a two-PC test.
"""
import re

from coop_scenarios import P_A, P_B, P_C
from coop_scenarios09 import _A_K, _B_S, _f


def _rect(d):
    m = re.search(r"pic=(-?\d+),(-?\d+),(\d+)x(\d+)", d or "")
    return tuple(int(v) for v in m.groups()) if m else None


def _lbl(d, pid):
    m = re.search(r"lbl" + str(pid) + r"=(-?\d+),(-?\d+)", d or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


SCENARIOS = {
    # Task 1: a scripted battle's ready check waits only for the fighters. Susie (B) is not in the party:
    # B is online and never confirms; the battle starts once Kris (A) and Ralsei (C) are ready.
    "ready_fighters": dict(
        seconds=90, players=["A", "B", "C"],
        A=P_A + "party:1:3:0;wait:60;setopt:5;wait:60;battle:4;until:rdactive;wait:30;dump:R0;press:z;wait:20;dump:R1;"
                "until:battle;wait:30;dump:R3;wait:900",
        B=P_B + "until:rdactive;wait:30;dump:R0;press:z;wait:20;dump:R2;until:battle;wait:30;dump:R3;wait:900",
        C=P_C + "until:rdactive;wait:120;dump:R2;press:z;until:battle;wait:30;dump:R3;wait:900",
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
}


def _check_ready_fighters(ck, A, B, C, ta, tb, tc):
    ck("the check lists only the fighters (Kris, Ralsei) in every game",
       all(_f(x.get(k), "rdm") == "1,3" for x, k in ((A, "R0"), (B, "R0"), (C, "R2"))))
    ck("Susie's player (not in the fight) pressing Z is not a confirmation", _f(B.get("R2"), "rdme") == "0")
    ck("with Ralsei's player not ready the battle has not started", "myfight=" not in (A.get("R1") or "myfight=") and "myfight=" not in (C.get("R2") or "myfight="))
    ck("Susie's player never confirmed, yet the battle started in all three games", all("myfight=" in (x.get("R3") or "") for x in (A, B, C)))
    ck("host log: ready check passed", "ready check passed" in ta)


def _check_shop(ck, A, B, C, ta, tb, tc):
    ck("both games show the store room (store open)", _f(A.get("S0"), "shop") == "1" and _f(B.get("S0"), "shop") == "1")
    ck("both name the Kris player (P1) as the shopper", _f(A.get("S0"), "shopper") == "1" and _f(B.get("S0"), "shopper") == "1")
    ck("Susie's player's keys do nothing in their store (menu still 0:0)", (_f(B.get("S1b"), "smenu") or "").startswith("0:0"))
    ck("...and the host's keys were not replayed into it either", (_f(B.get("S1"), "smenu") or "").startswith("0:0"))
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


CHECKS = {"ready_fighters": _check_ready_fighters, "shop": _check_shop, "names_bars": _check_names_bars}
