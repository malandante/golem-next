# M6 phase 2: interactive music (GSEQ 1.1)

*Versión en español: [es/m6-interactive.md](es/m6-interactive.md).*

Proposal of 17 October 2026. **Status: approved on 17 October 2026**
(decisions at the end); details may be adjusted while implementing, and any
change is noted here with its date. It starts from a study of iMUSE
and from the phase 1 format (`docs/m6-gseq.md`), whose
records `$10`–`$4F` were already reserved for this.

## Aim

That a Next game can change its music according to what happens, and that the
change always falls in a musically right place, chosen by the composer: the
semantics of iMUSE. **One format and one library** for both uses:

- **New games:** the composer marks in their sequencer (any DAW that saves
  SMF) the jump points, the targets, the layers and the notices, with the
  MIDI file's own text events. This is the main use.
- **Ports of iMUSE games** (Monkey Island 2, Indy 4, DOTT, Sam & Max): an
  extractor reads the `$7D` SysEx commands of the original files and writes
  the same records. It is designed now so that it fits, but the extractor
  will be written when there is a game with MT-32 music to test with.

What a new game can do, a port does with the same calls, and the other way
round: the game only sees numbered hooks, numbered marks and parts.

## What phase 2 includes

The most striking thing about iMUSE is the **seamless move from one scene to
another**: the music does not stop and another start, but changes at a
musical point, comes in through a bridge written for that purpose, or blends
from one variation to another. With a single player that takes three pieces,
and all three are in:

1. **Jumps by hook:** the game arms a hook and, when the music passes a jump
   point with that number, it jumps to its target (a bridge, the next
   section). The notes that were sounding end by themselves.
2. **Layers and mixing:** the variations of a scene (exploration, tension,
   combat) are channels of the same sequence that play at once and in sync;
   the game **fades** the volume of one and another (`gs_fade`), or leaves it
   ready on a hook so that the change starts at a musical point. With the
   MT-32 there is room, for example, for two variations of four parts plus
   percussion; with General MIDI, more.
3. **Marks:** the music tells the game it is passing a point (to sync a door
   with a drum hit), and the game can leave a jump ready for that exact mark.
4. **Immediate jumps** asked for by the script (go to a label now): they cut
   the notes sounding (CC123) and go on at the target.
5. **Transposition by hook** (iMUSE 49) only if there is time left; if not,
   phase 3.

Phase 3 brings what needs several players: **blending two different songs**
(one comes in while the other goes out), priorities and sharing of the MT-32
channels, speed, and scanning with snapshots.

## Semantics (those of iMUSE)

- **Hook number:** 0 always runs (an unconditional jump; a loop is written
  this way too). 1–127 run if the game has armed that number and **are
  disarmed** when used. 128–255 run if armed and **stay armed** (a loop that
  lasts until the game changes it).
- **Two levels for jumps:** arming a new one leaves the earlier one waiting;
  when the armed one is used, the waiting one becomes the armed one. So “end
  this phrase, then go to the combat” can be chained.
- **Separate classes:** the armed jump number does not affect the layer
  ones, as in iMUSE (a layer hook numbered 3 does not fire because the game
  armed jump 3).
- **Jump, not scan:** the notes sounding at the jump point **keep sounding**
  until their natural end, and the notes that ought to be sounding at the
  target **are not struck**. The events in between are not gone through.
  After the jump the sustain pedal is released on the channels used (as
  ScummVM does). The notes that keep sounding are released with **Note Offs
  worked out beforehand** by the converter (see below): the Next never reads
  ahead.
- **Programs and controllers** are not “chased”: if the target needs another
  instrument, the composer puts the program change right after the target.
  The converter warns when a channel's state (program, CC7, CC10, CC64) at
  the jump point does not match the one at the target.

## How the composer writes it (new games)

*Marker* (meta `FF 06`) or *text* (`FF 01`) events on any track. They are
written in lower case, with colons:

