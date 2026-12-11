#!/usr/bin/env python3
"""Convert music into GSEQ, the M6 sequence format (docs/m6-gseq.md, phase 2
interactive records in docs/m6-interactive.md).

Input is a Standard MIDI File (format 0 or 1, PPQN) or a JSON list of timed
MIDI messages, which is what game-specific extractors produce. Output is a
.GSQ file and a report with warnings (cable bandwidth, notes left sounding at
the loop point, SysEx packets that had to be joined or delayed).

The Next only compares deadlines and copies bytes, so everything fixed is
resolved here: tracks are merged, ticks become milliseconds through the tempo
map with exact arithmetic, and every message carries its explicit status.
"""

from __future__ import annotations

import argparse
import json
import struct
import sys
from dataclasses import dataclass, field
from fractions import Fraction
from pathlib import Path

MAGIC = b"GSEQ"
VERSION_MAJOR = 1
VERSION_MINOR = 0
VERSION_MINOR_HOOKS = 1      # GSEQ 1.1: interactive records (labels, hooks, marks)
HEADER_SIZE = 32
FLAG_LOOP = 0x0001
FLAG_HOOKS = 0x0002
TARGETS = {"any": 0, "mt32": 1, "gm": 2}  # header byte 15: synth the music was made for

KIND_CONTROL = 0xFF
KIND_SYSEX = 0xF0
OP_END = 0x00
OP_NOTICE = 0x01
OP_LOOP_START = 0x02
OP_LABEL = 0x03       # jump destination: label index; the next record counts from here
OP_LABELS = 0x04      # label table, first record: count, count x (offset 3, ms 4)
OP_MARK = 0x10        # mark n for the game
OP_JUMP = 0x20        # jump hook: n, offset 3, ms 4, k, k x (channel, note, ms left 2)
OP_LAYER = 0x22       # layer hook: n, channel, on
OP_VOLUME = 0x23      # part volume hook: n, channel, volume, fade ms 2
MAX_JUMP_NOTES = 32
DIRECTIVES = ("label", "jump", "mark", "layer", "volume")

WIRE_BYTES_PER_SECOND = 3125  # 31250 baud, 10 bits per byte
MAX_DELTA = (1 << 28) - 1
MAX_SYSEX = 65535


class GseqError(ValueError):
    """Input that cannot be represented in GSEQ."""


# ---------------------------------------------------------------- data model

@dataclass
class Message:
    """One record before encoding: a MIDI message or a control order."""

    ms: int
    data: bytes = b""          # complete MIDI message (status first), if any
    control: int | None = None  # control order, if this is a control record
    params: bytes = b""
    target: str | None = None   # label name: of a label, or the destination of a jump
    hook: int = 0               # jump hook number
    notes: list[tuple[int, int, int]] = field(default_factory=list)  # jump: notes left sounding

    def wire_length(self) -> int:
        return len(self.data)


@dataclass
class Sequence:
    messages: list[Message]
    end_ms: int
    loop_ms: int | None = None
    warnings: list[str] = field(default_factory=list)
    target: int = 0
    labels: list[str] = field(default_factory=list)   # label names, index order


# ---------------------------------------------------------------- helpers

def encode_vlq(value: int) -> bytes:
    if value < 0 or value > MAX_DELTA:
        raise GseqError(f"VLQ value out of range: {value}")
    out = [value & 0x7F]
    value >>= 7
    while value:
        out.insert(0, 0x80 | (value & 0x7F))
        value >>= 7
    return bytes(out)


def read_vlq(data: bytes, pos: int, limit: int | None = None) -> tuple[int, int]:
    limit = len(data) if limit is None else limit
    value = 0
    for _ in range(4):
        if pos >= limit:
            raise GseqError("truncated VLQ")
        byte = data[pos]
        pos += 1
        value = (value << 7) | (byte & 0x7F)
        if not byte & 0x80:
            return value, pos
    raise GseqError("VLQ longer than 4 bytes")


def channel_data_length(status: int) -> int:
    return 1 if status & 0xF0 in (0xC0, 0xD0) else 2


