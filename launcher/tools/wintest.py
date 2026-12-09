"""Dev test: drives the launcher's custom title bar with REAL mouse input (SendInput), so Windows'
own hit-testing (WM_NCHITTEST -> HTCAPTION / HTMINBUTTON / HTMAXBUTTON / HTCLOSE) is exercised.
Selects the window by process image name only. Restores the cursor position afterwards.
   python tools/wintest.py <exe name> [--no-close]"""
import ctypes, ctypes.wintypes as wt, subprocess, sys, time
u32 = ctypes.windll.user32
u32.SetProcessDPIAware()

def find(exe):
    out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {exe}", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    pids = {int(l.split('","')[1]) for l in out.strip().splitlines() if l.startswith('"')}
    found = []
    proto = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)
    def cb(h, _):
        pid = wt.DWORD(); u32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        if pid.value in pids and u32.IsWindowVisible(h): found.append(h)
        return True
    u32.EnumWindows(proto(cb), 0)
    return found[0] if found else 0

def rect(h):
    r = wt.RECT(); u32.GetWindowRect(h, ctypes.byref(r)); return r.left, r.top, r.right, r.bottom

def move(x, y): u32.SetCursorPos(int(x), int(y)); time.sleep(0.04)
def down(): u32.mouse_event(0x0002, 0, 0, 0, 0); time.sleep(0.04)
def up(): u32.mouse_event(0x0004, 0, 0, 0, 0); time.sleep(0.04)
TARGET = [0]
def click(x, y):
    if not under_cursor_is(TARGET[0], x, y): raise SystemExit(f"refusing to click at {x},{y}: not the launcher window")
    move(x, y); move(x + 1, y); move(x, y); down(); up()

def wait(cond, secs=3.0):
    t = time.time()
    while time.time() - t < secs:
        if cond(): return True
        time.sleep(0.05)
    return cond()

def front(h):
    u32.ShowWindow(h, 9)  # SW_RESTORE
    # keep the window above everything for the test so real clicks can only land on it
    u32.SetWindowPos(h, -1, 0, 0, 0, 0, 0x0001 | 0x0002)  # HWND_TOPMOST, NOSIZE|NOMOVE
    u32.SetForegroundWindow(h); time.sleep(0.5)

def under_cursor_is(h, x, y):
    """Safety: the top-level window at (x, y) must be ours before any real click is sent there."""
    pt = wt.POINT(int(x), int(y))
    w = u32.WindowFromPoint(pt)
    return u32.GetAncestor(w, 2) == h  # GA_ROOT

def main():
    exe = sys.argv[1]
    h = find(exe)
    if not h: sys.exit("window not found")
    TARGET[0] = h
    dpi = u32.GetDpiForWindow(h) / 96.
    saved = wt.POINT(); u32.GetCursorPos(ctypes.byref(saved))
    results = []
    def check(name, ok): results.append((name, ok)); print(("PASS " if ok else "FAIL ") + name, flush=True)
    # title bar geometry (logical px): height 36, buttons 46 wide from the right: close, max, min
    def btn(i):  # 0 = close, 1 = max, 2 = min
        l, t, r, b = rect(h); return r - (23 + 46 * i) * dpi, t + 18 * dpi
    def caption():
        l, t, r, b = rect(h); return l + 420 * dpi, t + 18 * dpi
    try:
        front(h)
        # --- drag
        l0, t0, _, _ = rect(h)
        x, y = caption()
        if not under_cursor_is(h, x, y): raise SystemExit("refusing to drag: the title bar is not the top window there")
        move(x, y); down()
        for k in range(1, 21): move(x - 6 * k, y + 4 * k)
        up(); time.sleep(0.3)
        l1, t1, _, _ = rect(h)
        check(f"drag moves the window (by {l1 - l0},{t1 - t0}; expected about -120,+80)", abs((l1 - l0) + 120) <= 8 and abs((t1 - t0) - 80) <= 8)
        # --- buttons stay buttons: pressing on one and dragging away must not move the window
        l0, t0, _, _ = rect(h)
        x, y = btn(1)
        if not under_cursor_is(h, x, y): raise SystemExit("refusing: not the launcher window")
        move(x, y); down(); move(x - 200, y + 150); move(x - 300, y + 200); up(); time.sleep(0.3)
        l1, t1, _, _ = rect(h)
        check("press on a button then drag away does not move the window", (l1, t1) == (l0, t0) and not u32.IsZoomed(h))
        # --- maximize / restore with the button
        x, y = btn(1); click(x, y)
        check("maximize button maximizes", wait(lambda: u32.IsZoomed(h)))
        time.sleep(0.4)
        x, y = btn(1); click(x, y)
        check("same button restores", wait(lambda: not u32.IsZoomed(h)))
        time.sleep(0.4)
        # --- double-click on the caption
        x, y = caption()
        if not under_cursor_is(h, x, y): raise SystemExit("refusing: not the launcher window")
        move(x, y); down(); up(); time.sleep(0.05); down(); up()
        check("double-click on the title bar maximizes", wait(lambda: u32.IsZoomed(h)))
        time.sleep(0.4)
        x, y = caption()
        if not under_cursor_is(h, x, y): raise SystemExit("refusing: not the launcher window")
        move(x, y); down(); up(); time.sleep(0.05); down(); up()
        check("double-click again restores", wait(lambda: not u32.IsZoomed(h)))
        time.sleep(0.4)
        # --- minimize
        x, y = btn(2); click(x, y)
        check("minimize button minimizes", wait(lambda: u32.IsIconic(h)))
        front(h)
        check("window comes back from the taskbar", wait(lambda: not u32.IsIconic(h)))
        time.sleep(0.4)
        # --- close
        if "--no-close" not in sys.argv:
            x, y = btn(0); click(x, y)
            check("close button closes the window", wait(lambda: not u32.IsWindow(h), 5))
    finally:
        if u32.IsWindow(h): u32.SetWindowPos(h, -2, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # NOTOPMOST
        u32.SetCursorPos(saved.x, saved.y)
    print(f"{sum(ok for _, ok in results)}/{len(results)} passed")

main()
