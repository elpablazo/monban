#!/usr/bin/env python3
"""MONBAN - kanji grandes, titulos, cuadros del corte (斬) y el porton.

uso: python3 gen_art.py [dir_salida]
Necesita ffmpeg (solo para rasterizar glifos de Noto Serif CJK Black a mapa de bits).
"""
import os, random, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from raster import *

SERIF = "/usr/share/fonts/noto-cjk/NotoSerifCJK-Black.ttc"


def glyph_bitmap(text, w_sub, h_sub, font=SERIF, pad=0.04, stretch=True):
    """Devuelve matriz h_sub x w_sub de cobertura 0..1. Subpixel = 1 x 2 unidades."""
    K = 8
    W, H = w_sub * K, h_sub * 2 * K
    with tempfile.TemporaryDirectory() as td:
        tf = os.path.join(td, "t.txt")
        open(tf, "w", encoding="utf-8").write(text)
        fs = int(H * (1 - 2 * pad))
        while True:
            raw = subprocess.run(
                ["ffmpeg", "-hide_banner", "-loglevel", "error", "-f", "lavfi", "-i", f"color=c=black:s={W}x{H}",
                 "-vf", f"drawtext=fontfile={font}:textfile={tf}:fontsize={fs}:fontcolor=white:x=(w-text_w)/2:y=(h-text_h)/2,format=gray",
                 "-frames:v", "1", "-f", "rawvideo", "-"], check=True, capture_output=True).stdout
            cols_used = [x for x in range(W) if any(raw[y * W + x] > 128 for y in range(0, H, 4))]
            if cols_used and (cols_used[0] <= 2 or cols_used[-1] >= W - 3) and fs > 8:
                fs = int(fs * 0.94)     # no cabe a lo ancho: encoger
                continue
            break
    out = []
    for j in range(h_sub):
        row = []
        for i in range(w_sub):
            s = 0
            for yy in range(j * 2 * K, (j + 1) * 2 * K, 2):
                base = yy * W + i * K
                s += sum(raw[base:base + K])
            row.append(s / (K * K * 255))
        out.append(row)
    return out


def trim(bm, thr=0.5):
    rows = [j for j, r in enumerate(bm) if any(v >= thr for v in r)]
    cols = [i for i in range(len(bm[0])) if any(r[i] >= thr for r in bm)]
    return [r[cols[0]:cols[-1] + 1] for r in bm[rows[0]:rows[-1] + 1]]


def stamp(c, bm, i0, j0, layer="f", thr=0.5, keep=None):
    """Pega un mapa de bits en el lienzo (coordenadas de subpixel)."""
    for j, row in enumerate(bm):
        for i, v in enumerate(row):
            I, J = i0 + i, j0 + j
            if v >= thr and 0 <= I < c.w and 0 <= J < c.h and (keep is None or keep(i, j)):
                c.cov[J][I], c.lay[J][I] = 1.0, layer


def _dir(out, name):
    d = os.path.join(out, {"cut40": "cut", "gate40": "gate"}.get(name.split("_")[0], name.split("_")[0]))
    os.makedirs(d, exist_ok=True)
    return d


def save(out, name, c):
    out = _dir(out, name)
    art, tok = c.render()
    open(os.path.join(out, name + ".txt"), "w", encoding="utf-8").write("\n".join(art) + "\n")
    open(os.path.join(out, name + ".map"), "w", encoding="utf-8").write("\n".join(tok) + "\n")


def save_trim(out, name, c):
    out = _dir(out, name)
    art, tok = c.render()
    while art and not art[-1].strip():
        art.pop(); tok.pop()
    while art and not art[0].strip():
        art.pop(0); tok.pop(0)
    ind = min(len(l) - len(l.lstrip()) for l in art if l.strip())
    art = [l[ind:] for l in art]
    tok = [l[ind:] for l in tok]
    open(os.path.join(out, name + ".txt"), "w", encoding="utf-8").write("\n".join(art) + "\n")
    open(os.path.join(out, name + ".map"), "w", encoding="utf-8").write("\n".join(tok) + "\n")


