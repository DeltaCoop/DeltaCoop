//! Building the managed game copy: %LOCALAPPDATA%\DeltaCoop\Game.
//!
//! 1. Clean originals of the six data.win: the player's game files, or, when the legacy installer
//!    patched the Steam folder in place, its hash-checked backups. Kept in Launcher\originals.
//! 2. Every other game file is copied (verified) into Game.staging. The source is only read.
//! 3. The existing DeltaCoopPatcher patches each original into Game.staging with --savedir, so the copy
//!    saves to %LOCALAPPDATA%\DELTARUNE_DeltaCoop. The GEN8 save name is then read back and checked.
//! 4. Game.staging replaces Game; state.json records every file hash (used by repair).
//! An interrupted run leaves only *.staging folders, which `recover` removes on the next start.
use crate::{fsx, log, package, paths, proc, state, steam};
use serde::Serialize;
use std::collections::BTreeMap;
use std::io::{Read, Seek, SeekFrom};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};

const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[derive(Serialize, Clone)]
pub struct Progress { pub stage: String, pub done: u64, pub total: u64, pub detail: String }
pub type Report<'a> = &'a dyn Fn(Progress);

fn report(r: Report, stage: &str, done: u64, total: u64, detail: impl Into<String>) {
    r(Progress { stage: stage.into(), done, total, detail: detail.into() });
}

pub fn game_dir() -> PathBuf { paths::deltacoop_root().join("Game") }
fn game_staging() -> PathBuf { paths::deltacoop_root().join("Game.staging") }
fn game_old() -> PathBuf { paths::deltacoop_root().join("Game.old") }
pub fn originals_dir() -> PathBuf { paths::launcher_dir().join("originals") }
fn originals_staging() -> PathBuf { paths::launcher_dir().join("originals.staging") }
pub fn saves_dir() -> PathBuf { paths::local_appdata().join(state::SAVE_DIR_NAME) }

/// Clean up after an interrupted operation (called at start-up).
pub fn recover() {
    if !game_dir().exists() && game_old().exists() {
        match fsx::rename_managed(&game_old(), &game_dir()) {
            Ok(_) => log::warn("recovered the previous game copy after an interrupted install"),
            Err(e) => log::error(format!("recover: {e}")),
        }
    }
    for p in [game_staging(), game_old(), originals_staging(), paths::launcher_dir().join("staging")] {
        if p.exists() {
            match fsx::remove_managed_dir(&p) {
                Ok(_) => log::info(format!("removed leftover {}", p.display())),
                Err(e) => log::warn(format!("recover: {e}")),
            }
        }
    }
}

// ---------------------------------------------------------------- originals

