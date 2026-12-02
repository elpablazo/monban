# MONBAN — sonidos

Nueve archivos, todos **sintetizados desde cero** (osciladores, ruido y resonadores en Python
puro; ningún sample descargado) y pasados por una misma cadena que los hace sonar a
**cilindro de cera de 1903 grabado con un micrófono de juguete saturado**.

`sox` no está instalado en esta máquina; se usó Python (solo stdlib) para sintetizar y procesar,
y `ffmpeg` para codificar a Ogg Vorbis. Los `.wav` son los maestros (44.1 kHz, mono, 16 bit);
los `.ogg` (`-q:a 5`) son los que usa la app.

## Regenerar

```bash
python3 synth.py                 # todos, junto a este archivo
python3 synth.py /otra/ruta      # en otra carpeta
python3 synth.py . shing taiko   # solo algunos
```

Semillas fijas: el mismo script produce los mismos `.wav` bit a bit. Tarda ~8 s.

## Inventario

| Archivo | Dur. | Pico | RMS | Qué es | Dónde suena |
|---|---|---|---|---|---|
| `shing.ogg` | 1.70 s | −1.2 dB | −13.5 dB | raspado de acero que sube (0.26 s) + anillo inarmónico con batimiento | T-0 (el corte), fin del pánico |
| `taiko.ogg` | 2.00 s | −1.6 dB | −20.1 dB | golpe de tambor grande; el grave lo pone la saturación | T-60 ×1, T-30 ×2, T-10 ×3, cae el bloqueo |
| `drone_loop.ogg` | 10.00 s | −4.2 dB | −12.6 dB | zumbido grave con batimientos lentos y una segunda menor escondida; **loop sin costura** | T-10 → T-0 |
| `gate_open.ogg` | 3.40 s | −1.5 dB | −19.3 dB | rechinido *stick-slip* que sube, cadena, y el tope de la hoja | victoria |
| `defeat.ogg` | 5.20 s | −1.6 dB | −13.6 dB | golpe + campana rota que se hunde casi un semitono mientras se apaga + golpe lejano | derrota |
| `seal.ogg` | 0.55 s | −3.1 dB | −19.3 dB | sello de madera contra papel | veredicto, re-bloqueo |
| `tick_1..3.ogg` | 0.07 s | −6 dB | −25 dB | tecla seca, tres afinaciones | máquina de escribir (alternar al azar) |

Valores medidos con `ffmpeg -af astats` sobre los `.ogg`. Ninguno recorta; ninguno es silencio;
DC ≈ 0. El loop mide exactamente 441 000 muestras al decodificar y la última muestra empata con
la primera (−15480 → −15480), así que se puede repetir sin clic.

Volúmenes relativos de reproducción: `BIBLE.md §8`.

## La cadena «cilindro» — `gramo()` en `synth.py`

Orden (importa: la saturación va **antes** del filtro para que los graves dejen armónicos dentro
de la banda; así el taiko y el zumbido se «oyen graves» aunque la bocina no baje de 100–300 Hz,
y sobreviven a las bocinas de una laptop):

1. **Overdrive asimétrico** — `tanh(drive·x + 0.18) − tanh(0.18)`. El sesgo mete armónicos pares:
   micrófono barato.
2. **Pasa-banda** — dos pasa-altos y dos pasa-bajos Butterworth en cascada (24 dB/oct por lado)
   + un pico resonante («la bocina», Q 2.5).
3. **Wow & flutter** — retardo modulado: 0.3–1.1 Hz (cilindro excéntrico) + 9.5 Hz (motor).
4. **Sample-and-hold ÷4 sin antialias + cuantización** — 11 025 Hz efectivos, 7–8 bits.
   El *aliasing* es parte del timbre.
5. **Surco** — chasquidos de Poisson (~7/s), siseo en 700–3000 Hz y un *tic* por vuelta a 78 rpm
   (cada 0.769 s).
6. **Soft-clip final** `tanh(1.4·x)`, pasa-bajos suave a 5.2 kHz (quita el canto del escalón) y
   normalizado.

### Parámetros por sonido

