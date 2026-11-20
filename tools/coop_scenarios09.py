"""Scenarios for the 2026-11-20 playtest (0.9 development): real game instances on one PC.

Imported by coop_scenarios.py. A = host, B = first guest. Each check documents which playtest item it
covers (docs/PLAYTEST_2026-11-20.md).
"""
import math
import re


def _f(d, name):
    m = re.search(r"(?:^| )" + re.escape(name) + r"=(\S+)", d or "")
    return m.group(1) if m else None


def _xy(d, name):
    """(x, y) from a dump field written as name=(x,y)... or None."""
    m = re.search(r"(?:^| )" + re.escape(name) + r"=\((-?\d+),(-?\d+)\)", d or "")
    return (int(m.group(1)), int(m.group(2))) if m else None


def _dist(a, b):
    if a is None or b is None: return 9999
    return math.hypot(a[0] - b[0], a[1] - b[1])


# session in room_field1 with Ralsei as an unplayed follower (party 1,2,3); host = A, guest = B
def _session(a_char, b_char):
    a = ("until:linked;dark:1;set:plot:10;party:1:2:3;warp:room_field1;wait:30;host;until:members:2;"
         f"pick:{a_char};until:allready;start;until:active;wait:150;")
    b = ("until:linked;wait:60;join:127.0.0.1:27050;until:members:2;"
         f"pick:{b_char};until:char:2:{b_char};ready;until:world;until:room:room_field1;wait:120;")
    return a, b


_A_K, _B_S = _session(1, 2)       # host Kris, guest Susie
_A_S, _B_K = _session(2, 1)       # host Susie, guest Kris

SCENARIOS = {
    # Item 1: Ralsei follows KRIS in every game, not the local player. The Kris player walks away from
    # the Susie player; in the Susie player's game Ralsei must trail the Kris puppet.
    "follow_kris": dict(
        seconds=75,
        A=_A_K + "dump:F0;walk:r:40;walk:d:20;wait:60;flag:611:1;dump:F1;wait:30;walk:l:30;wait:60;flag:612:1;dump:F2;wait:600",
        B=_B_S + "dump:F0;until:flag:611:1;wait:10;dump:F1;until:flag:612:1;wait:10;dump:F2;wait:600",
    ),
    # Same with the roles swapped: the GUEST plays Kris, the host plays Susie and stands still.
    "follow_kris_guest": dict(
        seconds=75,
        A=_A_S + "dump:F0;until:flag:611:1;wait:10;dump:F1;until:flag:612:1;wait:10;dump:F2;wait:600",
        B=_B_K + "dump:F0;walk:r:40;walk:d:20;wait:60;flag:611:1;dump:F1;wait:30;walk:l:30;wait:60;flag:612:1;dump:F2;wait:600",
    ),
    # Item 10: a story actor standing in for Susie (an obj_npc_facing wearing Susie's sprite, as the
    # puzzle rooms create) is hidden while Susie's player is in the room - in both games - and shown
    # again when that player is gone. Ralsei's actor (nobody plays Ralsei) stays.
    "standin_npc": dict(
        seconds=80,
        A=_A_K + "spawnobj:obj_npc_facing:320:200:spr_susied_dark;spawnobj:obj_npc_facing:380:200:spr_ralseid;wait:60;flag:611:1;dump:N1;"
                 "until:flag:612:1;wait:120;dump:N2;wait:600",
        B=_B_S + "spawnobj:obj_npc_facing:320:200:spr_susied_dark;spawnobj:obj_npc_facing:380:200:spr_ralseid;until:flag:611:1;wait:30;dump:N1;"
                 "flag:612:1;wait:20;leave;wait:600",
    ),
}


