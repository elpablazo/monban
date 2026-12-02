# MONBAN — pantallas

Especificación exacta de cada superficie: maqueta, contenido, colores y tiempos.
Voz y reglas del personaje: `BIBLE.md`. Textos: `lines.json`. Arte: `ascii/`. Sonido: `sounds/`.

---

## 0. Convenciones

**Colores.** Siempre tokens del tema activo (`~/.local/state/omarchy/current/theme/colors.toml`),
más el bermellón fijo de Monban. Releer el tema al cambiar (`omarchy hook … theme-set`).

| Sigla | Token | Capa en `.map` |
|---|---|---|
| `fg` | `foreground` | `f` |
| `mut` | `muted` | `m` |
| `acc` | `accent` | `a` |
| `oro` | `yellow` → si falta, `accent` | `g` |
| `朱` | `#D0331F` fijo (claro: `#B3200F`; atenuado: `#7A1E12`) | `s` |
| `bg` | `background` | — |
| `bg--` | `darker_background` | — |
| `tú` | `dark_foreground` | — |

**Arte.** Cada `ascii/**/X.txt` tiene un `X.map` del mismo tamaño: un carácter por celda con la
capa de color (`.` = vacío). Tamaños: grande (56–95 col) y compacto (`_40`, ≤ 47 col).
En Quickshell, pintar el arte en un `Canvas` (un rectángulo por cuadrante; ver
`ascii/tools/preview.py`) para que no se abran rendijas entre renglones. En terminal, imprimir tal cual.

**Kanji.** Ocupan 2 celdas en terminal. En GUI: `Noto Sans CJK JP` (barra, sellos) y
`Noto Serif CJK JP Black` (grandes).

**Tiempos.** `+N` = milisegundos desde el inicio de la secuencia. «seco» = aparece en 0 ms.
Si el usuario desactivó animaciones en Omarchy, toda secuencia se reduce a su último cuadro
(el sonido se conserva).

**Máquina de escribir** (todo texto de Monban, en todas las pantallas):

| Parámetro | Valor |
|---|---|
| velocidad base | 28 ms/carácter, ±8 ms al azar |
| después de `,` | +120 ms |
| después de `.` `:` `?` | +320 ms |
| después de `…` | +500 ms |
| **antes de la primera cifra de minutos** | **+450 ms** (se lo piensa antes de soltar el número) |
| cursor | `▌` fijo mientras escribe; al terminar parpadea 2 veces (500 ms) y desaparece |
| sonido | `tick_1..3` al azar cada 2–3 caracteres, nunca en espacios, −18 dB |
| saltar | cualquier tecla completa la línea al instante (no la descarta) |

Lo que escribe el usuario **no** se anima.

---

## 1. Una noche, minuto a minuto

Ejemplo con corte a las 23:50 (modo transición).

| Momento | Sistema | Barra | Notificación | Sonido | Máscara |
|---|---|---|---|---|---|
| día | nada | **sin glifo** (Monban no existe de día) | — | — | — |
| **T-60** 22:50 | luz nocturna 4000 K (rampa 60 s) | aparece `門` en `fg` | `escalation.t60` | `taiko` ×1 | `calm` |
| **T-30** 23:20 | escala de grises (rampa 8 s) | `門 30` | `escalation.t30` | `taiko` ×2 | `watching` |
| **T-10** 23:40 | luz 3000 K | `閃 9:59` en `朱`, cuenta m:ss | `escalation.t10` (crítica) | `taiko` ×3 → `drone_loop` | `watching` |
| **T-1** 23:49 | — | `閃 0:59` parpadea 1 Hz | `escalation.t1` (crítica) | zumbido a −12 dB | `watching` |
| **T-0** 23:50 | **el corte** (§5) → bloqueo (§6) | `閂` | — | silencio 180 ms → `shing` → `taiko` | `watching` |
| desbloqueo | 2:00 de gracia | `閂 1:59` en `朱` | — | — | — |
| re-bloqueo | bloqueo | `閂` | — | `seal` | `angry` desde el 3.º |
| extensión | corre el reloj nuevo; **el gris se queda** | `間 +12` → cuenta atrás | — | — | — |

La escala de grises y la luz cálida no se quitan con una extensión: el tiempo prestado se ve gris.
Las etapas T-10/T-1/T-0 se rearman contra el nuevo corte.

---

## 2. Notificaciones

`notify-send -a Monban -u <urgencia> -t <ms> "<título>" "<cuerpo>"`. Texto de `lines.json → escalation`.

