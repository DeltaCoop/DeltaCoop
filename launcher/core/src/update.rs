//! Updates for the DeltaCoop mod package and for the launcher itself.
//!
//! The update source is one signed JSON manifest (format: docs/UPDATES.md), for example
//! a file attached to a fixed GitHub release. The manifest is only trusted when its Ed25519 signature
//! (manifest.json.sig, hex) verifies against the public key compiled into this launcher; every
//! download must then match the manifest's size and SHA-256. Nothing from a manifest is executed:
//! mod packages go through the same import checks as a local zip, and a launcher download must be the
//! exact signed file.
use crate::{fsx, log, package, paths};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::{Deserialize, Serialize};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

/// Hex Ed25519 public key, baked in at build time (env DELTACOOP_UPDATE_PUBKEY). Empty = updates disabled.
pub const PUBLIC_KEY_HEX: &str = match option_env!("DELTACOOP_UPDATE_PUBKEY") { Some(k) => k, None => "" };
/// Default manifest URL, baked in at build time (env DELTACOOP_UPDATE_URL); can be overridden in state.json.
pub const DEFAULT_URL: &str = match option_env!("DELTACOOP_UPDATE_URL") { Some(u) => u, None => "" };

const MAX_MANIFEST: u64 = 1 << 20;
const MAX_DOWNLOAD: u64 = 2 << 30;

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Release {
    pub version: String,
    pub url: String,
    pub size: u64,
    pub sha256: String,
    #[serde(default)]
    pub changelog: String,
    #[serde(default)]
    pub date: String,
    /// Mod releases: the oldest launcher that can install this package.
    #[serde(default)]
    pub min_launcher: Option<String>,
    /// Mod releases: the DELTARUNE Steam build the package was tested with (advisory).
    #[serde(default)]
    pub game_build: Option<String>,
}

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
pub struct ChannelInfo {
    #[serde(rename = "mod")]
    pub mod_release: Option<Release>,
    pub launcher: Option<Release>,
    /// Older releases, newest first (shown in NEWS).
    #[serde(default)]
    pub history: Vec<Release>,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
pub struct Manifest {
    pub schema: u32,
    pub stable: ChannelInfo,
    pub dev: ChannelInfo,
}

impl Manifest {
    pub fn channel(&self, ch: &str) -> &ChannelInfo { if ch == "dev" { &self.dev } else { &self.stable } }
}

/// Semantic-version order (0.12.0 > 0.12.0-dev > 0.11.1).
pub fn cmp_version(a: &str, b: &str) -> std::cmp::Ordering {
    use std::cmp::Ordering::*;
    let split = |s: &str| -> (Vec<u64>, String) {
        let (core, pre) = s.split_once('-').unwrap_or((s, ""));
        (core.split('.').map(|x| x.parse().unwrap_or(0)).collect(), pre.to_string())
    };
    let (na, pa) = split(a);
    let (nb, pb) = split(b);
    for i in 0..na.len().max(nb.len()) {
        let o = na.get(i).unwrap_or(&0).cmp(nb.get(i).unwrap_or(&0));
        if o != Equal { return o; }
    }
    match (pa.is_empty(), pb.is_empty()) {
        (true, true) => Equal,
        (true, false) => Greater,
        (false, true) => Less,
        _ => pa.cmp(&pb),
    }
}

fn check_url(url: &str) -> Result<(), String> {
    let l = url.to_ascii_lowercase();
    // HTTPS only; plain http is accepted for a server on this PC (testing).
    if l.starts_with("https://") || l.starts_with("http://127.0.0.1:") || l.starts_with("http://localhost:") { Ok(()) }
    else { Err(format!("refusing a non-HTTPS update address: {url}")) }
}

fn agent() -> ureq::Agent {
    ureq::AgentBuilder::new()
        .timeout_connect(std::time::Duration::from_secs(15))
        .timeout_read(std::time::Duration::from_secs(60))
        .user_agent(concat!("DeltaCoopLauncher/", env!("CARGO_PKG_VERSION")))
        .build()
}

fn get_small(url: &str) -> Result<Vec<u8>, String> {
    check_url(url)?;
    let resp = agent().get(url).call().map_err(|e| format!("cannot reach the update server: {e}"))?;
    let mut buf = Vec::new();
    resp.into_reader().take(MAX_MANIFEST + 1).read_to_end(&mut buf).map_err(|e| e.to_string())?;
    if buf.len() as u64 > MAX_MANIFEST { return Err("update manifest is too large".into()); }
    Ok(buf)
}

pub fn verify_signature(data: &[u8], sig_hex: &str, key_hex: &str) -> Result<(), String> {
    let key_bytes = from_hex(key_hex.trim()).filter(|k| k.len() == 32).ok_or("this launcher has no valid update key")?;
    let key = VerifyingKey::from_bytes(&key_bytes.try_into().unwrap()).map_err(|_| "invalid update key")?;
    let sig_bytes = from_hex(sig_hex.trim()).filter(|s| s.len() == 64).ok_or("the update signature is malformed")?;
    let sig = Signature::from_bytes(&sig_bytes.try_into().unwrap());
    key.verify_strict(data, &sig).map_err(|_| "the update manifest signature is NOT valid; the update was refused".to_string())
}

pub fn from_hex(s: &str) -> Option<Vec<u8>> {
    if s.len() % 2 != 0 { return None; }
    (0..s.len()).step_by(2).map(|i| u8::from_str_radix(&s[i..i + 2], 16).ok()).collect()
}

fn validate_release(r: &Release, what: &str) -> Result<(), String> {
    if !package::valid_version(&r.version) { return Err(format!("{what}: invalid version")); }
    check_url(&r.url)?;
    if r.size == 0 || r.size > MAX_DOWNLOAD { return Err(format!("{what}: invalid size")); }
    if r.sha256.len() != 64 || from_hex(&r.sha256).is_none() { return Err(format!("{what}: invalid sha256")); }
    Ok(())
}

pub fn validate(m: &Manifest) -> Result<(), String> {
    if m.schema != 1 { return Err(format!("unsupported manifest schema {}", m.schema)); }
    for (name, ch) in [("stable", &m.stable), ("dev", &m.dev)] {
        if let Some(r) = &ch.mod_release { validate_release(r, &format!("{name} mod"))?; }
        if let Some(r) = &ch.launcher { validate_release(r, &format!("{name} launcher"))?; }
    }
    Ok(())
}

/// Verify `data` against `sig` with the built-in key, then parse and validate it.
fn parse_verified(data: &[u8], sig: &[u8]) -> Result<Manifest, String> {
    verify_signature(data, &String::from_utf8_lossy(sig), PUBLIC_KEY_HEX)?;
    let m: Manifest = serde_json::from_slice(data).map_err(|e| format!("the update manifest is invalid: {e}"))?;
    validate(&m)?;
    Ok(m)
}

/// A verified manifest and where it came from.
#[derive(Clone, Debug)]
pub struct Fetched {
    pub manifest: Manifest,
    /// Set when the server could not be used and the last verified copy on this PC was used instead
    /// (the reason, for the UI).
    pub offline: Option<String>,
    /// When the manifest was last downloaded and verified (unix seconds).
    pub fetched_at: u64,
}

#[derive(Serialize, Deserialize, Default)]
struct CacheMeta { url: String, etag: Option<String>, fetched_at: u64 }

fn cache_dir() -> PathBuf { paths::launcher_dir().join("cache") }
fn now_secs() -> u64 { std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0) }

