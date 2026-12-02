#!/usr/bin/env python3
"""MONBAN - sintesis de sonidos originales. Solo stdlib de Python + ffmpeg para codificar.

Uso:  python3 synth.py [directorio_salida]      (por defecto: junto a este archivo)

Todo se genera desde cero (osciladores, ruido, resonadores) con semilla fija, y luego
pasa por `gramo()`: la cadena "cilindro de cera / microfono de juguete saturado".
No hay samples descargados. Mismo script -> mismos archivos, bit a bit (antes de ogg).
"""
import math, os, random, struct, subprocess, sys, wave

SR = 44100
TAU = 2 * math.pi


# ---------------------------------------------------------------- utilidades
class Biquad:
    """Biquad RBJ. kind: lp | hp | bp (ganancia de pico 0 dB)."""

    def __init__(self, kind, f, q=0.7071):
        self.kind, self.z1, self.z2 = kind, 0.0, 0.0
        self.set(f, q)

    def set(self, f, q=0.7071):
        w = TAU * min(f, SR * 0.45) / SR
        c, s = math.cos(w), math.sin(w)
        a = s / (2 * q)
        if self.kind == "lp":
            b0, b1, b2 = (1 - c) / 2, 1 - c, (1 - c) / 2
        elif self.kind == "hp":
            b0, b1, b2 = (1 + c) / 2, -(1 + c), (1 + c) / 2
        else:
            b0, b1, b2 = a, 0.0, -a
        a0 = 1 + a
        self.b0, self.b1, self.b2 = b0 / a0, b1 / a0, b2 / a0
        self.a1, self.a2 = (-2 * c) / a0, (1 - a) / a0

    def tick(self, x):
        y = self.b0 * x + self.z1
        self.z1 = self.b1 * x - self.a1 * y + self.z2
        self.z2 = self.b2 * x - self.a2 * y
        return y

    def run(self, xs):
        t = self.tick
        return [t(x) for x in xs]


def zeros(sec):
    return [0.0] * int(sec * SR)


def peak(x):
    return max(1e-12, max(abs(v) for v in x))


def norm(x, level=1.0):
    p = peak(x)
    return [v * level / p for v in x]


def mix_into(dst, src, at=0.0, gain=1.0, wrap=False):
    o = int(at * SR)
    n = len(dst)
    for i, v in enumerate(src):
        j = o + i
        if j >= n:
            if not wrap:
                break
            j %= n
        dst[j] += v * gain


def fade(x, fin=0.003, fout=0.02):
    a, b = int(fin * SR), int(fout * SR)
    n = len(x)
    for i in range(min(a, n)):
        x[i] *= i / a
    for i in range(min(b, n)):
        x[n - 1 - i] *= i / b
    return x


def partial(freq, amp, tau, dur, bend=0.0, bend_tau=0.03, phase=0.0, attack=0.002):
    """Senoide con caida exponencial y un 'bend' de afinacion al inicio."""
    out, ph = [], phase
    for i in range(int(dur * SR)):
        t = i / SR
        f = freq * (1 + bend * math.exp(-t / bend_tau))
        ph += TAU * f / SR
        a = amp * math.exp(-t / tau) * min(1.0, t / attack)
        out.append(a * math.sin(ph))
    return out


