"""Run ONE coop_test scenario with a memory guard and append the result to a results file.

    python tools/run_one.py <scenario> [--chapter N] [--out builds/regression3.txt]

- refuses to start when free RAM is below START_MIN_MB (records SKIPPED-LOW-MEMORY);
- while the scenario runs, if free RAM drops below ABORT_MIN_MB it stops only the test
  copies (processes whose path is under builds/dev and the repo's sidecar) and records ABORTED;
- records PASS/FAIL lines, the summary, GameMaker error text, duration and peak memory use.
Never touches the real installation or save folders.
"""
import ctypes, os, subprocess, sys, threading, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
START_MIN_MB = 1500
ABORT_MIN_MB = 800
TIMEOUT_S = 1500


class MEMORYSTATUSEX(ctypes.Structure):
    _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong), ("ullTotalPhys", ctypes.c_ulonglong),
                ("ullAvailPhys", ctypes.c_ulonglong), ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong), ("sullAvailExtendedVirtual", ctypes.c_ulonglong)]


def free_mb():
    m = MEMORYSTATUSEX(); m.dwLength = ctypes.sizeof(MEMORYSTATUSEX)
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
    return m.ullAvailPhys // (1024 * 1024)


def stop_test_processes():
    # test copies (builds/dev) and this repo's sidecar only - never the player's own game
    ps = ("Get-Process DELTARUNE, DeltaCoopSidecar -ErrorAction SilentlyContinue | "
          "Where-Object { $_.Path -like '" + os.path.join(ROOT, "builds", "dev") + "\\*' -or $_.Path -like '" + os.path.join(ROOT, "src", "sidecar") + "\\*' } | Stop-Process -Force")
    subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True)


def main():
    scen = sys.argv[1]
    extra = []
    if "--chapter" in sys.argv: extra = ["--chapter", sys.argv[sys.argv.index("--chapter") + 1]]
    out = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else os.path.join(ROOT, "builds", "regression3.txt")
    label = scen + (" ch" + extra[1] if extra else "")
    log = open(out, "a", encoding="utf-8")
    f0 = free_mb()
    if f0 < START_MIN_MB:
        log.write(f"== {label}: SKIPPED-LOW-MEMORY (free {f0} MB < {START_MIN_MB} MB)\n"); log.close()
        print(f"SKIPPED: free {f0} MB"); return 2
    stop_test_processes()
    state = {"min": f0, "aborted": False}
    proc = subprocess.Popen([sys.executable, os.path.join(ROOT, "tools", "coop_test.py"), scen] + extra,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace", cwd=ROOT)

    def guard():
        while proc.poll() is None:
            f = free_mb()
            state["min"] = min(state["min"], f)
            if f < ABORT_MIN_MB:
                state["aborted"] = True
                stop_test_processes()
                try: proc.kill()
                except OSError: pass
                return
            time.sleep(1)
    t = threading.Thread(target=guard, daemon=True); t.start()
    t0 = time.time()
    try:
        output, _ = proc.communicate(timeout=TIMEOUT_S)
        timed_out = False
    except subprocess.TimeoutExpired:
        proc.kill(); stop_test_processes(); output, timed_out = "", True
    dur = int(time.time() - t0)
    stop_test_processes()
    lines = [l for l in output.splitlines() if l.startswith(("PASS", "FAIL", "FPS ")) or "checks passed" in l or "GAMEMAKER" in l or "ERROR in" in l
             or "Execution Error" in l or "PATCH FAILED" in l or "Traceback" in l]
    status = "ABORTED-LOW-MEMORY" if state["aborted"] else ("TIMEOUT" if timed_out else
             ("OK" if any("checks passed" in l and l.split("/")[0].strip() == l.split("/")[1].split()[0] for l in lines) else "FAILED"))
    log.write(f"== {label}: {status}  ({dur}s, free RAM at start {f0} MB, lowest {state['min']} MB)\n")
    for l in lines: log.write("   " + l + "\n")
    log.close()
    print(f"{label}: {status} ({dur}s, lowest free {state['min']} MB)")
    for l in lines: print("  " + l)
    return 0 if status == "OK" else 1


if __name__ == "__main__":
    sys.exit(main())