/// The last verified manifest for `url`, re-verified (the cache is never trusted blindly).
fn cached(url: &str) -> Option<(Manifest, CacheMeta)> {
    let meta: CacheMeta = serde_json::from_slice(&std::fs::read(cache_dir().join("manifest.meta.json")).ok()?).ok()?;
    if meta.url != url { return None; }
    let data = std::fs::read(cache_dir().join("manifest.json")).ok()?;
    let sig = std::fs::read(cache_dir().join("manifest.json.sig")).ok()?;
    match parse_verified(&data, &sig) {
        Ok(m) => Some((m, meta)),
        Err(e) => { log::warn(format!("cached manifest ignored: {e}")); None }
    }
}

fn store_cache(url: &str, etag: Option<String>, data: &[u8], sig: &[u8]) -> u64 {
    let now = now_secs();
    let _ = std::fs::create_dir_all(cache_dir());
    let meta = CacheMeta { url: url.to_string(), etag, fetched_at: now };
    let ok = fsx::write_atomic(&cache_dir().join("manifest.json"), data).is_ok()
        && fsx::write_atomic(&cache_dir().join("manifest.json.sig"), sig).is_ok()
        && fsx::write_atomic(&cache_dir().join("manifest.meta.json"), serde_json::to_string(&meta).unwrap().as_bytes()).is_ok();
    if !ok { log::warn("could not store the manifest cache"); }
    now
}

