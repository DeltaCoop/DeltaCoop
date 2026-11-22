"""Compile DeltaCoop (and optional extra mods) for the launcher and every chapter, one at a time.

    python tools/validate_all.py [--mods examples/coop_demo]

Reads the original data.win files from the install backups (%LOCALAPPDATA%\\DeltaCoop\\backups,
read-only), writes patched copies to builds/tmp/validate/ and deletes them afterwards. Reports
compile errors, missing hook targets and the patcher's own verify line for each target.
Never touches the game installation, the backups or any save folder.
"""
import glob, os, re, shutil, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATCHER = os.path.join(ROOT, "tools", "patcher", "bin", "Release", "net10.0", "DeltaCoopPatcher.exe")
BACKUPS = os.path.join(os.environ["LOCALAPPDATA"], "DeltaCoop", "backups")
OUT = os.path.join(ROOT, "builds", "tmp", "validate")
TARGETS = [("launcher", "_data.win"), ("chapter1", "_chapter1_windows_data.win"), ("chapter2", "_chapter2_windows_data.win"),
           ("chapter3", "_chapter3_windows_data.win"), ("chapter4", "_chapter4_windows_data.win"), ("chapter5", "_chapter5_windows_data.win")]


def _manifest_backup(suffix):
    """The backup the install manifest lists for this file (the original), or None."""
    man = os.path.join(os.environ["LOCALAPPDATA"], "DeltaCoop", "manifest.json")
    if not os.path.exists(man):
        return None
    import json
    rel = suffix.lstrip("_").replace("_windows_data.win", "_windows\\data.win") if "windows" in suffix else "data.win"
    for f in json.load(open(man, encoding="utf-8-sig"))["files"]:
        b = f["backup"] if os.path.isabs(f["backup"]) else os.path.join(os.environ["LOCALAPPDATA"], "DeltaCoop", f["backup"])
        if f["rel"].replace("/", "\\") == rel and os.path.exists(b):
            return b
    return None


def main():
    extra = []
    if "--mods" in sys.argv: extra = sys.argv[sys.argv.index("--mods") + 1].split(";")
    mods = ";".join([os.path.join(ROOT, "src", "game")] + [os.path.join(ROOT, m) for m in extra])
    os.makedirs(OUT, exist_ok=True)
    failed = 0
    for target, suffix in TARGETS:
        src = [p for p in glob.glob(os.path.join(BACKUPS, "*" + suffix)) if re.match(r"^[0-9A-F]{16}" + re.escape(suffix) + "$", os.path.basename(p))]
        if len(src) > 1:
            # several backups of one file (a later install backed up an already patched file): the manifest names
            # the original - the same choice coop_test.py makes
            m = _manifest_backup(suffix)
            src = [m] if m else src
        if len(src) != 1:
            print(f"{target}: SKIPPED (backup not found)"); failed += 1; continue
        dst = os.path.join(OUT, target + ".win")
        r = subprocess.run([PATCHER, "--in", src[0], "--out", dst, "--mod", mods, "--target", target,
                            "--umt", os.path.join(ROOT, "UndertaleModTool")], capture_output=True, text=True, encoding="utf-8", errors="replace")
        out = r.stdout + r.stderr
        verify = [l for l in out.splitlines() if l.startswith("[verify]")]
        errors = [l for l in out.splitlines() if re.search(r"error|exception|failed", l, re.I) and not l.startswith("[verify] PASS")]
        skipped = sorted(set(l for l in out.splitlines() if l.startswith("[hook] skipped")))
        ok = r.returncode == 0 and verify and "PASS" in verify[-1] and not errors
        print(f"{target}: {'OK' if ok else 'FAILED'}  {verify[-1] if verify else '(no verify line)'}")
        for l in errors[:15]: print("    " + l[:220])
        for l in skipped: print("    (optional) " + l[:200])
        if not ok: failed += 1
        if os.path.exists(dst): os.remove(dst)
    shutil.rmtree(OUT, ignore_errors=True)
    print("ALL OK" if failed == 0 else f"{failed} target(s) failed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
