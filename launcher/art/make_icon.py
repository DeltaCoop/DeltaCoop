"""DeltaCoop icon: two SOULs, red (you) and blue (your friends), side by side in a white game text box.
Pixel-drawn by hand for 16 and 32 px (larger sizes are the 32 px drawing scaled by whole numbers, so the
pixels stay square). Writes:
  art/icon.png            256x256 preview / README use
  app/assets/icon.ico     16, 32, 48, 64, 128, 256 px (embedded as the exe and window icon, resource 1)
Pure Python, no dependencies:  python art/make_icon.py"""
import os, struct, zlib

ICON16 = [
    "WWWWWWWWWWWWWWWW",
    "W..............W",
    "W..............W",
    "W..............W",
    "W.rr.rr..bb.bb.W",
    "W.rrrrr..bbbbb.W",
    "W.rhrrr..bhbbb.W",
    "W.rrrrr..bbbbb.W",
    "W..rrr....bbb..W",
    "W...r......b...W",
    "W..............W",
    "W..............W",
    "W..............W",
    "W..............W",
    "W..............W",
    "WWWWWWWWWWWWWWWW",
]
HEART12 = [  # 12x9 SOUL; "h" = highlight
    ".rrrr..rrrr.",
    "rrhhrrrrrrrr",
    "rrhhrrrrrrrr",
    "rrrrrrrrrrrr",
    ".rrrrrrrrrr.",
    "..rrrrrrrr..",
    "...rrrrrr...",
    "....rrrr....",
    ".....rr.....",
]
# 32 px: 2-px frame; inside 28 px = 1 + heart 12 + gap 2 + heart 12 + 1
ICON32 = ["W" * 32] * 2 + ["WW" + "." * 28 + "WW"] * 28 + ["W" * 32] * 2
ICON32 = ICON32[:10] + ["WW." + r + ".." + r.replace("r", "b") + ".WW" for r in HEART12] + ICON32[19:]
# keep the hearts optically centred: move the drawing's content rows to the middle
def centre(rows):
    inner = rows[2:-2] if len(rows) == 32 else rows[1:-1]
    body = [r for r in inner if set(r[2:-2] if len(rows) == 32 else r[1:-1]) != {"."}]
    blank = (inner[0],)
    pad = len(inner) - len(body)
    top = pad // 2
    out = list(blank * top) + body + list(blank * (pad - top))
    edge = rows[:2] if len(rows) == 32 else rows[:1]
    return edge + out + (rows[-2:] if len(rows) == 32 else rows[-1:])
ICON16, ICON32 = centre(ICON16), centre(ICON32)
COL = {"W": (255, 255, 255, 255), ".": (0, 0, 0, 255), "r": (255, 0, 0, 255), "b": (47, 107, 255, 255),
       "h": (255, 255, 255, 255)}

def png(rows, scale):
    n = len(rows) * scale
    raw = b"".join(b"\0" + b"".join(bytes(COL[rows[y // scale][x // scale]]) for x in range(n)) for y in range(n))
    def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", n, n, 8, 6, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b"")

def ico(images):
    head = struct.pack("<HHH", 0, 1, len(images))
    off = 6 + 16 * len(images)
    dirs, data = b"", b""
    for size, blob in images:
        dirs += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(blob), off + len(data))
        data += blob
    return head + dirs + data

here = os.path.dirname(os.path.abspath(__file__))
sizes = [(16, png(ICON16, 1)), (32, png(ICON32, 1)), (48, png(ICON16, 3)), (64, png(ICON32, 2)), (128, png(ICON32, 4)), (256, png(ICON32, 8))]
open(os.path.join(here, "icon.png"), "wb").write(sizes[-1][1])
out = os.path.join(here, "..", "app", "assets", "icon.ico")
open(out, "wb").write(ico(sizes))
print("wrote", os.path.normpath(out), "and art/icon.png")