/// Download manifest.json and manifest.json.sig, verify, parse and validate.
///
/// The last verified copy is kept on this PC with its ETag: an unchanged manifest costs one small
/// conditional request (HTTP 304), and when the server cannot be reached, or the new files do not
/// verify (for example while a release is being published and the signature is not there yet), the
/// last verified copy is used and `offline` says why. A manifest is only ever used after its
/// signature verified.
pub fn fetch_manifest(url: &str) -> Result<Fetched, String> {
    if PUBLIC_KEY_HEX.is_empty() { return Err("this launcher build has no update key, so it cannot check for updates".into()); }
    if url.is_empty() { return Err("no update address is configured".into()); }
    check_url(url)?;
    let cache = cached(url);
    let fresh = (|| -> Result<Fetched, String> {
        let mut req = agent().get(url);
        if let Some(tag) = cache.as_ref().and_then(|(_, m)| m.etag.clone()) { req = req.set("If-None-Match", &tag); }
        let resp = req.call().map_err(|e| format!("cannot reach the update server: {e}"))?;
        if resp.status() == 304 {
            if let Some((m, meta)) = &cache {
                // unchanged: refresh the timestamp only
                let data = std::fs::read(cache_dir().join("manifest.json")).map_err(|e| e.to_string())?;
                let sig = std::fs::read(cache_dir().join("manifest.json.sig")).map_err(|e| e.to_string())?;
                let at = store_cache(url, meta.etag.clone(), &data, &sig);
                return Ok(Fetched { manifest: m.clone(), offline: None, fetched_at: at });
            }
            return Err("the update server answered 304 without a cached copy".into());
        }
        let etag = resp.header("ETag").map(|s| s.to_string());
        let mut data = Vec::new();
        resp.into_reader().take(MAX_MANIFEST + 1).read_to_end(&mut data).map_err(|e| e.to_string())?;
        if data.len() as u64 > MAX_MANIFEST { return Err("update manifest is too large".into()); }
        let sig = get_small(&format!("{url}.sig"))?;
        let m = parse_verified(&data, &sig)?;
        let at = store_cache(url, etag, &data, &sig);
        Ok(Fetched { manifest: m, offline: None, fetched_at: at })
    })();
    match fresh {
        Ok(f) => {
            log::info(format!("manifest OK from {url}: stable mod {:?}, dev mod {:?}", f.manifest.stable.mod_release.as_ref().map(|r| &r.version), f.manifest.dev.mod_release.as_ref().map(|r| &r.version)));
            Ok(f)
        }
        Err(e) => match cache {
            Some((m, meta)) => {
                log::warn(format!("update check failed ({e}); using the copy verified at unix:{}", meta.fetched_at));
                Ok(Fetched { manifest: m, offline: Some(e), fetched_at: meta.fetched_at })
            }
            None => Err(e),
        },
    }
}

/// Every mod release of a channel, newest first (the current one, then its history), without duplicates.
pub fn mod_releases(ch: &ChannelInfo) -> Vec<Release> {
    let mut v: Vec<Release> = Vec::new();
    for r in ch.mod_release.iter().chain(ch.history.iter()) {
        if !v.iter().any(|x| x.version == r.version) { v.push(r.clone()); }
    }
    v.sort_by(|a, b| cmp_version(&b.version, &a.version));
    v
}

fn download_dir() -> PathBuf { paths::launcher_dir().join("downloads") }