| Etapa | Urgencia | Duración | Borde | Ejemplo (título / cuerpo) |
|---|---|---|---|---|
| T-60 | normal | 9 s | tema | **Falta una hora** / Bajé la luz. De nada. |
| T-30 | normal | 9 s | tema | **Media hora** / Me llevé el color. Te lo regreso mañana. |
| T-10 | crítica | 12 s | `朱` | **Diez minutos** / Guarda. |
| T-1 | crítica | hasta T-0 | `朱` | **Uno** / Suelta el teclado. |
| hito de racha | normal | 12 s | `oro` | **Siete noches** / Te voy a decir algo y no lo voy a repetir: bien. |
| transición | normal | 9 s | tema | **Hoy cierro a las 23:20** / Cumpliste. Te adelanto media hora. |
| deriva | normal | 12 s | tema | **Te estás recorriendo** / 14 minutos en promedio. Yo cuento todo. |

- El nombre de la app es `Monban`; sin icono de imagen: el título lleva delante el glifo de estado
  (`門 Falta una hora`).
- Las de transición, racha y deriva **no** salen por la mañana (el usuario no usa la PC temprano):
  se entregan junto con la de T-60 de esa noche, 4 s después, o se leen en el tooltip.
- Clic en cualquier notificación = abrir negociación.
- Una notificación por etapa. Si la negociación está abierta, la etapa se dice dentro de la ventana
  y no se emite notificación.

---

## 3. Módulo de la barra

Un widget de texto en `right`, antes del reloj. Ancho variable; sin fondo propio.

| Estado | Texto | Color | Cuándo |
|---|---|---|---|
| día | *(oculto)* | — | antes de T-60 |
| vigilando | `門` | `fg` | T-60 → T-30 |
| gris | `門 29` (minutos) | `fg` | T-30 → T-10 |
| destello | `閃 9:41` | `朱` | T-10 → T-0; último minuto parpadea a 1 Hz |
| negociando | `問` | `acc` | ventana abierta (tiene prioridad sobre los anteriores, salvo `閃`) |
| prestado | `間 +12` → `間 11:59` | `oro` | extensión corriendo; los últimos 10 min vuelve a `閃` |
| cerrado | `閂` | `fg` | bloqueado (visible los 2 min de gracia como `閂 1:59` en `朱`) |
| pánico | `悶 3:15` | `朱` | espera de 5 min |
| de madrugada | `闇` | `mut` | 03:00–04:59 con la sesión abierta |
| puerta rota | `破` | `朱` | después del pánico, hasta apagar |
| sin línea | glifo + `·` (p. ej. `門·`) | igual | LLM no disponible |

**Interacción:** clic izquierdo o atajo → negociación. Clic derecho → nada (no hay menú: no se
configura a Monban desde la barra). Hover → tooltip.

Aparición a T-60: seca, sin animación. Simplemente está.

### Tooltip (resumen diario)

Máximo 44 columnas. Cabecera según estado (`tooltip.header`), cuatro datos, una línea de sabor
(`tooltip.flavor.*`, o un fragmento de lore con `surface: tooltip`).

```
門  Falta 42 min
────────────────────────────────────────────
hoy cierro      23:50   (meta 23:20)
racha           4 noches · mejor 9
semana          55 / 90 min
anoche          cumplida · 7.6 h
────────────────────────────────────────────
Anoche cumpliste. No lo eches a perder.
```

- Cabecera en `fg` (o `朱`/`oro` según estado); etiquetas en `mut`; valores en `fg`; última
  línea en `acc`.
- En transición, `(meta 23:20)` muestra el corte final. En mantenimiento se omite.
- Con deuda: `hoy cierro  23:38   (debes 12)`.
- Semana visual opcional bajo «anoche»: siete marcas, hoy al final —
  `▪ ▪ ▫ ▪ ✕ ▪ ·` (`▪` cumplida, `▫` con extensión, `✕` roja en `朱`, `·` hoy).

---

## 4. Cuenta regresiva T-10

No es una ventana: es el módulo de la barra en `朱` más un borde.

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│ 1  2  3  4          nvim src/api/routes.ts                                       閃 9:41    23:40  │
│▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁│
│                                                                                                    │
│                                                                                                    │
│                                              9 : 4 1                                               │
│                                                                                                    │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

- Borde de pantalla: 2 px, `#7A1E12`, aparece seco a T-10. A T-1 sube a `#D0331F` y pulsa
  (opacidad 100 % ↔ 55 %, 1 Hz, onda cuadrada, sin suavizar).
- Los últimos 10 s: los dígitos también al centro de la pantalla, grandes (monoespaciada,
  ~12 % del alto), `朱` al 70 %, sin fondo. Cada segundo aparece seco y se desvanece en 900 ms.
- Nada bloquea la entrada todavía: se puede seguir tecleando hasta el 0.

---

## 5. El corte — T-0

Pantalla completa, capa `overlay`, captura el teclado. Cuadros en `ascii/cut/cut_00…13`
(80×24, centrados; compacto: `cut40_00…07`).

