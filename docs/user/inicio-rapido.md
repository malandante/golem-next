# Golem: inicio rápido

*De la caja al primer sonido en unos 20 minutos. La guía completa es
[guia.md](guia.md). English version: [quickstart.md](quickstart.md).*

El Golem es una Raspberry Pi que toca la música MIDI del ZX Spectrum Next: un
MT-32, un sintetizador General MIDI (FluidSynth) y el chip FM de una Sound
Blaster (OPL3). El Next le manda el MIDI por el Golem Link y recibe el sonido
por el mismo enlace, así que sale por el HDMI del Next como siempre.

> **Bajo tu responsabilidad.** El Golem Link va en un conector interior del
> Next: el Next se abre una vez y se vuelve a cerrar, y todo es reversible.
> Sigue los pasos con cuidado. Lo usas por tu cuenta y riesgo: el software y
> estas instrucciones no tienen garantía, y los autores no se hacen
> responsables de ningún daño.

## Qué necesitas

- Un ZX Spectrum Next con NextZXOS.
- Una Raspberry Pi 4 (basta con 1 GB) o Pi 3 con **su propia fuente de
  alimentación** (para una Pi 4, la oficial USB-C de 5,1 V y 3 A). El Next no
  la alimenta.
- Una tarjeta microSD para la Pi (cualquier tamaño, FAT32).
- El enlace entre los dos: el **Golem Link** (dos placas pequeñas, su
  cable y cuatro soportes de plástico, para los Next sin Pi Zero).
- Un destornillador para la base del Next y unos alicates de puntas planas,
  si tu Next lleva una Pi Zero.
- Opcional: las ROMs del MT-32 o del CM-32L, para el sonido MT-32. No se
  incluyen: las pones tú. Sin ellas funcionan igual FluidSynth (General MIDI,
  con el SoundFont GeneralUser GS que ya viene en la tarjeta) y el OPL3.

## Parte 1. Hardware: el Golem Link

> **Todo apagado y desenchufado mientras trabajas.** Nunca conectes ni
> desconectes el enlace con el Next o la Pi encendidos.

Dos placas iguales del tamaño de una Pi Zero y un cable corto de mini-HDMI a
mini-HDMI. Una placa ocupa el sitio de la Pi Zero del Next; la otra va en el
conector GPIO de la Pi. El cable lleva solo señales y masa: el Next y la Pi
siguen con sus fuentes, sin nada que cortar ni aislar. Lleva también la
línea del sonido del Next hacia la Pi (el montaje VGA, apartado 2 de la guía).

> **El cable no es HDMI.** Es un cable mini-HDMI solo por sus clavijas. Nunca
> enchufes una pantalla, una tele ni nada más a una placa del Golem Link, ni
> el cable del Golem Link a una pantalla.

Las fotos son de una placa Issue 4, con el panel trasero arriba; las demás
placas del Next son iguales en esta zona. Todo es reversible.

1. **La base.** Da la vuelta al Next y quita los tornillos de su base; luego
   levántala.

   ![El Next boca abajo: la base y sus tornillos](img/golem-link/7-base-screws.jpg)
2. **Los tornillos de la placa.** Dentro, la placa del Next vista por debajo,
   con la placa pequeña de la SD al lado. Quita los cuatro tornillos de la
   placa principal y los cuatro de la placa de la SD, ocho en total, y así no
   hace falta desenchufar la de la SD. Guárdalos aparte: vuelven los mismos
   ocho.

   ![La placa por debajo: cuatro tornillos en la principal, cuatro en la de la SD](img/golem-link/6-board-screws.jpg)
3. **Da la vuelta a la placa** hacia el teclado, con cuidado, y **desenchufa
   las tres membranas del teclado** (las de la foto): tira de cada una recta,
   sacándola de su conector por su extremo rígido, sin doblarla. El conector
   **Accelerator**, de 2×20, está en el borde trasero, donde va la Raspberry
   Pi Zero (no el J15).

   ![La placa dada la vuelta: las tres membranas del teclado que hay que desenchufar, el conector Accelerator detrás](img/golem-link/5-open.jpg)
4. **Quita la Pi Zero, si hay una.** La sujetan remaches de plástico con una
   punta de arpón partida: cierra cada punta con unos alicates de puntas
   planas y saca la Zero de los remaches y, recta hacia arriba, del
   conector. Los remaches se quedan. Guarda la Zero: volviéndola a poner, el
   Next queda como estaba.

   **Si tu Next no tiene Pi Zero** (sin Accelerator), no tiene remaches:
   usa los soportes del kit. Mete tres en los agujeros de la placa del Next
   que rodean el conector Accelerator, donde irían los de la Zero, y
   apriétalos hasta que hagan clic por debajo. El cuarto agujero no se usa:
   uno de los minijacks lo tapa en parte. El cuarto soporte es de repuesto.

   ![La Pi Zero en el conector Accelerator](img/golem-link/1-zero.jpg)
   ![Cerrando la punta de un remache con alicates de puntas planas](img/golem-link/2-rivet.jpg)
   ![La Zero fuera: el conector y los remaches](img/golem-link/3-zero-out.jpg)
