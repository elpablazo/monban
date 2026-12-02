"""Rasterizador minimo para arte de bloques (solo stdlib).

Espacio de dibujo: unidades cuadradas. Una celda de terminal mide 2 x 4 unidades
(ancho x alto) y se parte en 4 cuadrantes de 1 x 2. Cada cuadrante se muestrea 2x4.
Cada celda guarda ademas una capa (token de color) -> archivo .map paralelo.
"""
QUAD = " ▘▝▀▖▌▞▛▗▚▐▜▄▙▟█"  # bit0=arriba-izq, bit1=arriba-der, bit2=abajo-izq, bit3=abajo-der
PRIO = "fmags"            # prioridad creciente al decidir la capa de una celda


class Canvas:
    def __init__(self, cols, rows, scale=1.0, ox=0.0, oy=0.0):
        """scale: unidades de diseno por unidad de pantalla; (ox, oy): origen del encuadre."""
        self.cols, self.rows, self.scale, self.ox, self.oy = cols, rows, scale, ox, oy
        self.w, self.h = cols * 2, rows * 2
        self.cov = [[0.0] * self.w for _ in range(self.h)]
        self.lay = [[" "] * self.w for _ in range(self.h)]
        self.text = {}

    def _samples(self, i, j):
        s = self.scale
        for a in (0.25, 0.75):
            for b in (0.125, 0.375, 0.625, 0.875):
                yield self.ox + (i + a) * s, self.oy + (j + b) * 2 * s

    def paint(self, fn, layer="f"):
        for j in range(self.h):
            for i in range(self.w):
                c = sum(1 for x, y in self._samples(i, j) if fn(x, y)) / 8
                if c >= 0.5:
                    self.cov[j][i], self.lay[j][i] = 1.0, layer

    def erase(self, fn, thr=0.5):
        for j in range(self.h):
            for i in range(self.w):
                c = sum(1 for x, y in self._samples(i, j) if fn(x, y)) / 8
                if c >= thr:
                    self.cov[j][i], self.lay[j][i] = 0.0, " "

    def tint(self, fn, thr=0.5, layer="g"):
        """Cambia la capa (color) solo donde ya hay tinta."""
        for j in range(self.h):
            for i in range(self.w):
                if self.cov[j][i] and self.lay[j][i] != "s":
                    c = sum(1 for x, y in self._samples(i, j) if fn(x, y)) / 8
                    if c >= thr:
                        self.lay[j][i] = layer

    def put(self, col, row, s, layer="f"):
        for k, ch in enumerate(s):
            if ch != "\0" and 0 <= col + k < self.cols and 0 <= row < self.rows:
                self.text[(col + k, row)] = (ch, layer)

    def render(self):
        art, tok = [], []
        for r in range(self.rows):
            la, lt = [], []
            for c in range(self.cols):
                if (c, r) in self.text:
                    ch, l = self.text[(c, r)]
                    la.append(ch)
                    lt.append(l if ch != " " else ".")
                    continue
                bits, best = 0, " "
                for k, (dx, dy) in enumerate(((0, 0), (1, 0), (0, 1), (1, 1))):
                    if self.cov[2 * r + dy][2 * c + dx]:
                        bits |= 1 << k
                        l = self.lay[2 * r + dy][2 * c + dx]
                        if best == " " or PRIO.index(l) > PRIO.index(best):
                            best = l
                la.append(QUAD[bits])
                lt.append(best if bits else ".")
            art.append("".join(la).rstrip())
            tok.append("".join(lt).rstrip("."))
        return art, tok


# ------------------------------------------------------------- figuras
def rect(x0, y0, x1, y1):
    return lambda x, y: x0 <= x <= x1 and y0 <= y <= y1


def poly(pts):
    n = len(pts)

    def f(x, y):
        inside = False
        for k in range(n):
            (xa, ya), (xb, yb) = pts[k], pts[(k + 1) % n]
            if (ya > y) != (yb > y) and x < (xb - xa) * (y - ya) / (yb - ya) + xa:
                inside = not inside
        return inside
    return f


def ellipse(cx, cy, rx, ry):
    return lambda x, y: ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1


def ring(cx, cy, r0, r1):
    return lambda x, y: r0 * r0 <= (x - cx) ** 2 + (y - cy) ** 2 <= r1 * r1


def seg(xa, ya, xb, yb, th):
    dx, dy = xb - xa, yb - ya
    L2 = dx * dx + dy * dy or 1e-9

    def f(x, y):
        t = max(0.0, min(1.0, ((x - xa) * dx + (y - ya) * dy) / L2))
        px, py = xa + t * dx - x, ya + t * dy - y
        return px * px + py * py <= th * th / 4
    return f


def polyline(pts, th):
    segs = [seg(*a, *b, th) for a, b in zip(pts, pts[1:])]
    return lambda x, y: any(s(x, y) for s in segs)


def union(*fs):
    return lambda x, y: any(f(x, y) for f in fs)


def mirror(f, cx=50.0):
    return lambda x, y: f(x, y) or f(2 * cx - x, y)
