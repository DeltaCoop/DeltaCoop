# DeltaCoop Launcher 0.3: reference analysis (2026-12-03)

**Method:**
- Each site was loaded in a fresh WebView2 (Chromium) profile at 1920×1080 and captured while scrolling. Captures are in `docs/reference/`; they are research material, not for distribution.
- The rendered DOM was inspected for `document.fonts` and computed font families.
- The font files served by deltarune.com were downloaded and their `name` and `cmap` tables read.
- Colours were sampled from the captures.

## 1. deltarune.com (primary reference): `deltarune_0/1/3.png`

| Aspect | What it does |
|---|---|
| Fonts | `8bitOperatorPlus-Bold` (headings, nav, body) and `8bitOperatorPlus-Regular`; `JF-Dot-Shinonome-14` for Japanese. No sans-serif in the visible design. |
| Navigation | Full-width solid bar `#342db5`, centred caps links in the bold pixel face with a dark drop shadow (CSS `text-shadow: 1px 1px 0 #203288`), flags on the right |
| Page | Pure black `#000`. One centred column (~640 px of content) with art at the sides. |
| Logo | Block-letter wordmark with the red heart inside a letter; under it, "Chapter 5" in the bold pixel face |
| Decoration | Pixel-art blue roses and leaves framing the hero; pink and cyan 4-point sparkles |
| Boxes | Rectangular, thin solid borders (video frame `#0000ff`, 2 px; screenshots with a white 2 px frame); platform buttons are square tiles |
| Sections | Black hero, then a deep-blue band (`#002e9c` → `#002284`) with white bold pixel text and square bullets, then black again with a large scene illustration |
| Motion | Little: hover states only |

## 2. Spamton Sweepstakes: `sweepstakes_0/1/3.png`

| Aspect | What it does |
|---|---|
| Fonts | The same 8-bit Operator+ Bold, deliberately mixed with Comic Sans, Times New Roman, Impact and Verdana for "advertising" chaos |
| Banner | Full-width red bar `#ff2020` with yellow pixel text "IT'S OVER!!!!!" |
| Type | Very large yellow (`#f9ff10`) bold pixel caps, underlined links, green money amounts, bright-blue link text; exclamation marks and brackets |
| Layout | Centred, generous vertical gaps; a grid of prize cards with **red 2 px borders** and red caps captions |
| Personality | Loud, salesman-like copy, layered images, deliberately "too much", but structurally a simple column |

## 3. Cozy Inn (Russian localisation site): `cozyinn_0/1.png`

| Aspect | What it does |
|---|---|
| Fonts | A Cyrillic pixel family the team made ("eightbit oper", an 8-bit Operator look-alike with Cyrillic), plus "Mars", "Comic sans pixel", "Papyrus pixel", "Dotumche", "Crypt": **every font is a pixel font, Russian included** |
| Background | Near-black `#131313`, a blue band behind the hero |
| Buttons | The download button has an orange `#ff7f27` 3 px rectangular border with orange text |
| Panels | The progress block reuses the game's ornate white dialogue-box frame; bars are teal `#1fa4a4` with percentages |
| Lesson | Russian should be set in a pixel face that matches the English one, never in a system font |

## 4. undertale.com: `undertale_0.png`

| Aspect | What it does |
|---|---|
| Fonts | 8-bit Operator+ Bold again |
| Navigation | Dark grey bar `#383838` with grey bold caps |
| Layout | A strictly centred single column on black |
| Blocks | Solid blocks with no rounding: navy `#00004c` and red `#e4141f`, with white and yellow bold pixel text; buttons are white-bordered rectangles |

## 5. Shared language (what the launcher must have)
1. **One pixel typeface everywhere.** Bold for headings and menus, Regular for running text. Integer scaling of its pixel grid (1 font pixel = size / 11.52).
2. **Black pages**; colour comes from solid bars, bands and frames, not from gradients or glows.
3. **Rectangular frames** with square corners; white or one strong colour.
4. **Centred, column-like composition** with decoration at the edges.
5. **The game's own interaction vocabulary:**
   - white menu text, the selected item yellow with the red SOUL heart beside it;
   - dialogue boxes with `*` lines;
   - Yes/No choices;
   - the yellow-on-red HP bar.
6. **Restraint, except for Spamton.** Spamton-style loudness belongs in one place: news.

## 6. Typography decision
- **The font deltarune.com uses:** 8-bit Operator+ 1.2.0 by Grand Chaos Productions. Its `name` table says: "licensed from Creative Commons (CC-BY-SA 4.0) and SIL Open Font License 1.1". It can be bundled.
- **No Cyrillic** in it (228 glyphs), nor in its parent family Pixel Operator (CC0, checked: 0 Cyrillic glyphs in all 15 files).
- **The solution is the Cozy Inn one:** extend the same face with Cyrillic.
  - `app/fontsrc/build_font.py` draws the Russian letters on the font's own grid (1 px = 100 units, caps 9 px, x-height 7 px) and reuses the Latin glyphs for the letters that share a shape.
  - It builds Bold with the rule the original Bold follows (each horizontal run extended one pixel to the right; verified on H A N K S x m).
  - The result is renamed **"DeltaCoop Operator"**, as the licence asks for modified versions.
- **Specimen:** `docs/reference/specimen2_0.png`.

## 7. Design concept for 0.3
| Part | Design |
|---|---|
| Shell | Thin black title bar → full-width **blue nav bar** (`#342db5`, bold pixel caps with `#203288` shadow; the current page is yellow with the red heart cursor) → black page with a centred column |
| Wordmark | An original block-letter "DELTACOOP" whose **OO are two SOULs, red and blue** (two players), white with the site's dark-blue shadow |
| Home | Wordmark and subtitle; a **game-style main menu** (PLAY large, then CHECK FOR UPDATES, REPAIR; arrow keys plus Z/Enter work); a **dialogue box** whose `*` lines state installation, Steam, updates and channel; a deep-blue news band below; corner text like the chapter select |
| Installation | **File-select screen:** framed slots for the game source and for the installed copy; a menu row of actions; an HP-bar style progress bar (yellow on red); Yes/No confirmation in a dialogue box |
| Multiplayer | **Battle party boxes:** a red-framed "YOU" panel and a blue-framed "FRIENDS" panel; mode choice as a menu; how-to as dialogue lines |
| News | **Sweepstakes energy:** red banner strip, huge yellow caps, red-framed release cards. Real manifest data only. |
| Credits | **Game credits:** centred headings and names, the font credit included |
| Settings | **CONFIG menu:** label / value rows, the selected row yellow with the heart, the value changed by click or ←/→, the description in a dialogue box |
| Decoration | Original pixel sparkles (4-point stars, pink and cyan) at the page edges, slowly twinkling; nothing floating over content |