| Event | Meaning |
| --- | --- |
| `label:<name>` | Target of jumps. Names of letters, digits and `_` |
| `jump:<n>:<name>` | Jump hook number `n` (0–255) to `label:<name>` |
| `mark:<n>` | Mark `n` (1–255) for the game |
| `layer:<n>:<channel>:on` / `off` | Layer hook: with hook `n` armed, turns the channel (1–16) on or silences it |
| `volume:<n>:<channel>:<0–127>[:<ms>]` | Part volume hook: with hook `n` armed, takes the channel to that volume, at once or fading over `ms` |
| `loopStart`, `loopEnd` | As in phase 1: the whole song loops |

An example, an exploration song that turns into combat:

```
bar 1     label:explore
bar 8     jump:1:fight          (if the game armed 1, at the end of bar 8)
          jump:0:explore        (if not, back to the start: a loop)
bar 9     label:fight
bar 9     layer:2:10:on         (with 2 armed, the percussion comes in)
bar 24    mark:5                (end of the riff: the game opens the door)
bar 24    jump:0:fight
```

In the game: `GsArm(GS_HOOK_JUMP,1)` when the combat starts; the music ends
its phrase and jumps. `GsArm(GS_HOOK_LAYER,2)` for the percussion to come in
at the next point prepared for it.

Mixing between variations (a scene with two versions playing at once, calm on
channels 2–5 and tension on 6–9, the tension starting at 0):

```
bar 1     volume:0:6:0  volume:0:7:0  volume:0:8:0  volume:0:9:0
bar 5     volume:3:2:0:2000 ... volume:3:6:127:2000 ...  (with 3 armed, at
          bar 5 the calm fades to 0 and the tension rises, over 2 s)
```

Or without hooks, from the game at any time:
`GsFade(%0000000000111100,0,2000)` and `GsFade(%0000001111000000,127,2000)`.

## Format: new records (GSEQ 1.1)

Minor version 1. A phase 1 library **can still play** a 1.1 file: it skips
the records it does not know and plays the music straight through, with its
loops. Bit 1 of the header flags: “uses hooks”.

They are all control records (`$FF`, order, VLQ length, parameters). Offsets
are within the data (3 bytes, like the loop offset) and times are in
sequence ms (4 bytes).

| Order | Parameters | Meaning |
| --- | --- | --- |
| `$10` | `n` | **Mark** `n` (1–255) |
| `$20` | `n`, target (3), target time (4), `k`, `k` × (channel, note, ms left (2)) | **Jump hook.** The `k` entries are the notes sounding at that point that keep sounding afterwards (worked out beforehand): if the jump is taken, the library sends their Note Off at its time. If not, they are not used |
| `$22` | `n`, channel, 0/1 | **Layer hook:** silence or turn on the channel |
| `$23` | `n`, channel, volume, ms (2) | **Part volume hook** (iMUSE 51), with a fade of `ms` (0 = at once) |
| `$24` | `n`, signed semitones, absolute/relative | Transposition hook (iMUSE 49). Optional |

`$11`–`$1F`, `$21`, `$25`–`$2F` and `$30`–`$4F` stay reserved.

**Limits:** `k` ≤ 32 notes per jump (the converter warns and cuts if there
are more); the target must be the start of a record and cannot fall inside a
SysEx.

## Converter (`tools/host/gseq.py`)

- It reads the text events of the table, resolves each `jump` to the byte
  position and time of its `label`, and for each `jump` works out the notes
  sounding at that moment and how long they have left until their Note Off.
- It writes the records in their place in time order, with ties settled
  this way: within the same millisecond, first the Note Offs, then the jumps
  (they close what came before), then the labels, then the marks, layers and
  volumes (they open what follows, so they also run when that label is
  reached by a jump) and finally the rest. So a jump at the end of a bar
  neither leaves the last note hanging nor takes the first note of the next
  bar with it. (Made precise on 17 October while making the demo.)
- It warns about: an undefined or repeated `label`, a `jump` to itself with
  no music in between, more than 32 notes sounding at a jump, a channel state
  that differs between jump and target, and layers on channel 10 of an MT-32
  file (it is the percussion: allowed, but it should be on purpose).
