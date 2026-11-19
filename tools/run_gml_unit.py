"""GML unit tests: DeltaCoop's own GML functions called directly inside the real GameMaker runtime.

    python tools/run_gml_unit.py [--chapter N | --chapters 1,2,3,4,5] [--no-launcher] [--windows minimized|normal] [--out DIR]

NOT headless: GameMaker code only runs in the game, so this starts ONE patched test copy of the game at a
time (builds/dev/U, its own save area %LOCALAPPDATA%/DELTARUNE_coopU, no sidecar, no network session) with
the unit-test mod root tests/gml added (tests/gml is never part of a package). The game runs the suites in
one frame (scr_mp_unit / scr_mpl_unit), writes "UNIT ..." lines to its test log and quits.
The contract fixtures in tests/contracts/local_protocol.json are passed in (DELTACOOP_UNIT_FIX); the C#
tests check the sidecar against the same bytes.

Exit code 0 only if every suite ran and every assertion passed. Only test copies are ever stopped.
"""
import json, os, re, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import coop_test  # noqa: E402
from run_one import free_mb, START_MIN_MB  # noqa: E402

TAG = "U"
PORT = 27098                      # no sidecar listens here: nothing leaves the game
FIXTURES = os.path.join(ROOT, "tests", "contracts", "local_protocol.json")
TIMEOUT_S = 180


def fixtures_env():
    with open(FIXTURES, encoding="utf-8") as f:
        data = json.load(f)
    data.pop("_about", None)
    return json.dumps(data, separators=(",", ":"))


def parse_unit(text):
    """{'pass': [...], 'fail': [...], 'error': [...], 'summary': str|None} from UNIT lines."""
    out = {"pass": [], "fail": [], "error": [], "summary": None}
    for line in text.splitlines():
        m = re.search(r"UNIT (PASS|FAIL|ERROR|SUMMARY) ?(.*)$", line)
        if not m: continue
        kind, rest = m.group(1), m.group(2)
        if kind == "SUMMARY": out["summary"] = rest
        else: out[kind.lower()].append(rest)
    return out


def run_instance(label, launcher, chapter, env_extra, log_path, keeper):
    if os.path.exists(log_path): os.remove(log_path)
    env = dict(os.environ, DELTACOOP_PORT=str(PORT), DELTACOOP_DEBUG="1", DELTACOOP_UNIT_FIX=fixtures_env(), **env_extra)
    inst = {"dir": os.path.join(coop_test.DEV, TAG)}
    t0 = time.time()
    g = coop_test.start_game(inst, chapter, launcher, env)
    status, gm_error = "OK", ""
    while True:
        if g.poll() is not None: break
        errs = [t for (_, _, t) in coop_test.test_windows() if "error" in t.lower()]
        if errs: status, gm_error = "GAMEMAKER-ERROR", "; ".join(errs); break
        if time.time() - t0 > TIMEOUT_S: status = "TIMEOUT"; break
        time.sleep(0.5)
    coop_test.stop_test_processes()            # test copies only (the launcher re-spawns nothing here)
    try: g.kill()
    except OSError: pass
    text = open(log_path, encoding="utf-8", errors="ignore").read() if os.path.exists(log_path) else ""
    r = parse_unit(text)
    if status == "OK" and r["summary"] is None: status = "NO-SUMMARY"
    if status == "OK" and (r["fail"] or r["error"]): status = "FAILED"
    return {"label": label, "status": status, "seconds": int(time.time() - t0), "gm_error": gm_error, "log": text, **r}


def main():
    chapters = [1]
    if "--chapter" in sys.argv: chapters = [int(sys.argv[sys.argv.index("--chapter") + 1])]
    if "--chapters" in sys.argv: chapters = [int(c) for c in sys.argv[sys.argv.index("--chapters") + 1].split(",")]
    windows = sys.argv[sys.argv.index("--windows") + 1] if "--windows" in sys.argv else "minimized"
    out_dir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else None
    f0 = free_mb()
    if f0 < START_MIN_MB:
        print(f"SKIPPED: free memory {f0} MB < {START_MIN_MB} MB"); return 2
    coop_test.EXTRA_MODS[:] = [os.path.join("tests", "gml")]
    dr = coop_test.find_deltarune()
    coop_test.stop_test_processes()
    save = os.path.join(coop_test.LOCAL, f"DELTARUNE_coop{TAG}")
    os.makedirs(save, exist_ok=True)
    keeper = None
    if windows == "minimized":
        keeper = coop_test.WindowKeeper(); keeper.start()
    results = []
    try:
        for n, ch in enumerate(chapters):
            d = os.path.join(coop_test.DEV, TAG)
            if n > 0 and os.path.exists(d):
                # one chapter per test copy at a time (each copy holds one chapter's data)
                for sub in os.listdir(d):
                    if sub.startswith("chapter") and sub != f"chapter{ch}_windows": shutil.rmtree(os.path.join(d, sub), ignore_errors=True)
            coop_test.stage(TAG, ch, dr)
            # ~36 s of game time first: the timeout tests backdate timestamps by up to 31 s
            script = "wait:30;warp:room_krisroom;wait:1050;call:mp_unit_run;wait:5;quit"
            results.append(run_instance(f"GML unit (chapter {ch})", False, ch, {"DELTACOOP_TEST": script},
                                        os.path.join(save, f"deltacoop_{PORT}.log"), keeper))
            if out_dir: open(os.path.join(out_dir, f"gml_unit_ch{ch}.log"), "w", encoding="utf-8").write(results[-1]["log"])
        if "--no-launcher" not in sys.argv:
            results.append(run_instance("GML unit (chapter-select lobby)", True, chapters[0],
                                        {"DELTACOOP_LTEST": "wait:60;call:mpl_unit_run;wait:5;quit"},
                                        os.path.join(save, f"deltacoop_lobby_{PORT}.log"), keeper))
            if out_dir: open(os.path.join(out_dir, "gml_unit_launcher.log"), "w", encoding="utf-8").write(results[-1]["log"])
    finally:
        if keeper: keeper.stop = True
        coop_test.stop_test_processes()
    bad = 0
    for r in results:
        print(f"{r['label']}: {r['status']} ({r['seconds']}s) {r['summary'] or ''}")
        for f in r["fail"]: print("  FAIL  " + f)
        for e in r["error"]: print("  ERROR " + e)
        if r["gm_error"]: print("  GameMaker error window: " + r["gm_error"])
        if r["status"] != "OK": bad += 1
    print(f"{len(results) - bad}/{len(results)} GML unit runs OK")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