/// Download `r` to Launcher\downloads\<name>, resuming a partial download, then check size and SHA-256.
pub fn download(r: &Release, name: &str, progress: &dyn Fn(u64, u64)) -> Result<PathBuf, String> {
    validate_release(r, "download")?;
    std::fs::create_dir_all(download_dir()).map_err(|e| e.to_string())?;
    let dst = download_dir().join(name);
    if dst.is_file() && fsx::sha256_file(&dst).ok().as_deref() == Some(r.sha256.to_lowercase().as_str()) {
        return Ok(dst);
    }
    let part = download_dir().join(format!("{name}.part"));
    let mut have = std::fs::metadata(&part).map(|m| m.len()).unwrap_or(0);
    if have >= r.size { let _ = std::fs::remove_file(&part); have = 0; }
    let mut req = agent().get(&r.url);
    if have > 0 { req = req.set("Range", &format!("bytes={have}-")); }
    let resp = req.call().map_err(|e| format!("download failed: {e}"))?;
    let resumed = resp.status() == 206;
    if !resumed { have = 0; }
    log::info(format!("download {} -> {} ({})", r.url, dst.display(), if resumed { format!("resuming at {have}") } else { "from start".into() }));
    let mut f = std::fs::OpenOptions::new().create(true).write(true).append(resumed).truncate(!resumed).open(&part).map_err(|e| e.to_string())?;
    let mut rd = resp.into_reader().take(r.size - have + 1);
    let mut buf = vec![0u8; 1 << 16];
    let mut done = have;
    loop {
        let n = rd.read(&mut buf).map_err(|e| format!("download interrupted: {e}. Try again to continue."))?;
        if n == 0 { break; }
        done += n as u64;
        if done > r.size { return Err("the download is larger than announced; refused".into()); }
        f.write_all(&buf[..n]).map_err(|e| e.to_string())?;
        progress(done, r.size);
    }
    f.sync_all().map_err(|e| e.to_string())?;
    drop(f);
    if done != r.size { return Err(format!("download incomplete ({done} of {} bytes). Try again to continue.", r.size)); }
    let h = fsx::sha256_file(&part).map_err(|e| e.to_string())?;
    if !h.eq_ignore_ascii_case(&r.sha256) {
        let _ = std::fs::remove_file(&part);
        log::error(format!("download hash mismatch for {}: got {h}, want {}", r.url, r.sha256));
        return Err("the downloaded file is damaged or was altered (SHA-256 mismatch); it was deleted".into());
    }
    let _ = std::fs::remove_file(&dst);
    std::fs::rename(&part, &dst).map_err(|e| e.to_string())?;
    Ok(dst)
}

/// Remove downloaded files other than `keep`.
pub fn clean_downloads(keep: &[&str]) {
    if let Ok(rd) = std::fs::read_dir(download_dir()) {
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_string();
            if !keep.iter().any(|k| *k == n) { let _ = std::fs::remove_file(e.path()); }
        }
    }
}

// ---------------------------------------------------------------- launcher self-update

/// Step 1 (running launcher): start the verified new exe as the updater and let the caller quit.
pub fn start_self_update(new_exe: &Path) -> Result<(), String> {
    let current = std::env::current_exe().map_err(|e| e.to_string())?;
    let runner = paths::launcher_dir().join("downloads").join("updater.exe");
    let _ = std::fs::remove_file(&runner);
    std::fs::copy(new_exe, &runner).map_err(|e| format!("cannot prepare the updater: {e}"))?;
    let want = fsx::sha256_file(new_exe).map_err(|e| e.to_string())?;
    log::info(format!("self-update: starting updater for {}", current.display()));
    std::process::Command::new(&runner)
        .arg("--apply-self-update").arg(std::process::id().to_string()).arg(&current).arg(&want)
        .spawn().map_err(|e| format!("cannot start the updater: {e}"))?;
    Ok(())
}

