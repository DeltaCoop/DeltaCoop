"""Scenarios for the playtest of 2026-11-20 evening (screenshots + the guest's log), 0.10 development:
real game instances on one PC. Nothing here is a two-PC test.

Imported by coop_scenarios.py. A = host, B = first guest. One block per milestone (34-39).
"""
import re

from coop_scenarios09 import _A_K, _B_S, _A_S, _B_K, _f, _xy, _dist

SCENARIOS = {}
CHECKS = {}


# ---------------------------------------------------------------- milestone 34: the followers' trail

SCENARIOS.update({
    # The host plays Susie, the GUEST plays Kris. Kris walks and stops; in the host's game Ralsei (nobody plays
    # him) must stay a follower's distance behind Kris's puppet, as far as in Kris's own game.
    "follow_gap": dict(
        seconds=75,
        A=_A_S + "until:flag:630:1;wait:15;dump:G1;flag:636:1;until:flag:631:1;wait:15;dump:G2;wait:900",
        B=_B_K + "wait:30;walk:r:40;wait:90;flag:630:1;dump:G1;until:flag:636:1;walk:d:25;walk:l:30;wait:90;flag:631:1;dump:G2;wait:900",
    ),
    # ...exactly the playtest's roles at 19:18 (the screenshots: Ralsei inside Kris on the host's screen): Susie
    # is NOT in the party (she left after the first Lancer fight), so the host's Susie player WATCHES; the party
    # is Kris (guest) and Ralsei - Ralsei is the first follower (12 trail points behind).
    "follow_gap_spec": dict(
        seconds=75,
        A=_A_S.replace("party:1:2:3;", "party:1:3:0;") + "until:flag:630:1;wait:15;dump:G1;flag:636:1;until:flag:631:1;wait:15;dump:G2;wait:900",
        B=_B_K + "wait:30;walk:r:40;wait:90;flag:630:1;dump:G1;until:flag:636:1;walk:d:25;walk:l:30;wait:90;flag:631:1;dump:G2;wait:900",
    ),
})
SCENARIOS["follow_gap_lag"] = dict(SCENARIOS["follow_gap"], lag="100,100", loss=20)


def _gap(d, kris):
    return _dist(_xy(d, "fol[3]"), _xy(d, kris))


def _check_follow_gap(ck, A, B, C, ta, tb, tc, same=12):
    # same: how far apart Ralsei may stand in the two games. Each game lays its own trail - Kris's game from
    # Kris, the host's from Kris's network positions sampled at its own frame times. Measured 2026-11-21 on one
    # PC: 0-8 px in 8 runs and once more than 8 (not recorded); with 100 ms + 20% loss 13 px after a corner -
    # hence 12 px, and 16 px for the lag variant. The collapse this milestone fixes put Ralsei 4 px from Kris.
    for tag in ("G1", "G2"):
        host_gap, kris_gap = _gap(A.get(tag), "remote[P2]"), _gap(B.get(tag), "me")
        print(f"  follow_gap {tag}: Ralsei-Kris in the host's game {host_gap:.0f} px, in Kris's game {kris_gap:.0f} px")
        ck(f"{tag}: in the host's game Ralsei stands a follower's distance behind Kris (not inside him)", 24 <= host_gap < 120)
        ck(f"{tag}: ...about as far as in Kris's own game (within 16 px)", abs(host_gap - kris_gap) <= 16)
        ck(f"{tag}: Ralsei stands at the same place in both games (within {same} px)", _dist(_xy(A.get(tag), "fol[3]"), _xy(B.get(tag), "fol[3]")) <= same)
    ck("Kris's own game kept its own followers (the host's copy is not applied there)", _f(B.get("G2"), "team") in ("0", None))


CHECKS.update({"follow_gap": _check_follow_gap, "follow_gap_spec": _check_follow_gap,
               "follow_gap_lag": lambda *a: _check_follow_gap(*a, same=16)})


# ---------------------------------------------------------------- milestone 35: ready while watching a scene

SCENARIOS.update({
    # The playtest's softlock. Kris's player (guest) opens a party scene; the host's game cannot run it and
    # watches. The scene's battle (no enemy touched) opens the ready check; the host's Susie is a fighter and
    # must be able to press Z while its game watches the scene.
    "ready_watching": dict(
        seconds=90,
        A=_A_S + "setopt:5;until:rdactive;wait:40;dump:W0;press:z;wait:20;dump:W1;until:battle;wait:30;dump:W2;wait:900",
        B=_B_K + "wait:60;talk:* A scene starts./;until:dlg;wait:150;press:z;wait:3;battle:4;until:rdactive;wait:30;press:z;"
                 "until:battle;wait:30;dump:W2;wait:900",
    ),
})


