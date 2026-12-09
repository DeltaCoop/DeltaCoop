"""Scenarios for 0.12.0-dev (playtest 2026-11-22, 02:34-02:57: host Susie, guest Kris). Real game instances on
one PC, chapter 1's real rooms. Nothing here is a two-PC test. Imported by coop_scenarios.py.
"""
import re

from coop_scenarios09 import _session, _f, _xy

SCENARIOS = {}
CHECKS = {}

_A_S, _B_K = _session(2, 1)                        # the playtest's roles: host Susie, guest Kris


# ---------------------------------------------------------------- noclip (F3 + N)
# room_field_topchef (the playtest's room, 02:36): obj_soliddark walls (children of obj_solidblock) along y=320
# (the floor's lower edge) and the npc at 240,200. Noclip walks through them; without noclip they stop the player.
def _noclip(who):
    a, b = _session(2, 1)
    seq = ("warp:room_field_topchef;wait:90;pos:300:250;wait:5;dump:N0;hold:d:40;wait:45;dump:N1;"
           "f3:N;pos:300:250;wait:5;hold:d:40;wait:45;dump:N2;hold:u:80;wait:85;dump:N3;"
           "pos:100:250;wait:3;hold:l:40;wait:45;dump:N4;"
           "f3:N;pos:300:250;wait:5;hold:d:40;wait:45;dump:N5;flag:650:1;wait:600")
    other = "warp:room_field_topchef;wait:90;until:flag:650:1;wait:600"
    if who == "host":
        return a + seq, b + other
    return a + other, b + seq


_NA, _NB = _noclip("host")
_NGA, _NGB = _noclip("guest")
SCENARIOS["noclip_walls"] = dict(seconds=150, A=_NA, B=_NB)
SCENARIOS["noclip_walls_guest"] = dict(seconds=150, A=_NGA, B=_NGB)


def _noclip_check(side):
    def chk(ck, A, B, C, ta, tb, tc):
        D = A if side == "A" else B
        p = {k: _xy(D.get(k), "me") for k in ("N0", "N1", "N2", "N3", "N4", "N5")}
        print(f"  noclip: positions {p}")
        ck("in room_field_topchef", _f(D.get("N0"), "room") == "room_field_topchef")
        ck("without noclip the wall at y=320 stops the player (y stays above it)", p["N1"] is not None and p["N1"][1] < 300)
        ck("noclip: down through the wall at y=320", p["N2"] is not None and p["N2"][1] > 330)
        ck("noclip: back up through it and the wall at y=200/120 (solid objects)", p["N3"] is not None and p["N3"][1] < 200)
        ck("noclip: left through the room's left exit trigger (obj_doorD at x=-10) - not held back there",
           p["N4"] is not None and p["N4"][0] < -40)
        ck("noclip off again: the wall stops the player as before", p["N5"] is not None and p["N5"][1] < 300)
    return chk


CHECKS["noclip_walls"] = _noclip_check("A")
CHECKS["noclip_walls_guest"] = _noclip_check("B")


# ---------------------------------------------------------------- hearts (screenshots, the playtest's roles)
# Host Susie, guest Kris (the playtest), party Kris + Susie. In the enemy's turn both SOULs move apart and each
# game saves a screenshot (dev save area) - our own heart and the other player's, for comparison with the game's
# own heart (spr_heart).
_HA = _A_S.replace("party:1:2:3;", "party:1:2:0;") + "arr:charauto:2:0;wait:30;battle:4;until:charturn:1;wait:40;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
_HB = _B_K + "arr:charauto:2:0;until:battle;until:charturn:0;wait:30;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
SCENARIOS["hearts_roles"] = dict(
    seconds=110,
    A=_HA + "until:mnfight:2;walk:l:12;wait:25;shot:hearts12_host;dump:H1;wait:900",
    B=_HB + "until:mnfight:2;walk:r:12;wait:25;shot:hearts12_guest;dump:H1;wait:900",
)
CHECKS["hearts_roles"] = lambda ck, A, B, C, ta, tb, tc: (ck("both games took the screenshot in the enemy's turn", "shot_hearts12_host" in ta and "shot_hearts12_guest" in tb))


def _count(t, s):
    return (t or "").count(s)


