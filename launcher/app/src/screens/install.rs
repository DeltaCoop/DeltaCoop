//! INSTALL (0.4): three numbered steps a first-time player can follow without help.
//!   1 YOUR DELTARUNE  - the Steam copy found automatically, or a folder chosen by hand;
//!   2 DELTACOOP VERSION - INSTALLED / LATEST STABLE / SELECTED; the latest stable release is selected and
//!     shown first, older releases and betas are in collapsed groups (all from the signed manifest, plus
//!     packages already on this PC);
//!   3 INSTALL - one command whose label says what it will do (Install / Update / Downgrade / Reinstall),
//!     with a sentence explaining it and, when it can't run, why.
//! Then the installed copy with Verify and Repair (each explained), and UNINSTALL in red.
use crate::i18n::{t, tf};
use crate::launcher::{Launcher, Modal, OpKind};
use crate::theme::{self as th};
use crate::ui::{self, txt};
use dcl_core::ops::{self, GameInfo, Release};
use gpui::prelude::*;
use gpui::{div, px, AnyElement, Context, Window};
use std::rc::Rc;

const NEED_BYTES: u64 = 1_700_000_000;
fn gb(b: u64) -> String { format!("{:.1} GB", b as f64 / 1_073_741_824.0) }
fn mb(b: u64) -> String { format!("{} MB", b / 1_048_576) }

