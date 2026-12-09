//! Launcher state: %LOCALAPPDATA%\DeltaCoop\Launcher\state.json (written atomically).
use crate::{fsx, paths};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// GameMaker save folder of the managed copy: %LOCALAPPDATA%\<SAVE_DIR_NAME>. Set with the patcher's
/// existing --savedir option, so the copy never reads or writes the player's real DELTARUNE saves.
pub const SAVE_DIR_NAME: &str = "DELTARUNE_DeltaCoop";

#[derive(Serialize, Deserialize, Clone, Debug, Default)]
#[serde(default)]
pub struct Install {
    /// Folder the copy was made from (Steam or chosen by the user).
    pub source_dir: String,
    pub source_kind: String,
    pub build_id: Option<String>,
    /// DeltaCoop version the managed copy is patched with.
    pub version: String,
    /// Every file of the managed copy -> SHA-256 (patched data.win included).
    pub files: BTreeMap<String, String>,
    /// The six clean data.win files kept in Launcher\originals -> SHA-256.
    pub originals: BTreeMap<String, String>,
    pub save_dir_name: String,
    pub installed_at: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
#[serde(default)]
pub struct State {
    pub schema: u32,
    pub install: Option<Install>,
    /// Version installed before the last update (kept for rollback).
    pub previous_version: Option<String>,
    pub channel: String,
    pub auto_check: bool,
    pub manual_game_dir: Option<String>,
    /// Update manifest address overriding the built-in one (testers, mirrors).
    pub update_url: Option<String>,
    /// UI language: "en" or "ru" (None = from the Windows UI language).
    pub language: Option<String>,
    /// Sidecar backend: "steam" (default) or "udp" (LAN / direct IP).
    pub backend: String,
    /// Turns off background motion and transitions.
    pub reduce_motion: bool,
}

impl Default for State {
    fn default() -> Self {
        State { schema: 1, install: None, previous_version: None, channel: "stable".into(), auto_check: true, manual_game_dir: None, update_url: None, language: None, backend: "steam".into(), reduce_motion: false }
    }
}

fn path() -> std::path::PathBuf { paths::launcher_dir().join("state.json") }

pub fn load() -> State {
    match std::fs::read_to_string(path()) {
        Ok(t) => serde_json::from_str(&t).unwrap_or_else(|e| {
            crate::log::warn(format!("state.json unreadable ({e}); starting with defaults"));
            State::default()
        }),
        Err(_) => State::default(),
    }
}

pub fn save(s: &State) -> Result<(), String> {
    fsx::write_atomic(&path(), serde_json::to_string_pretty(s).unwrap().as_bytes())
}

pub fn now_string() -> String {
    let secs = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    format!("unix:{secs}")
}