def _check_ready_watching(ck, A, B, C, ta, tb, tc):
    w0 = A.get("W0") or ""
    ck("the host's game watches the guest's scene when the ready check opens", (_f(w0, "ev") or "").startswith("1") and (_f(w0, "ev") or "").endswith("1"))
    # W0: the check is open and the host has not confirmed (rd=10); the host presses Z; the check passes only
    # once every fighter confirmed, so "passed" after W0 is the host's own Z getting through
    i0, ip = ta.find("DUMP W0"), ta.find("ready check passed")
    ck("the check was open and waiting for the host at W0", (_f(w0, "rd") or "") == "10")
    ck("the host (Susie, a fighter) confirmed with Z while watching: the check passed after W0", i0 >= 0 and ip > i0)
    ck("the battle started in both games", "battle started" in ta + tb or ("W2" in A and "W2" in B))
    ck("both games reached the battle", A.get("W2") is not None and B.get("W2") is not None)


CHECKS.update({"ready_watching": _check_ready_watching})


# ---------------------------------------------------------------- milestone 36: the touched enemy, the backdrop

SCENARIOS.update({
    # The host touches the room's own chase enemy (room_field2, encounter 5; the guest follows the host into the
    # room and joins the fight there). Every game must run that enemy's own event: the backdrop is up everywhere
    # and the guest's copy of the enemy is gone (playtest 20:05-20:08: no backdrop on the guest, and the guest's
    # copy of the enemy started the same fight a second time).
    "battle_touch_host": dict(
        seconds=90,
        A=_A_S + "warp:room_field2;wait:5;dump:T0;standon:obj_chaseenemy;until:battle;wait:60;dump:T1;wait:900",
        B=_B_K + "until:room:room_field2;dump:T0;until:battle;wait:60;dump:T1;wait:900",
    ),
})


def _check_battle_touch_host(ck, A, B, C, ta, tb, tc):
    a0, a1 = A.get("T0") or "", A.get("T1") or ""
    b0, b1 = B.get("T0") or "", B.get("T1") or ""
    print(f"  battle_touch_host: chase enemies host {_f(a0, 'chase')} -> {_f(a1, 'chase')}, guest {_f(b0, 'chase')} -> {_f(b1, 'chase')}; backdrop host {_f(a1, 'bb')} guest {_f(b1, 'bb')}")
    ck("the host touched the room's enemy and its battle began", "battle started here" in ta and a1 != "")
    ck("the host's battle names the touched enemy's object (was: none)", re.search(r"host: battle \d+ \(encounter 5, started by P1, enemy obj_chaseenemy\)", ta) is not None)
    ck("the guest did not join without the enemy", "without its enemy" not in tb)
    ck("the guest joined through the same enemy's own event (its copy of the enemy is gone)",
       _f(b0, "chase") is not None and _f(b1, "chase") is not None and int(_f(b1, "chase")) == int(_f(b0, "chase")) - 1)
    ck("the backdrop is up in both games", _f(a1, "bb") == "1" and _f(b1, "bb") == "1")


CHECKS.update({"battle_touch_host": _check_battle_touch_host})


# ---------------------------------------------------------------- milestone 37: a character joins once

SCENARIOS.update({
    # The shared world already has Susie when the guest's copy of a scene adds her (the Lancer fight: party
    # Kris, Susie, Susie in both games).
    "getchar_twice": dict(
        seconds=70,
        A=_A_K + "party:1:0:0;wait:90;getchar:2;wait:10;flag:632:1;until:flag:633:1;wait:60;dump:P1;wait:900",
        B=_B_S + "until:flag:632:1;wait:45;dump:P0;getchar:2;wait:10;flag:633:1;wait:60;dump:P1;wait:900",
    ),
})


def _check_getchar_twice(ck, A, B, C, ta, tb, tc):
    print(f"  getchar_twice: guest before {_f(B.get('P0'), 'party')}, after: host {_f(A.get('P1'), 'party')} guest {_f(B.get('P1'), 'party')}")
    ck("the guest had Susie from the shared world before its own scr_getchar(2)", _f(B.get("P0"), "party") == "1,2,0")
    ck("the guest's party stays Kris, Susie (no second Susie)", _f(B.get("P1"), "party") == "1,2,0")
    ck("the host's party stays Kris, Susie", _f(A.get("P1"), "party") == "1,2,0")


CHECKS.update({"getchar_twice": _check_getchar_twice})


# ---------------------------------------------------------------- milestone 39: real rooms (roadmap 2 and 4)