| + ms | Dura | Cuadro | Qué pasa |
|---|---|---|---|
| −180 | 180 | — | el zumbido se corta en seco. Silencio. La pantalla se congela. |
| 0 | 60 | `cut_00` | destello arriba a la derecha (`fg`). Arranca `shing`. |
| 60 | 40 | `cut_01` | la hoja entra |
| 100 | 40 | `cut_02` | cruza |
| 140 | 40 | `cut_03` | sale abajo a la izquierda |
| 180 | 70 | `cut_04` | fogonazo: la línea al máximo grosor. El fondo cae a `bg--` 100 % **seco**. |
| 250 | 420 | `cut_05` | `斬` entero, en `朱`. Debajo se escribe `t0_caption` («Corte.»). |
| 670 | 90 | `cut_06` | un hilo de `fg` cruza el kanji |
| 760 | 120 | `cut_07` | las mitades resbalan sobre el corte |
| 880 | 120 | `cut_08` | |
| 1000 | 160 | `cut_09` | |
| 1160 | 140 | `cut_10` | se deshace 35 % |
| 1300 | 140 | `cut_11` | 65 % |
| 1440 | 180 | `cut_12` | 88 % |
| 1620 | 400 | `cut_13` | negro |
| 2020 | — | — | bloqueo (§6), **seco**, con `taiko` |

- **Versión GUI (recomendada):** en lugar de los cuadros 05–12, dibujar `斬` con
  `Noto Serif CJK JP Black` al 60 % del alto de pantalla, recortado en dos mitades por la diagonal;
  la mitad superior se desliza (−4 %, +2 %) del ancho/alto y la inferior (+1 %, −0.5 %), con los
  mismos tiempos; opacidad 100 → 0 lineal entre +1160 y +1620. Los cuadros ASCII son la
  referencia de composición y el respaldo para terminal.
- Lo que había en pantalla **no** se parte en dos (tentador, pero robaría la escena al kanji).
- Con animaciones apagadas: `cut_05` 400 ms → bloqueo.

---

## 6. Bloqueo

Fondo `bg--` opaco. Todo centrado. La autenticación es la del sistema (ver README → Decisiones:
clonar el plugin `lock` de Omarchy, no reimplementar contraseñas).

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                    │
│  門番                                                                              mar 01 · 23:52  │
│                                                                                                    │
│                                ▗▄                                ▄▖                                │
│                                 ▜███▄▄▄▄▄▖              ▗▄▄▄▄▄███▛                                 │
│                                  ▀██████████████████████████████▀                                  │
│                                    ▝▀▀▀▀██████████████████▀▀▀▀▘                                    │
│                                                ▐██▌                                                │
│                                   ▀▀██████████████████████████▀▀                                   │
│                                     ██████████████████████████                                     │
│                                    ▗██  ▄▄▄▄▄▄      ▄▄▄▄▄▄  ██▖                                    │
│                                    ▐██  ▝▀▀▀▀▀▘    ▝▀▀▀▀▀▘  ██▌                                    │
│                                    ▐██████████████████████████▌                                    │
│                                     ████████████▀▀████████████                                     │
│                                     ▝█████████▛ ▄▄ ▜█████████▘                                     │
│                                      ▜████████▙ ▀▀ ▟████████▛                                      │
│                                      ▝██████████▄▄██████████▘                                      │
│                                       ▀████████████████████▀                                       │
│                                        ▝▜█▗▞▚▞▚▞▚▞▚▞▚▞▚▖█▛▘                                        │
│                                          ▀██████▛▜██████▀                                          │
│                                           ▝▜████▌▐████▛▘                                           │
│                                             ▝▀██▌▐██▀▘                                             │
│                                                ▀▘▝▀                                                │
│                                                                                                    │
│                         閂  C E R R A D O   H A S T A   L A S   0 8 : 0 0                          │
│                                                                                                    │
│                       Cerrado por mantenimiento. El mantenimiento eres tú.▌                        │
│                                                                                                    │
│                                        ›  ••••••_                                                  │
│                                                                                                    │
│            desbloquear te da 2 min · SUPER+M suplicar · SUPER+SHIFT+M romper la puerta             │
│                                                                                                    │
│                     No es una cara. Es una puerta chica. Lo que ves en la mi▌                      │
│                                                                                                    │
│  racha 4 · semana 55/90                                                              re-bloqueo 2  │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

| Elemento | Posición | Color | Comportamiento |
|---|---|---|---|
| `門番` | arriba izquierda | `mut` | fijo |
| fecha y hora | arriba derecha | `mut` | minuto a minuto |
| máscara | centro, tercio superior | por `.map` | `mask_watching` (grande si la pantalla da ≥ 120×45 celdas; si no, `_40`). Parpadeo: cada 7–19 s los ojos se apagan 120 ms. |
| `閂 CERRADO HASTA LAS 08:00` | bajo la máscara | `fg`, espaciado ancho | fijo |
| línea de Monban | debajo | `fg` | `lock.lines`; se escribe al entrar; cambia cada 45 s (se borra seca, se escribe la nueva) |
| contraseña | debajo | `fg`, puntos | campo del sistema; `›` como indicador |
| pista | debajo | `mut` | `lock.hint`, fija |
| susurro de lore | penúltima línea | `mut` | solo si hay fragmento esta noche: aparece a los 20–40 s, se escribe, espera 9 s, se borra letra por letra (18 ms/carácter) |
| estado | última línea | `mut` | racha y semana a la izquierda; `re-bloqueo N` a la derecha desde el segundo |

