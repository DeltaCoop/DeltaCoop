//! NEWS: the mail reader. Left, the INBOX: one letter per release from the signed update manifest
//! (newest first; [NEW] if it is not what you have installed). Right, the open letter. Moving the
//! SOUL over a letter opens it. Nothing here is invented: it is only what the manifest contains.
use crate::i18n::{t, tf};
use crate::launcher::Launcher;
use crate::theme::{self as th};
use crate::ui::{self, txt};
use gpui::prelude::*;
use gpui::{div, px, AnyElement, Context, Window};
use std::rc::Rc;

impl Launcher {
    pub fn news(&mut self, _w: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let history = self.updates.as_ref().map(|u| u.history.clone()).unwrap_or_default();
        let installed = self.status.as_ref().and_then(|s| s.installed.as_ref().map(|i| i.version.clone()));
        let dev = self.status.as_ref().map(|s| s.channel == "dev").unwrap_or(false);
        let mut col = self.column().child(ui::location(t("news.title"), None));

        if history.is_empty() {
            let reason = if !self.updates_configured() { t("news.emptyOff") }
                else if let Some(e) = &self.update_error { format!("{} {e}", t("news.emptyErr")) } else { t("news.empty") };
            let check = self.box_entry(if self.checking { t("upd.checking") } else { t("upd.check") }, "refresh", th::BODY, !self.checking && self.op.is_none(),
                Rc::new(|this: &mut Launcher, cx| this.check_updates_manual(cx)), cx);
            return col.child(div().w_full().flex().justify_center().mt(px(30.)).child(
                ui::panel(t("news.inbox"), th::white()).w(px(760.)).max_w_full()
                    .child(div().w_full().flex().gap(px(14.)).child(txt(th::BODY, false, th::white(), "*").flex_none())
                        .child(div().flex_1().min_w_0().child(txt(th::BODY, false, th::white(), t("news.noMail")))))
                    .child(div().w(px(640.)).max_w_full().flex().gap(px(14.)).child(txt(th::BODY, false, th::white(), "*").flex_none())
                        .child(div().flex_1().min_w_0().child(txt(th::BODY, false, th::dim(), reason))))
                    .child(div().mt(px(10.)).flex().child(check))))
                .into_any_element();
        }

        let inner = self.col_w() - 96.;
        let list_w = 380f32.min(inner * 0.36).floor();
        // inbox: each letter is a menu entry; the one under the SOUL is the one shown
        let first = self.menu.len();
        let mut inbox = ui::panel(t("news.inbox"), th::white()).w(px(list_w)).flex_none().gap(px(8.));
        for (i, r) in history.iter().enumerate() {
            let is_new = i == 0 && installed.as_deref() != Some(r.version.as_str());
            let is_inst = installed.as_deref() == Some(r.version.as_str());
            let open = self.news_sel == i;
            let (v, d) = (r.version.clone(), r.date.clone());
            let el = self.entry(true, Some(Rc::new(move |this: &mut Launcher, cx: &mut Context<Launcher>| { this.news_sel = i; cx.notify(); })), None, move |sel, _| {
                let c = if sel || open { th::yellow() } else { th::white() };
                div().flex().flex_col().gap(px(2.))
                    .child(div().flex().gap(px(10.)).child(txt(th::BODY, true, c, v).whitespace_nowrap())
                        .when(is_new, |d| d.child(txt(th::SMALL, true, th::soul_red(), t("news.new")).whitespace_nowrap()))
                        .when(is_inst, |d| d.child(txt(th::SMALL, true, th::good(), t("news.installedNow")).whitespace_nowrap())))
                    .child(txt(th::SMALL, true, th::grey(), if d.is_empty() { "—".to_string() } else { d }))
                    .into_any_element()
            }, cx, 2.);
            inbox = inbox.child(el);
        }
        let shown = if self.sel >= first && self.sel < first + history.len() { self.sel - first } else { self.news_sel.min(history.len() - 1) };
        let r = &history[shown];
        let channel = t(if dev { "channel.dev" } else { "channel.stable" });
        let letter = ui::panel(t("news.letter"), th::yellow()).flex_1().min_w_0()
            .child(ui::kv(t("news.from"), "DELTACOOP".into(), th::white()))
            .child(ui::kv(t("news.subject"), format!("DELTACOOP {}", r.version), th::yellow()))
            .child(ui::kv(t("news.dateK"), if r.date.is_empty() { "—".into() } else { r.date.clone() }, th::white()))
            .child(ui::kv(t("news.channelK"), channel, th::white()))
            .child(div().w_full().h(px(2.)).bg(th::line()).my(px(8.)))
            .child(ui::para(th::BODY, false, th::white(), if r.changelog.trim().is_empty() { t("news.noNotes") } else { r.changelog.trim().to_string() }))
            .child(div().mt(px(12.)).child(txt(th::SMALL, true, th::grey(), tf("news.count", &[("n", &(shown + 1).to_string()), ("m", &history.len().to_string())]))));
        col = col.child(div().w_full().flex().items_start().gap(px(30.)).child(inbox).child(letter));
        col.into_any_element()
    }
}
