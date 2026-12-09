//! The root view: application state, background operations, the game-style menu system, toasts,
//! the Yes/No dialogue and the window shell (title bar, page, bottom command bar). Screens: `screens/`.
//!
//! Window controls: the title bar is deliberately *outside* the focus-tracked element. GPUI gives a
//! focusable element a mouse-down listener that calls `prevent_default()`, and on Windows a non-client
//! mouse-down that GPUI reports as handled never reaches DefWindowProc: no drag, and Min/Max/Close are
//! never armed. That was the 0.3.0 bug.
use crate::art::{Fountain, Sparkles};
use crate::i18n::{self, t, tf, Lang};
use crate::theme::{self as th};
use crate::ui::{self, ico, txt};
use dcl_core::ops::{self, GameEvent, Progress, Status, UpdateInfo, VerifyResult};
use futures::channel::mpsc;
use futures::StreamExt;
use gpui::prelude::*;
use gpui::{canvas, div, point, px, Animation, AnimationExt as _, AnyElement, Bounds, Context, ElementId, Entity, FocusHandle, KeyDownEvent, Pixels, ScrollHandle, Window, WindowControlArea};
use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Page { Home, Install, News, Credits, Settings }

/// The command bar. (0.4: no MULTIPLAYER page; the connection mode lives in CONFIG. Multiplayer itself is
/// in the game: the mod's lobby in the chapter select.)
pub const PAGES: [(Page, &str); 5] = [
    (Page::Home, "nav.home"), (Page::Install, "nav.install"),
    (Page::News, "nav.news"), (Page::Credits, "nav.credits"), (Page::Settings, "nav.settings"),
];

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum OpKind { Install, Repair, Verify, ModUpdate, Rollback, LauncherUpdate, Uninstall, Import, Launch }

impl OpKind {
    pub fn label_key(self) -> &'static str {
        match self {
            OpKind::Install => "op.install", OpKind::Repair => "op.repair", OpKind::Verify => "op.verify", OpKind::ModUpdate => "op.update",
            OpKind::Rollback => "op.rollback", OpKind::LauncherUpdate => "op.launcherUpdate", OpKind::Uninstall => "op.uninstall",
            OpKind::Import => "op.import", OpKind::Launch => "op.launch",
        }
    }
}

pub struct Op { pub kind: OpKind, pub progress: Option<Progress> }

#[derive(Clone, Copy, PartialEq)]
pub enum ToastKind { Success, Error, Info }
pub struct Toast { pub id: u64, pub kind: ToastKind, pub title: String, pub body: String }

pub type Action = Rc<dyn Fn(&mut Launcher, &mut Context<Launcher>)>;
pub type Adjust = Rc<dyn Fn(&mut Launcher, i32, &mut Context<Launcher>)>;

/// The Yes/No box. `confirm` runs on "Yes".
pub struct Modal { pub text: String, pub yes: String, pub no: String, pub danger: bool, pub confirm: Action }

/// One selectable line of the current screen's menu (rebuilt on every render).
pub struct MenuEntry { pub enabled: bool, pub action: Option<Action>, pub adjust: Option<Adjust> }

#[derive(Clone, Copy)]
pub struct UninstallSel { pub game: bool, pub data: bool, pub saves: bool }

enum Msg<T> { Progress(Progress), Done(Result<T, String>) }

pub struct Launcher {
    pub page: Page,
    pub status: Option<Status>,
    pub updates: Option<UpdateInfo>,
    pub update_error: Option<String>,
    pub checking: bool,
    pub op: Option<Op>,
    pub last_verify: Option<VerifyResult>,
    pub toasts: Vec<Toast>,
    next_toast: u64,
    pub modal: Option<Modal>,
    pub use_manual: bool,
    pub selected_version: Option<String>,
    /// The user picked a version on INSTALL (until then the latest stable one is selected).
    pub version_picked: bool,
    /// INSTALL's collapsible version groups.
    pub older_open: bool,
    pub beta_open: bool,
    pub uninstall: UninstallSel,
    pub game_msg: String,
    pub still: Arc<AtomicBool>,
    /// Menu of the screen on display, and the SOUL cursor in it.
    pub menu: Vec<MenuEntry>,
    pub sel: usize,
    /// True until the user moves the cursor on this screen: only then may the cursor hop off an entry
    /// that is disabled (e.g. PLAY while not installed). Once the user has chosen an entry, it stays put
    /// even if that entry turns disabled during an operation, so a second Enter never lands on another action.
    pub sel_auto: bool,
    /// Typewriter state of the HOME dialogue box.
    pub dlg_text: String,
    pub dlg_start: Instant,
    sparkles: Entity<Sparkles>,
    fountain: Entity<Fountain>,
    /// NEWS: the release whose letter is open.
    pub news_sel: usize,
    focus: FocusHandle,
    auto_checked: bool,
    game_tx: mpsc::UnboundedSender<GameEvent>,
    page_changed: Instant,
    /// The page's scroll position, and where each menu entry was drawn last frame: moving the cursor
    /// with the keyboard scrolls the page so the selected entry is visible.
    scroll: ScrollHandle,
    entry_bounds: Rc<RefCell<HashMap<usize, Bounds<Pixels>>>>,
    /// Window width at the last render: the page column gets a definite width from it (GPUI resolves
    /// percentage widths inside the scroll container as content-sized, which breaks text wrapping).
    pub vw: f32,
}

