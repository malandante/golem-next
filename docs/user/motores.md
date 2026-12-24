# Golem: los motores de sonido

*English version: [engines.md](engines.md).*

## Introducción

El Golem tiene seis motores de sonido. Los tres clásicos son MT-32, FluidSynth y OPL3. La versión 1.5 añade otros tres: **MiniSynth**, un sintetizador analógico virtual; **DX7**, un Yamaha DX7 por FM; y **Drums**, una caja de ritmos. Además, un **mezclador** permite que suenen varios motores a la vez, uno por canal MIDI. Los tres nuevos y el mezclador necesitan el firmware golem-1.5.0 en la Pi y golem-next 1.5.0 en el Next.

| Motor | Qué es | Número en el protocolo (`SET_SYNTH`) | Bit de disponibilidad en `STATUS` |
| --- | --- | --- | --- |
| MT-32 | Roland MT-32 / CM-32L (Munt) | 0 | 0 |
| FluidSynth | General MIDI con SoundFonts | 1 | 1 |
| OPL3 | FM de Sound Blaster 16 (libADLMIDI) | 2 | 2 |
| MiniSynth | Analógico virtual de MiniSynth Pi | 3 | 3 |
| DX7 | Yamaha DX7 (Synth_Dexed) | 4 | 4 |
| Drums | Caja de ritmos, mapa de batería General MIDI | 5 | 5 |

Lo común a los tres motores nuevos:

- **Elegir el motor:** `.golem engine minisynth`, `dx7` o `drums` desde el Next, o `default_synth = minisynth`, `dx7` o `drums` en `mt32-pi.cfg`.
- **El sonido o kit:** `.golem patch <n>`, que equivale a un Program Change. Con el DX7 se añade `.golem cartridge <n>`.
- **Consultar:** `.golem status` dice el motor y su patch, cartucho o kit.
- **Guardar:** `.golem save` escribe el motor, el patch, el cartucho o kit y el mapa de canales en `golem.cfg`, en la tarjeta de la Pi. Ese fichero manda sobre `mt32-pi.cfg`.
- **Botón 2** de la Pi (si hay HAT): pasa al siguiente patch, voz o kit del motor activo.
- **Volumen general:** `.golem set volume`, como en los otros motores. Cada motor tiene además un `gain` en `mt32-pi.cfg` para igualar su nivel con el resto.
- **CPU:** cada motor que suena gasta CPU de la Pi. El número de voces (`voices`) es el límite de notas a la vez; si se supera, se reaprovecha la voz de la nota más antigua.

## MT-32

