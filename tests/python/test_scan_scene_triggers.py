"""Unit tests of tools/scan_scene_triggers.py (roadmap 4's systematic pass over scene triggers).
python -m unittest discover tests/python"""
import os, sys, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import scan_scene_triggers as sst  # noqa: E402


class ScanTests(unittest.TestCase):
    def test_room_entry_scene(self):
        self.assertTrue(sst.scan_create("con = 1;\nglobal.interact = 1;\nalarm[4] = 60;"))
        self.assertFalse(sst.scan_create("con = 1;\nif (global.interact == 1) x = 2;"))

    def test_position_trigger_named_and_numeric(self):
        named = "if (con == 1 && obj_mainchara.x >= 1060 && global.interact == 0)\n{\n    global.interact = 1;\n}"
        numeric = "if (30.y > 900)\n{\n    con = 2;\n    global.interact = 1;\n}"
        self.assertEqual([c for _, c in sst.scan_step(named)], ["con == 1 && obj_mainchara.x >= 1060 && global.interact == 0"])
        self.assertEqual(len(sst.scan_step(numeric)), 1)

    def test_position_read_without_taking_control_is_not_a_trigger(self):
        self.assertEqual(sst.scan_step("if (obj_mainchara.x > 10)\n{\n    image_index = 1;\n}"), [])

    def test_the_playtest_scene_is_found(self):
        # chapter 1's castle-front Lancer scene (playtest 2026-11-20 evening) takes control in its Create
        if not os.path.isdir(os.path.join(sst.DUMP, "ch1_orig")):
            self.skipTest("decompiled chapter 1 not present")
        entry, pos = sst.scan_chapter(1)
        self.assertIn("obj_darkcastle_event", entry)
        self.assertTrue(any(e.startswith("obj_lancerchaseevent") for e, _, _ in pos))


if __name__ == "__main__":
    unittest.main()
