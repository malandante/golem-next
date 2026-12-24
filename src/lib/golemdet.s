; Golem detection for programs on the Next. MIT licence.
;
; Tells a program, before it chooses its music, what the user has:
;
;   GD_NONE      no GOLEM.DRV installed: play the AY music.
;   GD_SILENT    GOLEM.DRV is installed and set to the Golem connector, but
;                nothing answered: the Pi is off, not connected or still
;                booting, or the driver cannot receive. Play the AY music.
;   GD_GOLEM     a Golem answered. gd_status tells its engines.
;   GD_EXTERNAL  GOLEM.DRV is set to a joystick port (.golem output
;                left|right): an external MIDI synth, which cannot answer.
;                MIDI music plays on it; whether it is switched on cannot be
;                known.
;   GD_BUSY      another program holds GOLEM.DRV (acquired): nothing asked.
;
; gd_detect asks with GET_STATUS (docs/mt32-pi-control.md) and waits for the
; answer, so it takes up to the time given when there is no Golem: call it
; once, at start-up. A Golem that is still booting does not answer: a program
; started at power-on (from the autoexec) should give it a few seconds.
;
; gd_detect   B = frames to wait for the answer (0: GD_WAIT_DEFAULT, half a
;             second at 50 Hz). Out: A = GD_*, carry clear. For GD_GOLEM,
;             gd_status holds the Golem's state (GD_ST_*); otherwise, and if
;             the Golem only acknowledged, every byte is $7F (unknown).
;             gd_caps and gd_output keep the driver's QUERY answer (L, H).
;
; Calling rules:
; - The ROM must be in MMU0/MMU1 (NextReg $50/$51 = $FF): GOLEM.DRV is
;   reached with RST $08.
; - Interrupts on: the wait is a HALT per frame (gd_detect executes EI).
; - The library and its buffers must be between $4000 and $FFFF.
; - Do not hold GOLEM.DRV: gd_detect acquires it and releases it.
; - IX and IY are preserved; AF, BC, DE and HL are not.
;
; Needs the constants of include/mt32_api.inc. The syntax is kept to what
; sjasmplus and z88dk's z80asm both accept, so the same file serves the
; assembler, C (lib/z88dk/golemdet.asm) and ZX Basic (golemdet.bas) bindings.

GD_NONE         equ 0
GD_SILENT       equ 1
GD_GOLEM        equ 2
GD_EXTERNAL     equ 3
GD_BUSY         equ 4

GD_WAIT_DEFAULT equ 25

; gd_status, as the firmware's STATUS answer
GD_ST_CAPS      equ 0           ; 2 bytes, 7 bits each: protocol capabilities
GD_ST_ENGINES   equ 2           ; bit 0 MT-32, 1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 drums
GD_ST_ENGINE    equ 3           ; active: 0 MT-32, 1 FluidSynth, 2 OPL3, 3 MiniSynth, 4 DX7, 5 drums
GD_ST_ROM       equ 4           ; MT-32 ROM set: 0 old, 1 new, 2 CM-32L
GD_ST_SOUNDFONT equ 5           ; 2 bytes, 7 bits each: SoundFont index
GD_ST_SIZE      equ 7

gd_detect:
        push ix
        ld a,b
        or a
        jr nz,gd_wait_set
        ld a,GD_WAIT_DEFAULT
gd_wait_set:
        ld (gd_wait),a
        ld hl,gd_status         ; unknown until the Golem tells
        ld b,GD_ST_SIZE
gd_clear:
        ld (hl),$7f
        inc hl
        djnz gd_clear
        xor a
        ld (gd_seen),a
        ld (gd_length),a
        ld (gd_caps),a
        ld (gd_output),a

        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_QUERY
        rst $08
        defb NEXTZXOS_M_DRVAPI
        jp c,gd_none            ; no such driver
        ld a,b
        cp MT32_SIGNATURE / 256
        jp nz,gd_none
        ld a,c
        cp MT32_SIGNATURE & 255
        jp nz,gd_none
        ld a,l
        ld (gd_caps),a
        ld a,h
        ld (gd_output),a
        or a
        ld a,GD_EXTERNAL        ; output on a joystick port
        jp nz,gd_done
        ld a,(gd_caps)
        and MT32_CAP_RX_NONBLOCKING
        ld a,GD_SILENT          ; a driver that cannot receive: no answer
        jp z,gd_done

        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_ACQUIRE
        rst $08
        defb NEXTZXOS_M_DRVAPI
        ld a,GD_BUSY
        jp c,gd_done

        ld b,16                 ; leftovers from before: not ours
gd_drain:
        push bc
        call gd_read
        ld a,c
        pop bc
        jr c,gd_release_silent
        or a
        jr z,gd_send
        djnz gd_drain

gd_send:
        xor a                   ; forget whatever the leftovers looked like
        ld (gd_seen),a
        ld (gd_length),a
        ld a,r                  ; transaction number
        and $7f
        ld (gd_request + 6),a
        ld hl,gd_request
        ld de,GD_REQUEST_SIZE
        ld b,50                 ; frames without progress before giving up
