//! Original pixel-art icons (12×12 grids), served to GPUI as SVG. GPUI renders an SVG as a mask
//! tinted with the element's text colour, so one icon works in every colour.
use gpui::{AssetSource, SharedString};
use std::borrow::Cow;

const ICONS: &[(&str, [&str; 12])] = &[
    ("home", [".....XX.....", "....XXXX....", "...XX..XX...", "..XX....XX..", ".XX......XX.", "XXXXXXXXXXXX", ".X........X.", ".X..XXXX..X.", ".X..X..X..X.", ".X..X..X..X.", ".X..X..X..X.", ".XXXXXXXXXX."]),
    ("install", [".....XX.....", ".....XX.....", ".....XX.....", ".....XX.....", "..XX.XX.XX..", "...XXXXXX...", "....XXXX....", ".....XX.....", "X..........X", "X..........X", "X..........X", "XXXXXXXXXXXX"]),
    ("players", ["............", "..XX....XX..", ".XXXX..XXXX.", ".XXXX..XXXX.", "..XX....XX..", "............", ".XXXX..XXXX.", "XXXXXXXXXXXX", "XXXXXXXXXXXX", "XXXXXXXXXXXX", "............", "............"]),
    ("news", ["XXXXXXXXXX..", "X........X..", "X.XXXX...XXX", "X.XXXX...X.X", "X.XXXX...X.X", "X........X.X", "X.XXXXXX.X.X", "X........X.X", "X.XXXXXX.X.X", "X........X.X", "XXXXXXXXXXXX", "............"]),
    ("star", [".....XX.....", ".....XX.....", "....XXXX....", "XXXXXXXXXXXX", ".XXXXXXXXXX.", "..XXXXXXXX..", "...XXXXXX...", "..XXXXXXXX..", "..XXX..XXX..", ".XX......XX.", ".X........X.", "............"]),
    ("sliders", ["............", "...XX.......", "XXXXXXXXXXXX", "...XX.......", "............", "........XX..", "XXXXXXXXXXXX", "........XX..", "............", ".....XX.....", "XXXXXXXXXXXX", ".....XX....."]),
    ("play", ["..X.........", "..XX........", "..XXX.......", "..XXXX......", "..XXXXX.....", "..XXXXXX....", "..XXXXXX....", "..XXXXX.....", "..XXXX......", "..XXX.......", "..XX........", "..X........."]),
    ("heart", ["............", ".XXX....XXX.", "XXXXX..XXXXX", "XXXXXXXXXXXX", "XXXXXXXXXXXX", "XXXXXXXXXXXX", ".XXXXXXXXXX.", "..XXXXXXXX..", "...XXXXXX...", "....XXXX....", ".....XX.....", "............"]),
    ("close", ["............", "............", "..XX....XX..", "...XX..XX...", "....XXXX....", ".....XX.....", "....XXXX....", "...XX..XX...", "..XX....XX..", "............", "............", "............"]),
    ("min", ["............", "............", "............", "............", "............", "............", "............", "..XXXXXXXX..", "............", "............", "............", "............"]),
    ("max", ["............", "............", "..XXXXXXXX..", "..X......X..", "..X......X..", "..X......X..", "..X......X..", "..X......X..", "..XXXXXXXX..", "............", "............", "............"]),
    ("check", ["............", "............", "..........XX", ".........XX.", "........XX..", "XX.....XX...", ".XX...XX....", "..XX.XX.....", "...XXX......", "....X.......", "............", "............"]),
    ("warn", [".....XX.....", "....XXXX....", "....X..X....", "...XX..XX...", "...X.XX.X...", "..XX.XX.XX..", "..X..XX..X..", ".XX......XX.", ".X...XX...X.", "XX...XX...XX", "XXXXXXXXXXXX", "............"]),
    ("folder", ["............", "XXXXX.......", "X...XXXXXXXX", "X..........X", "XXXXXXXXXXXX", "X..........X", "X..........X", "X..........X", "X..........X", "XXXXXXXXXXXX", "............", "............"]),
    ("shield", ["XXXXXXXXXXXX", "X..........X", "X........X.X", "X.......XX.X", "X.X....XX..X", "X.XX..XX...X", ".X.XXXX...X.", ".X..XX....X.", "..X......X..", "...X....X...", "....X..X....", ".....XX....."]),
    ("refresh", ["...XXXXX....", "..XX...XX.X.", ".XX.....XXX.", ".X.....XXXX.", "XX..........", "X...........", "...........X", "..........XX", ".XXXX.....X.", ".XXX.....XX.", ".X.XX...XX..", "....XXXXX..."]),
    ("doc", [".XXXXXX.....", ".X....XX....", ".X....X.X...", ".X....XXXX..", ".X.......X..", ".X.XXXXX.X..", ".X.......X..", ".X.XXXXX.X..", ".X.......X..", ".X.XXXXX.X..", ".X.......X..", ".XXXXXXXXX.."]),
    ("signal", ["..........XX", "..........XX", ".......XX.XX", ".......XX.XX", "....XX.XX.XX", "....XX.XX.XX", ".XX.XX.XX.XX", ".XX.XX.XX.XX", ".XX.XX.XX.XX", ".XX.XX.XX.XX", "............", "............"]),
    ("trash", ["....XXXX....", "XXXXXXXXXXXX", "............", ".XXXXXXXXXX.", ".X.X.XX.X.X.", ".X.X.XX.X.X.", ".X.X.XX.X.X.", ".X.X.XX.X.X.", ".X.X.XX.X.X.", ".X.X.XX.X.X.", ".XXXXXXXXXX.", "............"]),
    ("info", [".....XX.....", ".....XX.....", "............", "....XXX.....", ".....XX.....", ".....XX.....", ".....XX.....", ".....XX.....", ".....XX.....", "....XXXX....", "............", "............"]),
    ("box", ["...XXXXXX...", ".XXX....XXX.", "XX........XX", "XXXX....XXXX", "X..XXXXXX..X", "X....XX....X", "X....XX....X", "X....XX....X", "X....XX....X", "XX...XX...XX", ".XXX.XX.XXX.", "...XXXXXX..."]),
    ("globe", ["...XXXXXX...", "..X..XX..X..", ".X..X..X..X.", "XXXXXXXXXXXX", "X...X..X...X", "X...X..X...X", "X...X..X...X", "XXXXXXXXXXXX", ".X..X..X..X.", "..X..XX..X..", "...XXXXXX...", "............"]),
    ("restore", ["............", "....XXXXXX..", "....X....X..", "..XXXXXX.X..", "..X....X.X..", "..X....XXX..", "..X....X....", "..XXXXXX....", "............", "............", "............", "............"]),
    ("gear", [".....XX.....", "..X.XXXX.X..", ".XXXXXXXXXX.", "..XXX..XXX..", ".XXX....XXX.", "XXX......XXX", "XXX......XXX", ".XXX....XXX.", "..XXX..XXX..", ".XXXXXXXXXX.", "..X.XXXX.X..", ".....XX....."]),
    ("mail", ["............", "XXXXXXXXXXXX", "XX........XX", "X.X......X.X", "X..X....X..X", "X...X..X...X", "X....XX....X", "X..........X", "X..........X", "XXXXXXXXXXXX", "............", "............"]),
    ("scroll", [".XXXXXXXXXX.", "X..........X", ".XXXXXXXXXXX", "..X.......X.", "..X.XXXXX.X.", "..X.......X.", "..X.XXXX..X.", "..X.......X.", "..X.XXXXX.X.", ".XXXXXXXXXXX", "X..........X", ".XXXXXXXXXX."]),
    ("save", ["XXXXXXXXXXX.", "X.XXXXXX.XX.", "X.XXXXXX.X.X", "X.XXXXXX.X.X", "X........X.X", "X.........XX", "X.XXXXXXX..X", "X.X.....X..X", "X.X.....X..X", "X.X.....X..X", "XXXXXXXXXXXX", "............"]),
    ("arrow", ["............", "............", "......X.....", "......XX....", "XXXXXXXXX...", "XXXXXXXXXX..", "XXXXXXXXX...", "......XX....", "......X.....", "............", "............", "............"]),
];

