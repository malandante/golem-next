# ABI experimental de transporte `GOLEM.DRV`

*English version: [../driver-api.md](../driver-api.md).*

Estado: ABI 0.3 de trabajo para M2/M7. Los números de función pueden cambiar hasta
M6. El ID `$2D` es exclusivamente experimental: no está asignado por NextZXOS y
no debe publicarse como definitivo.

Aunque conserva el nombre histórico, este ABI transporta MIDI 1.0 genérico y
no depende de Munt ni de MT-32. Golem construye los mensajes de canal, SysEx y
órdenes administrativas encima de `WRITE`; el residente no interpreta esos
bytes. Véase [golem-architecture.md](../golem-architecture.md).

La llamada sigue `M_DRVAPI`: `C=ID`, `B=función` y `DE` contiene la longitud.
Para comandos punto el puntero entra por `HL`; para programas estándar/NEX entra
por `IX`, y NextZXOS entrega ese valor al driver en `HL`. Un cliente compilado
debe preservar `IX` si su runtime lo usa como frame pointer. Carry limpio indica
éxito; carry activo indica error y `A` contiene el código. `A=0` significa
función no soportada según la convención oficial.

| B | Operación | Entrada | Salida |
|---:|---|---|---|
| 0 | QUERY | — | `BC="MT"`, `DE=$0003`, `L` capacidades, `H` valor de NextReg `$0B` que escribirá `ACQUIRE` (0: conector del Accelerator) |
| 1 | ACQUIRE | — | Adquiere en exclusiva, configura UART Pi a 31250, 8N1 según NextReg `$11`, escribe NextReg `$0B` según `SET_OUTPUT` y, sólo con salida al conector, activa la recepción I²S de la Pi (NextReg `$A2=$D2`), que `RELEASE` deja activada |
| 2 | WRITE | `HL` buffer visible, `DE` longitud | `BC` aceptados, `HL` avanzado, `DE` restante |
| 3 | STATUS | — | `C`: bit 0 adquirido, bit 1 TX llena, bit 2 TX vacía, bit 3 RX con datos. `B`: byte de estado del UART (puerto `$133B`) tal cual; siempre del UART Pi |
| 4 | DRAIN_STATUS | — | `BC=$FFFF` si FIFO TX vacía; `0` si no |
| 5 | RELEASE | — | Libera y restaura el estado legible |
| 6 | READ | `HL` destino visible, `DE` capacidad | `BC` recibidos, `HL` avanzado, `DE` restante |
| 7 | SET_OUTPUT | `E`: 0 conector del Accelerator (Golem), 1 joystick izquierdo, 2 derecho | — ; `INVALID` si `E>2` |