- **Contraseña incorrecta:** la máscara pasa a `mask_angry` 800 ms; la línea cambia a una de
  `lock.wrong_password`.
- **Desbloqueo correcto:** sin ceremonia. Escritorio (gris), barra `閂 1:59` en `朱`.
  A los 2:00: bloqueo seco + `seal` + línea de `lock.relock`. Sin corte animado: el corte es
  una vez por noche.
- **Desde el 3.er re-bloqueo:** la máscara entra como `mask_angry` y se queda.
- **03:00–03:59 con intento de desbloqueo:** fragmento `las_tres`; máscara `mask_close` 2 s.
- La negociación y el pánico se pueden abrir desde aquí (se dibujan encima del bloqueo, sin
  desbloquear la sesión).

---

## 7. Ventana de negociación

Ventana flotante con aspecto de terminal: 84×23 celdas, centrada, borde de 1 px en `acc`
(el borde normal de ventana activa de Hyprland), fondo `bg`, sin sombra especial. Atenúa el resto
al 60 %. Clase sugerida: `monban.negotiation` (flotante, fija, sin barra de título).

┌────────────────────────────────────────────────────────────────────────────────────┐
│ 問 MONBAN                                  mar 23:04 · corte 23:50 · faltan 46 min │
│────────────────────────────────────────────────────────────────────────────────────│
│ tope ahora  ▰▰▰▰▱▱▱▱▱▱  12 min       semana  ▰▰▰▰▰▰▱▱▱▱  55/90         intento 1/3 │
│────────────────────────────────────────────────────────────────────────────────────│
│                                                                                    │
│ 門  Ya estamos en gris y vienes a negociar. Rápido.                                │
│                                                                                    │
│ ›   dame 20 min, estoy cerrando el PR de auth y mañana a primera hora              │
│     lo revisan                                                                     │
│                                                                        ┏━━━━┓      │
│ 門  El PR lo veo. También veo que el lunes juraste y no apagaste.      ┃ 半 ┃      │
│     6 minutos. Tu palabra anda devaluada.                              ┗━━━━┛      │
│                                                                        +6 min      │
│                                                                                    │
│     · · ·                                                                          │
│     Monban no es mi nombre. Es el puesto. El nombre se lo dejé                     │
│     a la puerta, de fianza.                                                        │
│                                                                                    │
│                                                                                    │
│────────────────────────────────────────────────────────────────────────────────────│
│ ›   _                                                                              │
│────────────────────────────────────────────────────────────────────────────────────│
│ Enter enviar · Esc cerrar                       cierro 23:56 · mañana 23:44 · 借 6 │
└────────────────────────────────────────────────────────────────────────────────────┘

**Cabecera** — glifo `問` + `MONBAN` en `fg`; a la derecha, en `mut`: día y hora, corte de hoy,
tiempo restante (se actualiza cada minuto; en `朱` desde T-10).

**Indicadores** (segunda banda):

| Indicador | Forma | Regla |
|---|---|---|
| tope ahora | 10 celdas `▰▱` + `N min` | llenas = `cap / cap_máximo_del_día`. Baja en vivo conforme se acerca el corte. `acc`; `朱` si `cap ≤ 5`. |
| semana | 10 celdas `▰▱` + `usados…restantes/total` | llenas = restante. `oro` si queda > 25 %; `朱` si ≤ 25 %. |
| intento | `1/3` | `mut`; `朱` en el último. (Solo si se adopta el tope de 3 súplicas por noche: README → preguntas abiertas.) |

**Conversación**
- Monban: prefijo `門` en `acc`, texto en `fg`, **máquina de escribir**.
- Usuario: prefijo `›`, texto en `tú` (más tenue: en esta ventana manda él).
- Una línea en blanco entre turnos. Ancho de texto: 64 columnas; el margen derecho es para el sello.
- Al abrir: línea de `negotiation.open.<etapa>` según la hora.

**Mientras decide** (entre enviar y recibir el JSON):

```
 門  ▪ ▫ ▫        →        門  ▫ ▪ ▫        →        門  ▫ ▫ ▪
```

Tres eslabones; avanza uno cada 220 ms, en `acc`. **Mínimo 900 ms** aunque el modelo conteste
antes (un portero que responde al instante no lo pensó). A los 8 s sin respuesta: modo sin línea
(`offline.*`) y `·` en la barra.

**Veredicto**
1. La respuesta se escribe (máquina; pausa de 450 ms antes de la cifra).
2. +250 ms después del último carácter: **sello** en el margen derecho, seco, con `seal`.
   Recuadro `┏━━┓` de 6×3 con el kanji; debajo `+N min` o nada.

   | Veredicto | Sello | Color |
   |---|---|---|
   | completo | `許` | `oro` |
   | parcial | `半` | `acc` |
   | negado | `否` | `朱` |
   | mentira detectada | `嘘` | `朱`; la máscara de la siguiente pantalla será `angry` |

