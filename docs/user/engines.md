# Golem: the sound engines

*Versión en español: [motores.md](motores.md).*

## Introduction

The Golem has six sound engines. The three classic ones are MT-32, FluidSynth and OPL3. Version 1.5 adds three more: **MiniSynth**, a virtual analogue synthesizer; **DX7**, an FM Yamaha DX7; and **Drums**, a drum machine. A **mixer** also lets several engines play at once, one per MIDI channel. The three new engines and the mixer need firmware golem-1.5.0 on the Pi and golem-next 1.5.0 on the Next.

| Engine | What it is | Protocol number (`SET_SYNTH`) | Availability bit in `STATUS` |
| --- | --- | --- | --- |
| MT-32 | Roland MT-32 / CM-32L (Munt) | 0 | 0 |
| FluidSynth | General MIDI with SoundFonts | 1 | 1 |
| OPL3 | Sound Blaster 16 FM (libADLMIDI) | 2 | 2 |
| MiniSynth | MiniSynth Pi's virtual analogue | 3 | 3 |
| DX7 | Yamaha DX7 (Synth_Dexed) | 4 | 4 |
| Drums | Drum machine, General MIDI drum map | 5 | 5 |

What the three new engines have in common:

- **Choosing the engine:** `.golem engine minisynth`, `dx7` or `drums` from the Next, or `default_synth = minisynth`, `dx7` or `drums` in `mt32-pi.cfg`.
- **The sound or kit:** `.golem patch <n>`, the same as a Program Change. The DX7 adds `.golem cartridge <n>`.
- **Checking:** `.golem status` gives the engine and its patch, cartridge or kit.
- **Saving:** `.golem save` writes the engine, the patch, the cartridge or kit and the channel map to `golem.cfg`, on the Pi's card. That file overrides `mt32-pi.cfg`.
- **Button 2** on the Pi (with a HAT): the next patch, voice or kit of the active engine.
- **Master volume:** `.golem set volume`, as with the other engines. Each engine also has a `gain` in `mt32-pi.cfg` to match its level to the rest.
- **CPU:** every engine that plays uses the Pi's CPU. The number of voices (`voices`) is the limit of notes at once; past it, the voice of the oldest note is reused.

## MT-32

