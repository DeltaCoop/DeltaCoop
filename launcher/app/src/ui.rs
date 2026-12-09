//! Components in the game's own vocabulary: pixel text (with the deltarune.com drop shadow),
//! square frames, dialogue boxes with "*" lines, the HP bar. Menus with the SOUL cursor live in
//! `launcher.rs` because they share the keyboard selection.
use crate::assets::icon;
use crate::theme::{self as th};
use gpui::prelude::*;
use gpui::{div, px, relative, svg, Animation, AnimationExt as _, AnyElement, Div, FontWeight, Hsla, Rgba, SharedString};
use std::time::Duration;

/// Pixel text. `bold` = the Bold face (headings, menus), otherwise Regular (running text).
pub fn txt(size: f32, bold: bool, color: impl Into<Hsla>, s: impl Into<SharedString>) -> Div {
    div().font_family(th::FONT).font_weight(if bold { FontWeight::BOLD } else { FontWeight::NORMAL })
        .text_size(px(size)).line_height(px((size * 1.3).round())).text_color(color.into()).child(s.into())
}

/// Bold pixel text with a one-font-pixel dark-blue drop shadow.
pub fn shadowed(size: f32, color: impl Into<Hsla>, s: impl Into<SharedString>) -> Div {
    let s: SharedString = s.into();
    let o = (size / 11.52).round().max(1.);
    div().relative().whitespace_nowrap()
        .child(txt(size, true, th::shadow(), s.clone()).absolute().top(px(o)).left(px(o)))
        .child(txt(size, true, color, s))
}

pub fn ico(name: &str, size: f32, color: impl Into<Hsla>) -> impl IntoElement {
    svg().path(icon(name)).size(px(size)).flex_none().text_color(color.into())
}

/// Square frame on black (the game's boxes, the site's video and screenshot frames).
pub fn frame(color: Rgba, width: f32) -> Div {
    let d = div().flex().flex_col().bg(th::black()).border_color(color);
    if width >= 4. { d.border_4() } else if width >= 2. { d.border_2() } else { d.border_1() }
}

/// A dialogue box: white frame, lines starting with "*" and a hanging indent.
/// `shown` limits the visible characters (typewriter), counted over all lines.
pub fn dialogue(lines: &[(String, Rgba)], size: f32, shown: Option<usize>) -> Div {
    let mut d = frame(th::white(), th::FRAME).px(px(28.)).py(px(22.)).gap(px(6.));
    let mut left = shown.unwrap_or(usize::MAX);
    for (line, color) in lines {
        let n = line.chars().count();
        let visible: String = if left >= n { line.clone() } else { line.chars().take(left).collect() };
        left = left.saturating_sub(n);
        d = d.child(div().flex().gap(px(size * 0.6))
            .child(txt(size, false, th::white(), "*").flex_none())
            .child(div().flex_1().min_w_0().child(txt(size, false, *color, visible))));
    }
    d
}

/// The HP bar: yellow fill on red, as in the games' battle screens. `frac` None = indeterminate.
pub fn hp_bar(id: &'static str, frac: Option<f32>, height: f32) -> AnyElement {
    let bar = div().relative().w_full().h(px(height)).bg(th::hp_red()).overflow_hidden();
    match frac {
        Some(f) => bar.child(div().absolute().top_0().left_0().h_full().w(relative(f.clamp(0., 1.))).bg(th::hp_yellow())).into_any_element(),
        None => bar.child(div().absolute().top_0().h_full().w(relative(0.25)).bg(th::hp_yellow())
            .with_animation(id, Animation::new(Duration::from_millis(1400)).repeat(), |d, v| d.left(relative(v * 1.25 - 0.25)))).into_any_element(),
    }
}

/// "LABEL ........ value" line (credits, technical details).
pub fn leader(label: String, value: String, size: f32, label_color: Rgba, value_color: Rgba) -> Div {
    div().flex().items_end().gap(px(10.))
        .child(txt(size, true, label_color, label).flex_none())
        .child(div().flex_1().min_w(px(20.)).mb(px(size * 0.32)).border_b_2().border_color(th::alpha(th::grey(), 0.6)))
        .child(txt(size, false, value_color, value).flex_none())
}

