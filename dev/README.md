# MONBAN 門番 — diseño

El cadenero de la Noche. Carpeta de diseño completa: personaje, textos, prompt, arte, pantallas y
sonido. Aquí no hay código de producto; hay todo lo que el código necesita para no inventar nada.

**Para verlo antes de leer nada** (terminal de ≥ 100×40, con sonido):

```bash
python3 demo.py              # una noche: aviso → corte → bloqueo → derrota → victoria
python3 demo.py corte        # solo el tajo
python3 demo.py panico
python3 demo.py galeria      # todo el arte, a color con tu tema
```

El demo solo dibuja y reproduce sonido: no instala, no bloquea y no toca la configuración.

---

## Qué hay

| Archivo | Qué es |
|---|---|
| [`BIBLE.md`](BIBLE.md) | El personaje: mito, qué cuida, reglas de voz, arco por rachas, sistema de lore oculto, lenguaje visual, sonido. **Fuente de verdad.** |
| [`lines.json`](lines.json) | Banco de líneas por situación (más de 430 variantes) con marcadores, rangos, respuestas por palabra clave y 40 fragmentos de lore con disparadores. |
| [`system_prompt.md`](system_prompt.md) | Prompt del negociador (salida JSON estricta, inmune a inyección), formato del contexto, 12 ejemplos y 10 pruebas de aceptación. |
| [`screens.md`](screens.md) | Maquetas y tiempos exactos: barra y tooltip, notificaciones, cuenta regresiva, el corte, bloqueo, negociación, derrota, victoria, pánico, pregunta de la mañana. |
| [`ascii/`](ascii/README.md) | Arte de bloques generado por código: máscara en 7 estados (56 y 36 col), 14 cuadros del corte `斬`, portón en 5 cuadros, 6 kanji grandes, 5 títulos, glifos de barra. Cada `.txt` con su `.map` de color. |
| [`sounds/`](sounds/README.md) | 9 sonidos sintetizados desde cero (`.ogg` + `.wav`) con la cadena «cilindro de cera», y `synth.py` para regenerarlos. |
| `demo.py` | Demo en terminal de todo lo anterior. |

---

## El concepto en cinco líneas

1. **Un cadenero al revés.** Cuida la entrada de la Noche; tú no estás en la lista.
2. **La cara es una puerta**: dintel, mirilla, aldaba, cadena. El portón de la victoria es la misma figura.
3. **Un solo color ajeno**: todo usa los tokens de tu tema de Omarchy, salvo su bermellón `#D0331F`.
4. **Habla tu español porque lo aprendió oyéndote teclear**: sobrio y antiguo, con una grosería tuya devuelta de vez en cuando.
5. **Suena a un cilindro de cera de 1903**, porque es la única grabación que existe de su espada.

Derrota: **YA VALIÓ**. Victoria: **PÁSALE**. Pánico: **TE RAJASTE**.

---

## Decisiones que la implementación debe respetar

### Autoridad y seguridad
1. **El código manda; el modelo opina.** `cap`, presupuesto, deuda y horarios se calculan en código.
   Tras cada respuesta: `minutes = clamp(minutes, 0, min(cap, budget_left))` y el `verdict` se
   recalcula si no cuadra. Ninguna frase del modelo puede mover un número.
2. **Todo texto externo es dato.** La súplica va en `<suplica>` (escapada, ≤ 600 caracteres); los
   títulos de ventanas también son no confiables. `reply` se pinta como texto plano
   (`Text.PlainText`), nunca como marcado.
3. **Privacidad de la mirilla.** Al modelo solo van `class` y `title` recortado (≤ 80 caracteres) de
   las ventanas, con lista de exclusión configurable (gestor de contraseñas, banca, navegación
   privada). Nada de contenido de ventanas.
4. **`keyword_replies` antes que el modelo.** Si dispara, no hay llamada, ni sello, ni intento.
5. **Sin línea** (modelo caído o > 8 s): antes del corte, `floor(cap/2)` **una vez por noche**;
   después del corte o en la segunda petición, 0. Textos en `lines.json → offline`.
6. **Emergencias reales**: el prompt concede `cap` completo y suelta el personaje una frase.
   El pánico siempre existe y nunca se puede bloquear: Monban hace que cueste, no que sea imposible.
7. **Autenticación del sistema.** El bloqueo usa el mecanismo de sesión de Omarchy (clonar el
   plugin `lock` con `omarchy plugin clone` y vestirlo); Monban jamás maneja contraseñas.

### Voz
8. **Todo en español de México.** Sin `!`, sin emojis, sin «güey», sin «deberías», sin japonés
   romanizado. Reglas completas y lista de control: `BIBLE.md §4` y `§9`.
9. **Se burla de la excusa, nunca de la persona.** Y **nunca miente sobre números.**
10. **Selección de líneas:** al azar sin repetir la última por clave; si falta un dato para un
    marcador, se descarta la variante (nunca se muestran llaves); respetar `min_rank`.
