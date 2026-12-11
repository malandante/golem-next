# M6 fase 2: música interactiva (GSEQ 1.1)

*English version: [../m6-interactive.md](../m6-interactive.md).*

Propuesta del 17 de octubre de 2026. **Estado: aprobada el 17 de octubre de
2026** (decisiones al final); los detalles pueden ajustarse al implementar y
cualquier cambio se anota aquí con fecha. Parte de un estudio de iMUSE
y del formato de la fase 1 (`docs/m6-gseq.md`), cuyos
registros `$10`–`$4F` ya estaban reservados para esto.

## Objetivo

Que un juego del Next pueda cambiar la música según lo que pasa, y que el
cambio caiga siempre en un sitio musicalmente correcto, elegido por el
compositor: la semántica de iMUSE. **Un solo formato y una sola biblioteca**
para los dos usos:

- **Juegos nuevos:** el compositor marca en su secuenciador (cualquier DAW que
  guarde SMF) los puntos de salto, los destinos, las capas y los avisos, con
  eventos de texto del propio MIDI. Es el uso principal.
- **Ports de juegos iMUSE** (Monkey Island 2, Indy 4, DOTT, Sam & Max): un
  extractor lee las órdenes SysEx `$7D` de los ficheros originales y escribe los
  mismos registros. Se diseña ahora para que quepa, pero el extractor se hace
  cuando haya un juego con música MT-32 para probar.

Lo que un juego nuevo puede hacer, un port lo hace con las mismas llamadas, y
al revés: el juego sólo ve hooks con número, marcas con número y partes.

## Qué entra en la fase 2

Lo más llamativo de iMUSE es el **paso de una escena a otra sin cortes**: la
música no se para y empieza otra, sino que cambia en un punto musical, entra
por un puente compuesto para eso, o se mezcla de una variación a otra. Con un
solo reproductor eso se consigue con tres piezas, y las tres entran:

1. **Saltos por hook:** el juego arma un hook y, cuando la música pasa por un
   punto de salto con ese número, salta a su destino (un puente, la sección
   siguiente). Las notas que sonaban terminan solas.
2. **Capas y mezcla:** las variaciones de una escena (exploración, tensión,
   combate) son canales de la misma secuencia que suenan a la vez y en
   sincronía; el juego **funde** el volumen de unas y otras (`gs_fade`) o lo
   deja preparado en un hook para que el cambio empiece en un punto musical.
   Con el MT-32 caben, por ejemplo, dos variaciones de cuatro partes más la
   percusión; con General MIDI, más.
3. **Marcas:** la música avisa al juego de que pasa por un punto (sincronizar
   una puerta con un golpe de percusión), y el juego puede dejar un salto
   preparado para esa marca exacta.
4. **Saltos inmediatos** pedidos por el guion (ir a una etiqueta ya): cortan
   las notas que suenan (CC123) y siguen en el destino.
5. **Transposición por hook** (iMUSE 49) sólo si sobra tiempo; si no, a la
   fase 3.

La fase 3 trae lo que necesita varios reproductores: **mezclar dos canciones
distintas** (una entra mientras la otra sale), prioridades y reparto de los
canales del MT-32, velocidad, y el scan con instantáneas.

## Semántica (la de iMUSE)

- **Número de hook:** 0 se ejecuta siempre (un salto incondicional; así se
  escribe también un bucle). 1–127 se ejecutan si el juego ha armado ese
  número y **se desarman** al usarse. 128–255 se ejecutan si están armados y
  **siguen armados** (un bucle que dura hasta que el juego lo cambia).
- **Dos niveles para el salto:** armar uno nuevo deja el anterior en espera;
  cuando el armado se usa, el de espera pasa a ser el armado. Así se puede
  encadenar «termina esta frase, luego ve al combate».
- **Clases separadas:** el número armado de salto no afecta a los de capas,
  como en iMUSE (un hook de capa con el número 3 no se dispara porque el juego
  haya armado el salto 3).
- **Salto, no scan:** las notas que suenan en el punto de salto **siguen
  sonando** hasta su final natural, y las notas que deberían estar sonando en
  el destino **no se atacan**. No se recorren los eventos intermedios. Tras el
  salto se suelta el pedal de sustain en los canales usados (como hace
  ScummVM). Las notas que siguen sonando se apagan con **Note Off
  precalculados** por el conversor (ver abajo): la Next nunca lee por delante.
- **Programas y controladores** no se «persiguen»: si el destino necesita otro
  instrumento, el compositor pone el cambio de programa justo después del
  destino. El conversor avisa cuando el estado de un canal (programa, CC7, CC10,
  CC64) en el punto de salto no coincide con el del destino.

## Cómo lo escribe el compositor (juegos nuevos)