# ------------------------------------------------- la cadena del cilindro
def crackle(sec, rng, rate=7.0, level=0.10, hiss=0.012, rev=60 / 78.0, rev_level=0.05, loop=False):
    """Chasquidos de surco (Poisson), siseo, y un 'tic' por revolucion a 78 rpm."""
    n = int(sec * SR)
    out = [0.0] * n
    # siseo: ruido en la banda de la bocina
    hp, lp = Biquad("hp", 700), Biquad("lp", 3000)
    hs = [lp.tick(hp.tick(rng.uniform(-1, 1))) for _ in range(n + SR // 2)]
    if loop:  # crossfade de medio segundo para que el siseo no tenga costura
        k = SR // 2
        for i in range(k):
            w = i / k
            hs[i] = hs[i] * w + hs[n + i] * (1 - w)
    for i in range(n):
        out[i] += hs[i] * hiss
    # chasquidos
    t = 0.0
    while True:
        t += rng.expovariate(rate)
        if t >= sec:
            break
        a = level * rng.choice([1, 1, 1, 0.6, 0.6, 0.3, 1.8]) * rng.choice([-1, 1])
        ln = rng.randint(18, 70)
        bq = Biquad("bp", rng.uniform(1200, 3200), 1.2)
        pop = [bq.tick((rng.uniform(-1, 1) if k < 6 else 0.0)) * a * 4 for k in range(ln)]
        mix_into(out, pop, t, wrap=loop)
    # el golpe de cada vuelta del cilindro
    if rev:
        t = rev * 0.37
        while t < sec:
            bq = Biquad("bp", 900, 2.0)
            th = [bq.tick(1.0 if k == 0 else 0.0) * rev_level * 6 for k in range(260)]
            mix_into(out, th, t, wrap=loop)
            t += rev
    return out


def gramo(x, rng, hp=300, lp=3500, drive=4.0, div=4, bits=8, horn=1800, horn_gain=0.6,
          wow_hz=0.6, wow_ms=0.7, flutter_ms=0.08, noise=1.0, rev=60 / 78.0, loop=False, out_peak=0.84):
    """Microfono de juguete saturado / cilindro de 1900.

    1. overdrive asimetrico (tanh con bias)  -> armonicos pares e impares
    2. pasa-banda hp..lp (24 dB/oct por lado) + resonancia de bocina
    3. wow & flutter (retardo modulado)
    4. sample-and-hold a SR/div sin antialias + cuantizacion a `bits`
    5. chasquidos + siseo + tic de 78 rpm
    6. soft-clip final y normalizado
    Con loop=True se procesa el material x3 y se devuelve la vuelta central
    (los filtros ya estan en regimen: el loop no tiene costura).
    """
    n0 = len(x)
    if loop:
        x = x * 3
    x = norm(x)
    bias = 0.18
    y = [math.tanh(drive * v + bias) - math.tanh(bias) for v in x]
    for f in (Biquad("hp", hp), Biquad("hp", hp), Biquad("lp", lp), Biquad("lp", lp)):
        y = f.run(y)
    if horn:
        h = Biquad("bp", horn, 2.5)
        y = [v + horn_gain * h.tick(v) for v in y]
    # wow & flutter
    if wow_ms or flutter_ms:
        base = (wow_ms + flutter_ms + 0.2) * SR / 1000
        dw, df = wow_ms * SR / 1000, flutter_ms * SR / 1000
        z, n = [], len(y)
        for i in range(n):
            t = i / SR
            d = base + dw * math.sin(TAU * wow_hz * t) + df * math.sin(TAU * 9.5 * t)
            p = i - d
            if p < 0:
                z.append(0.0)
                continue
            k = int(p)
            fr = p - k
            z.append(y[k] * (1 - fr) + y[min(k + 1, n - 1)] * fr)
        y = z
    # reduccion de frecuencia de muestreo y de bits
    y = norm(y, 0.9)
    q = 2 ** (bits - 1)
    held, z = 0.0, []
    for i, v in enumerate(y):
        if i % div == 0:
            held = round(v * q) / q
        z.append(held)
    y = z
    if loop:
        y = y[n0:2 * n0]
    if noise:
        ck = crackle(len(y) / SR, rng, level=0.10 * noise, hiss=0.012 * noise,
                     rev=rev, rev_level=0.05 * noise, loop=loop)
        y = [a + b for a, b in zip(y, ck)]
    y = [math.tanh(1.4 * v) for v in y]
    sm = Biquad("lp", 5200)  # la bocina no devuelve los cantos del escalon
    y = sm.run(y * 2)[len(y):] if loop else sm.run(y)
    return norm(y, out_peak)


# ------------------------------------------------------------------ sonidos
def shing(rng):
    """Desenvaine: raspado de acero que sube + anillo inarmonico que tiembla."""
    dur = 1.7
    out = zeros(dur)
    # raspado: ruido por un pasa-banda cuyo centro barre 1.3k -> 4.6k
    n = int(0.26 * SR)
    b1, b2 = Biquad("bp", 1300, 6), Biquad("bp", 2100, 9)
    scr = []
    for i in range(n):
        u = i / n
        if i % 32 == 0:
            b1.set(1300 + 3300 * u ** 1.6, 6)
            b2.set(2100 + 4200 * u ** 1.4, 9)
        v = rng.uniform(-1, 1)
        e = (u ** 0.6) * (1.0 if u < 0.86 else (1 - u) / 0.14)
        # granos: el filo brinca sobre la boca de la vaina
        g = 0.55 + 0.45 * math.sin(TAU * (90 + 500 * u) * i / SR) ** 2
        scr.append((b1.tick(v) + 0.7 * b2.tick(v)) * e * g)
    mix_into(out, norm(scr), 0.0, 0.9)
    # anillo: parciales inarmonicos en pares desafinados (batimiento)
    ring = [(1247, 1.00, 0.55), (1863, 0.80, 0.42), (2531, 0.75, 0.36),
            (2987, 0.55, 0.30), (3329, 0.60, 0.26), (3811, 0.35, 0.18)]
    for f, a, tau in ring:
        for det, g in ((0.0, 1.0), (rng.uniform(3, 9), 0.7)):
            mix_into(out, partial(f + det, a * g * 0.16, tau, dur - 0.2, bend=-0.035,
                                  bend_tau=0.05, phase=rng.uniform(0, TAU)), 0.2)
    # el 'tin' del final de la vaina
    mix_into(out, partial(4170, 0.25, 0.05, 0.3, phase=1.0), 0.235)
    return gramo(fade(out, 0.002, 0.12), rng, hp=420, lp=3600, drive=5.0, div=4, bits=7,
                 horn=2300, horn_gain=0.9, wow_hz=1.1, wow_ms=0.35, noise=0.7)


def taiko(rng):
    """Golpe de tambor grande. El grave lo pone la saturacion (fundamental fantasma)."""
    dur = 2.0
    out = zeros(dur)
    ph = 0.0
    body = []
    for i in range(int(dur * SR)):
        t = i / SR
        f = 58 + 85 * math.exp(-t / 0.03)
        ph += TAU * f / SR
        body.append(math.sin(ph) * math.exp(-t / 0.42)
                    + 0.45 * math.sin(1.59 * ph) * math.exp(-t / 0.22)
                    + 0.28 * math.sin(2.14 * ph + 1) * math.exp(-t / 0.13)
                    + 0.18 * math.sin(2.65 * ph + 2) * math.exp(-t / 0.09))
    mix_into(out, body, 0, 1.0)
    lp, bp = Biquad("lp", 1300), Biquad("bp", 2400, 2)
    att = [lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.014 * SR)) * 1.2
           + bp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.004 * SR)) * 1.5
           for i in range(int(0.12 * SR))]
    mix_into(out, att, 0, 1.0)
    # aro de madera
    mix_into(out, partial(410, 0.2, 0.05, 0.3), 0.0)
    return gramo(fade(out, 0.0005, 0.2), rng, hp=110, lp=3000, drive=6.5, div=4, bits=8,
                 horn=700, horn_gain=0.5, wow_hz=0.7, wow_ms=0.5, noise=0.6)