gd_write:
        push bc
        push hl
        pop ix                  ; HL in a dot command, IX in a program
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_WRITE
        rst $08
        defb NEXTZXOS_M_DRVAPI
        jr c,gd_write_failed
        ld a,d
        or e
        jr z,gd_written
        ld a,b
        or c
        pop bc
        jr nz,gd_write          ; progress: on at once
        ei
        halt
        djnz gd_write
        jr gd_release_silent
gd_write_failed:
        pop bc
        jr gd_release_silent
gd_written:
        pop bc

gd_poll:
        call gd_read
        jr c,gd_release_silent
        ld a,(gd_seen)
        cp 2
        jr z,gd_release_golem   ; STATUS (or ERROR): finished
        ld a,c
        cp MT32_MAX_READ
        jr z,gd_poll            ; a full read: more may be waiting
        ei
        halt
        ld hl,gd_wait
        dec (hl)
        jr nz,gd_poll
        ld a,(gd_seen)          ; time up: an acknowledgement is enough
        or a
        jr nz,gd_release_golem

gd_release_silent:
        ld a,GD_SILENT
        jr gd_release
gd_release_golem:
        ld a,GD_GOLEM
gd_release:
        push af
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_RELEASE
        rst $08
        defb NEXTZXOS_M_DRVAPI
        pop af
        jr gd_done
gd_none:
        xor a                   ; GD_NONE
gd_done:
        pop ix
        or a                    ; carry clear
        ret

; READ up to 16 bytes and feed them to the parser. Out: C = bytes read,
; carry if the driver failed.
gd_read:
        ld hl,gd_io
        push hl
        pop ix
        ld de,MT32_MAX_READ
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_READ
        rst $08
        defb NEXTZXOS_M_DRVAPI
        ret c
        ld a,c
        or a
        ret z
        ld b,a
        ld hl,gd_io
gd_read_byte:
        ld a,(hl)
        inc hl
        push bc
        push hl
        call gd_feed
        pop hl
        pop bc
        djnz gd_read_byte
        or a
        ret

; The parser: collects F0 ... F7 frames of up to GD_FRAME_MAX bytes and keeps
; the Golem's answers to our request (same transaction, GET_STATUS).
; gd_seen: 1 ACCEPTED, 2 STATUS or ERROR. Changes AF, BC, DE, HL.
gd_feed:
        cp $f0
        jr nz,gd_feed_next
        ld (gd_frame),a
        ld a,1
        ld (gd_length),a
        ret
gd_feed_next:
        ld c,a
        ld a,(gd_length)
        or a
        ret z                   ; outside a frame
        cp GD_FRAME_MAX
        jr nc,gd_feed_reset     ; too long: not ours
        bit 7,c
        jr z,gd_feed_store
        ld b,a
        ld a,c
        cp $f7
        jr nz,gd_feed_reset     ; another status byte: the frame is broken
        ld a,b
gd_feed_store:
        ld e,a
        ld d,0
        ld hl,gd_frame
        add hl,de
        ld (hl),c
        inc a
        ld (gd_length),a
        ld b,a                  ; length so far
        ld a,c
        cp $f7
        ret nz
        xor a                   ; a whole frame: check it, then start again
        ld (gd_length),a
        ld a,b
        cp 10
        ret c
        ld hl,gd_frame + 1
        ld de,gd_request + 1    ; 7D 47 4C 4D 01 tt as sent
        ld c,6
gd_feed_header:
        ld a,(de)
        cp (hl)
        ret nz
        inc hl
        inc de
        dec c
        jr nz,gd_feed_header
        ld a,(gd_frame + 8)     ; command answered
        cp GOLEM_CMD_GET_STATUS
        ret nz
        ld a,(gd_frame + 7)     ; kind of answer
        cp GOLEM_RESPONSE_ACCEPTED
        jr z,gd_feed_accepted
        cp GOLEM_RESPONSE_ERROR
        jr z,gd_feed_final      ; a Golem all the same
        cp GOLEM_RESPONSE_STATUS
        ret nz
        ld a,b
        cp 10 + GD_ST_SIZE
        ret nz
        ld hl,gd_frame + 9
        ld de,gd_status
        ld bc,GD_ST_SIZE
        ldir
gd_feed_final:
        ld a,2
        ld (gd_seen),a
        ret
gd_feed_accepted:
        ld a,(gd_seen)
        or a
        ret nz
        inc a
        ld (gd_seen),a
        ret
gd_feed_reset:
        xor a
        ld (gd_length),a
        ret

GD_FRAME_MAX    equ 20
GD_REQUEST_SIZE equ 9

gd_request:
        defb $f0,GOLEM_SYSEX_MANUFACTURER,GOLEM_SIGNATURE_0,GOLEM_SIGNATURE_1
        defb GOLEM_SIGNATURE_2,GOLEM_PROTOCOL_VERSION,0,GOLEM_CMD_GET_STATUS,$f7
gd_status:
        defs GD_ST_SIZE
gd_caps:
        defb 0
gd_output:
        defb 0
gd_wait:
        defb 0
gd_seen:
        defb 0
gd_length:
        defb 0
gd_io:
        defs MT32_MAX_READ
gd_frame:
        defs GD_FRAME_MAX