SCENARIOS.update({
    # Item 4: in a session Susie's player takes off Susie's armour in the original EQUIP menu (the game's
    # own "Hey, hands off!" refusal is for Kris asking). The change reaches the host.
    "equip_susie": dict(
        seconds=80,
        A=_A_K.replace("party:1:2:3;", "party:1:2:3;arr:chararmor1:2:1;arr:armor:0:0;") + "dump:E0;until:flag:613:1;wait:60;dump:E3;wait:600",
        B=_B_S + "dump:E0;press:c;wait:20;press:r;wait:10;press:z;wait:15;press:z;wait:15;press:d;wait:10;press:z;wait:15;dump:E1;"
                 "press:z;wait:20;dump:E2;press:x;wait:10;press:x;wait:10;press:x;wait:10;press:x;wait:30;flag:613:1;dump:E3;wait:600",
    ),
    # Item 5 (and 3): the Kris player is in the EQUIP menu when the guest starts a dialogue. The menu closes,
    # the guest's text is mirrored to the Kris player, who turns its page - no 20 s wait, nobody stuck.
    # While the menu is open the game's interface counts as "up" (no name labels / player list over it).
    "menu_interrupt": dict(
        seconds=80,
        A=_A_K + "press:c;wait:20;press:r;wait:10;press:z;wait:20;dump:M0;flag:614:1;until:hasmirror;wait:20;dump:M1;"
                 "until:waiting;wait:10;press:z;wait:40;dump:M2;wait:600",
        B=_B_S + "until:flag:614:1;wait:20;talk:* Hello from Susie./;until:dlg;wait:30;dump:M1;until:nodlg;wait:10;dump:M2;wait:600",
    ),
})


SCENARIOS.update({
    # Item 9: the GUEST plays Kris (the dialogue lead) and its game freezes for 20 s (a real busy-loop hang;
    # its sidecar stays connected). The host's text must not wait for it: after ~4 s the host leads and
    # turns the page itself. When the guest's game answers again, it catches up (its mirror closes).
    "hang_dialog": dict(
        seconds=95,
        A=_A_S + "until:flag:615:1;wait:20;talk:* Hello from Susie./|* Second page./;until:dlg;wait:30;dump:H0;wait:200;press:z;wait:30;dump:H1;"
                 "until:waiting;wait:10;press:z;wait:40;dump:H2;wait:450;dump:H3;wait:600",
        B=_B_K + "flag:615:1;until:hasmirror;wait:10;dump:H0;hang:20000;wait:120;dump:H3;wait:600",
    ),
})


_Q_A = ("until:linked;dark:1;set:plot:10;party:1:2:0;warp:room_field1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;")
_Q_B = ("until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_field1;wait:120;")

SCENARIOS.update({
    # Item 2: the host uses a save point and saves. The guest sees the save popup (a read-only copy, the
    # host's cursor and "saved") while it can still walk; the popup closes with the host's.
    "save_popup": dict(
        seconds=95,
        A=_Q_A + "warp:room_dark1a;wait:150;faceobj:obj_savepoint;wait:5;press:z;until:dlg;advance:240;wait:30;flag:616:1;dump:S1;wait:60;"
                 "press:z;wait:60;dump:S2;flag:617:1;wait:30;press:x;wait:40;flag:618:1;dump:S3;wait:600",
        B=_Q_B + "until:room:room_dark1a;until:flag:616:1;wait:20;dump:S1;walk:r:10;wait:10;dump:S1b;until:flag:617:1;wait:20;dump:S2;"
                 "until:flag:618:1;wait:30;dump:S3;wait:600",
    ),
    # Item 2: the GUEST saves at a save point: nothing is written in the guest's game; the host saves its
    # world and says so; the host sees the guest's save popup.
    "save_guest_host": dict(
        seconds=95,
        A=_Q_A + "warp:room_dark1a;wait:150;dump:S0;until:flag:619:1;wait:20;dump:S1;until:flag:618:1;wait:60;dump:S2;wait:600",
        B=_Q_B + "until:room:room_dark1a;wait:150;faceobj:obj_savepoint;wait:5;press:z;until:dlg;advance:240;wait:30;flag:619:1;dump:S1;wait:40;"
                 "press:z;wait:90;dump:S2;press:x;wait:10;press:x;wait:30;flag:618:1;wait:600",
    ),
})


