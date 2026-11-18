# Virtual-desktop feasibility probe (documented API only: IVirtualDesktopManager).
# Creates two tiny windows titled "DeltaCoop probe", tries to move them to another virtual
# desktop, reports the result, and closes them. Changes no settings, installs nothing.
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\vd_probe.ps1
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[ComImport, Guid("a5cd92ff-29be-454c-8d04-d82879fb3f1b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IVirtualDesktopManager {
    [PreserveSig] int IsWindowOnCurrentVirtualDesktop(IntPtr hwnd, out bool onCurrent);
    [PreserveSig] int GetWindowDesktopId(IntPtr hwnd, out Guid desktop);
    [PreserveSig] int MoveWindowToDesktop(IntPtr hwnd, ref Guid desktop);
}
public static class VD {
    static IVirtualDesktopManager M() { return (IVirtualDesktopManager)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("aa509086-5ca9-4c25-8f95-589d3c07b48a"))); }
    public static string Where(IntPtr h) { Guid g; int hr = M().GetWindowDesktopId(h, out g); return hr == 0 ? g.ToString() : ("hr=0x" + hr.ToString("X8")); }
    public static string Move(IntPtr h, Guid g) { int hr = M().MoveWindowToDesktop(h, ref g); return hr == 0 ? "OK" : ("hr=0x" + hr.ToString("X8")); }
    public static bool OnCurrent(IntPtr h) { bool b; M().IsWindowOnCurrentVirtualDesktop(h, out b); return b; }
    [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string title);
}
public class QuietForm : System.Windows.Forms.Form {
    protected override bool ShowWithoutActivation { get { return true; } }
}
'@
$raw = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VirtualDesktops').VirtualDesktopIDs
$ids = @(); for ($i = 0; $i -lt $raw.Length; $i += 16) { $ids += [Guid]::new([byte[]]$raw[$i..($i + 15)]) }
"desktops: " + ($ids -join ', ')

# A: our own window
$f = [QuietForm]::new(); $f.Text = 'DeltaCoop probe A'; $f.Width = 160; $f.Height = 60; $f.StartPosition = 'Manual'; $f.Left = 0; $f.Top = 0
$f.Show(); [System.Windows.Forms.Application]::DoEvents()
$hA = $f.Handle
$deskA = [VD]::Where($hA)
"A (own window): on desktop $deskA, current=$([VD]::OnCurrent($hA))"
$other = $ids | Where-Object { $_.ToString() -ne $deskA } | Select-Object -First 1
if ($other) {
    "A move to $other -> " + [VD]::Move($hA, $other)
    Start-Sleep -Milliseconds 300; [System.Windows.Forms.Application]::DoEvents()
    "A now on $([VD]::Where($hA)), current=$([VD]::OnCurrent($hA))"
}

# B: a window of ANOTHER process (stands in for a game window)
$child = Start-Process powershell -PassThru -WindowStyle Minimized -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'vd_probe_child.ps1')
$hB = [IntPtr]::Zero
for ($i = 0; $i -lt 150 -and $hB -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 100; $hB = (Get-Process -Id $child.Id).MainWindowHandle }
if ($hB -ne [IntPtr]::Zero -and $other) {
    "B (other process): on $([VD]::Where($hB))"
    "B move to $other -> " + [VD]::Move($hB, $other)
    Start-Sleep -Milliseconds 300
    "B now on $([VD]::Where($hB))"
} else { "B: window not found" }

$f.Close(); $f.Dispose()
if (-not $child.HasExited) { Stop-Process -Id $child.Id -Force }
"probe windows closed"
