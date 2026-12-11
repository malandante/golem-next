; golem-next .GOLEM module: Golem control client: request, response wait and validation.
; Included by src/dot/golem_cli.s; not assembled on its own. Uses the
; constants and labels defined there and in the other modules.

send_golem_control:
        ld a,$f0
        ld (IO_BUFFER),a
        ld a,GOLEM_SYSEX_MANUFACTURER
        ld (IO_BUFFER+1),a
        ld a,GOLEM_SIGNATURE_0
        ld (IO_BUFFER+2),a
        ld a,GOLEM_SIGNATURE_1
        ld (IO_BUFFER+3),a
        ld a,GOLEM_SIGNATURE_2
        ld (IO_BUFFER+4),a
        ld a,GOLEM_PROTOCOL_VERSION
        ld (IO_BUFFER+5),a
        ld a,(golem_transaction)
        ld (IO_BUFFER+6),a
        ld a,(golem_command)
        ld (IO_BUFFER+7),a
        ld a,(golem_command)
        or a                    ; GOLEM_CMD_GET_STATUS: no payload
        jr z,.no_payload
        ld a,(golem_value)
        ld (IO_BUFFER+8),a
        ld a,(golem_command)
        cp GOLEM_CMD_SET_PARAM
        ld a,(golem_value2)
        jr z,.second
        ld a,(golem_command)
        cp GOLEM_CMD_SET_SOUNDFONT
        jr z,.soundfont
        ld a,$f7
        ld (IO_BUFFER+9),a
        ld hl,IO_BUFFER
        ld de,10
        call write_all
        ret c
        jr wait_golem_response
.no_payload:
        ld a,$f7
        ld (IO_BUFFER+8),a
        ld hl,IO_BUFFER
        ld de,9
        call write_all
        ret c
        jr wait_golem_response
.soundfont:
        xor a                   ; high seven bits; CLI currently accepts 0..127
.second:
        ld (IO_BUFFER+9),a
        ld a,$f7
        ld (IO_BUFFER+10),a
        ld hl,IO_BUFFER
        ld de,11
        call write_all
        ret c
        jr wait_golem_response

