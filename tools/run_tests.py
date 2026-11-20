"""DeltaCoop test runner: headless tests first, then game tests one at a time.

    python tools/run_tests.py                      headless + build checks only (no game window)
    python tools/run_tests.py --suite unit         + the GML unit tests (one minimized game at a time)
    python tools/run_tests.py --suite fixes        + GML unit tests + the playtest-2026-11-18 regression scenarios
    python tools/run_tests.py --suite full         + every game scenario
    python tools/run_tests.py --only vote2,exits   just these game scenarios
    python tools/run_tests.py --windows minimized  game windows minimized without focus (default)
    python tools/run_tests.py --windows normal     game windows as the game opens them
    python tools/run_tests.py --stop               stop a running test session's processes

Categories (never mixed up in the report):
  headless     no game process, no window: sidecar unit + self-tests (C#), Python unit tests,
               GML static checks, scenario-table checks
  build        the patcher compiles every chapter (no window)
  gml-unit     DeltaCoop's GML functions called directly in ONE real game process per chapter
               (minimized; no sidecar, no session) - not headless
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


def _summary(out, ok_prefixes):
    lines = [l for l in out.splitlines() if l.strip()]
    return next((l for l in reversed(lines) if l.startswith(ok_prefixes)), lines[-1] if lines else "?")


def headless(results):
    # sidecar unit tests (C#, own runner: no test packages to download)
    t0 = time.time()
    b = subprocess.run(["dotnet", "build", "-c", "Release", os.path.join(ROOT, "tests", "sidecar")], capture_output=True, text=True)
    if b.returncode != 0:
        results.append(("sidecar unit tests (C#)", "headless", "FAILED", int(time.time() - t0), "build failed: " + b.stdout[-300:]))
    else:
        exe = os.path.join(ROOT, "tests", "sidecar", "bin", "Release", "net10.0", "DeltaCoopSidecarTests.exe")
        r = subprocess.run([exe], capture_output=True, text=True)
        fails = [l.strip() for l in r.stdout.splitlines() if l.startswith(("[FAIL]", "       -"))]
        results.append(("sidecar unit tests (C#)", "headless", "OK" if r.returncode == 0 else "FAILED", int(time.time() - t0),
                        _summary(r.stdout, ("ALL", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9")) + ("; " + " ".join(fails[:6]) if fails else "")))
    # Python unit tests (tools, scenario scripts, packaging safeguards, the GML checker)
    t0 = time.time()
    r = subprocess.run([sys.executable, "-W", "ignore", "-m", "unittest", "discover", "-s", os.path.join(ROOT, "tests", "python")], capture_output=True, text=True, cwd=ROOT)
    last = [l for l in r.stderr.splitlines() if l.startswith(("Ran ", "OK", "FAILED"))]
    results.append(("Python unit tests", "headless", "OK" if r.returncode == 0 else "FAILED", int(time.time() - t0), " ".join(last)))
    # GML static checks
    t0 = time.time()
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "gml_lint.py"), "--with-tests"], capture_output=True, text=True)
    results.append(("GML static checks", "headless", "OK" if r.returncode == 0 else "FAILED", int(time.time() - t0),
                    "; ".join(r.stdout.strip().splitlines()[-6:])))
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


def gml_unit(run_dir, results, windows):
    t0 = time.time()
    r = subprocess.run([sys.executable, os.path.join(ROOT, "tools", "run_gml_unit.py"), "--chapters", "1,2,3,4,5", "--windows", windows, "--out", run_dir],
                       capture_output=True, text=True)
    lines = [l for l in r.stdout.splitlines() if l.startswith(("GML unit", "  FAIL", "  ERROR", "  GameMaker", "SKIPPED"))]
    status = "OK" if r.returncode == 0 else ("SKIPPED" if r.returncode == 2 else "FAILED")
    results.append(("GML unit tests (chapters 1-5 + chapter select)", "gml-unit", status, int(time.time() - t0), "; ".join(lines[:12])))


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
    import coop_test
    for n, tag in enumerate(("A", "B", "C")):
        port = coop_test.GAME_PORT_BASE + n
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
        # scenarios written for certain chapters run there only (smoke / deep / battle_nosession are
        # chapter 2-5 scenarios: in chapter 1 they warp to rooms that do not exist - 2026-11-19 full run)
        names = []
        for n in sorted(coop_test.SCENARIOS):
            chs = coop_test.SCENARIOS[n].get("chapters")
            if not chs or 1 in chs: names.append(n)
        for n in sorted(coop_test.SCENARIOS):
            chs = coop_test.SCENARIOS[n].get("chapters") or []
            names += [f"{n}@ch{c}" for c in chs if c != 1 and n in ("smoke", "deep")]
            # chapter 1 and also these (a scenario whose script works in every chapter: lobby_newgame)
            names += [f"{n}@ch{c}" for c in (coop_test.SCENARIOS[n].get("also_chapters") or []) if c != 1]
        names = [n for n in names if n not in ("lobby",)] + ["lobby"]
    if "--only" in sys.argv: names = sys.argv[sys.argv.index("--only") + 1].split(",")
    started = datetime.datetime.now()
    run_dir = os.path.join(ROOT, "builds", "test_runs", started.strftime("%Y%m%d_%H%M%S"))
    os.makedirs(run_dir, exist_ok=True)
    results = []
    print(f"run folder: {run_dir}")
    headless(results); write_report(run_dir, results, started, windows)
    if "--no-build" not in sys.argv: build(results); write_report(run_dir, results, started, windows)
    if suite in ("unit", "fixes", "full") and "--only" not in sys.argv:
        print(f"[{datetime.datetime.now():%H:%M:%S}] GML unit tests ...", flush=True)
        gml_unit(run_dir, results, windows)
        print("   ", results[-1][2], results[-1][4][:300], flush=True)
        write_report(run_dir, results, started, windows)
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