/// A wrapping paragraph (width-constrained, so multi-line text is measured correctly).
pub fn para(size: f32, bold: bool, color: impl Into<Hsla>, s: impl Into<SharedString>) -> Div {
    div().w_full().min_w_0().child(txt(size, bold, color, s))
}



// ---------------------------------------------------------------- 0.3.1 vocabulary

/// A framed panel whose title is cut into the top border (the launcher's own box style).
pub fn panel(title: impl Into<SharedString>, color: Rgba) -> Div {
    // GPUI paints an element's own border over its children, so the border is a child drawn first
    // and the title, drawn after it, can sit in a gap cut into the top edge.
    div().relative().flex().flex_col().bg(th::black()).px(px(30.)).pt(px(34.)).pb(px(28.)).gap(px(12.))
        .child(div().absolute().top_0().left_0().size_full().border_4().border_color(color))
        .child(div().absolute().top(px(-11.)).left(px(20.)).px(px(10.)).bg(th::black())
            .child(txt(th::BODY, true, color, title).whitespace_nowrap()))
}

/// The location plate at the top of a page: SOUL, big left-aligned name, a pixel rule running to the
/// right edge, and a quiet line under it (like the name of a room on entering it).
pub fn location(title: String, sub: Option<String>) -> Div {
    let mut d = div().w_full().flex().flex_col().gap(px(10.)).mb(px(34.))
        .child(div().w_full().flex().items_center().gap(px(18.))
            .child(crate::art::heart(3., th::soul_red()))
            .child(shadowed(th::BIG, th::white(), title.to_uppercase()))
            .child(div().flex_1().h(px(4.)).bg(th::line())));
    if let Some(s) = sub { d = d.child(div().pl(px(45.)).max_w(px(980.)).child(para(th::BODY, false, th::dim(), s))); }
    d
}

/// The inside of a command box (the battle menu's FIGHT/ACT/... buttons, reimagined): a pixel icon,
/// or the SOUL when selected, beside a label. `vertical` stacks them (bottom command bar).
pub fn command_box(label: String, icon_name: &str, selected: bool, enabled: bool, size: f32, vertical: bool) -> Div {
    let c = if !enabled { th::grey() } else if selected { th::yellow() } else { th::white() };
    let border = if !enabled { th::alpha(th::grey(), 0.5) } else if selected { th::yellow().into() } else { th::alpha(th::panel_dim(), 1.) };
    let icon_px = (size * 1.05).round();
    let glyph: AnyElement = if selected && enabled {
        div().w(px(icon_px)).h(px(icon_px)).flex().items_center().justify_center().child(crate::art::heart((icon_px / 9.).floor().max(2.), th::soul_red())).into_any_element()
    } else { div().child(ico(icon_name, icon_px, c)).into_any_element() };
    let d = div().flex().items_center().justify_center().border_2().border_color(border).bg(th::black());
    let d = if vertical { d.flex_col().gap(px(6.)).px(px(16.)).py(px(10.)) } else { d.gap(px(12.)).px(px(22.)).py(px(12.)) };
    d.child(glyph).child(txt(size, true, c, label.to_uppercase()).whitespace_nowrap())
}

/// A key/value row inside a panel.
pub fn kv(k: String, v: String, vcolor: impl Into<Hsla>) -> Div {
    div().w_full().flex().justify_between().gap(px(16.))
        .child(txt(th::BODY, true, th::dim(), k).whitespace_nowrap())
        .child(div().min_w_0().overflow_hidden().child(txt(th::BODY, true, vcolor, v).whitespace_nowrap()))
}

/// A wrapping paragraph with a definite width. Inside flex rows GPUI can measure `para` (percentage
/// width) at its min-content width and reserve far too much height; a pixel width avoids that.
pub fn para_w(w: f32, size: f32, bold: bool, color: impl Into<Hsla>, s: impl Into<SharedString>) -> Div {
    div().w(px(w)).flex_none().child(txt(size, bold, color, s))
}