Eventos *marker* (meta `FF 06`) o *text* (`FF 01`) en cualquier pista. Se
escriben en minúsculas, con dos puntos:

| Evento | Significado |
| --- | --- |
| `label:<nombre>` | Destino de saltos. Nombres de letras, números y `_` |
| `jump:<n>:<nombre>` | Hook de salto número `n` (0–255) hacia `label:<nombre>` |
| `mark:<n>` | Marca `n` (1–255) para el juego |
| `layer:<n>:<canal>:on` / `off` | Hook de capa: con el hook `n` armado, activa o silencia el canal (1–16) |
| `volume:<n>:<canal>:<0–127>[:<ms>]` | Hook de volumen de la parte: con el hook `n` armado, lleva el canal a ese volumen, de golpe o fundiendo en `ms` |
| `loopStart`, `loopEnd` | Como en la fase 1: bucle de la canción entera |

Ejemplo, una canción de exploración que pasa a combate:

```
compás 1    label:explore
compás 8    jump:1:fight          (si el juego armó el 1, al acabar el compás 8)
            jump:0:explore        (si no, vuelve al principio: bucle)
compás 9    label:fight
compás 9    layer:2:10:on         (con el 2 armado, entra la percusión)
compás 24   mark:5                (final del riff: el juego abre la puerta)
compás 24   jump:0:fight
```

En el juego: `GsArm(GS_HOOK_JUMP,1)` cuando empieza el combate; la música
termina su frase y salta. `GsArm(GS_HOOK_LAYER,2)` para que entre la
percusión en el siguiente punto preparado.

Mezcla entre variaciones (una escena con dos versiones que suenan a la vez,
calma en los canales 2–5 y tensión en los 6–9, empezando la tensión a 0):

```
compás 1    volume:0:6:0  volume:0:7:0  volume:0:8:0  volume:0:9:0
compás 5    volume:3:2:0:2000 ... volume:3:6:127:2000 ...  (con el 3 armado,
            en el compás 5 la calma se funde a 0 y la tensión sube, en 2 s)
```

O sin hooks, desde el juego en cualquier momento:
`GsFade(%0000000000111100,0,2000)` y `GsFade(%0000001111000000,127,2000)`.

## Formato: registros nuevos (GSEQ 1.1)

Versión menor 1. Una biblioteca de la fase 1 **sigue pudiendo tocar** un
fichero 1.1: salta los registros que no conoce y toca la música de forma
lineal, con sus bucles. Bit 1 de las marcas de cabecera: «usa hooks».

Todos son registros de control (`$FF`, orden, longitud VLQ, parámetros). Los
desplazamientos son dentro de los datos (3 bytes, como el del bucle) y los
tiempos en ms de la secuencia (4 bytes).

| Orden | Parámetros | Significado |
| --- | --- | --- |
| `$10` | `n` | **Marca** `n` (1–255) |
| `$20` | `n`, destino (3), tiempo del destino (4), `k`, `k` × (canal, nota, ms restantes (2)) | **Hook de salto.** Los `k` pares son las notas que suenan en ese punto y siguen sonando después (precalculadas): si se salta, la biblioteca les manda su Note Off a su tiempo. Si no se salta, no se usan |
| `$22` | `n`, canal, 0/1 | **Hook de capa:** silenciar o activar el canal |
| `$23` | `n`, canal, volumen, ms (2) | **Hook de volumen de la parte** (iMUSE 51), con fundido de `ms` (0 = de golpe) |
| `$24` | `n`, semitonos con signo, absoluto/relativo | Hook de transposición (iMUSE 49). Opcional |

`$11`–`$1F`, `$21`, `$25`–`$2F` y `$30`–`$4F` siguen reservados.

**Límites:** `k` ≤ 32 notas por salto (el conversor avisa y corta si hay más);
el destino tiene que ser el principio de un registro y no puede caer dentro de
un SysEx.

## Conversor (`tools/host/gseq.py`)

- Lee los eventos de texto de la tabla, resuelve cada `jump` a la posición en
  bytes y al tiempo de su `label`, y para cada `jump` calcula las notas que
  suenan en ese instante y cuánto les falta para su Note Off.
- Escribe los registros en su sitio en el orden de tiempo, con los empates
  resueltos así: en el mismo milisegundo, primero los Note Off, después los
  saltos (cierran lo anterior), después las etiquetas, después las marcas, las
  capas y los volúmenes (abren lo que sigue, así que también se ejecutan al
  llegar a esa etiqueta por un salto) y por último el resto. Así un salto al
  final de un compás no deja colgada la última nota ni se lleva la primera del
  compás siguiente. (Precisado el 17 de octubre al hacer la demostración.)
- Avisa de: `label` no definido o repetido, `jump` a sí mismo sin música en
  medio, más de 32 notas sonando en un salto, estado de canal distinto entre
  salto y destino, y capas sobre el canal 10 de un fichero MT-32 (es la
  percusión: se puede, pero que sea a propósito).
