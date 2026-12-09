"""Dev helper: screenshot / send keys / click a top-level window found by exact title (PrintWindow, no focus change).
   python tools/winshot.py shot "DeltaCoop Launcher" out.png
   python tools/winshot.py click "DeltaCoop Launcher" X Y      (client coordinates, CSS pixels * DPI scale)
   python tools/winshot.py key "DeltaCoop Launcher" right"""
import ctypes, ctypes.wintypes as wt, struct, sys, time, zlib
u32 = ctypes.windll.user32; g32 = ctypes.windll.gdi32
u32.SetProcessDPIAware()

def find_by_exe(exe_name):
    """The visible top-level window of a process with this exact image name (never any other app's window)."""
    import subprocess
    out = subprocess.run(["tasklist", "/FI", f"IMAGENAME eq {exe_name}", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    pids = {int(l.split('","')[1]) for l in out.strip().splitlines() if l.startswith('"')}
    found = []
    proto = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)
    def cb(h, _):
        pid = wt.DWORD(); u32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        if pid.value in pids and u32.IsWindowVisible(h): found.append(h)
        return True
    u32.EnumWindows(proto(cb), 0)
    return found[0] if found else 0

def find(title):
    # "exe:<image name>" selects the window of that process only (GPUI windows have no title).
    h = find_by_exe(title[4:]) if title.startswith("exe:") else u32.FindWindowW(None, title)
    if not h: sys.exit(f"window '{title}' not found")
    return h

def png(path, w, h, bgra):
    raw = b"".join(b"\0" + bytes(x for i in range(w) for x in (bgra[(y*w+i)*4+2], bgra[(y*w+i)*4+1], bgra[(y*w+i)*4])) for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 6)) + ch(b"IEND", b""))

def shot(h, path):
    r = wt.RECT(); u32.GetClientRect(h, ctypes.byref(r)); w, hh = r.right, r.bottom
    hdc = u32.GetDC(h); mdc = g32.CreateCompatibleDC(hdc); bmp = g32.CreateCompatibleBitmap(hdc, w, hh); g32.SelectObject(mdc, bmp)
    u32.PrintWindow(h, mdc, 3)
    class BIH(ctypes.Structure): _fields_ = [("a", wt.DWORD), ("w", ctypes.c_long), ("h", ctypes.c_long), ("p", wt.WORD), ("b", wt.WORD), ("c", wt.DWORD), ("s", wt.DWORD), ("x", ctypes.c_long), ("y", ctypes.c_long), ("u", wt.DWORD), ("i", wt.DWORD)]
    bi = BIH(40, w, -hh, 1, 32, 0, 0, 0, 0, 0, 0); buf = ctypes.create_string_buffer(w * hh * 4)
    g32.GetDIBits(mdc, bmp, 0, hh, buf, ctypes.byref(bi), 0)
    g32.DeleteObject(bmp); g32.DeleteDC(mdc); u32.ReleaseDC(h, hdc)
    png(path, w, hh, buf.raw); print(path, w, hh)

def child_render(h):
    """WebView2 input goes to its Chrome_RenderWidgetHostHWND child."""
    found = []
    proto = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)
    def cb(c, _):
        n = ctypes.create_unicode_buffer(256); u32.GetClassNameW(c, n, 256)
        if n.value == "Chrome_RenderWidgetHostHWND": found.append(c)
        return True
    u32.EnumChildWindows(h, proto(cb), 0)
    return found[0] if found else h

if __name__ == "__main__":
    cmd, title = sys.argv[1], sys.argv[2]; h = find(title)
    if cmd == "shot":
        # PrintWindow occasionally returns an all-black frame for a DirectX window: retry a few times.
        # GPUI stops presenting while its window is covered: show it on top (without focus) for the capture.
        if u32.IsIconic(h): u32.ShowWindow(h, 4)  # SW_SHOWNOACTIVATE
        u32.SetWindowPos(h, -1, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # HWND_TOPMOST, NOSIZE|NOMOVE|NOACTIVATE
        time.sleep(0.5)
        for attempt in range(5):
            shot(h, sys.argv[3])
            data = open(sys.argv[3], "rb").read()
            if len(data) > 12000: break
            time.sleep(0.6)
        u32.SetWindowPos(h, -2, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010)  # back to HWND_NOTOPMOST
    elif cmd == "click":
        x, y = int(sys.argv[3]), int(sys.argv[4]); c = child_render(h); lp = (y << 16) | x
        u32.PostMessageW(c, 0x200, 0, lp); time.sleep(0.05); u32.PostMessageW(c, 0x201, 1, lp); time.sleep(0.05); u32.PostMessageW(c, 0x202, 0, lp)
    elif cmd == "close":  # like Alt+F4 / the window's close button
        u32.PostMessageW(h, 0x0010, 0, 0)
    elif cmd == "resize":  # resize "<title>" W H
        u32.SetWindowPos(h, 0, 0, 0, int(sys.argv[3]), int(sys.argv[4]), 0x0002 | 0x0004 | 0x0010)  # NOMOVE|NOZORDER|NOACTIVATE
    elif cmd == "wheel":  # wheel "<title>" <notches, negative = down>
        n = int(sys.argv[3]); c = child_render(h)
        r = wt.RECT(); u32.GetWindowRect(h, ctypes.byref(r)); x, y = r.left + 480, r.top + 400
        u32.PostMessageW(c, 0x020A, (n * 120 & 0xFFFF) << 16, (y << 16) | (x & 0xFFFF))
    elif cmd == "key":
        vk = {"left": 0x25, "right": 0x27, "up": 0x26, "down": 0x28, "enter": 0x0D, "esc": 0x1B}[sys.argv[3]]; c = child_render(h)
        u32.PostMessageW(c, 0x100, vk, 1); time.sleep(0.05); u32.PostMessageW(c, 0x101, vk, 0xC0000001)
