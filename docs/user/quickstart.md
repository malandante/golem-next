# Golem quick start

*From the box to the first sound in about 20 minutes. The full guide is
[guide.md](guide.md). Versión en español: [inicio-rapido.md](inicio-rapido.md).*

The Golem is a Raspberry Pi that plays the ZX Spectrum Next's MIDI music: an
MT-32, a General MIDI synth (FluidSynth) and a Sound Blaster's FM chip (OPL3).
The Next sends it MIDI through a cable and gets the sound back through the
same cable, so it comes out of the Next's HDMI as usual.

> **A test setup, at your own risk.** The Golem is in development and this
> setup is for testing. The link goes on a header inside the Next: with the
> Golem Link the Next is opened once and closes again; with a ribbon cable it
> stays open, so use a bare board or a test machine, such as an N-Go, not the
> Next you care most about. Follow the steps with care. You use
> it entirely at your own risk: the software and these instructions come with
> no warranty, and the authors are not responsible for any damage.

## What you need

- A ZX Spectrum Next with NextZXOS.
- A Raspberry Pi 4 (1 GB is enough) or Pi 3 with **its own power supply**
  (for a Pi 4, the official 5.1 V 3 A USB-C one). The Next does not power it.
- A microSD card for the Pi (any size, FAT32).
- The link between them: the **Golem Link** (two small boards and their
  cable, Part 1 A), or a **40-way ribbon cable** with a female IDC connector
  at both ends (2×20, 2.54 mm), as short as practical, and small side cutters
  (Part 1 B; the Pi then has to be bare, without a case).
- Optional: the MT-32 or CM-32L ROMs, for MT-32 sound. They are not
  included: you supply them. Without them, FluidSynth (General MIDI, with the
  GeneralUser GS SoundFont that comes on the card) and OPL3 work anyway.

## Part 1. Hardware: the link

> **Everything switched off and unplugged while you work.** Never connect or
> disconnect the link with the Next or the Pi powered.

### A. The Golem Link

Two identical boards the size of a Pi Zero and a short mini-HDMI to mini-HDMI
cable. One board takes the place of the Next's Pi Zero; the other goes on the
Pi's GPIO header. The cable carries only signals and ground: the Next and the
Pi keep their own supplies, with nothing to cut or isolate. It also carries
the line for the Next's sound to the Pi (the VGA setup, guide section 2).

> **The cable is not HDMI.** It is a mini-HDMI cable only because of its
> plugs. Never plug a screen, a TV or anything else into a Golem Link board,
> nor the Golem Link cable into a screen.

The photos are of an Issue 4 board, with the back panel at the top; the
other Next boards are the same here. Everything is reversible.

1. **The base.** Turn the Next over and take out the screws of its base,
   then lift it off.

   ![The Next upside down: the base and its screws](img/golem-link/7-base-screws.jpg)
2. **The board's screws.** Inside, the Next's board seen from below, with
   the small SD board beside it. Take out the four screws of the main board
   and the four of the SD board, eight in all, so that the SD board need not
   be unplugged. Keep them apart: the same eight go back.

   ![The board from below: four screws on the main board, four on the SD board](img/golem-link/6-board-screws.jpg)
3. **Turn the board over** towards the keyboard, gently, and **unplug the
   keyboard's three membranes** (the photo shows them): pull each one straight
   out of its connector by its stiffened end, without bending it. The
   **Accelerator** header, 2×20, is at the back edge, where the Raspberry Pi
   Zero sits (not J15).

   ![The board turned over: the three keyboard membranes to unplug, the Accelerator header at the back](img/golem-link/5-open.jpg)
