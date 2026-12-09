//! dcl-release: maintainer tool for the signed update manifest (docs/UPDATES.md).
//!
//!   dcl-release keygen <dir>                       new Ed25519 key pair: <dir>\update_private.key, update_public.key
//!   dcl-release add <manifest.json> <stable|dev> <mod|launcher> <file> <url> <version>
//!                   [--changelog <file.md>] [--min-launcher <v>] [--game-build <id>] [--date <yyyy-mm-dd>]
//!                                                  add/replace a release entry (size + SHA-256 computed from <file>)
//!   dcl-release sign <manifest.json> <private.key> writes <manifest.json>.sig
//!   dcl-release verify <manifest.json> <public.key>
//!   dcl-release check <manifest.json> <public.key> [<dir with the release files>]
//!                                                  signature + format, and (with a dir) that every file the
//!                                                  manifest names is there with the same size and SHA-256
//!
//! Keep update_private.key OFFLINE and out of every repository and build. Only the public key goes into
//! the launcher (build env DELTACOOP_UPDATE_PUBKEY).
use dcl_core::{fsx, package, update};
use ed25519_dalek::{Signer, SigningKey};
use std::path::Path;

fn die(msg: impl AsRef<str>) -> ! { eprintln!("error: {}", msg.as_ref()); std::process::exit(1) }

fn random32() -> [u8; 32] {
    use windows_sys::Win32::Security::Cryptography::{BCryptGenRandom, BCRYPT_USE_SYSTEM_PREFERRED_RNG};
    let mut b = [0u8; 32];
    let st = unsafe { BCryptGenRandom(std::ptr::null_mut(), b.as_mut_ptr(), 32, BCRYPT_USE_SYSTEM_PREFERRED_RNG) };
    if st != 0 { die("system random number generator failed"); }
    b
}

fn read_key(p: &str, len: usize) -> Vec<u8> {
    let t = std::fs::read_to_string(p).unwrap_or_else(|e| die(format!("{p}: {e}")));
    update::from_hex(t.trim()).filter(|k| k.len() == len).unwrap_or_else(|| die(format!("{p}: not a {len}-byte hex key")))
}

fn opt(args: &[String], name: &str) -> Option<String> {
    args.iter().position(|a| a == name).and_then(|i| args.get(i + 1).cloned())
}

