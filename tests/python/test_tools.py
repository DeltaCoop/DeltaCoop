"""Unit tests of the Python test tools and packaging safeguards (headless; nothing is started,
patched, installed or deleted).   python -m unittest discover tests/python"""
import os, re, sys, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import coop_test, run_tests, run_gml_unit, build_package  # noqa: E402

GML_TEST = os.path.join(ROOT, "src", "game", "common", "gml_GlobalScript_scr_mp_test.gml")
GML_LOBBY = os.path.join(ROOT, "src", "game", "launcher", "gml_GlobalScript_scr_mpl.gml")


def driver_words():
    """Command and until-condition names the in-game test drivers understand."""
    src = open(GML_TEST, encoding="utf-8").read()
    body = src[src.index("function mp_test_step()"):]
    game = set(re.findall(r'case\s+"([a-z_0-9]+)"\s*:', body))
    lsrc = open(GML_LOBBY, encoding="utf-8").read()
    lb = lsrc[lsrc.index("function mpl_test_step()"):lsrc.index("function mpl_friend_rows")]
    lobby = set(re.findall(r'case\s+"([a-z_0-9]+)"\s*:', lb)) | set(re.findall(r'c\[1\]\s*==\s*"([a-z_0-9]+)"', lb))
    return game, lobby


class ScenarioTableTests(unittest.TestCase):
    """The scenario scripts are only checked when a 1-3 minute game run reaches them: catch typos here."""

    def test_every_scenario_is_well_formed(self):
        for name, sc in coop_test.SCENARIOS.items():
            with self.subTest(scenario=name):
                self.assertGreater(sc.get("seconds", 0), 0, "a run time")
                players = sc.get("players", ["A", "B"])
                for tag in players: self.assertIsInstance(sc.get(tag), str, f"a script for {tag}")
                if sc.get("launcher"):
                    for tag in players: self.assertIsInstance(sc.get("L" + tag), str, f"a lobby script for {tag}")

    def test_every_command_exists_in_the_game_test_driver(self):
        game, lobby = driver_words()
        self.assertIn("press", game); self.assertIn("linked", lobby)
        for name, sc in coop_test.SCENARIOS.items():
            for key, script in sc.items():
                if not (isinstance(script, str) and re.fullmatch(r"L?[ABC]", key)): continue
                words = lobby if key.startswith("L") else game
                for cmd in script.replace("{ENC}", "4").split(";"):
                    parts = cmd.split(":")
                    with self.subTest(scenario=name, script=key, command=cmd):
                        self.assertIn(parts[0], words | {"until"}, "unknown command")
                        if parts[0] == "until": self.assertIn(parts[1], words, "unknown until-condition")

    def test_runner_lists_name_real_scenarios(self):
        for n in run_tests.FIXES:
            self.assertIn(n, coop_test.SCENARIOS, n)
        from coop_scenarios import SCENARIO_CHECKS
        for n in SCENARIO_CHECKS:
            self.assertIn(n, coop_test.SCENARIOS, f"checks for a scenario that does not exist: {n}")

    def test_full_suite_runs_chapter_scenarios_in_their_chapters(self):
        """2026-11-19: --suite full ran smoke/deep/battle_nosession (chapter 2-5 scenarios) in chapter 1."""
        import io, contextlib
        src = open(os.path.join(ROOT, "tools", "run_tests.py"), encoding="utf-8").read()
        self.assertIn('get("chapters")', src)
        for name, sc in coop_test.SCENARIOS.items():
            chs = sc.get("chapters")
            if chs: self.assertNotIn(1, chs, name)
        for n in ("smoke", "deep", "battle_nosession"):
            self.assertIn("chapters", coop_test.SCENARIOS[n], f"{n} is a chapter 2-5 scenario")

    def test_also_chapters_expand_in_the_full_suite(self):
        """0.10: lobby_newgame runs in chapter 1 and, with also_chapters, in chapters 2-5 too."""
        src = open(os.path.join(ROOT, "tools", "run_tests.py"), encoding="utf-8").read()
        self.assertIn('get("also_chapters")', src)
        sc = coop_test.SCENARIOS["lobby_newgame"]
        self.assertNotIn("chapters", sc)
        self.assertEqual(sc["also_chapters"], [2, 3, 4, 5])

    def test_categories(self):
        self.assertEqual(run_tests.category("vote2_lossy"), "simulated")
        self.assertEqual(run_tests.category("battle_harsh"), "simulated")
        self.assertEqual(run_tests.category("host_lost"), "simulated")
        self.assertEqual(run_tests.category("dustpile"), "game")


