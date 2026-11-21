"""Scenarios for the playtest of 2026-11-21 and the 0.11 milestones (40-44): real game instances on one PC.
Nothing here is a two-PC test. Imported by coop_scenarios.py. A = host, B = first guest. One block per milestone.
"""
import re

from coop_scenarios09 import _A_K, _B_S, _A_S, _B_K, _f, _xy, _dist

SCENARIOS = {}
CHECKS = {}


# ---------------------------------------------------------------- milestone 44: battle popup X through the host

_BT_A = _A_K.replace("party:1:2:3;", "party:1:2:0;") + "arr:charauto:2:0;wait:30;battle:4;until:charturn:0;wait:40;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
_BT_B = _B_S + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
# a long popup in both games at the start of the enemy's turn (the encounter's own bubble is too short to show it)
_POP = "until:mnfight:1;wait:12;btpopup:* This is a long battle popup line that types itself out slowly, letter by letter.|* A second line that follows by itself.;"
_WATCH = _POP + "wait:3;dump:X3;wait:2;dump:X5;wait:2;dump:X7;wait:30;dump:X9;until:mnfight:2;wait:20;dump:XE;wait:900"
_PRESS = _POP + "wait:1;hold:x:6;wait:2;dump:X3;wait:3;dump:P5;wait:3;dump:P8;wait:900"
SCENARIOS.update({
    # The enemy's popup at the start of its turn types for ~10 frames. One player presses X right away; the
    # OTHER game must show the same page fully at once too (it would still be typing on its own).
    "bt_skip_host": dict(seconds=110, A=_BT_A + _PRESS, B=_BT_B + _WATCH),
    "bt_skip_guest": dict(seconds=110, A=_BT_A + _WATCH, B=_BT_B + _PRESS),
})
SCENARIOS["bt_skip_guest_lag"] = dict(SCENARIOS["bt_skip_guest"], lag="100,100", loss=20)


def _writers(d):
    """Every writer in a dump: {key: (page, fully shown 0/1)}."""
    m = re.search(r"bw=(\S*)", d or "")
    out = {}
    for k, p, t, h in re.findall(r"([0-9a-f?]{1,6}):(\d+):(\d):(\d+),", m.group(1) if m else ""):
        out[k] = (int(p), int(t))
    return out


def _check_bt_skip(ck, A, B, C, ta, tb, tc, presser="A", fast=True):
    P, O = (A, B) if presser == "A" else (B, A)
    # the test popup: the writer the presser shows that the other game shows too, typing page 0 at its first dump
    o0 = _writers(O.get("X3"))
    pop = next((k for k, v in o0.items() if v == (0, 0)), None)
    pdumps = [_writers(P.get(t)) for t in ("X3", "P5", "P8")]
    odumps = [_writers(O.get(t)) for t in ("X5", "X7", "X9")]
    # skipped: page 1+ shown, page 0 fully shown, or the popup already gone (on its own it types for ~2 s)
    skipped = lambda w: pop is not None and (pop not in w or w[pop][0] >= 1 or w[pop][1] == 1)
    print(f"  bt_skip: popup {pop}; presser +2/+5/+8 {pdumps}; other game +3 {o0}, +5/+7/+30 {odumps}")
    ck("both games show the same popup, typing", pop is not None)
    if fast:
        ck("the presser's popup is skipped within 8 frames of X (the host's grant)", any(skipped(w) for w in pdumps))
        ck("the other game skipped the SAME popup within 7 frames (on its own it types for ~2 s)", any(skipped(w) for w in odumps[:2]))
        ck("the host granted the skip", len(re.findall(r"battle text: skip of", ta)) >= 1)
    else:
        # under 100-200 ms lag the round trip is longer; the other game must still skip it, well before its own end
        ck("the other game skipped the same popup within 30 frames (under lag)", any(skipped(w) for w in odumps))
        ck("the host granted the skip", len(re.findall(r"battle text: skip of", ta)) >= 1)
    ck("both games reach the enemy's turn", "mnf=2" in (O.get("XE") or ""))


CHECKS.update({"bt_skip_host": _check_bt_skip, "bt_skip_guest": lambda *a: _check_bt_skip(*a, presser="B"),
               "bt_skip_guest_lag": lambda *a: _check_bt_skip(*a, presser="B", fast=False)})


# ---------------------------------------------------------------- milestone 43: other players' hearts (screenshots)

SCENARIOS["hearts_visual"] = dict(
    seconds=100,
    A=_BT_A + "until:mnfight:2;walk:l:12;wait:25;shot:hearts_host;dump:H1;wait:900",
    B=_BT_B + "until:mnfight:2;walk:r:12;wait:25;shot:hearts_guest;dump:H1;wait:900",
)
CHECKS["hearts_visual"] = lambda ck, A, B, C, ta, tb, tc: (ck("both games took the screenshot in the enemy's turn", "shot_hearts_host" in ta and "shot_hearts_guest" in tb))