- `--report` adds the list of labels, hooks and marks with their times, so
  that the game's programmer knows which numbers to use.
- **iMUSE ports (later):** another extractor translates commands 48–53 and
  64 of the `$7D` SysEx messages (without nibbles) into the same records,
  resolving track/beat/tick to position and time. The same packer, as in
  phase 1.

## Library (`src/lib/gseq.s`)

New state, about 260 bytes in the bank (about 3 KB of the 8 KB left free):

- Armed jump hook and the waiting one (2 bytes); armed layer and volume
  hooks (2 bytes); mask of silenced channels (2 bytes).
- Last mark, mark count and a jump waiting for a mark (3 bytes).
- Table of pending Note Offs: 32 × 4 bytes (channel, note, 16-bit relative
  time).
- Per channel: part volume and fade in progress (target, step and time of
  the next step): 16 × 6 bytes.

On passing each new record:

- **Mark:** keeps it as “last mark” (`gs_query` shows it) and adds to the
  count. If the game left a jump for that mark, it runs it there.
- **Jump:** if the hook runs, points the cursor at the target (changing bank
  if needed), sets the sequence clock to the target time, puts the `k` Note
  Offs in the table with their new time and queues CC64=0 on the channels
  used. It disarms according to the number. If the table is full, the Note
  Off goes out at once (better to cut a note than to leave it hanging).
- **Layer:** if the hook runs, changes the mask; on silencing a channel,
  sends CC123 and CC64=0 on that channel. Everything except Note Ons comes
  out of a silenced channel: so program changes and controllers keep
  arriving and the channel has the right state when it comes back, without
  the library having to note anything.
