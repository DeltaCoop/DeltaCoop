"""Two-instance integration test: real DELTARUNE processes + real sidecars on one PC.

Each instance is a patched COPY of a chapter with its own dev save area
(%LOCALAPPDATA%\\DELTARUNE_coopA / _coopB), so the player's real saves are never
read or written. The sidecars use the UDP backend on loopback (no Steam needed).
The games are driven by DELTACOOP_TEST scripts (see scr_mp_test) and dump their state
to deltacoop_<port>.log, which this runner checks.

    python tools/coop_test.py [scenario] [--keep] [--chapter N]
"""
import hashlib, os, re, shutil, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEV = os.path.join(ROOT, "builds", "dev")
PATCHER = os.path.join(ROOT, "tools", "patcher", "bin", "Release", "net10.0", "DeltaCoopPatcher.exe")
SIDECAR = os.path.join(ROOT, "src", "sidecar", "bin", "Release", "net10.0", "DeltaCoopSidecar.exe")
UMT = os.path.join(ROOT, "UndertaleModTool")
LOCAL = os.environ["LOCALAPPDATA"]
# loopback ports of the test instances (A, B, C = base + 0, 1, 2). An installed DeltaCoop uses game port
# 27060, so the test games never share it with a player's own sidecar.
GAME_PORT_BASE = 27160
PEER_PORT_BASE = 27050


def port_free(port):
    """Can a UDP socket be bound to this loopback port right now? (Nothing else holds it.)"""
    import socket
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.bind(("127.0.0.1", port))
        return True
    except OSError:
        return False
    finally:
        s.close()


def find_deltarune():
    import winreg
    roots = []
    for hive, key in ((winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam"), (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam")):
        try:
            with winreg.OpenKey(hive, key) as k:
                for name in ("SteamPath", "InstallPath"):
                    try: roots.append(winreg.QueryValueEx(k, name)[0])
                    except OSError: pass
        except OSError: pass
    libs = list(roots)
    for r in roots:
        vdf = os.path.join(r, "steamapps", "libraryfolders.vdf")
        if os.path.exists(vdf):
            libs += [m.replace("\\\\", "\\") for m in re.findall(r'"path"\s*"([^"]+)"', open(vdf, encoding="utf-8", errors="ignore").read())]
    for lib in libs:
        d = os.path.join(lib, "steamapps", "common", "DELTARUNE")
        if os.path.exists(os.path.join(d, "DELTARUNE.exe")): return d
    raise SystemExit("DELTARUNE install not found")


def original(dr, rel):
    """The ORIGINAL game file: the installer's backup when the real game is patched."""
    man = os.path.join(LOCAL, "DeltaCoop", "manifest.json")
    if os.path.exists(man):
        import json
        for f in json.load(open(man, encoding="utf-8-sig"))["files"]:
            if f["rel"].replace("/", "\\") == rel and os.path.exists(f["backup"]): return f["backup"]
    return os.path.join(dr, rel)


EXTRA_MODS = []   # extra mod roots built after DeltaCoop (scenario "mods")


def patch(src, dst, target, tag):
    mods = ";".join([os.path.join(ROOT, "src", "game")] + [os.path.join(ROOT, m) for m in EXTRA_MODS])
    r = subprocess.run([PATCHER, "--in", src, "--out", dst, "--mod", mods, "--target", target,
                        "--savedir", f"DELTARUNE_coop{tag}", "--umt", UMT], capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout[-3000:], r.stderr[-3000:]); raise SystemExit(f"patch failed ({target})")


def stage(tag, chapter, dr):
    """A patched COPY of the game (launcher + one chapter) in builds/dev/<tag>, with its own save area."""
    d = os.path.join(DEV, tag)
    cdir = os.path.join(d, f"chapter{chapter}_windows")
    csrc = os.path.join(dr, f"chapter{chapter}_windows")
    if not os.path.exists(os.path.join(cdir, "lang")):
        shutil.copytree(csrc, cdir, dirs_exist_ok=True)
    for f in ("DELTARUNE.exe", "options.ini"):
        if os.path.exists(os.path.join(dr, f)): shutil.copy2(os.path.join(dr, f), d)
    open(os.path.join(d, "steam_appid.txt"), "w").write("1671210")
    open(os.path.join(cdir, "steam_appid.txt"), "w").write("1671210")
    patch(original(dr, "data.win"), os.path.join(d, "data.win"), "launcher", tag)
    patch(original(dr, f"chapter{chapter}_windows\data.win"), os.path.join(cdir, "data.win"), f"chapter{chapter}", tag)
    return d


