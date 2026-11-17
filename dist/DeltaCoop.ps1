<#
  DeltaCoop.ps1 — install / uninstall / play / status for the DELTARUNE co-op mod.

    .\DeltaCoop.ps1 install     patch your DELTARUNE (chapter select + chapters 1-5)
    .\DeltaCoop.ps1 play        start the helper (sidecar) and the game together
    .\DeltaCoop.ps1 uninstall   restore the original game files from the backup
    .\DeltaCoop.ps1 status      show what is installed

  Safety:
   - Original files are copied to %LOCALAPPDATA%\DeltaCoop\backups\ (outside the Steam
     folder) BEFORE anything is changed; manifest.json records every file + SHA-256.
   - Patching always starts from the backed-up original, so re-installing/updating is safe.
   - Save files are never modified by this script. Every "play" makes a dated copy of
     your save folder first (the 10 most recent copies are kept).
   - Steam's "Verify integrity of game files" also restores the original game.
  This package contains NO game files; it patches your own copy.
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][ValidateSet('install', 'uninstall', 'play', 'status')][string]$Command = 'status',
    [ValidateSet('steam', 'udp')][string]$Backend = 'steam',
    [int]$GamePort = 27060,
    [int]$PeerPort = 27050,
    [string]$GameDir = ''
)
$ErrorActionPreference = 'Stop'
$root      = $PSScriptRoot
$patcher   = Join-Path $root 'patcher\DeltaCoopPatcher.exe'
$umt       = Join-Path $root 'patcher\umt'
$mod       = Join-Path $root 'mod'
$sidecar   = Join-Path $root 'sidecar\DeltaCoopSidecar.exe'
$dataRoot  = Join-Path $env:LOCALAPPDATA 'DeltaCoop'
$backupDir = Join-Path $dataRoot 'backups'
$manifestPath = Join-Path $dataRoot 'manifest.json'
$targets = @(
    @{ rel = 'data.win'; target = 'launcher' },
    @{ rel = 'chapter1_windows\data.win'; target = 'chapter1' },
    @{ rel = 'chapter2_windows\data.win'; target = 'chapter2' },
    @{ rel = 'chapter3_windows\data.win'; target = 'chapter3' },
    @{ rel = 'chapter4_windows\data.win'; target = 'chapter4' },
    @{ rel = 'chapter5_windows\data.win'; target = 'chapter5' }
)

function Info($m) { Write-Host "[DeltaCoop] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[DeltaCoop] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[DeltaCoop] $m" -ForegroundColor Yellow }
function Die($m)  { Write-Host "[DeltaCoop] ERROR: $m" -ForegroundColor Red; exit 1 }
function Sha($p)  { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }

function Find-Game {
    if ($GameDir -and (Test-Path (Join-Path $GameDir 'DELTARUNE.exe'))) { return (Resolve-Path $GameDir).Path }
    $steam = $null
    foreach ($key in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        try {
            $p = Get-ItemProperty -Path $key -ErrorAction Stop
            $c = $p.SteamPath; if (-not $c) { $c = $p.InstallPath }
            if ($c -and (Test-Path $c)) { $steam = (Resolve-Path $c).Path; break }
        } catch { }
    }
    if (-not $steam) { Die "Steam not found. Pass -GameDir <path to DELTARUNE folder>." }
    $libs = New-Object System.Collections.Generic.List[string]
    $libs.Add($steam)
    foreach ($vdf in @((Join-Path $steam 'steamapps\libraryfolders.vdf'), (Join-Path $steam 'config\libraryfolders.vdf'))) {
        if (Test-Path $vdf) {
            foreach ($line in Get-Content -LiteralPath $vdf) {
                $m = [regex]::Match($line, '"path"\s*"([^"]+)"')
                if ($m.Success) { $libs.Add(($m.Groups[1].Value -replace '\\\\', '\')) }
            }
        }
    }
    foreach ($lib in ($libs | Select-Object -Unique)) {
        $cand = Join-Path $lib 'steamapps\common\DELTARUNE'
        if (Test-Path (Join-Path $cand 'DELTARUNE.exe')) { return $cand }
    }
    Die "DELTARUNE is not installed in any Steam library. Pass -GameDir <path>."
}

function Read-Manifest {
    if (Test-Path $manifestPath) { return (Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json) }
    return $null
}

function Stop-Running {
    $procs = @(Get-Process -Name 'DELTARUNE', 'DeltaCoopSidecar' -ErrorAction SilentlyContinue)
    if ($procs.Count -gt 0) {
        Warn "Closing $($procs.Count) running DELTARUNE / helper process(es)..."
        foreach ($p in $procs) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop; $p.WaitForExit(4000) | Out-Null } catch { } }
        Start-Sleep -Milliseconds 500
    }
}

function Do-Install {
    foreach ($p in @($patcher, $umt, $mod)) { if (-not (Test-Path $p)) { Die "package file missing: $p (re-extract the zip)" } }
    $game = Find-Game
    Info "Game: $game"
    Stop-Running
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $old = Read-Manifest
    $entries = @()
    foreach ($t in $targets) {
        $file = Join-Path $game $t.rel
        if (-not (Test-Path $file)) { Warn "skipping $($t.rel) (not present in this install)"; continue }
        $cur = Sha $file
        $prev = $null
        if ($old) { $prev = $old.files | Where-Object { $_.rel -eq $t.rel } | Select-Object -First 1 }
        $backup = $null; $origHash = $null
        if ($prev -and (Test-Path $prev.backup) -and ($cur -eq $prev.patchedSha256 -or $cur -eq $prev.originalSha256)) {
            # Already ours (or already original): keep using the existing backup of the original.
            $backup = $prev.backup; $origHash = $prev.originalSha256
        } else {
            # First install, or the game was updated / changed by something else: this file is the new "original".
            $origHash = $cur
            $backup = Join-Path $backupDir ($origHash.Substring(0, 16) + '_' + ($t.rel -replace '[\\/]', '_'))
            if (-not (Test-Path $backup)) { Copy-Item -LiteralPath $file -Destination $backup }
            if ((Sha $backup) -ne $origHash) { Die "backup verification failed for $($t.rel); nothing was changed" }
        }
        $tmp = "$file.deltacoop.tmp"
        Info "Patching $($t.rel) ..."
        & $patcher --in $backup --out $tmp --mod $mod --target $t.target --umt $umt | Out-Null
        if ($LASTEXITCODE -ne 0) { if (Test-Path $tmp) { Remove-Item $tmp -Force }; Die "patching $($t.rel) failed (exit $LASTEXITCODE). The game file was not modified." }
        try { Move-Item -LiteralPath $tmp -Destination $file -Force }
        catch { Remove-Item $tmp -Force -ErrorAction SilentlyContinue; Die "cannot replace $file - is the game or Steam using it? ($($_.Exception.Message))" }
        $entries += [pscustomobject]@{ rel = $t.rel; file = $file; backup = $backup; originalSha256 = $origHash; patchedSha256 = (Sha $file) }
        # Write the manifest after every file, so an interrupted install can still be undone.
        [pscustomobject]@{ game = $game; installed = (Get-Date).ToString('s'); files = $entries } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $manifestPath -Encoding utf8
    }
    Ok "Installed ($($entries.Count) files). Backups + manifest: $dataRoot"
    Ok "Start with:  .\DeltaCoop.ps1 play   (or Play.cmd)"
}

function Do-Uninstall {
    $m = Read-Manifest
    if (-not $m) { Warn "Nothing to uninstall (no manifest at $manifestPath)."; return }
    Stop-Running
    $n = 0
    foreach ($f in $m.files) {
        if (-not (Test-Path $f.backup)) { Warn "backup missing for $($f.rel) - use Steam > Verify integrity of game files"; continue }
        if ((Sha $f.backup) -ne $f.originalSha256) { Warn "backup of $($f.rel) is damaged - use Steam > Verify integrity"; continue }
        Copy-Item -LiteralPath $f.backup -Destination $f.file -Force
        if ((Sha $f.file) -eq $f.originalSha256) { $n++ } else { Warn "could not verify restored $($f.rel)" }
    }
    Remove-Item -LiteralPath $manifestPath -Force
    Ok "Restored $n original file(s). (Backups are kept in $backupDir.)"
}

function Do-Status {
    $m = Read-Manifest
    if (-not $m) { Info "Not installed."; return }
    Info "Installed $($m.installed) into $($m.game)"
    foreach ($f in $m.files) {
        $state = 'MISSING'
        if (Test-Path $f.file) {
            $h = Sha $f.file
            if ($h -eq $f.patchedSha256) { $state = 'patched' } elseif ($h -eq $f.originalSha256) { $state = 'original' } else { $state = 'CHANGED (game update?) - run install again' }
        }
        Write-Host ("  {0,-28} {1}" -f $f.rel, $state)
    }
}

function Backup-Saves {
    $saves = Join-Path $env:LOCALAPPDATA 'DELTARUNE'
    if (-not (Test-Path $saves)) { return }
    $dst = Join-Path $dataRoot ('saves\' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    Copy-Item -Path (Join-Path $saves '*') -Destination $dst -Recurse -Force
    $all = @(Get-ChildItem -LiteralPath (Join-Path $dataRoot 'saves') -Directory | Sort-Object Name -Descending)
    if ($all.Count -gt 10) { $all | Select-Object -Skip 10 | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force } }
    Info "Save folder copied to $dst"
}

function Do-Play {
    $m = Read-Manifest
    if (-not $m) { Die "Not installed yet. Run:  .\DeltaCoop.ps1 install" }
    if (-not (Test-Path $sidecar)) { Die "package file missing: $sidecar" }
    $game = $m.game
    $stale = $m.files | Where-Object { (Test-Path $_.file) -and ((Sha $_.file) -ne $_.patchedSha256) }
    if ($stale) { Warn "Some game files changed since install (game update?). Run '.\DeltaCoop.ps1 install' again." }
    Stop-Running
    Backup-Saves
    $logDir = Join-Path $dataRoot 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $out = Join-Path $logDir "sidecar_$stamp.out.log"; $err = Join-Path $logDir "sidecar_$stamp.err.log"
    $sideArgs = @('run', '--backend', $Backend, '--game-port', "$GamePort", '--peer-port', "$PeerPort")
    Info "Starting the helper ($Backend)..."
    $side = Start-Process -FilePath $sidecar -ArgumentList $sideArgs -WorkingDirectory (Split-Path $sidecar) -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -WindowStyle Hidden
    Start-Sleep -Milliseconds 1500
    if ($side.HasExited) { Die "the helper stopped immediately (is Steam running?). See $out / $err" }
    Info "Starting DELTARUNE..."
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $game 'DELTARUNE.exe'
    $psi.WorkingDirectory = $game
    $psi.UseShellExecute = $false
    $psi.EnvironmentVariables['DELTACOOP_PORT'] = "$GamePort"
    [System.Diagnostics.Process]::Start($psi) | Out-Null
    Ok "Running. In the chapter select choose 'Multiplayer'.  Logs: $logDir"
    Write-Host "[DeltaCoop] This window closes the helper when the game exits (or press Ctrl+C)." -ForegroundColor Yellow
    Start-Sleep -Seconds 8
    # The game re-launches itself when a chapter starts, so wait until no DELTARUNE process is left.
    while (@(Get-Process -Name 'DELTARUNE' -ErrorAction SilentlyContinue).Count -gt 0) { Start-Sleep -Seconds 2 }
    Start-Sleep -Seconds 2
    if (@(Get-Process -Name 'DELTARUNE' -ErrorAction SilentlyContinue).Count -eq 0) {
        try { if (-not $side.HasExited) { Stop-Process -Id $side.Id -Force } } catch { }
        Ok "Game closed; helper stopped."
    }
}

switch ($Command) {
    'install'   { Do-Install }
    'uninstall' { Do-Uninstall }
    'play'      { Do-Play }
    'status'    { Do-Status }
}
