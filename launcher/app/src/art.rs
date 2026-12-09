//! Original pixel art, drawn as GPUI quads (nothing from the game or the websites):
//! - `wordmark`: "DELTA COOP" in plain pixel lettering with the two SOULs, red and blue (two players),
//!   between the words (the app icon shows the same two SOULs in a text box: art/make_icon.py);
//! - `heart`: the SOUL cursor;
//! - `Sparkles`: 4-point pixel sparkles twinkling at the page edges (deltarune.com decorates its
//!   page edges with pink and cyan sparkles).
use crate::assets::HEART;
use crate::theme as th;
use gpui::prelude::*;
use gpui::{canvas, div, fill, point, px, size, Bounds, Context, Hsla, Pixels, Point, Rgba, Window};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Instant;

fn cell(window: &mut Window, o: Point<Pixels>, x: f32, y: f32, c: f32, color: impl Into<Hsla>) {
    window.paint_quad(fill(Bounds::new(point(o.x + px(x * c), o.y + px(y * c)), size(px(c), px(c))), color.into()));
}

fn paint_bitmap(window: &mut Window, o: Point<Pixels>, rows: &[&str], ox: f32, oy: f32, c: f32, color: Hsla) {
    for (y, row) in rows.iter().enumerate() {
        for (x, ch) in row.chars().enumerate() {
            if ch == '#' || ch == 'X' { cell(window, o, ox + x as f32, oy + y as f32, c, color); }
        }
    }
}

/// The SOUL heart (9×8 cells) with its highlight pixel.
pub fn heart(c: f32, color: Rgba) -> impl IntoElement {
    canvas(|_, _, _| {}, move |b, _, window, _| {
        paint_bitmap(window, b.origin, &HEART, 0., 0., c, color.into());
    })
    .w(px(9. * c)).h(px(8. * c)).flex_none()
}

// ---------------------------------------------------------------- wordmark

