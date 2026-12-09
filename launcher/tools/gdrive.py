# drive.py launch | keys <k1,k2,...> | shot <name> | peak [secs] | state | kill
import os, sys, time, struct, zlib, subprocess
sys.path.insert(0, os.path.dirname(__file__)); from gcommon import *
VK = {"z": 0x5A, "x": 0x58, "c": 0x43, "enter": 0x0D, "up": 0x26, "down": 0x28, "left": 0x25, "right": 0x27, "esc": 0x1B, "shift": 0x10}
SC = {"z": 0x2C, "x": 0x2D, "c": 0x2E, "enter": 0x1C, "up": 0x48, "down": 0x50, "left": 0x4B, "right": 0x4D, "esc": 0x01, "shift": 0x2A}
def windows():
    out = []; proto = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM); pids = set(copy_pids())
    def cb(h, _):
        pid = wt.DWORD(); u32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        if pid.value in pids and u32.IsWindowVisible(h):
            t = ctypes.create_unicode_buffer(256); u32.GetWindowTextW(h, t, 256); out.append((h, pid.value, t.value))
        return True
    u32.EnumWindows(proto(cb), 0); return out
def key(h, k, hold=0.08):
    ext = 0x01000000 if k in ("up", "down", "left", "right") else 0
    u32.PostMessageW(h, 0x100, VK[k], 1 | (SC[k] << 16) | ext); time.sleep(hold)
    u32.PostMessageW(h, 0x101, VK[k], 1 | (SC[k] << 16) | ext | 0xC0000000); time.sleep(0.12)
def png(path, w, h, bgra):
    raw = b"".join(b"\0" + bytes(x for i in range(w) for x in (bgra[(y*w+i)*4+2], bgra[(y*w+i)*4+1], bgra[(y*w+i)*4])) for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 6)) + ch(b"IEND", b""))
def shot(h, name):
    r = wt.RECT(); u32.GetClientRect(h, ctypes.byref(r)); w, hh = r.right, r.bottom
    hdc = u32.GetDC(h); mdc = g32.CreateCompatibleDC(hdc); bmp = g32.CreateCompatibleBitmap(hdc, w, hh); g32.SelectObject(mdc, bmp)
    u32.PrintWindow(h, mdc, 3)  # PW_CLIENTONLY | PW_RENDERFULLCONTENT
    class BIH(ctypes.Structure): _fields_ = [("a", wt.DWORD), ("w", ctypes.c_long), ("h", ctypes.c_long), ("p", wt.WORD), ("b", wt.WORD), ("c", wt.DWORD), ("s", wt.DWORD), ("x", ctypes.c_long), ("y", ctypes.c_long), ("u", wt.DWORD), ("i", wt.DWORD)]
    bi = BIH(40, w, -hh, 1, 32, 0, 0, 0, 0, 0, 0); buf = ctypes.create_string_buffer(w * hh * 4)
    g32.GetDIBits(mdc, bmp, 0, hh, buf, ctypes.byref(bi), 0)
    g32.DeleteObject(bmp); g32.DeleteDC(mdc); u32.ReleaseDC(h, hdc)
    p = os.path.join(EXP, "run1", name + ".png"); os.makedirs(os.path.dirname(p), exist_ok=True); png(p, w, hh, buf.raw)
    log(f"screenshot {p} ({w}x{hh})"); return p
def main():
    pass
    cmd = sys.argv[1]
    if cmd == "launch":
        exe = os.path.join(COPY, "DELTARUNE.exe")
        p = subprocess.Popen([exe], cwd=COPY, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        log(f"LAUNCH {exe} cwd={COPY} pid={p.pid}"); return
    if cmd == "kill": kill_copy(); return
    ws = windows()
    if cmd == "state": log(f"state: copy pids={copy_pids()} windows={ws}"); return
    if not ws: print("no copy window"); return
    h = ws[0][0]
    if cmd == "keys":
        for k in sys.argv[2].split(","):
            if k.startswith("w"): time.sleep(float(k[1:]))
            else: key(h, k)
        log(f"keys {sys.argv[2]} -> hwnd {h}")
    elif cmd == "shot": shot(h, sys.argv[2])
    elif cmd == "peak":
        r = subprocess.run([os.path.join(EXP, "tools", "audiopeak", "bin_out", "AudioPeak.exe"), str(ws[0][1]), sys.argv[2] if len(sys.argv) > 2 else "3"], capture_output=True, text=True)
        log("audio " + r.stdout.strip())
main()