#[derive(serde::Deserialize)]
struct LegacyEntry { rel: String, backup: String, #[serde(rename = "originalSha256")] original: String, #[serde(rename = "patchedSha256")] patched: String }
#[derive(serde::Deserialize)]
struct LegacyManifest { files: Vec<LegacyEntry> }

/// %LOCALAPPDATA%\DeltaCoop\manifest.json of the legacy in-place installer (read only).
fn legacy_manifest() -> Vec<LegacyEntry> {
    let p = paths::deltacoop_root().join("manifest.json");
    let Ok(bytes) = std::fs::read(&p) else { return vec![] };
    let text = String::from_utf8_lossy(&bytes);
    let text = text.trim_start_matches('\u{feff}');
    serde_json::from_str::<LegacyManifest>(text).map(|m| m.files).unwrap_or_default()
}

/// Streaming search for a byte string in a file.
fn file_contains(p: &Path, needle: &[u8]) -> std::io::Result<bool> {
    let mut f = std::fs::File::open(p)?;
    let mut buf = vec![0u8; (1 << 20) + needle.len()];
    let mut keep = 0usize;
    loop {
        let n = f.read(&mut buf[keep..])?;
        if n == 0 { return Ok(false); }
        let end = keep + n;
        if buf[..end].windows(needle.len()).any(|w| w == needle) { return Ok(true); }
        keep = needle.len().min(end) - 1;
        buf.copy_within(end - keep..end, 0);
    }
}

pub struct OriginalSource { pub rel: String, pub path: PathBuf, pub sha256: String, pub from_legacy_backup: bool }

/// Where the clean version of each target comes from. Never writes anything.
pub fn find_originals(source: &Path) -> Result<Vec<OriginalSource>, String> {
    let legacy = legacy_manifest();
    let mut out = Vec::new();
    for (rel, _) in steam::TARGETS {
        let file = source.join(rel);
        let h = fsx::sha256_file(&file).map_err(|e| format!("cannot read {}: {e}", file.display()))?;
        let lrel = rel.replace('/', "\\");
        let entry = legacy.iter().find(|e| e.rel.eq_ignore_ascii_case(&lrel));
        if let Some(e) = entry.filter(|e| e.patched.eq_ignore_ascii_case(&h)) {
            // Patched in place by the legacy installer: use its backup of the original, if intact.
            let b = PathBuf::from(&e.backup);
            let bh = fsx::sha256_file(&b).map_err(|_| format!("{rel} in your game folder was patched by an older DeltaCoop installer and its backup is missing. Use Steam > Properties > Installed Files > Verify integrity of game files, then try again."))?;
            if !bh.eq_ignore_ascii_case(&e.original) {
                return Err(format!("{rel}: the older DeltaCoop installer's backup is damaged. Use Steam's \"Verify integrity of game files\", then try again."));
            }
            out.push(OriginalSource { rel: rel.into(), path: b, sha256: bh.to_lowercase(), from_legacy_backup: true });
            continue;
        }
        // Not a file we know as patched: make sure it is not modified by DeltaCoop in some other way.
        // Markers: chapters get scr_mp_core, the chapter select gets scr_mpl (absent from the vanilla files).
        if file_contains(&file, b"scr_mp_core").unwrap_or(false) || file_contains(&file, b"scr_mpl").unwrap_or(false) {
            return Err(format!("{rel} in your game folder already contains DeltaCoop changes and no original backup was found. Use Steam's \"Verify integrity of game files\" to restore the original game, then try again."));
        }
        out.push(OriginalSource { rel: rel.into(), path: file, sha256: h, from_legacy_backup: false });
    }
    Ok(out)
}

// ---------------------------------------------------------------- GEN8

/// The GameMaker game name (= save folder) stored in a data.win's GEN8 chunk.
pub fn gen8_name(p: &Path) -> Result<String, String> {
    let mut f = std::fs::File::open(p).map_err(|e| e.to_string())?;
    let mut hdr = [0u8; 8];
    f.read_exact(&mut hdr).map_err(|e| e.to_string())?;
    if &hdr[..4] != b"FORM" { return Err("not a GameMaker data file".into()); }
    let mut pos = 8u64;
    loop {
        f.seek(SeekFrom::Start(pos)).map_err(|e| e.to_string())?;
        let mut ch = [0u8; 8];
        f.read_exact(&mut ch).map_err(|_| "GEN8 chunk not found".to_string())?;
        let len = u32::from_le_bytes(ch[4..8].try_into().unwrap()) as u64;
        if &ch[..4] == b"GEN8" {
            let mut g = [0u8; 44];
            f.read_exact(&mut g).map_err(|e| e.to_string())?;
            let ptr = u32::from_le_bytes(g[40..44].try_into().unwrap()) as u64;
            f.seek(SeekFrom::Start(ptr - 4)).map_err(|e| e.to_string())?;
            let mut l = [0u8; 4];
            f.read_exact(&mut l).map_err(|e| e.to_string())?;
            let n = u32::from_le_bytes(l) as usize;
            if n > 256 { return Err("bad GEN8 name".into()); }
            let mut s = vec![0u8; n];
            f.read_exact(&mut s).map_err(|e| e.to_string())?;
            return String::from_utf8(s).map_err(|e| e.to_string());
        }
        pos += 8 + len;
    }
}

// ---------------------------------------------------------------- patching

/// Run the existing DeltaCoop patcher for one target. Output is written to the launcher log.
pub fn run_patcher(pkg: &Path, input: &Path, output: &Path, target: &str) -> Result<(), String> {
    let exe = pkg.join(package::PATCHER);
    let out = std::process::Command::new(&exe)
        .args(["--in"]).arg(input)
        .args(["--out"]).arg(output)
        .args(["--mod"]).arg(pkg.join("mod"))
        .args(["--target", target, "--savedir", state::SAVE_DIR_NAME])
        .args(["--umt"]).arg(pkg.join("patcher").join("umt"))
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .map_err(|e| format!("cannot start the patcher: {e}"))?;
    let text = String::from_utf8_lossy(&out.stdout).to_string() + &String::from_utf8_lossy(&out.stderr);
    let tail: Vec<&str> = text.lines().rev().take(6).collect::<Vec<_>>().into_iter().rev().collect();
    log::info(format!("patcher {target} exit {:?}: {}", out.status.code(), tail.join(" | ")));
    if !out.status.success() {
        return Err(format!("patching {target} failed (patcher exit code {:?}). The launcher log has the details.", out.status.code()));
    }
    let name = gen8_name(output)?;
    if name != state::SAVE_DIR_NAME {
        return Err(format!("{target}: save folder is '{name}', expected '{}'; refusing to use this file", state::SAVE_DIR_NAME));
    }
    Ok(())
}

// ---------------------------------------------------------------- install

pub fn check_not_running() -> Result<(), String> {
    let running = proc::managed_running();
    if running.is_empty() { Ok(()) } else { Err("DeltaCoop is running. Close the game first.".into()) }
}

/// Full install (also used for reinstall): build a fresh managed copy from `source` with `version`.
pub fn install(source: &Path, source_kind: &str, build_id: Option<String>, version: &str, r: Report) -> Result<state::Install, String> {
    log::info(format!("install: source={} kind={source_kind} build={build_id:?} version={version}", source.display()));
    check_not_running()?;
    let pkg = package::package_dir(version);
    if package::load(version).is_none() { return Err(format!("DeltaCoop {version} is not downloaded")); }
    let bad = package::verify(version)?;
    if !bad.is_empty() { return Err(format!("DeltaCoop {version} is damaged ({} files); download it again", bad.len())); }
    let info = steam::inspect(source, source_kind, build_id.clone());
    if !info.valid { return Err(format!("this is not a complete DELTARUNE folder (missing: {})", info.missing.join(", "))); }
    if proc::is_under(source, &paths::deltacoop_root()) { return Err("choose your own DELTARUNE folder, not the DeltaCoop copy".into()); }
    let need = info.size_bytes + 700 * 1024 * 1024;
    if let Some(free) = proc::free_bytes(&paths::deltacoop_root()) {
        if free < need { return Err(format!("not enough disk space: {} MB needed, {} MB free", need >> 20, free >> 20)); }
    }

    report(r, "originals", 0, 6, "");
    let originals = find_originals(source)?;
    fsx::remove_managed_dir(&originals_staging())?;
    let mut orig_map = BTreeMap::new();
    for (i, o) in originals.iter().enumerate() {
        report(r, "originals", i as u64, 6, o.rel.clone());
        let (h, _) = fsx::copy_verified(&o.path, &originals_staging().join(&o.rel))?;
        if h != o.sha256 { return Err(format!("{} changed while it was being read; try again", o.rel)); }
        log::info(format!("original {} sha256={h} from {}{}", o.rel, o.path.display(), if o.from_legacy_backup { " (legacy backup)" } else { "" }));
        orig_map.insert(o.rel.clone(), h);
    }

    // Copy every game file except the six targets.
    fsx::remove_managed_dir(&game_staging())?;
    let all = fsx::list_files(source).map_err(|e| format!("cannot list {}: {e}", source.display()))?;
    let targets: Vec<&str> = steam::TARGETS.iter().map(|t| t.0).collect();
    let copy_list: Vec<&String> = all.iter().filter(|f| !targets.iter().any(|t| t.eq_ignore_ascii_case(f))).collect();
    let total: u64 = copy_list.iter().map(|f| std::fs::metadata(source.join(f)).map(|m| m.len()).unwrap_or(0)).sum();
    let mut files = BTreeMap::new();
    let mut done = 0u64;
    for f in &copy_list {
        let rel = fsx::safe_rel(f).ok_or_else(|| format!("unexpected file name {f}"))?;
        let (h, n) = fsx::copy_verified(&source.join(&rel), &game_staging().join(&rel))?;
        done += n;
        files.insert((*f).clone(), h);
        report(r, "copy", done, total, (*f).clone());
    }
    log::info(format!("copied {} files ({} bytes)", copy_list.len(), done));

    for (i, (rel, target)) in steam::TARGETS.iter().enumerate() {
        report(r, "patch", i as u64, 6, *target);
        let out = game_staging().join(rel);
        run_patcher(&pkg, &originals_staging().join(rel), &out, target)?;
        files.insert(rel.to_string(), fsx::sha256_file(&out).map_err(|e| e.to_string())?);
    }

    report(r, "finish", 0, 1, "");
    // Swap in: originals first, then the game copy.
    if originals_dir().exists() {
        let old = paths::launcher_dir().join("originals.old");
        fsx::remove_managed_dir(&old)?;
        fsx::rename_managed(&originals_dir(), &old)?;
        fsx::rename_managed(&originals_staging(), &originals_dir())?;
        fsx::remove_managed_dir(&old)?;
    } else {
        fsx::rename_managed(&originals_staging(), &originals_dir())?;
    }
    if game_dir().exists() {
        fsx::remove_managed_dir(&game_old())?;
        fsx::rename_managed(&game_dir(), &game_old())?;
    }
    fsx::rename_managed(&game_staging(), &game_dir())?;
    fsx::remove_managed_dir(&game_old())?;

    let inst = state::Install {
        source_dir: source.display().to_string(),
        source_kind: source_kind.into(),
        build_id,
        version: version.into(),
        files,
        originals: orig_map,
        save_dir_name: state::SAVE_DIR_NAME.into(),
        installed_at: state::now_string(),
    };
    report(r, "done", 1, 1, "");
    log::info(format!("install complete: {} files, DeltaCoop {version}, saves in {}", inst.files.len(), saves_dir().display()));
    Ok(inst)
}

/// Re-patch the six data.win of an existing copy with another package version (update / rollback / repair).
/// New files are built in staging first; the copy is only touched when all six succeeded, and the
/// previous files are restored if moving them in fails.
pub fn repatch(inst: &state::Install, version: &str, r: Report) -> Result<BTreeMap<String, String>, String> {
    check_not_running()?;
    let pkg = package::package_dir(version);
    if package::load(version).is_none() { return Err(format!("DeltaCoop {version} is not downloaded")); }
    for (rel, want) in &inst.originals {
        let h = fsx::sha256_file(&originals_dir().join(rel)).unwrap_or_default();
        if &h != want { return Err(format!("the saved original of {rel} is damaged; use REPAIR")); }
    }
    let stage = paths::launcher_dir().join("staging").join("repatch");
    fsx::remove_managed_dir(&stage)?;
    let mut new_hashes = BTreeMap::new();
    for (i, (rel, target)) in steam::TARGETS.iter().enumerate() {
        report(r, "patch", i as u64, 6, *target);
        let out = stage.join("new").join(rel);
        let step = std::fs::create_dir_all(out.parent().unwrap()).map_err(|e| e.to_string())
            .and_then(|_| run_patcher(&pkg, &originals_dir().join(rel), &out, target))
            .and_then(|_| fsx::sha256_file(&out).map_err(|e| e.to_string()));
        match step {
            Ok(h) => { new_hashes.insert(rel.to_string(), h); }
            Err(e) => {
                // Nothing in the game copy was touched yet; drop the half-built files.
                let _ = fsx::remove_managed_dir(&stage);
                return Err(e);
            }
        }
    }
    // Move current files aside, then the new ones in; on any error put the old ones back.
    let mut moved: Vec<&str> = Vec::new();
    let result = (|| -> Result<(), String> {
        for (rel, _) in steam::TARGETS {
            let cur = game_dir().join(rel);
            let bak = stage.join("old").join(rel);
            std::fs::create_dir_all(bak.parent().unwrap()).map_err(|e| e.to_string())?;
            if cur.exists() { fsx::rename_managed(&cur, &bak)?; }
            moved.push(rel);
            fsx::rename_managed(&stage.join("new").join(rel), &cur)?;
        }
        Ok(())
    })();
    if let Err(e) = result {
        log::error(format!("repatch: {e}; restoring previous files"));
        for rel in moved {
            let cur = game_dir().join(rel);
            let bak = stage.join("old").join(rel);
            if bak.exists() {
                let _ = std::fs::remove_file(&cur);
                let _ = fsx::rename_managed(&bak, &cur);
            }
        }
        return Err(e);
    }
    fsx::remove_managed_dir(&stage)?;
    report(r, "done", 1, 1, "");
    Ok(new_hashes)
}

#[derive(Serialize, Clone, Debug, Default)]
pub struct VerifyResult { pub missing: Vec<String>, pub changed: Vec<String>, pub originals_bad: Vec<String>, pub package_bad: Vec<String> }

impl VerifyResult { pub fn ok(&self) -> bool { self.missing.is_empty() && self.changed.is_empty() && self.originals_bad.is_empty() && self.package_bad.is_empty() } }

pub fn verify(inst: &state::Install, r: Report) -> VerifyResult {
    let mut v = VerifyResult::default();
    let total = inst.files.len() as u64;
    for (i, (rel, want)) in inst.files.iter().enumerate() {
        report(r, "verify", i as u64, total, rel.clone());
        match fsx::sha256_file(&game_dir().join(rel)) {
            Ok(h) if &h == want => {}
            Ok(_) => v.changed.push(rel.clone()),
            Err(_) => v.missing.push(rel.clone()),
        }
    }
    for (rel, want) in &inst.originals {
        if fsx::sha256_file(&originals_dir().join(rel)).ok().as_ref() != Some(want) { v.originals_bad.push(rel.clone()); }
    }
    v.package_bad = package::verify(&inst.version).unwrap_or_else(|e| vec![e]);
    v
}

/// Repair: restore damaged game files from the source folder and damaged data.win by re-patching.
/// Saves are never touched (they are outside the game copy).
pub fn repair(inst: &mut state::Install, r: Report) -> Result<VerifyResult, String> {
    check_not_running()?;
    let v = verify(inst, r);
    log::info(format!("repair: verify found missing={:?} changed={:?} originals_bad={:?} package_bad={:?}", v.missing, v.changed, v.originals_bad, v.package_bad));
    if !v.package_bad.is_empty() {
        return Err(format!("the DeltaCoop {} package is damaged ({} files). Use CHECK FOR UPDATES to download it again.", inst.version, v.package_bad.len()));
    }
    let source = PathBuf::from(&inst.source_dir);
    // Originals: re-read from the source / legacy backup when the stored copy is damaged.
    if !v.originals_bad.is_empty() {
        let found = find_originals(&source)?;
        for rel in &v.originals_bad {
            let o = found.iter().find(|o| &o.rel == rel).ok_or("original not found")?;
            if Some(&o.sha256) != inst.originals.get(rel) {
                return Err(format!("{rel} in your DELTARUNE folder is a different version than when DeltaCoop was installed (game update?). Use REINSTALL."));
            }
            let dst = originals_dir().join(rel);
            let _ = std::fs::remove_file(&dst);
            fsx::copy_verified(&o.path, &dst)?;
        }
    }
    let target_rels: Vec<&str> = steam::TARGETS.iter().map(|t| t.0).collect();
    let mut need_patch = false;
    for rel in v.missing.iter().chain(v.changed.iter()) {
        if target_rels.contains(&rel.as_str()) { need_patch = true; continue; }
        let src = source.join(fsx::safe_rel(rel).ok_or("bad path")?);
        let want = &inst.files[rel];
        let h = fsx::sha256_file(&src).map_err(|_| format!("{rel} is missing from your DELTARUNE folder too. Use REINSTALL."))?;
        if &h != want { return Err(format!("{rel} differs in your DELTARUNE folder (game update?). Use REINSTALL.")); }
        let dst = game_dir().join(fsx::safe_rel(rel).unwrap());
        if dst.exists() { std::fs::remove_file(&dst).map_err(|e| e.to_string())?; }
        fsx::copy_verified(&src, &dst)?;
        log::info(format!("repair: restored {rel}"));
    }
    if need_patch {
        let new = repatch(inst, &inst.version.clone(), r)?;
        for (k, h) in new { inst.files.insert(k, h); }
    }
    Ok(v)
}

// ---------------------------------------------------------------- uninstall

#[derive(serde::Deserialize, Debug, Clone, Copy)]
pub struct UninstallOpts {
    /// The managed game copy and the saved originals.
    pub remove_game: bool,
    /// Downloaded DeltaCoop packages, downloads, launcher state (logs are kept).
    pub remove_data: bool,
    /// The DeltaCoop saves (%LOCALAPPDATA%\DELTARUNE_DeltaCoop) and their backups. Needs `saves_confirmed`.
    pub remove_saves: bool,
    pub saves_confirmed: bool,
}

/// Deletes the DeltaCoop save folder, and nothing else: the path must be exactly %LOCALAPPDATA%\DELTARUNE_DeltaCoop.
fn remove_saves_dir() -> Result<(), String> {
    let p = saves_dir();
    let ok = p.parent() == Some(paths::local_appdata().as_path()) && p.file_name().map(|n| n == state::SAVE_DIR_NAME).unwrap_or(false);
    if !ok || state::SAVE_DIR_NAME.eq_ignore_ascii_case("DELTARUNE") { return Err("refusing to delete this save folder".into()); }
    if p.exists() { std::fs::remove_dir_all(&p).map_err(|e| format!("cannot delete {}: {e}", p.display()))?; }
    Ok(())
}

/// Returns a list of what was removed. The Steam installation and the real DELTARUNE saves are never touched.
pub fn uninstall(o: UninstallOpts, st: &mut state::State) -> Result<Vec<String>, String> {
    check_not_running()?;
    log::info(format!("uninstall: {o:?}"));
    if o.remove_saves && !o.saves_confirmed { return Err("deleting saves was not confirmed".into()); }
    let mut done = Vec::new();
    if o.remove_game || o.remove_data {
        for p in [game_dir(), game_staging(), game_old(), originals_dir(), originals_staging()] {
            if p.exists() { fsx::remove_managed_dir(&p)?; done.push(p.display().to_string()); }
        }
        st.install = None;
        st.previous_version = None;
    }
    if o.remove_data {
        for p in [paths::launcher_dir().join("packages"), paths::launcher_dir().join("downloads"), paths::launcher_dir().join("staging")] {
            if p.exists() { fsx::remove_managed_dir(&p)?; done.push(p.display().to_string()); }
        }
        // "versions and settings": back to default settings as well.
        *st = state::State::default();
    }
    if o.remove_saves {
        let backups = paths::launcher_dir().join("save_backups");
        if backups.exists() { fsx::remove_managed_dir(&backups)?; done.push(backups.display().to_string()); }
        if saves_dir().exists() { remove_saves_dir()?; done.push(saves_dir().display().to_string()); }
    }
    for d in &done { log::info(format!("uninstall: removed {d}")); }
    Ok(done)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn contains_across_buffer_edges() {
        let dir = std::env::temp_dir().join("dcl_test_contains");
        let _ = std::fs::create_dir_all(&dir);
        let p = dir.join("f.bin");
        let mut data = vec![0u8; (1 << 20) - 3];
        data.extend_from_slice(b"scr_mp_core");
        data.extend_from_slice(&[1u8; 100]);
        std::fs::write(&p, &data).unwrap();
        assert!(file_contains(&p, b"scr_mp_core").unwrap());
        assert!(!file_contains(&p, b"obj_absent").unwrap());
        let _ = std::fs::remove_dir_all(&dir);
    }
}
