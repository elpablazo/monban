#!/usr/bin/env python3
"""Render one of Monban's block-art masks (assets/ascii/mask/*.txt + .map) to a
transparent PNG, the same way AsciiArt.qml paints it: each character cell is a
2×2 grid of quadrants, coloured from the .map (f fg · m muted · a accent ·
g gold · s vermilion). Pure stdlib.

  python3 dev/render_mask.py mask_angry out.png [pixels-per-quadrant]
"""
import struct
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QUADS = {"▘": 1, "▝": 2, "▀": 3, "▖": 4, "▌": 5, "▞": 6, "▛": 7, "▗": 8, "▚": 9,
         "▐": 10, "▜": 11, "▄": 12, "▙": 13, "▟": 14, "█": 15}
COLORS = {"f": (232, 228, 218), "m": (110, 106, 100), "a": (150, 150, 150),
          "g": (201, 162, 74), "s": (208, 51, 31)}


def png(path: Path, w: int, h: int, rgba: bytearray):
    raw = b"".join(b"\x00" + bytes(rgba[y * w * 4:(y + 1) * w * 4]) for y in range(h))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def render(name: str, out: Path, px: int = 12):
    base = ROOT / "assets/ascii/mask" / name
    rows = base.with_suffix(".txt").read_text().rstrip("\n").split("\n")
    maps = base.with_suffix(".map").read_text().rstrip("\n").split("\n")
    cols = max(len(r) for r in rows)
    # a cell is 1:2 (AsciiArt.qml: cw = cell/2, ch = cell), so each quadrant is px wide and 2·px tall
    w, h = cols * 2 * px, len(rows) * 4 * px
    img = bytearray(w * h * 4)
    for y, line in enumerate(rows):
        m = maps[y] if y < len(maps) else ""
        for x, ch in enumerate(line):
            if ch == " ":
                continue
            r, g, b = COLORS.get(m[x] if x < len(m) else "f", COLORS["f"])
            q = QUADS.get(ch, 15)
            for bit, (qx, qy) in ((1, (0, 0)), (2, (1, 0)), (4, (0, 1)), (8, (1, 1))):
                if not q & bit:
                    continue
                x0, y0 = (x * 2 + qx) * px, (y * 2 + qy) * 2 * px
                for yy in range(y0, y0 + 2 * px):
                    i = (yy * w + x0) * 4
                    img[i:i + px * 4] = bytes((r, g, b, 255)) * px
    png(out, w, h, img)
    return w, h


if __name__ == "__main__":
    size = render(sys.argv[1], Path(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 12)
    print(sys.argv[2], "%dx%d" % size)
