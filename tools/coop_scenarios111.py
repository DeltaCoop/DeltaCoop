"""Scenarios for 0.11.1 (playtest 2026-11-21, 07:02: the three-character glow puzzle of room_field_puzzle2 solved
by two players without Susie; her reunion in room_field_getsusie skipped; both games crashed later). Real game
instances on one PC, chapter 1's real rooms. Nothing here is a two-PC test. Imported by coop_scenarios.py.
A = host (Kris), B = guest (Ralsei) - the playtest's roles.
"""
import re

from coop_scenarios09 import _session, _f

SCENARIOS = {}
CHECKS = {}

_A_K0, _B_R0 = _session(1, 3)                      # host Kris, guest Ralsei


def _party(p):
    """The session's party (set before the session starts; global.char is shared world state)."""
    return _A_K0.replace("party:1:2:3;", f"party:{p};"), _B_R0


# The puzzle's last round lights three tiles at once (it needs three bodies). Both games run that round
# (glowround:2); Kris stands on lit tile 0, the guest's Ralsei on lit tile 2, and the game's own follower of
# a character is put on lit tile 1 in both games.
def _glow(party, fol):
    a, b = _party(party)
    a += ("set:plot:36;warp:room_field_puzzle2;wait:90;dump:G0;flag:640:1;until:flag:641:1;"
          f"glowround:2;wait:3;glowon:0;wait:3;glowfol:1:{fol};flag:642:1;wait:4;glowfol:1:{fol};wait:50;dump:G1;wait:45;dump:G2;wait:900")
    b += ("warp:room_field_puzzle2;wait:90;dump:G0;flag:641:1;until:flag:640:1;"
          f"glowround:2;wait:3;glowon:2;wait:3;glowfol:1:{fol};until:flag:642:1;wait:4;glowfol:1:{fol};wait:50;dump:G1;wait:45;dump:G2;wait:900")
    return a, b


_GA2, _GB2 = _glow("1:3:0", 3)                      # the playtest: Kris + Ralsei; the follower on tile 1 = the HIDDEN Ralsei
_GA3, _GB3 = _glow("1:2:3", 2)                      # control: Susie in the party (nobody plays her): her follower on tile 1

SCENARIOS.update({
    "glow_two": dict(seconds=120, A=_GA2, B=_GB2),
    "glow_three": dict(seconds=120, A=_GA3, B=_GB3),
})
SCENARIOS["glow_three_lag"] = dict(SCENARIOS["glow_three"], lag="100,100", loss=20)


def _glow_fields(d):
    g = _f(d, "glow")
    return tuple(int(x) for x in g.split("/")) if g else None


def _check_glow_two(ck, A, B, C, ta, tb, tc):
    g = {k: (_glow_fields(A.get(k)), _glow_fields(B.get(k))) for k in ("G0", "G1", "G2")}
    p = {k: (_f(A.get(k), "plot"), _f(B.get(k), "plot")) for k in ("G0", "G1", "G2")}
    print(f"  glow_two: glow (won/active/stepped) host/guest {g}; plot {p}")
    ck("both games are in room_field_puzzle2 with the puzzle unsolved (plot 36)",
       _f(A.get("G0"), "room") == "room_field_puzzle2" and _f(B.get("G0"), "room") == "room_field_puzzle2" and p["G0"] == ("36", "36"))
    ck("TEST: the hidden Ralsei follower really stood on lit tile 1 in both games", ta.count("TEST glowfol obj_caterpillarchara") >= 1 and tb.count("TEST glowfol obj_caterpillarchara") >= 1)
    ck("the host's game counts two bodies on the lit tiles (Kris, the Ralsei player), not three",
       g["G1"][0] is not None and g["G1"][0][2] == 2)
    ck("the guest's game counts two as well", g["G1"][1] is not None and g["G1"][1][2] == 2)
    ck("two players cannot win the three-character round (2 rounds won, in both games)",
       g["G2"][0] is not None and g["G2"][1] is not None and g["G2"][0][0] == 2 and g["G2"][1][0] == 2)
    ck("the plot stays 36 in both games (Susie's reunion is still ahead)", p["G2"] == ("36", "36"))
    ck("no win was announced", "round 3 of 3 won" not in ta and "won by the host's puzzle" not in tb)