# ---------------------------------------------------------------- the same enemy never fights twice (02:41, 02:50)
# room_field_getsusie at plot 39 (after the reunion; plot 38 adds a Ralsei line) with Susie in the party: obj_getsusieevent creates the Hathy (obj_chaseenemy at
# 250,240) at run time - a different instance id in each game. The guest (Kris) touches it; after the fight the
# host (Susie) walks onto the place where its copy stood. Before 0.12 the host joined without its enemy and its
# copy started encounter 7 again.
SCENARIOS["enemy_getsusie"] = dict(
    seconds=200,
    A=_A_S + "set:plot:39;warp:room_field_getsusie;wait:120;dump:E0;flag:651:1;until:battle;wait:30;dump:EB;mash:z:900;until:nobattle;"
             "wait:150;dump:E1;pos:236:226;wait:90;pos:250:240;wait:90;dump:E2;flag:652:1;wait:900",
    B=_B_K + "until:room:room_field_getsusie;wait:120;dump:E0;until:flag:651:1;wait:10;standon:obj_chaseenemy;until:battle;wait:30;dump:EB;"
             "mash:z:900;until:nobattle;wait:150;dump:E1;until:flag:652:1;wait:10;dump:E2;wait:900",
)


def _check_enemy_getsusie(ck, A, B, C, ta, tb, tc):
    e0 = (_f(A.get("E0"), "en") or "", _f(B.get("E0"), "en") or "")
    print(f"  enemy_getsusie: E0 en host/guest {e0}; after: {(_f(A.get('E2'), 'en'), _f(B.get('E2'), 'en'))}")
    ck("both games have the scene's Hathy under the same key", all("obj_chaseenemy:250,240" in x for x in e0))
    ck("one battle from it in the host's game, with its key", len(re.findall(r"host: battle \d+ \(", ta)) == 1 and "key obj_chaseenemy:250,240" in ta)
    ck("the host joined through ITS OWN copy (same key), not without its enemy",
       "joining the party's battle (encounter 7) - enemy obj_chaseenemy:250,240" in ta and "without its enemy" not in ta)
    ck("both games fought it", A.get("EB") is not None and B.get("EB") is not None and "myfight=" in (A.get("EB") or "") + (B.get("EB") or ""))
    ck("after the fight no copy of it is left in either game", all((_f(x.get("E1"), "en") or "x").startswith("0:") for x in (A, B)))
    ck("the host walking onto its place starts nothing (was: encounter 7 a second time)",
       _count(ta, "battle started here") + _count(ta, "joining the party's battle") == 1 and _count(tb, "joining the party's battle") + _count(tb, "battle started here") == 1)


CHECKS["enemy_getsusie"] = _check_enemy_getsusie


# ---------------------------------------------------------------- the host's enemy, at the same place in both games
# room_field2's chase enemy (1420,280; encounter 5). The host (Susie) stays at the room's start, far away; the guest
# (Kris) stands 170 px left of the enemy. The host's enemy must go after the nearest player in the party (the
# guest's puppet) and the guest must see it where the host's game has it.
def _sync(lag=None):
    a = _A_S + ("set:plot:35;flag:501:0;warp:room_field2;wait:90;dump:S0;until:flag:655:1;wait:24;flag:656:1;dump:S1;wait:6;flag:657:1;dump:S2;"
                "until:battle;wait:30;dump:SB;wait:900")
    b = _B_K + ("until:room:room_field2;wait:90;pos:1250:280;wait:2;flag:655:1;dump:S0;until:flag:656:1;dump:S1;until:flag:657:1;dump:S2;"
                "until:battle;wait:30;dump:SB;wait:900")
    d = dict(seconds=120, A=a, B=b)
    if lag:
        d.update(lag=lag, loss=20)
    return d


SCENARIOS["enemy_sync"] = _sync()
SCENARIOS["enemy_sync_lag"] = _sync("100,100")