3. +200 ms: el pie se actualiza: `cierro 23:56 · mañana 23:44 · 借 6` (nuevo corte, corte de
   mañana con la deuda, deuda acumulada) y las barras se recalculan.
4. Si hay fragmento de lore con `surface: negotiation_aside`: +900 ms, separador `· · ·` y el
   texto en `mut`, escrito a 34 ms/carácter. No abre turno.
5. Concedido (completo o parcial): +1200 ms → **victoria** (§9).
   Negado: +1400 ms → **derrota** (§8).

**Entrada**
- Una línea, máx. 600 caracteres, sin pegar imágenes ni saltos de línea. `Enter` envía.
- Mientras Monban escribe, la entrada está deshabilitada (cursor `_` en `mut`).
- `Esc` cierra sin costo si no se ha enviado nada en este turno.
- Después de un veredicto negado se puede volver a abrir (cuenta como intento 2, 3).
- Respuestas de `keyword_replies` no pasan por el modelo, no llevan sello y no cuentan como intento.

**Pie** — atajos a la izquierda en `mut`; a la derecha el estado de la noche.

---

## 8. Derrota

Pantalla completa. Fondo `bg--`. **Nada centrado**: el título va abajo a la izquierda, como
leyenda de grabado; el kanji `敗` arriba a la derecha, enorme y casi apagado.

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                    │
│                                                                         ▗       ▄▄▄▄               │
│                                                               ▐█▙▄▄   ▗▟██▙▖   ▗█████▛▀            │
│                                                               ▐████▛▀▀▀█████▛  ▐█████▘             │
│                                                               ▐████▌   █████   █████▘     ▄█▄▖     │
│                                                               ▐████▌   █████  ▐████▙▄▄▄▄▄▟████▙▖   │
│                                                               ▐████▛▀▀▜█████  ████▘   ▐█████▌      │
│                                                               ▐████▌   █████ ▐███▌    ▐█████▘      │
│                                                               ▐████▌   █████▗██▀▝▙    ▟████▛       │
│                                                               ▐████▙▄▄▄█████▟▀   ▜▙   █████▘       │
│                                                               ▐████▌   █████     ▐█▙ ▟████▛        │
│                                                               ▐████▌   █████      ██▙████▛         │
│                                                               ▐████▌   █████      ▝█████▛          │
│                                                               ▐████▀▀▀▀███▀▀      ▗█████           │
│                                                               ▝▀██▙▄▖▀███▄▄      ▗███████▙▖        │
│                                                                ▟████▀▀▝█████▖   ▄███▀▜██████▄▖     │
│                                                               ▗███▛▘   ▝████▌ ▄██▛▀   ▝███████▛▘   │
│                                                              ▗██▀       ▝▀▀▘▄█▛▀        ▀███▀      │
│                                                             ▝▀▘           ▝▀▘             ▀▘       │
│                                                                                                    │
│                                                                                                    │
│                                                                      ▄▟█▖                          │
│                                                                     ▝▀▀▘                           │
│     ▜██▖  ▗██▌  ▗███▙      ▝██▙    ██▛  ▗███▙    ▐██▌      ███   ▗▄█████▄▖                         │
│      ▜██ ▗██▛   ▟█▛██▖      ▜██▖  ▐██▘  ▟█▛██▌   ▐██▌      ▀▀▀   ▀▀▘ ▗▄▄▖                          │
│       ▜█▙▟█▛   ▐██ ▜██       ▀▀▘  ▀▀▀  ▗▀▚▄▄   ▗▄▄▖      ███  ▟██▘    ███                          │
│        ▀▀▀▀  ▄▄▄▄▄▄▄▖      ▐██▖▐██   ███▄▄██▙  ▐██▌      ███  ▜██     ███                          │
│      ▐██▌   ▟██▀▀▀▜██▖      ▜█▙██▌  ▐██▀▀▀▜██▖ ▐██▌      ███  ▝██▙▖  ▟██▌                          │
│      ▐██▌  ▗██▌   ▝██▙      ▝███▛  ▗██▛    ███ ▐███████  ███   ▝▜█████▛▘                           │
│                                                                                                    │
│      La puerta no cedió.▌                                                                          │
│                                                                                                    │
│      否  0 min · intento 2 de 3 · racha intacta                                                    │
│                                                                                      cierro en 8   │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

