use crate::art::{self, WORDMARK_CELLS};
use crate::i18n::{t, tf};
use crate::launcher::{Launcher, OpKind, Page};
use crate::theme::{self as th};
use crate::ui::{self, txt};
use gpui::prelude::*;
use gpui::{div, px, AnyElement, Context, Rgba, Window};
use std::rc::Rc;
use std::time::Instant;

impl Launcher {
    /// The status lines of the HOME dialogue box: what the launcher knows, in the game's voice.
    fn home_lines(&self) -> Vec<(String, Rgba)> {
        let mut l = Vec::new();
        let s = self.status.as_ref();
        if let Some(op) = &self.op {
            let pct = op.progress.as_ref().filter(|p| p.total > 0).map(|p| format!(" {}%", (p.done * 100 / p.total.max(1)).min(100))).unwrap_or_default();
            l.push((format!("{}...{pct}", t(op.kind.label_key())), th::yellow()));
        }
        if s.map(|s| s.running).unwrap_or(false) {
            l.push((t(if self.game_msg == "helper-stopped" { "home.helperStopped" } else { "home.runningHint" }), th::yellow()));
        }
        match s.and_then(|s| s.installed.as_ref()) {
            Some(i) => l.push((tf("home.lineInstalled", &[("v", &i.version), ("n", &i.file_count.to_string())]), th::white())),
            None => l.push((t("home.lineNotInstalled"), th::white())),
        }
        l.push((t(if s.map(|s| s.steam_running).unwrap_or(false) { "home.lineSteamOn" } else { "home.lineSteamOff" }), th::white()));
        let upd = if !self.updates_configured() { t("home.lineUpdOff") }
            else if self.checking { t("home.lineUpdChecking") }
            else if let Some(u) = &self.updates {
                if u.launcher_update { tf("home.lineLauncherAvail", &[("v", &u.launcher_latest.as_ref().map(|r| r.version.clone()).unwrap_or_default())]) }
                else if u.mod_update { tf("home.lineUpdAvail", &[("v", &u.mod_latest.as_ref().map(|r| r.version.clone()).unwrap_or_default())]) }
                else { t("home.lineUpdOk") }
            } else if self.update_error.is_some() { t("home.lineUpdErr") } else { t("home.lineUpdUnknown") };
        l.push((upd, th::white()));
        let ch = t(if s.map(|s| s.channel == "dev").unwrap_or(false) { "channel.dev" } else { "channel.stable" });
        l.push((tf("home.lineChannel", &[("c", &ch)]), th::white()));
        l
    }

