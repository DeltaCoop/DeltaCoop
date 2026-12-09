import ctypes, ctypes.wintypes as wt, os, time, struct, zlib, subprocess
# Dev test helper for the launcher's managed copy (adapted from the copy-launch experiment's tools).
EXP = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_runs")
COPY = os.path.join(os.environ["LOCALAPPDATA"], "DeltaCoop", "Game")
LOG = os.path.join(EXP, "game_ops.log")
REAL_SAVES = os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE")
TEST_SAVES = os.path.join(os.environ["LOCALAPPDATA"], "DELTARUNE_DeltaCoop")
k32 = ctypes.windll.kernel32; u32 = ctypes.windll.user32; g32 = ctypes.windll.gdi32
def log(msg):
    line = time.strftime("%Y-%m-%dT%H:%M:%S") + " " + msg
    open(LOG, "a", encoding="utf-8").write(line + "\n"); print(line, flush=True)
class PE(ctypes.Structure):
    _fields_ = [("dwSize", wt.DWORD), ("cntUsage", wt.DWORD), ("th32ProcessID", wt.DWORD), ("th32DefaultHeapID", ctypes.c_void_p),
                ("th32ModuleID", wt.DWORD), ("cntThreads", wt.DWORD), ("th32ParentProcessID", wt.DWORD), ("pcPriClassBase", ctypes.c_long),
                ("dwFlags", wt.DWORD), ("szExeFile", ctypes.c_wchar * 260)]
k32.CreateToolhelp32Snapshot.restype = wt.HANDLE
def exe_of(pid):
    h = k32.OpenProcess(0x1000, False, pid)
    if not h: return ""
    try:
        buf = ctypes.create_unicode_buffer(1024); n = wt.DWORD(1024)
        return buf.value if k32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)) else ""
    finally: k32.CloseHandle(h)
def deltarune_procs():
    """[(pid, image path)] of every process named DELTARUNE.exe."""
    snap = k32.CreateToolhelp32Snapshot(2, 0); out = []; e = PE(); e.dwSize = ctypes.sizeof(PE)
    ok = k32.Process32FirstW(snap, ctypes.byref(e))
    while ok:
        if e.szExeFile.lower() == "deltarune.exe": out.append((e.th32ProcessID, exe_of(e.th32ProcessID)))
        ok = k32.Process32NextW(snap, ctypes.byref(e))
    k32.CloseHandle(snap); return out
def is_copy(path): return os.path.normcase(path).startswith(os.path.normcase(COPY) + os.sep)
def copy_pids(): return [p for p, path in deltarune_procs() if is_copy(path)]
def kill_copy():
    for p in copy_pids():
        h = k32.OpenProcess(0x0001, False, p)
        if h: k32.TerminateProcess(h, 1); k32.CloseHandle(h); log(f"terminated copy process pid={p}")
def snap_dir(d):
    if not os.path.isdir(d): return None
    return {f: (os.stat(os.path.join(d, f)).st_size, os.stat(os.path.join(d, f)).st_mtime_ns) for f in sorted(os.listdir(d))}
def cmdline(pid):
    r = subprocess.run(["powershell", "-NoProfile", "-Command", f"(Get-CimInstance Win32_Process -Filter 'ProcessId={pid}').CommandLine"], capture_output=True, text=True)
    return r.stdout.strip()
