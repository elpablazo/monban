# MONBAN — arte

Todo es **arte de bloques** con cuadrantes Unicode (`▘▝▀▖▌▞▛▗▚▐▜▄▙▟█`), el mismo vocabulario
del logo de Omarchy. Cada `X.txt` va con un `X.map` del mismo tamaño que dice de qué color es
cada celda:

| `.map` | Color |
|---|---|
| `f` | `foreground` |
| `m` | `muted` |
| `a` | `accent` |
| `g` | `yellow` (oro) |
| `s` | bermellón de Monban `#D0331F` |
| `.` | vacío |

Verlo a color, con el tema activo: `python3 ../demo.py galeria`

## Inventario

| Carpeta | Archivos | Tamaño (col × ren) |
|---|---|---|
| `mask/` | `mask_{calm,watching,angry,cracked,mended,respect,close}` | 56 × 30 |
| | los mismos con `_40` | 36 × 20 |
| `cut/` | `cut_00…13` — el tajo de T-0 con `斬` | 80 × 24 |
| | `cut40_00…07` — solo la hoja; el `斬` es el carácter real | 40 × 12 |
| `gate/` | `gate_{closed,open_1…4}` | 72 × 26 |
| | `gate40_{closed,open_1…4}` | 40 × 15 |
| `kanji/` | `kanji_{zan 斬, hai 敗, kai 開, kannuki 閂, mon 門, modae 悶}` | ≤ 36 × 20 |
| `title/` | `title_{ya_valio,no_pasas,pasale,te_rajaste,monban}` y `…_cut` (rebanado) | ≤ 95 × 8 |
| | `…_40` (compactos, sin corte: a 4 renglones el corte los vuelve ilegibles) | ≤ 47 × 5 |
| `bar_glyphs.txt` | glifos de la barra y respaldos | — |

Cuándo se usa cada uno: `../screens.md` y `../BIBLE.md §7`.

## La máscara

La cara es una puerta: **dintel** (cejas), **mirilla** (ojos), **aldaba** (nariz), **cadena** (boca).
El portón de `gate/` es la misma figura en grande, con la misma cadena.

- `calm` — mirilla cerrada. No te está viendo.
- `watching` — dos rendijas de bermellón.
- `angry` — el dintel se clava al centro, ojos rasgados, colmillos de madera.
- `cracked` — `angry` con la grieta de una noche rota.
- `mended` — `watching` con la grieta rellena de oro (kintsugi).
- `respect` — dintel inclinado, ojos cerrados, cadena suelta colgando.
- `close` — acercamiento al ojo derecho con la grieta cruzándolo.

## Regenerar

Nada está dibujado a mano: todo sale de geometría en `tools/` (solo stdlib de Python; `ffmpeg`
para rasterizar los kanji y los títulos desde Noto CJK).

```bash
python3 tools/gen_mask.py            # mask/
python3 tools/gen_art.py             # kanji/ title/ cut/ gate/
python3 tools/gen_art.py . titles    # solo una parte: kanji | titles | cut | gate
python3 tools/preview.py /tmp/x.png mask/mask_angry.txt gate/gate_closed.txt   # PNG lado a lado
```

Para cambiar la máscara se edita la geometría en `gen_mask.py` (retícula de 112 × 124 unidades;
todo se ajusta a cuadrantes exactos para que no salga ruido en los bordes).