# the same puzzle objects, created in the same order in both games (as a room's own objects are)
_PUZZLE = ("spawnobj:obj_suitspuzz:240:60;spawnobj:obj_suitspuzz_button:240:240;spawnobj:obj_suitspuzz_button:320:240;"
           "spawnobj:obj_suitspuzz_button:400:240;spawnobj:obj_pushableblock:560:200;setvar:obj_pushableblock:event:0;"
           "spawnobj:obj_glowtile:160:330;setvar:obj_glowtile:active:1;")
_PLOG = "logvar:obj_suitspuzz:cur_s;logvar:obj_suitspuzz:suit;logvar:obj_suitspuzz:won;logvar:obj_pushableblock:y;logvar:obj_glowtile:stepped;"

SCENARIOS.update({
    # Items 8, 11: the GUEST presses the suits buttons (spade, then swap) and pushes a box; then stands on a
    # glow tile. The host's game shows the same suits, the same box position, and the tile pressed by the
    # guest's feet. Then the HOST presses a button: the guest's game follows.
    "puzzle_props": dict(
        seconds=100,
        A=_Q_A + _PUZZLE + "flag:620:1;until:flag:621:1;wait:45;" + _PLOG + "dump:P1;flag:622:1;until:flag:623:1;"
                 "faceobj:obj_suitspuzz_button:1;wait:5;press:z;wait:60;" + _PLOG + "flag:624:1;wait:600",
        B=_Q_B + "until:flag:620:1;" + _PUZZLE + "wait:30;faceobj:obj_suitspuzz_button:0;wait:5;press:z;wait:20;"
                 "faceobj:obj_suitspuzz_button:2;wait:5;press:z;wait:20;faceobj:obj_pushableblock:0;wait:5;press:z;wait:30;"
                 "pos:150:280;wait:30;flag:621:1;until:flag:622:1;wait:10;" + _PLOG + "dump:P1;flag:623:1;until:flag:624:1;wait:30;" + _PLOG + "wait:600",
    ),
})


# Chapter 2: the party in the castle town (as `deep`).
_C2_A = ("until:linked;dark:1;set:plot:10;party:1:2:0;warp:room_dw_castle_area_1;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;")
_C2_B = ("until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_dw_castle_area_1;wait:120;")