- `--report` añade la lista de etiquetas, hooks y marcas con sus tiempos, para
  que el programador del juego sepa qué números usar.
- **Ports iMUSE (más adelante):** otro extractor traduce las órdenes 48–53 y
  64 de los SysEx `$7D` (sin nibbles) a los mismos registros, resolviendo
  pista/pulso/tick a posición y tiempo. Mismo empaquetador, como en la fase 1.

## Biblioteca (`src/lib/gseq.s`)

Estado nuevo, unos 260 bytes en el banco (quedan unos 3 KB libres de 8 KB):

- Hook de salto armado y el de espera (2 bytes); hooks de capa y de volumen
  armados (2 bytes); máscara de canales silenciados (2 bytes).
- Última marca, contador de marcas y un salto pendiente de marca (3 bytes).
- Tabla de Note Off pendientes: 32 × 4 bytes (canal, nota, tiempo de 16 bits
  relativo).
- Por canal: volumen de la parte y fundido en curso (destino, paso y tiempo
  del siguiente paso): 16 × 6 bytes.

Al pasar por cada registro nuevo:

- **Marca:** la guarda como «última marca» (la ve `gs_query`) y suma el
  contador. Si el juego dejó un salto para esa marca, lo ejecuta ahí.
- **Salto:** si el hook se ejecuta, apunta el cursor al destino (cambiando de
  banco si hace falta), pone el reloj de la secuencia en el tiempo del destino,
  mete los `k` Note Off en la tabla con su tiempo nuevo y encola CC64=0 en los
  canales usados. Desarma según el número. Si la tabla está llena, el Note Off
  sale al momento (mejor cortar una nota que dejarla colgada).
- **Capa:** si el hook se ejecuta, cambia la máscara; al silenciar un canal,
  manda CC123 y CC64=0 en ese canal. De un canal silenciado sale todo menos
  los Note On: así los cambios de programa y los controladores siguen
  llegando y el canal tiene el estado bueno al volver, sin que la biblioteca
  tenga que apuntar nada.
- **Volumen de la parte:** el CC7 que sale es el de la música multiplicado
  por el volumen de la parte (`MUL D,E` del Z80N). La biblioteca ya apunta el
  último CC7 de cada canal para la pausa; al cambiar el volumen de la parte
  reenvía el CC7 resultante. Pausa, reanudación y parada lo respetan; la
  parada y `gs_start` devuelven todas las partes a 127.
- **Fundidos:** un paso cada 32 ms por canal, sólo si el valor cambia (como
  mucho unos 750 bytes/s con 8 canales fundiendo a la vez, la cuarta parte del
  cable). Un fundido a 0 puede terminar silenciando el canal, para que el
  MT-32 no gaste parciales en notas que no se oyen.
- **Note Off pendientes:** `gs_pump` los envía cuando vencen, antes que la
  música, con el mismo presupuesto de escrituras.

Llamadas nuevas:

| Rutina | Entrada | Efecto |
| --- | --- | --- |
| `gs_arm` | `B` = clase (0 salto, 1 capa), `A` = número | Arma un hook. En salto, el anterior pasa a espera. `A` = 0 desarma |
| `gs_jump_at_mark` | `A` = marca, `C` = número de hook | Cuando pase la marca, arma ese salto (iMUSE: orden encolada en una marca) |
| `gs_layer` | `A` = canal (0–15), `B` = 0/1 | Silencia o activa un canal ya, sin esperar a un hook |
| `gs_fade` | `HL` = máscara de canales, `A` = volumen (0–127), `DE` = ms, `B` bit 0 = silenciar al llegar a 0 | Funde el volumen de esas partes |
| `gs_goto` | `HL` = posición y tiempo de una etiqueta (del informe del conversor) | Salto inmediato: CC123 en los canales usados y sigue en el destino |

`gs_query` añade al bloque, detrás de lo que ya tiene, la última marca, el
contador de marcas y los dos hooks de salto armados (bloque de 10 a 14 bytes;
quien lea sólo 10 no nota nada). El enlace de ZX Basic gana `GsArm`,
`GsJumpAtMark`, `GsLayer`, `GsFade` y `GsGoto`.

## Pruebas

- **Conversor:** ficheros sintéticos con cada evento de la tabla; posiciones y
  Note Off precalculados comprobados con el decodificador; avisos.
- **Biblioteca en el arnés Z80:** salto tomado y no tomado; las notas que
  sonaban se apagan a su tiempo y no se ataca ninguna del destino; dos niveles
  de armado; números 1–127 frente a 128–255; marca con salto encolado; capa
  silenciada sin notas colgadas y con el programa correcto al volver; tabla de
  Note Off llena; fundidos (CC7 que salen, ritmo, interacción con pausa y
  CC7 de la música); un fichero 1.1 tocado por la biblioteca 1.0 suena
  lineal.
