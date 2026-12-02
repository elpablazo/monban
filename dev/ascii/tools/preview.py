#!/usr/bin/env python3
"""Vista previa PNG de arte de bloques (.txt + .map opcional) sin depender de fuentes.
uso: preview.py salida.png arte1.txt [arte2.txt ...]     (los pone lado a lado)
Los cuadrantes/medios bloques se pintan exactos; cualquier otro caracter sale como un punto.
"""
import os, subprocess, sys
QUAD = " ▘▝▀▖▌▞▛▗▚▐▜▄▙▟█"
COL = {"f": (216, 224, 230), "m": (95, 106, 122), "a": (184, 198, 210), "g": (214, 201, 163),
       "s": (208, 51, 31), ".": (216, 224, 230)}
BG = (29, 25, 36)
CW, CH = 8, 16


def load(p):
    art = open(p, encoding="utf-8").read().split("\n")
    mp = p[:-4] + ".map"
    tok = open(mp, encoding="utf-8").read().split("\n") if os.path.exists(mp) else []
    return art, tok


def main():
    out, files = sys.argv[1], sys.argv[2:]
    arts = [load(f) for f in files]
    widths = [max(len(l) for l in a) + 3 for a, _ in arts]
    W = sum(widths) * CW + CW
    H = (max(len(a) for a, _ in arts) + 1) * CH
    px = [[BG] * W for _ in range(H)]
    x0 = CW
    for (art, tok), w in zip(arts, widths):
        for r, line in enumerate(art):
            for c, ch in enumerate(line):
                t = tok[r][c] if r < len(tok) and c < len(tok[r]) else "f"
                col = COL.get(t, COL["f"])
                X, Y = x0 + c * CW, CH // 2 + r * CH
                if ch in QUAD:
                    b = QUAD.index(ch)
                    for k, (dx, dy) in enumerate(((0, 0), (1, 0), (0, 1), (1, 1))):
                        if b >> k & 1:
                            for yy in range(Y + dy * 8, Y + dy * 8 + 8):
                                row = px[yy]
                                for xx in range(X + dx * 4, X + dx * 4 + 4):
                                    row[xx] = col
                elif ch in "░▒▓":
                    d = "░▒▓".index(ch) + 1
                    for yy in range(Y, Y + 16):
                        for xx in range(X, X + 8):
                            if (xx + yy * 2) % 4 < d:
                                px[yy][xx] = col
                elif ch != " ":
                    for yy in range(Y + 6, Y + 10):
                        for xx in range(X + 2, X + 6):
                            px[yy][xx] = col
        x0 += w * CW
    ppm = out + ".ppm"
    with open(ppm, "wb") as f:
        f.write(b"P6 %d %d 255\n" % (W, H))
        f.write(b"".join(bytes(v for p in row for v in p) for row in px))
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", ppm, out], check=True)
    os.remove(ppm)


if __name__ == "__main__":
    main()
