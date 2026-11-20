"""Unit tests of tools/gml_lint.py: every rule finds its mistake in a small synthetic mod, and the real
mod (src/game, plus the GML unit tests in tests/gml) is clean.   python -m unittest discover tests/python"""
import os, shutil, sys, tempfile, unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import gml_lint  # noqa: E402

DISPATCH = """
function mp_on_msg(from, type, buf, size)
{
    switch (type)
    {
        case 1: mp_a(from, buf); break;
        case 2: mp_a(from, buf); break;
    }
}
function mp_a(from, buf) { var v = buffer_read(buf, buffer_u8); return v; }
"""


class MiniMod:
    """A throwaway mod root with common/ and launcher/ folders."""
    def __init__(self, common, launcher="", hooks=None, objects="", extra_files=None):
        self.dir = tempfile.mkdtemp(prefix="gml_lint_test_")
        os.makedirs(os.path.join(self.dir, "common")); os.makedirs(os.path.join(self.dir, "launcher"))
        open(os.path.join(self.dir, "common", "gml_GlobalScript_scr_t.gml"), "w").write(DISPATCH + common)
        open(os.path.join(self.dir, "launcher", "gml_GlobalScript_scr_l.gml"), "w").write(
            "function mpl_on_data(buf) { var op = buffer_read(buf, buffer_u8); if (op == 0x85) exit; if (op != 0x84) exit; }\n" + launcher)
        if hooks is not None: open(os.path.join(self.dir, "common", "common.hooks"), "w").write(hooks)
        open(os.path.join(self.dir, "common", "objects.txt"), "w").write(objects)
        for name, text in (extra_files or {}).items(): open(os.path.join(self.dir, "common", name), "w").write(text)

    def kinds(self):
        return [k for k, *_ in gml_lint.lint(self.dir) if k != "link-ops"]

    def findings(self):
        return gml_lint.lint(self.dir)

    def close(self): shutil.rmtree(self.dir, ignore_errors=True)


