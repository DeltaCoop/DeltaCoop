"""Builds "DeltaCoop Operator" (Regular + Bold): 8-bit Operator+ 1.2.0 (Grand Chaos Productions,
SIL OFL 1.1 / CC-BY-SA 4.0, the face used by deltarune.com) extended with Cyrillic.

8-bit Operator+ has no Cyrillic, nor does its parent Pixel Operator, so the Russian letters are drawn
here on the font's own grid (1 pixel = 100 units, caps 9 px, x-height 7 px, descender 3 px):
- letters that look the same as Latin ones (А В Е К М Н О Р С Т Х З Ё / а е о р с у х ё) reuse the
  Latin glyphs, so mixed text never changes style;
- the others are bitmaps below, written for the Regular weight;
- Bold is derived with the rule the original Bold follows: every horizontal run of pixels is extended
  one pixel to the right, and the advance grows by one.
Per the licence the derivative is renamed and keeps the same licence.

    python fontsrc/build_font.py        -> assets/fonts/DeltaCoopOperator-{Regular,Bold}.ttf
"""
import os
from fontTools.ttLib import TTFont
from fontTools.pens.ttGlyphPen import TTGlyphPen

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "fonts")
U = 100  # font units per pixel

# Same shape as an existing glyph (Cyrillic -> Latin character).
REUSE = {
    "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X",
    "З": "3", "Ё": "Ë", "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "ё": "ë",
}

