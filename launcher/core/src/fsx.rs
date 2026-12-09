//! File helpers with the launcher's safety rules:
//! - hashing and copying stream the data (one pass, hash of what was read);
//! - anything the launcher deletes or renames must lie inside its own managed folders.
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Component, Path, PathBuf};

pub fn sha256_file(p: &Path) -> std::io::Result<String> {
    let mut f = std::fs::File::open(p)?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 { break; }
        h.update(&buf[..n]);
    }
    Ok(hex(&h.finalize()))
}

pub fn hex(b: &[u8]) -> String {
    b.iter().map(|x| format!("{x:02x}")).collect()
}

/// Copy `src` to `dst` (parent dirs created, `dst` must not exist), returning the SHA-256 of the bytes
/// read from `src`. The copy is then re-read and compared, so a bad write is caught here.
pub fn copy_verified(src: &Path, dst: &Path) -> Result<(String, u64), String> {
    if dst.exists() { return Err(format!("refusing to overwrite {}", dst.display())); }
    if let Some(parent) = dst.parent() { std::fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?; }
    let mut r = std::fs::File::open(src).map_err(|e| format!("{}: {e}", src.display()))?;
    let mut w = std::fs::OpenOptions::new().write(true).create_new(true).open(dst).map_err(|e| format!("{}: {e}", dst.display()))?;
    let mut h = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    let mut total = 0u64;
    loop {
        let n = r.read(&mut buf).map_err(|e| format!("{}: {e}", src.display()))?;
        if n == 0 { break; }
        h.update(&buf[..n]);
        w.write_all(&buf[..n]).map_err(|e| format!("{}: {e}", dst.display()))?;
        total += n as u64;
    }
    w.sync_all().map_err(|e| format!("{}: {e}", dst.display()))?;
    drop(w);
    let want = hex(&h.finalize());
    let got = sha256_file(dst).map_err(|e| format!("{}: {e}", dst.display()))?;
    if got != want { return Err(format!("verification failed after copying {}", src.display())); }
    Ok((want, total))
}

/// All regular files under `root`, as relative paths with forward slashes, sorted.
pub fn list_files(root: &Path) -> std::io::Result<Vec<String>> {
    fn walk(base: &Path, dir: &Path, out: &mut Vec<String>) -> std::io::Result<()> {
        for e in std::fs::read_dir(dir)? {
            let e = e?;
            let ft = e.file_type()?;
            if ft.is_symlink() { continue; } // never follow links out of the tree
            let p = e.path();
            if ft.is_dir() { walk(base, &p, out)?; }
            else if ft.is_file() {
                out.push(p.strip_prefix(base).unwrap().to_string_lossy().replace('\\', "/"));
            }
        }
        Ok(())
    }
    let mut out = Vec::new();
    walk(root, root, &mut out)?;
    out.sort();
    Ok(out)
}

/// A relative path from a manifest or archive is acceptable only if it stays inside its root.
pub fn safe_rel(rel: &str) -> Option<PathBuf> {
    let p = Path::new(rel);
    if rel.is_empty() || p.is_absolute() { return None; }
    let mut out = PathBuf::new();
    for c in p.components() {
        match c {
            Component::Normal(s) => out.push(s),
            Component::CurDir => {}
            _ => return None, // "..", drive prefixes, root
        }
    }
    if out.as_os_str().is_empty() { None } else { Some(out) }
}

/// True when `p` is strictly inside one of the launcher-owned roots:
/// %LOCALAPPDATA%\DeltaCoop\Launcher, %LOCALAPPDATA%\DeltaCoop\Game, or a Game.* sibling (staging / old).
pub fn is_managed(p: &Path) -> bool {
    let root = crate::paths::deltacoop_root();
    let rel = match p.strip_prefix(&root) { Ok(r) => r, Err(_) => return false };
    if rel.components().any(|c| !matches!(c, Component::Normal(_))) { return false; }
    let first = match rel.components().next() { Some(Component::Normal(s)) => s.to_string_lossy().to_lowercase(), _ => return false };
    let inside_launcher = first == "launcher" && rel.components().count() >= 2;
    let game_tree = first == "game" || first.starts_with("game.");
    inside_launcher || game_tree
}

/// Remove a directory tree, but only inside the launcher's own folders.
pub fn remove_managed_dir(p: &Path) -> Result<(), String> {
    if !p.exists() { return Ok(()); }
    if !is_managed(p) { return Err(format!("refusing to delete {} (outside the DeltaCoop launcher folders)", p.display())); }
    std::fs::remove_dir_all(p).map_err(|e| format!("cannot delete {}: {e}", p.display()))
}

/// Rename inside the launcher's own folders only.
pub fn rename_managed(from: &Path, to: &Path) -> Result<(), String> {
    if !is_managed(from) || !is_managed(to) { return Err(format!("refusing to move {} -> {}", from.display(), to.display())); }
    std::fs::rename(from, to).map_err(|e| format!("cannot move {} -> {}: {e}", from.display(), to.display()))
}

/// Write a file atomically: temp file next to it, flushed, then renamed over the target.
pub fn write_atomic(p: &Path, data: &[u8]) -> Result<(), String> {
    if let Some(parent) = p.parent() { std::fs::create_dir_all(parent).map_err(|e| e.to_string())?; }
    let tmp = p.with_extension("tmp");
    {
        let mut f = std::fs::File::create(&tmp).map_err(|e| format!("{}: {e}", tmp.display()))?;
        f.write_all(data).map_err(|e| e.to_string())?;
        f.sync_all().map_err(|e| e.to_string())?;
    }
    std::fs::rename(&tmp, p).map_err(|e| format!("{}: {e}", p.display()))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rel_paths() {
        assert!(safe_rel("mod/common/a.gml").is_some());
        assert!(safe_rel("../x").is_none());
        assert!(safe_rel("a/../../x").is_none());
        assert!(safe_rel("C:\\x").is_none());
        assert!(safe_rel("/x").is_none());
        assert!(safe_rel("").is_none());
    }
    #[test]
    fn managed_roots() {
        let root = crate::paths::deltacoop_root();
        assert!(is_managed(&root.join("Launcher").join("staging")));
        assert!(is_managed(&root.join("Game")));
        assert!(is_managed(&root.join("Game.staging").join("x")));
        assert!(!is_managed(&root.join("Launcher")));
        assert!(!is_managed(&root.join("backups")));
        assert!(!is_managed(&root.join("manifest.json")));
        assert!(!is_managed(&root));
        assert!(!is_managed(&root.join("Launcher").join("..").join("backups")));
        assert!(!is_managed(Path::new("C:\\Program Files (x86)\\Steam\\steamapps\\common\\DELTARUNE")));
    }
}
