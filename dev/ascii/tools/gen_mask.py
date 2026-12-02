#!/usr/bin/env python3
"""MONBAN - la mascara. La cara es una puerta:
   cejas = dintel · ojos = mirilla · nariz = aldaba · boca = cadena.

uso: python3 gen_mask.py [dir_salida]
     -> mask/mask_<estado>.txt/.map (56 col) y mask/mask_<estado>_40.txt/.map (36 col)

Geometria en una reticula de 112 x 124 unidades (1 unidad = medio caracter de ancho,
2 unidades = medio caracter de alto). X()/Y() ajustan todo a la reticula del tamano
pedido para que los bordes caigan en cuadrantes exactos y no salga ruido.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from raster import *

STATES = ["calm", "watching", "angry", "cracked", "mended", "respect", "close"]
CX = 56


def draw(state, cols):
    p = (2 * cols) / 112.0              # factor de escala respecto al diseno
    X = lambda v: round(v * p)
    Y = lambda v: 2 * round(v * p / 2)
    cx = X(CX)
    rows = Y(124) // 4
    big = cols >= 50
    base = {"close": "cracked", "mended": "watching"}.get(state, state)
    if state == "close":   # encuadre cerrado: el ojo derecho y la grieta que lo cruza
        c = Canvas(cols, max(rows * 3 // 5, 10), 0.46, ox=X(50), oy=Y(30))
    else:
        c = Canvas(cols, rows)
    angry = base in ("angry", "cracked")
    bow = base == "respect"
    tilt = Y(6) if angry else 0
    drop = Y(4) if bow else 0
    M = lambda f: mirror(f, cx)

    # ---- dintel: puntas levantadas; con ira, las dos mitades se clavan al centro
    def top(x):
        d = abs(x - cx) / cx
        return Y(14) / 1.0 - 10 * p * d ** 2.4 + tilt * (1 - d) ** 1.5 + drop

    th = Y(8)
    c.paint(lambda x, y: abs(x - cx) <= cx - max(0, (y - top(x)) * 0.6) and top(x) <= y <= top(x) + th)
    c.paint(lambda x, y: abs(x - cx) <= X(47) and top(x) + th <= y <= top(x) + th + 2, "m")
    c.paint(rect(cx - X(5), Y(20) + drop, cx + X(5), Y(30) + drop))                       # placa
    c.paint(rect(cx - X(46), Y(30) + drop, cx + X(46), Y(34) + drop))                     # travesano
    # ---- cara
    face = [(16, 34), (96, 34), (98, 58), (90, 88), (74, 110), (62, 120), (56, 123),
            (50, 120), (38, 110), (22, 88), (14, 58)]
    fpoly = poly([(v[0] * p, v[1] * p) for v in face])
    c.paint(fpoly)
    c.paint(lambda x, y: fpoly(x, y) and Y(34) <= y <= Y(34) + drop + (4 if big else 2), "m")  # sombra del dintel
    # ---- mirilla
    slot_open = base in ("watching", "angry", "cracked")
    if base == "calm":
        c.erase(lambda x, y: abs(x - cx) <= X(34) and Y(50) <= y <= Y(50) + 2)
    elif bow:
        c.erase(lambda x, y: abs(x - cx) <= X(34) and Y(54) <= y <= Y(54) + 2)
        for ex in (X(38), 2 * cx - X(38)):                                               # parpados
            c.erase(lambda x, y, ex=ex: abs(x - ex) <= X(9) and Y(54) + 2 <= y <= Y(54) + 2 + Y(5) * (1 - ((x - ex) / X(9)) ** 2))
    elif angry:
        c.erase(poly([(X(20), Y(40)), (cx, Y(50)), (2 * cx - X(20), Y(40)), (2 * cx - X(18), Y(60)), (X(18), Y(60))]))
        c.paint(M(poly([(X(25), Y(46)), (X(50), Y(54)), (X(50), Y(58)), (X(33), Y(58)), (X(26), Y(52))])), "s")
        c.erase(M(lambda x, y: abs(x - X(41)) <= max(1, X(1)) and Y(50) <= y <= Y(60)), 0.4)
    else:
        c.erase(lambda x, y: abs(x - cx) <= X(34) and Y(44) <= y <= Y(56))
        c.paint(M(poly([(X(28), Y(48)), (X(45), Y(48)), (X(48), Y(52)), (X(31), Y(52))])), "s")
    # ---- costura entre las dos hojas: solo se ve en la barbilla
    def seam(x, y):
        if abs(x - cx) >= 1:
            return False
        return Y(100) + (4 if angry else 2) <= y <= Y(123)
    c.erase(seam, 0.4)
    # ---- aldaba
    c.erase(ring(cx, Y(76), X(5) - 0.3, X(8) + 0.2))
    c.erase(lambda x, y: abs(x - cx) <= X(2) and Y(64) <= y <= Y(68))
    # ---- remaches
    if big:
        for rx, ry in ((26, 66), (26, 80), (32, 94)):
            c.erase(M(lambda x, y, rx=rx, ry=ry: 0 <= x - X(rx) <= 1 and 0 <= y - Y(ry) <= 2), 0.9)
    # ---- boca / cadena
    my0, my1 = Y(92), Y(100)
    hw = X(22)
    if bow:
        c.erase(lambda x, y: abs(x - cx) <= hw and my0 + 2 <= y <= my0 + 4)
        # la cadena, suelta, cuelga de la comisura
        lx = cx - hw - (2 if big else 1)
        for k in range(5 if big else 3):
            c.paint(lambda x, y, k=k: lx + (k % 2) * 0 <= x <= lx + (2 if big else 1) and my0 + 4 + k * 4 <= y <= my0 + 6 + k * 4, "a")
    else:
        g = 2 if angry else 0
        c.erase(lambda x, y: abs(x - cx) <= hw and my0 - g <= y <= my1 + g)
        if big:
            lw = 4
            n = (2 * hw) // lw
            x0 = cx - n * lw // 2
            for i in range(n):
                yy = my0 + 2 + (2 if i % 2 else 0)
                c.paint(lambda x, y, i=i, yy=yy: x0 + i * lw <= x <= x0 + (i + 1) * lw and yy <= y <= yy + 2, "a")
        else:       # compacto: eslabones de medio caracter, alternados arriba/abajo
            for i in range(-hw + 1, hw - 1, 2):
                yy = my0 + (2 if (i // 2) % 2 else 0) + (my1 - my0 - 4) // 2
                c.paint(lambda x, y, i=i, yy=yy: cx + i <= x <= cx + i + 2 and yy <= y <= yy + 2, "a")
        if angry:   # colmillos de madera
            for fx in (X(40), 2 * cx - X(40)):
                c.paint(poly([(fx - 3, my0 - g), (fx + 3, my0 - g), (fx, my0 + 3.5)]))
    # ---- grieta
    if base == "cracked" or state == "mended":
        pts = [(80, 0), (76, 14), (82, 26), (72, 40), (78, 52), (68, 64), (74, 78), (64, 90), (68, 104), (60, 122)]
        pts = [(a * p, b * p) for a, b in pts]
        op = c.tint if state == "mended" else c.erase     # kintsugi: la grieta se rellena, no se borra
        op(polyline(pts, 2.4), 0.3)
        for a, b in (((72, 40), (88, 47)), ((68, 64), (84, 73)), ((74, 78), (66, 83))):
            op(seg(a[0] * p, a[1] * p, b[0] * p, b[1] * p, 1.8), 0.3)
    return c.render()


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
    out = os.path.join(out, "mask")
    os.makedirs(out, exist_ok=True)
    for st in STATES:
        for cols, suf in ((56, ""), (36, "_40")):
            art, tok = draw(st, cols)
            while art and not art[-1].strip():
                art.pop(); tok.pop()
            while art and not art[0].strip():
                art.pop(0); tok.pop(0)
            open(os.path.join(out, f"mask_{st}{suf}.txt"), "w", encoding="utf-8").write("\n".join(art) + "\n")
            open(os.path.join(out, f"mask_{st}{suf}.map"), "w", encoding="utf-8").write("\n".join(tok) + "\n")


if __name__ == "__main__":
    main()
