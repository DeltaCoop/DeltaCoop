//! Launcher operations, UI-independent. The same logic as the Tauri commands of launcher 0.1
//! (src-tauri/src/lib.rs), as blocking functions: the UI calls them on a background thread and
//! receives progress through a callback.
use crate::{install, launch, log, package, paths, proc, state, steam, update};
use serde::Serialize;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

pub use install::{Progress, UninstallOpts, VerifyResult};
pub use launch::GameEvent;
pub use steam::GameInfo;
pub use update::Release;

pub const LAUNCHER_VERSION: &str = env!("CARGO_PKG_VERSION");

/// Only one long operation (install, repair, update, ...) at a time.
static BUSY: AtomicBool = AtomicBool::new(false);
pub struct BusyGuard;
impl BusyGuard {
    pub fn take() -> Result<BusyGuard, String> {
        if BUSY.swap(true, Ordering::SeqCst) { Err("another operation is still running".into()) } else { Ok(BusyGuard) }
    }
}
impl Drop for BusyGuard { fn drop(&mut self) { BUSY.store(false, Ordering::SeqCst); } }
pub fn busy() -> bool { BUSY.load(Ordering::SeqCst) }

/// Start-up housekeeping: remove the old exe after a self-update, clean interrupted operations.
pub fn startup() {
    log::info(format!("launcher {LAUNCHER_VERSION} starting"));
    update::cleanup_after_self_update();
    install::recover();
}

pub fn logs_dir() -> PathBuf { paths::logs_dir() }
pub fn data_dir() -> PathBuf { paths::launcher_dir() }

pub fn open_logs() -> Result<(), String> {
    let dir = paths::logs_dir();
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    std::process::Command::new("explorer.exe").arg(&dir).spawn().map_err(|e| e.to_string())?;
    Ok(())
}

#[derive(Serialize, Clone, Debug)]
pub struct InstalledInfo {
    pub version: String, pub game_dir: String, pub source_dir: String, pub source_kind: String, pub build_id: Option<String>,
    pub saves_dir: String, pub saves_exist: bool, pub file_count: usize,
}

#[derive(Serialize, Clone, Debug)]
pub struct Status {
    pub steam_game: Option<GameInfo>,
    pub manual_game: Option<GameInfo>,
    pub installed: Option<InstalledInfo>,
    pub packages: Vec<String>,
    pub previous_version: Option<String>,
    pub channel: String,
    pub auto_check: bool,
    pub running: bool,
    pub busy: bool,
    pub update_url: String,
    pub update_key: bool,
    pub dc_saves_exist: bool,
    pub saves_dir: String,
    /// Free bytes on the drive that holds %LOCALAPPDATA%\DeltaCoop.
    pub free_bytes: Option<u64>,
    pub language: Option<String>,
    pub backend: String,
    pub reduce_motion: bool,
    /// The Steam client process is running (sign-in state is not visible from here).
    pub steam_running: bool,
}

pub fn list_packages() -> Vec<String> {
    let mut v: Vec<String> = std::fs::read_dir(package::packages_dir())
        .map(|rd| rd.flatten().filter_map(|e| {
            let name = e.file_name().to_string_lossy().to_string();
            (package::valid_version(&name) && package::load(&name).is_some()).then_some(name)
        }).collect())
        .unwrap_or_default();
    v.sort_by(|a, b| update::cmp_version(b, a));
    v
}

pub fn update_url(st: &state::State) -> String {
    st.update_url.clone().filter(|u| !u.is_empty()).unwrap_or_else(|| update::DEFAULT_URL.to_string())
}

pub fn status() -> Status {
    let st = state::load();
    let steam_game = steam::find_steam_game().map(|(d, b)| steam::inspect(&d, "steam", b));
    let manual_game = st.manual_game_dir.as_ref().map(|d| steam::inspect(&PathBuf::from(d), "manual", None));
    let installed = st.install.as_ref().map(|i| InstalledInfo {
        version: i.version.clone(),
        game_dir: install::game_dir().display().to_string(),
        source_dir: i.source_dir.clone(),
        source_kind: i.source_kind.clone(),
        build_id: i.build_id.clone(),
        saves_dir: install::saves_dir().display().to_string(),
        saves_exist: install::saves_dir().is_dir(),
        file_count: i.files.len(),
    });
    Status {
        steam_game, manual_game, installed, packages: list_packages(), previous_version: st.previous_version.clone(),
        channel: st.channel.clone(), auto_check: st.auto_check, running: !proc::managed_running().is_empty(), busy: busy(),
        update_url: update_url(&st), update_key: !update::PUBLIC_KEY_HEX.is_empty(),
        dc_saves_exist: install::saves_dir().is_dir(), saves_dir: install::saves_dir().display().to_string(),
        free_bytes: proc::free_bytes(&paths::deltacoop_root()),
        language: st.language.clone(), backend: st.backend.clone(), reduce_motion: st.reduce_motion,
        steam_running: !proc::find(&["steam.exe"]).is_empty(),
    }
}