class RuleTests(unittest.TestCase):
    def lint(self, *a, **k):
        m = MiniMod(*a, **k)
        self.addCleanup(m.close)
        return m

    def test_clean_mini_mod(self):
        self.assertEqual(self.lint("").kinds(), [])

    def test_undefined_function(self):
        m = self.lint("function mp_b() { mp_typo_here(1); }")
        self.assertIn("undefined", m.kinds())

    def test_calls_in_comments_and_strings_do_not_count(self):
        m = self.lint('function mp_b() { // mp_nope(1)\n var s = "mp_nope2()"; /* mp_nope3() */ }')
        self.assertEqual(m.kinds(), [])

    def test_duplicate_definition(self):
        m = self.lint("function mp_b() {}", extra_files={"gml_GlobalScript_scr_u.gml": "function mp_b() {}"})
        self.assertIn("duplicate", m.kinds())

    def test_read_order_in_array_literal_and_call_arguments(self):
        m = self.lint("function mp_b(b) { var a = [buffer_read(b, buffer_u8), buffer_read(b, buffer_u8)]; }")
        self.assertIn("read-order", m.kinds())
        m = self.lint("function mp_b(b) { mp_a(buffer_read(b, buffer_u8), mp_r_val(b)); }\nfunction mp_r_val(b) { return 0; }")
        self.assertIn("read-order", m.kinds())

    def test_one_read_per_statement_is_fine(self):
        m = self.lint("function mp_b(b) { var p = buffer_read(b, buffer_u8); var q = buffer_read(b, buffer_u8); for (var i = 0; i < 2; i++) { var r = buffer_read(b, buffer_u8); } }")
        self.assertEqual(m.kinds(), [])

    def test_builtin_local_names(self):
        self.assertIn("local-name", self.lint("function mp_b() { var x = 1; }").kinds())
        self.assertIn("local-name", self.lint("function mp_b() { var a = 1, id = 2; }").kinds())
        self.assertIn("local-name", self.lint("function mp_b(other) { }").kinds())
        self.assertEqual(self.lint("function mp_b(pid, x, y) { var px = x; }").kinds(), [], "x/y parameters shadow correctly")

    def test_accessors(self):
        self.assertIn("accessor", self.lint("function mp_b(m) { var v = m[? \"k\"]; }").kinds())
        self.assertIn("accessor", self.lint("function mp_b(a) { a[@ 0] = 1; }").kinds())

    def test_indexing_a_calls_result(self):
        """0.10: f(x)[0] does not compile with the patcher ("Invalid expression on accessor")."""
        m = self.lint("function mp_b(a) { var v = mp_c(a)[0]; }\nfunction mp_c(a) { return [a]; }")
        self.assertIn("accessor", m.kinds())
        m = self.lint("function mp_b(a) { var r = mp_c(a); var v = r[0]; }\nfunction mp_c(a) { return [a]; }")
        self.assertEqual(m.kinds(), [])

    def test_message_without_dispatch_case(self):
        m = self.lint("function mp_b() { var b = mp_msg_begin(99); }\nfunction mp_msg_begin(t) { return 0; }")
        self.assertIn("msg-dispatch", m.kinds())
        m = self.lint("function mp_b() { var b = mp_msg_begin(2); }\nfunction mp_msg_begin(t) { return 0; }")
        self.assertEqual(m.kinds(), [])

    def test_duplicate_dispatch_case(self):
        global DISPATCH
        old = DISPATCH
        DISPATCH = DISPATCH.replace("case 2:", "case 1:")
        try: self.assertIn("msg-dispatch", self.lint("").kinds())
        finally: DISPATCH = old

    def test_hooks(self):
        self.assertIn("hooks", self.lint("", hooks="[append gml_X]\nmp_b();\n").kinds(), "missing [end]")
        self.assertIn("hooks", self.lint("", hooks="[frobnicate gml_X]\n[end]\n").kinds(), "unknown directive")
        self.assertIn("hooks", self.lint("", hooks="[replace gml_X]\nfoo\n[end]\n").kinds(), "replace without [with]")
        self.assertIn("hooks", self.lint("", hooks="[append gml_X]\nmp_missing();\n[end]\n").kinds(), "hook calls an undefined function")
        ok = self.lint("function mp_g() { try { } catch (e) { } }", hooks=";; c\n[chapters 1 2]\n[optional append gml_X]\nmp_g();\n[end]\n[chapters all]\n")
        self.assertEqual(ok.kinds(), [])

    def test_hook_guard(self):
        m = self.lint("function mp_risky() { var a = 1; }", hooks="[append gml_X]\nmp_risky();\n[end]\n")
        self.assertIn("hook-guard", m.kinds())
        m = self.lint("function mp_risky() { var a = 1; }", hooks="[append gml_X]\ntry { mp_risky(); } catch (e) { }\n[end]\n")
        self.assertEqual(m.kinds(), [], "guarded in the hook itself")
        m = self.lint("function mp_active() { return false; }", hooks="[append gml_X]\nif (mp_active()) x = 1;\n[end]\n")
        self.assertEqual(m.kinds(), [], "a pure query needs no guard")

    def test_object_events_need_a_declaration(self):
        m = self.lint("", extra_files={"gml_Object_obj_mp_thing_Step_0.gml": "x = 1;"})
        self.assertIn("objects", m.kinds())
        m = self.lint("", objects="obj_mp_thing persistent=0\n", extra_files={"gml_Object_obj_mp_thing_Step_0.gml": "x = 1;"})
        self.assertEqual(m.kinds(), [])

    def test_link_ops_against_the_real_bridge(self):
        read, sent = gml_lint.bridge_ops()
        self.assertIn(0x09, read, "config is read by GameBridge.Pump")
        self.assertIn(0x85, sent, "friends are sent by the sidecar")
        m = self.lint("function mp_b() { mp_link_cmd(0x7E); }\nfunction mp_link_cmd(o) { }")
        self.assertTrue(any(k == "link-ops" and "0x7E" in msg for k, f, l, msg in m.findings()), "an op the sidecar does not read")
        self.assertTrue(any(k == "link-ops" and "0x81" in msg for k, f, l, msg in m.findings()), "an op the sidecar sends that the chapter ignores")


class RealModTests(unittest.TestCase):
    def test_src_game_is_clean(self):
        found = gml_lint.lint(os.path.join(ROOT, "src", "game"))
        self.assertEqual(found, [], "\n".join(f"{k} {f}:{l} {m}" for k, f, l, m in found))

    def test_with_the_gml_unit_tests_is_clean(self):
        found = gml_lint.lint(os.path.join(ROOT, "src", "game"), [os.path.join(ROOT, "tests", "gml")])
        self.assertEqual(found, [], "\n".join(f"{k} {f}:{l} {m}" for k, f, l, m in found))

    def test_strip_keeps_positions(self):
        src = 'a("x;y") // c\nb /* d\ne */ f'
        out = gml_lint.strip_comments_and_strings(src)
        self.assertEqual(len(out), len(src))
        self.assertEqual(out.count("\n"), src.count("\n"))
        self.assertNotIn(";", out)


if __name__ == "__main__":
    unittest.main()