impl Launcher {
    /// A source line in step 1: radio, name and status on one line, the folder (and build) under it.
    fn source_row(&mut self, manual: bool, game: Option<GameInfo>, busy: bool, w: f32, cx: &mut Context<Self>) -> AnyElement {
        let chosen = self.use_manual == manual;
        let title = t(if manual { "install.fromFolder" } else { "install.fromSteam" });
        let (status, color, detail) = match &game {
            Some(g) if g.valid => (t("install.valid"), th::good(),
                match &g.build_id { Some(b) => format!("{}  ·  {}", g.dir, tf("install.build", &[("b", b)])), None => g.dir.clone() }),
            Some(g) => (t("install.invalid"), th::danger(), format!("{}  ·  {}", g.dir, tf("install.missing", &[("files", &g.missing.join(", "))]))),
            None => (t("install.empty"), th::grey(), t(if manual { "install.noFolder" } else { "install.steamNotFound" })),
        };
        let status = status.trim_matches(|c| c == '[' || c == ']').to_string();
        let usable = game.as_ref().map(|g| g.valid).unwrap_or(false);
        let action: Rc<dyn Fn(&mut Launcher, &mut Context<Launcher>)> = if manual && !usable {
            Rc::new(|this: &mut Launcher, cx| this.choose_folder(cx))
        } else {
            Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| { this.use_manual = manual; cx.notify(); })
        };
        let dw = w - 28. - 44.;
        self.entry(!busy && (usable || manual), Some(action), None, move |sel, en| {
            let c = if !en { th::grey() } else if sel || chosen { th::yellow() } else { th::white() };
            div().flex().flex_col().gap(px(2.))
                .child(div().flex().items_center().gap(px(12.))
                    .child(txt(th::BODY, true, c, if chosen && usable { "(o)" } else { "( )" }).flex_none())
                    .child(txt(th::BODY, true, c, title).whitespace_nowrap())
                    .child(txt(th::SMALL, true, color, format!("[{status}]")).whitespace_nowrap()))
                .child(div().pl(px(44.)).child(ui::para_w(dw, th::SMALL, true, th::dim(), detail)))
                .into_any_element()
        }, cx, 2.)
    }

    pub fn progress_box(&self) -> Option<AnyElement> {
        let op = self.op.as_ref().filter(|o| o.kind != OpKind::Launch)?;
        let p = op.progress.as_ref();
        let frac = p.filter(|p| p.total > 0).map(|p| p.done as f32 / p.total as f32);
        let stage = p.map(|p| t(&format!("stage.{}", p.stage))).unwrap_or_else(|| t("stage.start"));
        let detail = p.map(|p| match p.stage.as_str() {
            "download" => format!("{} / {}", mb(p.done), mb(p.total)),
            "copy" => format!("{} / {}  ·  {}", mb(p.done), mb(p.total), p.detail),
            _ => p.detail.clone(),
        }).unwrap_or_default();
        let label = { let k = t(op.kind.label_key()); if k == stage { k } else { format!("{k} — {stage}") } };
        Some(ui::panel(t("install.progress"), th::yellow()).w_full().gap(px(10.))
            .child(div().w_full().flex().items_start().gap(px(16.))
                .child(div().flex_1().min_w_0().child(txt(th::BODY, true, th::yellow(), label)))
                .child(txt(th::BODY, true, th::white(), frac.map(|f| format!("{}%", (f * 100.) as u32)).unwrap_or_default()).flex_none()))
            .child(ui::hp_bar("op-hp", frac, 20.))
            .child(txt(th::SMALL, true, th::dim(), detail).whitespace_nowrap().overflow_hidden())
            .into_any_element())
    }

    /// The release entry of `v` in the verified manifest, if any.
    fn release_of(&self, v: &str) -> Option<Release> {
        self.updates.as_ref().and_then(|u| u.stable_mods.iter().chain(u.beta_mods.iter()).find(|r| r.version == v).cloned())
    }

    fn is_beta(&self, v: &str) -> bool {
        let in_stable = self.updates.as_ref().map(|u| u.stable_mods.iter().any(|r| r.version == v)).unwrap_or(false);
        !in_stable && (v.contains('-') || self.updates.as_ref().map(|u| u.beta_mods.iter().any(|r| r.version == v)).unwrap_or(false))
    }

    /// One version line: radio, version, tags. Choosing it selects it.
    fn version_row(&mut self, v: String, installed: Option<&str>, latest: Option<&str>, on_pc: bool, busy: bool, w: f32, cx: &mut Context<Self>) -> AnyElement {
        let chosen = self.selected_version.as_deref() == Some(v.as_str());
        let mut tags: Vec<(String, gpui::Rgba)> = Vec::new();
        if latest == Some(v.as_str()) { tags.push((t("ver.tagLatest"), th::yellow())); }
        if installed == Some(v.as_str()) { tags.push((t("ver.tagInstalled"), th::good())); }
        if self.is_beta(&v) { tags.push((t("ver.tagBeta"), th::soul_blue())); }
        let rel = self.release_of(&v);
        if let Some(r) = rel.as_ref().filter(|r| ops::needs_newer_launcher(r)) {
            tags.push((tf("ver.tagNeedsLauncher", &[("v", r.min_launcher.as_deref().unwrap_or(""))]), th::danger()));
        } else if rel.is_none() && on_pc {
            tags.push((t("ver.tagLocal"), th::dim()));
        }
        let date = rel.map(|r| r.date).unwrap_or_default();
        let vv = v.clone();
        self.entry(!busy, Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| { this.selected_version = Some(vv.clone()); this.version_picked = true; cx.notify(); })), None,
            move |sel, en| {
                let c = if !en { th::grey() } else if sel || chosen { th::yellow() } else { th::white() };
                // tags wrap under the version instead of running out of the panel
                let mut row = div().w(px(w - 28.)).flex().flex_wrap().items_center().gap_x(px(12.)).gap_y(px(2.))
                    .child(txt(th::BODY, true, c, if chosen { "(o)" } else { "( )" }).flex_none())
                    .child(txt(th::BODY, true, c, v).whitespace_nowrap());
                for (tag, col) in tags { row = row.child(txt(th::SMALL, true, col, format!("[{tag}]")).whitespace_nowrap()); }
                if !date.is_empty() { row = row.child(txt(th::SMALL, true, th::grey(), date).whitespace_nowrap()); }
                row.into_any_element()
            }, cx, 2.)
    }

    /// "[+] OLDER VERSIONS (3)": opens or closes a group.
    fn group_toggle(&mut self, label: String, n: usize, open: bool, beta: bool, cx: &mut Context<Self>) -> AnyElement {
        let text = format!("{} {} ({n})", if open { "[-]" } else { "[+]" }, label);
        self.text_entry(text, th::BODY, n > 0, Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| {
            if beta { this.beta_open = !this.beta_open } else { this.older_open = !this.older_open }
            cx.notify();
        }), cx)
    }

    fn ago(secs: u64) -> String {
        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        let d = now.saturating_sub(secs);
        if d < 90 { t("ver.justNow") } else if d < 5400 { tf("ver.minAgo", &[("n", &(d / 60).to_string())]) }
        else if d < 172800 { tf("ver.hAgo", &[("n", &(d / 3600).to_string())]) } else { tf("ver.dAgo", &[("n", &(d / 86400).to_string())]) }
    }

    pub fn install_page(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let Some(s) = self.status.clone() else { return div().into_any_element() };
        let busy = self.op.is_some() || s.running || s.busy;
        let inst = s.installed.clone();
        let installed_v = inst.as_ref().map(|i| i.version.clone());
        let source = if self.use_manual { s.manual_game.as_ref() } else { s.steam_game.as_ref() };
        let source_ok = source.map(|g| g.valid).unwrap_or(false);
        // INSTALL uses a wider column than the other pages on big windows, so the steps need less height.
        let cw = (self.vw - 24.).min(1480.).max(600.);
        let inner = cw - 96.;
        let side = ((inner - 36.) / 2.).floor();
        let pw = side - 60.;

        // ---- step 1: where DELTARUNE is
        let steam_slot = self.source_row(false, s.steam_game.clone(), busy, pw, cx);
        let folder_slot = self.source_row(true, s.manual_game.clone(), busy, pw, cx);
        let choose = self.text_entry(t("install.choose"), th::BODY, !busy, Rc::new(|this: &mut Launcher, cx| this.choose_folder(cx)), cx);
        let step1 = ui::panel(format!("1 · {}", t("ins.s1")), if source_ok { th::white() } else { th::yellow() }).w_full()
            .child(ui::para_w(pw, th::SMALL, true, th::dim(), t("ins.s1Body")))
            .child(steam_slot).child(folder_slot)
            .child(div().flex().flex_col().gap(px(2.)).child(choose).child(div().pl(px(28.)).child(ui::para_w(pw - 28., th::SMALL, true, th::grey(), t("ins.chooseHint")))));

        // ---- step 2: which DeltaCoop version
        let latest = self.latest_stable();
        let known = self.known_versions();
        let selected = self.selected_version.clone();
        let top = latest.clone().or_else(|| known.iter().find(|v| !self.is_beta(v)).cloned()).or_else(|| known.first().cloned());
        let older: Vec<String> = known.iter().filter(|v| Some(*v) != top.as_ref() && !self.is_beta(v)).cloned().collect();
        let betas: Vec<String> = known.iter().filter(|v| Some(*v) != top.as_ref() && self.is_beta(v)).cloned().collect();
        // a selected version inside a closed group keeps its group open
        if selected.as_ref().map(|v| older.contains(v)).unwrap_or(false) { self.older_open = true; }
        if selected.as_ref().map(|v| betas.contains(v)).unwrap_or(false) { self.beta_open = true; }
        let dash = || t("common.none");
        let mut step2 = ui::panel(format!("2 · {}", t("ins.s2")), th::white()).w_full()
            .child(ui::kv(t("ver.installed"), installed_v.clone().unwrap_or_else(dash), if installed_v.is_some() { th::good() } else { th::grey() }))
            .child(ui::kv(t("ver.latest"), latest.clone().unwrap_or_else(dash), if latest.is_some() { th::white() } else { th::grey() }))
            .child(ui::kv(t("ver.selected"), selected.clone().unwrap_or_else(dash), th::yellow()))
            .child(div().h(px(2.)).w_full().bg(th::line()).my(px(4.)));
        let on_pc = |v: &str| s.packages.iter().any(|p| p == v);
        match &top {
            Some(v) => { let el = self.version_row(v.clone(), installed_v.as_deref(), latest.as_deref(), on_pc(v), busy, pw, cx); step2 = step2.child(el); }
            None => { step2 = step2.child(ui::para_w(pw, th::BODY, true, th::grey(), t("ver.none"))); }
        }
        let (older_open, beta_open) = (self.older_open, self.beta_open);
        let tg = self.group_toggle(t("ver.older"), older.len(), older_open, false, cx);
        step2 = step2.child(tg);
        if older_open { for v in older.clone() { let el = self.version_row(v.clone(), installed_v.as_deref(), latest.as_deref(), on_pc(&v), busy, pw - 28., cx); step2 = step2.child(div().pl(px(28.)).child(el)); } }
        let tg = self.group_toggle(t("ver.beta"), betas.len(), beta_open, true, cx);
        step2 = step2.child(tg);
        if beta_open {
            step2 = step2.child(div().pl(px(28.)).child(ui::para_w(pw - 28., th::SMALL, true, th::grey(), t("ver.betaNote"))));
            for v in betas.clone() { let el = self.version_row(v.clone(), installed_v.as_deref(), latest.as_deref(), on_pc(&v), busy, pw - 28., cx); step2 = step2.child(div().pl(px(28.)).child(el)); }
        }
        // where the list comes from
        let list_note = if !self.updates_configured() { t("ver.srcOff") }
            else if self.checking { t("upd.checking") }
            else if let Some(u) = &self.updates {
                match &u.offline {
                    Some(e) if e.contains("signature") => tf("ver.srcRefused", &[("ago", &Self::ago(u.fetched_at))]),
                    Some(_) => tf("ver.srcOffline", &[("ago", &Self::ago(u.fetched_at))]),
                    None => tf("ver.srcOk", &[("ago", &Self::ago(u.fetched_at))]),
                }
            } else if let Some(e) = &self.update_error { tf("ver.srcErr", &[("e", e)]) } else { t("home.lineUpdUnknown") };
        step2 = step2.child(div().mt(px(6.)).child(ui::para_w(pw, th::SMALL, true, th::dim(), list_note)));
        if self.updates_configured() {
            let again = self.text_entry(t("ver.refresh"), th::BODY, !self.checking && !busy, Rc::new(|this: &mut Launcher, cx| this.check_updates_manual(cx)), cx);
            step2 = step2.child(again);
        }
        let import = self.text_entry(t("ver.import"), th::BODY, !busy, Rc::new(|this: &mut Launcher, cx| this.import_zip(cx)), cx);
        step2 = step2.child(import);

        // ---- step 3: the main command
        let sel_rel = selected.as_ref().and_then(|v| self.release_of(v));
        let action = selected.as_ref().map(|v| ops::install_action(installed_v.as_deref(), v));
        let src_name = t(if self.use_manual { "ins.srcFolder" } else { "ins.srcSteam" });
        let sel_on_pc = selected.as_deref().map(on_pc).unwrap_or(false);
        let blocker: Option<String> = if s.running { Some(t("ins.blockRunning")) }
            else if self.op.is_some() || s.busy { Some(t("ins.blockBusy")) }
            else if selected.is_none() { Some(t("ins.blockNoVersion")) }
            else if sel_rel.as_ref().map(ops::needs_newer_launcher).unwrap_or(false) { Some(tf("ins.blockLauncher", &[("v", sel_rel.as_ref().and_then(|r| r.min_launcher.clone()).unwrap_or_default().as_str())])) }
            else if !sel_on_pc && sel_rel.is_none() { Some(t("ins.blockNotAvailable")) }
            else if matches!(action, Some(ops::InstallAction::Install) | Some(ops::InstallAction::Reinstall)) && !source_ok { Some(t("ins.blockSource")) }
            else { None };
        let v = selected.clone().unwrap_or_default();
        let old = installed_v.clone().unwrap_or_default();
        let (verb, body) = match action {
            Some(ops::InstallAction::Install) | None => (t("ins.actInstall"), tf("ins.bodyInstall", &[("v", &v), ("src", &src_name), ("gb", &gb(NEED_BYTES))])),
            Some(ops::InstallAction::Update) => (t("ins.actUpdate"), tf("ins.bodyUpdate", &[("v", &v), ("old", &old)])),
            Some(ops::InstallAction::Downgrade) => (t("ins.actDowngrade"), tf("ins.bodyDowngrade", &[("v", &v), ("old", &old)])),
            Some(ops::InstallAction::Reinstall) => (t("ins.actReinstall"), tf("ins.bodyReinstall", &[("v", &v), ("src", &src_name)])),
        };
        let mut step3 = ui::panel(format!("3 · {}", t("ins.s3")), if blocker.is_none() { th::yellow() } else { th::white() }).w_full()
            .child(ui::para_w(pw, th::BODY, false, th::white(), body));
        if let Some(r) = sel_rel.as_ref().filter(|_| !sel_on_pc) {
            step3 = step3.child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("ins.download", &[("mb", &mb(r.size))])));
        }
        if let Some(b) = &blocker { step3 = step3.child(ui::para_w(pw, th::SMALL, true, th::yellow(), b.clone())); }
        let main_label = if v.is_empty() { verb } else { format!("{verb} {v}") };
        let main = self.box_entry_w(main_label, "install", th::BODY, blocker.is_none(), Rc::new(|this: &mut Launcher, cx| this.install(cx)), Some(pw), cx);
        step3 = step3.child(main);
        let mut right = div().w(px(side)).flex().flex_col().gap(px(30.)).child(step3);
        if let Some(p) = self.progress_box() { right = right.child(p); }

        // ---- your copy: details and maintenance
        let copy = match &inst {
            Some(i) => {
                let mut d = ui::panel(t("install.current_title").to_uppercase(), th::white()).w_full()
                    .child(ui::shadowed(th::HEAD, th::white(), format!("DELTACOOP {}", i.version)))
                    .child(txt(th::BODY, true, th::good(), tf("install.filesN", &[("n", &i.file_count.to_string())])).whitespace_nowrap())
                    .child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("install.copyLine", &[("p", &i.game_dir)])))
                    .child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("install.fromLine", &[("p", &i.source_dir)])))
                    .child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("install.savesLine", &[("p", &i.saves_dir)])));
                if let Some(free) = s.free_bytes { d = d.child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("install.diskLine", &[("f", &gb(free))]))); }
                if let Some(v) = &self.last_verify {
                    let n = v.missing.len() + v.changed.len() + v.originals_bad.len() + v.package_bad.len();
                    let line = if n == 0 { t("install.allGood") } else { tf("install.problems", &[("n", &n.to_string())]) };
                    d = d.child(div().mt(px(6.)).flex().gap(px(12.)).child(txt(th::BODY, false, th::white(), "*").flex_none())
                        .child(div().flex_1().min_w_0().child(txt(th::BODY, false, if n == 0 { th::white() } else { th::yellow() }, line))));
                }
                let bw = Some(pw);
                let verify = self.box_entry_w(t("install.verify"), "check", th::BODY, !busy, Rc::new(|this: &mut Launcher, cx| this.verify(cx)), bw, cx);
                let repair = self.box_entry_w(t("install.repair"), "refresh", th::BODY, !busy, Rc::new(|this: &mut Launcher, cx| this.repair(cx)), bw, cx);
                d.child(div().mt(px(10.)).flex().flex_col().gap(px(6.))
                    .child(verify).child(ui::para_w(pw, th::SMALL, true, th::grey(), t("ins.verifyHint")))
                    .child(div().h(px(6.)))
                    .child(repair).child(ui::para_w(pw, th::SMALL, true, th::grey(), t("ins.repairHint"))))
            }
            None => {
                let mut d = ui::panel(t("install.current_title").to_uppercase(), th::alpha(th::panel_dim(), 1.).into()).w_full()
                    .child(div().flex().justify_between().child(ui::shadowed(th::HEAD, th::grey(), t("install.emptySlot"))).child(txt(th::BODY, true, th::grey(), "--:--")))
                    .child(ui::para_w(pw, th::BODY, false, th::dim(), t("install.noneBody")));
                if let Some(free) = s.free_bytes { d = d.child(ui::para_w(pw, th::SMALL, true, th::dim(), tf("install.diskNeed", &[("f", &gb(free)), ("n", &gb(NEED_BYTES))]))); }
                d
            }
        };
        right = right.child(copy);

        let left = div().w(px(side)).flex().flex_col().gap(px(30.)).child(step1).child(step2);

        let mut col = self.column().w(px(cw))
            .child(ui::location(t("install.title"), Some(t("ins.subtitle"))))
            .child(div().w_full().flex().gap(px(36.)).items_start().child(left).child(right));

        // ---- ERASE: check entries + a red Yes/No box
        if inst.is_some() || !s.packages.is_empty() || s.dc_saves_exist {
            let u = self.uninstall;
            let mk = |on: bool, label: String| move |sel: bool, en: bool| {
                let c = if !en { th::grey() } else if sel { th::yellow() } else { th::white() };
                div().flex().gap(px(14.)).child(txt(th::BODY, true, c, if on { "[X]" } else { "[ ]" }).flex_none())
                    .child(txt(th::BODY, true, c, label)).into_any_element()
            };
            let a = self.entry(!u.data && !busy, Some(Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| { this.uninstall.game = !this.uninstall.game; cx.notify(); })), None, mk(u.game || u.data, t("un.game")), cx, 2.);
            let b = self.entry(!busy, Some(Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| { this.uninstall.data = !this.uninstall.data; cx.notify(); })), None, mk(u.data, t("un.data")), cx, 2.);
            let c = self.entry(!busy, Some(Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| { this.uninstall.saves = !this.uninstall.saves; cx.notify(); })), None, mk(u.saves, t("un.saves")), cx, 2.);
            let go = self.box_entry(t("un.go"), "trash", th::BODY, !busy && (u.game || u.data || u.saves), Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| {
                let saves = this.uninstall.saves;
                let text = if saves { tf("un.confirmSavesBody", &[("dir", &this.status.as_ref().map(|s| s.saves_dir.clone()).unwrap_or_default())]) } else { t("un.confirmBody") };
                this.ask(Modal { text, yes: t(if saves { "un.yesDelete" } else { "un.yes" }), no: t("un.no"), danger: true, confirm: Rc::new(|this: &mut Launcher, cx| this.do_uninstall(cx)) }, cx);
            }), cx);
            col = col.child(ui::panel(t("un.title").to_uppercase(), th::danger()).w_full().mt(px(40.))
                .child(ui::para_w(inner - 60., th::SMALL, true, th::dim(), t("un.note")))
                .child(div().w_full().flex().items_end().justify_between().gap(px(24.))
                    .child(div().flex().flex_col().gap(px(6.)).child(a).child(b).child(c))
                    .child(go)));
        }
        col.into_any_element()
    }
}