def check_message(data: bytes) -> None:
    """Raise GseqError unless data is one complete, valid MIDI message."""
    if not data:
        raise GseqError("empty message")
    status = data[0]
    if 0x80 <= status <= 0xEF:
        if len(data) != 1 + channel_data_length(status):
            raise GseqError(f"channel message {data.hex(' ')} has the wrong length")
        if any(b & 0x80 for b in data[1:]):
            raise GseqError(f"channel message {data.hex(' ')} has 8-bit data")
    elif status == 0xF0:
        if len(data) < 2 or data[-1] != 0xF7:
            raise GseqError("SysEx does not end with F7")
        if any(b & 0x80 for b in data[1:-1]):
            raise GseqError("SysEx has 8-bit data before F7")
        if len(data) - 1 > MAX_SYSEX:
            raise GseqError("SysEx longer than 65535 bytes")
    else:
        raise GseqError(f"status {status:02X} is not supported in GSEQ v1")


# ---------------------------------------------------------------- SMF input

@dataclass
class _SmfEvent:
    tick: int
    track: int
    order: int
    kind: str           # "midi", "tempo", "marker", "end"
    data: bytes = b""
    tempo: int = 0
    text: str = ""


def _parse_track(chunk: bytes, track: int, warnings: list[str]) -> list[_SmfEvent]:
    events: list[_SmfEvent] = []
    pos, tick, running, order = 0, 0, 0, 0
    pending_sysex: bytearray | None = None  # F0 packet waiting for F7 packets
    pending_tick = 0
    while pos < len(chunk):
        delta, pos = read_vlq(chunk, pos)
        tick += delta
        if pos >= len(chunk):
            raise GseqError(f"track {track}: ends before an event")
        status = chunk[pos]
        if status == 0xFF:
            if pos + 2 > len(chunk):
                raise GseqError(f"track {track}: truncated meta event")
            meta = chunk[pos + 1]
            length, pos = read_vlq(chunk, pos + 2)
            body = chunk[pos:pos + length]
            if len(body) != length:
                raise GseqError(f"track {track}: truncated meta event")
            pos += length
            running = 0
            if meta == 0x51:
                if length != 3:
                    raise GseqError(f"track {track}: tempo event must have 3 bytes")
                value = int.from_bytes(body, "big")
                if value == 0:
                    raise GseqError(f"track {track}: tempo 0")
                events.append(_SmfEvent(tick, track, order, "tempo", tempo=value))
            elif meta in (0x06, 0x01):
                text = body.decode("latin-1").strip()
                if meta == 0x06 or text.lower().split(":", 1)[0] in DIRECTIVES:
                    events.append(_SmfEvent(tick, track, order, "marker", text=text))
            elif meta == 0x2F:
                events.append(_SmfEvent(tick, track, order, "end"))
                order += 1
                break
            order += 1
            continue
        if status in (0xF0, 0xF7):
            length, pos = read_vlq(chunk, pos + 1)
            body = chunk[pos:pos + length]
            if len(body) != length:
                raise GseqError(f"track {track}: truncated SysEx")
            pos += length
            running = 0
            if status == 0xF0:
                if pending_sysex is not None:
                    raise GseqError(f"track {track}: new F0 while a SysEx is open")
                message = bytearray(b"\xF0") + body
                if message[-1] == 0xF7:
                    events.append(_SmfEvent(tick, track, order, "midi", bytes(message)))
                    order += 1
                else:
                    pending_sysex, pending_tick = message, tick
            else:
                if pending_sysex is None:
                    raise GseqError(f"track {track}: F7 escape packets are not supported")
                pending_sysex += body
                if pending_sysex[-1] == 0xF7:
                    if tick != pending_tick:
                        warnings.append(
                            f"track {track}: SysEx split over ticks {pending_tick}-{tick} "
                            "joined and sent whole at the first tick")
                    events.append(_SmfEvent(pending_tick, track, order, "midi", bytes(pending_sysex)))
                    order += 1
                    pending_sysex = None
            continue
        if status & 0x80:
            if status > 0xEF:
                raise GseqError(f"track {track}: status {status:02X} is not allowed in an SMF track")
            running = status
            pos += 1
        elif not running:
            raise GseqError(f"track {track}: running status without a previous status")
        size = channel_data_length(running)
        body = chunk[pos:pos + size]
        if len(body) != size:
            raise GseqError(f"track {track}: truncated channel event")
        pos += size
        events.append(_SmfEvent(tick, track, order, "midi", bytes([running]) + body))
        order += 1
    if pending_sysex is not None:
        raise GseqError(f"track {track}: SysEx without its final F7")
    return events