def _en_xy(d, key):
    m = re.search(re.escape(key) + r"@(-?\d+),(-?\d+)", _f(d, "en") or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


def _en_tgt(d, key):
    m = re.search(re.escape(key) + r"@(-?\d+),(-?\d+)", _f(d, "ent") or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


def _check_enemy_sync(lag):
    def chk(ck, A, B, C, ta, tb, tc):
        k = "obj_chaseenemy:1420,280"
        p = {t: (_en_xy(A.get(t), k), _en_xy(B.get(t), k)) for t in ("S0", "S1", "S2")}
        print(f"  enemy_sync: host/guest positions {p}; guest following {_f(B.get('S1'), 'enf')}")
        ck("both games have room_field2's enemy under one key", p["S0"][0] is not None and p["S0"][1] is not None)
        ck("the guest's enemy follows the host's (not its own)", _f(B.get("S1"), "enf") == "1")
        ck("the host's enemy goes after the nearest player in the party (the guest, 170 px away; the host is ~1100 px away)",
           p["S2"][0] is not None and p["S2"][0][0] < 1400)
        tol = 90 if lag else 60
        # what the guest shows vs the host's latest state it holds (the same moment in the guest's game - valid under
        # loss, where the flags that time the dumps arrive late)
        tg = {t: _en_tgt(B.get(t), k) for t in ("S1", "S2")}
        shown_ok = [t for t in ("S1", "S2") if p[t][1] is not None and tg[t] is not None and abs(p[t][1][0] - tg[t][0]) + abs(p[t][1][1] - tg[t][1]) <= 30]
        print(f"  enemy_sync: guest shows / host state it has: {[(p[t][1], tg[t]) for t in ('S1', 'S2')]}")
        ck("the guest shows the enemy where the host's latest state puts it (within 30 px, eased)", len(shown_ok) >= 1 and all(
           t in shown_ok for t in ("S1", "S2") if p[t][1] is not None and tg[t] is not None))
        if not lag:
            # without loss the flags arrive within a few frames: the same moment in both games
            near = lambda t: p[t][0] is not None and p[t][1] is not None and abs(p[t][0][0] - p[t][1][0]) + abs(p[t][0][1] - p[t][1][1]) <= tol
            ck(f"the guest sees it where the host's game has it (within {tol} px at the same moment), while it moves",
               near("S1") and p["S1"][0] != (1420, 280) and (near("S2") or (p["S2"][1] is None and B.get("SB") is not None)))
        ck("it caught the guest: ONE battle in both games", A.get("SB") is not None and B.get("SB") is not None
           and len(re.findall(r"host: battle \d+ \(", ta)) == 1 and _count(tb, "joining the party's battle") + _count(tb, "battle started here") == 1)
    return chk


CHECKS["enemy_sync"] = _check_enemy_sync(False)
CHECKS["enemy_sync_lag"] = _check_enemy_sync(True)


# ---------------------------------------------------------------- chapter 1's Ponman: one battle (02:49-02:50)
# room_field_checkers5: five Ponmen wake when a player passes below them, chase and catch. The guest (Kris) walks
# under the first one; after the fight the host (Susie) walks along the whole room. Before 0.12 the host's Ponmen
# stayed (joining through a Ponman did nothing) and one started encounter 14 again.
SCENARIOS["ponman_once"] = dict(
    seconds=220,
    A=_A_S + "warp:room_field_checkers5;wait:120;dump:P0;until:battle;wait:30;dump:PB;mash:z:900;until:nobattle;wait:150;dump:P1;"
             "pos:500:240;wait:60;pos:760:240;wait:60;pos:1000:240;wait:60;pos:1240:240;wait:60;pos:1480:240;wait:90;dump:P2;flag:658:1;wait:900",
    B=_B_K + "until:room:room_field_checkers5;wait:120;dump:P0;pos:524:240;until:battle;wait:30;dump:PB;mash:z:900;until:nobattle;wait:150;dump:P1;"
             "until:flag:658:1;wait:10;dump:P2;wait:900",
)


def _check_ponman(ck, A, B, C, ta, tb, tc):
    print(f"  ponman: P0 {(_f(A.get('P0'), 'en'), _f(B.get('P0'), 'en'))}; P1 {(_f(A.get('P1'), 'en'), _f(B.get('P1'), 'en'))}")
    ck("both games have the five Ponmen under the same keys", all((_f(x.get("P0"), "en") or "").startswith("5:") for x in (A, B)))
    ck("the guest was caught: one battle (encounter 14) in both games", A.get("PB") is not None and B.get("PB") is not None and "encounter 14" in ta)
    ck("the battle names the Ponman's key", "obj_ponman_appear:" in ta)
    ck("after the fight no Ponman is left in either game (the game sends them all away when one catches you)",
       all((_f(x.get("P1"), "en") or "x").startswith("0:") for x in (A, B)))
    ck("the host walking the whole room starts nothing (was: encounter 14 a second time)",
       len(re.findall(r"host: battle \d+ \(", ta)) == 1 and _count(tb, "joining the party's battle") + _count(tb, "battle started here") == 1)


CHECKS["ponman_once"] = _check_ponman


# ---------------------------------------------------------------- the enemies' talk and the attack, under the host
# Rudinn (encounter 4, scr_blconskip(15)). Party Kris + Susie; host Susie, guest Kris (the playtest). Each enemy turn:
# the bubble ends at the host's release in both games; the attack's random numbers are the same.
# both DEFEND every turn (FIGHT left to the menu's wrap: left from FIGHT is DEFEND): no attack bars, no Z left
# over in the talk phase, and the enemy lives on for a second turn
_DA = _A_S.replace("party:1:2:3;", "party:1:2:0;") + "arr:charauto:2:0;wait:30;battle:4;"
_DB = _B_K + "arr:charauto:2:0;until:battle;"
_DEF_A = "until:charturn:1;wait:25;press:l;wait:8;press:z;"
_DEF_B = "until:charturn:0;wait:25;press:l;wait:8;press:z;"


def _talk(guest_skips=False, lag=None):
    a = _DA + _DEF_A + "until:mnfight:1;wait:2;dump:T0;until:mnfight:2;dump:T1;until:mnfight:0;" + _DEF_A + "until:mnfight:1;until:mnfight:2;dump:T2;wait:900"
    if guest_skips:
        b = _DB + _DEF_B + "until:mnfight:1;wait:20;dump:T0;press:z;wait:3;press:z;until:mnfight:2;dump:T1;until:mnfight:0;" + _DEF_B + "until:mnfight:1;wait:20;press:z;until:mnfight:2;dump:T2;wait:900"
    else:
        b = _DB + _DEF_B + "until:mnfight:1;wait:2;dump:T0;until:mnfight:2;dump:T1;until:mnfight:0;" + _DEF_B + "until:mnfight:1;until:mnfight:2;dump:T2;wait:900"
    d = dict(seconds=170, A=a, B=b)
    if lag:
        d.update(lag=lag, loss=20)
    return d


SCENARIOS["talk_release"] = _talk()
SCENARIOS["talk_skip_guest"] = _talk(guest_skips=True)
SCENARIOS["talk_release_lag"] = _talk(lag="100,100")


def _checks_talk(skip):
    def chk(ck, A, B, C, ta, tb, tc):
        ra = re.findall(r"battle (\d+) turn (\d+): attack begins \(random check (\d+)\)", ta)
        rb = re.findall(r"battle (\d+) turn (\d+): attack begins \(random check (\d+)\)", tb)
        print(f"  talk: host releases {ra}; guest {rb}")
        ck("both games reached the attack twice (two enemy turns)", A.get("T2") is not None and B.get("T2") is not None)
        ck("the host released each turn once", len(ra) >= 2 and len(set((t[0], t[1]) for t in ra)) == len(ra))
        ck("the guest started each attack at the host's release, once per turn", len(rb) >= 2 and len(set((t[0], t[1]) for t in rb)) == len(rb))
        ck("same battle and turns in both games", [t[:2] for t in ra[:2]] == [t[:2] for t in rb[:2]])
        ck("the same random numbers at each attack's start in both games", [t[2] for t in ra[:2]] == [t[2] for t in rb[:2]])
        ck("no game started an attack on its own", "attack started here before the host's release" not in tb)
        if skip:
            ck("the guest's Z ended the talk through the host", "host releases the attack (skipped)" in ta)
        else:
            ck("the host's own timer ended the talk", "host releases the attack (talk over)" in ta)
    return chk


CHECKS["talk_release"] = _checks_talk(False)
CHECKS["talk_skip_guest"] = _checks_talk(True)
CHECKS["talk_release_lag"] = _checks_talk(False)


# ---------------------------------------------------------------- the Bloxer's ACT: C belongs to Kris's player (02:56)
# Encounter 19 (two Bloxers). Kris (guest) ACTs on the first Bloxer: its second ACT ("Press [C] to choose: 1 HEAD,
# 2 BODY, 3 LEGS"); Susie (host) fights. The guest presses C every 9 frames (a press with no part at the arrow picks
# nothing - the game's own rule); the host presses C too (must do nothing).
SCENARIOS["bloxer_act"] = dict(
    seconds=150,
    A=_A_S.replace("party:1:2:3;", "party:1:2:0;") + "arr:charauto:2:0;wait:30;battle:19;until:charturn:1;wait:30;press:z;wait:10;press:z;"
             "until:myfight:3;wait:12;press:c;wait:6;dump:B0;until:flag:659:1;wait:40;dump:B1;wait:900",
    B=_B_K + "arr:charauto:2:0;until:battle;until:charturn:0;wait:30;press:r;wait:8;press:z;wait:10;press:z;wait:10;press:r;wait:8;press:z;"
             "until:myfight:3;wait:45;dump:B0;" + "press:c;wait:9;" * 10 + "wait:10;flag:659:1;wait:30;dump:B1;wait:900",
)


def _check_bloxer(ck, A, B, C, ta, tb, tc):
    def blox(d):
        m = re.search(r"blox0=(\S+)", d or "")
        return m.group(1) if m else None
    print(f"  bloxer: host {blox(A.get('B0'))} -> {blox(A.get('B1'))}; guest {blox(B.get('B0'))} -> {blox(B.get('B1'))}")
    ck("both games show the Bloxer's part puzzle (swaptime 2/3)", all((blox(x.get("B0")) or "-").split("/")[0] in ("2", "3") for x in (A, B)))
    ck("the host's own C (not the actor) chose nothing", (blox(A.get("B0")) or "x/x").split("/")[1] == "0")
    ck("the guest (Kris's player) could press C: three parts chosen (was: soft-locked)", (blox(B.get("B1")) or "x/x").split("/")[1] == "3"
       or ((blox(B.get("B1")) or "x").split("/")[0] in ("0", "5", "6") and "[0" not in (blox(B.get("B1")) or "[0")))
    ck("the host's game chose the same three parts in the same order (and ends with the same body)",
       blox(A.get("B1")) is not None and blox(A.get("B1")) == blox(B.get("B1")) and "[" in (blox(B.get("B1")) or "") and "," in (blox(B.get("B1")) or ""))


CHECKS["bloxer_act"] = _check_bloxer


# ---------------------------------------------------------------- votes: only players in the party
# The host plays Kris, the guest Susie - who is NOT in the party. A story choice with party votes on: the host's vote
# alone decides; the guest's Z does not vote.
_VA, _VB = _session(1, 2)
SCENARIOS["vote_party_only"] = dict(
    seconds=100,
    A=_VA.replace("party:1:2:3;", "party:1:0:0;") + "setopt:3;wait:90;ask:1;until:dlg;wait:70;press:z;until:choice;wait:40;press:r;wait:5;press:z;until:nochoice;wait:30;dump:V1;wait:600",
    B=_VB + "until:choice;wait:20;press:z;wait:10;press:z;until:nochoice;wait:30;dump:V1;wait:600",
)


def _check_vote_party(ck, A, B, C, ta, tb, tc):
    ck("the guest (Susie, not in the party) pressed Z at the vote and was told it is watching", "Only players in the party vote" in tb)
    ck("the guest (Susie, not in the party) is not a voter: its Z was not counted", "vote: P2 ->" not in ta)
    ck("the host's vote alone closed it", "vote closed: option 1" in ta)
    ck("both games took the result", A.get("V1") is not None and B.get("V1") is not None)


CHECKS["vote_party_only"] = _check_vote_party


# The playtest's exact case (02:56): party Kris + Ralsei (Susie not in the story here), the host (Susie) WATCHES;
# Kris's player (guest) ACTs on the Bloxer and commands Ralsei too (nobody plays Ralsei).
SCENARIOS["bloxer_act_watching"] = dict(
    seconds=160,
    A=_A_S.replace("party:1:2:3;", "party:1:3:0;") + "wait:30;battle:19;until:myfight:3;wait:12;press:c;wait:6;dump:B0;until:flag:659:1;wait:40;dump:B1;wait:900",
    B=_B_K + "until:battle;until:charturn:0;wait:30;press:r;wait:8;press:z;wait:10;press:z;wait:10;press:r;wait:8;press:z;"
             "until:charturn:1;wait:30;press:z;wait:10;press:z;"
             "until:myfight:3;wait:45;dump:B0;" + "press:c;wait:9;" * 10 + "wait:10;flag:659:1;wait:30;dump:B1;wait:900",
)
CHECKS["bloxer_act_watching"] = _check_bloxer