fn svg_for(rows: &[&str; 12]) -> String {
    let mut s = String::from(r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 12 12" shape-rendering="crispEdges">"#);
    for (y, row) in rows.iter().enumerate() {
        for (x, c) in row.chars().enumerate() {
            if c == 'X' { s.push_str(&format!(r##"<rect x="{x}" y="{y}" width="1" height="1" fill="#fff"/>"##)); }
        }
    }
    s.push_str("</svg>");
    s
}

pub struct Assets;

impl AssetSource for Assets {
    fn load(&self, path: &str) -> anyhow::Result<Option<Cow<'static, [u8]>>> {
        let name = path.strip_prefix("icons/").and_then(|p| p.strip_suffix(".svg"));
        Ok(name.and_then(|n| ICONS.iter().find(|(k, _)| *k == n)).map(|(_, rows)| Cow::Owned(svg_for(rows).into_bytes())))
    }
    fn list(&self, _path: &str) -> anyhow::Result<Vec<SharedString>> {
        Ok(ICONS.iter().map(|(k, _)| SharedString::from(format!("icons/{k}.svg"))).collect())
    }
}

/// Path of an icon for `svg().path(...)`.
pub fn icon(name: &str) -> SharedString { SharedString::from(format!("icons/{name}.svg")) }

/// Pixel patterns reused by the canvas illustrations.
pub const HEART: [&str; 8] = [".XX...XX.", "XXXX.XXXX", "XXXXXXXXX", "XXXXXXXXX", ".XXXXXXX.", "..XXXXX..", "...XXX...", "....X...."];
