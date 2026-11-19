"""Dev helper: open the patched launcher's lobby (dev copy A) and screenshot the game window.
    python tools/lobby_shot.py <out.png> [ltest-script]"""
import os, subprocess, sys, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
A = os.path.join(ROOT, "builds", "dev", "A")
SIDECAR = os.path.join(ROOT, "src", "sidecar", "bin", "Release", "net10.0", "DeltaCoopSidecar.exe")
out = os.path.abspath(sys.argv[1])
script = sys.argv[2] if len(sys.argv) > 2 else "until:linked;wait:60;select;wait:30;open;create;until:phase:2;wait:20;pick:1;wait:9000"
sys.path.insert(0, os.path.join(ROOT, "tools"))
import coop_test
coop_test.stop_test_processes()          # test copies and this repo's sidecar only - never a player's own
gport = coop_test.GAME_PORT_BASE
if not coop_test.port_free(gport): sys.exit(f"port {gport} is in use - nothing started")
side = subprocess.Popen([SIDECAR, "run", "--backend", "udp", "--peer-port", str(coop_test.PEER_PORT_BASE), "--game-port", str(gport), "--name", "Host"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=os.path.dirname(SIDECAR))
env = dict(os.environ, DELTACOOP_PORT=str(gport), DELTACOOP_LTEST=script)
game = subprocess.Popen([os.path.join(A, "DELTARUNE.exe")], cwd=A, env=env)
time.sleep(float(sys.argv[3]) if len(sys.argv) > 3 else 13)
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
  [W]::SetForegroundWindow($p.MainWindowHandle) | Out-Null; Start-Sleep -Milliseconds 600
  $r = New-Object W+RECT; [W]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
  $w = $r.R - $r.L; $h = $r.B - $r.T
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
  $bmp.Save("OUT"); "saved $w x $h"
} else { "no window" }
'''.replace("OUT", out)
print(subprocess.run(["powershell", "-NoProfile", "-Command", ps], capture_output=True, text=True).stdout.strip())
game.kill()                             # only the game this script started
side.kill()
