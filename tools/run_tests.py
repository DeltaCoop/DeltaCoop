"""DeltaCoop test runner: headless tests first, then game tests one at a time.

    python tools/run_tests.py                      headless + build checks only (no game window)
    python tools/run_tests.py --suite fixes        + the playtest-2026-11-18 regression scenarios
    python tools/run_tests.py --suite full         + every game scenario
    python tools/run_tests.py --only vote2,exits   just these game scenarios
    python tools/run_tests.py --windows minimized  game windows minimized without focus (default)
    python tools/run_tests.py --windows normal     game windows as the game opens them
    python tools/run_tests.py --stop               stop a running test session's processes

Categories (never mixed up in the report):
  headless     no game process, no window: sidecar self-tests, scenario-table checks
  build        the patcher compiles every chapter (no window)
  game         real game instances on this PC over loopback UDP
  simulated    game instances + simulated loss / latency / outages
  two-pc       not run here - needs two computers over Steam (see docs/TEST_INFRASTRUCTURE.md)

Each run writes builds/test_runs/<YYYYMMDD_HHMMSS>/: results.md (start/end, category, result, frame
rate, where a stalled script stopped) and every instance's logs per scenario. Game tests run strictly
one after another with the memory guard of run_one.py (a test is skipped below 1500 MB free).
Only processes started from builds/dev and this repo's sidecar are ever stopped.
"""
import datetime, glob, os, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
SIDECAR = os.path.join(ROOT, "src", "sidecar", "bin", "Release", "net10.0", "DeltaCoopSidecar.exe")
LOCAL = os.environ["LOCALAPPDATA"]

FIXES = ["skip_hold_c", "skip_hold_c_guestkris", "skip_hold_c_lossy", "vote_watcher", "vote2", "vote_timeout",
         "vote2_lossy", "exits", "exits2", "exits_lossy", "savepoint", "savepoint_guest", "exit_runtime_door", "dustpile",
         "story_susie", "dialog", "vote", "items"]


def category(name):
    if any(m in name for m in ("_lossy", "_harsh")): return "simulated"
    if name in ("host_lost", "story_disconnect", "sdk_late", "sdk_scene_offline", "story_lancer_lag"): return "simulated"
    return "game"


def headless(results):
    t0 = time.time()
    r = subprocess.run([SIDECAR, "selftest"], capture_output=True, text=True, cwd=os.path.dirname(SIDECAR))
    ok = r.returncode == 0
    summary = [l for l in r.stdout.splitlines() if l.startswith(("[PASS]", "[FAIL]", "ALL", "  "))]
    results.append(("sidecar self-tests", "headless", "OK" if ok else "FAILED", int(time.time() - t0), summary[-1] if summary else r.stdout[-300:]))
    # every scenario has its checks and parses (catches broken test tables before a 2-minute run)
    import coop_test
    bad = [n for n, sc in coop_test.SCENARIOS.items() if not all(isinstance(sc.get(t, ""), str) for t in ("A", "B"))]
    results.append(("scenario table", "headless", "OK" if not bad else "FAILED", 0, f"{len(coop_test.SCENARIOS)} scenarios" + (f"; bad: {bad}" if bad else "")))


def build(results):
    t0 = time.time()
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "validate_all.py")], capture_output=True, text=True)
    last = (r.stdout.strip().splitlines() or ["?"])[-1]
    results.append(("compile launcher + chapters 1-5", "build", "OK" if last == "ALL OK" else "FAILED", int(time.time() - t0), last))


