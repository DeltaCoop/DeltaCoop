//! CONFIG: an options panel in the launcher's box style. Label left, value right; the selected row is yellow with the SOUL;
//! click or ←/→ changes the value; the description of the selected row is shown in a dialogue box.
use crate::i18n::{self, t, tf, Lang};
use crate::launcher::{Action, Adjust, Launcher, Modal, ToastKind};
use crate::theme::{self as th};
use crate::ui::{self, txt};
use dcl_core::ops::{self, Prefs};
use gpui::prelude::*;
use gpui::{div, px, AnyElement, Context, Window};
use std::rc::Rc;

struct Row { label: String, value: String, desc: String, enabled: bool, action: Option<Action>, adjust: Option<Adjust> }

fn cycle(values: &'static [&'static str], cur: &str, d: i32) -> String {
    let i = values.iter().position(|v| *v == cur).unwrap_or(0) as i32;
    values[((i + d).rem_euclid(values.len() as i32)) as usize].to_string()
}

impl Launcher {
    pub fn settings(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let Some(s) = self.status.clone() else { return div().into_any_element() };
        let busy = self.op.is_some() || s.running;
        let lang = if i18n::get() == Lang::Ru { "ru" } else { "en" };
        let on_off = |b: bool| t(if b { "settings.on" } else { "settings.off" });

        let mut rows: Vec<Row> = Vec::new();
        // Language
        let set_lang: Adjust = Rc::new(move |this: &mut Launcher, d: i32, cx: &mut Context<Launcher>| this.set_pref(Prefs { language: Some(cycle(&["en", "ru"], lang, d)), ..Default::default() }, cx));
        let sl = set_lang.clone();
        rows.push(Row { label: t("settings.language"), value: if lang == "ru" { "РУССКИЙ".into() } else { "ENGLISH".into() }, desc: t("set.languageDesc"), enabled: true,
            action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| sl(this, 1, cx))), adjust: Some(set_lang) });
        // Channel
        let ch = s.channel.clone();
        let set_ch: Adjust = Rc::new(move |this: &mut Launcher, d: i32, cx: &mut Context<Launcher>| this.set_pref(Prefs { channel: Some(cycle(&["stable", "dev"], &ch, d)), ..Default::default() }, cx));
        let sc = set_ch.clone();
        rows.push(Row { label: t("settings.channel"), value: t(if s.channel == "dev" { "channel.dev" } else { "channel.stable" }), desc: t(if s.channel == "dev" { "settings.devWarn" } else { "set.channelDesc" }), enabled: !busy,
            action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| sc(this, 1, cx))), adjust: Some(set_ch) });
        // Check on start
        let auto = s.auto_check;
        let set_auto: Adjust = Rc::new(move |this: &mut Launcher, _d: i32, cx: &mut Context<Launcher>| this.set_pref(Prefs { auto_check: Some(!auto), ..Default::default() }, cx));
        let sa = set_auto.clone();
        rows.push(Row { label: t("settings.autoCheck"), value: on_off(auto), desc: t("set.autoDesc"), enabled: true,
            action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| sa(this, 1, cx))), adjust: Some(set_auto) });
        // Connection
        let be = s.backend.clone();
        let set_be: Adjust = Rc::new(move |this: &mut Launcher, d: i32, cx: &mut Context<Launcher>| this.set_pref(Prefs { backend: Some(cycle(&["steam", "udp"], &be, d)), ..Default::default() }, cx));
        let sb = set_be.clone();
        rows.push(Row { label: t("home.connection"), value: t(if s.backend == "udp" { "backend.udp" } else { "backend.steam" }), desc: t("mp.modeBody"), enabled: !s.running,
            action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| sb(this, 1, cx))), adjust: Some(set_be) });
        // Reduce motion
        let rm = s.reduce_motion;
        let set_rm: Adjust = Rc::new(move |this: &mut Launcher, _d: i32, cx: &mut Context<Launcher>| this.set_pref(Prefs { reduce_motion: Some(!rm), ..Default::default() }, cx));
        let sr = set_rm.clone();
        rows.push(Row { label: t("set.motion"), value: on_off(rm), desc: t("set.motionDesc"), enabled: true,
            action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| sr(this, 1, cx))), adjust: Some(set_rm) });
        // Update source: paste from clipboard / reset
        let src_value = if s.update_url.is_empty() { t("set.urlNoneShort") } else { t("set.urlSet") };
        let key_note = if s.update_key { t("set.keyOk") } else { t("set.keyMissing") };
        rows.push(Row { label: t("set.urlPaste"), value: src_value, desc: format!("{} {} {}", t("set.urlDesc"), if s.update_url.is_empty() { t("set.urlNone") } else { s.update_url.clone() }, key_note), enabled: true,
            action: Some(Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| {
                let text = cx.read_from_clipboard().and_then(|c| c.text()).unwrap_or_default().trim().to_string();
                if text.starts_with("https://") || text.starts_with("http://127.0.0.1:") || text.starts_with("http://localhost:") {
                    this.set_pref(Prefs { update_url: Some(text), ..Default::default() }, cx);
                } else { this.toast(ToastKind::Error, t("set.urlBad"), String::new(), cx); }
            })), adjust: None });
        rows.push(Row { label: t("set.urlReset"), value: String::new(), desc: t("set.urlResetDesc"), enabled: !s.update_url.is_empty(),
            action: Some(Rc::new(|this: &mut Launcher, cx: &mut Context<Launcher>| this.set_pref(Prefs { update_url: Some(String::new()), ..Default::default() }, cx))), adjust: None });
        // Rollback
        if let (Some(prev), Some(_)) = (s.previous_version.clone(), s.installed.as_ref()) {
            let p2 = prev.clone();
            rows.push(Row { label: tf("settings.rollback", &[("v", &prev)]), value: String::new(), desc: t("set.rollbackDesc"), enabled: !busy,
                action: Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| {
                    this.ask(Modal { text: tf("set.rollbackAsk", &[("v", &p2)]), yes: t("set.rollbackGo"), no: t("un.no"), danger: false, confirm: Rc::new(|this: &mut Launcher, cx| this.rollback(cx)) }, cx);
                })), adjust: None });
        }
        // Folders
        let game_dir = s.installed.as_ref().map(|i| i.game_dir.clone());
        let gd = game_dir.clone();
        rows.push(Row { label: t("set.openCopy"), value: String::new(), desc: game_dir.clone().unwrap_or_else(|| t("tile.notInstalled")), enabled: game_dir.is_some(),
            action: Some(Rc::new(move |_this: &mut Launcher, _cx: &mut Context<Launcher>| { if let Some(d) = &gd { let _ = std::process::Command::new("explorer.exe").arg(d).spawn(); } })), adjust: None });
        rows.push(Row { label: t("settings.openLogs"), value: String::new(), desc: ops::logs_dir().display().to_string(), enabled: true,
            action: Some(Rc::new(|_this: &mut Launcher, _cx: &mut Context<Launcher>| { let _ = ops::open_logs(); })), adjust: None });

        // Build the menu; remember which entry index each row got, to show its description.
        let first = self.menu.len();
        let mut list = ui::panel(t("set.panel"), th::white()).w_full().px(px(30.)).gap(px(12.));
        let mut descs = Vec::new();
        for r in rows {
            descs.push(r.desc.clone());
            let (label, value, en) = (r.label, r.value, r.enabled);
            let has_adjust = r.adjust.is_some();
            let el = self.entry(en, r.action, r.adjust, move |sel, enabled| {
                let c = if !enabled { th::grey() } else if sel { th::yellow() } else { th::white() };
                let shown_value = if sel && has_adjust && !value.is_empty() { format!("< {value} >") } else { value };
                div().w_full().flex().justify_between().gap(px(24.))
                    .child(txt(th::BODY, true, c, label).whitespace_nowrap())
                    .child(txt(th::BODY, true, c, shown_value).whitespace_nowrap())
                    .into_any_element()
            }, cx, 3.);
            list = list.child(div().w_full().child(el));
        }
        let desc = descs.get(self.sel.saturating_sub(first)).cloned().unwrap_or_default();

        self.column()
            .child(ui::location(t("settings.title"), None))
            .child(div().w(px(920.)).max_w_full().mx_auto().flex().flex_col().gap(px(28.))
                .child(list)
                .child(ui::dialogue(&[(desc, th::white())], th::BODY, None).min_h(px(110.)))
                .child(div().flex().justify_between()
                    .child(txt(th::SMALL, true, th::grey(), t("set.keysHint")))
                    .child(txt(th::SMALL, true, th::grey(), format!("v{}", ops::LAUNCHER_VERSION)))))
            .into_any_element()
    }
}
