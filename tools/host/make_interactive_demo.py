#!/usr/bin/env python3
"""Writes INTERACT.MID, the demonstration of interactive music (GSEQ 1.1,
docs/m6-interactive.md) for General MIDI (.gm, FluidSynth). Convert it with

    python3 tools/host/gseq.py src/midi/INTERACT.MID -o INTERACT.GSQ --target gm

and play it with `.gsq INTERACT.GSQ` (keys in docs/programming.md).

Sections at 120 bpm (one bar = 2 s):
  intro (1 bar)  sets the instruments; the tension layers start at part
                 volume 0 and the drums silenced
  calm (8 bars)  Am F C G: pad (ch 2), piano (3), tremolo strings (4) and bass
                 (5); 4 and 5 are the tension variation, at volume 0 until the
                 game fades them in. Every two bars, hook 3 brings the drums.
                 At the end: hook 1 -> bridge, otherwise back to calm.
  bridge (1 bar) drum fill and rising brass into the fight
  fight (8 bars) guitar (7), bass (8), brass (6) and drums; mark 1 on every
                 bar, mark 5 on the last one. At the end: hook 2 -> outro,
                 otherwise back to fight.
  outro (1 bar)  falling fill; the drums are silenced again; back to calm.

    python3 tools/host/make_interactive_demo.py src/midi
"""
import struct
import sys
from pathlib import Path

PPQ = 96
BAR = 4 * PPQ
EIGHTH = PPQ // 2

events = []   # (tick, order, bytes) ; order keeps directives before notes


def at(tick, data, order=3):
    events.append((tick, order, bytes(data)))


def text(tick, value):
    body = value.encode()
    at(tick, b"\xFF\x06" + bytes([len(body)]) + body, order=0)


def note(tick, channel, pitch, velocity, length):
    # Within one tick: Note Offs first, then the pulse (drums, bass), the
    # arpeggio and guitar, and the held chords last. At 31250 baud a downbeat
    # takes about 15 ms to send; this way the beat itself goes out first.
    # The Note Off goes a tick or two early (5-10 ms), so it is not on the
    # cable in the same instant as the next downbeat: a chord change was
    # otherwise 21 bytes of Note Offs (7 ms) before the first new note.
    early = 2 if length >= PPQ else 1
    at(tick, (0x90 | channel, pitch, velocity), order=PRIORITY.get(channel, 3))
    at(tick + length - early, (0x80 | channel, pitch, 0), order=0)


def program(tick, channel, number, volume):
    at(tick, (0xC0 | channel, number), order=0)
    at(tick, (0xB0 | channel, 7, volume), order=0)


# Order of the Note Ons within one tick, by channel (0 is for Note Offs)
PRIORITY = {9: 1, 4: 1, 7: 1, 2: 2, 6: 2}

# GM programs (0-based)
PAD, PIANO, TREMOLO, ACOUSTIC_BASS, BRASS, GUITAR, FINGER_BASS = 89, 0, 44, 32, 61, 29, 33
KICK, SNARE, HAT, CRASH, TOM_HI, TOM_MID, TOM_LO = 36, 38, 42, 49, 50, 47, 43

CHORDS = [("A", 45, [57, 60, 64]), ("F", 41, [53, 57, 60]), ("C", 48, [60, 64, 67]), ("G", 43, [55, 59, 62])]


