# MT-32 editor for the Next (proposal)

Proposal of 23 November 2026. **Status: approved on 23 November 2026**
(decisions at the end); details may be adjusted while implementing, and any
change is noted here with its date. A native
Next program for composing game music for the MT-32 on the Golem.

## Aim and use case

A composer prepares, on the Next itself, the MT-32 set-up of a game's song
and gets it as a file that goes at the start of the music:

1. Choose a timbre for each part (presets or their own), and set level,
   panning, key shift, fine tune, bend range and reverb.
2. Make their own timbres: start from a ROM preset or an empty one, edit the
   partials while hearing them, give them a name.
3. Set the rhythm part: the timbre, level, panning and reverb of each key.
4. Set the system: reverb (mode, time, level), master tune, partial reserve
   and the MIDI channel of each part.
5. Save the set-up as `.SYX` (to load it again, or to add to a GSEQ) and as a
   `.MID` with the SysEx at the start, ready to import into a sequencer and
   to write the music after it.

The music itself is still written in a sequencer: the editor makes what the
MT-32 needs before the first note. Live tweaking of what a game plays is not
a use: games and `play` reset the MT-32 before each song.

## Form

- **A NEX in assembler** (sjasmplus), `MT32ED.NEX`, MIT, in `src/apps/mt32ed/`.
- **Screen:** tilemap text, 80 × 32 characters, with the Next's own font. Two
  colours per field: normal, selected, changed since loading.
- **Keyboard first:** cursors (or Q/A/O/P) to move, `+`/`-` (SYMBOL SHIFT +
  K / J; with CAPS SHIFT too, ×10) to change a value, ENTER to type a value or
  a name, EDIT to change screen, SYMBOL SHIFT + letter for commands. The Kempston mouse too: click a
  field to select it, the wheel or a drag to change it, click a screen's tab.
- **Listening while editing:** the bottom two rows of the keyboard play notes
  on the part being edited, as in a tracker: `Z X C V B N M` the naturals and
  `S D G H J` the sharps, one octave; SYMBOL SHIFT + O / P move it down and
  up. A small piano on the screen shows the letter of each key and lights the
  ones held. A MIDI keyboard on the Pi plays straight on the Golem as always.
- **Talking to the Golem:** `GOLEM.DRV` and the sound-parameter library
  (`gparam.s`, area `00`, already checked on hardware with ROMs on 8–9
  November 2026). Each change is written at once (`PARAM_WRITE`, without
  confirmation, a few bytes), so it is heard straight away. On start the
  editor asks for the MT-32 engine (SET_SYNTH, after a 1 s SET_PARAM question
  so a missing Golem costs one second). The Golem reads and writes its
  MT-32 whatever engine is active, so with FluidSynth on the editor worked
  but every note was a piano (1.4.0 test). Then it reads the MT-32's state but the memory timbres (3 499 bytes, about
  1 s at the cable's 3 125 bytes a second) with a progress bar; each memory
  timbre is read the first time something looks at it (246 bytes), and the
  browser reads only their names.
- **Without a Golem:** it opens and edits files offline; listening needs the
  Golem. With an external MT-32 on the joystick port it writes but cannot
  read (a real MT-32 answers RQ1 only by DIN, which the adapter does
  receive: later).

## Keys and mouse (as built)