impl Launcher {
    pub fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let st = ops::status();
        let lang = st.language.as_deref().map(Lang::from_code).unwrap_or_else(i18n::system_default);
        i18n::set(lang);
        let still = Arc::new(AtomicBool::new(st.reduce_motion));
        let sparkles = cx.new(|_| Sparkles::new(still.clone()));
        let fountain = cx.new(|_| Fountain::new(still.clone()));
        let focus = cx.focus_handle();
        window.focus(&focus);

        let (game_tx, mut game_rx) = mpsc::unbounded::<GameEvent>();
        cx.spawn(async move |this, cx| {
            while let Some(ev) = game_rx.next().await {
                if this.update(cx, |s, cx| { s.game_msg = ev.message.clone(); if !ev.running { s.toast(ToastKind::Info, t("toast.gameClosed"), String::new(), cx); } s.refresh(cx); }).is_err() { break; }
            }
        }).detach();
        cx.spawn(async move |this, cx| loop {
            cx.background_executor().timer(Duration::from_secs(3)).await;
            if this.update(cx, |s, cx| s.refresh(cx)).is_err() { break; }
        }).detach();

        let mut me = Launcher {
            page: Page::Home, status: Some(st), updates: None, update_error: None, checking: false, op: None, last_verify: None,
            toasts: vec![], next_toast: 1, modal: None, use_manual: false, selected_version: None, version_picked: false, older_open: false, beta_open: false,
            uninstall: UninstallSel { game: true, data: false, saves: false }, game_msg: String::new(), still,
            menu: vec![], sel: 0, sel_auto: true, dlg_text: String::new(), dlg_start: Instant::now(), sparkles, fountain, news_sel: 0, focus, auto_checked: false, game_tx,
            page_changed: Instant::now(), vw: 1360., scroll: ScrollHandle::new(), entry_bounds: Rc::new(RefCell::new(HashMap::new())),
        };
        // Test/screenshot aid: --page <n> opens on that page (0 = HOME ... 5 = CONFIG).
        let args: Vec<String> = std::env::args().collect();
        if let Some(n) = args.iter().position(|a| a == "--page").and_then(|i| args.get(i + 1)).and_then(|v| v.parse::<usize>().ok()) {
            if let Some(p) = PAGES.get(n) { me.page = p.0; }
        }
        me.sync_defaults();
        me.maybe_auto_check(cx);
        me
    }

    /// Every version INSTALL can offer: the verified manifest's releases and the packages on this PC.
    pub fn known_versions(&self) -> Vec<String> {
        let mut v: Vec<String> = Vec::new();
        if let Some(u) = &self.updates { v.extend(u.stable_mods.iter().chain(u.beta_mods.iter()).map(|r| r.version.clone())); }
        if let Some(s) = &self.status { v.extend(s.packages.iter().cloned()); }
        v.sort_by(|a, b| dcl_core::update::cmp_version(b, a));
        v.dedup();
        v
    }

    /// LATEST STABLE: the newest stable release of the verified manifest.
    pub fn latest_stable(&self) -> Option<String> { self.updates.as_ref().and_then(|u| u.stable_mods.first().map(|r| r.version.clone())) }

    fn sync_defaults(&mut self) {
        if let Some(s) = &self.status {
            if s.steam_game.is_none() && s.manual_game.as_ref().map(|g| g.valid).unwrap_or(false) { self.use_manual = true; }
            if s.manual_game.is_none() { self.use_manual = false; }
        }
        // Until the user picks one: the latest stable version, else the installed one, else the newest on this PC.
        let known = self.known_versions();
        let still_there = self.selected_version.as_ref().map(|v| known.contains(v)).unwrap_or(false);
        if !self.version_picked || !still_there {
            let installed = self.status.as_ref().and_then(|s| s.installed.as_ref().map(|i| i.version.clone()));
            self.selected_version = self.latest_stable().or(installed.filter(|v| known.contains(v))).or_else(|| known.iter().find(|v| !v.contains('-')).or(known.first()).cloned());
            if !still_there { self.version_picked = false; }
        }
    }

    fn maybe_auto_check(&mut self, cx: &mut Context<Self>) {
        if self.auto_checked { return; }
        self.auto_checked = true;
        if let Some(s) = &self.status { if s.auto_check && s.update_key && !s.update_url.is_empty() { self.check_updates(cx); } }
    }

    pub fn motion(&self) -> bool { !self.still.load(Ordering::Relaxed) }
    pub fn updates_configured(&self) -> bool { self.status.as_ref().map(|s| s.update_key && !s.update_url.is_empty()).unwrap_or(false) }

    pub fn refresh(&mut self, cx: &mut Context<Self>) {
        let task = cx.background_executor().spawn(async move { ops::status() });
        cx.spawn(async move |this, cx| {
            let st = task.await;
            let _ = this.update(cx, |s, cx| { s.status = Some(st); s.sync_defaults(); cx.notify(); });
        }).detach();
    }

    pub fn go(&mut self, p: Page, cx: &mut Context<Self>) {
        if self.page != p {
            self.page = p; self.sel = 0; self.sel_auto = true; self.page_changed = Instant::now();
            self.scroll.set_offset(point(px(0.), px(0.)));
            cx.notify();
        }
    }

    pub fn toast(&mut self, kind: ToastKind, title: String, body: String, cx: &mut Context<Self>) {
        let id = self.next_toast;
        self.next_toast += 1;
        self.toasts.push(Toast { id, kind, title, body });
        if self.toasts.len() > 3 { self.toasts.remove(0); }
        let secs = if kind == ToastKind::Error { 9 } else { 5 };
        cx.spawn(async move |this, cx| {
            cx.background_executor().timer(Duration::from_secs(secs)).await;
            let _ = this.update(cx, |s, cx| { s.toasts.retain(|t| t.id != id); cx.notify(); });
        }).detach();
        cx.notify();
    }

    pub fn ask(&mut self, m: Modal, cx: &mut Context<Self>) { self.modal = Some(m); self.sel = 1; self.sel_auto = true; cx.notify(); }

    // -------------------------------------------------------------- background operations

    /// Run a blocking backend operation on its own thread; progress and result return through a channel.
    pub fn run<T: Send + 'static>(
        &mut self, kind: OpKind,
        work: impl FnOnce(&dyn Fn(Progress)) -> Result<T, String> + Send + 'static,
        done: impl FnOnce(&mut Self, Result<T, String>, &mut Context<Self>) + 'static,
        cx: &mut Context<Self>,
    ) {
        if self.op.is_some() { self.toast(ToastKind::Info, t("toast.busy"), String::new(), cx); return; }
        self.op = Some(Op { kind, progress: None });
        let (tx, mut rx) = mpsc::unbounded::<Msg<T>>();
        std::thread::spawn(move || {
            let ptx = tx.clone();
            let r = work(&move |p| { let _ = ptx.unbounded_send(Msg::Progress(p)); });
            let _ = tx.unbounded_send(Msg::Done(r));
        });
        cx.spawn(async move |this, cx| {
            let mut done = Some(done);
            while let Some(m) = rx.next().await {
                match m {
                    Msg::Progress(p) => { let _ = this.update(cx, |s, cx| { if let Some(op) = &mut s.op { op.progress = Some(p); } cx.notify(); }); }
                    Msg::Done(r) => {
                        let _ = this.update(cx, |s, cx| { s.op = None; if let Some(d) = done.take() { d(s, r, cx); } s.refresh(cx); cx.notify(); });
                        break;
                    }
                }
            }
        }).detach();
        cx.notify();
    }

    fn fail(&mut self, title_key: &str, e: String, cx: &mut Context<Self>) { self.toast(ToastKind::Error, t(title_key), e, cx); }

    pub fn play(&mut self, cx: &mut Context<Self>) {
        let tx = self.game_tx.clone();
        self.game_msg.clear();
        self.run(OpKind::Launch, move |_| ops::launch(move |ev| { let _ = tx.unbounded_send(ev); }),
            |s, r, cx| match r { Ok(()) => s.toast(ToastKind::Success, t("toast.started"), t("toast.startedBody"), cx), Err(e) => s.fail("toast.launchFailed", e, cx) }, cx);
    }

    /// INSTALL's main command: install / update / downgrade / reinstall the selected version.
    pub fn install(&mut self, cx: &mut Context<Self>) {
        let Some(v) = self.selected_version.clone() else { return };
        let manual = self.use_manual;
        self.run(OpKind::Install, move |p| ops::install_version(&v, manual, p), |s, r, cx| match r {
            Ok(a) => {
                let key = match a { ops::InstallAction::Install => "toast.installed", ops::InstallAction::Update => "toast.updatedTo", ops::InstallAction::Downgrade => "toast.downgraded", ops::InstallAction::Reinstall => "toast.reinstalled" };
                s.toast(ToastKind::Success, t(key), t("toast.installedBody"), cx);
                s.version_picked = false;
                if s.updates_configured() { s.check_updates(cx); }
            }
            Err(e) => s.fail("toast.installFailed", e, cx),
        }, cx);
    }

    pub fn repair(&mut self, cx: &mut Context<Self>) {
        self.run(OpKind::Repair, |p| ops::repair(p), |s, r, cx| match r {
            Ok(v) => { let n = v.missing.len() + v.changed.len() + v.originals_bad.len(); s.last_verify = None;
                s.toast(ToastKind::Success, t("toast.repaired"), if n == 0 { t("toast.repairedNone") } else { tf("toast.repairedN", &[("n", &n.to_string())]) }, cx); }
            Err(e) => s.fail("toast.repairFailed", e, cx),
        }, cx);
    }

    pub fn verify(&mut self, cx: &mut Context<Self>) {
        self.run(OpKind::Verify, |p| ops::verify(p), |s, r, cx| match r {
            Ok(v) => { let ok = v.missing.is_empty() && v.changed.is_empty() && v.originals_bad.is_empty() && v.package_bad.is_empty();
                s.toast(if ok { ToastKind::Success } else { ToastKind::Error }, t(if ok { "toast.verifyOk" } else { "toast.verifyBad" }), String::new(), cx); s.last_verify = Some(v); }
            Err(e) => s.fail("toast.verifyFailed", e, cx),
        }, cx);
    }

    pub fn check_updates(&mut self, cx: &mut Context<Self>) { self.check_updates_with(false, cx) }
    pub fn check_updates_manual(&mut self, cx: &mut Context<Self>) { self.check_updates_with(true, cx) }

    fn check_updates_with(&mut self, manual: bool, cx: &mut Context<Self>) {
        if self.checking { return; }
        if manual && !self.updates_configured() { self.toast(ToastKind::Info, t("tile.updOff"), t("tile.updOffSub"), cx); return; }
        self.checking = true;
        cx.notify();
        let task = cx.background_executor().spawn(async move { ops::check_updates() });
        cx.spawn(async move |this, cx| {
            let r = task.await;
            let _ = this.update(cx, |s, cx| {
                s.checking = false;
                match r {
                    Ok(u) => { if manual && !u.mod_update && !u.launcher_update { s.toast(ToastKind::Success, t("tile.updOk"), String::new(), cx); } s.updates = Some(u); s.update_error = None; }
                    Err(e) => { if manual { s.toast(ToastKind::Error, t("tile.updErr"), e.clone(), cx); } s.updates = None; s.update_error = Some(e); }
                }
                cx.notify();
            });
        }).detach();
    }

    pub fn install_update(&mut self, cx: &mut Context<Self>) {
        self.run(OpKind::ModUpdate, |p| ops::install_mod_update(p), |s, r, cx| {
            match r { Ok(v) => s.toast(ToastKind::Success, tf("toast.updated", &[("v", &v)]), String::new(), cx), Err(e) => s.fail("toast.updateFailed", e, cx) }
            s.check_updates(cx);
        }, cx);
    }

    pub fn update_launcher(&mut self, cx: &mut Context<Self>) {
        self.run(OpKind::LauncherUpdate, |p| ops::update_launcher(p), |s, r, cx| match r { Ok(()) => cx.quit(), Err(e) => s.fail("toast.updateFailed", e, cx) }, cx);
    }

    pub fn rollback(&mut self, cx: &mut Context<Self>) {
        self.run(OpKind::Rollback, |p| ops::rollback(p), |s, r, cx| match r {
            Ok(v) => s.toast(ToastKind::Success, tf("toast.rolledBack", &[("v", &v)]), String::new(), cx),
            Err(e) => s.fail("toast.rollbackFailed", e, cx),
        }, cx);
    }

    pub fn do_uninstall(&mut self, cx: &mut Context<Self>) {
        let u = self.uninstall;
        let opts = ops::UninstallOpts { remove_game: u.game || u.data, remove_data: u.data, remove_saves: u.saves, saves_confirmed: u.saves };
        self.run(OpKind::Uninstall, move |_| ops::uninstall(opts), |s, r, cx| {
            s.uninstall.saves = false;
            match r { Ok(v) => s.toast(ToastKind::Success, t("toast.uninstalled"), tf("toast.removedN", &[("n", &v.len().to_string())]), cx), Err(e) => s.fail("toast.uninstallFailed", e, cx) }
        }, cx);
    }

    pub fn choose_folder(&mut self, cx: &mut Context<Self>) {
        let rx = cx.prompt_for_paths(gpui::PathPromptOptions { files: false, directories: true, multiple: false, prompt: None });
        cx.spawn(async move |this, cx| {
            let Ok(Ok(Some(paths))) = rx.await else { return };
            let Some(dir) = paths.into_iter().next() else { return };
            let r = ops::set_manual_game_dir(&dir);
            let _ = this.update(cx, |s, cx| {
                match r {
                    Ok(info) if info.valid => { s.use_manual = true; s.toast(ToastKind::Success, t("toast.folderOk"), info.dir, cx); }
                    Ok(info) => s.toast(ToastKind::Error, t("toast.folderBad"), tf("install.missing", &[("files", &info.missing.join(", "))]), cx),
                    Err(e) => s.fail("toast.folderBad", e, cx),
                }
                s.refresh(cx);
            });
        }).detach();
    }

    pub fn import_zip(&mut self, cx: &mut Context<Self>) {
        let rx = cx.prompt_for_paths(gpui::PathPromptOptions { files: true, directories: false, multiple: false, prompt: None });
        cx.spawn(async move |this, cx| {
            let Ok(Ok(Some(paths))) = rx.await else { return };
            let Some(zip) = paths.into_iter().next() else { return };
            let _ = this.update(cx, |s, cx| {
                s.run(OpKind::Import, move |_| ops::import_package(&zip), |s, r, cx| match r {
                    Ok(v) => { s.selected_version = Some(v.clone()); s.toast(ToastKind::Success, tf("toast.imported", &[("v", &v)]), String::new(), cx) }
                    Err(e) => s.fail("toast.importFailed", e, cx),
                }, cx);
            });
        }).detach();
    }

    pub fn set_pref(&mut self, p: ops::Prefs, cx: &mut Context<Self>) {
        if let Some(l) = &p.language { i18n::set(Lang::from_code(l)); }
        if let Some(r) = p.reduce_motion { self.still.store(r, Ordering::Relaxed); }
        let channel_changed = p.channel.is_some();
        if let Err(e) = ops::set_prefs(p) { self.fail("toast.settingsFailed", e, cx); }
        self.refresh(cx);
        if channel_changed { self.updates = None; if self.updates_configured() { self.check_updates(cx); } }
        cx.notify();
    }

    pub fn can_play(&self) -> bool {
        self.status.as_ref().map(|s| s.installed.is_some() && !s.running && !s.busy).unwrap_or(false) && self.op.is_none()
    }

    // -------------------------------------------------------------- the game-style menu

    fn register(&mut self, enabled: bool, action: Option<Action>, adjust: Option<Adjust>) -> usize {
        self.menu.push(MenuEntry { enabled, action, adjust });
        self.menu.len() - 1
    }

    /// A selectable menu line: the SOUL sits left of the selected entry, which turns yellow.
    /// Mouse hover moves the cursor (as in the game, the cursor never disappears), click activates.
    pub fn entry(&mut self, enabled: bool, action: Option<Action>, adjust: Option<Adjust>, content: impl FnOnce(bool, bool) -> AnyElement, cx: &mut Context<Self>, heart: f32) -> AnyElement {
        let i = self.register(enabled, action.clone(), adjust);
        let selected = self.sel == i;
        let id: ElementId = ("menu", i).into();
        // `heart` = SOUL cell size; 0 = no SOUL column (HOME's title menu shows the selection in yellow only).
        // 0.4: the SOUL stands still (it no longer sways left and right).
        let mut row = div().id(id).flex().items_center().gap(px(heart * 0.9));
        if heart > 0. {
            // a grey SOUL while the chosen entry is unavailable (e.g. during an operation)
            row = row.child(div().w(px(heart * 9.)).flex_none().when(selected, |d| d.child(crate::art::heart(heart, if enabled { th::soul_red() } else { th::grey() }))));
        }
        let row = row.child(content(selected && enabled, enabled));
        let mut row = row.relative().child(self.bounds_probe(i));
        if enabled {
            row = row.cursor_pointer()
                .on_hover(cx.listener(move |this, hovered: &bool, _, cx| { if *hovered && this.sel != i { this.sel = i; this.sel_auto = false; cx.notify(); } }))
                .on_click(cx.listener(move |this, _, _, cx| { this.sel = i; this.sel_auto = false; if let Some(a) = action.clone() { a(this, cx); } cx.notify(); }));
        }
        row.into_any_element()
    }

    /// The most common entry: a text label (Bold), yellow when selected, grey when disabled.
    pub fn text_entry(&mut self, label: String, size: f32, enabled: bool, action: Action, cx: &mut Context<Self>) -> AnyElement {
        let heart = (size / 11.52 * 1.5).round().max(2.);
        self.entry(enabled, Some(action), None, move |sel, en| {
            ui::txt(size, true, if !en { th::grey() } else if sel { th::yellow() } else { th::white() }, label).whitespace_nowrap().into_any_element()
        }, cx, heart)
    }

    /// A text entry without the SOUL (HOME's title menu).
    pub fn title_entry(&mut self, label: String, size: f32, enabled: bool, action: Action, cx: &mut Context<Self>) -> AnyElement {
        self.entry(enabled, Some(action), None, move |sel, en| {
            ui::txt(size, true, if !en { th::grey() } else if sel { th::yellow() } else { th::white() }, label).whitespace_nowrap().into_any_element()
        }, cx, 0.)
    }

    /// A command box entry (icon + label in a box; the SOUL replaces the icon when selected).
    pub fn box_entry(&mut self, label: String, icon: &'static str, size: f32, enabled: bool, action: Action, cx: &mut Context<Self>) -> AnyElement {
        self.box_entry_w(label, icon, size, enabled, action, None, cx)
    }

    pub fn box_entry_w(&mut self, label: String, icon: &'static str, size: f32, enabled: bool, action: Action, width: Option<f32>, cx: &mut Context<Self>) -> AnyElement {
        let i = self.register(enabled, Some(action.clone()), None);
        let selected = self.sel == i;
        let b = ui::command_box(label, icon, selected, enabled, size, false);
        let b = match width { Some(w) => b.w(px(w)).justify_start(), None => b };
        let mut el = div().id(("menu", i)).relative().child(b).child(self.bounds_probe(i));
        if enabled {
            el = el.cursor_pointer()
                .on_hover(cx.listener(move |this, hovered: &bool, _, cx| { if *hovered && this.sel != i { this.sel = i; this.sel_auto = false; cx.notify(); } }))
                .on_click(cx.listener(move |this, _, _, cx| { this.sel = i; this.sel_auto = false; action(this, cx); cx.notify(); }));
        }
        el.into_any_element()
    }

    /// An invisible layer over entry `i` that records where it was drawn.
    fn bounds_probe(&self, i: usize) -> impl IntoElement {
        let eb = self.entry_bounds.clone();
        canvas(move |b, _, _| { eb.borrow_mut().insert(i, b); }, |_, _, _, _| {}).absolute().top_0().left_0().size_full()
    }

    /// Scroll the page just enough to show the selected entry (after a keyboard move).
    fn reveal_sel(&self) {
        if self.modal.is_some() { return; }
        let Some(b) = self.entry_bounds.borrow().get(&self.sel).copied() else { return };
        let view = self.scroll.bounds();
        let margin = px(28.);
        let mut off = self.scroll.offset();
        if b.bottom() > view.bottom() - margin { off.y -= b.bottom() - (view.bottom() - margin); }
        else if b.top() < view.top() + margin { off.y += (view.top() + margin) - b.top(); }
        else { return; }
        let max = self.scroll.max_offset().height;
        off.y = off.y.min(px(0.)).max(-max);
        self.scroll.set_offset(off);
    }

    fn move_sel(&mut self, dir: i32) {
        let n = self.menu.len();
        if n == 0 { return; }
        let mut i = self.sel.min(n - 1);
        for _ in 0..n {
            i = ((i as i32 + dir).rem_euclid(n as i32)) as usize;
            if self.menu[i].enabled { break; }
        }
        self.sel = i;
    }

    fn on_key(&mut self, ev: &KeyDownEvent, _w: &mut Window, cx: &mut Context<Self>) {
        let key = ev.keystroke.key.as_str();
        let m = ev.keystroke.modifiers;
        let i = PAGES.iter().position(|p| p.0 == self.page).unwrap_or(0);
        let page_step = |this: &mut Self, d: i32, cx: &mut Context<Self>| {
            let n = ((i as i32 + d).rem_euclid(PAGES.len() as i32)) as usize;
            this.go(PAGES[n].0, cx);
        };
        match key {
            "up" => { self.sel_auto = false; self.move_sel(-1); self.reveal_sel(); cx.notify(); }
            "down" => { self.sel_auto = false; self.move_sel(1); self.reveal_sel(); cx.notify(); }
            "enter" | "z" => {
                if let Some(a) = self.menu.get(self.sel).filter(|e| e.enabled).and_then(|e| e.action.clone()) { a(self, cx); cx.notify(); }
            }
            "escape" | "x" => { if self.modal.is_some() { self.modal = None; self.sel = 0; self.sel_auto = true; } else { self.go(Page::Home, cx); } cx.notify(); }
            "left" | "right" => {
                let d = if key == "left" { -1 } else { 1 };
                let adj = if m.control || self.modal.is_some() { None } else { self.menu.get(self.sel).and_then(|e| e.adjust.clone()) };
                match adj {
                    Some(a) => { a(self, d, cx); cx.notify(); }
                    None if self.modal.is_some() => { self.move_sel(d); cx.notify(); }
                    None => page_step(self, d, cx),
                }
            }
            "tab" if m.control => page_step(self, if m.shift { -1 } else { 1 }, cx),
            _ => {}
        }
    }

    // -------------------------------------------------------------- shell

    /// The custom title bar. Drag anywhere on it (double-click maximizes/restores, as Windows does for
    /// a caption); the three pixel buttons are real caption buttons (GPUI maps them to HTMINBUTTON,
    /// HTMAXBUTTON and HTCLOSE, so Windows itself minimizes, maximizes and closes).
    fn titlebar(&self, window: &Window) -> impl IntoElement {
        let maxed = window.is_maximized();
        let ctl = |id: &'static str, name: &'static str, area: WindowControlArea, danger: bool| {
            div().id(id).w(px(46.)).h_full().flex().items_center().justify_center().window_control_area(area)
                .child(div().w(px(30.)).h(px(24.)).flex().items_center().justify_center().border_2().border_color(th::alpha(th::panel_dim(), 0.0))
                    .child(ico(name, 14., th::dim())))
                .hover(move |s| if danger { s.bg(th::soul_red()) } else { s.bg(th::alpha(th::yellow(), 0.16)) })
        };
        div().flex().items_center().h(px(36.)).flex_none().bg(th::black()).border_b_2().border_color(th::line())
            .child(div().id("drag").flex_1().h_full().flex().items_center().gap(px(12.)).pl(px(14.)).window_control_area(WindowControlArea::Drag)
                .child(crate::art::heart(2., th::soul_red()))
                .child(crate::art::heart(2., th::soul_blue()))
                .child(txt(th::SMALL, true, th::white(), "DELTACOOP"))
                .child(txt(th::SMALL, true, th::grey(), format!("LAUNCHER {}", ops::LAUNCHER_VERSION))))
            .child(ctl("win-min", "min", WindowControlArea::Min, false))
            .child(ctl("win-max", if maxed { "restore" } else { "max" }, WindowControlArea::Max, false))
            .child(ctl("win-close", "close", WindowControlArea::Close, true))
    }

    /// The command bar along the bottom (in the spirit of a battle menu): one box per page, the current
    /// one yellow with the SOUL in place of its icon. ←/→ and Ctrl+Tab move between them.
    fn command_bar(&self, cx: &mut Context<Self>) -> impl IntoElement {
        const ICONS: [&str; 5] = ["home", "save", "mail", "scroll", "gear"];
        let size = if self.vw >= 1500. { th::BODY } else { th::SMALL };
        let mut row = div().flex().items_end().justify_center().gap(px(if self.vw >= 1500. { 18. } else { 10. }));
        for (i, (page, key)) in PAGES.iter().enumerate() {
            let p = *page;
            let cur = p == self.page;
            let b = ui::command_box(t(key), ICONS[i], cur, true, size, true);
            let b = if cur { b.mb(px(6.)) } else { b };   // the current command stands up a little
            row = row.child(div().id(("cmd", i)).cursor_pointer()
                .child(b)
                .hover(|s| s.opacity(1.))
                .on_click(cx.listener(move |this, _, _, cx| this.go(p, cx))));
        }
        div().flex_none().bg(th::black()).border_t_4().border_color(th::white()).pt(px(10.)).pb(px(12.)).child(row)
    }

    fn toasts_view(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let mut col = div().absolute().bottom(px(130.)).right(px(24.)).w(px(520.)).flex().flex_col().gap(px(12.));
        for tst in &self.toasts {
            let id = tst.id;
            let title_color = match tst.kind { ToastKind::Success => th::yellow(), ToastKind::Error => th::danger(), ToastKind::Info => th::white() };
            let mut lines = vec![(tst.title.clone(), title_color)];
            if !tst.body.is_empty() { lines.push((tst.body.clone(), th::white())); }
            col = col.child(div().id(("toast", id as usize)).cursor_pointer()
                .on_click(cx.listener(move |this, _, _, cx| { this.toasts.retain(|t| t.id != id); cx.notify(); }))
                .child(ui::dialogue(&lines, th::SMALL, None).px(px(18.)).py(px(14.)))
                .with_animation(("toast-in", id as usize), Animation::new(Duration::from_millis(160)), |d, v| d.opacity(v)));
        }
        col
    }

    /// The Yes/No box (DELTARUNE choice): text, then two entries side by side.
    fn modal_view(&mut self, cx: &mut Context<Self>) -> Option<AnyElement> {
        let (text, yes, no, danger) = { let m = self.modal.as_ref()?; (m.text.clone(), m.yes.clone(), m.no.clone(), m.danger) };
        let yes_action: Action = Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| { if let Some(m) = this.modal.take() { this.sel = 0; this.sel_auto = true; (m.confirm)(this, cx); } });
        let no_action: Action = Rc::new(|this: &mut Launcher, _cx: &mut Context<Launcher>| { this.modal = None; this.sel = 0; this.sel_auto = true; });
        let yes_el = self.text_entry(yes, th::BODY, true, yes_action, cx);
        let no_el = self.text_entry(no, th::BODY, true, no_action, cx);
        let frame = if danger { th::danger() } else { th::white() };
        Some(div().absolute().top_0().left_0().size_full().bg(th::veil()).flex().items_center().justify_center()
            .child(ui::frame(frame, th::FRAME).w(px(760.)).px(px(36.)).py(px(30.)).gap(px(26.))
                .child(div().flex().gap(px(14.)).child(txt(th::BODY, false, th::white(), "*").flex_none()).child(txt(th::BODY, false, th::white(), text).flex_1().min_w_0()))
                .child(div().flex().justify_center().gap(px(90.)).child(yes_el).child(no_el)))
            .into_any_element())
    }
}