| + ms | Qué pasa |
|---|---|
| 0 | la ventana de negociación desaparece seca. Fondo `bg--` de 0 a 92 % en 500 ms (lineal). |
| 500 | la hoja cruza: `cut_01…04`, 40 ms cada uno, en `fg`. |
| 660 | arranca `defeat`. Aparece el título **entero** (`title_ya_valio`), seco, en `朱`. |
| 660 | `敗` (`kanji_hai`) empieza a subir de 0 a 22 % de opacidad en 1800 ms, en `#7A1E12`. |
| 1260 | el título se **corta**: cambia a `title_ya_valio_cut`; un hilo `fg` de 1 cuadro (40 ms) sobre la diagonal. |
| 1500 | subtítulo (`defeat.subtitles`) a máquina, en `fg`. |
| 2600 | línea de datos en `mut`, entra en 300 ms: sello `否`, minutos, intento, estado de la racha. |
| 2600 | abajo a la derecha: `cierro en N` (si ya pasó el corte: 10 s de gracia para guardar) o `Esc` (si aún no). |
| 6000 | salida automática: todo se desvanece en 700 ms. Antes del corte → escritorio. Después → bloqueo. |

- Cualquier tecla después de +2500 adelanta la salida.
- Título alterno (20 %): `NO PASAS`. La pantalla de derrota nunca lleva máscara: el vacío pesa más.
- Tras mentira detectada (`嘘`): el subtítulo sale de `lie_detected` y el kanji de fondo sube a 35 %.
- Compacto (< 100 col): `title_ya_valio_40` (entero, sin corte), sin kanji de fondo.

---

## 9. Victoria

Pantalla completa, fondo `bg--` al 85 %. El portón (`ascii/gate/`) al centro; es la máscara en grande.

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                    │
│              ▄▄                                                                    ▄▄              │
│              ▝████▙▄▄▄▖                                                    ▗▄▄▄▟████▘              │
│               ▝█████████████▄▄▄▄▄▄▄▄▖                        ▗▄▄▄▄▄▄▄▄█████████████▘               │
│                  ▝██████████████████████████████████████████████████████████████▘                  │
│                      ▝▀▀▀▀▜████████████████████████████████████████████▛▀▀▀▀▘                      │
│                     ████          ▀▀▀▀▀▀▀▀▀▀▀▀██████▀▀▀▀▀▀▀▀▀▀▀▀          ████                     │
│                  ▄▄▄████▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄██████▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄████▄▄▄                  │
│                  ▀▀▀████▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀████▀▀▀                  │
│                   ▄ ████ ▙▄                                            ▄▟ ████                     │
│                   ▀▄████ ███▙              ·        ·                ▟███ ████                     │
│                   ▄▀████ ████    .                 ·   ▄▄            ████ ████                     │
│                   ▀▄████ ████            ·       .    ▀▀▜█▙          ████ ████                     │
│                   ▄▀████ ████             ·              .█▌         ████ ████                     │
│                   ▀ ████ ████            ·               ▟▛          ████ ████                     │
│                     ████ ████                                        ████ ████                     │
│                     ████ ████    ·                  · ·      ·       ████ ████                     │
│                     ████ ████                                        ████ ████                     │
│                     ████ ████                       .                ████ ████                     │
│                     ████ ████  ·                   ·                 ████ ████                     │
│                     ████ ████                      .                 ████ ████                     │
│                     ████ ████                ·    ·                  ████ ████                     │
│                     ████ ████                                        ████ ████                     │
│                     ████ ████          ·                             ████ ████                     │
│                     ████ ████                                        ████ ████                     │
│                     ████ ████                                        ████ ████                     │
│              ▄▄▄▄▄▄▄████▄█▙▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▟█▄████▄▄▄▄▄▄▄              │
│                                                                                                    │
│                                                                                                    │
│                                  ▄▟█▖                                                              │
│                                 ▝▜▀▘                                                               │
│                     ██████▙▄   ▗███▙     ▄█████▄    ▗███▌    ▟██       ███████▌                    │
│                     ██▛ ▝▀██▌  ▟█▛██▖   ▟██▀ ▀▀▘    ██▀██▖   ▛▀▀      ▗▛▘                          │
│                     ██▌  ▗██▌ ▐██ ▐██   ▝▀▀▀     ▄▄▖ ▗▄▄   ▟██       ██▙▄▄▄▖                       │
│                     ▀▀▀▀▀▀▀▀▄▄▄▄▄▄▄▄    ▀▀████▖ ▗██▙▄▟██▌  ███       ██▛▀▀▀▘                       │
│                   ██▌      ▟██▀▀▀▜██▖ ▗▄▖  ▐██▌ ▟██▀▀▀███  ███       ██▙                           │
│                   ██▌     ▗██▌    ██▙ ▀██████▀ ▐██▘   ▝██▙ ███████▌  ███████▌                      │
│                                                                                                    │
│                             12 minutos. La cadena se levanta una vez.▌                             │
│                                                                                                    │
│                      許  +12 min · cierro 00:02 · mañana 23:38 · semana 43/90                      │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