| | |
| --- | --- |
| Cursors, or Q A O P | Move between fields |
| SYMBOL SHIFT + K / J | `+` / `-`: change the value; with CAPS SHIFT too, ten at a time |
| ENTER | On a part's timbre: the browser. On a name: type it. On a value: type it as the field shows it (`42`, `R3`, `C#5`, `1/4`, `OFF`; SYMBOL SHIFT + 3, R, T give `#`, `<`, `>`), ENTER sets it. On SAVE or LOAD: do it |
| EDIT (CAPS SHIFT + 1) | The next screen: parts, timbre, partial, rhythm, system, files |
| 1-4 | Browser: the group. Timbre: a partial on or off. Partial: which one |
| SYMBOL SHIFT + C | Copy the ROM preset the part plays to the first free memory timbre |
| SYMBOL SHIFT + 1-4 | Partial: copy the partial being edited onto that one |
| SYMBOL SHIFT + X | Partial: swap it with another (asks which: 1-4, N none) |
| SYMBOL SHIFT + O / P | The listening octave down / up |
| SYMBOL SHIFT + Q | Quit (asks; Y / N) |
| While typing | DELETE (CAPS SHIFT + 0) erases, ENTER keeps it, EDIT leaves it as it was |
| A MIDI keyboard on the Pi | Plays the part being listened to, whatever channel it sends on, and lights the piano (the octave shown). The editor turns the Golem's `keys` setting on while it runs and puts it back when it quits. Program changes are not passed on. On the part's own channel the Golem plays it directly |
| Mouse | Left click: a field, a screen's tab, a timbre in the browser. Right click: that, then ENTER. The wheel, or dragging up and down with the left button held: change the value |

The timbre screens edit the timbre of the part the cursor was on: its memory
timbre, or, when it plays a ROM preset, the preset shown read-only until
SYMBOL SHIFT + C copies it to memory.

## Screens

| Screen | Contents |
| --- | --- |
| **Parts** | 8 parts + rhythm in a table: MIDI channel, timbre (group, number, name), level, panning, key shift, fine tune, bend range, assign mode, reverb on/off, partial reserve. Selecting a timbre opens the browser. |
| **Timbre browser** | The 128 ROM presets (A and B), the 64 memory timbres and the rhythm timbres, by name, with a note played on choosing. Copies a preset to a memory slot to edit it. |
| **Timbre: common** | Name (10 characters), structure of partials 1–2 and 3–4 (the 13 types), partial mute, sustain on/off. |
| **Timbre: partial 1–4** | One screen per partial, in groups as on Roland's sheets: WG (pitch coarse/fine/keyfollow, bender, waveform, PCM wave, pulse width and its velocity), pitch envelope (depth, velocity, time keyfollow, 4 times, 5 levels), pitch LFO (rate, depth, modulation), TVF (cutoff, resonance, keyfollow, bias point and level, envelope depth, velocity, depth and time keyfollow, 5 times, 4 levels), TVA (level, velocity, bias points and levels, velocity and time keyfollow, 5 times, 3 levels). Copy and swap partials. |
| **Rhythm** | The 85 keys (24–108 for the CM-32L; 35–76 on an MT-32): timbre, level, panning, reverb; plays the key on selecting it. |
| **System** | Reverb mode (room, hall, plate, tap delay), time and level; master tune; partial reserve of each part; MIDI channels; master volume. |
| **Files** | Load and save `.SYX`; save `.MID`; choose what goes in (below). |

Each value is shown in the units of Roland's sheets (for example panning
−7…+7, key shift −24…+24), not as the byte stored.

## Files

- **`.SYX`:** DT1 messages to unit 17 one after another, as the Golem's
  `BLOB` type `04` and `.gparam save mt32` already write them; any MT-32
  librarian on the PC opens them.
- **What to include,** chosen on saving: everything (71 DT1 messages, 17 985
  bytes: the 64 memory timbres, the patch memory, the parts and rhythm keys,
  the system), or **the song's set-up**: the system, the parts, all 85 rhythm
  keys and only the memory timbres the parts and the keys use (with four
  timbres, about 1.5 KB). For a game, the second: the less SysEx, the sooner
  the music starts. The order is timbres first, so that a part reloads its
  timbre after the timbre has arrived.
- **`.MID`:** an SMF 0 with that SysEx at the start, the messages spaced as a
  real MT-32 needs (`gseq.py --sysex-gap`, 40 ms by default) and an empty
  bar, to import into a sequencer and write the music after it.
- **Loading** a `.SYX` sends it to the Golem and reads the state back.

## What it needs from the rest

- **Nothing new in the firmware** for v1: area `00` (read and write) and area
  `04` (ROM timbres) are in golem-1.3.0.
- **`gparam.s` from a program of its own:** not yet checked on hardware (only
  `.gparam`, which uses it). The editor is that check.
- **Notes from the Next's keyboard:** through `GOLEM.DRV` `WRITE`, as
  `.golem note`.