The MT-32 engine emulates the Roland MT-32 and CM-32L with [Munt](https://github.com/munt/munt), from the original ROMs. It is the sound of Sierra, LucasArts and Origin games of the late 80s and early 90s, and the Golem's default engine.

### Technical features

| Feature | Value |
| --- | --- |
| Synthesis | Roland LA (Linear Arithmetic): short PCM samples combined with synthesis |
| Emulation | Munt (libmt32emu), from the real unit's ROMs |
| Multitimbral | 9 parts: 8 melodic and one rhythm |
| Polyphony | 32 partials (each note uses 1 to 4) |
| Timbres | 128 in ROM and 64 in memory, editable |
| Effect | The MT-32 reverb: Room, Hall, Plate and Tap Delay |
| Models | Old MT-32, new MT-32 and CM-32L, by ROM |

### ROMs

The Golem does not include the ROMs: copy them to the `roms` folder on the Pi's card. They must be complete, the control and the PCM ROM of each model. With several, `.golem rom` chooses between them.

| ROM set | Command | What for |
| --- | --- | --- |
| Old MT-32 | `.golem rom old` | Most games of the time, which were composed for it |
| New MT-32 | `.golem rom new` | Later games; some older ones sound different |
| CM-32L | `.golem rom cm32l` | The computer version, with sound effects in the rhythm part |

### Channels

| Mode | Parts 1–8 | Rhythm | Command |
| --- | --- | --- | --- |
| Standard (`std`) | Channels 2–9 | Channel 10 | `.golem set channels std` |
| Alternate (`alt`) | Channels 1–8 | Channel 10 | `.golem set channels alt` |

Standard is the real MT-32's: channel 1 is silent. Alternate is for keyboards that only play on channel 1.

### Settings in `mt32-pi.cfg`

Section `[mt32emu]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `rom_set` | `old`, `new`, `cm32l`, `any`, `all` | `old` | ROM at start-up |
| `gain` | decimal | 1.0 | Output level |
| `reverb_gain` | decimal | 1.0 | Reverb level |
| `resampler_quality` | `none`, `fastest`, `fast`, `good`, `best` | `good` | Quality of the conversion to the output rate |
| `midi_channels` | `standard`, `alternate` | `standard` | Channels of the parts |
| `reversed_stereo` | `on`, `off` | `off` | Swaps left and right |

And in section `[system]`: `default_synth = mt32`, the default.

### MIDI

It responds as a real MT-32: notes with velocity, Program Change per part, pitch bend, modulation (CC 1), volume (CC 7), pan (CC 10), expression (CC 11), sustain (CC 64) and Roland SysEx. With the latter (DT1 to write, RQ1 to read) timbres, patches, the rhythm setup, the reverb and each part's settings change, as games do when they load their music.

### From the Next

- `.golem engine mt32`: turns the engine on. `.mt32 play` and `.mt32 note` turn it on by themselves.
- `.golem rom old` / `new` / `cm32l`: changes ROM.
- `.golem set channels std` / `alt`: channels of the parts.
- `.golem reset`: returns the MT-32 to its factory state, clearing what SysEx loaded.
- `.golem status`: shows `engine MT32; ROM old; SoundFont 0`.
- `.golem save`: saves engine, ROM and channels to `golem.cfg`.
- **MT32ED** (`MT32ED.NEX`): the MT-32 editor on the Next. It edits the 9 parts, the partials of each timbre and the reverb, browses the ROM timbres, and saves and loads files.
- `.gparam get 00 …` / `set 00 …`: reads and writes the MT-32's memory at Roland's addresses, through the sound-parameter protocol.

## FluidSynth

The FluidSynth engine plays General MIDI with SoundFonts: recorded samples of real instruments, in `.sf2` files. It is the engine for generic MIDI, General MIDI songs and games that are not for the MT-32. It uses [FluidSynth](https://www.fluidsynth.org/).

### Technical features

| Feature | Value |
| --- | --- |
| Synthesis | Sample playback (wavetable) with SoundFont 2 |
| Standard | General MIDI: 16 channels, drums on channel 10; Bank Select for the variations the SoundFont has |
| Polyphony | 200 voices by default |
| Effects | Reverb and chorus, with levels per channel |
| SoundFont included | GeneralUser GS, with its effects profile |
| SoundFonts | Up to 128, chosen by number |

### SoundFonts

They go in the `soundfonts` folder on the Pi's card. They are numbered in alphabetical order from 0, and `.golem soundfont <n>` switches between them.

Each SoundFont can have an effects profile: a `.cfg` file with the same name in the same folder (`GeneralUser GS v1.511.cfg` next to `GeneralUser GS v1.511.sf2`). Its values replace those of `[fluidsynth]` while that SoundFont is active. It takes `gain`, `polyphony`, `reverb`, `reverb_damping`, `reverb_level`, `reverb_room_size`, `reverb_width`, `chorus`, `chorus_depth`, `chorus_level`, `chorus_voices`, `chorus_speed` and `chorus_type` (`sine` or `triangle`).

### Settings in `mt32-pi.cfg`

Section `[fluidsynth]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `soundfont` | 0–127 | 0 | SoundFont at start-up |
| `polyphony` | number | 200 | Voices at once |
| `gain` | decimal | 0.2 | Output level |
| `reverb` | `on`, `off` | `on` | Reverb on |
| `reverb_damping` | 0.0–1.0 | 0.0 | High-frequency damping of the reverb |
| `reverb_level` | 0.0–1.0 | 0.9 | Reverb level |
| `reverb_room_size` | 0.0–1.0 | 0.2 | Room size |
| `reverb_width` | decimal | 0.5 | Stereo width of the reverb |
| `chorus` | `on`, `off` | `on` | Chorus on |
| `chorus_depth` | decimal | 8.0 | Chorus depth |
| `chorus_level` | decimal | 2.0 | Chorus level |
| `chorus_voices` | number | 3 | Chorus voices |
| `chorus_speed` | Hz | 0.3 | Chorus speed |

And in section `[system]`: `default_synth = soundfont` to start with this engine.

### MIDI

Full General MIDI: notes with velocity, Program Change, Bank Select (CC 0 and 32), pitch bend with its range (RPN 0), modulation (CC 1), volume (CC 7), pan (CC 10), expression (CC 11), sustain (CC 64), reverb send (CC 91) and chorus send (CC 93), and the GM System On SysEx, which returns it to its initial state.

### From the Next

- `.golem engine fluidsynth`: turns the engine on. `.gm play` and `.gm note` turn it on by themselves.
- `.golem soundfont <0-127>`: changes SoundFont.
- `.golem set fx on` / `off`: reverb and chorus on all channels. `off` gives a dry sound, handy for playing a keyboard.
- `.golem reset`: sends GM System On.
- `.golem status`: shows `engine FS; ROM …; SoundFont N`.
- `.golem save`: saves engine, SoundFont and `fx` to `golem.cfg`.
- Sound-parameter protocol: area 10, section 02, reads and changes the effects and polyphony settings.

## OPL3

The OPL3 engine is the Yamaha YMF262 FM chip of the Sound Blaster 16 and compatibles: the MIDI sound of 90s PC games. It plays General MIDI with banks of FM instruments, and games can also program the chip directly. It uses [libADLMIDI](https://github.com/Wohlstand/libADLMIDI) with the Nuked OPL3 emulator.

### Technical features

| Feature | Value |
| --- | --- |
| Synthesis | 2- or 4-operator FM, as the YMF262 |
| Emulator | Nuked OPL3 (exact) or DOSBox (lighter) |
| Chips | 1 by default, up to 4 |
| Polyphony | 18 two-operator voices per chip (or 6 four-operator and 6 two-operator) |
| Waveforms | The OPL3's 8 |
| Stereo | Per chip channel: left, right or both; in MIDI, pan spread by libADLMIDI |
| Banks | 79 included (0–78) and the user's from 79 |
| Instruments | 2 operators, 4 operators or pseudo-4 (two 2-operator voices) |

### Banks

A bank is the set of 128 instruments and drums with which the OPL3 plays General MIDI. Each game of the time had its own, so the same song sounds very different depending on the bank.

| Bank | Origin |
| --- | --- |
| 0 | The Fat Man (AIL) |
| 58 | The Fat Man for Windows 9x, 2 operators |
| 59 | The Fat Man for Windows 9x, 4 operators |
| 72 | DMXOPL3 (the start-up one) |
| 0–78 | All those included in libADLMIDI |
| 79 onwards | The user's WOPL files, in the `opl3` folder on the Pi's card, in alphabetical order |

Your own banks are made or converted with OPL3 Bank Editor. The Golem also reads WOPLX, its extension of WOPL with fine tuning and a velocity curve per instrument. Changing bank cuts the notes and returns the instruments to the initial bank.

### Instrument parameters

They are read and written with the sound-parameter protocol (area 01). A change applies to the following notes.

| Group | Parameters |
| --- | --- |
| Instrument | Voice mode (2, 4 or pseudo-4 operators); blank; rhythm-mode percussion; fixed note and its number; note offset of each voice; velocity offset; detune of the second voice; feedback (0–7) and FM or AM connection of each pair; key-on and key-off delays; name (32 characters) |
| Per operator (×4) | Tremolo; vibrato; sustained envelope; KSR; multiplier (0–15); KSL; total level (0–63); attack, decay, sustain level and release (0–15); waveform (0–7) |
| WOPLX only | Fine tuning of each voice (cents); velocity curve |

### Direct access to the chip

A game can open a session and write the OPL3's registers directly (`OPL3_SESSION` and `OPL3_REG`), as it would with a Sound Blaster. This way it can play effects or its own music without going through MIDI.

### Settings in `mt32-pi.cfg`

Section `[opl3]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `bank` | 0–78 | 72 | Included bank at start-up |
| `emulator` | `nuked`, `dosbox` | `nuked` | Chip emulator |
| `chips` | 1–4 | 1 | Emulated chips (18 two-operator voices each) |
| `gain` | decimal | 2.5 | Output level |

And in section `[system]`: `default_synth = opl3` to start with this engine.

### MIDI

General MIDI with the active bank: notes with velocity, Program Change, Bank Select (when the bank has several), pitch bend, volume (CC 7), pan (CC 10), expression (CC 11), sustain (CC 64) and drums on channel 10.

### From the Next

- `.golem engine opl3`: turns the engine on. `.opl3 play` and `.opl3 note` turn it on by themselves.
- `.golem bank <0-127>`: changes bank. `.opl3 play file.mid 72` chooses the bank before playing.
- `.golem status`: shows `engine OPL3; bank 72; …`.
- `.golem save`: saves engine and bank to `golem.cfg`.

## MiniSynth

MiniSynth is a subtractive virtual analogue synthesizer: two oscillators, a resonant low-pass filter, two envelopes, three LFOs and reverb. It plays a single sound (patch) at a time, polyphonic, on all channels or on one. It is the engine of [MiniSynth Pi](https://github.com/rsta2/minisynth), by R. Stange (GPL-3.0-or-later), adapted to the Golem.

### Technical features

| Feature | Value |
| --- | --- |
| Synthesis | Subtractive: VCO → VCF → VCA, with reverb at the end |
| Oscillators | 2 per voice, with the same waveform; the second can be detuned up to ±1 semitone |
| Waveforms | Sine, square, sawtooth, triangle, 12.5 % pulse, 25 % pulse and white noise (the last only on the oscillators) |
| Filter | Resonant low-pass, with its own ADSR envelope and LFO |
| Amplifier | With its own ADSR envelope and LFO |
| LFOs | 3: pitch (vibrato), filter and volume (tremolo) |
| Effect | Reverb (Dattorro) |
| Polyphony | 16 voices by default, 1 to 32 |
| Voice stealing | The voice of the oldest note is reused |
| Patches | 48 (0–47), each a text file on the Pi's card |
| Pitch bend | ±2 semitones |
| Velocity | Scales both envelopes (filter and volume) |

The Golem's changes from MiniSynth Pi: all voices run on the audio core; the oscillators keep a fractional phase, so they stay in tune in the treble (in the original, C8 was about 70 cents sharp); the filter stays below Nyquist at any sample rate; and sustain pedal, pitch bend, stealing of the oldest note and the reset messages (CC 120, 121 and 123) are added.

### Included patches

The Golem comes with six example patches from MiniSynth Pi. A patch without a file plays the default values.

| Patch | Name | Author | Character |
| --- | --- | --- | --- |
| 0 | DIGI-PIANO | rsta2 | Digital piano: 25 % pulse, filter and volume falling over 3 s |
| 1 | (no file) | — | Default sound: square, filter at 80 % |
| 2 | CHIPTUNE80 | Baggypants | Square with fast vibrato, 80s chip style |
| 3 | POLY-BRASS | Baggypants | Brass: sawtooth with a filter attack |
| 4 | PIPE-ORGAN | Baggypants | Organ: sine with gentle vibrato, open filter |
| 5 | STRNG-MACH | Baggypants | String machine: 12.5 % pulse with slow vibrato |
| 6 | SPACE-PAD | Baggypants | Pad: triangle, filter with lots of resonance and a slow attack |
| 7–47 | free | — | For your own patches |

### Settings in `mt32-pi.cfg`

Section `[minisynth]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `voices` | 1–32 | 16 | Notes at once |
| `gain` | decimal | 0.8 | Output level, to match the other engines |
| `patch` | 0–47 | 0 | Patch at start-up |

And in section `[system]`: `default_synth = minisynth` to start with this engine.

### Patch parameters

Each patch is a `patchN.txt` file (`patch0.txt` to `patch47.txt`) in the `minisynth` folder on the Pi's card, with `Key=Value` lines. It is MiniSynth Pi's format, so its files work as they are. The `Version`, `Name`, `Author` and `Comment` lines are informative. A value out of range is ignored.

| Group | Key | Range | Default | Unit |
| --- | --- | --- | --- | --- |
| VCO | `VCOWaveform` | 0–6 | 1 (square) | 0 sine, 1 square, 2 sawtooth, 3 triangle, 4 pulse 12.5 %, 5 pulse 25 %, 6 noise |
| VCO | `VCODetune` | 0–200 | 100 | 100 = no detune; 0 = −1 semitone, 200 = +1 semitone (second oscillator) |
| VCO | `VCOModulationVolume` | 0–100 | 0 | Vibrato depth, % |
| VCO LFO | `LFOVCOWaveform` | 0–5 | 0 (sine) | Same shapes as the VCO, without noise |
| VCO LFO | `LFOVCOFrequency` | 1–35 | 20 | Hz |
| VCF | `VCFCutoffFrequency` | 10–100 | 80 | % |
| VCF | `VCFResonance` | 0–100 | 50 | % |
| VCF | `VCFModulationVolume` | 0–100 | 0 | Depth of the filter LFO, % |
| VCF LFO | `LFOVCFWaveform` | 0–5 | 0 | Waveform |
| VCF LFO | `LFOVCFFrequency` | 5–50 | 20 | Tenths of Hz (0.5–5 Hz) |
| VCF envelope | `EGVCFAttack` | 0–2000 | 0 | ms |
| VCF envelope | `EGVCFDecay` | 100–10000 | 4000 | ms |
| VCF envelope | `EGVCFSustain` | 0–100 | 100 | % |
| VCF envelope | `EGVCFRelease` | 0–5000 | 1000 | ms |
| VCA | `VCAModulationVolume` | 0–100 | 0 | Tremolo depth, % |
| VCA LFO | `LFOVCAWaveform` | 0–5 | 0 | Waveform |
| VCA LFO | `LFOVCAFrequency` | 5–50 | 20 | Tenths of Hz (0.5–5 Hz) |
| VCA envelope | `EGVCAAttack` | 0–2000 | 100 | ms |
| VCA envelope | `EGVCADecay` | 100–10000 | 4000 | ms |
| VCA envelope | `EGVCASustain` | 0–100 | 100 | % |
| VCA envelope | `EGVCARelease` | 0–5000 | 100 | ms |
| Reverb | `ReverbDecay` | 0–50 | 20 | Length of the tail |
| Reverb | `ReverbVolume` | 0–30 | 0 | Amount of reverb (0 = no reverb) |
| Synth | `SynthVolume` | 0–100 | 50 | Patch volume, % |
| Synth | `MIDIChannel` | 0–16 | 0 | 0 = all channels; 1–16 = that channel only |

### MIDI

| Message | Effect |
| --- | --- |
| Note On / Off | Plays and releases, with velocity |
| Program Change 0–47 | Changes patch (on the patch's channel) |
| Pitch bend | ±2 semitones |
| CC 7 / CC 11 | Channel volume / expression, on top of the patch's volume (General MIDI curve; 100 and 127 at the start) |
| CC 64 | Sustain pedal |
| CC 71 | Filter resonance |
| CC 74 | Filter cutoff |
| CC 91 | Amount of reverb |
| CC 94 | Detune of the second oscillator |
| CC 120 / 123 | All Sound Off / All Notes Off |
| CC 121 | Reset All Controllers (sustain and pitch bend to zero, expression to 127) |

CC 71, 74, 91 and 94 change the active patch while it plays; they are not saved to its file. GM System On (sent by `.golem reset` and before each song) puts volume and expression back to 100 and 127.

### From the Next

- `.golem engine minisynth`: turns the engine on.
- `.golem patch <0-47>`: changes patch.
- `.golem status`: shows `engine MiniSynth; patch N`.
- `.golem save`: saves engine and patch to `golem.cfg`.

## DX7

The DX7 engine is an FM Yamaha DX7. Each of the 16 MIDI channels is a whole DX7, with its own voice, so a song can use 16 different sounds at once. It uses [Synth_Dexed](https://github.com/probonopd/Synth_Dexed), the engine of Dexed and MiniDexed (GPL-3.0), and reads the original DX7 cartridges.

### Technical features

| Feature | Value |
| --- | --- |
| Synthesis | 6-operator FM, as the DX7 |
| FM engine | MSFA (Music Synthesizer for Android), Dexed's |
| Algorithms | The DX7's 32 |
| Multitimbral | 16 parts, one per MIDI channel, each with its voice |
| Polyphony | 16 voices per channel by default, 1 to 32 |
| Voices | 32-voice DX7 cartridges (`.syx`), up to 128 cartridges |
| Programs | 128 per channel: the 32 voices of the channel's cartridge and those of the next three cartridges |
| Pitch bend | 2 semitones by default; changed with RPN 0 |
| Expression controllers | Modulation wheel, breath, foot and channel pressure |
| Without cartridges | Every channel plays INIT VOICE: a sine, operator 1 alone |

### Cartridges

The Golem includes no cartridges. Copy them to the `dx7` folder on the Pi's card as 32-voice `.syx` files (a 4104-byte SysEx dump, or the 4096 bytes of the voices). They are numbered in name order, 0 to 127. To fix their numbers, name them `000_name.syx`, `001_name.syx`, as in MiniDexed, whose files work as they are.

On loading, the Golem clamps each value to the DX7's ranges: a damaged cartridge does not hang the engine. The ones that are not valid show in the Pi's start-up log.

### Voice parameters

A DX7 voice has 155 parameters. They are not edited on the Golem: they are made with a DX7 editor (Dexed on the PC, for example) and arrive as a cartridge or by SysEx.

| Group | Parameters |
| --- | --- |
| Per operator (×6) | 4-rate, 4-level envelope; keyboard level scaling (break point, depth and curve on each side); keyboard rate scaling; amplitude modulation and velocity sensitivity; output level; frequency mode (ratio or fixed); coarse and fine frequency; detune |
| Pitch envelope | 4 rates and 4 levels |
| Structure | Algorithm (1–32), feedback (0–7), oscillator sync |
| LFO | Speed, delay, pitch and amplitude depth, sync and waveform (triangle, saw down, saw up, square, sine and sample and hold) |
| Voice | Pitch modulation sensitivity, transpose and name (10 characters) |

### Settings in `mt32-pi.cfg`

Section `[dx7]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `voices` | 1–32 | 16 | Notes at once on each channel |
| `gain` | decimal | 1.0 | Output level, to match the other engines |
| `cartridge` | 0–127 | 0 | Cartridge of every channel at start-up |
| `patch` | 0–127 | 0 | Program of every channel at start-up |

And in section `[system]`: `default_synth = dx7` to start with this engine.

### MIDI

Each channel responds on its own:

| Message | Effect |
| --- | --- |
| Note On / Off | Plays and releases, with velocity |
| Program Change 0–127 | 0–31: voice of the channel's cartridge; 32–127: voices of the next three cartridges |
| Bank Select (CC 0 and 32) | The channel's cartridge (MSB × 128 + LSB), from the next Program Change; ignored if it is not there |
| Pitch bend | 2 semitones by default |
| RPN 0 (CC 101/100 and 6) | Pitch bend range |
| CC 1 | Modulation wheel (pitch and amplitude, as MiniDexed) |
| CC 2 | Breath |
| CC 4 | Foot controller |
| CC 7 | Channel volume |
| CC 10 | Pan |
| CC 11 | Expression |
| CC 64 / 66 | Sustain / sostenuto |
| Channel pressure | Modulation, like the wheel |
| CC 120 / 123 | All Sound Off / All Notes Off |
| CC 121 | Reset All Controllers (keeps the pitch bend range) |
| Yamaha SysEx | The device number is the channel: a voice (163 bytes) plays on that channel; a cartridge (4104 bytes) replaces the channel's in memory; a parameter change (7 bytes) changes the channel's voice |

### From the Next

- `.golem engine dx7`: turns the engine on.
- `.golem cartridge <0-127>`: cartridge of every channel. Without cartridges on the card, it gives `command rejected`.
- `.golem patch <0-127>`: program of every channel.
- `.golem status`: shows `engine DX7; cartridge C; patch P`, or `engine DX7; patch P` without cartridges.
- `.golem channel 2 dx7`: channel 2 on the DX7 and the rest on the active engine (see Mixer).
- `.golem save`: saves engine, cartridge and program to `golem.cfg`.

The Pi's display (if any) shows `CC:PPP NAME`: cartridge, program and voice name of channel 1.

## Drums

Drums is a drum machine with the General MIDI drum map. Each note triggers a whole sound (one-shot), without waiting for the Note Off. Its kit 0 is the Golem's own: it is made by synthesis when the Pi starts, like the analogue drum machines, so it needs nothing on the card. Kits 1 onwards are WAV samples the user provides.

It is usually used for channel 10 of a song while another engine plays the rest: `.golem channel 10 drums` (see Mixer). As the active engine it plays every channel.

### Technical features

| Feature | Value |
| --- | --- |
| Type | Drum sound player, one per note |
| Kit 0 | Synthesis at start-up: 40 sounds, General MIDI notes 35–81 |
| Kits 1–31 | Folders of WAV samples on the Pi's card |
| Polyphony | 32 sounds at once by default, 1 to 64 |
| Samples | PCM WAV, 8 to 32 bits or floating point, mono or stereo, at any rate (resampled on loading) |
| Sample memory | 64 MB by default |
| Velocity | Volume by the square of the velocity, as General MIDI's volume |
| Pan | Each sound has its place in the stereo (toms from low on the left to high on the right), and CC 10 shifts it |
| Cuts | The same note again cuts the previous one with a 5 ms fade; closed (42) and pedal (44) hi-hat cut the open one (46) |

### Kit 0: the sounds

| Note | Sound | Note | Sound |
| --- | --- | --- | --- |
| 35 | Acoustic bass drum (long) | 59 | Ride 2 |
| 36 | Bass drum | 60 | High bongo |
| 37 | Side stick | 61 | Low bongo |
| 38 | Snare | 62 | Mute high conga |
| 39 | Hand clap | 63 | Open high conga |
| 40 | Electric snare (short) | 64 | Low conga |
| 41 | Low floor tom | 65 | High timbale |
| 42 | Closed hi-hat | 66 | Low timbale |
| 43 | High floor tom | 67 | High agogo |
| 44 | Pedal hi-hat | 68 | Low agogo |
| 45 | Low tom | 69 | Cabasa |
| 46 | Open hi-hat | 70 | Maracas |
| 47 | Low-mid tom | 75 | Claves |
| 48 | Hi-mid tom | 76 | High wood block |
| 49 | Crash | 77 | Low wood block |
| 50 | High tom | 80 | Mute triangle |
| 51 | Ride | 81 | Open triangle |
| 52 | Chinese cymbal | | |
| 53 | Ride bell | | |
| 54 | Tambourine | | |
| 55 | Splash | | |
| 56 | Cowbell | | |
| 57 | Crash 2 | | |

Kit 0 has no sound for notes 58 (vibraslap), 71–72 (whistles), 73–74 (guiro) and 78–79 (cuica), nor for those outside 35–81.

### Your own kits

Each kit is a folder inside the `drums` folder on the Pi's card. Kits are numbered 1 to 31 in folder-name order. Inside, one WAV per note, with the note's number at the start of its name: `36_kick.wav`, `38_snare.wav` or just `36.wav`.

A note a kit lacks plays kit 0's. A WAV in a format that cannot be read (ADPCM, for example) shows in the start-up log and is ignored. When the samples fill the memory limit (`memory`), the kits that do not fit are not loaded; the log says so.

### Settings in `mt32-pi.cfg`

Section `[drums]`:

| Setting | Values | Default | What it does |
| --- | --- | --- | --- |
| `voices` | 1–64 | 32 | Sounds at once |
| `gain` | decimal | 0.6 | Output level, to match the other engines |
| `kit` | 0–31 | 0 | Kit of every channel at start-up |
| `memory` | MB | 64 | Most memory for the kits' samples |

And in section `[system]`: `default_synth = drums` to start with this engine.

### MIDI

| Message | Effect |
| --- | --- |
| Note On | Triggers the note's sound, louder with more velocity |
| Note Off | Nothing: the sound plays to its end |
| Program Change | The channel's kit, if there is one with that number |
| CC 7 | Channel volume |
| CC 10 | Pan, added to each sound's place |
| CC 11 | Expression |
| CC 120 | All Sound Off |
| CC 121 | Reset All Controllers |

### From the Next

- `.golem engine drums`: turns the engine on (it plays every channel).
- `.golem channel 10 drums`: only channel 10 on the drum machine, the usual choice for a song.
- `.golem patch <0-31>`: with the drums active, changes kit.
- `.golem status`: shows `engine Drums; kit N`.
- `.golem save`: saves engine and kit to `golem.cfg`.

The Pi's display (if any) shows `Kit NN name`.

## Mixer

The mixer lets several engines play at once, one per MIDI channel. Each channel can have its own engine; the ones without follow the active engine (the one of `.golem engine`). For example, a General MIDI song with the MT-32 active, channel 1 on MiniSynth and the drums of channel 10 on Drums.

### How it works

- The active engine and every engine with at least one channel play. Their output is summed and clipped at full scale, so it does not overflow.
- A channel's notes, controllers and Program Change go only to its engine. System messages and SysEx reach every engine.
- Changing a channel's engine while a note is sounding leaves no note hanging.
- Every engine that plays uses the Pi's CPU: with several heavy engines at once (MT-32, FluidSynth and DX7, for example), check that it does not break up.

### From the Next

| Command | Effect |
| --- | --- |
| `.golem channel <1-16> <engine>` | Assigns the channel to `mt32`, `fluidsynth`, `opl3`, `minisynth`, `dx7` or `drums` |
| `.golem channel <1-16> default` | Returns the channel to the active engine |
| `.golem channel <1-16>` | Shows the channel's engine |
| `.golem save` | Saves the channel map to `golem.cfg` |

Assigning a channel to an engine that is not available (the MT-32 without ROMs, for example) gives an error.

### In `mt32-pi.cfg`

Section `[golem]`, setting `channel_engines`: a comma-separated list of `channel:engine`. The names are those of `default_synth`: `mt32`, `soundfont`, `opl3`, `minisynth`, `dx7` and `drums`. For example:

```
channel_engines = 1:minisynth, 10:drums
```

The channels not listed follow the active engine. `.golem save` writes this same line to `golem.cfg`.

### In the protocol

`SET_PARAMETER` 10 to 1F are channels 1 to 16. The value is the engine number of `SET_SYNTH` (0 MT-32, 1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 Drums) or 0F to follow the active engine; 7F asks without changing anything.

### Examples

| What you want | Commands |
| --- | --- |
| A General MIDI song on the MT-32 with synthetic drums | `.golem engine mt32`, `.golem channel 10 drums` |
| A MiniSynth lead over a FluidSynth backing | `.golem engine fluidsynth`, `.golem channel 1 minisynth` |
| FM bass and pads with drums | `.golem engine dx7`, `.golem channel 10 drums` |
| Back to a single engine | `.golem channel <n> default` on each assigned channel, and `.golem save` |