def read_smf(data: bytes, warnings: list[str]) -> tuple[list[_SmfEvent], int]:
    """Return the merged SMF events (tick order, ties by track) and the PPQN."""
    if data[:4] != b"MThd" or len(data) < 14:
        raise GseqError("not a Standard MIDI File")
    header_length, smf_format, tracks, division = struct.unpack(">IHHH", data[4:14])
    if header_length < 6:
        raise GseqError("MThd too short")
    if smf_format not in (0, 1):
        raise GseqError(f"SMF format {smf_format} is not supported (0 or 1)")
    if division & 0x8000 or division == 0:
        raise GseqError("SMPTE or zero division is not supported")
    pos = 8 + header_length
    events: list[_SmfEvent] = []
    track = 0
    while pos + 8 <= len(data) and track < tracks:
        kind = data[pos:pos + 4]
        length = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + length]
        if len(body) != length:
            raise GseqError("chunk runs past the end of the file")
        pos += 8 + length
        if kind != b"MTrk":
            continue  # unknown chunks are skipped, as the SMF spec asks
        events.extend(_parse_track(body, track, warnings))
        track += 1
    if track != tracks:
        raise GseqError(f"header declares {tracks} tracks, found {track}")
    events.sort(key=lambda e: (e.tick, e.track, e.order))
    return events, division


def smf_to_messages(data: bytes, warnings: list[str]) -> tuple[list[Message], int, dict[str, int]]:
    """Convert to timed messages. Returns messages, end ms and marker times."""
    events, division = read_smf(data, warnings)
    tempo = 500000
    last_tick = 0
    elapsed_us = Fraction(0)
    messages: list[Message] = []
    markers: dict[str, int] = {}
    end_ms = 0

    def to_ms(us: Fraction) -> int:
        return int((us / 1000) + Fraction(1, 2))  # nearest, halves up

    for event in events:
        elapsed_us += Fraction((event.tick - last_tick) * tempo, division)
        last_tick = event.tick
        ms = to_ms(elapsed_us)
        if event.kind == "tempo":
            tempo = event.tempo
        elif event.kind == "midi":
            check_message(event.data)
            messages.append(Message(ms, event.data))
        elif event.kind == "marker":
            key = event.text.lower()
            if key in ("loopstart", "loopend") and key not in markers:
                markers[key] = ms
            elif key.split(":", 1)[0] in DIRECTIVES:
                messages.append(parse_directive(event.text, ms))
        end_ms = max(end_ms, ms)
    return messages, end_ms, markers


def parse_directive(text: str, ms: int) -> Message:
    """label:<name>, jump:<n>:<name>, mark:<n>, layer:<n>:<ch>:on|off,
    volume:<n>:<ch>:<vol>[:<ms>] (docs/m6-interactive.md)."""
    parts = text.strip().split(":")
    kind = parts[0].lower()

    def number(value: str, low: int, high: int, what: str) -> int:
        try:
            result = int(value)
        except ValueError:
            raise GseqError(f"{text!r}: {what} must be a number") from None
        if not low <= result <= high:
            raise GseqError(f"{text!r}: {what} must be {low}-{high}")
        return result

    def name(value: str) -> str:
        if not value or not all(c.isalnum() or c == "_" for c in value):
            raise GseqError(f"{text!r}: label names use letters, digits and _")
        return value.lower()

    if kind == "label" and len(parts) == 2:
        return Message(ms, control=OP_LABEL, target=name(parts[1]))
    if kind == "jump" and len(parts) == 3:
        return Message(ms, control=OP_JUMP, hook=number(parts[1], 0, 255, "hook"), target=name(parts[2]))
    if kind == "mark" and len(parts) == 2:
        return Message(ms, control=OP_MARK, params=bytes([number(parts[1], 1, 255, "mark")]))
    if kind == "layer" and len(parts) == 4 and parts[3].lower() in ("on", "off"):
        return Message(ms, control=OP_LAYER, params=bytes([
            number(parts[1], 0, 255, "hook"), number(parts[2], 1, 16, "channel") - 1,
            int(parts[3].lower() == "on")]))
    if kind == "volume" and len(parts) in (4, 5):
        fade = number(parts[4], 0, 65535, "fade time") if len(parts) == 5 else 0
        return Message(ms, control=OP_VOLUME, params=bytes([
            number(parts[1], 0, 255, "hook"), number(parts[2], 1, 16, "channel") - 1,
            number(parts[3], 0, 127, "volume")]) + fade.to_bytes(2, "little"))
    raise GseqError(f"{text!r}: not a valid {kind} directive")