fn main() {
    let a: Vec<String> = std::env::args().collect();
    match a.get(1).map(String::as_str) {
        Some("keygen") if a.len() == 3 => {
            let dir = Path::new(&a[2]);
            let (sk_p, pk_p) = (dir.join("update_private.key"), dir.join("update_public.key"));
            if sk_p.exists() { die(format!("{} exists; refusing to overwrite a key", sk_p.display())); }
            std::fs::create_dir_all(dir).unwrap_or_else(|e| die(e.to_string()));
            let sk = SigningKey::from_bytes(&random32());
            std::fs::write(&sk_p, fsx::hex(&sk.to_bytes())).unwrap_or_else(|e| die(e.to_string()));
            std::fs::write(&pk_p, fsx::hex(sk.verifying_key().as_bytes())).unwrap_or_else(|e| die(e.to_string()));
            println!("private key: {}  (keep it secret and offline)", sk_p.display());
            println!("public key:  {}", pk_p.display());
            println!("build the launcher with: DELTACOOP_UPDATE_PUBKEY={}", fsx::hex(sk.verifying_key().as_bytes()));
        }
        Some("add") if a.len() >= 8 => {
            let (man_p, channel, kind, file, url, version) = (&a[2], &a[3], &a[4], &a[5], &a[6], &a[7]);
            if channel != "stable" && channel != "dev" { die("channel must be stable or dev"); }
            if kind != "mod" && kind != "launcher" { die("kind must be mod or launcher"); }
            if !package::valid_version(version) { die("invalid version"); }
            let mut m: update::Manifest = if Path::new(man_p).exists() {
                serde_json::from_str(&std::fs::read_to_string(man_p).unwrap()).unwrap_or_else(|e| die(format!("{man_p}: {e}")))
            } else {
                update::Manifest { schema: 1, stable: Default::default(), dev: Default::default() }
            };
            let size = std::fs::metadata(file).unwrap_or_else(|e| die(format!("{file}: {e}"))).len();
            let sha256 = fsx::sha256_file(Path::new(file)).unwrap();
            let changelog = opt(&a, "--changelog").map(|p| std::fs::read_to_string(p).unwrap_or_else(|e| die(e.to_string()))).unwrap_or_default();
            let r = update::Release {
                version: version.clone(), url: url.clone(), size, sha256, changelog,
                date: opt(&a, "--date").unwrap_or_default(), min_launcher: opt(&a, "--min-launcher"), game_build: opt(&a, "--game-build"),
            };
            let ch = if channel == "dev" { &mut m.dev } else { &mut m.stable };
            let slot = if kind == "mod" { &mut ch.mod_release } else { &mut ch.launcher };
            if kind == "mod" {
                if let Some(old) = slot.take() { if old.version != r.version { ch.history.insert(0, old); } }
                ch.history.retain(|h| h.version != r.version);
                ch.history.truncate(20);
                ch.mod_release = Some(r);
            } else {
                *slot = Some(r);
            }
            update::validate(&m).unwrap_or_else(|e| die(e));
            std::fs::write(man_p, serde_json::to_string_pretty(&m).unwrap()).unwrap();
            println!("{man_p}: {channel} {kind} = {version} ({size} bytes). Sign it again before uploading.");
        }
        Some("sign") if a.len() == 4 => {
            let data = std::fs::read(&a[2]).unwrap_or_else(|e| die(e.to_string()));
            let m: update::Manifest = serde_json::from_slice(&data).unwrap_or_else(|e| die(format!("manifest: {e}")));
            update::validate(&m).unwrap_or_else(|e| die(e));
            let sk = SigningKey::from_bytes(&read_key(&a[3], 32).try_into().unwrap());
            let sig = fsx::hex(&sk.sign(&data).to_bytes());
            std::fs::write(format!("{}.sig", a[2]), &sig).unwrap();
            println!("signed: {}.sig", a[2]);
        }
        Some("verify") if a.len() == 4 => {
            let data = std::fs::read(&a[2]).unwrap_or_else(|e| die(e.to_string()));
            let sig = std::fs::read_to_string(format!("{}.sig", a[2])).unwrap_or_else(|e| die(e.to_string()));
            let pk = fsx::hex(&read_key(&a[3], 32));
            match update::verify_signature(&data, &sig, &pk) { Ok(()) => println!("signature OK"), Err(e) => die(e) }
        }
        Some("check") if a.len() == 4 || a.len() == 5 => {
            let data = std::fs::read(&a[2]).unwrap_or_else(|e| die(e.to_string()));
            let sig = std::fs::read_to_string(format!("{}.sig", a[2])).unwrap_or_else(|e| die(e.to_string()));
            let pk = fsx::hex(&read_key(&a[3], 32));
            update::verify_signature(&data, &sig, &pk).unwrap_or_else(|e| die(e));
            let m: update::Manifest = serde_json::from_slice(&data).unwrap_or_else(|e| die(format!("manifest: {e}")));
            update::validate(&m).unwrap_or_else(|e| die(e));
            println!("signature OK, format OK");
            let mut bad = 0;
            for (chn, ch) in [("stable", &m.stable), ("dev", &m.dev)] {
                let mods = update::mod_releases(ch);
                for (kind, r) in mods.iter().map(|r| ("mod", r)).chain(ch.launcher.iter().map(|r| ("launcher", r))) {
                    let name = r.url.rsplit('/').next().unwrap_or("");
                    let mut line = format!("{chn:6} {kind:8} {:14} {:>10} bytes  {}", r.version, r.size, r.url);
                    if let Some(dir) = a.get(4) {
                        let p = Path::new(dir).join(name);
                        if p.is_file() {
                            let size = std::fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
                            let sha = fsx::sha256_file(&p).unwrap_or_default();
                            if size == r.size && sha.eq_ignore_ascii_case(&r.sha256) { line += "  [file matches]"; } else { line += "  [FILE DIFFERS]"; bad += 1; }
                        } else { line += "  [no local file]"; }
                    }
                    println!("{line}");
                }
            }
            if bad > 0 { die(format!("{bad} file(s) differ from the manifest")); }
        }
        _ => die("usage: dcl-release keygen <dir> | add <manifest> <stable|dev> <mod|launcher> <file> <url> <version> [options] | sign <manifest> <private.key> | verify <manifest> <public.key> | check <manifest> <public.key> [<dir>]"),
    }
}