SCENARIOS.update({
    # Roadmap 2: chapter 2 floor puzzles test place_meeting(x, y, obj_mainchara) in their own Step. The
    # GUEST stands on a blue button; it must be pressed in the HOST's game too (host far away from it).
    "puzzle_ch2": dict(
        chapters=[2], seconds=90,
        A=_C2_A + "spawnobj:obj_ch2_blue_button:300:240;wait:30;logvar:obj_ch2_blue_button:pressed;flag:630:1;until:flag:631:1;wait:30;"
                  "logvar:obj_ch2_blue_button:pressed;dump:Q1;wait:600",
        B=_C2_B + "spawnobj:obj_ch2_blue_button:300:240;until:flag:630:1;wait:10;standon:obj_ch2_blue_button;wait:30;"
                  "logvar:obj_ch2_blue_button:pressed;dump:Q1;flag:631:1;wait:600",
    ),
    # Milestone 19: a press only ONE game saw (here: set in the guest's game; nobody stands on it) - the
    # guest reports it, the host's own button presses itself (its own Step: pressed + its alarm).
    "puzzle_ch2_latch": dict(
        chapters=[2], seconds=90,
        A=_C2_A + "spawnobj:obj_ch2_blue_button:300:240;wait:30;logvar:obj_ch2_blue_button:pressed;flag:632:1;until:flag:633:1;wait:45;"
                  "logvar:obj_ch2_blue_button:pressed;dump:Q1;wait:600",
        B=_C2_B + "spawnobj:obj_ch2_blue_button:300:240;until:flag:632:1;wait:10;setvar:obj_ch2_blue_button:pressed:1;wait:30;"
                  "logvar:obj_ch2_blue_button:pressed;dump:Q1;flag:633:1;wait:600",
    ),
    # Milestone 20: chapters 4-5's floor switch. The guest stands on a momentary one (pressed in the host's
    # game too, up again when it leaves), then a one-time switch is pressed in the guest's game only.
    "puzzle_floorswitch": dict(
        chapters=[4, 5], seconds=110,
        # (chapters 4-5's own world state sets some of these flags: cleared first, in order before 640)
        A=_C2_A + "flag:641:0;flag:642:0;flag:643:0;flag:644:0;flag:645:0;spawnobj:obj_floorswitch:300:240;wait:30;logvar:obj_floorswitch:pressed;flag:640:1;until:flag:641:1;wait:20;"
                  "logvar:obj_floorswitch:pressed;dump:Q0;flag:642:1;until:flag:643:1;wait:30;logvar:obj_floorswitch:pressed;"
                  "setvar:obj_floorswitch:pushonce:1;flag:644:1;until:flag:645:1;wait:45;logvar:obj_floorswitch:pressed;dump:Q1;wait:600",
        B=_C2_B + "spawnobj:obj_floorswitch:300:240;until:flag:640:1;wait:10;standon:obj_floorswitch;wait:30;logvar:obj_floorswitch:pressed;dump:Q0;flag:641:1;until:flag:642:1;"
                  "pos:500:60;wait:30;flag:643:1;until:flag:644:1;setvar:obj_floorswitch:pushonce:1;wait:5;setvar:obj_floorswitch:pressed:1;wait:30;"
                  "logvar:obj_floorswitch:pressed;dump:Q1;flag:645:1;wait:600",
    ),
    # Milestone 21: chapter 2 battle with Noelle played by the guest. Kris FIGHTs; Noelle casts IceShock
    # (her third spell) on the enemy. Same commands, TP and enemy HP in both games.
    "battle_noelle": dict(
        chapters=[2], seconds=130, enc={2: 67},
        A=_C2_A.replace("party:1:2:0", "party:1:4:0").replace("until:char:2:2", "until:char:2:4") + "battle:{ENC};until:charturn:0;set:tension:250;wait:40;dump:B1;press:z;wait:10;press:z;"
                  "until:waiting;wait:20;dump:BT;press:z;until:attack;wait:12;mash:z:60;wait:5;dump:B2;until:mnfight:2;wait:45;dump:B3;until:turn:2;wait:40;dump:B4;wait:2000",
        B=_C2_B.replace("pick:2;until:char:2:2", "pick:4;until:char:2:4") + "until:battle;set:tension:250;until:charturn:1;set:tension:250;wait:30;dump:B1;press:r;wait:10;press:z;wait:15;press:d;wait:8;press:d;wait:8;"
                  "dump:BS;press:z;wait:15;press:z;wait:30;dump:B2;until:mnfight:2;wait:20;dump:B3;until:turn:2;wait:40;dump:B4;wait:2000",
    ),
    # Milestone 22: the yellow SOUL (Spamton NEO's mode, forced here in a normal battle): during the enemy
    # turn both players shoot with their own heart; every shot runs in the other game too.
    "battle_yellow": dict(
        chapters=[2], seconds=120, enc={2: 67},
        A=_C2_A + "arr:charauto:2:0;battle:{ENC};until:charturn:0;wait:40;dump:B1;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
                  "until:mnfight:2;until:obj:obj_grazebox;wait:5;heartcolor:1;wait:10;mash:z:40;wait:20;dump:Y1;until:turn:2;wait:60;dump:Y2;wait:2000",
        B=_C2_B + "arr:charauto:2:0;until:battle;until:charturn:1;wait:30;dump:B1;press:z;wait:10;press:z;until:attack;wait:12;mash:z:60;"
                  "until:mnfight:2;until:obj:obj_grazebox;wait:5;heartcolor:1;wait:25;mash:z:40;wait:20;dump:Y1;until:turn:2;wait:60;dump:Y2;wait:2000",
    ),
    # Milestone 24 (playtest 2026-11-20, story event 10): the school lobby chase counts how much KRIS runs
    # and branches on it. The host (Kris) runs; the guest stands still. Both games must show the same text.
    "story_lobby_chase": dict(
        seconds=300,
        A="until:linked;dark:0;set:plot:3;party:1:0:0;warp:room_torielclass;wait:30;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;"
          "warp:room_schoollobby;wait:20;dump:L0;autoz:7000;until:var:obj_schoollobbycutscene:type:3;autoz:0;wait:5;dump:L1;"
          "hold:x:400;walk:r:80;walk:u:90;until:dlg;wait:40;dump:L3;advance:400;wait:600",
        B="until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:2;until:char:2:2;ready;until:world;until:room:room_torielclass;wait:120;"
          "until:room:room_schoollobby;wait:20;dump:L0;until:var:obj_schoollobbycutscene:type:3;wait:5;dump:L1;until:var:obj_schoollobbycutscene:scon:4;until:dlg;wait:40;dump:L3;wait:600",
    ),
    # Milestone 19: the keyboard puzzle in its own room. The GUEST walks A-P-P-L-E; only the host's game
    # types (the guest's feet count there) and sends each letter: both games type APPLE and win.
    "puzzle_ch2_keyboard": dict(
        chapters=[2], seconds=120,
        A=_C2_A.replace("warp:room_dw_castle_area_1", "warp:room_dw_cyber_keyboard_puzzle_1") + "wait:60;dump:K0;flag:634:1;until:flag:635:1;wait:150;"
                  "logvar:obj_ch2_keyboardpuzzle_controller:currentString;logvar:obj_ch2_keyboardpuzzle_controller:won;dump:K1;wait:600",
        B=_C2_B.replace("room_dw_castle_area_1", "room_dw_cyber_keyboard_puzzle_1") + "until:flag:634:1;wait:30;"
                  "standon:obj_ch2_keyboardpuzzle_tile:myString:A;wait:25;standon:obj_ch2_keyboardpuzzle_tile:myString:P;wait:25;"
                  "pos:-200:-200;wait:15;standon:obj_ch2_keyboardpuzzle_tile:myString:P;wait:25;"
                  "standon:obj_ch2_keyboardpuzzle_tile:myString:L;wait:25;standon:obj_ch2_keyboardpuzzle_tile:myString:E;wait:150;"
                  "logvar:obj_ch2_keyboardpuzzle_controller:currentString;logvar:obj_ch2_keyboardpuzzle_controller:won;dump:K1;flag:635:1;wait:600",
    ),
})