| + ms | Cuadro | Qué pasa |
|---|---|---|
| 0 | `gate_closed` | la ventana se va; fondo en 300 ms; el portón aparece seco. |
| 300 | `gate_open_1` | la cadena cae (queda colgando del poste). Arranca `gate_open`. |
| 1000 | `gate_open_2` | las hojas ceden. Detrás: noche, puntos en `mut`. |
| 1700 | `gate_open_3` | luna en `oro`. |
| 2720 | `gate_open_4` | **solo en concesión completa.** Coincide con el golpe del tope en el audio (2.42 s). |
| 2720 | — | título `title_pasale_cut` seco, en `oro`. |
| 3100 | — | subtítulo (`victory.subtitles`) a máquina, `fg`. |
| 3900 | — | datos en `mut`: `許 +12 min · cierro 00:02 · mañana 23:38 · semana 43/90`. |
| 6000 | — | salida: se desvanece en 900 ms. Barra: `間 +12`. |

- **Concesión parcial:** el portón se detiene en `gate_open_2` (entreabierto), el sello es `半`, el
  título entra a +1700 y el audio se corta con *fade* de 200 ms en 1.9 s (sin golpe final).
  No te abrió: te dejó pasar de lado.
- **Completa con rango ≥ 2:** junto a los datos, `mask_respect_40` 1.5 s a la derecha, en `mut`.
- **Luna llena real:** dibujar la luna como disco completo.
- El gris del escritorio no se quita.

---

## 10. Pánico

Dos fases. Pantalla completa, fondo `bg--`. Único lugar donde la máscara aparece agrietada antes
de que la puerta se rompa: ya sabe lo que vas a hacer.

### 10a. Confesión

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                    │
│   █████████▌ ████████      ███████▄▖    ████        ▐██▌    ████     ▄█████▄▖▐█████████ ▐███████   │
│      ▜██▘    ███           ███  ▝███   ▟█▛▜█▙       ▐██▌   ▟█▛██▌   ▐██▌  ▀▘    ▝██▛    ▐██▌       │
│      ▐██     ███▄▄▄▄       ███▄▄▄██▛  ▗██▘▝██▖      ▐██▌  ▗██▘▐██▖  ▝▀▀▀▘        ▀▀▘    ▝▀█▙▄▖     │
│      ▐██     ███▀▀▀▀       ▀▀▀▀▀▀▀▀   ▝▀▀  ▀▀▘    ▗▄▄▖  ▄▄▄▄▄▄▄▄    ▀▀▜███▖    ██▌    ▐██▛▀▀▀▘     │
│    ▗▄▄     ▄▄▄▖          ███ ▝██▙  ▐██▀▀▀▜██▌ ▄▄▖ ▟██▘ ▐██▀▀▀▜██▌ ▗▄▄  ▗██▛    ██▌    ▐██▌         │
│    ▐██     ████████      ███  ▝███▄██▛    ▜██▖▀█████▘ ▗██▛    ███ ▀▜█████▀     ██▌    ▐███████▌    │
│                                                                                                    │
│                                                                                                    │
│                                                                                                    │
│    ▗▄                                ▄▖                                                            │
│     ███▙▄▄▖                    ▗▄▄▟███                                                             │
│      ▀████████▄▄▄▄▖    ▗▄▄▄ ▐███████▀                                                              │
│        ▀▀▜█████████████████▙ ▜██▛▀▀                                                                │
│              ▀▀▀▀▜██████▛▀▀▀▘                悶  romper la puerta                                  │
│       ▀▀██████████████████▀ ▟█████▀▀                                                               │
│         █▛▀▀█████████████▌ ▝▀█▀▀▜█           Vas a romper la puerta. Se puede. Cuesta la racha     │
│        ▗█▘ ▄▄▖ ▝▀▀▀▜██▛▀▀▀  ▗▄▖ ▝█▖          (4), la noche en rojo y un rato de vergüenza.         │
│        ▐█  ▝███▌▐▙▄    ▄▟▌▝ ▐█▘  █▌          Escríbelo. Letra por letra.▌                          │
│        ▐█▄▄▄▄██▙▟██▄▄▄▄██▘▗▟█▄▄▄▄█▌                                                                │
│         ████████████▀▀██▖ ▀▀██████                                                                 │
│         ▝█████████▛ ▄▄ ▜█▖▝▄▄▝▜██▘           racha que se pierde     4 noches                      │
│          ▜████████▙ ▀▀ ▟█▀ ▐████▛            esta noche              roja                          │
│          ▝██████████▄▄██ ▗▟█████▘            espera después          5:00                          │
│           ▀███▜██▛▀▀▀▀▀ ▗██▛███▀                                                                   │
│            ▝▜█▗▞▚▞▚▞▚▞▚▖ ▞▚▖█▛▘                                                                    │
│              ▀▄▄▄▄▄▄▄▄▄▄ ▗▄▄▀                                                                      │
│               ▝▜████▌▐█▘▗█▛▘                                                                       │
│                 ▝▀██▌▐▛ ▀▘                                                                         │
│                    ▀▘▝                                                                             │
│                                                                                                    │
│    ────────────────────────────────────────────────────────────────────────────────────────────    │
│                                                                                                    │
│    Me rajé. Sé que mañana voy a andar todo pendejo y lo elijo libremente.                          │
│                                                                                                    │
│    Me rajé. Sé que mañana voy a andar_                                                             │
│    ▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔▔                                                              │
│                                                                                                    │
│                                                                                                    │
│    34 / 71 · sin pegar · un error y empiezas de nuevo                        Esc  me arrepiento    │
│                                                                                                    │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

