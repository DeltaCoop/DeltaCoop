# run_poc.ps1 — launch the DeltaCoop 2-instance PoC on ONE machine (loopback).
# Starts host + client sidecars and two patched DELTARUNE instances, each talking
# to its own sidecar. To SEE each other, bring both instances into the SAME
# overworld room (so obj_mainchara exists and positions flow).
#
# Prereqxs: run the patcher first to produce builds/poc/smoke/data.win (patched),
# and ensure builds/poc/smoke/ has the full chapter payload (lang/, *.ogg, etc.).
# See docs/phase1/BUILD_AND_INSTALL.md.
#
# NOTE (one-machine limitation): both instances share DELTARUNE's save directory
# (%LOCALAPPDATA%\DELTARUNE). Fine for a quick walk-around test; the real design
# target is two separate machines. Do not SAVE on both simultaneously.

param(
    [string]$Root  = "C:\projects\DeltaCoop",
    [int]$PeerPort = 27050,
    [int]$GamePortA = 27060,
    [int]$GamePortB = 27061
)

$sideDll = Join-Path $Root "src\sidecar\bin\Release\net10.0\DeltaCoopSidecar.dll"
$smoke   = Join-Path $Root "builds\poc\smoke"
$exe     = Join-Path $smoke "DELTARUNE.exe"

if (-not (Test-Path $sideDll)) { Write-Error "sidecar not built. Run: dotnet build -c Release $Root\src\sidecar"; exit 1 }
if (-not (Test-Path $exe))     { Write-Error "patched game not found at $exe (run the patcher + stage chapter assets)"; exit 1 }

Write-Host "Starting HOST sidecar  (peer :$PeerPort, game :$GamePortA)..."
$sideH = Start-Process dotnet -ArgumentList "`"$sideDll`"","host","--peer-port","$PeerPort","--game-port","$GamePortA" -PassThru -WindowStyle Minimized
Start-Sleep -Milliseconds 800
Write-Host "Starting CLIENT sidecar (-> 127.0.0.1:$PeerPort, game :$GamePortB)..."
$sideC = Start-Process dotnet -ArgumentList "`"$sideDll`"","join","--host","127.0.0.1","--peer-port","$PeerPort","--game-port","$GamePortB" -PassThru -WindowStyle Minimized
Start-Sleep -Milliseconds 800

function Start-Game([int]$port) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.WorkingDirectory = $smoke
    $psi.UseShellExecute = $false
    $psi.EnvironmentVariables["DELTACOOP_PORT"] = "$port"
    return [System.Diagnostics.Process]::Start($psi)
}

Write-Host "Launching game instance A (port $GamePortA) and B (port $GamePortB)..."
$gA = Start-Game $GamePortA
Start-Sleep -Milliseconds 1200
$gB = Start-Game $GamePortB

Write-Host ""
Write-Host "Both instances launched. Each shows the DeltaCoop HUD (top-left)."
Write-Host "Bring BOTH into the same overworld room to see each other's character."
Write-Host "Press Enter here to shut everything down..."
[void][System.Console]::ReadLine()

foreach ($p in @($gA,$gB,$sideH,$sideC)) { try { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force } } catch {} }
Write-Host "stopped."