def _check_glow_three(ck, A, B, C, ta, tb, tc):
    g = {k: (_glow_fields(A.get(k)), _glow_fields(B.get(k))) for k in ("G0", "G1", "G2")}
    p = {k: (_f(A.get(k), "plot"), _f(B.get(k), "plot")) for k in ("G0", "G1", "G2")}
    print(f"  glow_three: glow (won/active/stepped) host/guest {g}; plot {p}")
    ck("both games are in room_field_puzzle2 with the puzzle unsolved (plot 36)", p["G0"] == ("36", "36"))
    ck("Kris, Ralsei and Susie (follower) solve it: the host's puzzle wins round 3", "round 3 of 3 won" in ta)
    ck("the guest's puzzle wins the same round from the host's win (not by itself)", "round 3 won by the host's puzzle - same here" in tb)
    ck("solved in both games (3 of 3 rounds, controller done)",
       g["G2"][0] is not None and g["G2"][1] is not None and g["G2"][0][:2] == (3, 2) and g["G2"][1][:2] == (3, 2))
    ck("plot 38 in both games", p["G2"] == ("38", "38"))
    ck("one win per round (no double win)", ta.count("round 3 of 3 won") == 1 and tb.count("round 3 won by the host's puzzle") == 1)


# Susie's reunion: the playtest's state after the bypass - plot 38, party Kris + Ralsei - entering
# room_field_getsusie (it cannot even last a frame now: the host's per-frame repair). The host puts the party back to plot 36, the game's own reunion scene plays (both players
# walk up to it) and adds Susie; plot 37 in both games, Susie in both parties.
_RA, _RB = _party("1:3:0")
_RA += "set:plot:38;wait:30;dump:R0;warp:room_field_getsusie;wait:60;dump:R1;autoz:6000;standon:obj_getsusieevent;until:plot:37;wait:60;dump:R2;wait:900"
_RB += "wait:30;dump:R0;wait:30;warp:room_field_getsusie;wait:60;dump:R1;autoz:6000;standon:obj_getsusieevent;until:plot:37;wait:60;dump:R2;wait:900"
SCENARIOS["susie_reunion"] = dict(seconds=200, A=_RA, B=_RB)


def _check_susie_reunion(ck, A, B, C, ta, tb, tc):
    p = {k: (_f(A.get(k), "plot"), _f(B.get(k), "plot")) for k in ("R0", "R1", "R2")}
    party = (_f(A.get("R2"), "party"), _f(B.get("R2"), "party"))
    print(f"  susie_reunion: plot {p}; party at the end host/guest {party}; scene host {_f(A.get('R1'), 'gsu')}->{_f(A.get('R2'), 'gsu')}")
    # the host repairs every frame: plot 38 without Susie never lasts a frame in a session (R0 shows 36)
    ck("the playtest's state (plot 38, party Kris + Ralsei) is put back to plot 36 by the host at once",
       "Susie is not in the party at plot 38" in ta and _f(A.get("R0"), "party") == "1,3,0" and p["R0"] == ("36", "36"))
    # not skipped (con -1, the playtest): armed (1) or already running - the guest's copy of the host's shared
    # scene may have started before the guest's own dump
    gs = (_f(A.get("R1"), "gsu"), _f(B.get("R1"), "gsu"))
    ck("entering room_field_getsusie: the reunion scene is not skipped in either game (con >= 1, was -1)",
       all(x is not None and int(x) >= 1 for x in gs) and p["R1"] == ("36", "36"))
    ck("the game's own reunion scene ran: plot 37 in both games", p["R2"] is not None and all(x is not None and int(x) >= 37 for x in p["R2"]))
    ck("Susie is in the party in both games after the scene", all(x is not None and "2" in x.split(",") for x in party))
    ck("Ralsei is still in the party (no character lost)", all(x is not None and "3" in x.split(",") for x in party))
    ck("no repair after the scene (the party is valid)", ta.count("Susie is not in the party at plot") == 1)


CHECKS.update({"glow_two": _check_glow_two, "glow_three": _check_glow_three, "glow_three_lag": _check_glow_three,
               "susie_reunion": _check_susie_reunion})