def _logvars(text, var):
    """Every 'TEST logvar <obj> <var>=...' value logged, in order."""
    return re.findall(r"TEST logvar \S+ " + re.escape(var) + r"=(\S*)", text)


def _check_puzzle_props(ck, A, B, C, ta, tb, tc):
    a_cur, b_cur = _logvars(ta, "cur_s"), _logvars(tb, "cur_s")
    a_suit, b_suit = _logvars(ta, "suit"), _logvars(tb, "suit")
    a_y, b_y = _logvars(ta, "y"), _logvars(tb, "y")
    a_st = _logvars(ta, "stepped")
    ck("the guest's button presses reached the host's puzzle (2 presses: one suit, swapped)", a_cur[:1] == ["1"] and b_cur[:1] == ["1"])
    ck("the same suits in both games after the guest's presses", a_suit[:1] == b_suit[:1] and a_suit[:1] != [])
    ck("the guest's push moved the host's box too (same position)", a_y[:1] == b_y[:1] and a_y[:1] not in ([], ["200"]))
    ck("the guest's feet press the glow tile in the host's game", a_st[:1] == ["1"])
    ck("the host's press reached the guest's puzzle (same suits again)", len(a_suit) >= 2 and len(b_suit) >= 2 and a_suit[1] == b_suit[1] and a_cur[1:2] == b_cur[1:2] == ["2"])
    ck("puzzle presses were not treated as party scenes", "story event starts here" not in ta + tb)


def _check_save_popup(ck, A, B, C, ta, tb, tc):
    ck("the host's save menu was open", "savemenu=1" in (A.get("S1") or ""))
    ck("the guest sees the host's save popup (cursor on SAVE)", _f(B.get("S1"), "savepop") == "1:0")
    ck("... and can still walk meanwhile", _f(B.get("S1"), "interact") == "0" and _xy(B.get("S1b"), "me") != _xy(B.get("S1"), "me"))
    ck("the host saved", "save: the host saved at a save point" in ta)
    ck("the guest's popup shows the save done", _f(B.get("S2"), "savepop") == "1:2")
    ck("the popup closed with the host's menu", _f(B.get("S3"), "savepop") == "-")