El motor MT-32 emula el Roland MT-32 y el CM-32L con [Munt](https://github.com/munt/munt), a partir de las ROM originales. Es el sonido de los juegos de Sierra, LucasArts y Origin de finales de los 80 y principios de los 90, y el motor por defecto del Golem.

### Características técnicas

| Característica | Valor |
| --- | --- |
| Síntesis | LA (Linear Arithmetic) de Roland: muestras PCM cortas combinadas con síntesis |
| Emulación | Munt (libmt32emu), a partir de las ROM del aparato real |
| Multitímbrico | 9 partes: 8 melódicas y una de ritmo |
| Polifonía | 32 parciales (cada nota usa de 1 a 4) |
| Timbres | 128 de la ROM y 64 en memoria, editables |
| Efecto | Reverb del MT-32: Room, Hall, Plate y Tap Delay |
| Modelos | MT-32 antiguo, MT-32 nuevo y CM-32L, según las ROM |

### ROM

El Golem no trae las ROM: hay que copiarlas a la carpeta `roms` de la tarjeta de la Pi. Tienen que ser completas, la de control y la de PCM de cada modelo. Con varias, `.golem rom` elige entre ellas.

| Juego de ROM | Orden | Para qué |
| --- | --- | --- |
| MT-32 antiguo | `.golem rom old` | La mayoría de juegos de la época, que se compusieron para él |
| MT-32 nuevo | `.golem rom new` | Juegos posteriores; algunos antiguos suenan distinto |
| CM-32L | `.golem rom cm32l` | La versión de ordenador, con efectos de sonido en la parte de ritmo |

### Canales

| Modo | Partes 1–8 | Ritmo | Orden |
| --- | --- | --- | --- |
| Estándar (`std`) | Canales 2–9 | Canal 10 | `.golem set channels std` |
| Alternativo (`alt`) | Canales 1–8 | Canal 10 | `.golem set channels alt` |

El estándar es el del MT-32 real: el canal 1 no suena. El alternativo sirve para teclados que solo tocan en el canal 1.

### Ajustes en `mt32-pi.cfg`

Sección `[mt32emu]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `rom_set` | `old`, `new`, `cm32l`, `any`, `all` | `old` | ROM al arrancar |
| `gain` | decimal | 1.0 | Nivel de salida |
| `reverb_gain` | decimal | 1.0 | Nivel de la reverb |
| `resampler_quality` | `none`, `fastest`, `fast`, `good`, `best` | `good` | Calidad de la conversión a la frecuencia de salida |
| `midi_channels` | `standard`, `alternate` | `standard` | Canales de las partes |
| `reversed_stereo` | `on`, `off` | `off` | Invierte izquierda y derecha |

Y en la sección `[system]`: `default_synth = mt32`, que es el valor por defecto.

### MIDI

Responde como un MT-32 real: notas con velocidad, Program Change por parte, pitch bend, modulación (CC 1), volumen (CC 7), panorama (CC 10), expresión (CC 11), sustain (CC 64) y los SysEx de Roland. Con estos últimos (DT1 para escribir y RQ1 para leer) se cambian timbres, patches, el ritmo, la reverb y los ajustes de cada parte, como hacen los juegos al cargar su música.

### Desde el Next

- `.golem engine mt32`: activa el motor. `.mt32 play` y `.mt32 note` lo activan solos.
- `.golem rom old` / `new` / `cm32l`: cambia de ROM.
- `.golem set channels std` / `alt`: canales de las partes.
- `.golem reset`: devuelve el MT-32 a su estado de fábrica, borrando lo que hayan cargado los SysEx.
- `.golem status`: muestra `engine MT32; ROM old; SoundFont 0`.
- `.golem save`: guarda motor, ROM y canales en `golem.cfg`.
- **MT32ED** (`MT32ED.NEX`): editor del MT-32 en el Next. Edita las 9 partes, los parciales de cada timbre y la reverb, recorre los timbres de la ROM y guarda y carga ficheros.
- `.gparam get 00 …` / `set 00 …`: lee y escribe la memoria del MT-32 con las direcciones de Roland, a través del protocolo de parámetros.

## FluidSynth

El motor FluidSynth toca General MIDI con SoundFonts: muestras grabadas de instrumentos reales, en ficheros `.sf2`. Es el motor para MIDI genérico, canciones General MIDI y juegos que no son de MT-32. Usa [FluidSynth](https://www.fluidsynth.org/).

### Características técnicas

| Característica | Valor |
| --- | --- |
| Síntesis | Reproducción de muestras (wavetable) con SoundFont 2 |
| Estándar | General MIDI: 16 canales, batería en el canal 10; Bank Select para las variaciones que traiga el SoundFont |
| Polifonía | 200 voces por defecto |
| Efectos | Reverb y chorus, con niveles por canal |
| SoundFont incluido | GeneralUser GS, con su perfil de efectos |
| SoundFonts | Hasta 128, elegidos por número |

### SoundFonts

Van en la carpeta `soundfonts` de la tarjeta de la Pi. Se numeran por orden alfabético desde 0, y `.golem soundfont <n>` cambia de uno a otro.

Cada SoundFont puede llevar un perfil de efectos: un fichero `.cfg` con el mismo nombre en la misma carpeta (`GeneralUser GS v1.511.cfg` junto a `GeneralUser GS v1.511.sf2`). Sus valores sustituyen a los de `[fluidsynth]` mientras ese SoundFont está activo. Admite `gain`, `polyphony`, `reverb`, `reverb_damping`, `reverb_level`, `reverb_room_size`, `reverb_width`, `chorus`, `chorus_depth`, `chorus_level`, `chorus_voices`, `chorus_speed` y `chorus_type` (`sine` o `triangle`).

### Ajustes en `mt32-pi.cfg`

Sección `[fluidsynth]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `soundfont` | 0–127 | 0 | SoundFont al arrancar |
| `polyphony` | número | 200 | Voces a la vez |
| `gain` | decimal | 0.2 | Nivel de salida |
| `reverb` | `on`, `off` | `on` | Reverb activada |
| `reverb_damping` | 0.0–1.0 | 0.0 | Amortiguación de agudos de la reverb |
| `reverb_level` | 0.0–1.0 | 0.9 | Nivel de la reverb |
| `reverb_room_size` | 0.0–1.0 | 0.2 | Tamaño de la sala |
| `reverb_width` | decimal | 0.5 | Anchura estéreo de la reverb |
| `chorus` | `on`, `off` | `on` | Chorus activado |
| `chorus_depth` | decimal | 8.0 | Profundidad del chorus |
| `chorus_level` | decimal | 2.0 | Nivel del chorus |
| `chorus_voices` | número | 3 | Voces del chorus |
| `chorus_speed` | Hz | 0.3 | Velocidad del chorus |

Y en la sección `[system]`: `default_synth = soundfont` para arrancar con este motor.

### MIDI

General MIDI completo: notas con velocidad, Program Change, Bank Select (CC 0 y 32), pitch bend con su rango (RPN 0), modulación (CC 1), volumen (CC 7), panorama (CC 10), expresión (CC 11), sustain (CC 64), envío a reverb (CC 91) y a chorus (CC 93), y el SysEx GM System On, que lo devuelve a su estado inicial.

### Desde el Next

- `.golem engine fluidsynth`: activa el motor. `.gm play` y `.gm note` lo activan solos.
- `.golem soundfont <0-127>`: cambia de SoundFont.
- `.golem set fx on` / `off`: reverb y chorus en todos los canales. `off` da un sonido seco, útil para tocar un teclado.
- `.golem reset`: manda GM System On.
- `.golem status`: muestra `engine FS; ROM …; SoundFont N`.
- `.golem save`: guarda motor, SoundFont y `fx` en `golem.cfg`.
- Protocolo de parámetros: el área 10, sección 02, lee y cambia los ajustes de efectos y polifonía.

## OPL3

El motor OPL3 es el chip FM Yamaha YMF262 de las Sound Blaster 16 y compatibles: el sonido MIDI de los juegos de PC de los 90. Toca General MIDI con bancos de instrumentos FM, y los juegos también pueden programar el chip directamente. Usa [libADLMIDI](https://github.com/Wohlstand/libADLMIDI) con el emulador Nuked OPL3.

### Características técnicas

| Característica | Valor |
| --- | --- |
| Síntesis | FM de 2 o 4 operadores, como el YMF262 |
| Emulador | Nuked OPL3 (exacto) o DOSBox (más ligero) |
| Chips | 1 por defecto, hasta 4 |
| Polifonía | 18 voces de 2 operadores por chip (o 6 de 4 operadores y 6 de 2) |
| Formas de onda | Las 8 del OPL3 |
| Estéreo | Por canal del chip: izquierda, derecha o los dos; en MIDI, panorama repartido por libADLMIDI |
| Bancos | 79 incluidos (0–78) y los del usuario desde el 79 |
| Instrumentos | 2 operadores, 4 operadores o pseudo-4 (dos voces de 2 operadores) |

### Bancos

Un banco es el juego de 128 instrumentos y la batería con que el OPL3 toca General MIDI. Cada juego de la época traía el suyo, así que la misma canción suena muy distinta según el banco.

| Banco | Origen |
| --- | --- |
| 0 | The Fat Man (AIL) |
| 58 | The Fat Man para Windows 9x, 2 operadores |
| 59 | The Fat Man para Windows 9x, 4 operadores |
| 72 | DMXOPL3 (el de arranque) |
| 0–78 | Todos los incluidos en libADLMIDI |
| 79 en adelante | Ficheros WOPL del usuario, en la carpeta `opl3` de la tarjeta de la Pi, por orden alfabético |

Los bancos propios se hacen o convierten con OPL3 Bank Editor. El Golem también lee WOPLX, su ampliación de WOPL con afinación fina y curva de velocidad por instrumento. Cambiar de banco corta las notas y devuelve los instrumentos al banco inicial.

### Parámetros de un instrumento

Se leen y escriben con el protocolo de parámetros (área 01). Un cambio vale para las notas siguientes.

| Grupo | Parámetros |
| --- | --- |
| Instrumento | Modo de voz (2, 4 o pseudo-4 operadores); vacío; percusión del modo ritmo; nota fija y su número; desplazamiento de nota de cada voz; desplazamiento de velocidad; desafinación de la segunda voz; realimentación (0–7) y conexión FM o AM de cada par; retardos de tecla pulsada y soltada; nombre (32 caracteres) |
| Por operador (×4) | Trémolo; vibrato; envolvente sostenida; KSR; multiplicador (0–15); KSL; nivel total (0–63); ataque, caída, nivel de sostenido y relajación (0–15); forma de onda (0–7) |
| Solo WOPLX | Afinación fina de cada voz (cents); curva de velocidad |

### Acceso directo al chip

Un juego puede abrir una sesión y escribir los registros del OPL3 directamente (`OPL3_SESSION` y `OPL3_REG`), como haría con una Sound Blaster. Así puede tocar efectos o música propia sin pasar por MIDI.

### Ajustes en `mt32-pi.cfg`

Sección `[opl3]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `bank` | 0–78 | 72 | Banco incluido al arrancar |
| `emulator` | `nuked`, `dosbox` | `nuked` | Emulador del chip |
| `chips` | 1–4 | 1 | Chips emulados (18 voces de 2 operadores cada uno) |
| `gain` | decimal | 2.5 | Nivel de salida |

Y en la sección `[system]`: `default_synth = opl3` para arrancar con este motor.

### MIDI

General MIDI con el banco activo: notas con velocidad, Program Change, Bank Select (cuando el banco tiene varios), pitch bend, volumen (CC 7), panorama (CC 10), expresión (CC 11), sustain (CC 64) y batería en el canal 10.

### Desde el Next

- `.golem engine opl3`: activa el motor. `.opl3 play` y `.opl3 note` lo activan solos.
- `.golem bank <0-127>`: cambia de banco. `.opl3 play fichero.mid 72` elige el banco antes de tocar.
- `.golem status`: muestra `engine OPL3; bank 72; …`.
- `.golem save`: guarda motor y banco en `golem.cfg`.

## MiniSynth

MiniSynth es un sintetizador analógico virtual sustractivo: dos osciladores, un filtro paso bajo resonante, dos envolventes, tres LFO y reverb. Toca un solo sonido (patch) a la vez, polifónico, para todos los canales o para uno. Es el motor de [MiniSynth Pi](https://github.com/rsta2/minisynth), de R. Stange (GPL-3.0-or-later), adaptado al Golem.

### Características técnicas

| Característica | Valor |
| --- | --- |
| Síntesis | Sustractiva: VCO → VCF → VCA, con reverb al final |
| Osciladores | 2 por voz, con la misma forma de onda; el segundo se puede desafinar hasta ±1 semitono |
| Formas de onda | Senoide, cuadrada, diente de sierra, triangular, pulso del 12,5 %, pulso del 25 % y ruido blanco (este último solo en los osciladores) |
| Filtro | Paso bajo resonante, con su propia envolvente ADSR y su LFO |
| Amplificador | Con su propia envolvente ADSR y su LFO |
| LFO | 3: tono (vibrato), filtro y volumen (trémolo) |
| Efecto | Reverb (Dattorro) |
| Polifonía | 16 voces por defecto, configurable de 1 a 32 |
| Robo de voces | Se reaprovecha la voz de la nota más antigua |
| Patches | 48 (0–47), cada uno un fichero de texto en la tarjeta de la Pi |
| Pitch bend | ±2 semitonos |
| Velocidad | Escala las dos envolventes (filtro y volumen) |

Cambios del Golem frente a MiniSynth Pi: todas las voces van en el núcleo de audio; los osciladores guardan la fase fraccionaria, así que no se desafinan en los agudos (en el original, C8 salía unos 70 cents alto); el filtro se mantiene por debajo de Nyquist a cualquier frecuencia de muestreo; y se añaden pedal de sustain, pitch bend, robo de la nota más antigua y los mensajes de reset (CC 120, 121 y 123).

### Patches incluidos

El Golem trae seis patches de ejemplo de MiniSynth Pi. Un patch sin fichero suena con los valores por defecto.

| Patch | Nombre | Autor | Carácter |
| --- | --- | --- | --- |
| 0 | DIGI-PIANO | rsta2 | Piano digital: pulso del 25 %, filtro y volumen que caen en 3 s |
| 1 | (sin fichero) | — | Sonido por defecto: cuadrada, filtro al 80 % |
| 2 | CHIPTUNE80 | Baggypants | Cuadrada con vibrato rápido, estilo chip de los 80 |
| 3 | POLY-BRASS | Baggypants | Metales: diente de sierra con ataque de filtro |
| 4 | PIPE-ORGAN | Baggypants | Órgano: senoide con vibrato suave, filtro abierto |
| 5 | STRNG-MACH | Baggypants | String machine: pulso del 12,5 % con vibrato lento |
| 6 | SPACE-PAD | Baggypants | Pad: triangular, filtro con mucha resonancia y ataque lento |
| 7–47 | libres | — | Para patches propios |

### Ajustes en `mt32-pi.cfg`

Sección `[minisynth]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `voices` | 1–32 | 16 | Notas a la vez |
| `gain` | decimal | 0.8 | Nivel de salida, para igualarlo con los otros motores |
| `patch` | 0–47 | 0 | Patch al arrancar |

Y en la sección `[system]`: `default_synth = minisynth` para arrancar con este motor.

### Parámetros de un patch

Cada patch es un fichero `patchN.txt` (de `patch0.txt` a `patch47.txt`) en la carpeta `minisynth` de la tarjeta de la Pi, con líneas `Clave=Valor`. Es el formato de MiniSynth Pi, así que sus ficheros valen tal cual. Las líneas `Version`, `Name`, `Author` y `Comment` son informativas. Un valor fuera de rango se ignora.

| Grupo | Clave | Rango | Por defecto | Unidad |
| --- | --- | --- | --- | --- |
| VCO | `VCOWaveform` | 0–6 | 1 (cuadrada) | 0 senoide, 1 cuadrada, 2 sierra, 3 triangular, 4 pulso 12,5 %, 5 pulso 25 %, 6 ruido |
| VCO | `VCODetune` | 0–200 | 100 | 100 = sin desafinar; 0 = −1 semitono, 200 = +1 semitono (segundo oscilador) |
| VCO | `VCOModulationVolume` | 0–100 | 0 | Profundidad del vibrato, % |
| LFO del VCO | `LFOVCOWaveform` | 0–5 | 0 (senoide) | Mismas formas que el VCO, sin ruido |
| LFO del VCO | `LFOVCOFrequency` | 1–35 | 20 | Hz |
| VCF | `VCFCutoffFrequency` | 10–100 | 80 | % |
| VCF | `VCFResonance` | 0–100 | 50 | % |
| VCF | `VCFModulationVolume` | 0–100 | 0 | Profundidad del LFO del filtro, % |
| LFO del VCF | `LFOVCFWaveform` | 0–5 | 0 | Forma de onda |
| LFO del VCF | `LFOVCFFrequency` | 5–50 | 20 | Décimas de Hz (0,5–5 Hz) |
| Envolvente del VCF | `EGVCFAttack` | 0–2000 | 0 | ms |
| Envolvente del VCF | `EGVCFDecay` | 100–10000 | 4000 | ms |
| Envolvente del VCF | `EGVCFSustain` | 0–100 | 100 | % |
| Envolvente del VCF | `EGVCFRelease` | 0–5000 | 1000 | ms |
| VCA | `VCAModulationVolume` | 0–100 | 0 | Profundidad del trémolo, % |
| LFO del VCA | `LFOVCAWaveform` | 0–5 | 0 | Forma de onda |
| LFO del VCA | `LFOVCAFrequency` | 5–50 | 20 | Décimas de Hz (0,5–5 Hz) |
| Envolvente del VCA | `EGVCAAttack` | 0–2000 | 100 | ms |
| Envolvente del VCA | `EGVCADecay` | 100–10000 | 4000 | ms |
| Envolvente del VCA | `EGVCASustain` | 0–100 | 100 | % |
| Envolvente del VCA | `EGVCARelease` | 0–5000 | 100 | ms |
| Reverb | `ReverbDecay` | 0–50 | 20 | Duración de la cola |
| Reverb | `ReverbVolume` | 0–30 | 0 | Cantidad de reverb (0 = sin reverb) |
| Sinte | `SynthVolume` | 0–100 | 50 | Volumen del patch, % |
| Sinte | `MIDIChannel` | 0–16 | 0 | 0 = todos los canales; 1–16 = solo ese canal |

### MIDI

| Mensaje | Efecto |
| --- | --- |
| Note On / Off | Toca y suelta, con velocidad |
| Program Change 0–47 | Cambia de patch (en el canal del patch) |
| Pitch bend | ±2 semitonos |
| CC 7 / CC 11 | Volumen / expresión del canal, encima del volumen del patch (curva General MIDI; 100 y 127 al empezar) |
| CC 64 | Pedal de sustain |
| CC 71 | Resonancia del filtro |
| CC 74 | Corte del filtro |
| CC 91 | Cantidad de reverb |
| CC 94 | Desafinación del segundo oscilador |
| CC 120 / 123 | All Sound Off / All Notes Off |
| CC 121 | Reset All Controllers (sustain y pitch bend a cero, expresión a 127) |

Los CC 71, 74, 91 y 94 cambian el patch activo mientras suena; no se guardan en su fichero. El GM System On (lo manda `.golem reset` y antes de cada canción) devuelve volumen y expresión a 100 y 127.

### Desde el Next

- `.golem engine minisynth`: activa el motor.
- `.golem patch <0-47>`: cambia de patch.
- `.golem status`: muestra `engine MiniSynth; patch N`.
- `.golem save`: guarda motor y patch en `golem.cfg`.

## DX7

El motor DX7 es un Yamaha DX7 de síntesis FM. Cada uno de los 16 canales MIDI es un DX7 completo, con su propia voz, así que una canción puede usar 16 sonidos distintos a la vez. Usa [Synth_Dexed](https://github.com/probonopd/Synth_Dexed), el motor de Dexed y MiniDexed (GPL-3.0), y lee los cartuchos originales del DX7.

### Características técnicas

| Característica | Valor |
| --- | --- |
| Síntesis | FM de 6 operadores, como el DX7 |
| Motor FM | MSFA (Music Synthesizer for Android), el de Dexed |
| Algoritmos | Los 32 del DX7 |
| Multitímbrico | 16 partes, una por canal MIDI, cada una con su voz |
| Polifonía | 16 voces por canal por defecto, configurable de 1 a 32 |
| Voces | Cartuchos de DX7 de 32 voces (`.syx`), hasta 128 cartuchos |
| Programas | 128 por canal: las 32 voces del cartucho del canal y las de los tres cartuchos siguientes |
| Pitch bend | 2 semitonos por defecto; se cambia con RPN 0 |
| Controladores de expresión | Rueda de modulación, breath, pedal de expresión (foot) y presión de canal |
| Sin cartuchos | Todos los canales tocan INIT VOICE: una senoide, el operador 1 solo |

### Cartuchos

El Golem no trae ningún cartucho. Se copian a la carpeta `dx7` de la tarjeta de la Pi como ficheros `.syx` de 32 voces (volcado SysEx de 4104 bytes, o los 4096 bytes de las voces). Se numeran por orden de nombre, de 0 a 127. Para fijar su número conviene llamarlos `000_nombre.syx`, `001_nombre.syx`, como en MiniDexed, cuyos ficheros valen tal cual.

Al cargarlos, el Golem ajusta cada valor a los rangos del DX7: un cartucho dañado no cuelga el motor. Los que no valen aparecen en el log de arranque de la Pi.

### Parámetros de una voz

Una voz de DX7 tiene 155 parámetros. No se editan en el Golem: se crean con un editor de DX7 (Dexed en el PC, por ejemplo) y llegan como cartucho o por SysEx.

| Grupo | Parámetros |
| --- | --- |
| Por operador (×6) | Envolvente de 4 tiempos y 4 niveles; escalado de nivel por teclado (punto de corte, profundidad y curva a cada lado); escalado de tiempos por teclado; sensibilidad a la modulación de amplitud y a la velocidad; nivel de salida; modo de frecuencia (proporcional o fija); frecuencia gruesa y fina; desafinación |
| Envolvente de tono | 4 tiempos y 4 niveles |
| Estructura | Algoritmo (1–32), realimentación (0–7), sincronía de osciladores |
| LFO | Velocidad, retardo, profundidad de tono y de amplitud, sincronía y forma de onda (triangular, sierra descendente, sierra ascendente, cuadrada, senoide y muestreo aleatorio) |
| Voz | Sensibilidad del tono a la modulación, transposición y nombre (10 caracteres) |

### Ajustes en `mt32-pi.cfg`

Sección `[dx7]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `voices` | 1–32 | 16 | Notas a la vez en cada canal |
| `gain` | decimal | 1.0 | Nivel de salida, para igualarlo con los otros motores |
| `cartridge` | 0–127 | 0 | Cartucho de todos los canales al arrancar |
| `patch` | 0–127 | 0 | Programa de todos los canales al arrancar |

Y en la sección `[system]`: `default_synth = dx7` para arrancar con este motor.

### MIDI

Cada canal responde por separado:

| Mensaje | Efecto |
| --- | --- |
| Note On / Off | Toca y suelta, con velocidad |
| Program Change 0–127 | 0–31: voz del cartucho del canal; 32–127: voces de los tres cartuchos siguientes |
| Bank Select (CC 0 y 32) | Cartucho del canal (MSB × 128 + LSB), desde el siguiente Program Change; si no existe, se ignora |
| Pitch bend | 2 semitonos por defecto |
| RPN 0 (CC 101/100 y 6) | Rango del pitch bend |
| CC 1 | Rueda de modulación (tono y amplitud, como MiniDexed) |
| CC 2 | Breath |
| CC 4 | Pedal de expresión (foot) |
| CC 7 | Volumen del canal |
| CC 10 | Panorama |
| CC 11 | Expresión |
| CC 64 / 66 | Sustain / sostenuto |
| Presión de canal | Modulación, como la rueda |
| CC 120 / 123 | All Sound Off / All Notes Off |
| CC 121 | Reset All Controllers (mantiene el rango de pitch bend) |
| SysEx de Yamaha | El número de dispositivo es el canal: una voz (163 bytes) suena en ese canal; un cartucho (4104 bytes) sustituye al del canal en memoria; un cambio de parámetro (7 bytes) modifica la voz del canal |

### Desde el Next

- `.golem engine dx7`: activa el motor.
- `.golem cartridge <0-127>`: cartucho de todos los canales. Sin cartuchos en la tarjeta, da `command rejected`.
- `.golem patch <0-127>`: programa de todos los canales.
- `.golem status`: muestra `engine DX7; cartridge C; patch P`, o `engine DX7; patch P` sin cartuchos.
- `.golem channel 2 dx7`: el canal 2 en DX7 y el resto en el motor activo (ver Mezclador).
- `.golem save`: guarda motor, cartucho y programa en `golem.cfg`.

En la pantalla de la Pi (si la hay) aparece `CC:PPP NOMBRE`: cartucho, programa y nombre de la voz del canal 1.

## Drums

Drums es una caja de ritmos con el mapa de batería de General MIDI. Cada nota dispara un sonido completo (one-shot), sin esperar al Note Off. Su kit 0 es propio del Golem: lo genera por síntesis al arrancar la Pi, como las cajas de ritmos analógicas, así que no necesita nada en la tarjeta. Los kits del 1 en adelante son muestras WAV que pone el usuario.

Normalmente se usa para el canal 10 de una canción mientras otro motor toca el resto: `.golem channel 10 drums` (ver Mezclador). Como motor activo toca todos los canales.

### Características técnicas

| Característica | Valor |
| --- | --- |
| Tipo | Reproductor de sonidos de batería, uno por nota |
| Kit 0 | Síntesis al arrancar: 40 sonidos, notas 35–81 de General MIDI |
| Kits 1–31 | Carpetas de muestras WAV en la tarjeta de la Pi |
| Polifonía | 32 sonidos a la vez por defecto, configurable de 1 a 64 |
| Muestras | WAV PCM de 8 a 32 bits o coma flotante, mono o estéreo, a cualquier frecuencia (se remuestrean al cargar) |
| Memoria para muestras | 64 MB por defecto |
| Velocidad | Volumen al cuadrado de la velocidad, como el volumen de General MIDI |
| Panorama | Cada sonido tiene su sitio en el estéreo (los toms de grave a la izquierda a agudo a la derecha) y el CC 10 lo desplaza |
| Cortes | La misma nota otra vez corta la anterior con un fundido de 5 ms; el charles cerrado (42) y el de pedal (44) cortan el abierto (46) |

### Kit 0: los sonidos

| Nota | Sonido | Nota | Sonido |
| --- | --- | --- | --- |
| 35 | Bombo acústico (largo) | 59 | Ride 2 |
| 36 | Bombo | 60 | Bongó agudo |
| 37 | Side stick | 61 | Bongó grave |
| 38 | Caja | 62 | Conga aguda apagada |
| 39 | Palmas | 63 | Conga aguda abierta |
| 40 | Caja eléctrica (corta) | 64 | Conga grave |
| 41 | Tom de suelo grave | 65 | Timbal agudo |
| 42 | Charles cerrado | 66 | Timbal grave |
| 43 | Tom de suelo agudo | 67 | Agogó agudo |
| 44 | Charles de pedal | 68 | Agogó grave |
| 45 | Tom grave | 69 | Cabasa |
| 46 | Charles abierto | 70 | Maracas |
| 47 | Tom medio grave | 75 | Claves |
| 48 | Tom medio agudo | 76 | Wood block agudo |
| 49 | Crash | 77 | Wood block grave |
| 50 | Tom agudo | 80 | Triángulo apagado |
| 51 | Ride | 81 | Triángulo abierto |
| 52 | China |  |  |
| 53 | Campana del ride |  |  |
| 54 | Pandereta |  |  |
| 55 | Splash |  |  |
| 56 | Cencerro |  |  |
| 57 | Crash 2 |  |  |

No tienen sonido en el kit 0 las notas 58 (vibraslap), 71–72 (silbatos), 73–74 (güiro) y 78–79 (cuíca), ni las que quedan fuera de 35–81.

### Kits propios

Cada kit es una carpeta dentro de la carpeta `drums` de la tarjeta de la Pi. Los kits se numeran del 1 al 31 por orden de nombre de carpeta. Dentro, un WAV por nota, con el número de la nota al principio del nombre: `36_kick.wav`, `38_snare.wav` o simplemente `36.wav`.

Una nota que falte en un kit suena con la del kit 0. Un WAV en un formato que no se lee (ADPCM, por ejemplo) aparece en el log de arranque y se ignora. Cuando las muestras llenan el límite de memoria (`memory`), los kits que no caben ya no se cargan; el log lo avisa.

### Ajustes en `mt32-pi.cfg`

Sección `[drums]`:

| Ajuste | Valores | Por defecto | Qué hace |
| --- | --- | --- | --- |
| `voices` | 1–64 | 32 | Sonidos a la vez |
| `gain` | decimal | 0.6 | Nivel de salida, para igualarlo con los otros motores |
| `kit` | 0–31 | 0 | Kit de todos los canales al arrancar |
| `memory` | MB | 64 | Memoria máxima para las muestras de los kits |

Y en la sección `[system]`: `default_synth = drums` para arrancar con este motor.

### MIDI

| Mensaje | Efecto |
| --- | --- |
| Note On | Dispara el sonido de la nota, más fuerte con más velocidad |
| Note Off | Nada: el sonido sigue hasta el final |
| Program Change | Kit del canal, si existe uno con ese número |
| CC 7 | Volumen del canal |
| CC 10 | Panorama, sumado al sitio de cada sonido |
| CC 11 | Expresión |
| CC 120 | All Sound Off |
| CC 121 | Reset All Controllers |

### Desde el Next

- `.golem engine drums`: activa el motor (toca todos los canales).
- `.golem channel 10 drums`: solo el canal 10 en la caja de ritmos, lo normal para una canción.
- `.golem patch <0-31>`: con la batería activa, cambia el kit.
- `.golem status`: muestra `engine Drums; kit N`.
- `.golem save`: guarda motor y kit en `golem.cfg`.

En la pantalla de la Pi (si la hay) aparece `Kit NN nombre`.

## Mezclador

El mezclador hace que varios motores suenen a la vez, uno por canal MIDI. Cada canal puede tener un motor propio; los que no tienen ninguno siguen al motor activo (el de `.golem engine`). Por ejemplo, una canción General MIDI con el MT-32 activo, el canal 1 en MiniSynth y la batería del canal 10 en Drums.

### Cómo funciona

- Suenan el motor activo y todos los que tienen al menos un canal asignado. Su salida se suma y se recorta a fondo de escala, para que no desborde.
- Notas, controladores y Program Change de un canal van solo a su motor. Los mensajes de sistema y los SysEx llegan a todos los motores.
- Cambiar un canal de motor con una nota sonando no deja la nota colgada.
- Cada motor que suena gasta CPU de la Pi: con varios motores pesados a la vez (MT-32, FluidSynth y DX7, por ejemplo) hay que comprobar que no corte.

### Desde el Next

| Orden | Efecto |
| --- | --- |
| `.golem channel <1-16> <motor>` | Asigna el canal a `mt32`, `fluidsynth`, `opl3`, `minisynth`, `dx7` o `drums` |
| `.golem channel <1-16> default` | Devuelve el canal al motor activo |
| `.golem channel <1-16>` | Muestra el motor del canal |
| `.golem save` | Guarda el mapa de canales en `golem.cfg` |

Asignar un canal a un motor que no está disponible (el MT-32 sin ROMs, por ejemplo) da error.

### En `mt32-pi.cfg`

Sección `[golem]`, ajuste `channel_engines`: una lista de `canal:motor` separada por comas. Los nombres son los de `default_synth`: `mt32`, `soundfont`, `opl3`, `minisynth`, `dx7` y `drums`. Por ejemplo:

```
channel_engines = 1:minisynth, 10:drums
```

Los canales que no aparecen siguen al motor activo. `.golem save` escribe esta misma línea en `golem.cfg`.

### En el protocolo

`SET_PARAMETER` 10 a 1F corresponde a los canales 1 a 16. El valor es el número de motor de `SET_SYNTH` (0 MT-32, 1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 Drums) o 0F para seguir al motor activo; 7F consulta sin cambiar nada.

### Ejemplos

| Qué se quiere | Órdenes |
| --- | --- |
| Canción General MIDI en MT-32 con batería sintética | `.golem engine mt32`, `.golem channel 10 drums` |
| Melodía en MiniSynth sobre una base de FluidSynth | `.golem engine fluidsynth`, `.golem channel 1 minisynth` |
| Bajo y pads FM con batería | `.golem engine dx7`, `.golem channel 10 drums` |
| Volver a un solo motor | `.golem channel <n> default` en cada canal asignado, y `.golem save` |