# ---------------------------------------------------------------- JSON input

def json_to_messages(text: str) -> tuple[list[Message], int, dict[str, int]]:
    """JSON: {"messages": [{"ms": 0, "bytes": "90 3c 64"}, ...],
    optional "end_ms", "loop_start_ms", "loop_end_ms"}. An item may also be
    {"ms": ..., "notice": n} or {"ms": ..., "directive": "jump:1:fight"}."""
    document = json.loads(text)
    messages: list[Message] = []
    previous = 0
    for item in document["messages"]:
        ms = int(item["ms"])
        if ms < previous:
            raise GseqError("JSON messages must be in time order")
        previous = ms
        if "directive" in item:
            messages.append(parse_directive(str(item["directive"]), ms))
            continue
        if "notice" in item:
            messages.append(Message(ms, control=OP_NOTICE, params=bytes([int(item["notice"]) & 0xFF])))
            continue
        data = bytes.fromhex(item["bytes"])
        check_message(data)
        messages.append(Message(ms, data))
    end_ms = int(document.get("end_ms", previous))
    markers = {}
    if "loop_start_ms" in document:
        markers["loopstart"] = int(document["loop_start_ms"])
    if "loop_end_ms" in document:
        markers["loopend"] = int(document["loop_end_ms"])
    return messages, end_ms, markers


# ---------------------------------------------------------------- shaping

def build_sequence(messages: list[Message], end_ms: int, markers: dict[str, int],
                   loop: bool, loop_start_ms: int | None, sysex_gap_ms: int | None) -> Sequence:
    warnings: list[str] = []
    if loop_start_ms is None and "loopstart" in markers:
        loop_start_ms = markers["loopstart"]
    if loop_start_ms is not None:
        loop = True
    if "loopend" in markers and loop:
        loop_end = markers["loopend"]
        dropped = [m for m in messages if m.ms >= loop_end]
        if dropped:
            warnings.append(f"{len(dropped)} messages at or after loopEnd ({loop_end} ms) dropped")
        messages = [m for m in messages if m.ms < loop_end]
        end_ms = loop_end
    if loop and loop_start_ms is None:
        loop_start_ms = 0

    messages = list(messages)
    if sysex_gap_ms is not None:
        messages = _apply_sysex_gap(messages, sysex_gap_ms, warnings)
    if messages:
        end_ms = max(end_ms, messages[-1].ms)

    if loop:
        if not 0 <= loop_start_ms <= end_ms:
            raise GseqError("loop start is outside the sequence")
        index = next((i for i, m in enumerate(messages) if m.ms >= loop_start_ms), len(messages))
        messages.insert(index, Message(loop_start_ms, control=OP_LOOP_START))
        _check_hanging_notes(messages, warnings)

    labels: list[str] = []
    if any(m.control in (OP_LABEL, OP_JUMP, OP_MARK, OP_LAYER, OP_VOLUME) for m in messages):
        messages, labels = _shape_interactive(messages, warnings)
    _check_bandwidth(messages, warnings)
    return Sequence(messages, end_ms, loop_start_ms if loop else None, warnings, labels=labels)


def _is_note_off(message: Message) -> bool:
    data = message.data
    return len(data) == 3 and (data[0] & 0xF0 == 0x80 or (data[0] & 0xF0 == 0x90 and data[2] == 0))