11. **Entre más cerca del corte, menos palabras.** A T-1 son monosílabos.

### Relación y lore
12. **Rango = racha actual** (se pierde con una noche roja). **Lore = noches cumplidas acumuladas**
    (no se pierde). El respeto no compra minutos: el rango cambia el trato, no el tope.
13. **Máximo un fragmento de lore por noche**, cada uno una sola vez, los narrativos en orden.
    Nunca hay menú, contador ni aviso de «desbloqueado». Reglas: `BIBLE.md §6`.
14. **Kintsugi:** cada noche roja deja una grieta (`mask_cracked`); a los 7 seguidos se rellena de
    oro (`mask_mended`). Es el único «logro» visible y no lleva texto.

### Visual
15. **Tokens del tema activo** para todo, releídos al cambiar de tema. El bermellón es fijo
    porque `red` no es confiable entre temas (verde en *hackerman*, gris en *vantablack*).
16. **Racionar el bermellón:** cero antes de T-10. Luego: cuenta regresiva, ojos, `斬`, título de
    derrota, sellos de negativa. Nada más.
17. **De día no hay glifo en la barra.** Aparece a T-60, seco. El estado se lee por lo que hay
    dentro de `門` (`ascii/bar_glyphs.txt`).
18. **Todo título grande va cortado** (`*_cut`), salvo los compactos. La derrota no lleva máscara.
    Nada centrado en la derrota: título abajo a la izquierda, `敗` arriba a la derecha.
19. **Arte en `Canvas`, no en `Text`** (en Quickshell), usando el `.map` para el color.
20. **Lo de Monban llega de golpe y se va despacio.** Las ceremonias (corte, derrota, victoria)
    exceden a propósito los 300 ms de Omarchy; el resto de la UI los respeta. Con animaciones
    apagadas en Omarchy, cada secuencia se reduce a su último cuadro.
21. **El gris y la luz cálida no se quitan con una extensión.**

### Sonido
22. **Respetar el mute del sistema.** Un solo sonido de Monban a la vez (salvo zumbido + teclas).
23. **Golpes como reloj:** 1 a T-60, 2 a T-30, 3 a T-10. **180 ms de silencio antes del `shing`.**
24. **Ninguna voz hablada.**

### Flujo
25. **Nada por la mañana** salvo la pregunta «¿A qué hora caíste anoche?» al primer desbloqueo.
    Avances de transición, hitos y deriva se entregan con la notificación de T-60 o en el tooltip.
26. **El corte animado ocurre una vez por noche.** Los re-bloqueos son secos.
27. **Concesión parcial = portón entreabierto** (`gate_open_2`); completa = abierto del todo.

---

## Regenerar

```bash
python3 sounds/synth.py              # sonidos (~8 s)
python3 ascii/tools/gen_mask.py      # máscaras
python3 ascii/tools/gen_art.py       # kanji, títulos, corte, portón
```

Dependencias: Python 3 (solo stdlib) y `ffmpeg`. Fuentes: Noto Serif/Sans CJK (ya instaladas).

---

## Lo que no se pudo verificar

- **Los sonidos no se han escuchado.** Están validados por medición (duración, picos, RMS,
  espectrogramas, costura del loop) pero ningún oído los ha juzgado. Es lo primero que hay que
  hacer: `pw-play sounds/shing.ogg`. Si algo suena mal, los parámetros están tabulados en
  `sounds/README.md`.
- **El prompt no se ha corrido contra un modelo.** Las 10 pruebas de `system_prompt.md §3` son el
  criterio de aceptación.
- **El demo se probó sin terminal real** (se revisaron los cuadros finales como texto y el arte
  como imagen); falta verlo correr con sus tiempos y su sonido.

## Preguntas abiertas

1. **Intentos por noche.** Propongo máximo 3 súplicas (la maqueta muestra `intento 1/3`). No estaba
   en la mecánica original. ¿Se adopta?
2. **Regla sin línea** (`cap/2` una vez): ¿aceptable, o sin modelo no hay minutos?
3. **Después del pánico:** asumí que la máquina queda libre el resto de la noche. ¿O solo N minutos?
4. **Gracia tras una derrota después del corte:** puse 10 s para guardar antes del bloqueo.
5. **Atajos:** dejé `SUPER+M` / `SUPER+SHIFT+M` como marcadores; hay que revisarlos contra
   `~/.config/hypr/bindings.lua`.
6. **Datos de configuración** que usan las líneas: nombre de pila (`{name}`) y, opcional,
   cumpleaños (fragmento `cumple`).
7. **Proveedor y modelo del negociador**, y si los títulos de ventana pueden salir de la máquina
   (decisión 3) o conviene un modelo local.
8. **El teléfono.** La pregunta de la mañana depende de que contestes con la verdad; Monban lo
   sabe y lo dice («La del celular te toca a ti»). ¿Basta, o se quiere otra señal?
9. **Viernes y sábado +2 h:** asumí que aplica a la noche *de* viernes y *de* sábado.