- Título `title_te_rajaste_cut` en `朱` arriba, seco. Máscara `mask_cracked_40` a la izquierda.
- Texto de `panic.intro` a máquina. Tabla de costos en `mut`/`fg`; `roja` en `朱`.
- **La frase** (`panic.sentences`, una al azar por intento) en `fg`. Debajo, lo que llevas escrito
  en `tú`; subrayado `▔` en `acc` que avanza.
- Coincidencia **exacta**: mayúsculas, acentos, comas y punto final. Pegar está deshabilitado
  (ignorar `Ctrl+V`, `Shift+Insert`, clic medio y *bracketed paste*).
- **Un error:** el carácter malo se muestra 400 ms en `朱`, se borra todo lo escrito, línea de
  `panic.typo`. La frase **no** cambia entre errores (cambia si sales y vuelves a entrar).
- `Esc` en cualquier momento: sale sin costo, línea de `panic.cancel`.
- Frase completa: `seal`, sello `破` en `朱` junto a la frase, +600 ms → fase b.

### 10b. La espera (5:00)

┌────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                                                                                    │
│                                                                                                    │
│                                                 悶                                                 │
│                                                                                                    │
│                                              3 : 1 5                                               │
│                                                                                                    │
│                   ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━────────────────────────                    │
│                                                                                                    │
│                                                                                                    │
│                    Mitad. Lo que querías hacer, ¿sigue pareciendo tan urgente?▌                    │
│                                                                                                    │
│                                                                                                    │
│                                                                                                    │
│                            Esc  me arrepiento · la racha (4) sigue viva                            │
│                                                                                                    │
│                                                                                                    │
└────────────────────────────────────────────────────────────────────────────────────────────────────┘

- `悶` en `朱`. Reloj grande m:ss en `fg`. Barra de progreso de 60 celdas (`━` hecho en `朱`,
  `─` pendiente en `mut`).
- Líneas de `panic.wait` en el segundo indicado (`at`), a máquina; cada una reemplaza a la anterior.
- **No se puede acelerar.** Ninguna tecla hace nada salvo `Esc`, que cancela todo y **conserva la
  racha** (línea de `panic.cancel`, 2 s, y regresa a donde estaba).
- No hay zumbido ni música: silencio. Solo las teclas de la máquina.
- En 0:00: `shing`; la barra de progreso se parte (como el título); línea de `panic.done`;
  1.5 s después se quita el bloqueo por el resto de la noche. Racha a 0, noche roja, grieta nueva.
  Barra: `破` en `朱` hasta que se apague la máquina.

---

## 11. Pregunta de la mañana

Al **primer desbloqueo del día** (a la hora que sea), la misma ventana de negociación, pequeña
(76×9), sin indicadores. No bloquea: `Esc` la cierra y cuenta como «no sé».

┌────────────────────────────────────────────────────────────────────────────┐
│ 門 MONBAN                                                        mié 09:12 │
│────────────────────────────────────────────────────────────────────────────│
│                                                                            │
│ 門  Apagaste a las 23:58. ¿Y luego? ¿A qué hora caíste de verdad?          │
│                                                                            │
│ ›   00:30_                                                                 │
│                                                                            │
│────────────────────────────────────────────────────────────────────────────│
│ hh:mm · o «no sé» · Enter                                                  │
└────────────────────────────────────────────────────────────────────────────┘

- Pregunta de `sleep_question.prompt` (la variante con `{off_time}` si se conoce la hora de apagado).
- Entrada: `hh:mm`, `h:mm`, «las 12 y media», «no sé». Si no se entiende: «Hora. Con números.»
- Respuesta de `reply_on_time` / `reply_late` / `reply_unknown` / `reply_suspicious`; se escribe,
  espera 2.5 s y la ventana se cierra sola.
- Si hubo avance o hito, se encadena en la misma ventana **una** línea más
  (`transition.advance` / `streak.N`) antes de cerrar.
- Tono: es la única vez que Monban pregunta algo de verdad. Sin máscara, sin sonido.

---

## 12. Respaldo en terminal pura

Todo lo anterior cabe en una TUI de 100×36. Por debajo de eso:

| Ancho | Qué cambia |
|---|---|
| ≥ 120 col y ≥ 45 renglones | máscaras grandes (56 col), títulos grandes, corte 80×24 |
| 80–119 col | máscaras `_40`, títulos grandes, corte 80×24 |
| 40–79 col | todo `_40`, títulos compactos enteros, `cut40_*`, sin kanji de fondo |
| < 40 col | solo texto y sellos |
