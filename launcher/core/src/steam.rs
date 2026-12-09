//! Finding and validating the player's own DELTARUNE installation (read-only).
//! Same search as the legacy `DeltaCoop.ps1 Find-Game`: Steam path from the registry, every library in
//! libraryfolders.vdf, then steamapps\common\DELTARUNE. The app manifest gives the Steam build id.
use serde::Serialize;
use std::path::{Path, PathBuf};

pub const APP_ID: &str = "1671210";

/// The six files DeltaCoop patches, with the patcher target for each.
pub const TARGETS: [(&str, &str); 6] = [
    ("data.win", "launcher"),
    ("chapter1_windows/data.win", "chapter1"),
    ("chapter2_windows/data.win", "chapter2"),
    ("chapter3_windows/data.win", "chapter3"),
    ("chapter4_windows/data.win", "chapter4"),
    ("chapter5_windows/data.win", "chapter5"),
];

#[derive(Serialize, Clone, Debug)]
pub struct GameInfo {
    pub dir: String,
    /// "steam" when found through Steam, "manual" when chosen by the user.
    pub source: String,
    /// Steam build id from appmanifest_1671210.acf, when available.
    pub build_id: Option<String>,
    pub valid: bool,
    /// Missing required files (relative paths), empty when valid.
    pub missing: Vec<String>,
    pub size_bytes: u64,
}

fn reg_steam_path() -> Option<PathBuf> {
    use winreg::enums::{HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE};
    use winreg::RegKey;
    let tries = [
        (HKEY_CURRENT_USER, "Software\\Valve\\Steam", "SteamPath"),
        (HKEY_LOCAL_MACHINE, "SOFTWARE\\WOW6432Node\\Valve\\Steam", "InstallPath"),
        (HKEY_LOCAL_MACHINE, "SOFTWARE\\Valve\\Steam", "InstallPath"),
    ];
    for (hive, key, val) in tries {
        if let Ok(k) = RegKey::predef(hive).open_subkey(key) {
            if let Ok(s) = k.get_value::<String, _>(val) {
                let p = PathBuf::from(s.replace('/', "\\"));
                if p.is_dir() {
                    return Some(p);
                }
            }
        }
    }
    None
}

/// Library roots listed in libraryfolders.vdf ("path" "X:\\..." lines), Steam's own folder first.
fn libraries(steam: &Path) -> Vec<PathBuf> {
    let mut out = vec![steam.to_path_buf()];
    for vdf in [steam.join("steamapps").join("libraryfolders.vdf"), steam.join("config").join("libraryfolders.vdf")] {
        if let Ok(text) = std::fs::read_to_string(&vdf) {
            for line in text.lines() {
                let t = line.trim();
                if let Some(rest) = t.strip_prefix("\"path\"") {
                    let v = rest.trim().trim_matches('"').replace("\\\\", "\\");
                    let p = PathBuf::from(v);
                    if !out.iter().any(|o| o.as_os_str().eq_ignore_ascii_case(p.as_os_str())) {
                        out.push(p);
                    }
                }
            }
        }
    }
    out
}

fn acf_value(text: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\"");
    text.lines().find_map(|l| {
        let t = l.trim();
        t.strip_prefix(&needle).map(|r| r.trim().trim_matches('"').to_string())
    })
}

/// The DELTARUNE folder from Steam, if installed in any library.
pub fn find_steam_game() -> Option<(PathBuf, Option<String>)> {
    let steam = reg_steam_path()?;
    for lib in libraries(&steam) {
        let dir = lib.join("steamapps").join("common").join("DELTARUNE");
        if dir.join("DELTARUNE.exe").is_file() {
            let acf = lib.join("steamapps").join(format!("appmanifest_{APP_ID}.acf"));
            let build = std::fs::read_to_string(acf).ok().and_then(|t| acf_value(&t, "buildid"));
            return Some((dir, build));
        }
    }
    None
}

pub fn required_files() -> Vec<&'static str> {
    let mut v = vec!["DELTARUNE.exe"];
    v.extend(TARGETS.iter().map(|(rel, _)| *rel));
    v
}

fn dir_size(p: &Path) -> u64 {
    let mut total = 0;
    if let Ok(rd) = std::fs::read_dir(p) {
        for e in rd.flatten() {
            if let Ok(m) = e.metadata() {
                total += if m.is_dir() { dir_size(&e.path()) } else { m.len() };
            }
        }
    }
    total
}

/// Folder size, cached per path for a minute (the status is polled every few seconds).
fn cached_size(dir: &Path) -> u64 {
    use std::sync::Mutex;
    static CACHE: Mutex<Vec<(PathBuf, u64, std::time::Instant)>> = Mutex::new(Vec::new());
    let mut c = CACHE.lock().unwrap_or_else(|e| e.into_inner());
    c.retain(|e| e.2.elapsed().as_secs() < 60);
    if let Some(e) = c.iter().find(|e| e.0 == dir) { return e.1; }
    let s = dir_size(dir);
    c.push((dir.to_path_buf(), s, std::time::Instant::now()));
    s
}

pub fn inspect(dir: &Path, source: &str, build_id: Option<String>) -> GameInfo {
    let missing: Vec<String> = required_files().into_iter().filter(|r| !dir.join(r).is_file()).map(String::from).collect();
    GameInfo {
        dir: dir.display().to_string(),
        source: source.into(),
        build_id,
        valid: missing.is_empty(),
        size_bytes: if missing.is_empty() { cached_size(dir) } else { 0 },
        missing,
    }
}