# New glyphs: (top row in pixels above the baseline, rows top->bottom). Row width = advance (Regular).
G = {
    # ---------------------------------------------------------------- capitals (top = 8)
    "Б": (8, [".#####.", ".#.....", ".#.....", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".####.."]),
    "Г": (8, [".#####.", ".#.....", ".#.....", ".#.....", ".#.....", ".#.....", ".#.....", ".#.....", ".#....."]),
    "Д": (8, ["...###.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", ".#...#.", ".#...#.", "#######", "#.....#"]),
    "Ж": (8, [".#..#..#.", ".#..#..#.", "..#.#.#..", "..#.#.#..", "...###...", "..#.#.#..", "..#.#.#..", ".#..#..#.", ".#..#..#."]),
    "И": (8, [".#...#.", ".#...#.", ".#...#.", ".#..##.", ".#.#.#.", ".##..#.", ".#...#.", ".#...#.", ".#...#."]),
    "Й": (10, [".#...#.", "..###..", ".#...#.", ".#...#.", ".#...#.", ".#..##.", ".#.#.#.", ".##..#.", ".#...#.", ".#...#.", ".#...#."]),
    "Л": (8, ["..####.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "##...#."]),
    "П": (8, [".#####.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#."]),
    "У": (8, [".#...#.", ".#...#.", ".#...#.", ".#...#.", "..####.", ".....#.", ".....#.", ".#...#.", "..###.."]),
    "Ф": (8, ["....#....", "..#####..", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", "..#####..", "....#....", "....#...."]),
    "Ц": (8, [".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".######", "......#"]),
    "Ч": (8, [".#...#.", ".#...#.", ".#...#.", ".#...#.", "..####.", ".....#.", ".....#.", ".....#.", ".....#."]),
    "Ш": (8, [".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#######."]),
    "Щ": (8, [".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".########", "........#"]),
    "Ъ": (8, ["##.....", ".#.....", ".#.....", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".####.."]),
    "Ы": (8, [".#.....#.", ".#.....#.", ".#.....#.", ".#.....#.", ".####..#.", ".#...#.#.", ".#...#.#.", ".#...#.#.", ".####..#."]),
    "Ь": (8, [".#.....", ".#.....", ".#.....", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".####.."]),
    "Э": (8, ["..###..", ".#...#.", ".....#.", ".....#.", "..####.", ".....#.", ".....#.", ".#...#.", "..###.."]),
    "Ю": (8, [".#...##..", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".####..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#...##.."]),
    "Я": (8, ["..####.", ".#...#.", ".#...#.", ".#...#.", "..####.", "...#.#.", "..#..#.", ".#...#.", ".#...#."]),
    # ---------------------------------------------------------------- lowercase (top = 6 unless noted)
    "б": (8, ["....##.", "..##...", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".#...#.", "..###.."]),
    "в": (6, [".####..", ".#...#.", ".#...#.", ".####..", ".#...#.", ".#...#.", ".####.."]),
    "г": (6, [".#####.", ".#.....", ".#.....", ".#.....", ".#.....", ".#.....", ".#....."]),
    "д": (6, ["...###.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", ".#...#.", "#######", "#.....#"]),
    "ж": (6, [".#..#..#.", "..#.#.#..", "..#.#.#..", "...###...", "..#.#.#..", "..#.#.#..", ".#..#..#."]),
    "з": (6, ["..###..", ".#...#.", ".....#.", "...##..", ".....#.", ".#...#.", "..###.."]),
    "и": (6, [".#...#.", ".#...#.", ".#..##.", ".#.#.#.", ".##..#.", ".#...#.", ".#...#."]),
    "й": (8, [".#...#.", "..###..", ".#...#.", ".#...#.", ".#..##.", ".#.#.#.", ".##..#.", ".#...#.", ".#...#."]),
    "к": (6, [".#...#.", ".#..#..", ".#.#...", ".##....", ".#.#...", ".#..#..", ".#...#."]),
    "л": (6, ["..####.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "..#..#.", "##...#."]),
    "м": (6, [".#...#.", ".##.##.", ".#.#.#.", ".#...#.", ".#...#.", ".#...#.", ".#...#."]),
    "н": (6, [".#...#.", ".#...#.", ".#...#.", ".#####.", ".#...#.", ".#...#.", ".#...#."]),
    "п": (6, [".#####.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#."]),
    "т": (6, [".#####.", "...#...", "...#...", "...#...", "...#...", "...#...", "...#..."]),
    "ф": (7, ["....#....", "..#####..", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", "..#####..", "....#....", "....#...."]),
    "ц": (6, [".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".#...#.", ".######", "......#"]),
    "ч": (6, [".#...#.", ".#...#.", ".#...#.", "..####.", ".....#.", ".....#.", ".....#."]),
    "ш": (6, [".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#######."]),
    "щ": (6, [".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".#..#..#.", ".########", "........#"]),
    "ъ": (6, ["##.....", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".####.."]),
    "ы": (6, [".#.....#.", ".#.....#.", ".####..#.", ".#...#.#.", ".#...#.#.", ".#...#.#.", ".####..#."]),
    "ь": (6, [".#.....", ".#.....", ".####..", ".#...#.", ".#...#.", ".#...#.", ".####.."]),
    "э": (6, ["..###..", ".#...#.", ".....#.", "..####.", ".....#.", ".#...#.", "..###.."]),
    "ю": (6, [".#...##..", ".#..#..#.", ".#..#..#.", ".####..#.", ".#..#..#.", ".#..#..#.", ".#...##.."]),
    "я": (6, ["..####.", ".#...#.", ".#...#.", "..####.", "...#.#.", "..#..#.", ".#...#."]),
    # ---------------------------------------------------------------- symbols used by the launcher
    "→": (5, ["...#...", "....#..", "######.", "....#..", "...#..."]),
}


def embolden(rows):
    """Extend every horizontal run one pixel to the right; the advance grows by one."""
    out = []
    for r in rows:
        cells = [c == "#" for c in r] + [False]
        b = cells[:]
        for i, on in enumerate(cells[:-1]):
            if on and not cells[i + 1]:
                b[i + 1] = True
        out.append("".join("#" if x else "." for x in b))
    return out


def draw(rows, top, glyph_set):
    """Rectangles for runs of pixels; equal runs in consecutive rows are merged into one tall rectangle."""
    rects = []  # [x0, x1, y_top, y_bottom] in pixels
    open_runs = {}
    for i, r in enumerate(rows):
        y = top - i
        runs, x = [], 0
        while x < len(r):
            if r[x] == "#":
                s = x
                while x < len(r) and r[x] == "#": x += 1
                runs.append((s, x))
            else:
                x += 1
        nxt = {}
        for run in runs:
            if run in open_runs:
                open_runs[run][3] = y
                nxt[run] = open_runs[run]
            else:
                rect = [run[0], run[1], y + 1, y]
                rects.append(rect)
                nxt[run] = rect
        open_runs = nxt
    pen = TTGlyphPen(glyph_set)
    for x0, x1, yt, yb in rects:
        X0, X1, YT, YB = x0 * U, x1 * U, yt * U, yb * U
        pen.moveTo((X0, YB)); pen.lineTo((X0, YT)); pen.lineTo((X1, YT)); pen.lineTo((X1, YB)); pen.closePath()
    return pen.glyph()


def build(src, dst, bold, style):
    f = TTFont(os.path.join(HERE, src))
    cmap = f.getBestCmap()
    glyf, hmtx = f["glyf"], f["hmtx"]
    new_map = {}
    for ch, (top, rows) in G.items():
        if bold: rows = embolden(rows)
        name = "uni%04X" % ord(ch)
        g = draw(rows, top, f.getGlyphSet())
        glyf[name] = g
        g.recalcBounds(glyf)
        hmtx[name] = (len(rows[0]) * U, getattr(g, "xMin", 0))
        new_map[ord(ch)] = name
    for ch, latin in REUSE.items():
        new_map[ord(ch)] = cmap[ord(latin)]
    seen = set(); f.setGlyphOrder([n for n in glyf.glyphOrder if not (n in seen or seen.add(n))])
    for t in f["cmap"].tables:
        if t.format == 4:
            t.cmap.update(new_map)
    family = "DeltaCoop Operator"
    names = f["name"]
    full = f"{family} {style}"
    for nid, val in [(1, family), (2, style), (3, f"{full}; 1.2.0+cyr"), (4, full), (6, f"DeltaCoopOperator-{style}"),
                     (5, "Version 1.2.0 + Cyrillic (DeltaCoop) 2026"),
                     (16, family), (17, style),
                     (10, "8-bit Operator+ by Grand Chaos Productions, extended with Cyrillic by the DeltaCoop contributors.")]:
        names.setName(val, nid, 3, 1, 0x409)
        names.setName(val, nid, 1, 0, 0)
    f["OS/2"].usWeightClass = 700 if bold else 400
    f["OS/2"].fsSelection = (1 << 5) if bold else (1 << 6)  # BOLD / REGULAR
    f["head"].macStyle = 1 if bold else 0
    os.makedirs(OUT, exist_ok=True)
    f.save(os.path.join(OUT, dst))
    print(dst, "glyphs:", len(f.getGlyphOrder()), "cmap:", len(f.getBestCmap()))


if __name__ == "__main__":
    # Sanity: every Regular row has the width of its first row.
    for ch, (top, rows) in G.items():
        assert all(len(r) == len(rows[0]) for r in rows), ch
    build("8bitOperatorPlus-Regular.ttf", "DeltaCoopOperator-Regular.ttf", False, "Regular")
    build("8bitOperatorPlus-Bold.ttf", "DeltaCoopOperator-Bold.ttf", True, "Bold")
    missing = [c for c in "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдеёжзийклмнопрстуфхцчшщъыьэюя" if c not in G and c not in REUSE]
    print("missing Russian letters:", missing or "none")
