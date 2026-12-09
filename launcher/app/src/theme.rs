//! Design tokens. 0.3.1: the launcher's own palette — black, white, the selection yellow, the two
//! SOULs (red, blue) and stepped dark-world blues; no website-specific colours any more.
//!
//! One typeface: "DeltaCoop Operator" = 8-bit Operator+ (the face deltarune.com uses) + Cyrillic.
//! Its pixel grid is 100 units in a 1152-unit em, so one font pixel = size / 11.52: the sizes below
//! are whole-pixel multiples (1.5×, 2×, 3×, 4×, 6×) so the letters stay crisp.
use gpui::{rgb, rgba, Hsla, Rgba};

pub const FONT: &str = "DeltaCoop Operator";

pub const FONTS: [&[u8]; 2] = [
    include_bytes!("../assets/fonts/DeltaCoopOperator-Regular.ttf"),
    include_bytes!("../assets/fonts/DeltaCoopOperator-Bold.ttf"),
];

/// Font sizes: one font pixel = 1.5, 2, 3, 4 screen pixels.
pub const SMALL: f32 = 17.28;
pub const BODY: f32 = 23.04;
pub const HEAD: f32 = 34.56;
pub const BIG: f32 = 46.08;

// ---- base palette
pub fn black() -> Rgba { rgb(0x000000) }
pub fn white() -> Rgba { rgb(0xffffff) }
pub fn grey() -> Rgba { rgb(0x808080) }          // disabled menu entries (chapter select)
pub fn dim() -> Rgba { rgb(0xc0c0c0) }           // secondary text
pub fn yellow() -> Rgba { rgb(0xffff00) }        // selected menu entry
pub fn soul_red() -> Rgba { rgb(0xff0000) }      // the player's SOUL
pub fn soul_blue() -> Rgba { rgb(0x2f6bff) }     // the second player
pub fn shadow() -> Rgba { rgb(0x203288) }        // deltarune.com text-shadow colour
pub fn danger() -> Rgba { rgb(0xff2020) }       // erase / errors
pub fn hp_red() -> Rgba { rgb(0xff0000) }        // HP bar background
pub fn hp_yellow() -> Rgba { rgb(0xffff00) }     // HP bar fill
pub fn sparkle_pink() -> Rgba { rgb(0xf4a6c6) }
pub fn sparkle_cyan() -> Rgba { rgb(0x40e0ff) }
pub fn good() -> Rgba { rgb(0x00ff00) }
pub fn veil() -> Rgba { rgba(0x000000c8) }

pub fn alpha(c: Rgba, a: f32) -> Hsla { let mut h: Hsla = c.into(); h.a = a; h }

/// Frame widths (square corners everywhere).
pub const FRAME: f32 = 4.;

// ---- 0.3.1: the launcher's own dark-world palette (stepped, never smooth)
pub fn deep1() -> Rgba { rgb(0x07071f) }   // fountain outer band
pub fn deep2() -> Rgba { rgb(0x0f0f3d) }   // fountain middle band
pub fn deep3() -> Rgba { rgb(0x1b1b6b) }   // fountain inner band
pub fn deep4() -> Rgba { rgb(0x3434b8) }   // fountain core
pub fn line() -> Rgba { rgb(0x3a3a3a) }    // quiet pixel rules
pub fn panel_dim() -> Rgba { rgb(0x9a9a9a) } // unselected command boxes