; .MT32, .GM and .OPL3 (CLI_ENGINE 1-3): before play and note, ask a Golem for
; the engine and wait until it is ready (#76). A synth that does not answer
; ACCEPTED within GOLEM_ACCEPT_FRAMES, or a driver without RX, is taken for an
; external synth and the command plays anyway. Carry: ERROR, cancel or
; transport failure (golem_remote_error and cancelled tell which).
select_engine:
        ld a,(driver_caps+1)    ; output on a joystick port: external synth,
        or a                    ; no Golem to ask (#64)
        ret nz
        ld a,(driver_caps)
        and MT32_CAP_RX_NONBLOCKING
        ret z                   ; AND clears carry
        ld a,CLI_ENGINE
        or a
        jr z,.bank              ; .golem: the engine stays as it is
        ld a,GOLEM_CMD_SET_SYNTH
        ld (golem_command),a
        ld a,CLI_ENGINE-1       ; 0 MT-32, 1 FluidSynth, 2 OPL3
        ld (golem_value),a
        call .send
        ret c
.bank:  ld a,(play_bank)        ; play FILE BANK: SET_PARAM 5, as .golem bank
        ld (golem_value2),a
        inc a
        ret z                   ; none ($ff); carry is clear here
        ld a,GOLEM_CMD_SET_PARAM
        ld (golem_command),a
        ld a,GOLEM_PARAM_BANK
        ld (golem_value),a
.send:  ld a,r
        and $7f
        ld (golem_transaction),a
        ld a,GOLEM_ACCEPT_FRAMES
        ld (golem_accept_wait),a
        call send_golem_control
        ret nc
        ld a,(golem_no_answer)
        or a
        ret nz                  ; no Golem: OR clears carry
        scf
        ret

; Waits outside the resident driver. At 50/60 Hz this is a bounded 30/25 s
; window, long enough for an SD-backed SoundFont switch without blocking an
; M_DRVAPI call. READY is valid only after a matching ACCEPTED response.
; golem_accept_wait, when not 0, bounds the wait for ACCEPTED in frames; if
; it runs out, golem_no_answer is set and carry returned.
wait_golem_response:
        xor a
        ld (golem_rx_length),a
        ld (golem_accepted),a
        ld (golem_remote_error),a
        ld (golem_no_answer),a
        ld hl,1500
        ld (golem_timeout),hl
.poll:
        call read_golem_chunk
        ret c
        cp 2
        jr z,.ready
        cp 3
        jr z,.failed
        call check_cancel       ; SPACE ends the wait (#26)
        ret c
        ld a,(golem_last_count) ; a full read: more bytes may be waiting
        cp MT32_MAX_READ
        jr z,.poll
        ei
        halt
        ld a,(golem_accepted)
        or a
        jr nz,.long_wait
        ld a,(golem_accept_wait)
        or a
        jr z,.long_wait
        dec a
        ld (golem_accept_wait),a
        jr nz,.long_wait
        inc a
        ld (golem_no_answer),a
        scf
        ret
.long_wait:
        ld hl,(golem_timeout)
        dec hl
        ld (golem_timeout),hl
        ld a,h
        or l
        jr nz,.poll
        scf
        ret
.ready:
        or a
        ret
.failed:
        scf
        ret

; Returns A=0 pending, A=2 READY, A=3 ERROR. Carry reports driver failure.
read_golem_chunk:
        ld hl,IO_BUFFER
        ld de,MT32_MAX_READ
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_READ
        rst $08
        db NEXTZXOS_M_DRVAPI
        ret c
        ld a,c
        ld (golem_last_count),a
        ld (golem_read_remaining),a
        ld hl,IO_BUFFER
.byte_loop:
        ld a,(golem_read_remaining)
        or a
        jr z,.pending
        dec a
        ld (golem_read_remaining),a
        ld a,(hl)
        inc hl
        push hl
        call feed_golem_byte
        pop hl
        cp 1
        jr nz,.not_accepted
        ld a,1
        ld (golem_accepted),a
        jr .byte_loop
.not_accepted:
        cp 2
        jr nz,.not_ready
        ld a,(golem_accepted)
        or a
        jr z,.byte_loop
        ld a,2
        or a
        ret
.not_ready:
        cp 3
        jr z,.event
        jr .byte_loop
.pending:
        xor a
.event:
        or a
        ret

; Streaming SysEx parser. Any F0 restarts framing, malformed/high-bit data is
; discarded, and unrelated transaction/command replies are ignored.
feed_golem_byte:
        cp $f0
        jr nz,.continuation
        ld (golem_rx_frame),a
        ld a,1
        ld (golem_rx_length),a
        xor a
        ret
.continuation:
        cp $f7
        jr z,.append
        bit 7,a
        jr nz,.reset
.append:
        ld c,a
        ld a,(golem_rx_length)
        or a
        jr z,.none
        cp GOLEM_RX_FRAME_MAX
        jr nc,.reset
        ld e,a
        ld d,0
        ld hl,golem_rx_frame
        add hl,de
        ld (hl),c
        inc a
        ld (golem_rx_length),a
        ld a,c
        cp $f7
        jr nz,.none
        call validate_golem_frame
        push af
        xor a
        ld (golem_rx_length),a
        pop af
        ret
.reset:
        xor a
        ld (golem_rx_length),a
.none:
        xor a
        ret

; Returns 1=ACCEPTED, 2=READY or STATUS (payload copied to golem_status),
; 3=ERROR, 0=irrelevant/malformed.
validate_golem_frame:
        ld a,(golem_rx_length)
        cp 10
        jr c,.invalid
        ld a,(golem_rx_frame+1)
        cp GOLEM_SYSEX_MANUFACTURER
        jr nz,.invalid
        ld a,(golem_rx_frame+2)
        cp GOLEM_SIGNATURE_0
        jr nz,.invalid
        ld a,(golem_rx_frame+3)
        cp GOLEM_SIGNATURE_1
        jr nz,.invalid
        ld a,(golem_rx_frame+4)
        cp GOLEM_SIGNATURE_2
        jr nz,.invalid
        ld a,(golem_rx_frame+5)
        cp GOLEM_PROTOCOL_VERSION
        jr nz,.invalid
        ld a,(golem_transaction)
        ld b,a
        ld a,(golem_rx_frame+6)
        cp b
        jr nz,.invalid
        ld a,(golem_command)
        ld b,a
        ld a,(golem_rx_frame+8)
        cp b
        jr nz,.invalid
        ld a,(golem_rx_frame+7)
        cp GOLEM_RESPONSE_ACCEPTED
        jr z,.accepted
        cp GOLEM_RESPONSE_READY
        jr z,.ready
        cp GOLEM_RESPONSE_ERROR
        jp z,.error
        cp GOLEM_RESPONSE_STATUS
        jp z,.status
.invalid:
        xor a
        ret
.accepted:
        ld a,(golem_rx_length)
        cp 10
        jr nz,.invalid
        ld a,1
        ret
.ready:
        ld a,(golem_command)
        cp GOLEM_CMD_SET_SOUNDFONT
        jr z,.ready_soundfont
        cp GOLEM_CMD_SET_USB_OUT
        jr z,.ready_usb
        cp GOLEM_CMD_SET_PARAM
        jr z,.ready_param
        ld a,(golem_rx_length)
        cp 11
        jr nz,.invalid
        ld a,(golem_value)
        ld b,a
        ld a,(golem_rx_frame+9)
        cp b
        jr nz,.invalid
.ready_ok:
        ld a,2
        ret
; SET_PARAM: READY parameter value; a query accepts any value.
.ready_param:
        ld a,(golem_rx_length)
        cp 12
        jr nz,.invalid
        ld hl,(golem_rx_frame+9)
        ld (golem_status),hl    ; parameter, value
        ld a,(golem_value)
        cp l
        jr nz,.invalid
        ld a,(golem_value2)
        cp GOLEM_PARAM_QUERY
        jr z,.ready_ok
        cp h
        jr nz,.invalid
        jr .ready_ok
; SET_USB_OUT: READY mode devices. A query accepts any mode.
.ready_usb:
        ld a,(golem_rx_length)
        cp 12
        jr nz,.invalid
        ld hl,(golem_rx_frame+9)
        ld (golem_status),hl    ; mode, device count
        ld a,(golem_value)
        cp GOLEM_USB_OUT_QUERY
        jr z,.ready_ok
        cp l
        jr nz,.invalid
        jr .ready_ok
.ready_soundfont:
        ld a,(golem_rx_length)
        cp 12
        jr nz,.invalid
        ld a,(golem_value)
        ld b,a
        ld a,(golem_rx_frame+9)
        cp b
        jr nz,.invalid
        ld a,(golem_rx_frame+10)
        or a
        jr nz,.invalid
        ld a,2
        ret
.error:
        ld a,(golem_rx_length)
        cp 11
        jp nz,.invalid
        ld a,(golem_rx_frame+9)
        ld (golem_remote_error),a
        ld a,3
        ret
.status:
        ld a,(golem_rx_length)
        cp 17
        jp nz,.invalid
        ld hl,golem_rx_frame+9
        ld de,golem_status
        ld bc,7
        ldir
        ld a,2
        ret

; .golem status: ask a Golem for its state (GET_STATUS) and print it. Needs a
; free session. Returns HL = closing message for exit_success, or carry and
; HL = error report.
query_golem:
        ld a,(driver_caps)
        and MT32_CAP_RX_NONBLOCKING
        ld hl,msg_golem_no_rx
        ret z                   ; AND clears carry
        ld a,(status_flags)
        bit 0,a
        ld hl,msg_golem_busy
        ret nz
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_ACQUIRE
        rst $08
        db NEXTZXOS_M_DRVAPI
        ld hl,err_driver
        ret c
        ld a,1
        ld (driver_acquired),a
        ld a,GOLEM_CMD_GET_STATUS
        ld (golem_command),a
        ld a,r
        and $7f
        ld (golem_transaction),a
        ld a,GOLEM_ACCEPT_FRAMES
        ld (golem_accept_wait),a
        call send_golem_control
        jr nc,print_golem_status
        ld a,(golem_no_answer)
        or a
        ld hl,msg_golem_silent
        ret nz                  ; OR clears carry
        ld a,(cancelled)
        or a
        ld hl,msg_golem_query_cancelled
        ret nz
        ld a,(golem_remote_error)
        or a
        ld hl,err_golem_rejected
        scf
        ret nz
        ld hl,err_transport
        ret
; golem_status: capabilities (2), availability (bit 0 MT-32, bit 1
; FluidSynth, bit 2 OPL3), engine (0 MT-32, 1 FluidSynth, 2 OPL3, $7F none), ROM set (0 old,
; 1 new, 2 CM-32L, $7F none), SoundFont index (14 bits, $3FFF none).
print_golem_status:
        ld hl,msg_gs_engine
        call print_z
        ld a,(golem_status+3)
        ld hl,text_engine_mt32
        or a
        jr z,.engine
        ld hl,text_engine_fluidsynth
        dec a
        jr z,.engine
        ld hl,text_engine_opl3
        dec a
        jr z,.engine
        ld hl,text_engine_none
.engine:
        call print_z
        ld a,(golem_status+3)
        cp GOLEM_SYNTH_OPL3
        call z,print_opl3_bank
        ld a,(golem_status+2)
        bit 0,a
        ld hl,msg_gs_no_mt32
        jr z,.rom_done
        ld hl,msg_gs_rom
        call print_z
        ld a,(golem_status+4)
        ld hl,text_old
        or a
        jr z,.rom_done
        ld hl,text_new
        dec a
        jr z,.rom_done
        ld hl,text_cm32l
        dec a
        jr z,.rom_done
        ld hl,text_unknown
.rom_done:
        call print_z
        ld a,(golem_status+2)
        bit 1,a
        ld hl,msg_gs_no_soundfont
        jr z,.last
        ld hl,msg_gs_soundfont
        call print_z
        ld a,(golem_status+6)   ; HL = high x 128 + low
        ld h,a
        ld a,(golem_status+5)
        ld l,a
        srl h
        jr nc,.even
        set 7,l
.even:
        ld a,h
        cp $3f
        jr nz,.number
        ld a,l
        cp $ff
        jr nz,.number
        ld hl,text_unknown
        jr .last
.number:
        call print_dec
        ld hl,msg_crlf
        or a
        ret
.last:
        call print_z
        ld hl,msg_crlf
        or a
        ret

; With OPL3 active, "; bank N" from a second exchange, SET_PARAM bank query:
; STATUS has no room for it in its seven bytes, and old clients expect seven.
; The reply only overwrites golem_status+0/1. Prints nothing if it fails.
print_opl3_bank:
        ld a,GOLEM_CMD_SET_PARAM
        ld (golem_command),a
        ld a,GOLEM_PARAM_BANK
        ld (golem_value),a
        ld a,GOLEM_PARAM_QUERY
        ld (golem_value2),a
        ld hl,golem_transaction
        ld a,(hl)
        inc a
        and $7f
        ld (hl),a
        ld a,GOLEM_ACCEPT_FRAMES
        ld (golem_accept_wait),a
        call send_golem_control
        ret c
        ld hl,msg_gs_bank
        call print_z
        ld a,(golem_status+1)
        ld l,a
        ld h,0
        jp print_dec

; Prints HL (0-65535) in decimal without leading zeros.
print_dec:
        ld e,0                  ; set once a digit has been printed
        ld bc,-10000
        call .digit
        ld bc,-1000
        call .digit
        ld bc,-100
        call .digit
        ld bc,-10
        call .digit
        ld a,l
        add a,'0'
        jr .print
.digit:
        ld a,'0'-1
.count:
        inc a
        add hl,bc
        jr c,.count
        sbc hl,bc               ; carry is clear: undo the last step
        cp '0'
        jr nz,.print_digit
        bit 0,e
        ret z
.print_digit:
        ld e,1
.print:
        push hl
        push de
        rst $10
        pop de
        pop hl
        ret

; .golem note without a channel: 1, or 2 with the MT-32, which does not
; play channel 1. .mt32 knows its engine; .golem asks the Golem (GET_STATUS)
; and keeps 1 if it cannot. Never fails: carry clear.
note_default_channel:
        ld a,(note_channel)
        inc a
        ret nz                  ; a channel was given
        ld (note_channel),a     ; 0: channel 1
        ld a,CLI_ENGINE
        cp GOLEM_SYNTH_MT32+1   ; .mt32
        jr z,.mt32
        or a
        ret nz                  ; .gm, .opl3
        ld a,(driver_caps+1)    ; output to a joystick port: no Golem to ask
        or a
        ret nz
        ld a,(driver_caps)
        and MT32_CAP_RX_NONBLOCKING
        ret z
        ld a,GOLEM_CMD_GET_STATUS
        ld (golem_command),a
        ld a,r
        and $7f
        ld (golem_transaction),a
        ld a,GOLEM_ACCEPT_FRAMES
        ld (golem_accept_wait),a
        call send_golem_control
        jr c,.unknown
        ld a,(golem_status+3)   ; the active engine
        cp GOLEM_SYNTH_MT32
        ret nz
.mt32:  ld a,1                  ; channel 2
        ld (note_channel),a
        ret
.unknown:
        or a
        ret