5. **Pon una placa del Golem Link en su lugar,** en la misma posición que la
   Zero: su conector mini-HDMI hacia el panel trasero, donde estaba el de la
   Zero, y sus agujeros sobre los remaches. Apriétala recta hasta el fondo,
   sin ninguna patilla fuera, hasta que las puntas de los remaches asomen y
   la sujeten como sujetaban la Zero.

   ![El Golem Link en el conector Accelerator, su conector hacia el panel trasero](img/golem-link/4-golem-link.jpg)
6. **Cierra el Next** al revés: las tres membranas enchufadas de nuevo, rectas
   y hasta el fondo, la placa otra vez en su sitio, sus ocho tornillos (ni
   uno más ni uno menos), la base. El conector del Golem Link
   queda frente a la abertura del panel trasero.
7. **En la Pi,** pon la otra placa en su conector GPIO de 40 patillas, la
   patilla 1 en la patilla 1: la placa queda encima de la Pi y su conector
   mini-HDMI en el extremo del conector más alejado de los puertos USB. Una
   Pi desnuda, o una carcasa que deje las 40 patillas al aire para que la
   placa entre hasta el fondo.
8. **El cable** de la placa del Next (por la abertura del panel) a la placa
   de la Pi. Los dos extremos son iguales.

## Parte 2. Software

### La tarjeta de la Pi

1. Descarga la última versión del firmware Golem, `mt32-pi-golem-x.y.z.zip`:
   <https://github.com/malandante/mt32-pi/releases/latest>.
2. Descomprímelo en una microSD vacía formateada en FAT32, en la raíz. Nada
   más: la tarjeta no se graba como imagen, así que no hacen falta Raspberry
   Pi Imager, balenaEtcher ni ningún fichero de imagen.
3. Opcional: copia las ROMs del MT-32 o del CM-32L en `roms/`. Cada
   sintetizador necesita dos: la **ROM de control** (su programa) y la **ROM
   PCM** (sus sonidos muestreados). Los nombres de los ficheros dan igual.
   Tamaños de las ROMs completas:

   | ROM | Tamaño |
   | --- | --- |
   | Control del MT-32, versiones 1.xx («old») | 64 KB |
   | Control del MT-32, versiones 2.xx («new») | 128 KB |
   | Control del CM-32L | 64 KB |
   | PCM del MT-32 | 512 KB |
   | PCM del CM-32L | 1 MB |

   Dos cosas a vigilar:

   - **Solo ROMs completas.** En el sintetizador real algunas ROMs están
     repartidas en dos chips, y muchas colecciones las guardan además como
     dos medios ficheros, llamados por ejemplo `…_a` y `…_b`, o `…_h` y
     `…_l`, cada uno de la mitad del tamaño de la tabla. El Golem no admite
     mitades: copia solo el fichero completo.
   - **Una ROM de control por juego.** El Golem tiene tres juegos: MT-32
     «old», MT-32 «new» y CM-32L. Copia como mucho una ROM de control de cada
     uno (por ejemplo `mt32_ctrl_1_07.rom`, `mt32_ctrl_2_07.rom` y
     `cm32l_ctrl_1_02.rom`), con las ROMs PCM. Con varias del mismo juego
     puede elegir una que no querías. No copies una colección de ROMs
     entera.

   Otros SoundFonts van en `soundfonts/`.
4. Pon la tarjeta en la Pi. No hay nada que editar: viene preparada para el
   Golem.

*Solo si tu firmware es golem-1.3.0 o anterior* (desde golem-1.4.0 ya viene
hecho):

- Abre `mt32-pi.cfg` en la tarjeta con un editor de texto, busca la línea
  `output_device = pwm` y cámbiala por `output_device = i2s`. Sin eso, la Pi
  manda su sonido a su propia salida de auriculares en lugar de al Next.
- Esa tarjeta salió sin su SoundFont: descarga GeneralUser GS de
  <https://www.schristiancollins.com/generaluser.php> y copia su fichero
  `.sf2` en `soundfonts/`.

Sin ROMs del MT-32 el Golem arranca con FluidSynth; sin SoundFont tampoco, con
el OPL3. No hay que cambiar nada: `.golem status` dice qué motor está activo.

### La tarjeta del Next

1. Descarga la última versión de golem-next, `golem-next-x.y.z.zip`:
   <https://github.com/malandante/golem-next/releases/latest>.
2. Copia sus carpetas `nextzxos`, `dot`, `docs` y `midi` en la raíz de la
   tarjeta del Next, mezclándolas con las que ya hay.