def _shape_interactive(messages: list[Message], warnings: list[str]) -> tuple[list[Message], list[str]]:
    """Order ties, check labels, precompute the notes each jump leaves sounding
    and put the label table first."""
    def rank(message: Message) -> int:
        # Same millisecond: Note Off, jumps (the end of what came before), labels,
        # then marks, layers and volumes (the start of what follows, so they
        # also run after a jump to that label), then the rest.
        if _is_note_off(message):
            return 0
        if message.control == OP_JUMP:
            return 1
        if message.control in (OP_LABEL, OP_LOOP_START):
            return 2
        if message.control in (OP_MARK, OP_LAYER, OP_VOLUME):
            return 3
        return 4
    messages = sorted(messages, key=lambda m: (m.ms, rank(m)))

    labels: list[str] = []
    for message in messages:
        if message.control == OP_LABEL:
            if message.target in labels:
                raise GseqError(f"label {message.target!r} defined twice")
            labels.append(message.target)
            message.params = bytes([len(labels) - 1])
    if len(labels) > 255:
        raise GseqError("more than 255 labels")
    for message in messages:
        if message.control == OP_JUMP and message.target not in labels:
            raise GseqError(f"jump to undefined label {message.target!r}")

    # Notes sounding at each jump, and when each one's Note Off comes.
    sounding: dict[tuple[int, int], int] = {}     # (channel, note) -> index of its Note On
    off_ms: dict[int, int] = {}
    at_jump: dict[int, list[int]] = {}
    state: dict[int, dict[str, int]] = {}         # channel -> program/cc7/cc10/cc64
    snapshots: dict[int, dict[int, dict[str, int]]] = {}
    open_labels: list[int] = []   # labels whose snapshot waits for the end of their millisecond
    for index, message in enumerate(messages):
        data = message.data
        while open_labels and messages[open_labels[0]].ms < message.ms:
            snapshots[open_labels.pop(0)] = {c: dict(v) for c, v in state.items()}
        if message.control == OP_LABEL:
            open_labels.append(index)   # what plays in its own millisecond is replayed after a jump
            continue
        if message.control == OP_JUMP:
            snapshots[index] = {c: dict(v) for c, v in state.items()}
            at_jump[index] = list(sounding.values())
            continue
        if not data or data[0] >= 0xF0:
            continue
        kind, channel = data[0] & 0xF0, data[0] & 0x0F
        if _is_note_off(message):
            on = sounding.pop((channel, data[1]), None)
            if on is not None:
                off_ms[on] = message.ms
        elif kind == 0x90:
            sounding[(channel, data[1])] = index
        elif kind == 0xC0:
            state.setdefault(channel, {})["program"] = data[1]
        elif kind == 0xB0 and data[1] in (7, 10, 64):
            state.setdefault(channel, {})[f"cc{data[1]}"] = data[2]

    for index in open_labels:
        snapshots[index] = {c: dict(v) for c, v in state.items()}
    label_index = {m.target: i for i, m in enumerate(messages) if m.control == OP_LABEL}
    for index, ons in at_jump.items():
        jump = messages[index]
        notes = []
        for on in sorted(ons):
            data = messages[on].data
            if on not in off_ms:
                warnings.append(f"jump:{jump.hook}:{jump.target} at {jump.ms} ms: note ch{(data[0] & 15) + 1}:"
                                f"{data[1]} never ends; it is not released if the jump is taken")
                continue
            notes.append((data[0] & 0x0F, data[1], min(off_ms[on] - jump.ms, 65535)))
        if len(notes) > MAX_JUMP_NOTES:
            raise GseqError(f"jump:{jump.hook}:{jump.target} at {jump.ms} ms: {len(notes)} notes sounding "
                            f"(at most {MAX_JUMP_NOTES})")
        jump.notes = notes
        source, destination = snapshots[index], snapshots[label_index[jump.target]]
        for channel in sorted(set(source) & set(destination)):
            for key in sorted(set(source[channel]) | set(destination[channel])):
                before, after = source[channel].get(key), destination[channel].get(key)
                if before is not None and after is not None and before != after:
                    warnings.append(f"jump:{jump.hook}:{jump.target} at {jump.ms} ms: channel {channel + 1} "
                                    f"{key} is {before} here but {after} at the label")
    rhythm = [m.ms for m in messages if m.control == OP_LAYER and m.params[1] == 9]
    if rhythm:
        warnings.append(f"{len(rhythm)} layer event(s) on channel 10 (first at {rhythm[0]} ms): "
                        "on an MT-32 that is the rhythm part")
    if labels:
        messages.insert(0, Message(0, control=OP_LABELS, params=bytes(1 + 7 * len(labels))))
    return messages, labels


