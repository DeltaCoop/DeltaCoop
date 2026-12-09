//! Starting DeltaCoop: the same sequence as the legacy `DeltaCoop.ps1 play`, on the managed copy.
//! 1. Back up the DeltaCoop save folder (10 most recent kept).
//! 2. Start the sidecar hidden: `DeltaCoopSidecar run --backend <b> --game-port 27060 --peer-port 27050`.
//!    If it exits within 1.5 s: exit 3 = Steam not available, 4 = port in use.
//! 3. Start Game\DELTARUNE.exe (working dir = Game, env DELTACOOP_PORT=27060).
//! 4. Watch: the runner restarts itself on every chapter switch, so the game counts as closed only when
//!    no DELTARUNE.exe from the copy has existed for a few seconds. Then the sidecar is stopped.
use crate::{fsx, install, log, package, paths, proc, state, steam};
use serde::Serialize;
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::time::{Duration, Instant};

const CREATE_NO_WINDOW: u32 = 0x0800_0000;
pub const GAME_PORT: u16 = 27060;
pub const PEER_PORT: u16 = 27050;

#[derive(Serialize, Clone)]
pub struct GameEvent { pub running: bool, pub message: String }

fn stamp() -> String {
    let secs = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    format!("{secs}")
}

fn backup_saves() {
    let src = install::saves_dir();
    if !src.is_dir() { return; }
    let root = paths::launcher_dir().join("save_backups");
    let dst = root.join(stamp());
    let files = match fsx::list_files(&src) { Ok(f) => f, Err(_) => return };
    for f in &files {
        if let Some(rel) = fsx::safe_rel(f) {
            if let Err(e) = fsx::copy_verified(&src.join(&rel), &dst.join(&rel)) { log::warn(format!("save backup: {e}")); }
        }
    }
    log::info(format!("saves backed up to {} ({} files)", dst.display(), files.len()));
    if let Ok(rd) = std::fs::read_dir(&root) {
        let mut dirs: Vec<PathBuf> = rd.flatten().map(|e| e.path()).filter(|p| p.is_dir()).collect();
        dirs.sort();
        while dirs.len() > 10 {
            let old = dirs.remove(0);
            let _ = fsx::remove_managed_dir(&old);
        }
    }
}

fn game_processes() -> Vec<proc::Proc> {
    let g = install::game_dir();
    proc::find(&["DELTARUNE.exe"]).into_iter().filter(|p| p.image.as_ref().map(|i| proc::is_under(i, &g)).unwrap_or(false)).collect()
}

/// Quick pre-launch check: the copy and the package are complete and the patched files are ours.
pub fn preflight(inst: &state::Install) -> Result<(), String> {
    let game = install::game_dir();
    if !game.join("DELTARUNE.exe").is_file() { return Err("the DeltaCoop game copy is missing. Use REPAIR or INSTALL.".into()); }
    for (rel, _) in steam::TARGETS {
        let want = inst.files.get(rel).ok_or("installation record is incomplete; use REPAIR")?;
        let got = fsx::sha256_file(&game.join(rel)).unwrap_or_default();
        if &got != want { return Err(format!("{rel} of the DeltaCoop copy is damaged. Use REPAIR.")); }
    }
    let pkg = package::package_dir(&inst.version);
    if !pkg.join(package::SIDECAR).is_file() { return Err(format!("the DeltaCoop {} helper is missing. Use REPAIR.", inst.version)); }
    Ok(())
}