3. Instala el driver cada vez que arranca el Next: carga el programa de inicio
   (`LOAD "c:/nextzxos/autoexec.bas"`, o empieza uno nuevo si no existe),
   añade estas líneas y guárdalo con `SAVE "c:/nextzxos/autoexec.bas" LINE 10`
   (`LINE` y el número de su primera línea: sin él, el Next carga el programa
   al arrancar pero no lo ejecuta):

   ```
   10 .install "c:/nextzxos/GOLEM.DRV"
   20 .golem output golem
   ```

   La segunda línea activa desde el arranque el enlace de sonido del Next con
   la Pi (su puerto I²S). El sonido viaja por el cable del Golem: el de la Pi
   hacia el Next y, en el montaje VGA, el propio sonido del Next hacia la Pi.
   Al encender, el Next tiene ese enlace apagado hasta que una orden `.golem`
   lo usa: sin esta línea, un teclado en la Pi no suena hasta entonces, y en
   el montaje VGA tampoco el propio Next.

### Primer sonido

1. Enciende la Pi y después el Next. Dale a la Pi unos 10 segundos.
2. En el Next:

   ```
   .golem status
   ```

   Contesta con una línea que empieza por `Golem: engine`. Si dice
   «no answer», mira más abajo.
3. Una nota de prueba (nota 60, velocidad 100, 2 segundos) en el motor que
   está siempre, el OPL3, y en General MIDI (FluidSynth, con el SoundFont que
   viene en la tarjeta):

   ```
   .opl3 note 60 100 2
   .gm note 60 100 2
   ```

   Si pusiste las ROMs del MT-32 en la tarjeta de la Pi, prueba también ese
   motor:

   ```
   .mt32 note 60 100 2
   ```

   Sin ROMs contesta «Golem: command rejected by Golem»: el MT-32 no está
   disponible, y lo demás funciona igual.
4. Toca la demo, la *Danza del Hada de Azúcar* de Chaikovski (unos dos
   minutos, secuenciada por Javier Aguilar para General MIDI), en cada
   motor:

   ```
   .gm play c:/midi/SUGARPLM.MID
   .opl3 play c:/midi/SUGARPLM.MID
   ```

   Después cualquier fichero MIDI tuyo, eligiendo el motor:
   `.mt32 play cancion.mid` para música de MT-32 (la mayoría de los juegos de
   PC de 1988-1992), `.gm play` o `.opl3 play` para General MIDI. SPACE lo
   para.
5. Ayuda en el Next: `.guide golem`.

## Si no funciona

**«Golem: GOLEM.DRV missing or incompat.»** El driver no está instalado, así
que las órdenes no pueden hablar con la Pi. Ejecuta a mano
`.install "c:/nextzxos/GOLEM.DRV"` y comprueba que la línea está en tu
autoexec, para que se instale en cada arranque.

**`.golem status` dice «no answer».** El Next mandó su pregunta y no volvió
nada. Por orden:

- La Pi está encendida y ha tenido unos 10 segundos para arrancar.
- Su tarjeta lleva el firmware Golem (`mt32-pi-golem-…`), no el mt32-pi
  original, que no contesta.
- El Golem Link: las dos placas metidas rectas y hasta el fondo, sin ninguna
  patilla fuera (la de la Pi, la patilla 1 en la patilla 1), y el cable bien
  enchufado en las dos.

**El LED rojo de la Pi parpadea.** Su fuente de alimentación se queda corta y
la Pi se reinicia o pierde MIDI. Usa la oficial.

**`.golem status` contesta, pero no suena nada.** La Pi recibe el MIDI pero
su sonido no te llega:

- La Pi tiene que mandar su sonido al Next. En `mt32-pi.cfg`, sección
  `[audio]`, la línea debe ser `output_device = i2s` (así viene desde
  golem-1.4.0). Con `pwm` o `hdmi` el sonido sale por las salidas de la
  propia Pi. Desde golem-1.5.0, `.golem status` lo dice en su última línea:
  tiene que poner «audio to Next (I2S)».
- Se ha ejecutado la línea del autoexec `.golem output golem` (o cualquier
  orden `.golem`), para que el Next recoja el sonido de la Pi.
- El volumen de la tele o del amplificador conectados al HDMI del Next, y el
  volumen del propio Golem: `.golem set volume 100`.

**`.mt32` no suena, `.gm` y `.opl3` sí.** El MT-32 no arrancó: faltan sus
ROMs en `roms/` de la tarjeta de la Pi, falta una de las dos (la de control
o la PCM), o son medios ficheros (`_a`/`_b`, `_h`/`_l`) en lugar de ROMs
completas. Mira el paso 3 de «La tarjeta de la Pi».

**`.gm` no suena.** No hay SoundFont en `soundfonts/` de la tarjeta de la Pi.
golem-1.2.0 y golem-1.3.0 vinieron sin él: mira «La tarjeta de la Pi».

## Siguientes pasos

- `.golem set loud on` sube el Golem frente al sonido propio del Next.
- Con un monitor VGA (sin sonido), el Golem puede sacar también el sonido del
  Next: el Golem Link ya lleva la línea que hace falta. Mira la guía,
  «Conexión».
- La guía completa: [guia.md](guia.md).