def drums(start, bars, busy):
    for bar in range(bars):
        t0 = start + bar * BAR
        for beat in range(4):
            if beat in (0, 2) or busy:
                note(t0 + beat * PPQ, 9, KICK, 110, EIGHTH)
            if beat in (1, 3):
                note(t0 + beat * PPQ, 9, SNARE, 100, EIGHTH)
        for e in range(8):
            note(t0 + e * EIGHTH, 9, HAT, 70 if e % 2 else 90, EIGHTH // 2)
        if busy:
            note(t0, 9, CRASH, 100, PPQ)


def calm_sounds(start):
    # The programs and volumes come from the intro: sent again at every loop
    # they made its first beat 6 ms later than the others
    for i in range(8):
        name, root, chord = CHORDS[i // 2]
        t0 = start + i * BAR
        if i % 2 == 0:
            for pitch in chord:
                note(t0, 1, pitch, 70, 2 * BAR)            # pad, two bars
                note(t0, 3, pitch + 12, 85, 2 * BAR)       # tension strings
            text(t0, "layer:3:10:on")                      # drums at the next prepared point
        arpeggio = chord + [chord[1] + 12] + chord[::-1][1:] + [chord[0] + 12]
        for e in range(8):
            note(t0 + e * EIGHTH, 2, arpeggio[e % len(arpeggio)], 65, EIGHTH)
            note(t0 + e * EIGHTH, 4, root, 95 if e % 2 == 0 else 75, EIGHTH - 4)
    drums(start, 8, busy=False)


def main() -> int:
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    tick = 0
    # intro: instruments, tension layers at 0, drums silenced
    at(0, b"\xFF\x51\x03" + (500000).to_bytes(3, "big"), order=0)
    for channel, prog_number, volume in ((1, PAD, 90), (2, PIANO, 80), (3, TREMOLO, 100), (4, ACOUSTIC_BASS, 100),
                                         (5, BRASS, 100), (6, GUITAR, 95), (7, FINGER_BASS, 105)):
        program(0, channel, prog_number, volume)
    text(0, "volume:0:4:0")
    text(0, "volume:0:5:0")
    text(0, "layer:0:10:off")
    for pitch in CHORDS[0][2]:
        note(0, 1, pitch, 60, BAR - 4)
    tick = BAR

    calm = tick
    text(calm, "label:calm")
    calm_sounds(calm)
    tick = calm + 8 * BAR
    text(tick, "jump:1:bridge")
    text(tick, "jump:0:calm")

    bridge = tick
    text(bridge, "label:bridge")
    text(bridge, "layer:0:10:on")
    for i, pitch in enumerate((TOM_HI, TOM_HI, TOM_MID, TOM_MID, TOM_LO, TOM_LO, SNARE, SNARE) * 2):
        note(bridge + i * (PPQ // 4), 9, pitch, 80 + i * 2, PPQ // 4)
    for i, pitch in enumerate((57, 60, 64, 69)):
        note(bridge + i * PPQ, 5, pitch, 90, PPQ - 4)
    tick = bridge + BAR

    fight = tick
    text(fight, "label:fight")
    program(fight, 5, BRASS, 100)
    program(fight, 6, GUITAR, 95)
    program(fight, 7, FINGER_BASS, 105)
    for i in range(8):
        name, root, chord = CHORDS[i % 4]
        t0 = fight + i * BAR
        text(t0, "mark:5" if i == 7 else "mark:1")
        for e in range(8):
            for pitch in (root + 12, root + 19):            # power chord
                note(t0 + e * EIGHTH, 6, pitch, 100, EIGHTH - 6)
            note(t0 + e * EIGHTH, 7, root - 12 if e % 4 == 0 else root, 100, EIGHTH - 4)
        for pitch in chord:
            note(t0, 5, pitch + 12, 100, PPQ // 2)
            note(t0 + 3 * EIGHTH, 5, pitch + 12, 90, PPQ // 4)
    drums(fight, 8, busy=True)
    tick = fight + 8 * BAR
    text(tick, "jump:2:outro")
    text(tick, "jump:0:fight")

    outro = tick
    text(outro, "label:outro")
    for i, pitch in enumerate((SNARE, SNARE, TOM_HI, TOM_HI, TOM_MID, TOM_MID, TOM_LO, TOM_LO)):
        note(outro + i * (PPQ // 2), 9, pitch, 100 - i * 6, PPQ // 2)
    note(outro, 5, 69, 90, BAR // 2)
    note(outro + BAR // 2, 5, 64, 80, BAR // 2 - 4)
    tick = outro + BAR
    text(tick - 1, "layer:0:10:off")
    text(tick, "jump:0:calm")

    events.sort(key=lambda e: (e[0], e[1]))
    track = bytearray()
    last = 0
    for t, _, data in events:
        delta = t - last
        last = t
        vlq = [delta & 0x7F]
        delta >>= 7
        while delta:
            vlq.insert(0, 0x80 | (delta & 0x7F))
            delta >>= 7
        track += bytes(vlq) + data
    track += b"\x00\xFF\x2F\x00"
    data = b"MThd" + struct.pack(">IHHH", 6, 0, 1, PPQ) + b"MTrk" + struct.pack(">I", len(track)) + track
    out.mkdir(parents=True, exist_ok=True)
    (out / "INTERACT.MID").write_bytes(data)
    print(f"{out / 'INTERACT.MID'}: {len(data)} bytes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