## Plan

1. Engine without a screen: read the state, write a value, save and load
   `.SYX`, in the Z80 simulator against the model of the MT-32's memory
   (`tools/ci/gparam_model.py`).
2. Screen and keyboard: the Parts and System screens, in CSpect.
3. Timbre browser and editor (common and partials), from a table of
   parameters (address, range, units, name) so that each screen is data, not
   code.
4. Rhythm, `.MID` export, the listening keyboard.
5. On the Next with ROMs: a test session and a demo (a song's set-up made
   from scratch and played with `play`).

## Decisions (Javier, 23 November 2026)

1. The use case is composing game music; editing the timbres is part of v1,
   not a later version.
2. Assembler, a NEX.
3. Values shown in Roland's units, as on the MT-32's sheets.
4. Saving writes the song's set-up by default; everything is an option.
5. The Kempston mouse already in v1.
6. CM-32L/LAPC-I mode when the Golem has the CM-32L ROM set (rhythm keys
   24–108 and the extra sounds); MT-32 otherwise.
7. The name: `MT32ED.NEX` unless Javier chooses another.
8. (Same day, after seeing the mock-up.) The look: the tilemap at 80 × 32,
   colours of the Next's 9-bit palette; the listening keys as in a tracker
   (one chromatic octave), not two octaves of naturals.

## Changes while implementing

- 23 November 2026: the set-up saves all 85 rhythm keys (340 bytes) instead of
  the keys used, which the editor cannot know; "everything" also carries the
  parts (the Golem's own dump, `BLOB` type `04`, does not). The engine
  (`src/apps/mt32ed/model.s`) passes its simulator tests
  (`tools/ci/test_mt32ed.py`).
- 23 November 2026: first screens (parts and system), the keys and the
  listening keys, offline without `GOLEM.DRV`, writes only when the Golem does
  not answer; checked whole in the simulator (`tools/ci/test_mt32ed_ui.py`,
  which can also write screenshots). Not yet on the Next.
- 23 November 2026: the ROM set on the system screen (the Golem's `SET_ROM`,
  asked first because the MT-32 restarts; then everything is read again),
  and the timbre browser (ENTER on a part's timbre: moving gives the part
  that timbre at once, so the keys play it; ENTER keeps it, EDIT puts back
  the one it had; 1-4 choose the group).
- 24 November 2026 (after Javier's first test on the Next): pages are drawn
  off screen and shown at the start of a frame (the whole screen flickered
  with each note); a note redraws only the listening keys; a column of margin
  on the left, which TVs cut.
- 24 November 2026: the timbre (common), partial, rhythm and files screens;
  SYMBOL SHIFT + C; names typed; the piano instead of the two rows of letters
  (from the mock-up, approved); the Kempston mouse. The timbres as loaded are
  kept in two more banks (five in all) to show what changed. Not yet in v1:
  typing a number with ENTER, copying and swapping partials. Loading a `.SYX`
  set-up takes about 9 s in the simulator (each part reloads its timbre as
  it is written): to make faster.
- 25 November 2026: ENTER types a value as the field shows it (the first
  value shown that way, else the first that begins with it; one it does not
  have is refused and said). Partials copied (SYMBOL SHIFT + 1-4) and
  swapped (SYMBOL SHIFT + X). A MIDI keyboard on the Pi plays the part being
  edited (through the Golem's `keys` setting, read with the MIDI input
  library `src/lib/midiin.s`; a firmware without `SET_PARAM`: no keyboard).
  Faster: the memory timbres read when first looked at, not at the start
  (19 883 bytes to 3 499: about 5 s less at 31 250 baud); a `.SYX` loaded
  without sending each memory timbre again to its parts nor reading each part
  back as it is written (about 1.5K less for everything), with the bytes
  sent on the status line. The simulator's times are not the Next's: its
  driver takes 1 to 16 bytes a call at random, so writing goes several times
  slower than the cable. `ed_buf` and `mk_ch` live in the ULA's attributes
  (`$5800`, unused with the ULA off): the code and its page buffer fill the
  64K (about 100 bytes free).