def _check_save_guest_host(ck, A, B, C, ta, tb, tc):
    import os
    guest_saves = [f for f in os.listdir(os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_coopB")) if f.startswith("filech")]
    ck("the guest wrote no save file", guest_saves == [])
    ck("the guest's save became a request to the host", "save: asked the host to save" in tb)
    ck("the host saved its world for the guest", "save: the host saved (P2's request)" in ta)
    ck("the guest was told", "toast: Saved on the host" in tb)
    ck("the host saw the guest's save popup", (_f(A.get("S1"), "savepop") or "").startswith("2:"))


def _check_hang_dialog(ck, A, B, C, ta, tb, tc):
    ck("the guest (Kris, the dialogue lead) showed the host's text, then froze", _f(B.get("H0"), "mirror") == "1" and "TEST hang 20000" in tb)
    ck("the host noticed the frozen game (not responding)", "P2's game is not responding" in ta)
    ck("the host turned its own pages while the lead was frozen (page 1, then closed)",
       _f(A.get("H1"), "page") == "1" and _f(A.get("H2"), "writers") == "0")
    ck("no 20 s fallback was needed", "no answer from the Kris player" not in ta)
    ck("the guest's game answers again and is waited for again", "P2's game is responding again" in ta)
    ck("after the freeze the guest's mirror of the finished text is closed", _f(B.get("H3"), "mirror") == "0" and _f(B.get("H3"), "writers") == "0")


def _check_equip(ck, A, B, C, ta, tb, tc):
    ck("start: Susie wears armour 1 in both games", all((_f(d.get("E0"), "ca1") or "").split(",")[1:2] == ["1"] for d in (A, B)))
    ck("the guest reached Susie's armour list in EQUIP", _f(B.get("E1"), "submenu") == "13")
    ck("Susie's player took the armour off (no refusal)", "takes off their own armour" in tb and (_f(B.get("E2"), "ca1") or ",x").split(",")[1] == "0")
    ck("the armour went into the shared bag", "1" in (_f(B.get("E2"), "armors") or "").split(","))
    ck("the host has the same result", (_f(A.get("E3"), "ca1") or ",x").split(",")[1] == "0" and "1" in (_f(A.get("E3"), "armors") or "").split(","))


def _check_menu_interrupt(ck, A, B, C, ta, tb, tc):
    ck("the Kris player was in the EQUIP menu, the interface counted as up", _f(A.get("M0"), "interact") == "5" and _f(A.get("M0"), "ui") == "1")
    ck("the guest's dialogue closed the host's menu", "menu closed: a party dialogue started" in ta)
    ck("the host shows the guest's text (mirror)", _f(A.get("M1"), "mirror") == "1")
    ck("the Kris player turned the page: the guest's text closed without the 20 s fallback",
       B.get("M2") is not None and _f(B.get("M2"), "writers") == "0" and "no answer from the Kris player" not in tb)


CHECKS_EQUIP = {"equip_susie": _check_equip, "menu_interrupt": _check_menu_interrupt, "hang_dialog": _check_hang_dialog,
                "save_popup": _check_save_popup, "save_guest_host": _check_save_guest_host,
                "puzzle_props": _check_puzzle_props}


def _check_puzzle_ch2(ck, A, B, C, ta, tb, tc):
    pa, pb = _logvars(ta, "pressed"), _logvars(tb, "pressed")
    ck("host: the button is up while nobody stands on it", len(pa) >= 1 and pa[0] == "0")
    ck("guest: standing on it presses it in the guest's own game", pb[-1:] == ["1"])
    ck("host: the guest's feet press it in the host's game too", len(pa) >= 2 and pa[-1] == "1")
    ck("host stayed off the button (far from it)", _xy(A.get("Q1"), "me") is not None and _dist(_xy(A.get("Q1"), "me"), (300, 240)) > 80)


CHECKS_EQUIP["puzzle_ch2"] = _check_puzzle_ch2


def _check_puzzle_ch2_latch(ck, A, B, C, ta, tb, tc):
    pa, pb = _logvars(ta, "pressed"), _logvars(tb, "pressed")
    ck("host: up at first", pa[:1] == ["0"])
    ck("guest: pressed in its game", pb[-1:] == ["1"])
    ck("guest reported the press", "stepped on (pressed)" in tb)
    ck("host: replayed - its own button pressed itself", len(pa) >= 2 and pa[-1] == "1" and "pressed by another player" in ta)
    ck("nobody stood on it in the host's game", _xy(A.get("Q1"), "me") is not None and _dist(_xy(A.get("Q1"), "me"), (300, 240)) > 80
       and _xy(A.get("Q1"), "remote[P2]") is not None and _dist(_xy(A.get("Q1"), "remote[P2]"), (300, 240)) > 80)


def _check_puzzle_ch2_keyboard(ck, A, B, C, ta, tb, tc):
    wa, wb = _logvars(ta, "currentString"), _logvars(tb, "currentString")
    ck("both games in the puzzle room", "room_dw_cyber_keyboard_puzzle_1" in (A.get("K1") or "") and "room_dw_cyber_keyboard_puzzle_1" in (B.get("K1") or ""))
    ck("host typed APPLE from the guest's steps", wa[-1:] == ["APPLE"])
    ck("guest's game shows the same word", wb[-1:] == ["APPLE"])
    ck("only the host typed: 5 letters sent, 5 taken by the guest",
       len(re.findall(r"prop: letter ", ta)) == 5 and len(re.findall(r"prop: host typed ", tb)) == 5)
    ck("both games solved it", _logvars(ta, "won")[-1:] == ["1"] and _logvars(tb, "won")[-1:] == ["1"])




def _check_puzzle_floorswitch(ck, A, B, C, ta, tb, tc):
    pa = _logvars(ta, "pressed")
    ck("host: up at first", pa[:1] == ["0"])
    ck("host: down while the guest stands on it", pa[1:2] == ["1"])
    ck("host: a momentary switch comes up when the guest leaves", pa[2:3] == ["0"])
    ck("host: a one-time press only the guest's game saw is replayed (its own Step)", pa[3:4] == ["1"] and "pressed by another player" in ta)
    ck("the guest reported only the one-time press", len(re.findall(r"stepped on \(pressed\)", tb)) == 1)


CHECKS_EQUIP["puzzle_ch2_latch"] = _check_puzzle_ch2_latch
CHECKS_EQUIP["puzzle_floorswitch"] = _check_puzzle_floorswitch


def _check_battle_noelle(ck, A, B, C, ta, tb, tc):
    ck("Noelle is played by the guest, in the party", "party=1,4" in (A.get("B1") or "") and _f(B.get("B1"), "char") == "4")
    ck("one battle joined by both games", _f(A.get("B1"), "parts") == "2" and _f(B.get("B1"), "parts") == "2")
    ck("the spell's text waits for Kris's Z (the dialogue lead) in the host's game", "ICESHOCK" in (A.get("BT") or ""))
    acts = [_f(x.get("B3"), "act") for x in (A, B)]
    ck("Kris FIGHT, Noelle MAGIC - the same in both games", acts[0] is not None and acts[0] == acts[1] and acts[0].split(",")[:2] == ["1", "2"])
    tps = [_f(x.get("B3"), "tp") for x in (A, B)]
    ck("the spell's TP was spent once, same TP in both games", tps[0] is not None and tps[0] == tps[1] and float(tps[0]) < 250)
    m1, m4 = [_f(x.get("B1"), "mhp") for x in (A, B)], [_f(x.get("B4"), "mhp") for x in (A, B)]
    ck("same enemy HP after FIGHT + IceShock, lower than before", m4[0] is not None and m4[0] == m4[1] and m4[0] != m1[0])
    hps = [_f(x.get("B4"), "hp") for x in (A, B)]
    ck("same party HP in both games", hps[0] is not None and hps[0] == hps[1])
    ck("no game errors", "ERROR in" not in ta + tb)


CHECKS_EQUIP["battle_noelle"] = _check_battle_noelle


def _check_story_lobby_chase(ck, A, B, C, ta, tb, tc):
    wa, wb = _f(A.get("L3"), "wtext"), _f(B.get("L3"), "wtext")
    ck("both games in the school lobby", _f(A.get("L0"), "room") == "room_schoollobby" and _f(B.get("L0"), "room") == "room_schoollobby")
    ck("the chase began in both games", _f(A.get("L1"), "room") is not None and B.get("L1") is not None)
    ck("the host's Kris ran: the running branch in the host's game", wa is not None and "you_walk_pretty" in wa)
    ck("the guest's copy took the same branch (it read Kris's running, not its own standing player)", wb is not None and "you_walk_pretty" in wb)
    ck("no 'showing another text' in the guest's game", "is showing another text" not in tb)


CHECKS_EQUIP["story_lobby_chase"] = _check_story_lobby_chase


def _check_battle_yellow(ck, A, B, C, ta, tb, tc):
    ck("one battle joined by both games", _f(A.get("B1"), "parts") == "2" and _f(B.get("B1"), "parts") == "2")
    ya, yb = (_f(A.get("Y2"), "yshot") or "0/0").split("/"), (_f(B.get("Y2"), "yshot") or "0/0").split("/")
    ck("both players shot with their own yellow SOUL", int(ya[0]) > 0 and int(yb[0]) > 0)
    ck("every shot of the guest ran in the host's game", int(ya[1]) == int(yb[0]))
    ck("every shot of the host ran in the guest's game", int(yb[1]) == int(ya[0]))
    ck("the battle went on (turn 2 in both games)", _f(A.get("Y2"), "turn") == "2" and _f(B.get("Y2"), "turn") == "2")
    ck("no game errors", "ERROR in" not in ta + tb)


CHECKS_EQUIP["battle_yellow"] = _check_battle_yellow
CHECKS_EQUIP["puzzle_ch2_keyboard"] = _check_puzzle_ch2_keyboard


def _check_follow(ck, A, B, C, ta, tb, tc, kris="A"):
    K, O = (A, B) if kris == "A" else (B, A)          # Kris's game, the other game
    kpid = "P1" if kris == "A" else "P2"
    for tag in ("F1", "F2"):
        k, o = K.get(tag), O.get(tag)
        ck(f"{tag}: the other game follows the Kris puppet (lead={kpid})", _f(o, "lead") == kpid)
        ck(f"{tag}: Kris's own game leads by itself", _f(k, "lead") == "self")
        ral_o = _xy(o, "fol[3]")
        kris_o = _xy(o, f"remote[{kpid}]")
        me_o = _xy(o, "me")
        ck(f"{tag}: in the other game Ralsei trails Kris (within 120 px) - not that game's own player",
           _dist(ral_o, kris_o) < 120 and _dist(ral_o, kris_o) < _dist(ral_o, me_o))
        ral_k = _xy(k, "fol[3]")
        ck(f"{tag}: in Kris's game Ralsei trails Kris (within 120 px)", _dist(ral_k, _xy(k, "me")) < 120)
        ck(f"{tag}: Ralsei shown, Susie's follower hidden in both games", _f(k, "followers") == "1v/1h" and _f(o, "followers") == "1v/1h")
    ck("Kris actually walked away from the other player", _dist(_xy(O.get("F1"), "me"), _xy(O.get("F1"), f"remote[{kpid}]")) > 60)


def _check_standin(ck, A, B, C, ta, tb, tc):
    ck("host: Susie's stand-in hidden while Susie's player is here, Ralsei's shown",
       "sin[2]=h" in (A.get("N1") or "") and "sin[3]=v" in (A.get("N1") or ""))
    ck("guest (Susie's player): Susie's stand-in hidden, Ralsei's shown",
       "sin[2]=h" in (B.get("N1") or "") and "sin[3]=v" in (B.get("N1") or ""))
    ck("host: Susie's stand-in shown again after Susie's player left", "sin[2]=v" in (A.get("N2") or ""))


CHECKS = {
    "follow_kris": _check_follow,
    "follow_kris_guest": lambda *a: _check_follow(*a, kris="B"),
    "standin_npc": _check_standin,
}
CHECKS.update(CHECKS_EQUIP)
