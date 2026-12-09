# Third-party licences (DeltaCoop Launcher)

## Typeface: DeltaCoop Operator

`app/assets/fonts/DeltaCoopOperator-Regular.ttf` and `-Bold.ttf` are a modified version of
**8-bit Operator+ 1.2.0** by **Grand Chaos Productions** (© 2009-2014, http://grandchaos9000.deviantart.com),
the typeface deltarune.com uses. The font's own licence field says it is licensed under
**SIL Open Font License 1.1** and **Creative Commons Attribution-ShareAlike 4.0**.

Changes: Cyrillic letters were added (drawn on the font's pixel grid by the DeltaCoop contributors), and the
family was renamed "DeltaCoop Operator" so it is not mistaken for the original. The build script is
`app/fontsrc/build_font.py`.

- SIL Open Font License 1.1: [`app/assets/fonts/OFL.txt`](app/assets/fonts/OFL.txt)
- CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/legalcode

The modified font is distributed under the same terms.

## Rust libraries

The launcher is built from crates.io libraries, among them `gpui` (Apache-2.0), `serde`, `serde_json`,
`ureq`, `sha2`, `ed25519-dalek`, `zip`, `winreg`, `windows-sys`, `futures`, `anyhow` and `embed-resource`
(each MIT and/or Apache-2.0, or BSD-3-Clause for `ed25519-dalek`). The full list with versions is in
`app/Cargo.lock` and `core/Cargo.lock`; each crate's licence is on its crates.io page.

## Art

The icon, the wordmark, the SOUL hearts and the backdrops are original pixel drawings made in code for this
launcher (`art/make_icon.py`, `app/src/art.rs`). No game assets are used.