/// Partial settings update; `None` keeps the stored value.
#[derive(Default, Clone, Debug)]
pub struct Prefs {
    pub channel: Option<String>,
    pub auto_check: Option<bool>,
    pub language: Option<String>,
    pub backend: Option<String>,
    pub reduce_motion: Option<bool>,
    pub update_url: Option<String>,
}

pub fn set_prefs(p: Prefs) -> Result<(), String> {
    let mut st = state::load();
    if let Some(c) = p.channel { if c != "stable" && c != "dev" { return Err("unknown channel".into()); } st.channel = c; }
    if let Some(a) = p.auto_check { st.auto_check = a; }
    if let Some(l) = p.language { if l != "en" && l != "ru" { return Err("unknown language".into()); } st.language = Some(l); }
    if let Some(b) = p.backend { if b != "steam" && b != "udp" { return Err("unknown backend".into()); } st.backend = b; }
    if let Some(r) = p.reduce_motion { st.reduce_motion = r; }
    if let Some(u) = p.update_url { st.update_url = if u.trim().is_empty() { None } else { Some(u.trim().to_string()) }; }
    state::save(&st)
}

/// A folder chosen in the UI's folder dialog.
pub fn set_manual_game_dir(dir: &Path) -> Result<GameInfo, String> {
    let info = steam::inspect(dir, "manual", None);
    log::info(format!("manual game folder chosen: {} valid={}", dir.display(), info.valid));
    if info.valid {
        let mut st = state::load();
        st.manual_game_dir = Some(dir.display().to_string());
        state::save(&st)?;
    }
    Ok(info)
}

pub fn import_package(zip: &Path) -> Result<String, String> {
    let _g = BusyGuard::take()?;
    package::import_zip(zip).map(|m| m.version).map_err(|e| { log::error(format!("package import failed: {e}")); e })
}

/// Command-line / drag-and-drop package import (result goes to the log).
pub fn cli_import(zip: &str) {
    match package::import_zip(Path::new(zip)) {
        Ok(m) => log::info(format!("command-line import of {zip}: DeltaCoop {}", m.version)),
        Err(e) => log::error(format!("command-line import of {zip} failed: {e}")),
    }
}

pub fn install_game(version: &str, use_manual: bool, emit: &dyn Fn(Progress)) -> Result<(), String> {
    let _g = BusyGuard::take()?;
    let res = install_game_inner(version, use_manual, emit);
    if let Err(e) = &res { log::error(format!("install failed: {e}")); }
    res
}

/// Make a fresh managed copy from the chosen source and patch it with `version` (already unpacked).
fn install_game_inner(version: &str, use_manual: bool, emit: &dyn Fn(Progress)) -> Result<(), String> {
    let mut st = state::load();
    let (dir, kind, build) = if use_manual {
        let d = st.manual_game_dir.clone().ok_or("no game folder chosen")?;
        (PathBuf::from(d), "manual", None)
    } else {
        let (d, b) = steam::find_steam_game().ok_or("DELTARUNE was not found in Steam. Choose the folder manually.")?;
        (d, "steam", b)
    };
    let inst = install::install(&dir, kind, build, version, emit)?;
    let old = st.install.as_ref().map(|i| i.version.clone());
    if let Some(old) = old.filter(|o| o != version) { st.previous_version = Some(old); }
    st.install = Some(inst);
    state::save(&st)
}

