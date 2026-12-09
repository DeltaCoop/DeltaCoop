"""Dev helper: fill the Windows folder picker opened by the launcher and confirm it.
    python tools/folder_dialog.py "<folder path>"
Finds the launcher's dialog (#32770), sets the folder edit box with WM_SETTEXT and presses the OK button (id 1)."""
import ctypes, ctypes.wintypes as wt, sys, time
u32 = ctypes.windll.user32
k32 = ctypes.windll.kernel32
PROTO = ctypes.WINFUNCTYPE(ctypes.c_bool, wt.HWND, wt.LPARAM)

def cls(h):
    b = ctypes.create_unicode_buffer(256); u32.GetClassNameW(h, b, 256); return b.value

def launcher_pids():
    import subprocess
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq DeltaCoopLauncher.exe", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    return {int(l.split('","')[1]) for l in out.strip().splitlines() if l.startswith('"')}

def find_dialog():
    pids = launcher_pids(); found = []
    def cb(h, _):
        pid = wt.DWORD(); u32.GetWindowThreadProcessId(h, ctypes.byref(pid))
        if pid.value in pids and cls(h) == "#32770" and u32.IsWindowVisible(h): found.append(h)
        return True
    u32.EnumWindows(PROTO(cb), 0)
    return found[0] if found else None

def children(h):
    out = []
    def cb(c, _): out.append(c); return True
    u32.EnumChildWindows(h, PROTO(cb), 0)
    return out

path = sys.argv[1]
for _ in range(40):
    d = find_dialog()
    if d: break
    time.sleep(0.25)
else:
    sys.exit("dialog not found")
edits = [c for c in children(d) if cls(c) == "Edit" and u32.IsWindowVisible(c)]
if not edits: sys.exit("no edit box")
u32.SendMessageW(edits[-1], 0x000C, 0, ctypes.c_wchar_p(path))   # WM_SETTEXT
time.sleep(0.3)
ok = u32.GetDlgItem(d, 1)
u32.SendMessageW(ok, 0x00F5, 0, 0)                                  # BM_CLICK
time.sleep(0.8)
if find_dialog():  # the picker navigates into the folder on the first OK; confirm again
    u32.SendMessageW(u32.GetDlgItem(find_dialog(), 1), 0x00F5, 0, 0)
print("submitted", path)
