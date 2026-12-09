//! Every directory the launcher may write to. All of them live under
//! %LOCALAPPDATA%\DeltaCoop\Launcher (launcher state) or %LOCALAPPDATA%\DeltaCoop\Game (managed copy).
//! The legacy installer's files in %LOCALAPPDATA%\DeltaCoop (manifest.json, backups\, saves\, logs\,
//! prefs.json) are never written by the launcher.
use std::path::PathBuf;

pub fn local_appdata() -> PathBuf {
    std::env::var_os("LOCALAPPDATA").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("."))
}
pub fn deltacoop_root() -> PathBuf { local_appdata().join("DeltaCoop") }
pub fn launcher_dir() -> PathBuf { deltacoop_root().join("Launcher") }
pub fn logs_dir() -> PathBuf { launcher_dir().join("logs") }
