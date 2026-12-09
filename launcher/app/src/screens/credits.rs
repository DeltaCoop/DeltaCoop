//! CREDITS: an ending roll. The blocks appear one after another on black (no frames), centred
//! between the two SOULs; it ends on the SOULs side by side. No invented people: the project is
//! credited to "the DeltaCoop contributors".
use crate::art;
use crate::i18n::t;
use crate::launcher::Launcher;
use crate::theme::{self as th};
use crate::ui::{self, txt};
use gpui::prelude::*;
use gpui::{div, px, Animation, AnimationExt as _, AnyElement, Context, Div, Window};
use std::time::Duration;

fn block(head: String, lines: Vec<String>) -> Div {
    let mut d = div().flex().flex_col().items_center().gap(px(8.)).child(txt(th::SMALL, true, th::grey(), head));
    for l in lines { d = d.child(txt(th::BODY, true, th::white(), l).text_center()); }
    d
}

impl Launcher {
    pub fn credits(&mut self, _w: &mut Window, _cx: &mut Context<Self>) -> AnyElement {
        let built = [
            ("UndertaleModTool / UndertaleModLib", "GPL-3.0", "credits.umt"),
            ("Steamworks.NET", "MIT", "credits.steamworks"),
            ("GPUI (Zed Industries)", "Apache-2.0", "credits.gpui"),
            ("ed25519-dalek · ureq · zip", "MIT / Apache-2.0", "credits.rust"),
            ("Tauri", "MIT / Apache-2.0", "credits.tauri"),
        ];
        let mut tools = div().flex().flex_col().items_center().gap(px(14.)).w(px(820.)).max_w_full();
        for (name, lic, key) in built {
            tools = tools.child(div().w_full().flex().flex_col().gap(px(2.))
                .child(ui::leader(name.to_string(), lic.to_string(), th::BODY, th::white(), th::dim()))
                .child(txt(th::SMALL, true, th::grey(), t(key))));
        }
        let blocks: Vec<AnyElement> = vec![
            div().flex().flex_col().items_center().gap(px(16.)).child(art::wordmark(5.)).child(txt(th::BODY, true, th::dim(), t("credits.subtitle"))).into_any_element(),
            block(t("credits.madeHead"), vec![t("credits.madeBy")]).into_any_element(),
            block(t("credits.typeHead"), vec!["8-bit Operator+".into(), "Grand Chaos Productions".into(), t("credits.typeLicence"), t("credits.typeCyr")]).into_any_element(),
            div().flex().flex_col().items_center().gap(px(16.)).child(txt(th::SMALL, true, th::grey(), t("credits.builtWith"))).child(tools).into_any_element(),
            div().flex().items_center().gap(px(26.)).child(art::heart(4., th::soul_red())).child(txt(th::HEAD, true, th::yellow(), t("credits.thanks"))).child(art::heart(4., th::soul_blue())).into_any_element(),
            div().w(px(820.)).max_w_full().child(ui::dialogue(&[(t("app.disclaimer"), th::dim()), (t("credits.game"), th::dim())], th::SMALL, None).border_0()).into_any_element(),
        ];
        let motion = self.motion();
        let n = blocks.len() as f32;
        let mut col = self.column().items_center().gap(px(54.)).pt(px(64.));
        for (i, b) in blocks.into_iter().enumerate() {
            let el = div().child(b);
            col = col.child(if motion {
                // each block waits its turn, then rises one cell into place
                let start = i as f32 / (n + 1.);
                el.with_animation(("roll", i), Animation::new(Duration::from_millis(2400)), move |d, v| {
                    let k = ((v - start) / (1. / (n + 1.)) ).clamp(0., 1.);
                    d.opacity(k).relative().top(px(((1. - k) * 12. / 4.).round() * 4.))
                }).into_any_element()
            } else { el.into_any_element() });
        }
        col.into_any_element()
    }
}