def game(name, run_dir, results, windows):
    env = dict(os.environ, DELTACOOP_TEST_WINDOWS=windows)
    chapter = []
    base = name
    if "@ch" in name: base, ch = name.split("@ch"); chapter = ["--chapter", ch]
    t0 = time.time()
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "run_one.py"), base, "--out", os.path.join(run_dir, "run_one.txt")] + chapter,
                       capture_output=True, text=True, env=env)
    lines = r.stdout.strip().splitlines()
    head = lines[0] if lines else "?"
    status = "OK" if ": OK" in head else ("SKIPPED" if "SKIPPED" in head else ("ABORTED" if "ABORTED" in head else "FAILED"))
    detail = "; ".join(l.strip() for l in lines[1:] if l.strip().startswith(("FAIL", "FPS")) or "checks passed" in l)
    results.append((name, category(base), status, int(time.time() - t0), detail))
    # keep every instance's logs of this scenario
    d = os.path.join(run_dir, name.replace("@", "_")); os.makedirs(d, exist_ok=True)
    for tag, port in (("A", 27060), ("B", 27061), ("C", 27062)):
        f = os.path.join(LOCAL, f"DELTARUNE_coop{tag}", f"deltacoop_{port}.log")
        if os.path.exists(f) and os.path.getmtime(f) >= t0: shutil.copy2(f, os.path.join(d, f"game_{tag}.log"))
        s = os.path.join(ROOT, "builds", "dev", f"sidecar_{tag}.log")
        if os.path.exists(s) and os.path.getmtime(s) >= t0: shutil.copy2(s, os.path.join(d, f"sidecar_{tag}.log"))


def write_report(run_dir, results, started, windows, ended=None):
    with open(os.path.join(run_dir, "results.md"), "w", encoding="utf-8") as f:
        f.write(f"# Test run {os.path.basename(run_dir)}\n\nstarted {started}" + (f", ended {ended}" if ended else " (running)")
                + f"; game windows: {windows}\n\n| Test | Category | Result | s | Details |\n|---|---|---|---|---|\n")
        for n, c, st, dur, det in results:
            f.write(f"| {n} | {c} | {st} | {dur} | {det} |\n")
        f.write("\nNot run here: real two-PC tests over Steam (category two-pc).\n")


def main():
    if "--stop" in sys.argv:
        import coop_test
        coop_test.stop_test_processes(); print("test processes stopped (builds/dev copies and this repo's sidecar only)"); return 0
    windows = sys.argv[sys.argv.index("--windows") + 1] if "--windows" in sys.argv else "minimized"
    suite = sys.argv[sys.argv.index("--suite") + 1] if "--suite" in sys.argv else "none"
    names = []
    if suite == "fixes": names = FIXES
    if suite == "full":
        import coop_test
        names = sorted(coop_test.SCENARIOS) + [f"smoke@ch{c}" for c in (2, 3, 4, 5)] + [f"deep@ch{c}" for c in (2, 3, 4, 5)]
        names = [n for n in names if n not in ("lobby",)] + ["lobby"]
    if "--only" in sys.argv: names = sys.argv[sys.argv.index("--only") + 1].split(",")
    started = datetime.datetime.now()
    run_dir = os.path.join(ROOT, "builds", "test_runs", started.strftime("%Y%m%d_%H%M%S"))
    os.makedirs(run_dir, exist_ok=True)
    results = []
    print(f"run folder: {run_dir}")
    headless(results); write_report(run_dir, results, started, windows)
    if "--no-build" not in sys.argv: build(results); write_report(run_dir, results, started, windows)
    try:
        for n in names:
            print(f"[{datetime.datetime.now():%H:%M:%S}] {n} ...", flush=True)
            game(n, run_dir, results, windows)
            print("   ", results[-1][2], results[-1][4], flush=True)
            write_report(run_dir, results, started, windows)
    finally:
        import coop_test
        coop_test.stop_test_processes()
        write_report(run_dir, results, started, windows, ended=datetime.datetime.now())
    bad = [r for r in results if r[2] not in ("OK",)]
    print(f"done: {len(results) - len(bad)}/{len(results)} OK - {os.path.join(run_dir, 'results.md')}")
    return 0 if not bad else 1


if __name__ == "__main__":
    sys.exit(main())