pub fn repair(emit: &dyn Fn(Progress)) -> Result<VerifyResult, String> {
    let _g = BusyGuard::take()?;
    let res = (|| {
        let mut st = state::load();
        let mut inst = st.install.clone().ok_or("DeltaCoop is not installed")?;
        let v = install::repair(&mut inst, emit)?;
        st.install = Some(inst);
        state::save(&st)?;
        Ok(v)
    })();
    match &res {
        Ok(v) => log::info(format!("repair done; found {} problem(s)", v.missing.len() + v.changed.len() + v.originals_bad.len())),
        Err(e) => log::error(format!("repair failed: {e}")),
    }
    res
}

pub fn verify(emit: &dyn Fn(Progress)) -> Result<VerifyResult, String> {
    let _g = BusyGuard::take()?;
    let inst = state::load().install.ok_or("DeltaCoop is not installed")?;
    Ok(install::verify(&inst, emit))
}

pub fn uninstall(opts: UninstallOpts) -> Result<Vec<String>, String> {
    let _g = BusyGuard::take()?;
    let mut st = state::load();
    let r = install::uninstall(opts, &mut st);
    // Save even after a partial failure, so the state matches what is left on disk.
    state::save(&st)?;
    if let Err(e) = &r { log::error(format!("uninstall failed: {e}")); }
    r
}

/// PLAY. Returns once the game is started; `on_event` reports when it is closed.
pub fn launch(on_event: impl Fn(GameEvent) + Send + 'static) -> Result<(), String> {
    if busy() { return Err("wait until the current operation has finished".into()); }
    let st = state::load();
    let backend = if st.backend == "udp" { "udp" } else { "steam" };
    let inst = st.install.ok_or("DeltaCoop is not installed")?;
    let res = launch::start(&inst, backend, on_event);
    if let Err(e) = &res { log::error(format!("launch failed: {e}")); }
    res
}

// ---------------------------------------------------------------- updates

static MANIFEST: Mutex<Option<update::Manifest>> = Mutex::new(None);

#[derive(Serialize, Clone, Debug)]
pub struct UpdateInfo {
    pub channel: String,
    pub installed_version: Option<String>,
    pub mod_latest: Option<Release>,
    pub mod_update: bool,
    pub launcher_version: String,
    pub launcher_latest: Option<Release>,
    pub launcher_update: bool,
    /// The newest mod release needs a newer launcher first.
    pub needs_launcher: bool,
    /// The chosen channel's mod releases, newest first (NEWS, HOME mail).
    pub history: Vec<Release>,
    /// Every stable mod release, newest first; the first one is LATEST STABLE.
    pub stable_mods: Vec<Release>,
    /// Every beta (dev channel) mod release, newest first.
    pub beta_mods: Vec<Release>,
    /// Set when the server was not reachable and the last verified list on this PC is shown (the reason).
    pub offline: Option<String>,
    /// When the shown list was downloaded and verified (unix seconds).
    pub fetched_at: u64,
}

fn update_info(m: &update::Manifest, st: &state::State) -> UpdateInfo {
    use std::cmp::Ordering::Greater;
    let ch = m.channel(&st.channel);
    let installed = st.install.as_ref().map(|i| i.version.clone());
    let mod_update = match (&ch.mod_release, &installed) {
        // HOME offers only real updates; going back to an older version is done on INSTALL
        (Some(r), Some(v)) => update::cmp_version(&r.version, v) == Greater,
        (Some(_), None) => true,
        _ => false,
    };
    let launcher_update = ch.launcher.as_ref().map(|r| update::cmp_version(&r.version, LAUNCHER_VERSION) == Greater).unwrap_or(false);
    let needs_launcher = ch.mod_release.as_ref().map(needs_newer_launcher).unwrap_or(false);
    UpdateInfo {
        channel: st.channel.clone(), installed_version: installed, mod_latest: ch.mod_release.clone(), mod_update,
        launcher_version: LAUNCHER_VERSION.into(), launcher_latest: ch.launcher.clone(), launcher_update, needs_launcher,
        history: update::mod_releases(ch), stable_mods: update::mod_releases(&m.stable), beta_mods: update::mod_releases(&m.dev),
        offline: None, fetched_at: 0,
    }
}

/// The release needs a newer launcher than this one.
pub fn needs_newer_launcher(r: &Release) -> bool {
    r.min_launcher.as_ref().map(|v| update::cmp_version(v, LAUNCHER_VERSION) == std::cmp::Ordering::Greater).unwrap_or(false)
}