impl Render for Launcher {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        self.menu.clear();
        self.entry_bounds.borrow_mut().clear();
        self.vw = f32::from(window.viewport_size().width);
        let modal = self.modal_view(cx);
        let page_el: AnyElement = if modal.is_some() {
            // While the box is open only Yes/No take the keyboard; the page is drawn without a menu.
            let saved = std::mem::take(&mut self.menu);
            let sel = std::mem::replace(&mut self.sel, usize::MAX); // no cursor on the page behind the box
            let el = self.page_view(window, cx);
            self.sel = sel;
            self.menu = saved;
            el
        } else {
            self.page_view(window, cx)
        };
        if self.sel >= self.menu.len().max(1) { self.sel = 0; }
        if self.sel_auto && !self.menu.is_empty() && !self.menu[self.sel].enabled { self.move_sel(1); }

        let idx = PAGES.iter().position(|p| p.0 == self.page).unwrap_or(0);
        let content = div().id(("page", idx)).flex_1().min_h_0().overflow_y_scroll().track_scroll(&self.scroll).child(page_el);
        let content: AnyElement = if self.motion() {
            // page transition: the new scene slides in from the right by a few cells and fades in
            content.with_animation(("page-in", idx), Animation::new(Duration::from_millis(220)).with_easing(gpui::ease_out_quint()),
                |d, v| d.opacity(v).relative().left(px(((1. - v) * 32. / 4.).round() * 4.))).into_any_element()
        } else { content.into_any_element() };