SCENARIOS.update({
    # Roadmap 2 (puzzles in their real rooms): chapter 1's eye-lever puzzle in its own room (the screenshot at
    # 19:11 showed the levers). Kris (host) pulls the middle lever, Susie's player (guest) the right one; the
    # three eyes must read the same in both games after each pull, and the solved puzzle (glass block gone)
    # must be the same in both.
    "eyepuzzle_real": dict(
        seconds=95,
        A=_A_K + "warp:room_dark_eyepuzzle;wait:120;dump:E0;logvar:obj_darkeyepuzzle_switch:x;until:flag:638:1;faceobjn:obj_darkeyepuzzle_switch:700:u;wait:5;press:z;wait:45;dump:E1;flag:634:1;"
                 "until:flag:635:1;wait:60;dump:E2;wait:150;dump:E3;wait:900",
        B=_B_S + "warp:room_dark_eyepuzzle;wait:120;dump:E0;flag:638:1;until:flag:634:1;wait:30;dump:E1;faceobjn:obj_darkeyepuzzle_switch:810:u;wait:5;press:z;"
                 "wait:10;flag:635:1;wait:60;dump:E2;wait:150;dump:E3;wait:900",
    ),
    # Milestones 39 + 37, the playtest's own scene: chapter 1's castle front. Kris (host) and the watching Susie
    # player (guest; Susie joins the party in this scene) come through the door; the scene takes control in its
    # Create, adds Susie (scr_getchar(2)) and starts the Lancer fight. Both games must share the scene and fight
    # with Kris and ONE Susie (playtest 19:15: Kris, Susie, Susie in both games).
    "lancer_scene_real": dict(
        seconds=260,
        A=_A_K.replace("party:1:2:3;", "party:1:0:0;") + "doorwarp:room_castle_front:1;wait:30;dump:L0;autoz:5000;"
                 "until:choice;wait:40;press:r;wait:5;press:z;until:nochoice;wait:30;until:choice;wait:40;press:r;wait:5;press:z;until:battle;wait:90;dump:L1;wait:600",
        B=_B_S + "doorwarp:room_castle_front:1;wait:30;dump:L0;autoz:5000;"
                 "until:choice;wait:40;press:r;wait:5;press:z;until:nochoice;wait:30;until:choice;wait:40;press:r;wait:5;press:z;until:battle;wait:90;dump:L1;wait:600",
    ),
})
SCENARIOS["eyepuzzle_real_lag"] = dict(SCENARIOS["eyepuzzle_real"], lag="100,100", loss=20)
SCENARIOS["lancer_scene_real_lag"] = dict(SCENARIOS["lancer_scene_real"], lag="150,100", loss=10, seconds=300)


def _check_eyepuzzle(ck, A, B, C, ta, tb, tc):
    e = {k: (_f(A.get(k), "eyes"), _f(B.get(k), "eyes")) for k in ("E0", "E1", "E2", "E3")}
    print(f"  eyepuzzle_real: eyes host/guest {e}; block host {_f(A.get('E3'), 'eblock')} guest {_f(B.get('E3'), 'eblock')}")
    ck("both games are in the puzzle's room with the eyes closed", e["E0"] == ("000", "000"))
    ck("Kris's pull (middle lever) shows the same in both games", e["E1"][0] == e["E1"][1] and e["E1"][0] != "000")
    ck("the guest's pull (right lever) shows the same in both games", e["E2"][0] == e["E2"][1] and e["E2"] != e["E1"])
    ck("the puzzle is solved in both games (all eyes open, the glass block gone)",
       e["E3"] == ("111", "111") and _f(A.get("E3"), "eblock") == "0" and _f(B.get("E3"), "eblock") == "0")


def _check_lancer_scene(ck, A, B, C, ta, tb, tc):
    print(f"  lancer_scene_real: party host {_f(A.get('L1'), 'party')} guest {_f(B.get('L1'), 'party')}; heroes host {_f(A.get('L1'), 'heroes')} guest {_f(B.get('L1'), 'heroes')}")
    ck("the castle-front scene is shared (a party story event in room_castle_front)",
       re.search(r"story event (starts here in room_castle_front|\d+ by P\d)", ta + tb) is not None and "host: story event" in ta)
    ck("the Lancer fight began in both games", A.get("L1") is not None and B.get("L1") is not None)
    ck("party Kris, Susie in both games (no second Susie)", _f(A.get("L1"), "party") == "1,2,0" and _f(B.get("L1"), "party") == "1,2,0")
    ck("two heroes in the battle in both games", _f(A.get("L1"), "heroes") == "2" and _f(B.get("L1"), "heroes") == "2")


CHECKS.update({"eyepuzzle_real": _check_eyepuzzle, "eyepuzzle_real_lag": _check_eyepuzzle,
               "lancer_scene_real": _check_lancer_scene, "lancer_scene_real_lag": _check_lancer_scene})