DRONE_LEN = 10.0  # = 13 vueltas a 78 rpm: el tic del surco tambien cierra el loop


def drone(rng):
    """Zumbido grave en loop perfecto. Todas las frecuencias son multiplos de 0.1 Hz."""
    n = int(DRONE_LEN * SR)
    parts = [(55.0, 1.00), (55.3, 0.80), (82.5, 0.50), (82.7, 0.35), (110.2, 0.40),
             (164.8, 0.22), (220.5, 0.12), (233.1, 0.07)]  # el ultimo: segunda menor, mala espina
    out = []
    for i in range(n):
        t = i / SR
        am = 0.80 + 0.20 * math.sin(TAU * 0.1 * t - 1.2)
        v = sum(a * math.sin(TAU * f * t + k) for k, (f, a) in enumerate(parts))
        out.append(v * am)
    out = norm(out)
    # respiracion: ruido angosto con crossfade para cerrar el loop
    k = SR
    bq = Biquad("bp", 430, 5)
    br = [bq.tick(rng.uniform(-1, 1)) for _ in range(n + k)]
    for i in range(k):
        w = i / k
        br[i] = br[i] * w + br[n + i] * (1 - w)
    br = norm(br[:n], 0.16)
    out = [a + b * (0.5 + 0.5 * math.sin(TAU * 0.2 * i / SR)) for i, (a, b) in enumerate(zip(out, br))]
    return gramo(out, rng, hp=95, lp=2600, drive=3.2, div=4, bits=8, horn=520, horn_gain=0.5,
                 wow_hz=0.3, wow_ms=1.2, flutter_ms=0.05, noise=0.8, loop=True, out_peak=0.6)