def stage_music(d, dr, files):
    """Songs for a scenario that checks music (milestone 42): the test copies have no mus folder, so no song plays
    in them. COPIES of only the listed files (read from the game's mus folder, never written), into <copy>/mus.
    No links: a recursive delete of a test copy can never reach the game's own files."""
    if not files: return
    # snd_init reads working_directory + "../mus/" when started from the launcher, "mus/" (the chapter folder)
    # when a chapter is started directly, as the scenarios do
    dsts = [os.path.join(d, "mus")] + [os.path.join(d, s, "mus") for s in os.listdir(d) if s.startswith("chapter") and s.endswith("_windows")]
    for dst in dsts:
        os.makedirs(dst, exist_ok=True)
        for f in files:
            src = os.path.join(dr, "mus", f)
            if os.path.exists(src) and not os.path.exists(os.path.join(dst, f)): shutil.copy2(src, os.path.join(dst, f))


# ---------------------------------------------------------------- test processes only
# Everything below acts ONLY on processes whose executable lies under builds/dev (the patched test
# copies) or is this repo's sidecar - never on the player's own DELTARUNE or anything else.
import ctypes, ctypes.wintypes as _wt, threading

_k32 = ctypes.windll.kernel32
_u32 = ctypes.windll.user32


def _exe_of(pid):
    h = _k32.OpenProcess(0x1000, False, pid)            # PROCESS_QUERY_LIMITED_INFORMATION
    if not h: return ""
    try:
        buf = ctypes.create_unicode_buffer(1024); n = _wt.DWORD(1024)
        return buf.value if _k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)) else ""
    finally:
        _k32.CloseHandle(h)


def is_test_exe(path):
    p = os.path.normcase(path or "")
    return p.startswith(os.path.normcase(DEV) + os.sep) or p == os.path.normcase(SIDECAR)


def test_windows():
    """[(hwnd, pid, title)] of visible top-level windows that belong to test game copies."""
    out = []
    proto = ctypes.WINFUNCTYPE(ctypes.c_bool, _wt.HWND, _wt.LPARAM)
    def cb(hwnd, _):
        if not _u32.IsWindowVisible(hwnd): return True
        pid = _wt.DWORD(); _u32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if is_test_exe(_exe_of(pid.value)):
            t = ctypes.create_unicode_buffer(256); _u32.GetWindowTextW(hwnd, t, 256)
            out.append((hwnd, pid.value, t.value))
        return True
    _u32.EnumWindows(proto(cb), 0)
    return out


def stop_test_processes():
    ps = ("Get-Process DELTARUNE, DeltaCoopSidecar -ErrorAction SilentlyContinue | "
          "Where-Object { $_.Path -like '" + DEV + "\\*' -or $_.Path -eq '" + SIDECAR + "' } | Stop-Process -Force")
    subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True)


class WindowKeeper(threading.Thread):
    """DELTACOOP_TEST_WINDOWS=minimized: every test game window is minimized WITHOUT being
    activated as soon as it appears (also windows a runner re-creates, e.g. after game_change),
    so the tests do not cover the desktop. Windows are never moved, closed or focused."""
    def __init__(self):
        super().__init__(daemon=True); self.stop = False; self.seen = set()
    def run(self):
        while not self.stop:
            for hwnd, pid, title in test_windows():
                if hwnd in self.seen: continue
                if "error" in title.lower(): continue          # GameMaker error box: leave it visible
                _u32.ShowWindow(hwnd, 7)                         # SW_SHOWMINNOACTIVE
                self.seen.add(hwnd)
            time.sleep(0.25)