/// Step 2 (the updater process): wait for the old launcher to exit, replace it, start the new one.
/// The old exe is renamed to .old first, so a failed copy can be undone.
pub fn apply_self_update(old_pid: u32, target: &Path, want_sha: &str) -> Result<(), String> {
    let me = std::env::current_exe().map_err(|e| e.to_string())?;
    let t0 = std::time::Instant::now();
    while crate::proc::pid_alive(old_pid) {
        if t0.elapsed() > std::time::Duration::from_secs(30) { return Err("the old launcher did not exit".into()); }
        std::thread::sleep(std::time::Duration::from_millis(200));
    }
    let backup = target.with_extension("exe.old");
    let _ = std::fs::remove_file(&backup);
    std::fs::rename(target, &backup).map_err(|e| format!("cannot move the old launcher: {e}"))?;
    let res = std::fs::copy(&me, target).map_err(|e| e.to_string()).and_then(|_| {
        let h = fsx::sha256_file(target).map_err(|e| e.to_string())?;
        if h.eq_ignore_ascii_case(want_sha) { Ok(()) } else { Err("copied launcher does not match".into()) }
    });
    if let Err(e) = res {
        let _ = std::fs::remove_file(target);
        let _ = std::fs::rename(&backup, target);
        log::error(format!("self-update failed, old launcher restored: {e}"));
        let _ = std::process::Command::new(target).spawn();
        return Err(e);
    }
    log::info(format!("self-update: {} replaced", target.display()));
    std::process::Command::new(target).spawn().map_err(|e| e.to_string())?;
    Ok(())
}

/// On start: remove the previous launcher left behind by a successful self-update.
pub fn cleanup_after_self_update() {
    if let Ok(me) = std::env::current_exe() {
        let old = me.with_extension("exe.old");
        if old.is_file() && std::fs::remove_file(&old).is_ok() { log::info("removed the previous launcher version"); }
    }
    // The updater copy and the downloaded launcher are no longer needed.
    if let Ok(rd) = std::fs::read_dir(download_dir()) {
        for e in rd.flatten() {
            let n = e.file_name().to_string_lossy().to_lowercase();
            if n == "updater.exe" || (n.starts_with("deltacooplauncher-") && n.ends_with(".exe")) { let _ = std::fs::remove_file(e.path()); }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cmp::Ordering::*;
    #[test]
    fn versions() {
        assert_eq!(cmp_version("0.12.0", "0.11.1"), Greater);
        assert_eq!(cmp_version("0.12.0", "0.12.0-dev"), Greater);
        assert_eq!(cmp_version("0.12.0-dev", "0.11.9"), Greater);
        assert_eq!(cmp_version("0.11.1", "0.11.1"), Equal);
        assert_eq!(cmp_version("0.9.0", "0.10.0"), Less);
    }
    #[test]
    fn signatures() {
        use ed25519_dalek::{Signer, SigningKey};
        let sk = SigningKey::from_bytes(&[7u8; 32]);
        let pk = fsx::hex(sk.verifying_key().as_bytes());
        let data = b"{\"schema\":1}";
        let sig = fsx::hex(&sk.sign(data).to_bytes());
        assert!(verify_signature(data, &sig, &pk).is_ok());
        assert!(verify_signature(b"{\"schema\":2}", &sig, &pk).is_err());
        let other = fsx::hex(SigningKey::from_bytes(&[8u8; 32]).verifying_key().as_bytes());
        assert!(verify_signature(data, &sig, &other).is_err());
        assert!(verify_signature(data, "zz", &pk).is_err());
    }
    #[test]
    fn release_lists() {
        let r = |v: &str| Release { version: v.into(), url: "https://x/y.zip".into(), size: 1, sha256: "0".repeat(64), changelog: String::new(), date: String::new(), min_launcher: None, game_build: None };
        let ch = ChannelInfo { mod_release: Some(r("0.11.1")), launcher: None, history: vec![r("0.9.0"), r("0.11.1"), r("0.10.0")] };
        let v: Vec<String> = mod_releases(&ch).into_iter().map(|r| r.version).collect();
        assert_eq!(v, vec!["0.11.1", "0.10.0", "0.9.0"]);
        assert!(mod_releases(&ChannelInfo::default()).is_empty());
    }
    #[test]
    fn urls() {
        assert!(check_url("https://github.com/x/y/releases/download/manifest/manifest.json").is_ok());
        assert!(check_url("http://127.0.0.1:8765/manifest.json").is_ok());
        assert!(check_url("http://example.com/manifest.json").is_err());
        assert!(check_url("file:///C:/x").is_err());
    }
}