class LogParsingTests(unittest.TestCase):
    def test_fps_from_tick_lines(self):
        log = "\n".join(f"{1000 + i * 2000} DUMP tick room=x" for i in range(10))
        self.assertEqual(coop_test.fps_of(log), 30.0, "60 frames every 2 s = 30 fps")
        self.assertIsNone(coop_test.fps_of("no ticks"))
        uneven = "1000 DUMP tick\n3000 DUMP tick\n9000 DUMP tick\n11000 DUMP tick"
        self.assertEqual(coop_test.fps_of(uneven), 30.0, "the median ignores one long pause")

    def test_script_position(self):
        log = "100 TEST wait:30\n200 TEST until:dlg\n5200 something else"
        self.assertEqual(coop_test.script_position(log), ("until:dlg", 5))
        self.assertEqual(coop_test.script_position(""), (None, 0))

    def test_dumps_and_fields(self):
        import tempfile
        with tempfile.NamedTemporaryFile("w", delete=False, suffix=".log") as f:
            f.write("1 DUMP H1 room=room_a gold=5 plot=10\n2 other line\n3 DUMP H2 room=room_b\n")
        try:
            d, text = coop_test.dumps(f.name)
            self.assertEqual(set(d), {"H1", "H2"})
            self.assertEqual(coop_test.field(d["H1"], "gold"), "5")
            self.assertEqual(coop_test.field(d["H1"], "room"), "room_a")
            self.assertIsNone(coop_test.field(d["H2"], "gold"))
            self.assertIsNone(coop_test.field(None, "gold"))
            self.assertIn("other line", text)
        finally:
            os.remove(f.name)
        self.assertEqual(coop_test.dumps(os.path.join(ROOT, "no_such.log")), ({}, ""))

    def test_gml_unit_result_lines(self):
        log = ("123 UNIT PASS core: a\n124 UNIT FAIL core: b (got 1, want 2)\nUNIT ERROR x: boom\n"
               "125 [DeltaCoop] unrelated\n126 UNIT SUMMARY suites=2 pass=1 fail=1 errors=1\n")
        r = run_gml_unit.parse_unit(log)
        self.assertEqual(r["pass"], ["core: a"])
        self.assertEqual(r["fail"], ["core: b (got 1, want 2)"])
        self.assertEqual(r["error"], ["x: boom"])
        self.assertEqual(r["summary"], "suites=2 pass=1 fail=1 errors=1")
        self.assertIsNone(run_gml_unit.parse_unit("no summary")["summary"])

    def test_fixtures_are_passed_compact_and_complete(self):
        import json
        fx = json.loads(run_gml_unit.fixtures_env())
        self.assertNotIn("_about", fx)
        for k in ("lobby", "friends", "gamemsg_in", "config", "gamemsg_out", "pick"):
            self.assertIn("hex", fx[k], k)
            self.assertRegex(fx[k]["hex"], r"^[0-9a-f]+$", k)


class ProcessSafetyTests(unittest.TestCase):
    """Only test copies and this repo's sidecar may ever be stopped (never the player's own game)."""

    def test_only_test_copies_count_as_test_processes(self):
        dev = coop_test.DEV
        self.assertTrue(coop_test.is_test_exe(os.path.join(dev, "A", "DELTARUNE.exe")))
        self.assertTrue(coop_test.is_test_exe(os.path.join(dev, "U", "DELTARUNE.exe")))
        self.assertTrue(coop_test.is_test_exe(coop_test.SIDECAR))
        self.assertFalse(coop_test.is_test_exe(r"C:\Program Files (x86)\Steam\steamapps\common\DELTARUNE\DELTARUNE.exe"), "the real game")
        self.assertFalse(coop_test.is_test_exe(os.path.join(os.environ["LOCALAPPDATA"], "DeltaCoop", "sidecar", "DeltaCoopSidecar.exe")), "an installed sidecar")
        self.assertFalse(coop_test.is_test_exe(dev + "_other\\DELTARUNE.exe"), "a folder that only starts with the same name")
        self.assertFalse(coop_test.is_test_exe(""))
        self.assertFalse(coop_test.is_test_exe(None))

    def test_stop_command_is_path_filtered(self):
        import inspect
        src = inspect.getsource(coop_test.stop_test_processes)
        self.assertIn("Where-Object", src)
        self.assertNotIn("taskkill", src)
        for f in os.listdir(os.path.join(ROOT, "tools")):
            if not f.endswith(".py"): continue
            text = open(os.path.join(ROOT, "tools", f), encoding="utf-8").read()
            self.assertNotRegex(text, r"""taskkill["',\s]+(/F["',\s]+)?/IM""", f"{f}: kills by image name (would close the player's own game or sidecar)")

    def test_gml_unit_runs_use_their_own_copy_and_port(self):
        self.assertEqual(run_gml_unit.TAG, "U")
        self.assertNotIn(run_gml_unit.PORT, (27060, 27061, 27062), "not a port a real sidecar or scenario test uses")

    def test_scenario_ports_avoid_an_installed_sidecar(self):
        """2026-11-20: a player's own sidecar (game port 27060) was running; the test host's sidecar could
        not bind 27060 and the test game talked to the player's real sidecar. Test ports must differ."""
        for n in range(3):
            self.assertNotEqual(coop_test.GAME_PORT_BASE + n, 27060, "the installed sidecar's game port")
        src = open(os.path.join(ROOT, "tools", "coop_test.py"), encoding="utf-8").read()
        self.assertIn("port_free(", src[src.index("def main"):], "busy test ports stop the run")
        self.assertIn("exited at start", src, "a test sidecar that dies at start stops the run")

    def test_port_check(self):
        import socket
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.bind(("127.0.0.1", 0))
        try:
            self.assertFalse(coop_test.port_free(s.getsockname()[1]), "a bound port is busy")
        finally:
            s.close()