def gate(rng):
    """Porton: rechinido stick-slip que sube, cadena, y el tope de madera."""
    dur = 3.4
    out = zeros(dur)
    res = [Biquad("bp", 520, 9), Biquad("bp", 1180, 12), Biquad("bp", 1960, 14), Biquad("bp", 2740, 10)]
    gains = [1.0, 0.8, 0.6, 0.35]
    n = int(2.3 * SR)
    ph, cre = 0.0, []
    for i in range(n):
        u = i / n
        # la bisagra agarra y suelta: tren de pulsos con jitter, 14 -> 62 Hz, con un titubeo
        rate = 14 + 48 * u ** 1.8 + 6 * math.sin(TAU * 1.3 * u * 2.3)
        ph += rate / SR * (1 + 0.25 * rng.uniform(-1, 1))
        imp = 0.0
        if ph >= 1.0:
            ph -= 1.0
            imp = rng.uniform(0.6, 1.0)
        if i % 64 == 0:
            for r, f0 in zip(res, (520, 1180, 1960, 2740)):
                r.set(f0 * (1 + 0.22 * u), r is res[0] and 9 or 12)
        e = min(1.0, u / 0.05) * (1.0 if u < 0.9 else (1 - u) / 0.1)
        cre.append(sum(g * r.tick(imp) for g, r in zip(gains, res)) * e)
    mix_into(out, norm(cre), 0.05, 0.8)
    # cadena: racimos de clics metalicos
    for t0, cnt in ((0.0, 5), (1.15, 4), (2.42, 9)):
        t = t0
        for _ in range(cnt):
            t += rng.uniform(0.018, 0.07)
            f = rng.uniform(2300, 3900)
            mix_into(out, partial(f, rng.uniform(0.15, 0.4), 0.012, 0.08, phase=rng.uniform(0, TAU)), t)
            mix_into(out, partial(f * 1.47, 0.12, 0.008, 0.05), t)
    # tope: la hoja pega en la piedra
    ph, th = 0.0, []
    for i in range(int(0.9 * SR)):
        t = i / SR
        ph += TAU * (70 + 60 * math.exp(-t / 0.02)) / SR
        th.append(math.sin(ph) * math.exp(-t / 0.2) + 0.5 * math.sin(2.3 * ph) * math.exp(-t / 0.08))
    lp = Biquad("lp", 900)
    for i in range(int(0.05 * SR)):
        th[i] += lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.01 * SR)) * 1.5
    mix_into(out, th, 2.42, 1.3)
    return gramo(fade(out, 0.002, 0.15), rng, hp=180, lp=3400, drive=4.5, div=4, bits=8,
                 horn=1500, horn_gain=0.7, wow_hz=0.5, wow_ms=0.9, noise=0.8)