4. **Take out the Pi Zero, if there is one.** It is held by plastic snap
   rivets with a split arrow tip: squeeze each tip closed with flat-nose
   pliers and lift the Zero off the rivets and straight up off the header.
   The rivets stay. Keep the Zero: putting it back restores the Next as it
   was.

   ![The Pi Zero on the Accelerator header](img/golem-link/1-zero.jpg)
   ![Squeezing a rivet's tip with flat-nose pliers](img/golem-link/2-rivet.jpg)
   ![The Zero out: the header and the rivets](img/golem-link/3-zero-out.jpg)
5. **Fit a Golem Link board in its place,** the same way round as the Zero:
   its mini-HDMI socket towards the back panel, where the Zero's was, and
   its holes over the rivets. Press it straight down onto the header, all
   the way, no pin left out, until the rivets' tips come through and hold
   it as they held the Zero.

   ![The Golem Link on the Accelerator header, its socket towards the back panel](img/golem-link/4-golem-link.jpg)
6. **Close the Next** in reverse: the three membranes plugged back in, all the
   way and straight, the board back over, its eight screws (no more, no
   less), the base. The Golem Link's socket faces the opening in
   the back panel.
7. **On the Pi,** press the other board onto its 40-pin GPIO header, pin 1 on
   pin 1: the board lies over the Pi and its mini-HDMI socket ends up at the
   end of the header away from the USB ports. A bare Pi, or a case that
   leaves the 40 pins fully exposed so that the board goes all the way down.
8. **The cable** from the board in the Next (through the panel's opening) to
   the board on the Pi. Both ends are the same.

### B. A ribbon cable

Without a Golem Link, a plain ribbon cable with four wires cut does the same
on the bench, with the Next open.

1. **Find wire 1.** It is at one edge of the ribbon: on a grey ribbon, the
   one with the coloured stripe; on a rainbow ribbon, the brown one at the
   edge (the colours repeat brown, red, orange, yellow, green, blue, violet,
   grey, white, black). The connectors also mark pin 1 with a small
   triangle. The wires are numbered in order across the ribbon: wire *n* goes
   to pin *n* at both ends.
2. **Cut wires 1, 2, 4 and 17** (3.3 V and 5 V; on a rainbow ribbon:
   brown, red, yellow, and the violet of the second group), close to one of
   the connectors. The Next and the Pi have separate supplies: these lines must
   not join them. Only ground is shared. Bend the cut ends apart, or cover
   them with tape, so they cannot touch. If you have a multimeter, check that
   pins 1, 2, 4 and 17 no longer connect end to end.

   ![The ribbon cable with wires 1, 2, 4 and 17 cut near one connector](img/ribbon-cable.jpg)

3. **On the Next:** the cable goes on the **Accelerator** header, the
   2×20 header where a Raspberry Pi Zero would sit (not J15). Remove the Pi
   Zero if one is fitted. Wire 1 of the cable on pin 1 of the header.


4. **On the Pi:** the other end on the Pi's 40-pin GPIO header, wire 1 on
   pin 1. Pin 1 is at the end of the header away from the USB ports.

   **Use a bare Pi.** Many cases, like the heatsink case in the picture,
   leave the pins too short or too boxed in for the ribbon's connector, and
   it does not fit. A riser (a header extender) would make it fit, but we do
   not recommend it: it is fragile, and its long pins bend easily. For
   testing, take the Pi out of its case.

   ![A Pi in a heatsink case: the ribbon's connector does not fit on its header](img/pi-case-no-room.jpg)

   ![Not like this: a riser on the cased Pi](img/pi-case-riser-no.jpg)


5. Check both ends once more: wire 1 on pin 1 at both, no pin left out.

## Part 2. Software

### The Pi's card

1. Download the latest Golem firmware, `mt32-pi-golem-x.y.z.zip`:
   <https://github.com/malandante/mt32-pi/releases/latest>.
2. Unzip it onto an empty microSD card formatted FAT32, at its root. That is
   all: the card is not flashed, so no Raspberry Pi Imager, balenaEtcher or
   image file is needed.
3. Optional: copy the MT-32 or CM-32L ROMs to `roms/`. Each synth needs two:
   the **control ROM** (its program) and the **PCM ROM** (its sampled
   sounds). File names do not matter. The sizes of complete ROMs:

   | ROM | Size |
   | --- | --- |
   | MT-32 control, versions 1.xx («old») | 64 KB |
   | MT-32 control, versions 2.xx («new») | 128 KB |
   | CM-32L control | 64 KB |
   | MT-32 PCM | 512 KB |
   | CM-32L PCM | 1 MB |

   Two things to watch:

   - **Complete ROMs only.** On the real synth some ROMs are spread over two
     chips, and many collections also keep them as two half files, named
     for example `…_a` and `…_b`, or `…_h` and `…_l`, each half the size in
     the table. The Golem does not take halves: copy only the complete file.
   - **One control ROM per set.** The Golem has three sets: MT-32 «old»,
     MT-32 «new» and CM-32L. Copy at most one control ROM of each (for
     example `mt32_ctrl_1_07.rom`, `mt32_ctrl_2_07.rom` and
     `cm32l_ctrl_1_02.rom`), with the PCM ROMs. With several of the same set
     it may pick one you did not want. Do not copy a whole ROM collection.

   Other SoundFonts go in `soundfonts/`.
4. Put the card in the Pi. Nothing to edit: the card comes set up for the
   Golem.

*Only if your firmware is golem-1.3.0 or older* (from golem-1.4.0 this is
already done):

- Open `mt32-pi.cfg` on the card with a text editor, find the line
  `output_device = pwm` and change it to `output_device = i2s`. Without it the
  Pi sends its sound to its own headphone jack instead of to the Next.
- That card came without its SoundFont: download GeneralUser GS from
  <https://www.schristiancollins.com/generaluser.php> and copy its `.sf2`
  file to `soundfonts/`.

Without MT-32 ROMs the Golem starts with FluidSynth; without a SoundFont too,
with OPL3. Nothing to change: `.golem status` shows which engine is active.

### The Next's card

1. Download the latest golem-next, `golem-next-x.y.z.zip`:
   <https://github.com/malandante/golem-next/releases/latest>.
2. Copy its folders `nextzxos`, `dot`, `docs` and `midi` to the root of the
   Next's card, merging them with the folders already there.
3. Install the driver every time the Next starts: load the start-up program
   (`LOAD "c:/nextzxos/autoexec.bas"`, or start a new one if there is none),
   add these lines and save it with `SAVE "c:/nextzxos/autoexec.bas" LINE 10`
   (`LINE` and the number of its first line: without it the Next loads the
   program at start-up but does not run it):

   ```
   10 .install "c:/nextzxos/GOLEM.DRV"
   20 .golem output golem
   ```

   The second line switches on the Next's sound link with the Pi (its I²S
   port) from the start. The sound travels through the Golem cable: the
   Pi's sound into the Next, and in the VGA setup the Next's own sound out to
   the Pi. After switching on, the Next keeps that link off until a `.golem`
   command uses it: without this line, a keyboard on the Pi is silent until
   then, and in the VGA setup so is the Next itself.

### First sound

1. Switch on the Pi, then the Next. Give the Pi about 10 seconds.
2. On the Next:

   ```
   .golem status
   ```

   It answers with a line starting `Golem: engine`. If it says
   "no answer", see below.
3. A test note (note 60, velocity 100, 2 seconds) on the engine that is
   always there, OPL3, and on General MIDI (FluidSynth, with the SoundFont
   that comes on the card):

   ```
   .opl3 note 60 100 2
   .gm note 60 100 2
   ```

   If you put the MT-32 ROMs on the Pi's card, try that engine too:

   ```
   .mt32 note 60 100 2
   ```

   Without ROMs it answers "Golem: command rejected by Golem": the MT-32 is
   not available, and the rest works the same.
4. Play the demo, Tchaikovsky's *Dance of the Sugar-Plum Fairy* (about two
   minutes, sequenced by Javier Aguilar for General MIDI), on each engine:

   ```
   .gm play c:/midi/SUGARPLM.MID
   .opl3 play c:/midi/SUGARPLM.MID
   ```

   Then any MIDI file of yours, choosing the engine: `.mt32 play song.mid`
   for MT-32 music (most PC games of 1988-1992), `.gm play` or `.opl3 play`
   for General MIDI. SPACE stops it.
5. Help on the Next: `.guide golem`.

## If it does not work

**"Golem: GOLEM.DRV missing or incompat."** The driver is not installed, so
the commands cannot talk to the Pi. Run `.install "c:/nextzxos/GOLEM.DRV"`
by hand, and check that the line is in your autoexec, so it is installed at
every start-up.

**`.golem status` says "no answer".** The Next sent its question and nothing
came back. In order:

- The Pi is switched on and has had about 10 seconds to start.
- Its card has the Golem firmware (`mt32-pi-golem-…`), not the original
  mt32-pi, which does not answer.
- The cable: wire 1 on pin 1 at both ends, and the connectors fully
  pushed in. A cable on backwards or one row out connects the wrong pins.

**The Pi's red LED blinks.** Its power supply is too weak and the Pi resets
or misses MIDI. Use the official one.

**`.golem status` answers, but nothing sounds.** The Pi gets the MIDI but its
sound does not reach you:

- The Pi must send its sound to the Next. In `mt32-pi.cfg`, section
  `[audio]`, the line must be `output_device = i2s` (it comes like that from
  golem-1.4.0). With `pwm` or `hdmi` the sound goes to the Pi's own outputs.
- The autoexec line `.golem output golem` (or any `.golem` command) has run,
  so the Next takes the Pi's sound.
- The volume of the TV or amplifier on the Next's HDMI, and the Golem's own
  volume: `.golem set volume 100`.

**`.mt32` does not sound, `.gm` and `.opl3` do.** The MT-32 did not start:
its ROMs are missing from `roms/` on the Pi's card, one of the two (control
or PCM) is missing, or they are half files (`_a`/`_b`, `_h`/`_l`) instead of
complete ROMs. See step 3 of «The Pi's card».

**`.gm` does not sound.** There is no SoundFont in `soundfonts/` on the Pi's
card. golem-1.2.0 and golem-1.3.0 came without one: see «The Pi's card».

## Next steps

- `.golem set loud on` makes the Golem louder against the Next's own sound.
- With a VGA monitor (no sound), the Golem can play the Next's own sound too:
  the ribbon already carries the line it needs. See the guide, «Connection».
- The full guide: [guide.md](guide.md).