class GeneratedHooksTests(unittest.TestCase):
    def test_aim_hooks_are_generated_and_current(self):
        """aim.hooks is generated from the decompiled chapters (tools/gen_aim_hooks.py); never hand-edited."""
        import gen_aim_hooks
        text = open(gen_aim_hooks.OUT, encoding="utf-8").read()
        self.assertTrue(text.startswith(";; GENERATED by tools/gen_aim_hooks.py"))
        self.assertNotIn("[regex", text.replace("[optional regex", ""), "every aim hook is optional")
        import re as _re
        self.assertRegex("point_direction(x, y, obj_heart.x + 8, obj_heart.y + 8)", gen_aim_hooks.FIND)
        self.assertRegex("move_towards_point(obj_heart.x, obj_heart.y, 4)", gen_aim_hooks.FIND)
        self.assertIsNone(_re.search(gen_aim_hooks.FIND, "if (obj_heart.x > 300) x = obj_heart.x;"), "not other heart reads")
        self.assertIsNone(_re.search(gen_aim_hooks.FIND, "point_direction(x, y, obj_heartbullet.x, obj_heartbullet.y)"))
        if not all(os.path.isdir(os.path.join(ROOT, "research_dump", d)) for d in gen_aim_hooks.DUMPS.values()):
            self.skipTest("decompiled chapters not present (research_dump)")
        self.assertEqual(text, gen_aim_hooks.render()[0], "aim.hooks is out of date: run tools/gen_aim_hooks.py")


class PackagingTests(unittest.TestCase):
    def test_default_output_is_not_the_release_folder(self):
        self.assertNotEqual(os.path.normcase(build_package.BASE), os.path.normcase(build_package.RELEASE_DIR))

    def test_game_files_are_detected(self):
        bad = ["DeltaCoop/data.win", "DeltaCoop/x/chapter1_windows/data.win", "DeltaCoop/mus/a.ogg", "DeltaCoop/snd.wav", "DeltaCoop/DELTARUNE.exe",
               "DeltaCoop/audiogroup1.dat", "DeltaCoop/lang/en.json", "DeltaCoop/options.ini", "DeltaCoop/filech1_0", "DeltaCoop/p.xdelta", "DeltaCoop/dr.ini"]
        good = ["DeltaCoop/sidecar/DeltaCoopSidecar.exe", "DeltaCoop/mod/common/gml_GlobalScript_scr_mp_core.gml", "DeltaCoop/README.txt",
                "DeltaCoop/patcher/umt/UndertaleModLib.dll", "DeltaCoop/language_notes.txt"]
        self.assertEqual(build_package.game_files(bad), bad)
        self.assertEqual(build_package.game_files(good), [])

    def test_unit_tests_never_ship(self):
        src = open(os.path.join(ROOT, "tools", "build_package.py"), encoding="utf-8").read()
        self.assertIn('os.path.join(ROOT, "src", "game")', src, "the package takes the mod from src/game")
        self.assertNotIn("tests", re.findall(r'copytree\(([^)]*)\)', src)[0] if re.findall(r'copytree\(([^)]*)\)', src) else "")
        for base, _, files in os.walk(os.path.join(ROOT, "src", "game")):
            for f in files:
                self.assertNotIn("_unit", f, "GML unit tests live in tests/gml, never in src/game")


if __name__ == "__main__":
    unittest.main()