def defeat(rng):
    """Derrota: golpe, y una campana rota que baja medio tono mientras se apaga."""
    dur = 5.2
    out = zeros(dur)
    # golpe
    ph = 0.0
    hit = []
    for i in range(int(1.6 * SR)):
        t = i / SR
        ph += TAU * (52 + 90 * math.exp(-t / 0.035)) / SR
        hit.append(math.sin(ph) * math.exp(-t / 0.5) + 0.4 * math.sin(1.59 * ph) * math.exp(-t / 0.25))
    lp = Biquad("lp", 1500)
    for i in range(int(0.08 * SR)):
        hit[i] += lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.012 * SR)) * 1.3
    mix_into(out, hit, 0.0, 1.0)
    # campana: parciales de campana (hum, prima, tercera menor, quinta, nominal) que se hunden
    base = 146.8
    bell = [(0.5, 0.55, 3.2), (1.0, 1.0, 2.6), (1.19, 0.75, 2.1), (1.5, 0.45, 1.6),
            (2.0, 0.6, 1.3), (2.51, 0.3, 0.9), (3.01, 0.22, 0.7), (4.1, 0.15, 0.45)]
    n = int((dur - 0.06) * SR)
    acc = [0.0] * n
    for r, a, tau in bell:
        for det in (0.0, rng.uniform(0.6, 1.9)):
            ph = rng.uniform(0, TAU)
            for i in range(n):
                t = i / SR
                sink = 1 - 0.056 * (t / dur) ** 1.5      # se hunde casi un semitono
                ph += TAU * (base * r + det) * sink / SR
                acc[i] += a * math.exp(-t / tau) * math.sin(ph) * min(1.0, t / 0.004)
    mix_into(out, norm(acc), 0.06, 0.8)
    # segundo golpe, lejos
    mix_into(out, hit, 1.9, 0.35)
    return gramo(fade(out, 0.0005, 0.9), rng, hp=120, lp=3000, drive=5.0, div=4, bits=8,
                 horn=900, horn_gain=0.5, wow_hz=0.4, wow_ms=1.6, flutter_ms=0.12, noise=0.9)


def tick(rng, f1, f2):
    """Tecla: un clic seco con dos resonancias. Sin ruido de surco (es muy corto)."""
    n = int(0.07 * SR)
    b1, b2 = Biquad("bp", f1, 4), Biquad("bp", f2, 6)
    out = []
    for i in range(n):
        v = rng.uniform(-1, 1) * math.exp(-i / (0.0016 * SR))
        out.append(b1.tick(v) + 0.6 * b2.tick(v) + 0.4 * v * math.exp(-i / (0.0005 * SR)))
    return gramo(fade(out, 0.0002, 0.02), rng, hp=500, lp=3600, drive=4.0, div=4, bits=7,
                 horn=0, wow_ms=0, flutter_ms=0, noise=0, out_peak=0.5)


def seal(rng):
    """Sello (hanko): golpe sordo de madera contra papel sobre mesa."""
    dur = 0.55
    out = zeros(dur)
    mix_into(out, partial(170, 1.0, 0.045, 0.4, bend=0.8, bend_tau=0.012), 0)
    mix_into(out, partial(395, 0.5, 0.03, 0.3), 0)
    mix_into(out, partial(910, 0.25, 0.018, 0.2), 0)
    lp = Biquad("lp", 2200)
    mix_into(out, [lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.006 * SR)) for i in range(int(0.06 * SR))], 0, 0.9)
    return gramo(fade(out, 0.0003, 0.08), rng, hp=140, lp=3200, drive=5.5, div=4, bits=8,
                 horn=800, horn_gain=0.4, wow_ms=0, flutter_ms=0, noise=0.4, rev=0, out_peak=0.7)


def glass(rng, size=1.0):
    """Cristal que revienta: golpe, nube de esquirlas inarmonicas y pedazos que caen."""
    dur = 1.6 * size
    out = zeros(dur)
    # el golpe
    lp = Biquad("lp", 1400)
    mix_into(out, [lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.004 * SR)) for i in range(int(0.05 * SR))], 0, 1.0)
    mix_into(out, partial(95, 0.8, 0.06, 0.3, bend=0.5, bend_tau=0.01), 0)
    # el estallido: muchas esquirlas en los primeros 80 ms
    for _ in range(int(70 * size)):
        f = rng.uniform(2200, 9000)
        at = abs(rng.gauss(0, 0.03))
        mix_into(out, partial(f, rng.uniform(0.05, 0.22), rng.uniform(0.01, 0.06), 0.25, phase=rng.uniform(0, TAU)), at)
    hp = Biquad("hp", 2500)
    mix_into(out, [hp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.03 * SR)) for i in range(int(0.25 * SR))], 0.002, 0.6)
    # pedazos que caen y rebotan
    for _ in range(int(16 * size)):
        at = 0.12 + rng.expovariate(4.0)
        if at > dur - 0.2:
            continue
        for f in (rng.uniform(3000, 7500), rng.uniform(4000, 8500)):
            mix_into(out, partial(f, rng.uniform(0.03, 0.12), rng.uniform(0.008, 0.03), 0.12, phase=rng.uniform(0, TAU)), at)
    return gramo(fade(out, 0.0005, 0.2), rng, hp=160, lp=7000, drive=2.5, div=2, bits=9,
                 horn=3200, horn_gain=0.4, wow_ms=0.2, flutter_ms=0.04, noise=0.4, out_peak=0.8)