def _apply_sysex_gap(messages: list[Message], gap_ms: int, warnings: list[str]) -> list[Message]:
    out: list[Message] = []
    earliest = 0
    delayed = 0
    for message in messages:
        ms = message.ms
        if ms < earliest:
            delayed += 1
            ms = earliest
        out.append(Message(ms, message.data, message.control, message.params))
        if message.data[:1] == b"\xF0":
            wire_ms = -(-len(message.data) * 1000 // WIRE_BYTES_PER_SECOND)
            earliest = ms + wire_ms + gap_ms
    if delayed:
        warnings.append(f"--sysex-gap delayed {delayed} messages")
    return out


def _check_hanging_notes(messages: list[Message], warnings: list[str]) -> None:
    sounding: set[tuple[int, int]] = set()
    for message in messages:
        data = message.data
        if not data:
            continue
        kind, channel = data[0] & 0xF0, data[0] & 0x0F
        if kind == 0x90 and data[2]:
            sounding.add((channel, data[1]))
        elif kind == 0x80 or (kind == 0x90 and not data[2]):
            sounding.discard((channel, data[1]))
    if sounding:
        notes = ", ".join(f"ch{c + 1}:{n}" for c, n in sorted(sounding))
        warnings.append(f"notes still sounding at the loop point: {notes}")


def _check_bandwidth(messages: list[Message], warnings: list[str]) -> None:
    wire_free = Fraction(0)
    worst, worst_ms = Fraction(0), 0
    for message in messages:
        if not message.data:
            continue
        start = max(Fraction(message.ms), wire_free)
        late = start - message.ms
        if late > worst:
            worst, worst_ms = late, message.ms
        wire_free = start + Fraction(len(message.data) * 1000, WIRE_BYTES_PER_SECOND)
    if worst > 10:
        warnings.append(f"cable too slow: up to {float(worst):.0f} ms late (around {worst_ms} ms)")


# ---------------------------------------------------------------- encoding

def encode(sequence: Sequence) -> bytes:
    body = bytearray()
    channel_mask = 0
    loop_offset = 0
    last_ms = 0
    label_at: dict[str, tuple[int, int]] = {}      # name -> (offset after the label record, ms)
    jumps: list[tuple[int, Message]] = []         # (offset of the jump parameters, message)
    table_at = None
    hooks = False
    for message in sequence.messages:
        body += encode_vlq(message.ms - last_ms)
        last_ms = message.ms
        if message.control is not None:
            params = message.params
            if message.control == OP_JUMP:
                hooks = True
                params = bytes([message.hook]) + bytes(7) + bytes([len(message.notes)]) + b"".join(
                    bytes([channel, note]) + left.to_bytes(2, "little") for channel, note, left in message.notes)
            elif message.control in (OP_LABEL, OP_MARK, OP_LAYER, OP_VOLUME, OP_LABELS):
                hooks = True
            body += bytes([KIND_CONTROL, message.control]) + encode_vlq(len(params))
            if message.control == OP_JUMP:
                jumps.append((len(body), message))
            elif message.control == OP_LABELS:
                table_at = len(body)
            body += params
            if message.control == OP_LOOP_START:
                loop_offset = len(body)
            elif message.control == OP_LABEL:
                label_at[message.target] = (len(body), message.ms)
        elif message.data[0] == 0xF0:
            body += bytes([KIND_SYSEX]) + encode_vlq(len(message.data) - 1) + message.data[1:]
        else:
            body += message.data
            channel_mask |= 1 << (message.data[0] & 0x0F)
    body += encode_vlq(sequence.end_ms - last_ms) + bytes([KIND_CONTROL, OP_END, 0])
    if len(body) >= 1 << 24:
        raise GseqError("sequence longer than 16 MB")
    for at, message in jumps:
        offset, ms = label_at[message.target]
        body[at + 1:at + 8] = offset.to_bytes(3, "little") + struct.pack("<I", ms)
    if table_at is not None:
        table = bytearray([len(sequence.labels)])
        for name in sequence.labels:
            offset, ms = label_at[name]
            table += offset.to_bytes(3, "little") + struct.pack("<I", ms)
        body[table_at:table_at + len(table)] = table
    looping = sequence.loop_ms is not None
    flags = (FLAG_LOOP if looping else 0) | (FLAG_HOOKS if hooks else 0)
    header = struct.pack(
        "<4sBBHHH",
        MAGIC, VERSION_MAJOR, VERSION_MINOR_HOOKS if hooks else VERSION_MINOR, HEADER_SIZE,
        flags, channel_mask)
    header += len(body).to_bytes(3, "little") + bytes([sequence.target])
    header += struct.pack("<I", sequence.end_ms)
    header += loop_offset.to_bytes(3, "little") + b"\0"
    header += struct.pack("<IHH", sequence.loop_ms or 0, sum(body) & 0xFFFF, 0)
    assert len(header) == HEADER_SIZE
    return bytes(header + body)


# ---------------------------------------------------------------- decoding

@dataclass
class Decoded:
    header: dict[str, int]
    records: list[tuple[int, str, bytes]]   # (ms, kind, payload)
    labels: list[tuple[int, int]] = field(default_factory=list)   # (offset, ms) by index
    jumps: list[dict] = field(default_factory=list)


def decode(data: bytes) -> Decoded:
    """Parse and check a GSEQ file the way the Next library will."""
    if len(data) < HEADER_SIZE or data[:4] != MAGIC:
        raise GseqError("not a GSEQ file")
    major, minor, header_size, flags, mask = struct.unpack("<BBHHH", data[4:12])
    if major != VERSION_MAJOR:
        raise GseqError(f"unsupported GSEQ major version {major}")
    length = int.from_bytes(data[12:15], "little")
    target = data[15]
    end_ms = struct.unpack("<I", data[16:20])[0]
    loop_offset = int.from_bytes(data[20:23], "little")
    loop_ms, checksum = struct.unpack("<IH", data[24:30])
    body = data[header_size:header_size + length]
    if len(body) != length:
        raise GseqError("data shorter than the header says")
    if sum(body) & 0xFFFF != checksum:
        raise GseqError("checksum mismatch")
    records: list[tuple[int, str, bytes]] = []
    pos, ms = 0, 0
    offsets = set()
    label_ends: dict[int, int] = {}   # offset after each label record -> its ms
    while True:
        offsets.add(pos)
        delta, pos = read_vlq(body, pos)
        ms += delta
        if pos >= len(body):
            raise GseqError("record without kind")
        kind = body[pos]
        pos += 1
        if 0x80 <= kind <= 0xEF:
            size = channel_data_length(kind)
            payload = body[pos - 1:pos + size]
            if len(payload) != 1 + size or any(b & 0x80 for b in payload[1:]):
                raise GseqError("bad channel message")
            pos += size
            records.append((ms, "midi", bytes(payload)))
        elif kind == KIND_SYSEX:
            size, pos = read_vlq(body, pos)
            payload = b"\xF0" + body[pos:pos + size]
            pos += size
            check_message(payload)
            records.append((ms, "midi", payload))
        elif kind == KIND_CONTROL:
            if pos >= len(body):
                raise GseqError("truncated control record")
            op = body[pos]
            size, pos = read_vlq(body, pos + 1)
            params = body[pos:pos + size]
            if len(params) != size:
                raise GseqError("truncated control record")
            pos += size
            records.append((ms, f"control:{op:02x}", bytes(params)))
            if op == OP_LABEL:
                label_ends[pos] = ms
            if op == OP_END:
                break
        else:
            raise GseqError(f"invalid record kind {kind:02X}")
    if pos != len(body):
        raise GseqError("bytes after the end record")
    if ms != end_ms:
        raise GseqError("end record time does not match the header")
    if flags & FLAG_LOOP and loop_offset not in offsets:
        raise GseqError("loop offset is not at a record boundary")
    labels, jumps = _check_interactive(records, offsets, label_ends)
    header = {"major": major, "minor": minor, "flags": flags, "channel_mask": mask,
              "length": length, "target": target, "end_ms": end_ms, "loop_offset": loop_offset, "loop_ms": loop_ms}
    return Decoded(header, records, labels, jumps)


def _check_interactive(records, offsets, label_ends) -> tuple[list[tuple[int, int]], list[dict]]:
    labels: list[tuple[int, int]] = []
    jumps: list[dict] = []
    for index, (ms, kind, params) in enumerate(records):
        if kind == f"control:{OP_LABELS:02x}":
            if index != 0 or not params or len(params) != 1 + 7 * params[0]:
                raise GseqError("label table must be the first record and complete")
            for i in range(params[0]):
                entry = params[1 + 7 * i:8 + 7 * i]
                labels.append((int.from_bytes(entry[:3], "little"), struct.unpack("<I", entry[3:])[0]))
        elif kind == f"control:{OP_JUMP:02x}":
            if len(params) < 9 or len(params) != 9 + 4 * params[8]:
                raise GseqError("bad jump record")
            offset = int.from_bytes(params[1:4], "little")
            to_ms = struct.unpack("<I", params[4:8])[0]
            if label_ends.get(offset) != to_ms:
                raise GseqError("jump destination is not right after a label")
            notes = [(params[9 + 4 * i], params[10 + 4 * i], params[11 + 4 * i] | params[12 + 4 * i] << 8)
                     for i in range(params[8])]
            jumps.append({"ms": ms, "hook": params[0], "offset": offset, "to_ms": to_ms, "notes": notes})
        elif kind in (f"control:{OP_MARK:02x}",) and len(params) != 1:
            raise GseqError("bad mark record")
        elif kind == f"control:{OP_LAYER:02x}" and (len(params) != 3 or params[1] > 15 or params[2] > 1):
            raise GseqError("bad layer record")
        elif kind == f"control:{OP_VOLUME:02x}" and (len(params) != 5 or params[1] > 15 or params[2] > 127):
            raise GseqError("bad volume record")
    for offset, ms in labels:
        if label_ends.get(offset) != ms:
            raise GseqError("label table entry is not right after a label")
    return labels, jumps


def wire_bytes(decoded: Decoded) -> bytes:
    """Bytes that a player sends for one pass (no loop repetition)."""
    return b"".join(payload for _, kind, payload in decoded.records if kind == "midi")


# ---------------------------------------------------------------- CLI

def convert(source: bytes, is_json: bool, loop: bool = False, loop_start_ms: int | None = None,
            sysex_gap_ms: int | None = None, target: str = "any") -> tuple[bytes, Sequence]:
    warnings: list[str] = []
    if is_json:
        messages, end_ms, markers = json_to_messages(source.decode("utf-8"))
    else:
        messages, end_ms, markers = smf_to_messages(source, warnings)
    sequence = build_sequence(messages, end_ms, markers, loop, loop_start_ms, sysex_gap_ms)
    sequence.warnings[:0] = warnings
    sequence.target = TARGETS[target]
    return encode(sequence), sequence


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path, help=".mid/.smf or .json")
    parser.add_argument("-o", "--output", type=Path, required=True)
    parser.add_argument("--loop", action="store_true", help="loop the whole piece")
    parser.add_argument("--loop-start-ms", type=int, help="loop back to this time")
    parser.add_argument("--sysex-gap", type=int, metavar="MS",
                        help="silence after each SysEx leaves the cable (real MT-32)")
    parser.add_argument("--target", choices=tuple(TARGETS), default="any",
                        help="synth the music was made for (header byte 15)")
    parser.add_argument("--report", type=Path, help="write a JSON report")
    args = parser.parse_args(argv)
    try:
        output, sequence = convert(args.input.read_bytes(), args.input.suffix.lower() == ".json",
                                   args.loop, args.loop_start_ms, args.sysex_gap, args.target)
    except GseqError as error:
        print(f"{args.input}: {error}", file=sys.stderr)
        return 1
    args.output.write_bytes(output)
    decoded = decode(output)
    report = {
        "input": str(args.input), "output": str(args.output), "bytes": len(output),
        "messages": sum(1 for _, kind, _ in decoded.records if kind == "midi"),
        "wire_bytes": len(wire_bytes(decoded)), "duration_ms": decoded.header["end_ms"],
        "target": args.target, "loop_ms": sequence.loop_ms, "channel_mask": f"{decoded.header['channel_mask']:04x}",
        "banks_8k": -(-len(output) // 8192), "warnings": sequence.warnings,
    }
    if decoded.labels:
        report["labels"] = [{"index": i, "name": name, "offset": offset, "ms": ms}
                            for i, (name, (offset, ms)) in enumerate(zip(sequence.labels, decoded.labels))]
    hooks = [{"ms": ms, "kind": kind, "params": params.hex(" ")} for ms, kind, params in decoded.records
             if kind in (f"control:{OP_MARK:02x}", f"control:{OP_LAYER:02x}", f"control:{OP_VOLUME:02x}")]
    if decoded.jumps or hooks:
        names = {offset: sequence.labels[i] for i, (offset, _) in enumerate(decoded.labels)}
        report["jumps"] = [{"ms": j["ms"], "hook": j["hook"], "to": names.get(j["offset"]), "to_ms": j["to_ms"],
                            "notes_left_sounding": len(j["notes"])} for j in decoded.jumps]
        report["marks_and_hooks"] = hooks
    if args.report:
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"{args.output}: {len(output)} bytes, {report['messages']} messages, "
          f"{report['duration_ms']} ms, {report['banks_8k']} bank(s) of 8K")
    for label in report.get("labels", []):
        print(f"label {label['index']}: {label['name']} at {label['ms']} ms (GsGoto / gs_goto index)")
    for jump in report.get("jumps", []):
        print(f"jump hook {jump['hook']} at {jump['ms']} ms -> {jump['to']}")
    for warning in sequence.warnings:
        print(f"warning: {warning}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
