/* Golem detection for C (z88dk). MIT licence.
 *
 * The work is done by ../golemdet.s, through golemdet.asm; see the comments
 * there for the details. Add golemdet.asm to the build, and give the
 * assembler the folder of golemdet.s, mt32_api.inc and golem_api.inc (lib/ in
 * the golem-next package) with -Ca-I:
 *
 *     zcc +zxn ... main.c lib/z88dk/golemdet.asm -Ilib/z88dk -Ca-Ilib
 *
 *     #include "golemdet.h"
 *     unsigned char golem = golem_detect(0);    // frames to wait; 0: half a second
 *     if (golem == GD_GOLEM) {
 *         // golem_status[GD_ST_ENGINE]: 0 MT-32, 1 FluidSynth (General MIDI), 2 OPL3
 *     } else if (golem == GD_EXTERNAL) {
 *         // an external MIDI synth on a joystick port: MIDI music plays on it
 *     } else {
 *         // GD_NONE, GD_SILENT or GD_BUSY: AY music
 *     }
 *
 * Call it once at start-up, with GOLEM.DRV not acquired, interrupts on and the
 * ROM paged in at $0000-$3FFF. Without a Golem it takes the time given. A
 * program run from the autoexec at power-on may start before the Pi has
 * booted: give it a few seconds (250 frames = 5 s at 50 Hz). The code and
 * golem_status must be between $4000 and $FFFF. Works with sccz80 and zsdcc
 * (IX and IY are kept).
 */
#ifndef GOLEMDET_H
#define GOLEMDET_H

#define GD_NONE     0   /* no GOLEM.DRV: AY music */
#define GD_SILENT   1   /* GOLEM.DRV, but no answer: AY music */
#define GD_GOLEM    2   /* a Golem answered */
#define GD_EXTERNAL 3   /* GOLEM.DRV set to a joystick port: external MIDI synth */
#define GD_BUSY     4   /* GOLEM.DRV held by another program */

#define GD_ST_CAPS      0   /* 2 bytes */
#define GD_ST_ENGINES   2   /* bit 0 MT-32, bit 1 FluidSynth, bit 2 OPL3 */
#define GD_ST_ENGINE    3   /* active: 0 MT-32, 1 FluidSynth, 2 OPL3 */
#define GD_ST_ROM       4   /* MT-32 ROM set: 0 old, 1 new, 2 CM-32L */
#define GD_ST_SOUNDFONT 5   /* 2 bytes, 7 bits each */

extern unsigned char golem_detect(unsigned char frames) __z88dk_fastcall;
/* The Golem's state after GD_GOLEM; every byte is 127 when it is not known. */
extern unsigned char golem_status[7];

#endif
