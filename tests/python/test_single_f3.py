"""Milestone 41 (playtest 2026-11-21): F3 opens ONE overlay. The 0.7 debug HUD (toggled by F3 in mp_ui_step and drawn
under the new overlay) must not come back.   python -m unittest discover tests/python"""
import os, re, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GAME = os.path.join(ROOT, "src", "game")


def game_sources():
    for d, _, files in os.walk(GAME):
        for f in files:
            if f.endswith((".gml", ".hooks")):
                p = os.path.join(d, f)
                yield os.path.relpath(p, ROOT), open(p, encoding="utf-8", errors="replace").read()


class SingleF3(unittest.TestCase):
    def test_only_the_debug_module_reads_f3(self):
        readers = [p for p, s in game_sources() if re.search(r"\bvk_f3\b", s)]
        self.assertEqual([os.path.basename(p) for p in readers], ["gml_GlobalScript_scr_mp_debug.gml"])

    def test_the_old_hud_is_gone(self):
        for p, s in game_sources():
            self.assertNotIn("mp_hud_visible", s, p)
            self.assertIsNone(re.search(r'"plot " \+ string\(global\.plot\) \+ "  out "', s), p)


if __name__ == "__main__":
    unittest.main()