    pub fn home(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let s = self.status.clone();
        let installed = s.as_ref().and_then(|s| s.installed.clone());
        let running = s.as_ref().map(|s| s.running).unwrap_or(false);
        let idle = self.op.is_none() && !s.as_ref().map(|s| s.busy).unwrap_or(false);
        let vp = window.viewport_size();
        let (vw, vh) = (f32::from(vp.width), f32::from(vp.height));
        // the stage = window minus title bar and command bar; HOME fills it like a title screen
        let stage_h = (vh - 36. - 112.).max(480.);
        // even cell sizes keep the half-size SOULs in the wordmark on whole pixels
        let cellsz = (((vw - 260.) / WORDMARK_CELLS.0 / 1.5).min((stage_h - 420.) / 12.) / 2.).floor().clamp(3., 6.) * 2.;

        // ---- the title-screen menu
        let mut menu = div().flex().flex_col().items_start().gap(px(8.));
        if installed.is_some() {
            let label = if running { t("home.running") } else { t("home.play") };
            let can = self.can_play();
            menu = menu.child(self.title_entry(label, th::BIG, can, Rc::new(|this: &mut Launcher, cx| this.play(cx)), cx));
        } else {
            menu = menu.child(self.title_entry(t("home.installCta"), th::BIG, idle, Rc::new(|this: &mut Launcher, cx| this.go(Page::Install, cx)), cx));
        }
        if let Some(u) = self.updates.clone() {
            if u.launcher_update {
                let v = u.launcher_latest.as_ref().map(|r| r.version.clone()).unwrap_or_default();
                menu = menu.child(self.title_entry(tf("home.menuLauncherUpdate", &[("v", &v)]), th::BODY, idle && !running, Rc::new(|this: &mut Launcher, cx| this.update_launcher(cx)), cx));
            }
            // (not installed yet: the INSTALL entry above leads there instead)
            if u.mod_update && !u.needs_launcher && installed.is_some() {
                let v = u.mod_latest.as_ref().map(|r| r.version.clone()).unwrap_or_default();
                menu = menu.child(self.title_entry(tf("home.menuUpdate", &[("v", &v)]), th::BODY, idle && !running, Rc::new(|this: &mut Launcher, cx| this.install_update(cx)), cx));
            }
        }
        let check_label = if self.checking { t("upd.checking") } else { t("upd.check") };
        menu = menu.child(self.title_entry(check_label, th::BODY, idle && !self.checking, Rc::new(|this: &mut Launcher, cx| this.check_updates_manual(cx)), cx));
        menu = menu.child(self.title_entry(t("install.repair"), th::BODY, installed.is_some() && idle && !running, Rc::new(|this: &mut Launcher, cx| this.repair(cx)), cx));

        // ---- the overworld text box: status, typed out
        let lines = self.home_lines();
        // The progress line (first, while an operation runs) is shown at once; only the status lines are
        // typed out, and the typing restarts only when they change, not on every percent.
        let skip = if self.op.is_some() { 1 } else { 0 };
        let joined: String = lines.iter().skip(skip).map(|l| l.0.as_str()).collect::<Vec<_>>().join("\n");
        if joined != self.dlg_text { self.dlg_text = joined.clone(); self.dlg_start = Instant::now(); }
        let head: usize = lines.iter().take(skip).map(|l| l.0.chars().count()).sum();
        let total = joined.chars().count();
        let shown = if self.motion() {
            let n = (self.dlg_start.elapsed().as_millis() / 14) as usize;
            if n < total { window.request_animation_frame(); }
            Some(head + n)
        } else { None };
        let compact = stage_h < 700. || vw < 1300.;
        let mut dlg = ui::dialogue(&lines, if compact { th::SMALL } else { th::BODY }, shown).flex_1().min_w_0();
        if let Some(op) = &self.op {
            if op.kind != OpKind::Launch {
                let frac = op.progress.as_ref().filter(|p| p.total > 0).map(|p| p.done as f32 / p.total as f32);
                dlg = dlg.child(div().mt(px(10.)).pl(px(30.)).child(ui::hp_bar("home-hp", frac, 18.)));
            }
        }

        // ---- the mail slot: newest release, opens NEWS
        let latest = self.updates.as_ref().and_then(|u| u.history.first().cloned());
        let fresh = latest.as_ref().map(|r| installed.as_ref().map(|i| i.version != r.version).unwrap_or(true)).unwrap_or(false);
        let mail_title = if fresh { t("home.mailNew") } else { t("home.mail") };
        let mail_body = match &latest {
            Some(r) => div().flex().flex_col().gap(px(6.))
                .child(txt(th::BODY, true, th::white(), format!("DELTACOOP {}", r.version)).whitespace_nowrap())
                .child(txt(th::SMALL, true, th::dim(), if r.date.is_empty() { "—".to_string() } else { r.date.clone() })),
            None => div().child(ui::para(th::SMALL, true, th::dim(), if self.updates_configured() { t("news.emptyShort") } else { t("home.mailOff") })),
        };
        let read = self.text_entry(t("home.allNews"), th::BODY, true, Rc::new(|this: &mut Launcher, cx| this.go(Page::News, cx)), cx);
        let mail = ui::panel(mail_title, if fresh { th::yellow() } else { th::white() }).w(px(if compact { 280. } else { 340. })).flex_none().child(mail_body).child(read);

        let w = (vw - 96.).min(1320.);
        div().w(px(w)).mx_auto().min_h(px(stage_h)).flex().flex_col().items_center().pt(px(if stage_h > 700. { 56. } else { 26. })).pb(px(26.))
            .child(art::wordmark(cellsz))
            .child(div().mt(px(18.)).child(ui::shadowed(th::HEAD, th::white(), t("home.subtitle"))))
            .child(div().mt(px(if stage_h > 700. { 44. } else { 22. })).child(menu))
            .child(div().flex_1().min_h(px(24.)))
            .child(div().w_full().flex().items_end().gap(px(24.)).child(dlg).child(mail))
            .into_any_element()
    }
}