# ------------------------------------------------------------ kanji grandes
KANJI = {"zan": ("斬", "s"), "hai": ("敗", "s"), "kai": ("開", "g"), "kannuki": ("閂", "f"),
         "mon": ("門", "f"), "modae": ("悶", "s")}


def kanji(out):
    bms = {}
    for name, (ch, layer) in KANJI.items():
        bm = trim(glyph_bitmap(ch, 80, 40))
        bms[name] = bm
        c = Canvas(40, 20)
        stamp(c, bm, (80 - len(bm[0])) // 2, (40 - len(bm)) // 2, layer)
        save_trim(out, f"kanji_{name}", c)
    return bms


# ------------------------------------------------------------ titulos
SANS = "/usr/share/fonts/noto-cjk/NotoSansCJK-Black.ttc"
TITLES = {"ya_valio": ("YA VALIÓ", "s"), "pasale": ("PÁSALE", "g"), "monban": ("MONBAN", "f"),
          "te_rajaste": ("TE RAJASTE", "s"), "no_pasas": ("NO PASAS", "s")}


def cut_title(bm, shift=4):
    """El corte: una diagonal muy tendida; lo de arriba se recorre `shift` subpixeles."""
    h, w = len(bm), len(bm[0])
    out = [[0.0] * (w + shift) for _ in range(h)]
    for j in range(h):
        for i in range(w):
            line = h * 0.74 - (i / w) * h * 0.34          # sube hacia la derecha
            if abs(j + 0.5 - line) < 0.5:
                continue                                   # la hoja se lleva un hilo
            if j + 0.5 < line:
                out[j][i + shift] = bm[j][i]
            else:
                out[j][i] = bm[j][i]
    return out


def titles(out):
    for name, (text, layer) in TITLES.items():
        for suf, h_sub, shift in (("", 16, 4), ("_40", 8, 2)):
            bm = trim(glyph_bitmap(text, 260 if h_sub > 8 else 130, h_sub, font=SANS, pad=0.0))
            # a 4 renglones el corte vuelve ilegible el titulo: la version compacta va entera
            for cs, b in ((("", bm), ("_cut", cut_title(bm, shift))) if h_sub > 8 else (("", bm),)):
                c = Canvas((len(b[0]) + 1) // 2 + 1, (len(b) + 1) // 2 + 1)
                stamp(c, b, 0, 0, layer)
                save_trim(out, f"title_{name}{cs}{suf}", c)


# ------------------------------------------------------------ el corte
def cut_frames(out, zan):
    COLS, ROWS = 80, 24
    W, H = COLS * 2, ROWS * 4                # unidades
    A, B = (W - 14, 3), (16, H - 5)           # la hoja entra arriba a la derecha, sale abajo a la izquierda
    rng = random.Random(0x65AC)

    def pt(t):
        return A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t

    def side(x, y):   # >0: arriba/derecha de la linea
        return (B[0] - A[0]) * (y - A[1]) - (B[1] - A[1]) * (x - A[0])

    def blade(c, t0, t1, th, layer="f"):
        (xa, ya), (xb, yb) = pt(t0), pt(t1)
        L = ((xb - xa) ** 2 + (yb - ya) ** 2) ** 0.5 or 1

        def f(x, y):   # lente: gruesa al centro, afilada en las puntas
            u = ((x - xa) * (xb - xa) + (y - ya) * (yb - ya)) / (L * L)
            if not 0 <= u <= 1:
                return False
            px, py = xa + u * (xb - xa) - x, ya + u * (yb - ya) - y
            return (px * px + py * py) ** 0.5 <= th / 2 * (1 - (2 * u - 1) ** 2) ** 0.5 + 0.35
        c.paint(f, layer)

    kw, kh = len(zan[0]), len(zan)
    ki, kj = (COLS * 2 - kw) // 2, (ROWS * 2 - kh) // 2

    def put_zan(c, slide=0, dissolve=0.0, gap=True):
        dx, dy = (B[0] - A[0]), (B[1] - A[1])
        n = (dx * dx + dy * dy) ** 0.5
        ux, uy = dx / n, dy / n               # direccion del tajo (hacia abajo-izquierda)
        for j, row in enumerate(zan):
            for i, v in enumerate(row):
                if v < 0.5:
                    continue
                x, y = ki + i + 0.5, (kj + j) * 2 + 1
                s = side(x, y)
                if gap and abs(s) / n < 1.1:
                    continue
                up = s > 0
                ox = round(ux * slide * 4) if up else round(-ux * slide * 1.2)
                oy = round(uy * slide * 4 / 2) if up else round(-uy * slide * 1.2 / 2)
                if dissolve and rng.random() < dissolve + (0.12 if up else 0):
                    continue
                I, J = ki + i + ox, kj + j + oy
                if 0 <= I < c.w and 0 <= J < c.h:
                    c.cov[J][I], c.lay[J][I] = 1.0, "s"

    frames = []
    c = Canvas(COLS, ROWS); x, y = pt(0.0)                    # 00 destello
    c.paint(lambda X, Y: abs(X - x) <= 3 and abs(Y - y) <= 0.8 or abs(X - x) <= 0.6 and abs(Y - y) <= 4, "f"); frames.append(c)
    for t1, th in ((0.22, 1.6), (0.58, 2.2), (1.0, 3.0)):     # 01-03 la hoja cruza
        c = Canvas(COLS, ROWS); blade(c, max(0, t1 - 0.75), t1, th); frames.append(c)
    c = Canvas(COLS, ROWS); blade(c, 0, 1, 7.5); frames.append(c)   # 04 fogonazo
    c = Canvas(COLS, ROWS); put_zan(c, 0, gap=False); frames.append(c)   # 05 斬 entero
    c = Canvas(COLS, ROWS); put_zan(c, 0); blade(c, 0, 1, 1.4, "f"); frames.append(c)   # 06 斬 con el hilo
    for sl in (1, 2, 3.5):                                     # 07-09 las mitades resbalan
        c = Canvas(COLS, ROWS); put_zan(c, sl); frames.append(c)
    for sl, d in ((4.5, 0.35), (5.5, 0.65), (6.5, 0.88)):     # 10-12 se deshace
        c = Canvas(COLS, ROWS); put_zan(c, sl, d); frames.append(c)
    frames.append(Canvas(COLS, ROWS))                         # 13 negro
    for k, c in enumerate(frames):
        save(out, f"cut_{k:02d}", c)

    # ---- compacto 40x12: solo la hoja; el 斬 lo pone la interfaz con el caracter real
    COLS, ROWS = 40, 12
    W, H = COLS * 2, ROWS * 4
    A, B = (W - 6, 2), (7, H - 3)
    seq = [(None, 0), ((0.0, 0.3), 1.2), ((0.0, 0.7), 1.6), ((0.0, 1.0), 2.2), ((0.0, 1.0), 4.5), ((0.0, 1.0), 1.0), ((0.55, 1.0), 0.8), (None, 0)]
    for k, (rng_t, th) in enumerate(seq):
        c = Canvas(COLS, ROWS)
        if rng_t:
            blade(c, rng_t[0], rng_t[1], th)
        if k in (5, 6):
            c.put(COLS // 2 - 1, ROWS // 2, "斬", "s")
        save(out, f"cut40_{k:02d}", c)


# ------------------------------------------------------------ el porton
def gate(out, cols, rows, prefix):
    big = cols >= 60
    W, H = cols * 2, rows * 4
    cx = W / 2
    u = W / 144.0
    X = lambda v: round(v * u)
    Y = lambda v: 2 * round(v * u / 2)
    for k, name in enumerate(["closed", "open_1", "open_2", "open_3", "open_4"]):
        c = Canvas(cols, rows)

        def top(x):
            d = abs(x - cx) / cx
            return Y(13) - 10 * u * d ** 2.4
        th = Y(8)
        c.paint(lambda x, y: abs(x - cx) <= cx - max(0, (y - top(x)) * 0.6) and top(x) <= y <= top(x) + th)
        c.paint(lambda x, y: abs(x - cx) <= X(62) and top(x) + th <= y <= top(x) + th + 2, "m")
        c.paint(rect(cx - X(6), Y(18), cx + X(6), Y(28)))
        c.paint(rect(cx - X(64), Y(26), cx + X(64), Y(30)))
        for px in (X(14), W - X(14) - X(8)):                                  # postes
            c.paint(rect(px, Y(20), px + X(8), H - 2))
        c.paint(rect(0, H - 2, W, H), "m")                                   # suelo
        L0, L1 = X(24), cx                                                   # hoja izquierda cerrada
        full = L1 - L0
        wk = full if k == 0 else max(X(3), round(full * (1 - k / 4) ** 1.3))
        sk = 0 if k == 0 else min(Y(6), k * 2)                               # escorzo: el canto interior se acorta
        y0, y1 = Y(32), H - 2

        def leaf(x, y, flip=False):
            if flip:
                x = W - x
            if not (L0 <= x <= L0 + wk and y0 <= y <= y1):
                return False
            f = (x - L0) / max(1, wk)
            return y >= y0 + sk * f and y <= y1 - sk * f * 0.5
        lay = "f" if k == 0 else "m" if k >= 3 else "f"
        c.paint(leaf, lay)
        c.paint(lambda x, y: leaf(x, y, True), lay)
        if k == 0:
            c.erase(lambda x, y: abs(x - cx) < 1 and y0 <= y <= y1, 0.4)     # costura
            # herrajes: dos fajas y remaches
            for by in (Y(44), Y(86)):
                c.erase(lambda x, y, by=by: L0 + 2 <= x <= W - L0 - 2 and by <= y <= by + 2 and abs(x - cx) > 2)
            if big:
                for rx in range(X(32), int(cx) - 4, X(11)):
                    for ry in (Y(54), Y(76)):
                        c.erase(mirror(lambda x, y, rx=rx, ry=ry: 0 <= x - rx <= 1 and 0 <= y - ry <= 2, cx), 0.9)
            # la cadena: mismo dibujo que la boca de la mascara
            my = Y(64)
            c.erase(lambda x, y: L0 + X(4) <= x <= W - L0 - X(4) and my <= y <= my + 8)
            lw, n = 4, int((W - 2 * L0 - 2 * X(4)) // 4)
            x0 = cx - n * lw / 2
            for i in range(n):
                yy = my + 2 + (2 if i % 2 else 0)
                c.paint(lambda x, y, i=i, yy=yy: x0 + i * lw <= x <= x0 + (i + 1) * lw and yy <= y <= yy + 2, "a")
        else:
            # la cadena, suelta, cuelga del poste izquierdo
            for i in range(5 if big else 3):
                c.paint(lambda x, y, i=i: X(14) - 4 + (i % 2) * 2 <= x <= X(14) - 2 + (i % 2) * 2 and Y(34) + i * 4 <= y <= Y(34) + i * 4 + 4, "a")
            # lo que hay detras: la noche
            if k >= 2:
                span = (W - 2 * L0 - 2 * wk)
                rngs = random.Random(7)
                for _ in range(26 if big else 10):
                    sx = cx + rngs.uniform(-0.5, 0.5) * (W - 2 * L0 - 8)
                    sy = rngs.uniform(Y(36), H - 14)
                    if abs(sx - cx) < span / 2 - 3:
                        c.put(int(sx // 2), int(sy // 4), rngs.choice("··.·"), "m")
            if k >= 3:   # luna menguante
                mx, my_, r = cx + X(14), Y(50), X(7)
                moon = lambda x, y: (x - mx) ** 2 + (y - my_) ** 2 <= r * r and (x - mx + r * 0.55) ** 2 + (y - my_ - r * 0.25) ** 2 > r * r
                if abs(mx - cx) + r < (W - 2 * L0 - 2 * wk) / 2:
                    c.paint(moon, "g")
        save(out, f"{prefix}{name}", c)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    what = sys.argv[2:] or ["kanji", "titles", "cut", "gate"]
    bms = kanji(out) if ("kanji" in what or "cut" in what) else {}
    if "titles" in what:
        titles(out)
    if "cut" in what:
        cut_frames(out, bms["zan"])
    if "gate" in what:
        gate(out, 72, 26, "gate_")
        gate(out, 40, 15, "gate40_")


if __name__ == "__main__":
    main()