pub fn start(inst: &state::Install, backend: &str, on_event: impl Fn(GameEvent) + Send + 'static) -> Result<(), String> {
    if !proc::managed_running().is_empty() { return Err("DeltaCoop is already running.".into()); }
    preflight(inst)?;
    backup_saves();

    let pkg = package::package_dir(&inst.version);
    let sidecar = pkg.join(package::SIDECAR);
    let logs = paths::logs_dir();
    std::fs::create_dir_all(&logs).map_err(|e| e.to_string())?;
    let st = stamp();
    let out = std::fs::File::create(logs.join(format!("sidecar_{st}.out.log"))).map_err(|e| e.to_string())?;
    let err = std::fs::File::create(logs.join(format!("sidecar_{st}.err.log"))).map_err(|e| e.to_string())?;
    log::info(format!("starting sidecar {} backend={backend}", sidecar.display()));
    let mut side = std::process::Command::new(&sidecar)
        .args(["run", "--backend", backend, "--game-port", &GAME_PORT.to_string(), "--peer-port", &PEER_PORT.to_string()])
        .current_dir(sidecar.parent().unwrap())
        .stdout(out).stderr(err)
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
        .map_err(|e| format!("cannot start the DeltaCoop helper: {e}"))?;
    let t0 = Instant::now();
    while t0.elapsed() < Duration::from_millis(1500) {
        if let Ok(Some(code)) = side.try_wait() {
            let msg = match code.code() {
                Some(3) => "Steam is not running or not logged in. Start Steam, then press PLAY again.".to_string(),
                Some(4) => format!("Port {GAME_PORT} is in use: another DeltaCoop helper is still running (perhaps from the old installer). Close it and try again."),
                c => format!("the DeltaCoop helper stopped immediately (exit code {c:?}). See the logs."),
            };
            log::error(format!("sidecar exited early: {code}"));
            return Err(msg);
        }
        std::thread::sleep(Duration::from_millis(100));
    }

    let game = install::game_dir();
    log::info(format!("starting game {}", game.join("DELTARUNE.exe").display()));
    if let Err(e) = std::process::Command::new(game.join("DELTARUNE.exe")).current_dir(&game).env("DELTACOOP_PORT", GAME_PORT.to_string()).spawn() {
        let _ = side.kill();
        return Err(format!("cannot start DELTARUNE: {e}"));
    }
    on_event(GameEvent { running: true, message: String::new() });

    // A detached watcher (this exe with --watch-sidecar) stops the helper after the game closes even if
    // the launcher window is closed first; the in-process watcher below reports the state to the UI.
    if let Ok(me) = std::env::current_exe() {
        const DETACHED_PROCESS: u32 = 0x0000_0008;
        let _ = std::process::Command::new(me).arg("--watch-sidecar").arg(side.id().to_string())
            .creation_flags(CREATE_NO_WINDOW | DETACHED_PROCESS).spawn();
    }
    std::thread::spawn(move || watch(side, on_event));
    Ok(())
}

/// Body of the detached watcher process: wait until no DELTARUNE from the copy has run for 5 s, then
/// stop the sidecar `pid`, but only if that pid is still a DeltaCoop sidecar from the launcher's packages.
pub fn watch_detached(pid: u32) {
    let mut last_seen = Instant::now();
    loop {
        std::thread::sleep(Duration::from_millis(1000));
        if !proc::pid_alive(pid) { return; }
        if !game_processes().is_empty() { last_seen = Instant::now(); }
        if last_seen.elapsed() > Duration::from_secs(5) { break; }
    }
    let ours = proc::find(&["DeltaCoopSidecar.exe"]).into_iter().any(|p| p.pid == pid
        && p.image.as_ref().map(|i| proc::is_under(i, &package::packages_dir())).unwrap_or(false));
    if ours && proc::terminate(pid) { log::info(format!("watcher: game closed; helper {pid} stopped")); }
}

fn watch(mut side: std::process::Child, on_event: impl Fn(GameEvent)) {
    let mut last_seen = Instant::now();
    let mut sidecar_died = false;
    loop {
        std::thread::sleep(Duration::from_millis(1000));
        if !game_processes().is_empty() { last_seen = Instant::now(); }
        if !sidecar_died {
            if let Ok(Some(code)) = side.try_wait() {
                sidecar_died = true;
                log::warn(format!("sidecar exited while the game runs: {code}"));
                on_event(GameEvent { running: true, message: "helper-stopped".into() });
            }
        }
        if last_seen.elapsed() > Duration::from_secs(5) { break; }
    }
    if !sidecar_died { let _ = side.kill(); let _ = side.wait(); }
    log::info("game closed; helper stopped");
    on_event(GameEvent { running: false, message: String::new() });
}