def fps_of(text):
    """Frames per second from the 60-frame 'DUMP tick' lines (median interval)."""
    ts = [int(m.group(1)) for m in re.finditer(r"^(\d+) DUMP tick", text, re.M)]
    gaps = sorted(b - a for a, b in zip(ts, ts[1:]) if b > a)
    if not gaps: return None
    return round(60000.0 / gaps[len(gaps) // 2], 1)


def script_position(text):
    """Where a test script stands at the end: (last TEST command, seconds since it ran)."""
    tl = [(int(m.group(1)), m.group(2)) for m in re.finditer(r"^(\d+) TEST (\S+)", text, re.M)]
    last_t = [int(m.group(1)) for m in re.finditer(r"^(\d+) ", text, re.M)]
    if not tl or not last_t: return None, 0
    return tl[-1][1], round((last_t[-1] - tl[-1][0]) / 1000.0)


def start_game(i, chapter, launcher, env):
    exe = os.path.join(i["dir"], "DELTARUNE.exe")
    if launcher:
        return subprocess.Popen([exe], cwd=i["dir"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    cdir = os.path.join(i["dir"], f"chapter{chapter}_windows")
    return subprocess.Popen([exe, "-game", os.path.join(cdir, "data.win")], cwd=cdir, env=env,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


SCENARIOS = {
    # host walks/changes state, guest joins (taken character refused), world snapshot,
    # shared state both ways, plot rule, claim, room follow both ways, equipment permission data.
    "core": dict(
        seconds=75,
        A="until:linked;warp:room_krisroom;wait:30;set:plot:50;set:gold:100;host;until:members:2;pick:1;until:allready;start;"
          "until:active;wait:150;dump:H1;walk:r:12;set:gold:777;flag:500:5;wait:120;dump:H2;"
          "dark:1;party:1:2:3;warp:room_field_start;wait:240;dump:H3;claim:chest1;event:test:hello-from-host;"
          "until:room:room_field1;wait:90;dump:H4;wait:600",
        B="until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:1;wait:45;dump:G0;pick:2;until:char:2:2;ready;"
          "until:world;until:room:room_krisroom;wait:150;dump:G1;until:room:room_field_start;wait:90;dump:G2;"
          "set:gold:1234;item:0:9;set:plot:1;claim:chest1;save:0;walk:d:8;wait:100;dump:G3;warp:room_field1;wait:120;dump:G4;wait:600",
    ),
    # chapter-agnostic smoke test (used for chapters 2-5): guest plays Noelle.
    "smoke": dict(
        chapters=[2, 3, 4, 5], seconds=60,
        A="until:linked;warp:room_krisroom;wait:30;set:plot:10;host;until:members:2;pick:1;until:allready;start;until:active;wait:150;dump:H1;"
          "dark:1;party:1:2:4;warp:room_dw_castle_area_1;wait:200;dump:H2;wait:900",
        B="until:linked;wait:60;join:127.0.0.1:27050;until:members:2;pick:4;until:char:2:4;ready;until:world;until:room:room_krisroom;wait:120;dump:G1;"
          "until:room:room_dw_castle_area_1;wait:100;dump:G2;wait:900",
    ),
    # full flow: chapter-select lobby (create/join, save + character selection, ready, start)
    # -> both launch the chapter -> host auto-loads the chosen save -> guest gets it in memory.
    "lobby": dict(
        seconds=80, launcher=True,
        LA="until:linked;wait:60;select;wait:30;open;create;until:phase:2;until:chapter:1;config:1:0;until:members:2;pick:1;until:allready;dump:LA;shot:lobby;wait:30;start",
        LB="until:linked;wait:90;select;wait:30;open;join:127.0.0.1:27050;until:members:2;pick:1;wait:30;pick:2;wait:20;ready;wait:20;dump:LB",
        A="until:active;until:room:room_krisroom;wait:240;dump:C1;shot:krisroom;wait:900",
        B="until:world;until:room:room_krisroom;wait:150;dump:C1;wait:900",
    ),
}


from coop_scenarios import NEW_SCENARIOS, SCENARIO_CHECKS
SCENARIOS.update(NEW_SCENARIOS)


def make_test_save(inst, chapter, plot=36, gold=321):
    """A disposable save in an instance's own dev save area (never the real one). Plot 36 (was 42): a real story
    state with Susie away (Kris and Ralsei) - the lobby test needs Susie out of the party (the guest who plays her
    watches). Plot 42 without Susie is the invalid state 0.11.1 repairs (plot back to 36) since then."""
    party = "party:1:3:0;" if chapter == 1 and plot == 36 else ""
    env = dict(os.environ, DELTACOOP_PORT="27099", DELTACOOP_DEBUG="1",
               DELTACOOP_TEST=f"wait:60;warp:room_krisroom;wait:30;{party}set:plot:{plot};set:gold:{gold};save:0;wait:20;quit")
    g = start_game(inst, chapter, False, env)
    try: g.wait(timeout=40)
    except subprocess.TimeoutExpired: g.kill()


def dumps(path):
    out = {}
    if not os.path.exists(path): return out, ""
    text = open(path, encoding="utf-8", errors="ignore").read()
    for line in text.splitlines():
        m = re.search(r"DUMP (\S+) (.*)", line)
        if m: out[m.group(1)] = m.group(2)
    return out, text


def field(d, name):
    m = re.search(r"(?:^| )" + re.escape(name) + r"=(\S+)", d or "")
    return m.group(1) if m else None


def main():
    scen = next((a for a in sys.argv[1:] if not a.startswith("--")), "core")
    chapter = int(sys.argv[sys.argv.index("--chapter") + 1]) if "--chapter" in sys.argv else 1
    sc = SCENARIOS[scen]
    EXTRA_MODS[:] = sc.get("mods", [])
    dr = find_deltarune()
    stop_test_processes()            # leftovers of an earlier test run only
    inst = []
    tags = sc.get("players", ["A", "B"])
    names = {"A": "Host", "B": "Guest", "C": "Guest2"}
    # Test ports are outside the range an installed DeltaCoop uses (game port 27060): a player's own
    # sidecar may be running (2026-11-20: the test host's sidecar could not bind 27060, exited, and the
    # test game talked to the player's real Steam sidecar instead). Busy ports stop the run.
    busy = [p for n in range(len(tags)) for p in (GAME_PORT_BASE + n, PEER_PORT_BASE + n) if not port_free(p)]
    if busy:
        raise SystemExit(f"test ports in use: {busy} - another program (or a DeltaCoop sidecar) has them; nothing was started")
    for n, tag in enumerate(tags):
        gport, pport = GAME_PORT_BASE + n, PEER_PORT_BASE + n
        d = stage(tag, chapter, dr)
        stage_music(d, dr, sc.get("music", []))
        save = os.path.join(LOCAL, f"DELTARUNE_coop{tag}")
        os.makedirs(save, exist_ok=True)
        log = os.path.join(save, f"deltacoop_{gport}.log")
        if os.path.exists(log): os.remove(log)
        bo = os.path.join(save, "blackout.flag")
        if os.path.exists(bo): os.remove(bo)
        prefs = os.path.join(DEV, f"prefs_{tag}.json")
        open(prefs, "w").write(sc.get("prefs", {}).get(tag, "{}"))
        senv = dict(os.environ, DELTACOOP_BLACKOUT=bo, DELTACOOP_PREFS=prefs)
        if sc.get("lag"): senv["DELTACOOP_LAG"] = sc["lag"]
        if sc.get("loss"): senv["DELTACOOP_LOSS"] = str(sc["loss"])
        slog = open(os.path.join(DEV, f"sidecar_{tag}.log"), "w")
        side = subprocess.Popen([SIDECAR, "run", "--backend", "udp", "--peer-port", str(pport), "--game-port", str(gport),
                                 "--name", names[tag]], stdout=slog, stderr=subprocess.STDOUT,
                                cwd=os.path.dirname(SIDECAR), env=senv)
        inst.append(dict(tag=tag, dir=d, log=log, side=side, gport=gport))
    time.sleep(1.0)
    dead = [i["tag"] for i in inst if i["side"].poll() is not None]
    if dead:
        stop_test_processes()
        raise SystemExit(f"test sidecar(s) {dead} exited at start (see builds/dev/sidecar_<tag>.log) - no game was started")
    use_launcher = sc.get("launcher", False)
    os.environ["DELTACOOP_TEST_CHAPTER"] = str(chapter)          # for scenario checks that look at files
    for i in inst[1:]:
        gdir = os.path.join(LOCAL, f"DELTARUNE_coop{i['tag']}")
        for f in os.listdir(gdir):
            if f.startswith("filech"): os.remove(os.path.join(gdir, f))
    if use_launcher:
        for i in inst:
            save = os.path.join(LOCAL, f"DELTARUNE_coop{i['tag']}")
            for f in os.listdir(save):
                if f.startswith("filech") or f.startswith("deltacoop_lobby"): os.remove(os.path.join(save, f))
        make_test_save(inst[0], chapter)
        if os.path.exists(inst[0]["log"]): os.remove(inst[0]["log"])
        if sc.get("guest_save"):
            # the guest has its OWN progression in the same slot (save selection, brief task 10)
            make_test_save(inst[1], chapter, *sc["guest_save"])
            if os.path.exists(inst[1]["log"]): os.remove(inst[1]["log"])
            gf = os.path.join(LOCAL, f"DELTARUNE_coop{inst[1]['tag']}", f"filech{chapter}_0")
            os.environ["DELTACOOP_GUEST_SAVE"] = hashlib.sha256(open(gf, "rb").read()).hexdigest() if os.path.exists(gf) else ""
    keeper = None
    if os.environ.get("DELTACOOP_TEST_WINDOWS", "normal") == "minimized":
        keeper = WindowKeeper(); keeper.start()
    for i in inst:
        env = dict(os.environ, DELTACOOP_PORT=str(i["gport"]), DELTACOOP_TEST=sc[i["tag"]].replace("{ENC}", str(sc.get("enc", {}).get(chapter, 4))).replace("{CH}", str(chapter)), DELTACOOP_DEBUG="1")
        if use_launcher: env["DELTACOOP_LTEST"] = sc["L" + i["tag"]].replace("{CH}", str(chapter))
        i["game"] = start_game(i, chapter, use_launcher, env)
        time.sleep(1.5)
    print(f"running scenario '{scen}' for {sc['seconds']}s ...")
    time.sleep(sc["seconds"])
    crashed = [] if use_launcher else [i["tag"] for i in inst if i["game"].poll() is not None]
    if keeper: keeper.stop = True
    # GameMaker shows a modal window on a runtime error: the process stays alive, so look for it
    # (test copies only)
    gm_errors = [t for (_, _, t) in test_windows() if "error" in t.lower()]
    if gm_errors:
        print("GAMEMAKER ERROR WINDOWS:", gm_errors)
        # read the error text of the DELTARUNE windows only (UI Automation)
        ua = r"""
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$ids = (Get-Process DELTARUNE -ErrorAction SilentlyContinue | Where-Object { $_.Path -like '""" + DEV + r"""\*' }).Id
$root = [System.Windows.Automation.AutomationElement]::RootElement
foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) {
  if ($ids -notcontains $w.Current.ProcessId -or $w.Current.Name -notmatch 'Error') { continue }
  foreach ($e in $w.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    $t = ""
    try { $vp = $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern); $t = $vp.Current.Value } catch {}
    if (-not $t) { try { $tp = $e.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern); $t = $tp.DocumentRange.GetText(4000) } catch {} }
    if (-not $t) { $t = $e.Current.Name }
    if ($t) { "PID " + $w.Current.ProcessId + ": " + $t }
  }
}"""
        txt = subprocess.run(["powershell", "-NoProfile", "-Command", ua], capture_output=True, text=True).stdout
        print(txt[:4000])
        open(os.path.join(DEV, "gm_error.txt"), "w", encoding="utf-8").write(txt)
    alive = len({pid for (_, pid, _) in test_windows()})
    stop_test_processes()            # test copies only (game_change re-spawns the runner)
    for i in inst:
        for p in (i["game"], i["side"]):
            try: p.kill()
            except OSError: pass
    time.sleep(0.5)

    A, ta = dumps(inst[0]["log"]); B, tb = dumps(inst[1]["log"]) if len(inst) > 1 else ({}, "")
    print("\n--- host dumps ---");  [print(k, "|", v) for k, v in A.items() if k != "tick"]
    print("--- guest dumps ---"); [print(k, "|", v) for k, v in B.items() if k != "tick"]
    C, tc = dumps(inst[2]["log"]) if len(inst) > 2 else ({}, "")
    if len(inst) > 2: print("--- guest 2 dumps ---"); [print(k, "|", v) for k, v in C.items() if k != "tick"]

    for i, t in zip(inst, (ta, tb, tc)):
        cmd, since = script_position(t)
        print(f"FPS {i['tag']}={fps_of(t)}  SCRIPT {i['tag']}: last '{cmd}' {since}s before the end"
              + ("  <- probable stall" if cmd and cmd.startswith("until:") and since > 20 else ""))

    checks = []
    def ck(name, ok): checks.append((name, bool(ok)))
    ck("all games still running at the end", not crashed)
    ck("no GameMaker error window", not gm_errors)
    if scen == "core":
        ck("guest could not take the host's character (Kris)", "P2:0" in (B.get("G0") or ""))
        ck("guest owns Susie, host owns Kris", "P1:1" in (B.get("G1") or "") and "P2:2r" in (B.get("G1") or ""))
        ck("guest received the host world (plot 50) in memory", field(B.get("G1"), "plot") == "50")
        ck("guest was pulled into the host's room", field(B.get("G1"), "room") == "room_krisroom")
        ck("party 1,0,0 (Susie not in the story yet): the Susie guest watches", field(B.get("G1"), "spec") == "1")
        ck("once the party has Susie, the guest's player object wears Susie's sprites", "susie" in (field(B.get("G2"), "spr") or ""))
        ck("host sees the guest as Susie then", "susie" in (re.search(r"remote\[P2\]=\S+ spr=(\S+)", A.get("H3") or "") or [None, ""])[1])
        ck("guest sees the host as Kris", "kris" in (re.search(r"remote\[P1\]=\S+ spr=(\S+)", B.get("G1") or "") or [None, ""])[1])
        ck("host change reached the guest (gold 777, flag 5)", field(B.get("G2"), "gold") == "777" and field(B.get("G2"), "flag500") == "5")
        ck("party roster synced (1,2,3)", field(B.get("G2"), "party") == "1,2,3")
        ck("guest followed the host into the Dark World room", field(B.get("G2"), "room") == "room_field_start" and field(B.get("G2"), "dark") == "1")
        ck("remote player has Dark World scale 2 on the guest", "scale=2" in (re.search(r"remote\[P1\]=.*?scale=\S+", B.get("G2") or "") or [""])[0])
        ck("remote player has Dark World scale 2 on the host", "scale=2" in (re.search(r"remote\[P2\]=.*?scale=\S+", A.get("H3") or "") or [""])[0])
        ck("guest change reached the host (gold 1234, item 9)", field(A.get("H4"), "gold") == "1234" and field(A.get("H4"), "item0") == "9")
        ck("plot cannot be moved backwards by a guest", field(A.get("H4"), "plot") == "50" and field(B.get("G4"), "plot") == "50")
        ck("host followed the guest's room change", field(A.get("H4"), "room") == "room_field1")
        ck("owned follower (Susie) hidden, unowned (Ralsei) visible", field(A.get("H3"), "followers") == "1v/1h")
        ck("pulled guest builds the room with the synced party (Ralsei follows, Susie hidden)", field(B.get("G2"), "followers") == "1v/1h")
        wa = re.findall(r"CLAIM result won=(\d) winner=P(\d)", ta); wb = re.findall(r"CLAIM result won=(\d) winner=P(\d)", tb)
        ck("claim: exactly one winner, both agree", len(wa) == 1 and len(wb) == 1 and wa[0][1] == wb[0][1] and wa[0][0] != wb[0][0])
        ck("custom mod event delivered", "EVENT test from P1: hello-from-host" in tb)
        ck("equipment: guest equips only Susie; host equips Kris + unplayed Ralsei", field(A.get("H3"), "eqslots") == "2" and field(B.get("G2"), "eqslots") == "1")
        ck("guest save attempt wrote nothing to disk", not any(f.startswith("filech") for f in os.listdir(os.path.join(LOCAL, "DELTARUNE_coopB"))))
    if scen == "smoke":
        ck("guest owns Noelle and got the host world (plot 10)", "P2:4r" in (B.get("G1") or "") and field(B.get("G1"), "plot") == "10")
        ck("Noelle not in the party (Light World start): her player watches", field(B.get("G1"), "spec") == "1")
        ck("host sees the guest as Noelle once she is in the party", "noelle" in (re.search(r"remote\[P2\]=\S+ spr=(\S+)", A.get("H2") or "") or [None, ""])[1])
        ck("guest followed into the Dark World room", field(B.get("G2"), "room") == "room_dw_castle_area_1" and field(B.get("G2"), "dark") == "1")
        ck("guest wears Noelle's Dark World sprites", "noelle" in (field(B.get("G2"), "spr") or "") and "_dw" in (field(B.get("G2"), "spr") or ""))
        ck("remote players have matching scale on both sides", field(B.get("G2"), "scale") is not None and
           ("scale=" + field(B.get("G2"), "scale")) in (re.search(r"remote\[P2\]=.*?scale=\S+", A.get("H2") or "") or [""])[0])
    if scen == "lobby":
        LA, _ = dumps(os.path.join(LOCAL, "DELTARUNE_coopA", f"deltacoop_lobby_{GAME_PORT_BASE}.log"))
        LB, _ = dumps(os.path.join(LOCAL, "DELTARUNE_coopB", f"deltacoop_lobby_{GAME_PORT_BASE + 1}.log"))
        print("--- lobby dumps ---"); print("LA |", LA.get("LA")); print("LB |", LB.get("LB"))
        ck("two game processes alive at the end", alive == len(inst))
        ck("lobby: host chose chapter 1 + its save file", "chapter=1" in (LA.get("LA") or "") and "slot=0" in (LA.get("LA") or "") and "File 1" in (LA.get("LA") or ""))
        ck("lobby: guest could not take Kris, got Susie, is ready", "P1:1" in (LA.get("LA") or "") and "P2:2r" in (LA.get("LA") or ""))
        ck("lobby: guest sees the same lobby", "chapter=1" in (LB.get("LB") or "") and "P2:2r" in (LB.get("LB") or ""))
        ck("both launched the chapter and the session is active", field(A.get("C1"), "active") == "1" and field(B.get("C1"), "active") == "1")
        ck("host auto-loaded the chosen save (plot 36, gold 321)", field(A.get("C1"), "plot") == "36" and field(A.get("C1"), "gold") == "321")
        ck("guest got the host's save in memory (plot 36, gold 321)", field(B.get("C1"), "plot") == "36" and field(B.get("C1"), "gold") == "321")
        ck("guest is in the host's room; Susie is not in this save's party, so the guest watches",
           field(B.get("C1"), "room") == "room_krisroom" and field(B.get("C1"), "party") == "1,0,0" and field(B.get("C1"), "spec") == "1")
        gsave = os.path.join(LOCAL, "DELTARUNE_coopB")
        ck("no save file was written on the guest's disk", not any(f.startswith("filech") for f in os.listdir(gsave)))
    extra = SCENARIO_CHECKS.get(scen)
    if extra: extra(ck, A, B, C, ta, tb, tc)
    print()
    for name, ok in checks: print(("PASS  " if ok else "FAIL  ") + name)
    bad = sum(1 for _, ok in checks if not ok)
    print(f"\n{len(checks) - bad}/{len(checks)} checks passed")
    if bad or "--keep" in sys.argv:
        print("logs:", *[i["log"] for i in inst], os.path.join(DEV, "sidecar_A.log"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
