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
}


def _check_ready_fighters(ck, A, B, C, ta, tb, tc):
    ck("the check lists only the fighters (Kris, Ralsei) in every game",
       all(_f(x.get(k), "rdm") == "1,3" for x, k in ((A, "R0"), (B, "R0"), (C, "R2"))))
    ck("Susie's player (not in the fight) pressing Z is not a confirmation", _f(B.get("R2"), "rdme") == "0")
    ck("with Ralsei's player not ready the battle has not started", "myfight=" not in (A.get("R1") or "myfight=") and "myfight=" not in (C.get("R2") or "myfight="))
    ck("Susie's player never confirmed, yet the battle started in all three games", all("myfight=" in (x.get("R3") or "") for x in (A, B, C)))
    ck("host log: ready check passed", "ready check passed" in ta)


CHECKS = {"ready_fighters": _check_ready_fighters, }
