//! dcl-core: everything the DeltaCoop Launcher does, without a UI.
//! The modules are the backend of launcher 0.1 (src-tauri/src), unchanged except for new settings
//! fields in state.rs; `ops` holds the orchestration that used to live in the Tauri commands.
pub mod fsx;
pub mod install;
pub mod launch;
pub mod log;
pub mod ops;
pub mod package;
pub mod paths;
pub mod proc;
pub mod state;
pub mod steam;
pub mod update;
