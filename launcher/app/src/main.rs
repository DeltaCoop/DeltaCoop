//! DeltaCoop Launcher — native GPUI front end (launcher 0.2).
//! Backend: the `dcl-core` crate (same logic as launcher 0.1). Unofficial fan project.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod art;
mod assets;
mod i18n;
mod launcher;
mod screens;
mod theme;
mod ui;

use gpui::{px, size, App, AppContext, Application, Bounds, TitlebarOptions, WindowBounds, WindowOptions};
use std::borrow::Cow;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    // Self-update: the new launcher first runs as a separate updater process (dcl_core::update).
    if args.len() == 5 && args[1] == "--apply-self-update" {
        std::process::exit(dcl_core::ops::apply_self_update(&args[2], &args[3], &args[4]));
    }
    // Detached helper watcher (started by PLAY): stops the sidecar after the game closes.
    if args.len() == 3 && args[1] == "--watch-sidecar" {
        if let Ok(pid) = args[2].parse() { dcl_core::launch::watch_detached(pid); }
        return;
    }
    dcl_core::ops::startup();
    // `DeltaCoopLauncher.exe <DeltaCoop-x.zip>` (or a zip dropped on the exe): import it first.
    if let Some(zip) = args.iter().skip(1).find(|a| a.to_lowercase().ends_with(".zip")) { dcl_core::ops::cli_import(zip); }
    // Test/screenshot aid: --size WxH opens the window at that size.
    let win_size = args.iter().position(|a| a == "--size").and_then(|i| args.get(i + 1)).and_then(|s| {
        let (w, h) = s.split_once('x')?; Some((w.parse::<f32>().ok()?, h.parse::<f32>().ok()?))
    }).unwrap_or((1360., 860.));

    Application::new().with_assets(assets::Assets).run(move |cx: &mut App| {
        if let Err(e) = cx.text_system().add_fonts(theme::FONTS.iter().map(|b| Cow::Borrowed(*b)).collect()) {
            dcl_core::log::error(format!("fonts: {e}"));
        }
        let bounds = Bounds::centered(None, size(px(win_size.0), px(win_size.1)), cx);
        let opts = WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(bounds)),
            titlebar: Some(TitlebarOptions { title: Some("DeltaCoop Launcher".into()), appears_transparent: true, traffic_light_position: None }),
            window_min_size: Some(size(px(1100.), px(720.))),
            app_id: Some("DeltaCoopLauncher".into()),
            ..Default::default()
        };
        cx.open_window(opts, |window, cx| cx.new(|cx| launcher::Launcher::new(window, cx))).expect("open window");
        // Closing the window ends the launcher (a running game and its helper are not affected;
        // the detached watcher stops the helper when the game closes).
        cx.on_window_closed(|cx| { if cx.windows().is_empty() { cx.quit(); } }).detach();
        cx.activate(true);
    });
}
