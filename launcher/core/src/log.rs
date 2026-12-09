//! Plain-text launcher log: %LOCALAPPDATA%\DeltaCoop\Launcher\logs\launcher_<yyyymmdd>.log.
//! Never log secrets: callers pass only paths, versions, hashes and error texts.
use std::io::Write;
use std::sync::Mutex;

static LOCK: Mutex<()> = Mutex::new(());

fn stamp() -> (String, String) {
    // Local time without extra crates: use the Windows API.
    #[repr(C)]
    #[derive(Default)]
    struct SystemTime { y: u16, mo: u16, _dow: u16, d: u16, h: u16, mi: u16, s: u16, ms: u16 }
    extern "system" { fn GetLocalTime(t: *mut SystemTime); }
    let mut t = SystemTime::default();
    unsafe { GetLocalTime(&mut t) };
    (format!("{:04}{:02}{:02}", t.y, t.mo, t.d), format!("{:04}-{:02}-{:02} {:02}:{:02}:{:02}.{:03}", t.y, t.mo, t.d, t.h, t.mi, t.s, t.ms))
}

pub fn write(level: &str, msg: &str) {
    let _g = LOCK.lock().unwrap_or_else(|e| e.into_inner());
    let dir = crate::paths::logs_dir();
    let _ = std::fs::create_dir_all(&dir);
    let (day, now) = stamp();
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(dir.join(format!("launcher_{day}.log"))) {
        let _ = writeln!(f, "{now} [{level}] {msg}");
    }
}

pub fn info(msg: impl AsRef<str>) { write("INFO", msg.as_ref()) }
#[allow(dead_code)]
pub fn warn(msg: impl AsRef<str>) { write("WARN", msg.as_ref()) }
#[allow(dead_code)]
pub fn error(msg: impl AsRef<str>) { write("ERROR", msg.as_ref()) }
