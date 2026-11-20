"""Static checks of DeltaCoop's GML (headless: no game, no window).

    python tools/gml_lint.py [--root src/game] [--quiet]

The patcher's compiler accepts things that only fail - or silently misbehave - at run time. This finds:
  undefined     a call to an mp_/mpl_/MP_ function that no file defines (GML would read it as a
                variable and stop the game when the line runs)
  duplicate     a function defined twice in one compile unit (chapters: common/, chapter select: launcher/)
  read-order    two buffer reads in one statement: GML evaluates array items and call arguments
                right to left, so [buffer_read(b), buffer_read(b)] reads the fields in reverse
  local-name    a local named like a built-in (id, x, y, other, self, all, global, noone ...), or a
                parameter named id / other / self / all / global / noone
  accessor      [? [@ [| [# [$ accessors (not accepted by the patcher's compiler)
  msg-dispatch  a game message type that is sent but has no case in mp_on_msg, or a duplicate case
  link-ops      a local-protocol op the game sends that the sidecar does not read, or one the sidecar
                sends that the game does not handle (src/sidecar/GameLink/GameBridge.cs)
  hooks         a malformed .hooks file, or a hook calling a DeltaCoop function that does not exist
  hook-guard    a hook calling a DeltaCoop function that can fail without the try/catch wrapper
                (the game's own code must never stop because of DeltaCoop)
  objects       an object event file for an object not declared in objects.txt
Exit code 0 when nothing is found.
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

BUILTIN_LOCALS = {"id", "x", "y", "other", "self", "all", "global", "noone", "room", "depth", "visible", "speed", "direction"}
# parameters shadow built-ins correctly (mp_pst_position(pid, x, y, rm) is unit-tested); these never do
BUILTIN_PARAMS = {"id", "other", "self", "all", "global", "noone"}
# hook calls that need no try/catch wrapper: pure queries that cannot fail
HOOK_SAFE = {"mp_active", "mp_error"}


def strip_comments_and_strings(src):
    """Replace comments and string contents by spaces (keeps line numbers and positions)."""
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i); j = n if j < 0 else j
            out.append(" " * (j - i)); i = j; continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2); j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", src[i:j])); i = j; continue
        if c == '"':
            j = i + 1
            while j < n and src[j] != '"' and src[j] != "\n":
                j += 2 if src[j] == "\\" else 1
            out.append('"' + " " * (min(j, n) - i - 1) + ('"' if j < n else "")); i = j + 1; continue
        out.append(c); i += 1
    return "".join(out)


def line_of(src, pos):
    return src.count("\n", 0, pos) + 1


def gml_files(d):
    out = []
    for base, _, files in os.walk(d):
        for f in sorted(files):
            if f.endswith(".gml"): out.append(os.path.join(base, f))
    return out


def defined_functions(code):
    return [(m.group(1), m.start()) for m in re.finditer(r"^\s*function\s+([A-Za-z_]\w*)\s*\(", code, re.M)]


def statements(code):
    """(start, text) of each statement-ish piece: split at ; { } outside parentheses (keeps for(;;) together)."""
    out, depth, start = [], 0, 0
    for i, c in enumerate(code):
        if c == "(": depth += 1
        elif c == ")": depth = max(0, depth - 1)
        elif c in ";{}" and depth == 0:
            out.append((start, code[start:i])); start = i + 1
    out.append((start, code[start:]))
    return out


READERS = r"\b(buffer_read|mp_r_val|mp_door_read)\s*\("


def check_unit(name, files, extra_defined=(), extra_calls=()):
    """One compile unit (all GML of the launcher, or of a chapter). Returns findings."""
    found = []
    defs = {}
    codes = {}
    for f in files:
        raw = open(f, encoding="utf-8").read()
        code = strip_comments_and_strings(raw)
        codes[f] = code
        for fn, pos in defined_functions(code):
            if fn in defs: found.append(("duplicate", f, line_of(code, pos), f"{fn} is also defined in {os.path.basename(defs[fn][0])}:{defs[fn][1]}"))
            else: defs[fn] = (f, line_of(code, pos))
    known = set(defs) | set(extra_defined)
    for f, code in codes.items():
        for m in re.finditer(r"(?<![\w.])((?:mp|mpl|MP)_\w+)\s*\(", code):
            fn = m.group(1)
            before = code[max(0, m.start() - 12):m.start()]
            if re.search(r"function\s+$", before): continue
            if fn not in known: found.append(("undefined", f, line_of(code, m.start()), f"{fn}() is not defined in {name}"))
        for start, st in statements(code):
            if len(re.findall(READERS, st)) >= 2 and "for" not in st[:8]:
                found.append(("read-order", f, line_of(code, start + len(st) - len(st.lstrip())),
                              "two buffer reads in one statement (GML evaluates them right to left): " + " ".join(st.split())[:90]))
        for m in re.finditer(r"\bvar\s+([^;]+)", code):
            for part in re.split(r",(?![^(\[]*[)\]])", m.group(1)):
                v = part.split("=")[0].strip()
                if v in BUILTIN_LOCALS: found.append(("local-name", f, line_of(code, m.start()), f"local variable named '{v}' (a built-in)"))
        for m in re.finditer(r"^\s*function\s+\w+\s*\(([^)]*)\)", code, re.M):
            for p in m.group(1).split(","):
                v = p.split("=")[0].strip()
                if v in BUILTIN_PARAMS: found.append(("local-name", f, line_of(code, m.start()), f"parameter named '{v}' (a built-in)"))
        # a call's result indexed directly - f(x)[0] - is not accepted by the patcher's compiler ("Invalid
        # expression on accessor"); assign it to a variable first
        for m in re.finditer(r"\b\w+\([^()\n]*\)\[", code):
            found.append(("accessor", f, line_of(code, m.start()), "indexing a call's result: " + m.group(0)[:60] + " (assign it to a variable first)"))
        for m in re.finditer(r"\[\s*[?@|#$]", code):
            found.append(("accessor", f, line_of(code, m.start()), "accessor syntax " + m.group(0).replace(" ", "") + " is not accepted by the patcher's compiler"))
    for fn in extra_calls:
        if fn not in known: found.append(("undefined", name, 0, f"{fn}() is called by a hook but not defined"))
    return found, defs, codes


def check_hooks(path, defs, codes):
    found = []
    lines = open(path, encoding="utf-8").read().splitlines()
    calls = []
    i = 0
    while i < len(lines):
        t = lines[i].strip()
        if not t or t.startswith(";;"): i += 1; continue
        if not (t.startswith("[") and t.endswith("]")):
            found.append(("hooks", path, i + 1, f"expected a [directive], got '{t[:60]}'")); i += 1; continue
        d = t[1:-1]
        if d.startswith("chapters"):
            if not all(x == "all" or x.isdigit() for x in d.split()[1:]): found.append(("hooks", path, i + 1, "bad [chapters] list"))
            i += 1; continue
        kind = d[9:].split(" ", 1)[0] if d.startswith("optional ") else d.split(" ", 1)[0]
        if kind not in ("append", "prepend", "replace", "regex"): found.append(("hooks", path, i + 1, f"unknown directive '{kind}'"))
        start, j, closed = i + 1, i + 1, False
        body = []
        while j < len(lines):
            if lines[j].strip() == "[end]": closed = True; break
            body.append((j + 1, lines[j])); j += 1
        if not closed: found.append(("hooks", path, i + 1, f"block [{d}] has no [end]"))
        # code that runs inside the game's own code: the replacement / appended part
        part = body
        if kind in ("replace", "regex"):
            w = [k for k, (_, l) in enumerate(body) if l.strip() == "[with]"]
            if not w: found.append(("hooks", path, i + 1, f"block [{d}] has no [with]")); part = []
            else: part = body[w[0] + 1:]
        text = "\n".join(l for _, l in part)
        for m in re.finditer(r"(?<![\w.])((?:mp|mpl)_\w+)\s*\(", strip_comments_and_strings(text)):
            calls.append((m.group(1), part[0][0] if part else start, "try" in text))
        i = j + 1
    for fn, ln, guarded in calls:
        if fn not in defs: found.append(("hooks", path, ln, f"hook calls {fn}() which is not defined")); continue
        if fn in HOOK_SAFE or guarded: continue
        f, dl = defs[fn]
        body = codes[f].split("\n")[dl - 1:]
        end = next((k for k, l in enumerate(body[1:], 1) if l.startswith("}")), len(body))
        if "try" not in "\n".join(body[:end + 1]):
            found.append(("hook-guard", path, ln, f"hook calls {fn}() which has no try/catch (a DeltaCoop error would stop the game's code)"))
    return found, [c[0] for c in calls]


def check_messages(codes):
    found = []
    allcode = "\n".join(codes.values())
    disp = re.search(r"function\s+mp_on_msg\s*\([^)]*\)\s*\{(.*?)\n\}", allcode, re.S)
    if not disp: return [("msg-dispatch", "mp_on_msg", 0, "dispatch function not found")]
    cases = [int(c) for c in re.findall(r"case\s+(\d+)\s*:", disp.group(1))]
    for c in set(cases):
        if cases.count(c) > 1: found.append(("msg-dispatch", "mp_on_msg", 0, f"type {c} has {cases.count(c)} cases"))
    for f, code in codes.items():
        for m in re.finditer(r"mp_msg_begin\s*\(\s*(\d+)\s*\)", code):
            if int(m.group(1)) not in cases: found.append(("msg-dispatch", f, line_of(code, m.start()), f"type {m.group(1)} is sent but mp_on_msg has no case for it"))
    return found


def bridge_ops():
    p = os.path.join(ROOT, "src", "sidecar", "GameLink", "GameBridge.cs")
    src = open(p, encoding="utf-8").read()
    ops = {n: int(v, 16) for n, v in re.findall(r"\b([GS][A-Z]\w*)\s*=\s*0x([0-9A-Fa-f]+)", src)}
    pump = src[src.index("public bool Pump()"):src.index("public void SendWelcome")]
    read = {ops[n] for n in re.findall(r"case\s+(G\w+)\s*:", pump) if n in ops}
    read.add(ops.get("GHello", 1))
    sent = {v for n, v in ops.items() if n.startswith("S")}
    return read, sent


def check_link_ops(codes, launcher):
    found = []
    read, sent = bridge_ops()
    for f, code in codes.items():
        for m in re.finditer(r"\b(?:mp_link_begin|mp_link_cmd|mp_link_cmd_u8|mp_link_cmd_str|mpl_begin|mpl_cmd|mpl_cmd_u8|mpl_cmd_str)\s*\(\s*0x([0-9A-Fa-f]+)", code):
            op = int(m.group(1), 16)
            if op not in read: found.append(("link-ops", f, line_of(code, m.start()), f"the game sends op 0x{op:02X} but GameBridge.Pump does not read it"))
    allcode = "\n".join(codes.values())
    handled = {int(h, 16) for h in re.findall(r"(?:case\s+|op\s*[!=]=\s*)0x([0-9A-Fa-f]{2})", allcode)}
    need = {0x84, 0x85} if launcher else sent
    for op in sorted(need - handled):
        found.append(("link-ops", "launcher" if launcher else "chapters", 0, f"the sidecar sends op 0x{op:02X} but the game does not handle it"))
    return found


def check_objects(d):
    found = []
    ot = os.path.join(d, "objects.txt")
    declared = set()
    if os.path.exists(ot):
        for l in open(ot, encoding="utf-8"):
            l = l.strip()
            if l and not l.startswith("#"): declared.add(l.split()[0])
    for f in os.listdir(d):
        m = re.match(r"gml_Object_(\w+?)_(Create|Step|Draw|Other|Alarm|Destroy|CleanUp|Collision|Mouse|KeyPress|Keyboard|KeyRelease|PreCreate)_\d+\.gml$", f)
        if m and m.group(1) not in declared: found.append(("objects", os.path.join(d, f), 0, f"object {m.group(1)} is not declared in objects.txt"))
    return found


def lint(game_root, extra_roots=()):
    found = []
    # chapters: common/ (+ the extra mod roots' common/), chapter select: launcher/
    for unit, sub, launcher in (("chapters", "common", False), ("chapter select", "launcher", True)):
        dirs = [os.path.join(r, sub) for r in (game_root, *extra_roots) if os.path.isdir(os.path.join(r, sub))]
        files = [f for d in dirs for f in gml_files(d)]
        if not files: continue
        f1, defs, codes = check_unit(unit, files)
        found += f1
        for d in dirs:
            for h in sorted(os.listdir(d)):
                if h.endswith(".hooks"):
                    fh, _ = check_hooks(os.path.join(d, h), defs, codes)
                    found += fh
            found += check_objects(d)
        if not launcher: found += check_messages(codes)
        found += check_link_ops({f: c for f, c in codes.items() if f.startswith(os.path.join(game_root, sub))}, launcher)
    return found


def main():
    root = os.path.join(ROOT, sys.argv[sys.argv.index("--root") + 1]) if "--root" in sys.argv else os.path.join(ROOT, "src", "game")
    extra = [os.path.join(ROOT, "tests", "gml")] if "--with-tests" in sys.argv else []
    found = lint(root, extra)
    for kind, f, ln, msg in found:
        print(f"{kind:12} {os.path.relpath(f, ROOT) if os.path.isabs(str(f)) else f}:{ln}  {msg}")
    n_files = sum(len(gml_files(os.path.join(r, s))) for r in [root, *extra] for s in ("common", "launcher") if os.path.isdir(os.path.join(r, s)))
    print(f"gml_lint: {len(found)} finding(s) in {n_files} files")
    return 0 if not found else 1


if __name__ == "__main__":
    sys.exit(main())