- **En el Next:** una canción de ejemplo con exploración, combate, una capa de
  percusión y dos variaciones que se mezclan, y un cliente de demostración que
  arma los hooks y lanza los fundidos con teclas.

## Implementación (17 de octubre de 2026)

Hecho en la rama `feat/m6-interactive`, probado en el simulador; falta oírlo
en el Next.

- **Conversor** (`tools/host/gseq.py`): lee `label:`, `jump:`, `mark:`,
  `layer:` y `volume:` de eventos marker o text del SMF, o como
  `"directive"` en la entrada JSON. Escribe además dos registros que la
  propuesta no tenía: **`$03` etiqueta** (en el destino; así el delta del
  registro siguiente cuenta desde ella, como `$02` en los bucles) y **`$04`
  tabla de etiquetas** (el primer registro: número y, por etiqueta, posición y
  tiempo), que usa `gs_goto`. Imprime las etiquetas con su índice y los hooks
  de salto, y los pone en el informe JSON. Un fichero sin directivas sale
  igual que antes (1.0).
- **Biblioteca** (`src/lib/gseq.s`): todo lo de la tabla de llamadas. Notas:
  - Los Note Off pendientes y los fundidos van con un reloj propio
    (`gs_clock`) que no retrocede con bucles y saltos y se para en la pausa.
  - Si la tabla de 32 Note Off está llena, el canal se corta (CC123 y
    CC64=0) en vez de perder el Note Off.
  - `gs_layer` y `GsLayer` devuelven la capa pero no tocan su volumen: tras
    un fundido a 0 con silencio, para volver hay que `GsLayer` y `GsFade`.
  - `gs_goto` recibe también la hora (`DE`), como `gs_pump`, y corta sólo los
    canales que usa la canción. Error `GS_ERR_LABEL` (8) si no hay esa
    etiqueta.
  - Tamaños: la biblioteca 4769 bytes sola, el banco `GSEQ*.BIN` 7590 de
    8192 (con `gs_send_long`), `.GSQ` 6442.
- **Banco y enlace de ZX Basic:** las llamadas nuevas son las entradas 12–16,
  en dirección del slot + 3 × n, **detrás de la firma** (+27) y de la entrada
  11 (`gs_send_long`, +33, publicada en 1.3.0), para que los cargadores de la
  1.0 sigan encontrando la firma; el banco dice versión 1.2 y `gseq.bas`
  devuelve `GS_ERR_LIBRARY` con un banco anterior. (Al escribirlas eran la
  9–13 a +3 × n + 6; se renumeraron al integrarlas tras la 1.3.0.) `gs_query` devuelve 14 bytes. `gseq.bas` añade `GsArm`,
  `GsJumpAtMark`, `GsLayer`, `GsFade`, `GsGoto` y `gsInfo(10–13)`.
- **Pruebas:** `tests/host/test_gseq_interactive.py` (conversor),
  `tools/ci/test_gseq_lib.py` (biblioteca en el simulador: 34 comprobaciones,
  incluido un salto entre bancos de 8 KB y un fichero 1.1 tocado por la
  biblioteca de la fase 1, que suena lineal) y `tools/ci/test_gseq_binding.py`
  (un programa de ZX Basic con el banco: `GsArm`, `GsFade`, `GsLayer` y el
  bloque de `GsQuery`).

- **Demostración:** `tools/host/make_interactive_demo.py` escribe
  `src/midi/INTERACT.MID` (General MIDI: calma con variación de tensión,
  puente, combate y salida, 38 s de música), y el paquete trae
  `midi/INTERACT.GSQ`. `.GSQ` reconoce las teclas cuando el fichero tiene
  hooks: 1 y 2 arman los saltos, 3 el hook de capa de la percusión, T funde
  calma y tensión en 2 s y D trae o calla la percusión al momento. El
  conversor avisa de que en un compás llega hasta 15 ms tarde por el cable
  (muchas notas a la vez); no se nota.

## Decisiones (Javier, 17 de octubre de 2026)

1. La sintaxis de los eventos de texto (`label:`, `jump:`, `mark:`, `layer:`,
   y `volume:` añadido para la mezcla) vale.
2. Lo que más interesa de iMUSE es el paso de una escena a otra, la mezcla.
   Por eso entran en la fase 2 el volumen por parte y los fundidos (mezcla de
   variaciones de una misma secuencia). La mezcla de dos canciones distintas
   necesita dos reproductores y queda para la fase 3; la transposición, si
   sobra tiempo.
3. Los saltos inmediatos pedidos por el guion cortan las notas en la fase 2;
   lo fino, en la fase 3.