/// Fetch (or, offline, reuse) the signed manifest. A failure with no verified copy on this PC forgets
/// the previous result, so nothing is ever installed from an unverified list.
pub fn check_updates() -> Result<UpdateInfo, String> {
    let st = state::load();
    let f = update::fetch_manifest(&update_url(&st)).map_err(|e| {
        log::warn(format!("update check: {e}"));
        *MANIFEST.lock().unwrap() = None;
        e
    })?;
    let mut info = update_info(&f.manifest, &st);
    info.offline = f.offline;
    info.fetched_at = f.fetched_at;
    *MANIFEST.lock().unwrap() = Some(f.manifest);
    Ok(info)
}

/// A mod release with this version from the last verified manifest (either channel).
fn find_release(version: &str) -> Option<Release> {
    let m = MANIFEST.lock().unwrap().clone()?;
    update::mod_releases(&m.stable).into_iter().chain(update::mod_releases(&m.dev)).find(|r| r.version == version)
}

/// Download (if it is not on this PC yet), check and unpack the mod release `r`.
fn fetch_package(r: &Release, emit: &dyn Fn(Progress)) -> Result<(), String> {
    if needs_newer_launcher(r) {
        return Err(format!("DeltaCoop {} needs launcher {} or newer. Update the launcher first.", r.version, r.min_launcher.clone().unwrap_or_default()));
    }
    if package::load(&r.version).is_some() { return Ok(()); }
    let zip = update::download(r, &format!("DeltaCoop-{}.zip", r.version), &|d, t| emit(Progress { stage: "download".into(), done: d, total: t, detail: r.version.clone() }))?;
    emit(Progress { stage: "unpack".into(), done: 0, total: 1, detail: r.version.clone() });
    let man = package::import_zip(&zip);
    update::clean_downloads(&[]);
    let man = man?;
    if man.version != r.version {
        let st = state::load();
        let in_use = st.install.as_ref().map(|i| i.version == man.version).unwrap_or(false) || st.previous_version.as_deref() == Some(man.version.as_str());
        if !in_use { let _ = crate::fsx::remove_managed_dir(&package::package_dir(&man.version)); }
        return Err(format!("the package says it is {} but the manifest says {}", man.version, r.version));
    }
    Ok(())
}

/// Re-patch the installed copy with another version (update or downgrade); the old one becomes the
/// rollback version.
fn switch_version(version: &str, emit: &dyn Fn(Progress)) -> Result<(), String> {
    let mut st = state::load();
    let mut inst = st.install.clone().ok_or("DeltaCoop is not installed")?;
    if inst.version == version { return Ok(()); }
    let old = inst.version.clone();
    let new = install::repatch(&inst, version, emit)?;
    for (k, h) in new { inst.files.insert(k, h); }
    inst.version = version.to_string();
    st.previous_version = Some(old);
    st.install = Some(inst);
    state::save(&st)?;
    prune_packages(&st);
    Ok(())
}

/// What INSTALL's main command does with the selected version.
#[derive(Serialize, Clone, Copy, Debug, PartialEq, Eq)]
pub enum InstallAction { Install, Update, Downgrade, Reinstall }

pub fn install_action(installed: Option<&str>, selected: &str) -> InstallAction {
    use std::cmp::Ordering::*;
    match installed {
        None => InstallAction::Install,
        Some(v) => match update::cmp_version(selected, v) { Greater => InstallAction::Update, Less => InstallAction::Downgrade, Equal => InstallAction::Reinstall },
    }
}

/// INSTALL's main command: get `version` (from this PC, else from the verified manifest), then
/// install it (no copy yet), switch the copy to it (update / downgrade), or make a fresh copy with it
/// (reinstall, from the chosen source).
pub fn install_version(version: &str, use_manual: bool, emit: &dyn Fn(Progress)) -> Result<InstallAction, String> {
    let _g = BusyGuard::take()?;
    let res = (|| {
        if package::load(version).is_none() {
            let r = find_release(version).ok_or_else(|| format!("DeltaCoop {version} is not on this PC and not in the version list. Check for updates and try again."))?;
            fetch_package(&r, emit)?;
        } else if let Some(r) = find_release(version) {
            if needs_newer_launcher(&r) { return Err(format!("DeltaCoop {version} needs launcher {} or newer. Update the launcher first.", r.min_launcher.unwrap_or_default())); }
        }
        let st = state::load();
        let action = install_action(st.install.as_ref().map(|i| i.version.as_str()), version);
        match action {
            InstallAction::Install | InstallAction::Reinstall => install_game_inner(version, use_manual, emit)?,
            InstallAction::Update | InstallAction::Downgrade => switch_version(version, emit)?,
        }
        log::info(format!("{action:?}: DeltaCoop {version}"));
        Ok(action)
    })();
    if let Err(e) = &res { log::error(format!("install of {version} failed: {e}")); }
    res
}