// 0.4: plain 5x7 game-UI lettering with a one-cell stroke (no shadow, no letter tricks); the two SOULs,
// red (you) and blue (your friends), stand between DELTA and COOP. Same idea as the app icon.
const L_D: [&str; 7] = ["####.", "#...#", "#...#", "#...#", "#...#", "#...#", "####."];
const L_E: [&str; 7] = ["#####", "#....", "#....", "####.", "#....", "#....", "#####"];
const L_L: [&str; 7] = ["#....", "#....", "#....", "#....", "#....", "#....", "#####"];
const L_T: [&str; 7] = ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."];
const L_A: [&str; 7] = [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"];
const L_C: [&str; 7] = [".####", "#....", "#....", "#....", "#....", "#....", ".####"];
const L_O: [&str; 7] = [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."];
const L_P: [&str; 7] = ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."];

/// Wordmark size in cells: DELTA (29) + 3 + SOUL (4.5) + 1 + SOUL (4.5) + 3 + COOP (23); 7 high.
pub const WORDMARK_CELLS: (f32, f32) = (29. + 3. + 4.5 + 1. + 4.5 + 3. + 23., 7.);

pub fn wordmark(c: f32) -> impl IntoElement {
    canvas(|_, _, _| {}, move |b, _, window, _| {
        let white: Hsla = th::white().into();
        let mut x = 0.;
        for rows in [&L_D, &L_E, &L_L, &L_T, &L_A] { paint_bitmap(window, b.origin, &rows[..], x, 0., c, white); x += 6.; }
        // the SOULs: the 9x8 heart at half the cell size, centred on the x-height
        let hc = (c / 2.).round().max(1.);
        let hx = (x - 1. + 3.) * c;
        let hy = ((7. * c - 8. * hc) / 2.).round();
        for (i, col) in [th::soul_red(), th::soul_blue()].into_iter().enumerate() {
            let o = point(b.origin.x + px(hx + i as f32 * (9. * hc + c)), b.origin.y + px(hy));
            paint_bitmap(window, o, &HEART, 0., 0., hc, col.into());
        }
        x = x - 1. + 3. + (18. * hc + c) / c + 3.;
        for rows in [&L_C, &L_O, &L_O, &L_P] { paint_bitmap(window, b.origin, &rows[..], x, 0., c, white); x += 6.; }
    })
    .w(px(WORDMARK_CELLS.0 * c)).h(px(WORDMARK_CELLS.1 * c)).flex_none()
}

// ---------------------------------------------------------------- sparkles

/// A 4-point sparkle of radius `r` cells.
fn paint_sparkle(window: &mut Window, center: Point<Pixels>, r: i32, c: f32, color: Hsla) {
    let o = point(center.x - px(c / 2.), center.y - px(c / 2.));
    cell(window, o, 0., 0., c, color);
    for i in 1..=r {
        let i = i as f32;
        for (dx, dy) in [(i, 0.), (-i, 0.), (0., i), (0., -i)] { cell(window, o, dx, dy, c, color); }
    }
    if r >= 2 { for (dx, dy) in [(1., 1.), (-1., 1.), (1., -1.), (-1., -1.)] { cell(window, o, dx, dy, c, gpui::hsla(color.h, color.s, color.l, color.a * 0.5)); } }
}

struct Spark { x: f32, y: f32, r: i32, phase: f32, speed: f32, cyan: bool }

/// Sparkles at the left and right edges of the window. Their own view, so only they animate.
pub struct Sparkles { sparks: Vec<Spark>, t0: Instant, pub still: Arc<AtomicBool> }

impl Sparkles {
    pub fn new(still: Arc<AtomicBool>) -> Self {
        let mut s: u32 = 0x2545F491;
        let mut r = move || { s ^= s << 13; s ^= s >> 17; s ^= s << 5; (s % 10_000) as f32 / 10_000. };
        let mut sparks = Vec::new();
        for i in 0..26 {
            let left = i % 2 == 0;
            let x = if left { 0.012 + r() * 0.13 } else { 0.858 + r() * 0.13 };
            sparks.push(Spark { x, y: 0.12 + r() * 0.85, r: if r() < 0.35 { 3 } else if r() < 0.6 { 2 } else { 1 }, phase: r() * 6.28, speed: 0.6 + r() * 1.2, cyan: r() < 0.45 });
        }
        Sparkles { sparks, t0: Instant::now(), still }
    }
}

impl Render for Sparkles {
    fn render(&mut self, window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        let still = self.still.load(Ordering::Relaxed);
        let t = if still { 1.0 } else { self.t0.elapsed().as_secs_f32() };
        if !still { window.request_animation_frame(); }
        let items: Vec<(f32, f32, i32, f32, bool)> = self.sparks.iter().map(|s| {
            let tw = ((t * s.speed + s.phase).sin() * 0.5 + 0.5).powf(1.6);
            (s.x, s.y, s.r, if still { 0.7 } else { 0.15 + 0.85 * tw }, s.cyan)
        }).collect();
        div().absolute().top_0().left_0().size_full().child(canvas(|_, _, _| {}, move |b, _, window, _| {
            for (x, y, r, a, cyan) in &items {
                let p = point(b.origin.x + b.size.width * *x, b.origin.y + b.size.height * *y);
                let color = th::alpha(if *cyan { th::sparkle_cyan() } else { th::sparkle_pink() }, *a);
                paint_sparkle(window, p, *r, 3., color);
            }
        }).size_full())
    }
}

// ---------------------------------------------------------------- 0.3.1: the dark fountain

/// HOME's backdrop: a column of darkness rising through the screen, drawn in 4-px cells with
/// stepped bands (no smooth gradients) and motes drifting upward. Original drawing; its own view so
/// only it animates. Frozen when Reduce motion is on.
pub struct Fountain { t0: Instant, motes: Vec<(f32, f32, f32, bool)>, pub still: Arc<AtomicBool> }

impl Fountain {
    pub fn new(still: Arc<AtomicBool>) -> Self {
        let mut s: u32 = 0x9E3779B9;
        let mut r = move || { s ^= s << 13; s ^= s >> 17; s ^= s << 5; (s % 10_000) as f32 / 10_000. };
        let motes = (0..46).map(|_| (r() * 2. - 1., r(), 0.025 + r() * 0.06, r() < 0.3)).collect();
        Fountain { t0: Instant::now(), motes, still }
    }
}

impl Render for Fountain {
    fn render(&mut self, window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        let still = self.still.load(Ordering::Relaxed);
        let t = if still { 2.0 } else { self.t0.elapsed().as_secs_f32() };
        if !still { window.request_animation_frame(); }
        let motes = self.motes.clone();
        div().absolute().top_0().left_0().size_full().child(canvas(|_, _, _| {}, move |b, _, window, _| {
            let c = 4.0f32;
            let w = f32::from(b.size.width);
            let h = f32::from(b.size.height);
            let cx0 = w / 2.;
            let base = (w * 0.15).clamp(120., 300.);
            let rows = (h / c).ceil() as i32;
            let bands: [(f32, Rgba); 4] = [(1.0, th::deep1()), (0.66, th::deep2()), (0.36, th::deep3()), (0.1, th::deep4())];
            for row in 0..rows {
                let y = row as f32 * c;
                // the column widens toward the bottom, where it springs from
                let k = 0.8 + 0.35 * (y / h);
                for (i, (f, color)) in bands.iter().enumerate() {
                    let wob = ((y * 0.018 + t * (1.1 + i as f32 * 0.35)).sin() * 2.0 + (y * 0.043 - t * 1.9).sin()) * c;
                    let half = ((base * f * k + wob) / c).round() * c;
                    if half <= 0. { continue; }
                    let x = ((cx0 - half) / c).round() * c;
                    window.paint_quad(fill(Bounds::new(point(b.origin.x + px(x), b.origin.y + px(y)), size(px(half * 2.), px(c))), Hsla::from(*color)));
                }
            }
            for (fx, phase, speed, cyan) in &motes {
                let p = (phase + t * speed).fract();
                let y = h * (1. - p);
                let drift = (t * 0.8 + phase * 20.).sin() * 6.;
                let x = ((cx0 + fx * base * 0.9 + drift) / c).round() * c;
                let a = (p * 4.).min(1.) * (1. - p).min(0.3) / 0.3;
                let col = th::alpha(if *cyan { th::sparkle_cyan() } else { th::white() }, a * 0.85);
                window.paint_quad(fill(Bounds::new(point(b.origin.x + px(x), b.origin.y + px((y / c).round() * c)), size(px(c), px(c))), col));
            }
        }).size_full())
    }
}