`B` de `STATUS` (#17) es el estado del UART sin interpretar, con los bits de
[ports.txt](https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/-/raw/master/cores/zxnext/ports.txt):
bit 7 la línea de recepción está en *break* (a cero 20 bits o más; con la
Pi apagada no ocurre: la línea queda en reposo, comprobado el 2026-10-13), bit 6 error de trama o de paridad, bit 5 el siguiente byte recibido
llegó después de un error (trama o desbordamiento), bit 3 RX casi llena,
bit 2 RX desbordada. Los bits 6 y 2 se borran al leer el estado, y `WRITE`,
`READ` y `DRAIN_STATUS` también lo leen: `STATUS` sólo los ve si el error
ocurrió desde la última llamada. El bit 5 no se borra así: marca el byte
afectado hasta que se lee. Constantes `MT32_UART_RX_*` en `mt32_api.inc`.

`SET_OUTPUT` (#64) elige por dónde sale el UART de la Pi a partir del
siguiente `ACQUIRE`, y dura mientras el driver esté instalado (al instalarlo
vale 0). Con 1 o 2, `ACQUIRE` escribe NextReg `$0B` = `$A1` o `$B1` (modo E/S
de joystick, UART en ese puerto, UART de la Pi): Tx sale por la patilla 7 y Rx
entra por la 9. Con 0 escribe `$0B=0`. Con salida por joystick no toca `$A2`,
porque el sonido sale del sintetizador externo. `RELEASE` restaura `$A0`;
`$A2` y `$0B`, sólo con salida por joystick. Con salida al conector deja
`$A2=$D2`, para que el sonido de la Pi siga entrando entre programas (un
teclado conectado a la Pi suena aunque nadie use el driver, #107). Con salida por joystick lo deja en
modo UART: fuera de ese modo la patilla 7 lleva la interrogación del mando
Mega Drive (ráfagas de 4 pulsos a 0 de 9 µs cada ~2,3 ms, medido el
2026-10-15), que un sintetizador externo podría tomar por MIDI; en modo UART
queda en reposo, en alto. Mientras la salida sea por joystick, ese puerto no
funciona como joystick. `.golem output left|right` aplica el modo al momento
con un `ACQUIRE` y un `RELEASE`, y `.golem output golem` quita el modo UART
(`$A1`/`$B1`) de `$0B`. Un programa que vuelva a `SET_OUTPUT 0` por su cuenta
debe hacer lo mismo. Puede llamarse adquirido o no; un cambio con la sesión
abierta vale para la siguiente. Capacidad
`MT32_CAP_OUTPUT_SELECT` (`$0004`).

## Requisitos del llamador

- **ROM en MMU0/MMU1.** `RST $08` entra en la ROM de NextZXOS en `$0008`, así que
  durante la llamada `$0000-$3FFF` debe tener la ROM: NextReg `$50` y `$51` a
  `$FF`. Un programa que use esas ranuras para datos (un juego puede hacerlo) debe
  ponerlas a `$FF` antes de la llamada y devolver su mapeo después.
- **Puntero.** Comando punto: `HL`. Programa estándar o NEX: `IX`; NextZXOS lo
  entrega al driver en `HL`. El cliente guarda y restaura `IX` si su runtime lo
  usa (ZX Basic, por ejemplo).
- **Búferes.** Entre `$4000` y `$FFFF` y visibles con el mapeo de la llamada.
  Por debajo de `$4000` la función devuelve `INVALID`. `WRITE` y `READ` se
  detienen antes de pasar de `$FFFF` a `$0000`.
- **Registros.** `AF`, `BC`, `DE` y `HL` son de salida. El residente no toca
  `IX`, `IY` ni el juego alternativo. `MTSTATE` comprueba que `STATUS` los
  conserva a través de `M_DRVAPI`.
- **Interrupciones.** El driver no cambia `DI`/`EI` ni instala rutina IM1. No
  debe llamarse desde una rutina de interrupción: no es reentrante, y una
  interrupción que cambie `$153B` dentro de una llamada no está protegida.
- **Interrupción de cuadro (#10).** NextZXOS atiende `M_DRVAPI` con las
  interrupciones desactivadas, así que una llamada que coincide con la
  interrupción de cuadro la pierde. Medido en un Next por HDMI (`MTFRAME`,
  2026-10-05): la interrupción llega hacia la línea 247 a 50 Hz y la 223 a
  60 Hz, y una llamada la bloquea durante hasta 3–5 líneas (`STATUS`) o 11 líneas,
  unos 0,7 ms (`WRITE` de 16 bytes; 18 líneas antes de acortar los bucles en
  #53), a 3,5 MHz; a 28 MHz, 1–2 líneas. Un cliente
  que se sincronice con `HALT` o cuente cuadros con la interrupción debe hacer
  sus llamadas justo después de la interrupción y terminarlas antes de unas 20
  líneas previas a la siguiente (con margen, antes de la línea 220 a 50 Hz o 200
  a 60 Hz a 3,5 MHz). `.MT32` no depende de la interrupción: mide el tiempo con
  el raster.
- **UART.** Entre llamadas, el cliente o un tercero puede seleccionar el ESP:
  cada función vuelve a seleccionar la Pi y deja la selección como la encontró.
- **NextRegs.** Mientras está adquirido, el driver ha cambiado `$A0` (UART a la
  Pi), `$0B` (salida por joystick o ninguna) y, con salida al conector, `$A2`
  (I²S de la Pi). `RELEASE` los restaura, junto con el selector de NextReg,
  salvo `$0B` con salida por joystick, que se queda en modo UART, y `$A2`
  con salida al conector, que se queda en `$D2`.

Cambios de versión: [ABI_CHANGELOG.md](../../ABI_CHANGELOG.md).

`WRITE`, `STATUS`, `DRAIN_STATUS` y `READ` seleccionan el UART Pi al entrar y
restauran al salir la selección que tuviera el llamador, sin escribir bits del
divisor. Así, otro usuario del UART (por ejemplo, el ESP) puede cambiar la
selección entre llamadas sin desviar el MIDI. La ventana dentro de una misma
llamada no está protegida frente a interrupciones que cambien `$153B`.

`WRITE` no espera espacio, no retiene el puntero y acepta como máximo 16 bytes
por llamada. El cliente conserva y reintenta sólo el sufijo no aceptado; los
valores devueltos de `HL/DE` apuntan directamente a ese sufijo. El
buffer debe comenzar entre `$4000` y `$FFFF`; la llamada se detiene antes de
envolver a `$0000`.

`READ` tiene la misma semántica acotada: copia como máximo 16 bytes ya
presentes en la FIFO RX y retorna inmediatamente, incluido `BC=0`. Nunca lee
el puerto RX si el bit de disponibilidad está limpio, por lo que cero real no
se confunde con FIFO vacía. `HL/DE` describen el sufijo restante igual que en
`WRITE`. Las capacidades de `QUERY` son bit 0 escritura parcial y bit 1 RX no
bloqueante. La interpretación de ACK, transacciones y timeouts pertenece al
cliente Golem, no al residente.


Errores actuales: `1=ocupado`, `2=no adquirido`, `3=parámetro inválido`.

`MTSTRESS` es el cliente de presión separado. Con el plugin CSpect configurado
para declarar FIFO llena después del primer byte, exige observar una aceptación
parcial y al menos una llamada con `BC=0`, reintenta el mismo sufijo y verifica
por captura que los 20 bytes llegan una sola vez y en orden.

`MTAPIERR` valida `BUSY`, `NOT_ACQUIRED`, `INVALID`, `STATUS` y reacquisición;
sólo emite `F6` si todos los resultados coinciden. `MTNOID` comprueba el carry de
`M_DRVAPI` sin driver instalado. `MTCOLLIDE` y el señuelo `COLLIDE.DRV` verifican
que `.install` no reemplaza un propietario previo del ID experimental. Los
marcadores directos F4/F5 pertenecen sólo al arnés CSpect, no al ABI.

`MTSTATE` comprueba que `STATUS` preserva IX/IY y registros alternativos y que
el ciclo ACQUIRE/RELEASE restaura el selector NextReg, NextReg `$A0`,
MMU 4–7, selección UART y formato de trama, y que `$A2` vale `$D2` mientras el
driver está adquirido y después de `RELEASE`. Su oráculo exacto es `F3 01 F9`, incluido el
marcador posterior a la desinstalación.

`MTDURATION` alinea 32 llamadas `WRITE` al inicio de una línea raster y mide el
máximo de cruces, registrando también la velocidad efectiva de CPU. Las matrices
CSpect produjeron estos límites superiores:

| Frecuencia | CPU | 16 bytes | FIFO llena |
| --- | --- | --- | --- |
| 50 Hz/312 líneas | 3,5 MHz | 24 cruces; <1,603 ms | 17 cruces; <1,154 ms |
| 50 Hz/312 líneas | 7 MHz | 12 cruces; <0,834 ms | 5 cruces; <0,385 ms |
| 50 Hz/312 líneas | 14 MHz | 7 cruces; <0,513 ms | 2 cruces; <0,193 ms |
| 50 Hz/312 líneas | 28 MHz | 4 cruces; <0,321 ms | 2 cruces; <0,193 ms |
| 60 Hz/262 líneas | 3,5 MHz | 24 cruces; <1,591 ms | 17 cruces; <1,145 ms |
| 60 Hz/262 líneas | 7 MHz | 12 cruces; <0,827 ms | 5 cruces; <0,382 ms |
| 60 Hz/262 líneas | 14 MHz | 6 cruces; <0,446 ms | 2 cruces; <0,191 ms |
| 60 Hz/262 líneas | 28 MHz | 4 cruces; <0,319 ms | 2 cruces; <0,191 ms |

Son 32 muestras por ruta, velocidad y frecuencia, y límites del emulador, no
del hardware.

## Limitación objetiva de restauración

El core permite leer selección UART y formato de trama, pero los 14 bits bajos
del divisor de baud se escriben por el puerto RX y no son legibles. `RELEASE`
restaura NextReg `$A0`, selección UART, formato de trama y selector
NextReg, pero deja el divisor del UART Pi en 31250. Para que ese 31250 sea
coherente, `RELEASE` no escribe ningún bit del divisor: ni los 14 bajos ni los 3
altos del puerto de selección. El divisor del ESP nunca se toca. Con salida al conector, `$A2` se
queda en `$D2` al liberar: el sonido de la Pi (la cola de reverberación, un
teclado conectado a ella) sigue oyéndose por el Next. Hasta disponer de arbitraje externo,
ningún cliente debe asumir restauración completa de un baud previo desconocido.

Referencia normativa: [DriverIDs.txt](https://gitlab.com/thesmog358/tbblue/-/blob/master/docs/nextzxos/DriverIDs.txt) del repositorio `tbblue`, el manual
`NextZXOS_and_esxDOS_APIs.pdf` y los ejemplos de driver del repositorio oficial
`tbblue`. La tabla no reserva todavía una clase MIDI; antes
de M6 hay que solicitar el ID al mantenedor indicado allí.