- **Part volume:** the CC7 sent is the music's multiplied by the part volume
  (the Z80N's `MUL D,E`). The library already notes each channel's last CC7
  for the pause; when the part volume changes it sends the resulting CC7
  again. Pause, resume and stop respect it; stop and `gs_start` set all
  parts back to 127.
- **Fades:** a step every 32 ms per channel, only if the value changes (at
  most about 750 bytes/s with 8 channels fading at once, a quarter of the
  cable). A fade to 0 can end by silencing the channel, so that the MT-32
  does not spend partials on notes nobody hears.
- **Pending Note Offs:** `gs_pump` sends them when due, before the music,
  within the same write budget.

New calls:

| Routine | Input | Effect |
| --- | --- | --- |
| `gs_arm` | `B` = class (0 jump, 1 layer, 2 part volume), `A` = number | Arms a hook. For jumps, the earlier one goes to waiting. `A` = 0 disarms |
| `gs_jump_at_mark` | `A` = mark, `C` = hook number | When the mark is passed, arms that jump (iMUSE: a command queued on a mark) |
| `gs_layer` | `A` = channel (0–15), `B` = 0/1 | Silences or turns on a channel now, without waiting for a hook |
| `gs_fade` | `HL` = channel mask, `A` = volume (0–127), `DE` = ms, `B` bit 0 = silence on reaching 0 | Fades the volume of those parts |
| `gs_goto` | `A` = label index (from the converter's report), `DE` = now | Immediate jump: CC123 on the channels used, and it goes on at the target |

`gs_query` adds to its block, after what it already has, the last mark, the
mark count and the two armed jump hooks (a block of 14 bytes instead of 10;
a client that reads only 10 notices nothing). The ZX Basic binding gains
`GsArm`, `GsJumpAtMark`, `GsLayer`, `GsFade` and `GsGoto`.

## Tests

- **Converter:** synthetic files with each event of the table; positions and
  precalculated Note Offs checked with the decoder; warnings.
- **Library in the Z80 harness:** jump taken and not taken; the notes that
  were sounding are released at their time and none at the target is
  struck; two levels of arming; numbers 1–127 against 128–255; a mark with a
  queued jump; a layer silenced with no stuck notes and with the right
  program when it comes back; a full Note Off table; fades (the CC7 sent,
  their pace, how they work with the pause and the music's CC7); a 1.1 file
  played by the 1.0 library plays straight through.
- **On the Next:** an example song with exploration, combat, a percussion
  layer and two variations that blend, and a demo client that arms the hooks
  and starts the fades with keys.

## Implementation (17 October 2026)

Done on the branch `feat/m6-interactive`, tested in the simulator; it still
has to be heard on the Next.

- **Converter** (`tools/host/gseq.py`): reads `label:`, `jump:`, `mark:`,
  `layer:` and `volume:` from SMF marker or text events, or as `"directive"`
  items in the JSON input. It also writes two records the proposal did not
  have: **`$03` label** (at the target; so the delta of the next record
  counts from it, as `$02` does in loops) and **`$04` label table** (the first
  record: the count and, per label, position and time), which `gs_goto`
  uses. It prints the labels with their index and the jump hooks, and puts
  them in the JSON report. A file without directives comes out as before
  (1.0).
- **Library** (`src/lib/gseq.s`): everything in the table of calls. Notes:
  - Pending Note Offs and fades run on a clock of their own (`gs_clock`)
    that loops and jumps never move back and that stops during the pause.
  - If the table of 32 Note Offs is full, the channel is cut (CC123 and
    CC64=0) instead of losing the Note Off.
  - `gs_layer` and `GsLayer` bring the layer back but do not touch its
    volume: after a fade to 0 with silence, coming back takes `GsLayer` and
    `GsFade`.
  - `gs_goto` also takes the time (`DE`), as `gs_pump` does, and cuts only
    the channels the song uses. Error `GS_ERR_LABEL` (8) if there is no such
    label.
  - Sizes: the library alone 4769 bytes, the `GSEQ*.BIN` bank 7590 of 8192
    (with `gs_send_long`), `.GSQ` 6442.
- **Bank and ZX Basic binding:** the new calls are entries 12–16, at slot
  address + 3 × n, **after the signature** (+27) and entry 11
  (`gs_send_long`, +33, released in 1.3.0), so that 1.0 loaders still find
  the signature; the bank says version 1.2, and `gseq.bas` returns
  `GS_ERR_LIBRARY` with an older bank. (When written they were entries 9–13
  at +3 × n + 6; they were renumbered when integrated after 1.3.0.)
  `gs_query` returns 14 bytes. `gseq.bas` adds `GsArm`, `GsJumpAtMark`,
  `GsLayer`, `GsFade`, `GsGoto` and `gsInfo(10–13)`.
- **Tests:** `tests/host/test_gseq_interactive.py` (converter),
  `tools/ci/test_gseq_lib.py` (the library in the simulator: 34 checks,
  including a jump between 8 KB banks and a 1.1 file played by the phase 1
  library, which plays straight through) and `tools/ci/test_gseq_binding.py`
  (a ZX Basic program with the bank: `GsArm`, `GsFade`, `GsLayer` and the
  `GsQuery` block).

- **Demo:** `tools/host/make_interactive_demo.py` writes
  `src/midi/INTERACT.MID` (General MIDI: calm with a tension variation, a
  bridge, combat and an exit, 38 s of music), and the package has
  `midi/INTERACT.GSQ`. `.GSQ` takes keys when the file has hooks: 1 and 2 arm
  the jumps, 3 the percussion layer hook, T fades calm and tension in 2 s and
  D brings the percussion in or silences it at once. The converter warns that
  in one bar it is up to 15 ms late on the cable (many notes at once); it
  cannot be heard.

## Decisions (Javier, 17 October 2026)

1. The syntax of the text events (`label:`, `jump:`, `mark:`, `layer:`, and
   `volume:` added for mixing) is fine.
2. What matters most about iMUSE is the move from one scene to another, the
   mixing. That is why phase 2 includes part volume and fades (mixing
   variations of one sequence). Mixing two different songs needs two players
   and is left for phase 3; transposition, if there is time.
3. Immediate jumps asked for by the script cut the notes in phase 2; the
   finer handling, in phase 3.