        let backdrop: AnyElement = if self.page == Page::Home { self.fountain.clone().into_any_element() } else { self.sparkles.clone().into_any_element() };
        // Only the body below the title bar is focus-tracked (see the module comment).
        let body = div().id("body").track_focus(&self.focus).relative().flex_1().min_h_0().flex().flex_col().overflow_hidden()
            .child(backdrop)
            .child(div().absolute().top_0().left_0().size_full().flex().flex_col()
                .child(content)
                .child(self.command_bar(cx)))
            .child(self.toasts_view(cx))
            .children(modal);

        div().id("root").on_key_down(cx.listener(Self::on_key))
            .size_full().flex().flex_col().overflow_hidden().bg(th::black()).font_family(th::FONT).text_color(th::white())
            .child(self.titlebar(window))
            .child(body)
    }
}

impl Launcher {
    fn page_view(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        match self.page {
            Page::Home => self.home(window, cx),
            Page::Install => self.install_page(window, cx),
            Page::News => self.news(window, cx),
            Page::Credits => self.credits(window, cx),
            Page::Settings => self.settings(window, cx),
        }
    }

    /// Centred page column (the websites' single column), with room for the edge sparkles.
    pub fn column(&self) -> gpui::Div { div().w(px(self.col_w())).mx_auto().px(px(48.)).pt(px(42.)).pb(px(56.)).flex().flex_col() }
    pub fn col_w(&self) -> f32 { (self.vw - 24.).min(1180.).max(600.) }
}
