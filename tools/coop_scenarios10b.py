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


def _check_follow_gap(ck, A, B, C, ta, tb, tc, same=8):
    # same: how far apart Ralsei may stand in the two games. Each game lays its own trail - Kris's game from
    # Kris, the host's from Kris's network positions; under 20% loss the host's trail misses points (measured
    # 2026-11-21: 13 px after a corner), hence 16 px for the lag variant.
    for tag in ("G1", "G2"):
        host_gap, kris_gap = _gap(A.get(tag), "remote[P2]"), _gap(B.get(tag), "me")
        print(f"  follow_gap {tag}: Ralsei-Kris in the host's game {host_gap:.0f} px, in Kris's game {kris_gap:.0f} px")
        ck(f"{tag}: in the host's game Ralsei stands a follower's distance behind Kris (not inside him)", 24 <= host_gap < 120)
        ck(f"{tag}: ...about as far as in Kris's own game (within 16 px)", abs(host_gap - kris_gap) <= 16)
        ck(f"{tag}: Ralsei stands at the same place in both games (within {same} px)", _dist(_xy(A.get(tag), "fol[3]"), _xy(B.get(tag), "fol[3]")) <= same)
    ck("Kris's own game kept its own followers (the host's copy is not applied there)", _f(B.get("G2"), "team") in ("0", None))


CHECKS.update({"follow_gap": _check_follow_gap, "follow_gap_spec": _check_follow_gap,
               "follow_gap_lag": lambda *a: _check_follow_gap(*a, same=16)})


