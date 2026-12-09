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
# The skip scenarios DEFEND (0.12): with FIGHT both players mashed Z for their bars, and the mashing went on into the
# enemies' talk - since 0.12 a Z there is a skip request to the host and ends the talk (and with it every bubble
# writer, the test's popup too) in both games, as Z ends the talk in the game. Left from FIGHT is DEFEND.
_BTD_A = _A_K.replace("party:1:2:3;", "party:1:2:0;") + "arr:charauto:2:0;wait:30;battle:4;until:charturn:0;wait:40;press:l;wait:8;press:z;"
_BTD_B = _B_S + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;press:l;wait:8;press:z;"
# a long popup in both games at the start of the enemy's turn (the encounter's own bubble is too short to show it)
_POP = "until:mnfight:1;wait:12;btpopup:* This is a long battle popup line that types itself out slowly, letter by letter.|* A second line that follows by itself.;"
_WATCH = _POP + "wait:3;dump:X3;wait:2;dump:X5;wait:2;dump:X7;wait:30;dump:X9;until:mnfight:2;wait:20;dump:XE;wait:900"
_PRESS = _POP + "wait:1;hold:x:6;wait:2;dump:X3;wait:3;dump:P5;wait:3;dump:P8;wait:900"
SCENARIOS.update({
    # The enemy's popup at the start of its turn types for ~10 frames. One player presses X right away; the
    # OTHER game must show the same page fully at once too (it would still be typing on its own).
    "bt_skip_host": dict(seconds=110, A=_BTD_A + _PRESS, B=_BTD_B + _WATCH),
    "bt_skip_guest": dict(seconds=110, A=_BTD_A + _WATCH, B=_BTD_B + _PRESS),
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


# ---------------------------------------------------------------- milestone 40: stores mirrored

def _shop(kris_host):
    """The Kris player shops in chapter 1's store (room_shop1): Buy, the first item, buys it, back, Exit (the
    goodbye). The other game's store must show the same menus at every step, buy nothing itself, and leave by
    its own goodbye. Flags 640-646 pace the two games (shared world)."""
    K = (_A_K if kris_host else _B_K) + "set:gold:500;"
    O = (_B_S if kris_host else _A_S)
    # each step: the Kris player presses, waits, dumps, raises a flag; the other game dumps and answers with a
    # flag of its own; only then the next press (so both dumps show the same step)
    k = ("wait:60;warp:room_shop1;wait:180;dump:S0;until:flag:641:1;wait:20;dump:S0b;"
         "press:z;wait:40;dump:S1;flag:642:1;until:flag:652:1;press:z;wait:40;dump:S2;flag:643:1;until:flag:653:1;"
         "press:z;wait:90;dump:S3;flag:644:1;until:flag:654:1;press:x;wait:40;dump:S4;flag:645:1;until:flag:655:1;"
         "press:d;wait:8;press:d;wait:8;press:d;wait:8;press:z;wait:40;dump:S5;flag:646:1;until:flag:656:1;"
         "wait:60;press:z;wait:40;press:z;wait:40;press:z;until:notroom:room_shop1;wait:60;dump:S6;wait:900")
    o = ("wait:60;warp:room_shop1;wait:180;dump:S0;press:d;wait:10;press:z;wait:30;dump:S0b;flag:641:1;"
         "until:flag:642:1;wait:30;dump:S1;flag:652:1;until:flag:643:1;wait:30;dump:S2;flag:653:1;until:flag:644:1;wait:30;dump:S3;flag:654:1;"
         "until:flag:645:1;wait:30;dump:S4;flag:655:1;until:flag:646:1;wait:30;dump:S5;flag:656:1;until:notroom:room_shop1;wait:60;dump:S6;wait:900")
    return dict(seconds=150, A=(K + k) if kris_host else (O + o), B=(O + o) if kris_host else (K + k))


SCENARIOS.update({"shop_mirror": _shop(True), "shop_mirror_guest": _shop(False)})
SCENARIOS["shop_mirror_lag"] = dict(SCENARIOS["shop_mirror"], lag="100,100", loss=20, seconds=140)


def _check_shop_mirror(ck, A, B, C, ta, tb, tc, kris="A"):
    K, O = (A, B) if kris == "A" else (B, A)
    to = tb if kris == "A" else ta
    menus = [(_f(K.get(t), "smenu"), _f(O.get(t), "smenu")) for t in ("S1", "S2", "S3", "S4", "S5")]
    print(f"  shop_mirror: menus Kris/other {menus}; money S3 {_f(K.get('S3'), 'gold')}/{_f(O.get('S3'), 'gold')} "
          f"S6 {_f(K.get('S6'), 'gold')}/{_f(O.get('S6'), 'gold')}; rooms S6 {_f(K.get('S6'), 'room')}/{_f(O.get('S6'), 'room')}")
    ck("both games are in the store", _f(K.get("S0"), "shop") == "1" and _f(O.get("S0"), "shop") == "1")
    ck("the other player's own keys do nothing in its store (menu 0:0)", (_f(O.get("S0b"), "smenu") or "").startswith("0:0"))
    ck("every step shows the same store menu and cursor in both games (Buy, item, purchase, back, goodbye)",
       all(a is not None and a == b for a, b in menus))
    ck("the Kris player went through the store (Buy menu was open)", menus[0][0] is not None and not menus[0][0].startswith("0:"))
    g0, gk, go = _f(K.get("S0"), "gold"), _f(K.get("S6"), "gold"), _f(O.get("S6"), "gold")
    # the first item of chapter 1's store costs 40: one purchase = 460 (a mirror that also bought: 420, measured
    # with the sandbox removed, 2026-11-21)
    ck("ONE purchase: 500 -> 460 in both games (not bought again by the mirrored store)", g0 == "500" and gk == "460" and go == "460")
    ck("the mirrored store bought nothing itself (sandbox)", "mirroring P" in to)
    ck("both left the store (the other game by the store's own goodbye)", _f(K.get("S6"), "room") not in (None, "room_shop1") and _f(O.get("S6"), "room") == _f(K.get("S6"), "room"))


CHECKS.update({"shop_mirror": _check_shop_mirror, "shop_mirror_lag": _check_shop_mirror,
               "shop_mirror_guest": lambda *a: _check_shop_mirror(*a, kris="B")})


# ---------------------------------------------------------------- milestone 42: music and loops when DeltaCoop moves a game

SCENARIOS.update({
    # The guest plays another song and a looping sound (as the Lancer slide left it); the host leaves; the
    # guest is moved by the room follow (the room's own exit does not run): the loop stops, the guest ends with
    # the host's song (playtest 06:48: the guest still heard the previous room's music and the slide).
    "audio_follow": dict(
        seconds=80, music=["lancer.ogg", "field_of_hopes.ogg"],
        A=_A_K + "until:flag:660:1;wait:10;dump:M0;warp:room_field2;wait:150;dump:M1;wait:200;dump:M2;wait:900",
        B=_B_S + "music:lancer.ogg;sndloop:snd_select;wait:30;dump:M0;flag:660:1;until:room:room_field2;wait:120;dump:M1;wait:200;dump:M2;wait:900",
    ),
    # Both play the host's song; the host moves to another room with the same music: the guest's song keeps
    # playing - the same sound instance (no restart).
    "audio_keep": dict(
        seconds=80, music=["field_of_hopes.ogg"],
        A=_A_K + "wait:60;dump:M0;flag:661:1;warp:room_field2;wait:150;dump:M1;wait:900",
        B=_B_S + "until:flag:661:1;dump:M0;until:room:room_field2;wait:120;dump:M1;wait:900",
    ),
})
SCENARIOS["audio_follow_lag"] = dict(SCENARIOS["audio_follow"], lag="100,100", loss=20)


def _check_audio_follow(ck, A, B, C, ta, tb, tc):
    print(f"  audio_follow: guest M0 mus={_f(B.get('M0'), 'mus')} loop={_f(B.get('M0'), 'loop')}; after the follow "
          f"M1 mus={_f(B.get('M1'), 'mus')} loop={_f(B.get('M1'), 'loop')}, M2 {_f(B.get('M2'), 'mus')}; host {_f(A.get('M1'), 'mus')}/{_f(A.get('M2'), 'mus')}")
    ck("before: the guest plays another song than the host, and a loop", _f(B.get("M0"), "mus") == "lancer.ogg" and _f(B.get("M0"), "loop") == "1")
    ck("the guest was moved by the room follow", "following P1 to room room_field2" in tb)
    ck("the left room's looping sound stopped", _f(B.get("M1"), "loop") == "0" and "audio: stopped 1 looping sound" in tb)
    ck("the guest plays the host's song (not the old one)", _f(B.get("M2"), "mus") == _f(A.get("M2"), "mus") and _f(B.get("M2"), "mus") != "lancer.ogg")


def _check_audio_keep(ck, A, B, C, ta, tb, tc):
    print(f"  audio_keep: guest song {_f(B.get('M0'), 'mus')}#{_f(B.get('M0'), 'musi')} -> {_f(B.get('M1'), 'mus')}#{_f(B.get('M1'), 'musi')}; host {_f(A.get('M1'), 'mus')}")
    ck("the guest plays the host's song before and after", _f(B.get("M0"), "mus") not in (None, "", "?") and _f(B.get("M0"), "mus") == _f(A.get("M0"), "mus") and _f(B.get("M1"), "mus") == _f(A.get("M1"), "mus"))
    ck("the same sound instance: not restarted across rooms", _f(B.get("M0"), "musi") == _f(B.get("M1"), "musi"))
    ck("the guest's song was not stopped", "audio: stopped our song" not in tb)


CHECKS.update({"audio_follow": _check_audio_follow, "audio_follow_lag": _check_audio_follow, "audio_keep": _check_audio_keep})