fn prune_packages(st: &state::State) {
    let keep: Vec<String> = st.install.iter().map(|i| i.version.clone()).chain(st.previous_version.clone()).collect();
    for v in list_packages() {
        if !keep.contains(&v) {
            let _ = crate::fsx::remove_managed_dir(&package::package_dir(&v));
            log::info(format!("removed old package {v}"));
        }
    }
}

/// Download the channel's mod release, unpack it and (if installed) re-patch the copy with it.
pub fn install_mod_update(emit: &dyn Fn(Progress)) -> Result<String, String> {
    let _g = BusyGuard::take()?;
    let res = (|| {
        let st = state::load();
        let m = MANIFEST.lock().unwrap().clone().ok_or("check for updates first")?;
        let r = m.channel(&st.channel).mod_release.clone().ok_or("no DeltaCoop release in this channel")?;
        fetch_package(&r, emit)?;
        if st.install.is_some() { switch_version(&r.version, emit)?; }
        log::info(format!("DeltaCoop {} installed from the {} channel", r.version, st.channel));
        Ok(r.version)
    })();
    if let Err(e) = &res { log::error(format!("mod update failed: {e}")); }
    res
}

pub fn rollback(emit: &dyn Fn(Progress)) -> Result<String, String> {
    let _g = BusyGuard::take()?;
    let res = (|| {
        let mut st = state::load();
        let mut inst = st.install.clone().ok_or("DeltaCoop is not installed")?;
        let prev = st.previous_version.clone().ok_or("there is no previous version to go back to")?;
        if package::load(&prev).is_none() { return Err(format!("DeltaCoop {prev} is no longer available")); }
        let new = install::repatch(&inst, &prev, emit)?;
        for (k, h) in new { inst.files.insert(k, h); }
        st.previous_version = Some(inst.version.clone());
        inst.version = prev.clone();
        st.install = Some(inst);
        state::save(&st)?;
        log::info(format!("rolled back to DeltaCoop {prev}"));
        Ok(prev)
    })();
    if let Err(e) = &res { log::error(format!("rollback failed: {e}")); }
    res
}

/// Download and verify the channel's launcher and start it as the updater. On Ok the caller must quit.
pub fn update_launcher(emit: &dyn Fn(Progress)) -> Result<(), String> {
    let _g = BusyGuard::take()?;
    if !proc::managed_running().is_empty() { return Err("close the game before updating the launcher".into()); }
    let res = (|| {
        let st = state::load();
        let m = MANIFEST.lock().unwrap().clone().ok_or("check for updates first")?;
        let r = m.channel(&st.channel).launcher.clone().ok_or("no launcher release in this channel")?;
        let exe = update::download(&r, &format!("DeltaCoopLauncher-{}.exe", r.version), &|d, t| emit(Progress { stage: "download".into(), done: d, total: t, detail: r.version.clone() }))?;
        update::start_self_update(&exe)
    })();
    if let Err(e) = &res { log::error(format!("launcher update failed: {e}")); }
    res
}

/// Entry point of the updater process. Returns the process exit code.
pub fn apply_self_update(pid: &str, target: &str, sha: &str) -> i32 {
    let Ok(pid) = pid.parse::<u32>() else { return 2 };
    match update::apply_self_update(pid, Path::new(target), sha) {
        Ok(()) => 0,
        Err(e) => { log::error(format!("self-update: {e}")); 1 }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn install_actions() {
        assert_eq!(install_action(None, "0.11.1"), InstallAction::Install);
        assert_eq!(install_action(Some("0.10.0"), "0.11.1"), InstallAction::Update);
        assert_eq!(install_action(Some("0.11.1"), "0.10.0"), InstallAction::Downgrade);
        assert_eq!(install_action(Some("0.11.1"), "0.11.1"), InstallAction::Reinstall);
        assert_eq!(install_action(Some("0.12.0-beta.1"), "0.12.0"), InstallAction::Update);
    }
}
