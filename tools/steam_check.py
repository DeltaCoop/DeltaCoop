"""Dev check on the REAL installation with the STEAM backend (one machine):
starts the packaged sidecar, launches the installed (patched) game, opens the lobby
from the chapter select, creates a Steam lobby, takes a screenshot, then closes.
It never starts a chapter and never loads or writes a save.
    python tools/steam_check.py <out.png>"""
import json, os, subprocess, sys, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PKG = os.path.join(ROOT, "builds", "package", "DeltaCoop")
LOCAL = os.environ["LOCALAPPDATA"]
game = json.load(open(os.path.join(LOCAL, "DeltaCoop", "manifest.json"), encoding="utf-8-sig"))["game"]
out = os.path.abspath(sys.argv[1])
log = os.path.join(LOCAL, "DELTARUNE", "deltacoop_lobby_27060.log")
if os.path.exists(log): os.remove(log)
sys.path.insert(0, os.path.join(ROOT, "tools"))
import coop_test
# a running DeltaCoop (the player's own sidecar) is never stopped: with port 27060 taken, nothing starts
if not coop_test.port_free(27060): sys.exit("port 27060 is in use (a DeltaCoop sidecar is running) - close it yourself first; nothing started")
slog = open(os.path.join(ROOT, "builds", "dev", "steam_check_sidecar.log"), "w")
side = subprocess.Popen([os.path.join(PKG, "sidecar", "DeltaCoopSidecar.exe"), "run", "--backend", "steam", "--game-port", "27060"],
                        stdout=slog, stderr=subprocess.STDOUT, cwd=os.path.join(PKG, "sidecar"))
time.sleep(3)
env = dict(os.environ, DELTACOOP_PORT="27060",
           DELTACOOP_LTEST="until:linked;wait:60;select;wait:30;open;create;until:phase:2;wait:40;pick:1;wait:40;dump:S1;wait:9000")
gproc = subprocess.Popen([os.path.join(game, "DELTARUNE.exe")], cwd=game, env=env)
time.sleep(16)
ps = r'''
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W { [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public struct RECT { public int L, T, R, B; } }
"@
$p = Get-Process DELTARUNE -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if ($p) {
  [W]::SetForegroundWindow($p.MainWindowHandle) | Out-Null; Start-Sleep -Milliseconds 2500
  $r = New-Object W+RECT; [W]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
  $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
  $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
  $bmp.Save("OUT"); "screenshot saved"
} else { "no game window" }
'''.replace("OUT", out)
print(subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True, text=True).stdout.strip())
gproc.kill()                            # only the game this script started
side.kill(); slog.close()
time.sleep(0.5)
if os.path.exists(log):
    for l in open(log, encoding="utf-8", errors="ignore").read().splitlines():
        if "DUMP" in l: print(l)
    os.remove(log)                      # leave the real save folder exactly as it was
import re
for line in open(os.path.join(ROOT, "builds", "dev", "steam_check_sidecar.log"), encoding="utf-8", errors="ignore"):
    print(re.sub(r"\b7656\d{13}\b", "<steamid>", line.rstrip()))