| Sonido | pasa-altos | pasa-bajos | drive | bits | bocina (Hz · gan.) | wow (Hz · ms) | ruido |
|---|---|---|---|---|---|---|---|
| `shing` | 420 | 3600 | 5.0 | 7 | 2300 · 0.9 | 1.1 · 0.35 | 0.7 |
| `taiko` | 110 | 3000 | 6.5 | 8 | 700 · 0.5 | 0.7 · 0.5 | 0.6 |
| `drone_loop` | 95 | 2600 | 3.2 | 8 | 520 · 0.5 | 0.3 · 1.2 | 0.8 |
| `gate_open` | 180 | 3400 | 4.5 | 8 | 1500 · 0.7 | 0.5 · 0.9 | 0.8 |
| `defeat` | 120 | 3000 | 5.0 | 8 | 900 · 0.5 | 0.4 · 1.6 | 0.9 |
| `seal` | 140 | 3200 | 5.5 | 8 | 800 · 0.4 | — | 0.4 (sin tic) |
| `tick_*` | 500 | 3600 | 4.0 | 7 | — | — | 0 |

El `shing` es el único que respeta casi literal la banda 300–3500 Hz del brief. Los graves
(taiko, zumbido, derrota) bajan el pasa-altos a ~100 Hz: con 300 Hz estrictos se quedaban sin cuerpo.

### Equivalente aproximado en ffmpeg (para experimentar rápido con otro material)

```bash
ffmpeg -i seco.wav -af "\
volume=12dB,asoftclip=type=tanh,\
highpass=f=300:p=2,highpass=f=300:p=2,lowpass=f=3500:p=2,lowpass=f=3500:p=2,\
vibrato=f=0.6:d=0.08,\
acrusher=bits=8:samples=4:mix=1:mode=lin,\
asoftclip=type=tanh,alimiter=limit=0.85" cilindro.wav
```

Y con sox, si algún día se instala:

```bash
sox seco.wav cilindro.wav gain 12 overdrive 20 20 highpass 300 highpass 300 \
    lowpass 3500 lowpass 3500 rate 11025 rate 44100 gain -n -1.5
```

(Ninguno de los dos añade el surco; eso solo lo hace `synth.py`.)

## Recetas de síntesis (resumen; el detalle exacto es el código)

- **shing** — *Raspado:* ruido blanco por dos pasa-bandas cuyo centro barre 1.3→4.6 kHz y
  2.1→6.3 kHz en 0.26 s, modulado por un «grano» que sube de 90 a 590 Hz (el filo brincando en
  la boca de la vaina). *Anillo:* seis parciales inarmónicos (1247, 1863, 2531, 2987, 3329,
  3811 Hz), cada uno duplicado con 3–9 Hz de desafinación (batimiento), caída exponencial
  0.18–0.55 s, afinación que entra 3.5 % abajo. *Remate:* un «tin» a 4170 Hz al soltar la vaina.
- **taiko** — seno con caída de tono 143→58 Hz en 30 ms + modos a ×1.59, ×2.14, ×2.65;
  ataque de ruido filtrado (14 ms) + clic de baqueta + aro de madera a 410 Hz.
- **drone_loop** — ocho senos a 55.0/55.3, 82.5/82.7, 110.2, 164.8, 220.5 y **233.1 Hz**
  (una segunda menor casi inaudible sobre el La: mala espina). Todas las frecuencias y
  modulaciones son múltiplos de 0.1 Hz y el loop dura 10.0 s = 13 vueltas exactas a 78 rpm, así
  que **hasta el tic del surco cierra el ciclo**. Se procesa ×3 y se guarda la vuelta central
  para que los filtros estén en régimen.
- **gate_open** — tren de pulsos con *jitter* que acelera de 14 a 62 Hz (la bisagra agarra y
  suelta) excitando cuatro resonadores (520, 1180, 1960, 2740 Hz) que suben 22 %; tres racimos
  de clics metálicos (la cadena) y un golpe grave al final (la hoja contra la piedra).
- **defeat** — golpe de tambor + campana de ocho parciales (hum, prima, tercera **menor**,
  quinta, nominal…) duplicados con batimiento, cuya afinación se hunde 5.6 % a lo largo de 5 s;
  un segundo golpe a 1.9 s, lejos.
- **seal** — 170 Hz con caída de tono rápida + 395 y 910 Hz, y 6 ms de ruido.
- **tick** — 1.6 ms de ruido por dos resonadores (tres pares de afinación distintos).

## Verificación hecha

No se pudieron escuchar (sin oídos en este proceso). Se validó por medición: duración, pico,
RMS y DC de cada `.ogg`; espectrogramas (`ffmpeg showspectrumpic`) para confirmar el barrido y
el anillo del *shing*, la energía grave del taiko, los pulsos acelerando del portón y la campana
descendente; y continuidad muestra a muestra en la costura del loop. **Lo primero que hay que
hacer al implementar es oírlos** (`pw-play shing.ogg`) y ajustar `drive`/`noise` al gusto: los
números de arriba son un punto de partida razonado, no un veredicto de oído.