def crack(rng, low):
    """Una letra que cuesta: el cristal se raja (chasquido seco) sobre un golpe hondo."""
    dur = 0.6
    out = zeros(dur)
    mix_into(out, partial(low, 1.0, 0.11, 0.5, bend=0.4, bend_tau=0.02), 0)
    mix_into(out, partial(low * 2.02, 0.3, 0.06, 0.3), 0)
    # la raja: rafaga de micro chasquidos que se alejan
    t = 0.0
    for k in range(rng.randint(5, 9)):
        n = int(0.004 * SR)
        bp = Biquad("bp", rng.uniform(2500, 6000), 3)
        mix_into(out, [bp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.0007 * SR)) for i in range(n)], t, 0.9 * (0.75 ** k))
        t += rng.uniform(0.006, 0.03)
    mix_into(out, partial(rng.uniform(5200, 6800), 0.08, 0.05, 0.2, phase=1.0), t)
    return gramo(fade(out, 0.0003, 0.1), rng, hp=60, lp=6500, drive=3.0, div=2, bits=9,
                 horn=0, wow_ms=0, flutter_ms=0, noise=0.2, out_peak=0.75)


def heart(rng):
    """Latido: lub-dub, hondo, sin brillo."""
    out = zeros(0.7)
    for at, f, a in ((0.0, 52, 1.0), (0.2, 64, 0.7)):
        mix_into(out, partial(f, a, 0.07, 0.35, bend=0.6, bend_tau=0.015), at)
        lp = Biquad("lp", 180)
        mix_into(out, [lp.tick(rng.uniform(-1, 1)) * math.exp(-i / (0.01 * SR)) for i in range(int(0.05 * SR))], at, 0.6 * a)
    return gramo(fade(out, 0.001, 0.1), rng, hp=35, lp=900, drive=2.5, div=4, bits=9,
                 horn=0, wow_ms=0, flutter_ms=0, noise=0.15, out_peak=0.9)


SOUNDS = [  # (nombre, funcion, semilla)
    ("glass_1", lambda r: glass(r, 1.0), 0x61A1),
    ("glass_2", lambda r: glass(r, 1.2), 0x61A2),
    ("glass_3", lambda r: glass(r, 0.8), 0x61A3),
    ("glass_big", lambda r: glass(r, 2.2), 0x61A4),
    ("crack_1", lambda r: crack(r, 70), 0xC1),
    ("crack_2", lambda r: crack(r, 62), 0xC2),
    ("crack_3", lambda r: crack(r, 78), 0xC3),
    ("crack_4", lambda r: crack(r, 55), 0xC4),
    ("heart", heart, 0x4EA7),
    ("shing", shing, 0x5A4E),          # 斬
    ("taiko", taiko, 0x9580),          # 門
    ("drone_loop", drone, 0x756A),     # 番
    ("gate_open", gate, 0x8A31),       # 許
    ("defeat", defeat, 0x6557),        # 敗
    ("seal", seal, 0x5370),            # 印
    ("tick_1", lambda r: tick(r, 1850, 3100), 1),
    ("tick_2", lambda r: tick(r, 2150, 2750), 2),
    ("tick_3", lambda r: tick(r, 1600, 3350), 3),
]


def write_wav(path, x):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in x))


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    only = sys.argv[2:]
    os.makedirs(out, exist_ok=True)
    for name, fn, seed in SOUNDS:
        if only and name not in only:
            continue
        x = fn(random.Random(seed))
        wav = os.path.join(out, name + ".wav")
        write_wav(wav, x)
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", wav,
                        "-c:a", "libvorbis", "-q:a", "5", os.path.join(out, name + ".ogg")], check=True)
        print(f"{name:12s} {len(x) / SR:6.3f}s  pico {peak(x):.2f}")


if __name__ == "__main__":
    main()
