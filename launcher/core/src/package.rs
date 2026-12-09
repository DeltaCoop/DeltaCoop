//! DeltaCoop mod packages: the zip built by tools/build_package.py (DeltaCoop/{sidecar,patcher,mod,...}).
//! Unpacked into %LOCALAPPDATA%\DeltaCoop\Launcher\packages\<version>\ with a package.json that records
//! the SHA-256 of every file, so repair can tell a damaged package apart from a good one.
use crate::{fsx, log, paths};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

pub const SIDECAR: &str = "sidecar/DeltaCoopSidecar.exe";
pub const PATCHER: &str = "patcher/DeltaCoopPatcher.exe";
const REQUIRED: [&str; 5] = [SIDECAR, PATCHER, "patcher/umt/UndertaleModLib.dll", "patcher/umt/Underanalyzer.dll", "mod/common/gml_GlobalScript_scr_mp_core.gml"];

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct PackageManifest {
    pub version: String,
    pub files: BTreeMap<String, String>,
}

/// Anything that looks like a game file must never be inside a package (same rule as build_package.py).
pub fn looks_like_game_file(rel: &str) -> bool {
    let l = rel.to_lowercase().replace('\\', "/");
    let name = l.rsplit('/').next().unwrap_or("");
    l.ends_with(".win") || l.ends_with(".ogg") || l.ends_with(".wav") || name == "deltarune.exe"
        || (name.starts_with("audiogroup") && name.ends_with(".dat")) || l.contains("/lang/") || l.starts_with("lang/")
        || name == "options.ini" || name == "dr.ini" || name.starts_with("filech") || l.contains("/mus/") || l.starts_with("mus/")
        || l.ends_with(".xdelta")
}

/// "0.12.0-dev" from the mod's core script (`global.mp_version = "..."`).
pub fn read_mod_version(pkg: &Path) -> Option<String> {
    let text = std::fs::read_to_string(pkg.join("mod/common/gml_GlobalScript_scr_mp_core.gml")).ok()?;
    let i = text.find("global.mp_version")?;
    let rest = &text[i..];
    let q1 = rest.find('"')? + 1;
    let q2 = rest[q1..].find('"')? + q1;
    let v = &rest[q1..q2];
    if valid_version(v) { Some(v.to_string()) } else { None }
}

pub fn valid_version(v: &str) -> bool {
    !v.is_empty() && v.len() <= 40 && v.chars().all(|c| c.is_ascii_alphanumeric() || ".-+".contains(c)) && !v.contains("..")
}

pub fn packages_dir() -> PathBuf { paths::launcher_dir().join("packages") }
pub fn package_dir(version: &str) -> PathBuf { packages_dir().join(version) }

/// Unpack a package zip into staging, validate it, and move it to packages\<version>.
pub fn import_zip(zip_path: &Path) -> Result<PackageManifest, String> {
    log::info(format!("package import: {}", zip_path.display()));
    let staging = paths::launcher_dir().join("staging").join("package");
    fsx::remove_managed_dir(&staging)?;
    std::fs::create_dir_all(&staging).map_err(|e| e.to_string())?;
    let f = std::fs::File::open(zip_path).map_err(|e| format!("cannot open {}: {e}", zip_path.display()))?;
    let mut z = zip::ZipArchive::new(f).map_err(|e| format!("not a valid zip file: {e}"))?;
    for i in 0..z.len() {
        let mut entry = z.by_index(i).map_err(|e| e.to_string())?;
        let name = entry.name().replace('\\', "/");
        // The zip has one top folder "DeltaCoop/"; accept packages with or without it.
        let rel = name.strip_prefix("DeltaCoop/").unwrap_or(&name).to_string();
        if rel.is_empty() || name.ends_with('/') { continue; }
        if looks_like_game_file(&rel) { return Err(format!("the package contains a game file ({rel}); it was rejected")); }
        let safe = fsx::safe_rel(&rel).ok_or_else(|| format!("unsafe path in package: {name}"))?;
        let out = staging.join(safe);
        if let Some(p) = out.parent() { std::fs::create_dir_all(p).map_err(|e| e.to_string())?; }
        let mut w = std::fs::File::create(&out).map_err(|e| format!("{}: {e}", out.display()))?;
        std::io::copy(&mut entry, &mut w).map_err(|e| format!("extracting {rel}: {e}"))?;
    }
    for r in REQUIRED {
        if !staging.join(r).is_file() { return Err(format!("the package is incomplete: {r} is missing")); }
    }
    let version = read_mod_version(&staging).ok_or("cannot read the DeltaCoop version from the package")?;
    let mut files = BTreeMap::new();
    for rel in fsx::list_files(&staging).map_err(|e| e.to_string())? {
        if rel == "package.json" { continue; }
        let h = fsx::sha256_file(&staging.join(&rel)).map_err(|e| e.to_string())?;
        files.insert(rel, h);
    }
    let man = PackageManifest { version: version.clone(), files };
    fsx::write_atomic(&staging.join("package.json"), serde_json::to_string_pretty(&man).unwrap().as_bytes())?;

    let dest = package_dir(&version);
    std::fs::create_dir_all(packages_dir()).map_err(|e| e.to_string())?;
    if dest.exists() {
        let old = packages_dir().join(format!("{version}.replaced"));
        fsx::remove_managed_dir(&old)?;
        fsx::rename_managed(&dest, &old)?;
        fsx::rename_managed(&staging, &dest)?;
        fsx::remove_managed_dir(&old)?;
    } else {
        fsx::rename_managed(&staging, &dest)?;
    }
    log::info(format!("package {version} unpacked to {} ({} files)", dest.display(), man.files.len()));
    Ok(man)
}

pub fn load(version: &str) -> Option<PackageManifest> {
    let text = std::fs::read_to_string(package_dir(version).join("package.json")).ok()?;
    serde_json::from_str(&text).ok()
}

/// Files of an unpacked package that are missing or changed.
pub fn verify(version: &str) -> Result<Vec<String>, String> {
    let man = load(version).ok_or_else(|| format!("package {version} is missing"))?;
    let dir = package_dir(version);
    let mut bad = Vec::new();
    for (rel, want) in &man.files {
        // The sidecar writes its own logs next to itself; those are not package files.
        match fsx::sha256_file(&dir.join(rel)) {
            Ok(h) if &h == want => {}
            _ => bad.push(rel.clone()),
        }
    }
    Ok(bad)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn game_files_rejected() {
        for f in ["data.win", "chapter1_windows/data.win", "DELTARUNE.exe", "mus/x.ogg", "lang/lang_en.json", "filech1_0", "audiogroup1.dat", "dr.ini"] {
            assert!(looks_like_game_file(f), "{f}");
        }
        for f in ["sidecar/DeltaCoopSidecar.exe", "mod/common/common.hooks", "patcher/umt/UndertaleModLib.dll", "README_RU.md"] {
            assert!(!looks_like_game_file(f), "{f}");
        }
    }
    #[test]
    fn versions() {
        assert!(valid_version("0.12.0-dev"));
        assert!(!valid_version("../x"));
        assert!(!valid_version("a b"));
    }
}
