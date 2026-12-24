; GSEQ player library, M6 phases 1 and 2 (docs/m6-gseq.md,
; docs/m6-interactive.md). MIT licence.
;
; Include this file from a client. It needs the constants of
; include/mt32_api.inc. It does not acquire GOLEM.DRV: the client does ACQUIRE
; before gs_start and RELEASE when it has finished (after gs_stop and the
; pumps that send the cleanup).
;
; Calling rules (all routines):
; - Carry set on error, with A = GS_ERR_*. Otherwise A = state (GS_*).
; - IX is preserved. IY is never used: the ROM interrupt routine needs it.
; - AF, BC, DE and HL are not preserved.
; - MMU0/MMU1 must hold the ROM (GOLEM.DRV requirement), and the 16-byte buffer
;   given to gs_init must be visible between $4000 and $FFFF.
; - The MMU slot chosen in gs_init is restored before every routine returns,
;   and also before each driver call, so it may be slot 0 or 1 (which must
;   hold the ROM during the call).
;
; Time: every routine that takes "now" receives in DE a free-running 16-bit
; millisecond counter. Only differences modulo 65536 are used, so pump at
; least every 30 s.

GS_STOPPED      equ 0
GS_PLAYING      equ 1
GS_PAUSED       equ 2
GS_ENDED        equ 3
GS_ERROR        equ 4

GS_ERR_FORMAT   equ 1           ; not GSEQ, or header inconsistent
GS_ERR_VERSION  equ 2           ; major version not 1
GS_ERR_CHECKSUM equ 3
GS_ERR_RECORD   equ 4           ; malformed record found while playing
GS_ERR_DRIVER   equ 5           ; GOLEM.DRV returned an error
GS_ERR_STATE    equ 6           ; call not valid in this state

GS_TASK_NONE    equ 0
GS_TASK_PAUSE   equ 1           ; CC7=0, CC123=0, CC120=0 on the 16 channels
GS_TASK_STOP    equ 2           ; CC64=0, CC123=0, CC120=0, CC7=100 on the 16 channels
GS_TASK_RESUME  equ 3           ; strike again the keys held at pause time
GS_TASK_VOLUME  equ 4           ; restore each channel's CC7 after a pause
GS_TASK_CUT     equ 5           ; CC123=0, CC64=0 on the 16 channels (gs_goto)
GS_DEFAULT_VOLUME equ 100       ; part volume of an MT-32 (and GM) at power-on

GS_HOOK_JUMP    equ 0           ; gs_arm classes
GS_HOOK_LAYER   equ 1
GS_HOOK_VOLUME  equ 2
GS_ERR_LABEL    equ 8           ; gs_goto: no such label

GS_OP_MARK      equ $10         ; phase 2 control orders (docs/m6-interactive.md)
GS_OP_JUMP      equ $20
GS_OP_LAYER     equ $22
GS_OP_VOLUME    equ $23
GS_OP_LABELS    equ $04
GS_OFF_COUNT         equ 32          ; Note Off pending after jumps
GS_OFF_SIZE     equ 6           ; channel+$80 (0 = free), note, time (4)
GS_FADE_MS    equ 32          ; ms between fade steps

GS_MAX_RECORDS  equ 8           ; records read per pump at most
GS_OUT_SIZE     equ 16          ; MT32_MAX_WRITE
GS_SENSE_MS     equ 250         ; Active Sensing (FE) after this long quiet

GS_NEXTREG_SELECT equ $243b

; ---------------------------------------------------------------------------
; gs_init: HL = 16-byte output buffer (visible to the driver),
;          A = MMU NextReg used to read the sequence ($50-$57),
;          DE = 2048-byte key table for resume, or 0.
gs_init:
        ld (gs_out),hl
        ld (gs_mmu_reg),a
        ld (gs_keys),de
        sub $50
        rrca                    ; slot number x 32 = high byte of its window
        rrca
        rrca
        and $e0
        ld (gs_window),a
        ld a,1
        ld (gs_keys_dirty),a    ; a new caller-owned table has unknown contents
        xor a
        ld (gs_state),a
        ld (gs_task),a
        ld (gs_open_flag),a
        ld (gs_out_len),a
        ld (gs_direct_len),a
        ld (gs_errcode),a
        ld (gs_long_started),a
        ld hl,0
        ld (gs_sysex_left),hl
        ld (gs_long_left),hl
        dec hl
        ld (gs_channels),hl     ; all 16 channels until gs_set_channels
        ld a,GS_STOPPED
        or a
        ret

; ---------------------------------------------------------------------------
; gs_set_channels: HL = channels the cleanups may touch (bit n = MIDI channel
; n+1). The start, pause, resume and stop cleanups skip the others, so a client
; can keep channels of its own (sound effects sent with gs_send) untouched.
; gs_init sets all 16. Any state.
gs_set_channels:
        ld (gs_channels),hl
        ld a,(gs_state)
        or a
        ret

; ---------------------------------------------------------------------------
; gs_open: HL = bank table: one byte with the number of 8K banks, then the
; bank numbers. DE = where the sequence starts in the first bank (0-8191), so
; several short sequences, or a sequence and other data, can share banks.
; Checks header, version, length and checksum.
gs_open:
        ld (gs_banks),hl
        ld (gs_offset),de
        call gs_enter
        xor a
        ld (gs_open_flag),a
        ld (gs_state),a
        ld (gs_task),a
        ld hl,(gs_banks)        ; limit = banks x 8192, as 24 bits
        ld a,(hl)
        ld (gs_bank_count),a
        or a
        jp z,.format
        ld l,a
        ld h,0
        add hl,hl               ; HL = count x 32: bits 8-23 of the limit
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld a,l
        ld (gs_end+1),a
        ld a,h
        ld (gs_end+2),a
        xor a
        ld (gs_end),a
        ld (gs_pos+2),a
        ld hl,(gs_offset)       ; the header starts at the offset
        ld a,h
        cp $20
        jp nc,.format           ; outside the first bank
        ld (gs_pos),hl
        call gs_reset_run
        ld hl,gs_header         ; read the 32-byte header
        ld b,32
.header:
        push bc
        push hl
        call gs_rd
        pop hl
        pop bc
        jp c,.format
        ld (hl),a
        inc hl
        djnz .header
        ld hl,gs_header
        ld a,(hl)
        cp 'G'
        jp nz,.format
        inc hl
        ld a,(hl)
        cp 'S'
        jp nz,.format
        inc hl
        ld a,(hl)
        cp 'E'
        jp nz,.format
        inc hl
        ld a,(hl)
        cp 'Q'
        jp nz,.format
        ld a,(gs_header+4)
        cp 1
        jp nz,.version
        ld hl,(gs_header+6)     ; header size, at least 32 and below 256
        ld a,h
        or a
        jp nz,.format
        ld a,l
        cp 32
        jp c,.format
        ld de,(gs_offset)       ; data start = offset + header size
        add hl,de
        ld (gs_data_start),hl
        ; data end = data start + length; it must fit in the banks
        ld hl,(gs_header+12)
        ld de,(gs_data_start)
        add hl,de
        ld (gs_data_end),hl
        ld a,(gs_header+14)
        adc a,0
        ld (gs_data_end+2),a
        ld hl,(gs_end)          ; limit - data end must not borrow
        ld de,(gs_data_end)
        or a
        sbc hl,de
        ld a,(gs_data_end+2)
        ld d,a
        ld a,(gs_end+2)
        sbc a,d
        jp c,.format
.fits:
        ld hl,(gs_data_end)     ; reads stop at the data end from now on
        ld (gs_end),hl
        ld a,(gs_data_end+2)
        ld (gs_end+2),a
        call gs_reset_run       ; the run was computed against the bank limit
        ld a,(gs_header+8)
        and 1
        ld (gs_loop_flag),a
        jp z,.no_loop
        ld hl,(gs_header+20)    ; loop offset < length
        ld de,(gs_header+12)
        or a
        sbc hl,de
        ld a,(gs_header+14)
        ld d,a
        ld a,(gs_header+22)
        sbc a,d
        jp nc,.format
.no_loop:
        call gs_checksum
        jp c,.checksum
        ld a,1
        ld (gs_open_flag),a
        call gs_leave
        ld a,GS_STOPPED
        or a
        ret
.format:
        ld a,GS_ERR_FORMAT
        jp .fail
.version:
        ld a,GS_ERR_VERSION
        jp .fail
.checksum:
        ld a,GS_ERR_CHECKSUM
.fail:
        push af
        call gs_leave
        pop af
        scf
        ret

; Sum of the data bytes, compared with the header. Carry set if different.
; Reads bank by bank through the window; checksum and bank limits are unchanged.
gs_checksum:
        call gs_reset_run
        ld hl,(gs_data_start)
        ld (gs_pos),hl
        xor a
        ld (gs_pos+2),a
        ld hl,0
        ld (gs_sum),hl
        ; bytes left = length (24-bit)
        ld hl,(gs_header+12)
        ld (gs_left),hl
        ld a,(gs_header+14)
        ld (gs_left+2),a
.bank:
        ld hl,(gs_left)
        ld a,(gs_left+2)
        or h
        or l
        jp z,.compare
        call gs_map_pos         ; HL = window address of gs_pos
        ; run = min(bytes to the end of this bank, bytes left)
        ld a,(gs_pos+1)
        and $1f
        ld b,a
        ld a,(gs_pos)
        ld c,a                  ; BC = offset in the bank
        push hl
        ld hl,$2000
        or a
        sbc hl,bc               ; HL = bytes to the end of the bank
        ld b,h
        ld c,l
        ld a,(gs_left+2)
        or a
        jp nz,.run_ready        ; more than 64K left: the bank limit wins
        ld hl,(gs_left)
        or a
        sbc hl,bc
        jp nc,.run_ready
        ld bc,(gs_left)
.run_ready:
        pop hl
        push bc                 ; run length
        ld de,(gs_sum)
        ; Sum groups of eight using the Next's unsigned ADD DE,A.
        ; Keep the original run length on the stack for bank accounting.
        ld a,c
        and 7
        push af
        srl b
        rr c
        srl b
        rr c
        srl b
        rr c
        ld a,b
        or c
        jp z,.tail
.group:
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        ld a,(hl)
        add de,a
        inc hl
        dec bc
        ld a,b
        or c
        jp nz,.group
.tail:
        pop af
        or a
        jr z,.sum_done
        ld b,a
.tail_byte:
        ld a,(hl)
        add de,a
        inc hl
        djnz .tail_byte
.sum_done:
        ld (gs_sum),de
        pop bc
        ; pos += run, left -= run
        ld hl,(gs_pos)
        add hl,bc
        ld (gs_pos),hl
        ld a,(gs_pos+2)
        adc a,0
        ld (gs_pos+2),a
        ld hl,(gs_left)
        or a
        sbc hl,bc
        ld (gs_left),hl
        ld a,(gs_left+2)
        sbc a,0
        ld (gs_left+2),a
        jp .bank
.compare:
        ld hl,(gs_sum)
        ld de,(gs_header+28)
        or a
        sbc hl,de
        ret z                   ; carry clear
        scf
        ret

; ---------------------------------------------------------------------------
; gs_start: DE = now. Plays from the beginning.
gs_start:
        ld a,(gs_open_flag)
        or a
        jp z,gs_bad_state
        ld (gs_last_now),de
        ld (gs_sense_at),de
        push ix
        call gs_enter
        ld hl,(gs_data_start)
        ld (gs_pos),hl
        xor a
        ld (gs_pos+2),a
        call gs_reset_run
        ld hl,0
        ld (gs_now),hl
        ld (gs_now+2),hl
        ld (gs_deadline),hl
        ld (gs_deadline+2),hl
        ld (gs_loops),hl
        ld (gs_sysex_left),hl
        xor a
        ld (gs_out_len),a
        ld (gs_task_index),a
        ld (gs_task_index+1),a
        ld (gs_notice),a
        ld (gs_errcode),a
        ld a,GS_TASK_STOP       ; clean the synth before the first record
        ld (gs_task),a
        call gs_clear_keys
        ld hl,gs_volume
        ld b,16
.volume:
        ld (hl),GS_DEFAULT_VOLUME
        inc hl
        djnz .volume
        call gs_reset_interactive
        call gs_read_delta
        jp c,.bad
        ld a,GS_PLAYING
        ld (gs_state),a
        call gs_leave
        pop ix
        ld a,GS_PLAYING
        or a
        ret
.bad:
        call gs_leave
        pop ix
        ld a,GS_ERR_RECORD
        scf
        ret

gs_bad_state:
        ld a,GS_ERR_STATE
        scf
        ret

; ---------------------------------------------------------------------------
; gs_pause: DE = now. Time stops now; the cleanup (CC120) goes out in the
; next pumps, after any message that is half sent.
gs_pause:
        ld a,(gs_state)
        cp GS_PLAYING
        jp nz,gs_bad_state
        call gs_advance_time    ; account time up to the pause
        ld a,GS_PAUSED
        ld (gs_state),a
        ld a,GS_TASK_PAUSE
        ld (gs_task),a
        xor a
        ld (gs_task_index),a
        ld (gs_task_index+1),a
        ld a,GS_PAUSED
        or a
        ret

; gs_resume: DE = now. The pause does not count as music time.
gs_resume:
        ld a,(gs_state)
        cp GS_PAUSED
        jp nz,gs_bad_state
        ld (gs_last_now),de
        ld a,GS_PLAYING
        ld (gs_state),a
        xor a
        ld (gs_task_index),a
        ld (gs_task_index+1),a
        ld a,GS_TASK_VOLUME     ; volumes back, then keys struck again
        ld (gs_task),a
        ld a,GS_PLAYING
        or a
        ret

; gs_stop: finish the message being sent, then CC64/CC123/CC120/CC7=100 on every
; channel over the next pumps. The state is GS_STOPPED at once; gs_busy says
; when the cleanup has left.
gs_stop:
        ld a,GS_STOPPED
        ld (gs_state),a
gs_stop_task:
        ld a,GS_TASK_STOP
        ld (gs_task),a
        xor a
        ld (gs_task_index),a
        ld (gs_task_index+1),a
        call gs_clear_keys
        ld a,(gs_state)
        or a
        ret

; ---------------------------------------------------------------------------
; gs_send: HL = complete MIDI message, B = length (1-16). It leaves in the
; next pump, before pending music, but never inside a SysEx of the music.
; Carry with A=GS_ERR_STATE if a previous direct message is still waiting.
gs_send:
        ld a,(gs_direct_len)
        or a
        jp nz,gs_bad_state
        ld a,b
        or a
        jp z,gs_bad_state
        cp GS_OUT_SIZE+1
        jp nc,gs_bad_state
        ld (gs_direct_len),a
        ld de,gs_direct
        ld c,b
        ld b,0
        ldir
        ld a,(gs_direct_len)    ; the game's own pedal counts too
        cp 3
        jr c,.sent
        ld de,(gs_direct+1)     ; E = controller, D = value
        ld a,e
        ld e,d
        ld d,a
        ld a,(gs_direct)
        call gs_track_pedal
.sent:
        ld a,(gs_state)
        or a
        ret

; gs_send_long: HL = a message of any length (a Golem frame, a long SysEx),
; DE = its length. It goes out whole, never mixed with other bytes: it starts
; when the music due has gone (and never inside a SysEx of the music) and,
; once started, goes before anything else until its end, so a long one delays
; the music by its own length (300 bytes: about 0.1 s at 31250 baud). The
; bytes are read from HL while they are sent: leave them unchanged and outside
; the MMU slot given to gs_init until it has gone. DE = 0 only asks.
; Carry while a previous long message is still being sent (and then nothing is
; queued); NC and A = state otherwise. This is the sender gp_set_sender takes
; (gparam.s).
gs_send_long:
        push hl
        ld hl,(gs_long_left)
        ld a,h
        or l
        pop hl
        scf
        ret nz                  ; the previous one has not gone
        ld a,d
        or e
        jr z,.state             ; only asking
        ld (gs_long_ptr),hl
        ld (gs_long_left),de
        xor a
        ld (gs_long_started),a
.state: ld a,(gs_state)
        or a                    ; NC, A = state
        ret

; gs_query: A = state, HL = gs_info (state, error, notice, loops, time ms,
; target synth from header byte 15: 0 any, 1 MT-32/CM-32L, 2 General MIDI;
; then last mark, marks seen (mod 256), armed jump hook and the waiting one).
; Z clear (NZ) while bytes or a cleanup are still pending.
gs_query:
        ld hl,gs_info
        ld a,(gs_state)
        ld (hl),a
        inc hl
        ld a,(gs_errcode)
        ld (hl),a
        inc hl
        ld a,(gs_notice)
        ld (hl),a
        inc hl
        ld de,(gs_loops)
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ld de,(gs_now)
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ld de,(gs_now+2)
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ld a,(gs_header+15)
        ld (hl),a
        inc hl                  ; phase 2: last mark, marks seen, armed jumps
        ld a,(gs_mark)
        ld (hl),a
        inc hl
        ld a,(gs_mark_count)
        ld (hl),a
        inc hl
        ld a,(gs_armed_jump)
        ld (hl),a
        inc hl
        ld a,(gs_armed_wait)
        ld (hl),a
        ld hl,gs_info
        ld a,(gs_out_len)
        ld b,a
        ld a,(gs_task)
        or b
        ld b,a
        ld a,(gs_direct_len)
        or b
        ld b,a
        ld a,(gs_sysex_left)
        or b
        ld b,a
        ld a,(gs_sysex_left+1)
        or b
        ld b,a
        ld a,(gs_long_left)
        or b
        ld b,a
        ld a,(gs_long_left+1)
        or b                    ; Z if idle
        ld a,(gs_state)
        ret

; ---------------------------------------------------------------------------
; gs_pump: DE = now, B = budget: how many WRITEs of up to 16 bytes this call
; may make (0 counts as 1). Each WRITE carries what is due, as before (at most
; GS_MAX_RECORDS records read); another follows only while the driver takes
; every byte and something is left to send, so a quiet song costs one WRITE
; whatever the budget. Once per frame at 50 Hz, a budget of 1 gives 800 bytes/s
; and 4 covers the 3125 bytes/s of the cable. Never waits. Returns A = state.
gs_pump:
        push ix
        ld a,b
        or a
        jp nz,.budget
        inc a
.budget:
        ld (gs_budget),a
        ld a,(gs_state)
        cp GS_PLAYING
        jp nz,.no_time
        ld a,(gs_task)          ; the cleanup before a song: time starts after it
        cp GS_TASK_STOP
        jp z,.no_time
        call gs_advance_time
        jp .timed
.no_time:
        ld (gs_last_now),de
.timed:
        call gs_enter
.again:
        ld a,(gs_out_len)       ; 1. bytes refused last time go first
        or a
        jp nz,.write
        ld hl,(gs_sysex_left)   ; 2. the rest of a SysEx being sent
        ld a,h
        or l
        jp z,.direct
        xor a
        ld (gs_used),a
        ld (gs_msg_start),a
        call gs_copy_sysex
        jp c,.record_error
        ld hl,(gs_sysex_left)   ; finished: the next record's delta follows
        ld a,h
        or l
        jp nz,.commit
        call gs_read_delta
        jp c,.record_error
        jp .commit
.direct:
        ld a,(gs_long_started)  ; 3. the rest of a long message already begun
        or a
        jp z,.short
        call gs_copy_long
        jp .commit
.short:
        ld a,(gs_direct_len)    ; 4. a direct (client) message
        or a
        jp z,.task
        ld c,a
        ld b,0
        ld hl,gs_direct
        ld de,(gs_out)
        ldir
        ld (gs_out_len),a
        xor a
        ld (gs_direct_len),a
        jp .write
.task:
        xor a
        ld (gs_used),a
        ld a,(gs_task)          ; 5. pause, stop or resume work
        or a
        jp z,.music
        call gs_task_step
        jp .commit
.music:
        ld a,(gs_state)         ; 6. music that is due
        cp GS_PLAYING
        jp nz,.long
        call gs_extra           ; fades, layer cuts, CC7 and due Note Offs first
        call gs_fill
        jp c,.record_error
        ld a,(gs_used)
        or a
        jp nz,.commit
        ld hl,(gs_sysex_left)   ; a SysEx of the music has begun: it goes first
        ld a,h
        or l
        jp nz,.commit
.long:  ld hl,(gs_long_left)    ; 7. nothing more due: a long message starts
        ld a,h
        or l
        jp z,.commit
        call gs_copy_long
.commit:
        ld a,(gs_used)
        or a
        call z,gs_sense         ; nothing due: Active Sensing if quiet too long
        ld a,(gs_used)
        ld (gs_out_len),a
.write:
        ld a,(gs_out_len)
        or a
        jp z,.done
        call gs_unmap           ; the window slot may be 0 or 1: ROM for the driver
        ld a,(gs_out_len)
        ld e,a
        ld d,0
        ld hl,(gs_out)
        ld ix,(gs_out)          ; NextZXOS takes the buffer from HL in a dot
        push de                 ; command and from IX in a program (IX is
        ld c,MT32_DRIVER_ID     ; restored on return)
        ld b,MT32_FN_WRITE
        rst $08
        db NEXTZXOS_M_DRVAPI
        pop de
        jp c,.driver_error
        ld a,c                  ; bytes went out: the Golem heard from us
        or a
        jr z,.none_taken
        ld hl,(gs_last_now)
        ld (gs_sense_at),hl
.none_taken:
        ld a,(gs_out_len)       ; keep the bytes that were not accepted
        sub c
        ld (gs_out_len),a
        jp z,.sent
        ld b,0                  ; move them to the start of the buffer
        ld hl,(gs_out)
        add hl,bc               ; HL = first refused byte
        ld de,(gs_out)
        ld c,a
        ldir
.done:
        call gs_leave
        pop ix
        ld a,(gs_state)
        or a
        ret
.sent:
        ld hl,gs_budget         ; all taken: another WRITE if the budget allows
        dec (hl)
        jp nz,.again
        jp .done
.record_error:
        ld a,(gs_msg_start)     ; drop a partial message, keep whole ones
        ld (gs_used),a
        ld (gs_out_len),a
        ld a,GS_ERR_RECORD
        ld (gs_errcode),a
        ld a,GS_ERROR
        ld (gs_state),a
        ld hl,0
        ld (gs_sysex_left),hl
        call gs_stop_task
        jp .write
.driver_error:
        ld a,GS_ERR_DRIVER
        ld (gs_errcode),a
        ld a,GS_ERROR
        ld (gs_state),a
        xor a
        ld (gs_out_len),a
        ld (gs_task),a
        ld hl,0
        ld (gs_sysex_left),hl
        call gs_leave
        pop ix
        ld a,GS_ERR_DRIVER
        scf
        ret

; Active Sensing: while a song plays or is paused, FE after GS_SENSE_MS
; without sending anything. If the Next is reset mid-song (F4) the FE stop,
; and the Golem silences the notes that were left down. Called with the
; output buffer empty; puts FE in it.
gs_sense:
        ld a,(gs_state)
        cp GS_PLAYING
        jr z,.on
        cp GS_PAUSED
        ret nz
.on:    ld hl,(gs_last_now)
        ld de,(gs_sense_at)
        or a
        sbc hl,de               ; ms since the last byte went out
        ld de,GS_SENSE_MS
        or a
        sbc hl,de
        ret c
        ld hl,(gs_out)
        ld (hl),$fe
        ld a,1
        ld (gs_used),a
        ret

; The next part of the long message (up to 16 bytes) into the output buffer
gs_copy_long:
        ld hl,(gs_long_left)
        ld a,h
        or a
        ld a,GS_OUT_SIZE
        jr nz,.count
        ld a,l
        cp GS_OUT_SIZE
        jr c,.count
        ld a,GS_OUT_SIZE
.count: ld (gs_used),a
        ld c,a
        ld b,0
        or a
        sbc hl,bc
        ld (gs_long_left),hl
        ld a,h
        or l
        ld a,0
        jr z,.last
        inc a
.last:  ld (gs_long_started),a  ; begun, unless that was all of it
        ld hl,(gs_long_ptr)
        ld de,(gs_out)
        ldir
        ld (gs_long_ptr),hl
        ret

; now += (DE - last now) modulo 65536. gs_clock advances the same, but is
; never moved back by loops and jumps: pending Note Offs and fades use it.
gs_advance_time:
        ld hl,(gs_last_now)
        ex de,hl
        ld (gs_last_now),hl
        or a
        sbc hl,de               ; HL = elapsed ms
        push hl
        ld de,(gs_clock)
        add hl,de
        ld (gs_clock),hl
        jr nc,.clock_done
        ld hl,(gs_clock+2)
        inc hl
        ld (gs_clock+2),hl
.clock_done:
        pop hl
        ld de,(gs_now)
        add hl,de
        ld (gs_now),hl
        ret nc
        ld hl,(gs_now+2)
        inc hl
        ld (gs_now+2),hl
        ret

; ---------------------------------------------------------------------------
; Music: copy due records into the output buffer.
gs_fill:
        ld a,GS_MAX_RECORDS
        ld (gs_records),a
.record:
        ld a,(gs_used)
        ld (gs_msg_start),a
        call gs_due             ; deadline <= now?
        ret nc                  ; not yet (carry clear = no error)
        call gs_peek
        ret c
        cp $f0
        jp z,.sysex
        cp $ff
        jp z,.control
        cp $80
        jp c,.bad
        cp $f0
        jp nc,.bad
        ; channel message: 2 or 3 bytes
        ld b,a
        and $e0
        cp $c0
        ld c,3
        jp nz,.size
        ld c,2
.size:
        ld a,(gs_used)
        add a,c
        cp GS_OUT_SIZE+1
        ret nc                  ; does not fit: next pump
        call gs_rd              ; status
        ret c
        call gs_put
        ld (gs_status),a
        dec c
.data:
        call gs_rd
        ret c
        bit 7,a
        jp nz,.bad
        call gs_put
        dec c
        jp nz,.data
        call gs_muted_note      ; a Note On on a silenced layer does not go out
        jp z,.dropped
        call gs_track_volume
        call gs_track_key
        call gs_last_two        ; D = controller, E = value
        ld a,(gs_status)
        call gs_track_pedal
        jp .next
.dropped:
        ld a,(gs_msg_start)
        ld (gs_used),a
        jp .next
.sysex:
        ld a,(gs_used)          ; needs room for F0 and at least one byte
        cp GS_OUT_SIZE-1
        ret nc
        call gs_rd              ; F0
        ret c
        call gs_rd_vlq
        ret c
        ld a,(gs_vlq+2)
        ld b,a
        ld a,(gs_vlq+3)
        or b
        jp nz,.bad              ; longer than 65535
        ld hl,(gs_vlq)
        ld a,h
        or l
        jp z,.bad
        ld (gs_sysex_left),hl
        call gs_check_room      ; the whole SysEx must be inside the data
        jp c,.bad
        ld a,$f0
        call gs_put
        call gs_copy_sysex
        ret c
        ld hl,(gs_sysex_left)
        ld a,h
        or l
        ret nz                  ; the rest goes in the next pumps
        jp .next
.control:
        call gs_rd              ; FF
        ret c
        call gs_rd              ; order
        ret c
        ld (gs_order),a
        call gs_rd_vlq          ; parameter length
        ret c
        ld a,(gs_vlq+2)
        ld b,a
        ld a,(gs_vlq+3)
        or b
        jp nz,.bad
        ld hl,(gs_vlq)
        ld (gs_sysex_left),hl   ; temporary use for the bounds check
        call gs_check_room
        ld hl,0
        ld (gs_sysex_left),hl
        jp c,.bad
        ld a,(gs_order)
        or a
        jp z,.end_record
        cp GS_OP_MARK
        jp z,.mark
        cp GS_OP_JUMP
        jp z,.jump
        cp GS_OP_LAYER
        jp z,.layer
        cp GS_OP_VOLUME
        jp z,.part_volume
        cp 1
        jp nz,.skip
        ld hl,(gs_vlq)          ; notice: first parameter byte
        ld a,h
        or l
        jp z,.skip
        call gs_rd
        ret c
        ld (gs_notice),a
        ld hl,(gs_vlq)
        dec hl
        ld (gs_vlq),hl
.skip:
        ld hl,(gs_vlq)
        call gs_skip
        jp .next
.end_record:
        ld a,(gs_loop_flag)
        or a
        jp z,.finished
        ld hl,gs_header+20      ; back to the loop: offset and time from the header
        ld de,gs_move_to
        ld bc,3
        ldir
        ld hl,gs_header+24
        ld bc,4
        ldir
        call gs_move
        ld hl,(gs_loops)
        inc hl
        ld (gs_loops),hl
        jp .next
; Phase 2 orders (docs/m6-interactive.md). gs_vlq = parameter length, already
; checked against the data end; each reads what it needs and skips the rest.
.mark:
        call .param             ; n
        jp c,.skip
        ld (gs_mark),a
        ld b,a
        ld hl,gs_mark_count
        inc (hl)
        ld a,(gs_mark_jump)     ; a jump left for this mark by gs_jump_at_mark
        or a
        jp z,.skip
        cp b
        jp nz,.skip
        xor a
        ld (gs_mark_jump),a
        ld a,(gs_mark_hook)
        call gs_arm_jump
        jp .skip
.jump:
        call .param             ; n
        jp c,.skip
        ld b,a
        ld a,(gs_armed_jump)
        call gs_hook_taken
        jp nz,.skip
        ld a,b                  ; 1-127 disarm when used: the waiting one moves up
        call gs_one_shot
        jp nz,.jump_taken
        ld a,(gs_armed_wait)
        ld (gs_armed_jump),a
        xor a
        ld (gs_armed_wait),a
.jump_taken:
        ld hl,gs_move_to        ; destination offset (3) and time (4)
        ld b,7
.jump_dest:
        push hl
        call .param
        pop hl
        ret c
        ld (hl),a
        inc hl
        djnz .jump_dest
        call .param             ; k notes left sounding
        ret c
        ld b,a
        call gs_late            ; gs_tmp = clock - (now - deadline)
.jump_note:
        ld a,b
        or a
        jp z,.jump_go
        push bc
        call .param             ; channel
        jp c,.jump_bad
        ld c,a
        call .param             ; note
        jp c,.jump_bad
        ld b,a
        call .param             ; ms left, low
        jp c,.jump_bad
        ld e,a
        call .param             ; high
        jp c,.jump_bad
        ld d,a
        call gs_add_off
        pop bc
        dec b
        jp .jump_note
.jump_bad:
        pop bc
        scf
        ret
.jump_go:
        call gs_move            ; anything after the notes is left behind
        ld hl,(gs_header+10)    ; release the pedal on the channels the song uses
        ld de,(gs_pedal_down)   ; and has down: 3 bytes each on the cable
        ld a,l
        and e
        ld l,a
        ld a,h
        and d
        ld h,a
        ld (gs_pedal_send),hl
        call gs_read_delta      ; the destination's first record
        ret c
        or a                    ; end this fill: the pedal goes out first
        ret
.layer:
        call .param             ; n
        jp c,.skip
        ld b,a
        ld a,(gs_armed_layer)
        call gs_hook_taken
        jp nz,.skip
        ld a,b
        call gs_one_shot        ; 1-127: disarm when used
        jp nz,.layer_armed
        xor a
        ld (gs_armed_layer),a
.layer_armed:
        call .param             ; channel
        jp c,.skip
        and $0f
        ld c,a
        call .param             ; on
        jp c,.skip
        ld b,a
        ld a,c
        call gs_set_layer
        jp .skip
.part_volume:
        call .param             ; n
        jp c,.skip
        ld b,a
        ld a,(gs_armed_volume)
        call gs_hook_taken
        jp nz,.skip
        ld a,b
        call gs_one_shot
        jp nz,.volume_armed
        xor a
        ld (gs_armed_volume),a
.volume_armed:
        call .param             ; channel
        jp c,.skip
        and $0f
        call gs_bit             ; HL = mask
        push hl
        call .param             ; volume
        pop hl
        jp c,.skip
        and $7f
        push hl
        push af
        call .param             ; fade ms, low
        jp c,.volume_short
        ld e,a
        call .param             ; high
        jp c,.volume_short
        ld d,a
        pop af
        pop hl
        ld b,0                  ; no silence at 0
        call gs_fade_mask
        jp .skip
.volume_short:
        pop af
        pop hl
        jp .skip
; Next parameter byte in A, counted down in gs_vlq; carry when none is left.
.param:
        ld hl,(gs_vlq)
        ld a,h
        or l
        scf
        ret z
        dec hl
        ld (gs_vlq),hl
        jp gs_rd
.finished:
        ld a,GS_ENDED
        ld (gs_state),a
        or a
        ret
.next:
        call gs_read_delta
        ret c
        ld a,(gs_records)
        dec a
        ld (gs_records),a
        jp nz,.record
        or a
        ret
.bad:
        scf
        ret

; Copy as much of the pending SysEx as fits. Data bytes must be 7-bit and the
; last one F7. Carry on a malformed byte.
gs_copy_sysex:
.byte:
        ld hl,(gs_sysex_left)
        ld a,h
        or l
        ret z
        ld a,(gs_used)
        cp GS_OUT_SIZE
        ret nc
        call gs_rd
        ret c
        ld hl,(gs_sysex_left)
        dec hl
        ld (gs_sysex_left),hl
        bit 7,a
        jp z,.put
        cp $f7
        jp nz,.bad
        ld b,a
        ld a,h
        or l
        ld a,b
        jp nz,.bad              ; F7 before the end
.put:
        call gs_put
        jp .byte
.bad:
        scf
        ret

; Append A to the output buffer. Preserves BC, DE.
gs_put:
        push de
        push af
        ld hl,(gs_out)
        ld a,(gs_used)
        ld e,a
        ld d,0
        add hl,de
        inc a
        ld (gs_used),a
        pop af
        ld (hl),a
        pop de
        ret

; Control Change 7 just copied: remember the channel volume for resume.
gs_track_volume:
        ld a,(gs_status)
        and $f0
        cp $b0
        ret nz
        call gs_last_two        ; D = controller, E = value
        ld a,d
        cp 7
        ret nz
        ld a,(gs_status)
        and $0f
        ld c,a
        ld b,0
        ld hl,gs_volume
        add hl,bc
        ld (hl),e
        ld a,c                  ; what goes out is scaled by the part volume
        call gs_scaled
        ld b,a
        ld hl,(gs_out)
        ld a,(gs_used)
        dec a
        ld e,a
        ld d,0
        add hl,de
        ld (hl),b
        ret

; A = status, D = controller, E = value of a message going out: a sustain
; pedal (CC64) is remembered, so a jump releases only the pedals that are
; down. Releasing every channel the song uses made each jump up to 15 ms
; late on the cable (1.4.0 test session).
gs_track_pedal:
        ld c,a
        and $f0
        cp $b0
        ret nz
        ld a,d
        cp 64
        ret nz
        ld a,c
        call gs_bit             ; HL = the channel's bit
        ld a,e
        cp 64
        ex de,hl
        ld hl,gs_pedal_down
        jp nc,gs_or_mask        ; down
        ld a,e                  ; up: clear the bit
        cpl
        ld e,a
        ld a,d
        cpl
        ld d,a
        jp gs_and_mask

; Note On / Note Off just copied: update the key table for resume.
gs_track_key:
        ld hl,(gs_keys)
        ld a,h
        or l
        ret z
        ld a,(gs_status)
        and $f0
        cp $80
        jp z,.off
        cp $90
        ret nz
        ld a,(gs_used)          ; velocity is the last byte put
        call gs_last_two        ; D = note, E = velocity
        jp .store
.off:
        call gs_last_two
        ld e,0
.store:
        ld a,(gs_status)        ; index = channel x 128 + note
        and $0f
        ld h,a
        ld l,d
        srl h
        jp nc,.even
        set 7,l
.even:
        ld bc,(gs_keys)
        add hl,bc
        ld a,e
        or a
        jp z,.store_key
        ld a,1
        ld (gs_keys_dirty),a    ; conservative: note-offs never mark the table clean
.store_key:
        ld (hl),e
        ret

; D = second last byte put, E = last byte put.
gs_last_two:
        ld hl,(gs_out)
        ld a,(gs_used)
        ld c,a
        ld b,0
        add hl,bc
        dec hl
        ld e,(hl)
        dec hl
        ld d,(hl)
        ret

gs_clear_keys:
        ld a,(gs_keys_dirty)
        or a
        ret z                   ; repeated stop/start: table is already all zero
        ld hl,(gs_keys)
        ld a,h
        or l
        ret z
        ld (hl),0
        ld d,h
        ld e,l
        inc de
        ld bc,2047
        ldir
        xor a
        ld (gs_keys_dirty),a
        ret

; ---------------------------------------------------------------------------
; Pause, stop and resume work, a few channels or keys per pump.
gs_task_step:
        ld a,(gs_task)
        cp GS_TASK_PAUSE
        jp z,.pause
        cp GS_TASK_STOP
        jp z,.stop
        cp GS_TASK_VOLUME
        jp z,.volume
        cp GS_TASK_CUT
        jp z,.cut
        ; resume: scan up to 64 table entries, strike at most 5 keys
        ld b,64
.resume_scan:
        ld a,(gs_used)
        cp GS_OUT_SIZE-2
        ret nc
        ld hl,(gs_task_index)
        ld a,h
        cp 8                    ; 2048 entries done
        jp nc,.finished
        ld de,(gs_keys)
        add hl,de
        ld a,(hl)
        or a
        jp z,.resume_next
        ld e,a                  ; velocity
        ld hl,(gs_task_index)   ; channel = index >> 7, note = index & 127
        ld a,l
        and $7f
        ld d,a
        add hl,hl
        ld a,h
        and $0f
        or $90
        call gs_put
        ld a,d
        call gs_put
        ld a,e
        call gs_put
.resume_next:
        ld hl,(gs_task_index)
        inc hl
        ld (gs_task_index),hl
        djnz .resume_scan
        ret
.pause:
        ; The MT-32 (1987) does not recognise All Sound Off (CC120), so a
        ; pause mutes each part with CC7=0 at once and then releases its
        ; notes with CC123; CC120 is kept for synths that do know it (#62).
        call gs_next_channel    ; one channel (9 bytes) per pump
        cp 16
        jp nc,.finished
        ld c,a
        or $b0
        ld b,a
        call gs_put
        ld a,7
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,123
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,120
        call gs_put
        xor a
        call gs_put
        ld a,c
        inc a
        ld (gs_task_index),a
        ret
.volume:
        call gs_next_channel    ; CC7 = remembered volume, five channels per pump
        cp 16
        jp nc,.volume_done
        ld c,a
        or $b0
        call gs_put
        ld a,7
        call gs_put
        ld a,c                  ; the music's CC7 scaled by the part volume
        push bc
        call gs_scaled
        pop bc
        call gs_put
        ld a,c
        inc a
        ld (gs_task_index),a
        ld a,(gs_used)
        cp GS_OUT_SIZE-2
        jp c,.volume
        ret
.volume_done:
        xor a
        ld (gs_task_index),a
        ld hl,(gs_keys)
        ld a,h
        or l
        jp z,.finished
        ld a,GS_TASK_RESUME
        ld (gs_task),a
        ret
.stop:
        ; Also the cleanup before a song (gs_start): the synth may keep notes
        ; from a session cut short (the Next switched off mid-note) or parts
        ; muted by a pause. CC7 goes back to its power-on value last, once
        ; the notes are released.
        call gs_next_channel    ; one channel (12 bytes) per pump
        cp 16
        jp nc,.finished
        ld c,a
        or $b0
        ld b,a
        call gs_put
        ld a,64
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,123
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,120
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,7
        call gs_put
        ld a,GS_DEFAULT_VOLUME
        call gs_put
        ld a,c
        inc a
        ld (gs_task_index),a
        ret
.cut:
        ; gs_goto: CC123 and CC64=0 on the channels the song uses, two
        ; channels (12 bytes) per WRITE
        call gs_next_channel
        cp 16
        jp nc,.finished
        ld c,a
        call gs_bit
        ld a,(gs_header+10)
        and l
        ld b,a
        ld a,(gs_header+11)
        and h
        or b
        jp nz,.cut_channel
        ld a,c
        inc a
        ld (gs_task_index),a
        jp .cut
.cut_channel:
        ld a,c
        or $b0
        ld b,a
        call gs_put
        ld a,123
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,64
        call gs_put
        xor a
        call gs_put
        ld a,c
        inc a
        ld (gs_task_index),a
        ld a,(gs_used)
        cp GS_OUT_SIZE-5
        jp c,.cut
        ret
.finished:
        xor a
        ld (gs_task),a
        ret

; A = first channel from gs_task_index on that the cleanups may touch (bit
; set in gs_channels), also stored in gs_task_index; 16 when none is left.
gs_next_channel:
        ld a,(gs_task_index)
.channel:
        cp 16
        jp nc,.store
        ld hl,(gs_channels)
        ld b,a
        inc b
.shift:
        dec b
        jp z,.test
        srl h
        rr l
        jp .shift
.test:
        bit 0,l
        jp nz,.store
        inc a
        jp .channel
.store:
        ld (gs_task_index),a
        ret

; ---------------------------------------------------------------------------
; Records and time.

; Carry if deadline <= now (the next record is due).
gs_due:
        ld hl,(gs_now)
        ld de,(gs_deadline)
        or a
        sbc hl,de
        ld hl,(gs_now+2)
        ld de,(gs_deadline+2)
        sbc hl,de               ; now - deadline, borrow if negative
        ccf
        ret

; Read the delta of the next record and add it to the deadline.
gs_read_delta:
        call gs_rd_vlq
        ret c
        ld hl,(gs_deadline)
        ld de,(gs_vlq)
        add hl,de
        ld (gs_deadline),hl
        ld hl,(gs_deadline+2)
        ld de,(gs_vlq+2)
        adc hl,de
        ld (gs_deadline+2),hl
        or a
        ret

; Read a 1-4 byte VLQ into gs_vlq (32-bit). Carry on error.
; One byte (most deltas) is stored as it is; each further byte shifts by 7
; as a byte move (x256) and one shift right.
gs_rd_vlq:
        call gs_rd
        ret c
        bit 7,a
        jp nz,.multi
        ld (gs_vlq),a
        xor a                   ; carry clear
        ld (gs_vlq+1),a
        ld (gs_vlq+2),a
        ld (gs_vlq+3),a
        ret
.multi:
        and $7f
        ld hl,0
        ld (gs_vlq+2),hl
        ld l,a
        ld (gs_vlq),hl
        ld b,3
.more:
        call gs_rd              ; preserves BC
        ret c
        ld c,a
        ld hl,(gs_vlq+1)        ; vlq <<= 8 (vlq < 2^21 here: nothing lost)
        ld (gs_vlq+2),hl
        ld a,(gs_vlq)
        ld (gs_vlq+1),a
        xor a
        ld (gs_vlq),a
        ld hl,gs_vlq+3          ; vlq >>= 1
        srl (hl)
        dec hl
        rr (hl)
        dec hl
        rr (hl)
        dec hl
        rr (hl)
        ld a,c
        and $7f
        or (hl)                 ; carry clear
        ld (hl),a
        bit 7,c
        ret z
        djnz .more
        scf                     ; more than 4 bytes
        ret

; Carry unless gs_pos + gs_sysex_left <= gs_end.
gs_check_room:
        ld hl,(gs_pos)
        ld de,(gs_sysex_left)
        add hl,de
        ld b,h
        ld c,l
        ld a,(gs_pos+2)
        adc a,0
        ld d,a                  ; D:BC = end of the payload
        ld hl,(gs_end)
        or a
        sbc hl,bc
        ld a,(gs_end+2)
        sbc a,d
        ret                     ; carry if end < payload end

; Advance gs_pos by HL (already checked against the end).
gs_skip:
        ld de,(gs_pos)
        add hl,de
        ld (gs_pos),hl
        ld a,(gs_pos+2)
        adc a,0
        ld (gs_pos+2),a
        jp gs_reset_run

; ---------------------------------------------------------------------------
; Reading the sequence through the MMU window.

gs_enter:
        ld bc,GS_NEXTREG_SELECT
        in a,(c)
        ld (gs_saved_select),a
        ld a,(gs_mmu_reg)
        out (c),a
        inc b
        in a,(c)
        ld (gs_saved_bank),a
        ld a,$ff
        ld (gs_mapped),a
        ; the caller's bank is back in the window between calls: map again
gs_reset_run:
        push hl
        ld hl,0
        ld (gs_run),hl
        pop hl
        ret

; Put the caller's bank back in the window before a driver call: GOLEM.DRV
; needs the ROM in MMU0/1, which a client may use as the window. The next read
; maps the sequence again.
gs_unmap:
        ld bc,GS_NEXTREG_SELECT
        ld a,(gs_mmu_reg)
        out (c),a
        inc b
        ld a,(gs_saved_bank)
        out (c),a
        ld a,$ff
        ld (gs_mapped),a
        jp gs_reset_run

gs_leave:
        ld bc,GS_NEXTREG_SELECT
        ld a,(gs_mmu_reg)
        out (c),a
        inc b
        ld a,(gs_saved_bank)
        out (c),a
        dec b
        ld a,(gs_saved_select)
        out (c),a
        ret

; Map the bank holding gs_pos. Out: HL = its address in the window.
; Assumes gs_pos lies inside the bank table (checked by the callers).
gs_map_pos:
        ld a,(gs_pos+1)         ; bank index = pos >> 13
        rlca
        rlca
        rlca
        and $07
        ld e,a
        ld a,(gs_pos+2)
        add a,a
        add a,a
        add a,a
        or e
        ld e,a
        ld a,(gs_mapped)
        cp e
        jp z,.mapped
        ld a,e
        ld (gs_mapped),a
        ld d,0
        ld hl,(gs_banks)
        inc hl
        add hl,de
        ld e,(hl)
        ld bc,GS_NEXTREG_SELECT
        ld a,(gs_mmu_reg)
        out (c),a
        inc b
        out (c),e
.mapped:
        ld a,(gs_pos+1)
        and $1f
        ld h,a
        ld a,(gs_window)
        or h
        ld h,a
        ld a,(gs_pos)
        ld l,a
        ret

; A = byte at gs_pos without moving. Carry at or past the end.
gs_peek:
        ld hl,(gs_run)          ; bytes left in the mapped run: no checks needed
        ld a,h
        or l
        jp z,.slow
        ld hl,(gs_ptr)
        ld a,(hl)
        or a
        ret
.slow:
        call gs_at_end
        ret c
        call gs_map_pos
        ld a,(hl)
        or a
        ret

; A = byte at gs_pos, then advance. Carry at or past the end.
; Preserves BC, DE. Reads come from a run: the bytes of the mapped bank before
; its end or the data end, whichever is first (gs_run, gs_ptr). Only an empty
; run pays for the end check and the mapping.
gs_rd:
        ld hl,(gs_run)
        ld a,h
        or l
        jp z,.refill
.fast:
        dec hl
        ld (gs_run),hl
        ld hl,(gs_pos)
        inc hl
        ld (gs_pos),hl
        ld a,h
        or l
        jp nz,.read
        ld hl,gs_pos+2
        inc (hl)
.read:
        ld hl,(gs_ptr)
        ld a,(hl)
        inc hl
        ld (gs_ptr),hl
        or a
        ret
.refill:
        push de
        push bc
        call gs_at_end
        jp c,.end_of_data
        call gs_map_pos
        ld (gs_ptr),hl
        ld a,(gs_pos+1)         ; DE = bytes to the end of the bank
        and $1f
        ld d,a
        ld a,(gs_pos)
        ld e,a
        ld hl,$2000
        or a
        sbc hl,de
        ex de,hl
        ld hl,(gs_end)          ; HL = data end - pos (above zero here)
        ld bc,(gs_pos)
        or a
        sbc hl,bc
        ld a,(gs_pos+2)
        ld b,a
        ld a,(gs_end+2)
        sbc a,b
        jp nz,.bank_run         ; 64K or more to the end: the bank wins
        or a
        sbc hl,de
        jp nc,.bank_run
        add hl,de               ; the data end comes first
        jp .set_run
.bank_run:
        ex de,hl
.set_run:
        ld (gs_run),hl
        pop bc
        pop de
        jp .fast
.end_of_data:
        pop bc
        pop de
        scf
        ret

; Carry if gs_pos >= gs_end.
gs_at_end:
        ld hl,(gs_pos)
        ld de,(gs_end)
        or a
        sbc hl,de
        ld a,(gs_pos+2)
        ld d,a
        ld a,(gs_end+2)
        ld e,a
        ld a,d
        sbc a,e
        ccf
        ret

; ---------------------------------------------------------------------------
; Phase 2: hooks, marks, layers, part volume and fades (docs/m6-interactive.md).

; gs_arm: B = class (GS_HOOK_JUMP, GS_HOOK_LAYER or GS_HOOK_VOLUME), A = hook
; number 1-255. A jump hook already armed waits behind the new one. A = 0
; disarms the class (both levels for jumps). Any state.
gs_arm:
        ld c,a
        ld a,b
        cp GS_HOOK_LAYER
        jp z,.layer
        cp GS_HOOK_VOLUME
        jp z,.volume
        or a
        jp nz,gs_bad_state
        ld a,c
        or a
        jp nz,.jump
        ld (gs_armed_jump),a
        ld (gs_armed_wait),a
        jp .done
.jump:
        call gs_arm_jump
        jp .done
.layer:
        ld a,c
        ld (gs_armed_layer),a
        jp .done
.volume:
        ld a,c
        ld (gs_armed_volume),a
.done:
        ld a,(gs_state)
        or a
        ret

; A = jump hook to arm; the one armed so far moves to the waiting level.
gs_arm_jump:
        ld b,a
        ld a,(gs_armed_jump)
        or a
        jp z,.set
        ld (gs_armed_wait),a
.set:
        ld a,b
        ld (gs_armed_jump),a
        ret

; gs_jump_at_mark: A = mark, C = jump hook armed when the music passes that
; mark (A = 0 cancels). Any state.
gs_jump_at_mark:
        ld (gs_mark_jump),a
        ld a,c
        ld (gs_mark_hook),a
        ld a,(gs_state)
        or a
        ret

; gs_layer: A = channel 0-15, B = 0 silences it, 1 brings it back, now.
gs_layer:
        and $0f
        call gs_set_layer
        ld a,(gs_state)
        or a
        ret

; gs_fade: HL = channels (bit n = MIDI channel n+1), A = part volume 0-127,
; DE = ms (0 = at once), B bit 0 = silence the layer when it reaches 0.
gs_fade:
        and $7f
        call gs_fade_mask
        ld a,(gs_state)
        or a
        ret

; gs_goto: A = label index (from the converter's report), DE = now. Jumps at
; once: the notes sounding are cut (CC123 and CC64=0 on every channel the
; cleanups may touch) and the music goes on from the label. Only while
; playing, outside a SysEx and with no cleanup running.
gs_goto:
        ld c,a
        ld a,(gs_state)
        cp GS_PLAYING
        jp nz,gs_bad_state
        ld a,(gs_task)
        or a
        jp nz,gs_bad_state
        ld hl,(gs_sysex_left)
        ld a,h
        or l
        jp nz,gs_bad_state
        push ix
        push bc
        call gs_advance_time
        call gs_enter
        pop bc
        ld hl,(gs_pos)
        ld (gs_save_pos),hl
        ld a,(gs_pos+2)
        ld (gs_save_pos+2),a
        ld hl,(gs_data_start)   ; the label table is the first record
        ld (gs_pos),hl
        xor a
        ld (gs_pos+2),a
        call gs_reset_run
        call gs_rd_vlq          ; its delta
        jp c,.bad
        call gs_rd
        jp c,.bad
        cp $ff
        jp nz,.bad
        call gs_rd
        jp c,.bad
        cp GS_OP_LABELS
        jp nz,.bad
        call gs_rd_vlq          ; parameter length
        jp c,.bad
        call gs_rd              ; label count
        jp c,.bad
        ld b,a
        ld a,c
        cp b
        jp nc,.bad
        ld l,c                  ; skip 7 x index
        ld h,0
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl
        add hl,hl
        or a
        sbc hl,de
        call gs_skip
        ld hl,gs_move_to        ; offset (3) and time (4) of the label
        ld b,7
.entry:
        push hl
        call gs_rd
        pop hl
        jp c,.bad
        ld (hl),a
        inc hl
        djnz .entry
        ld hl,(gs_now)          ; the label plays now
        ld (gs_deadline),hl
        ld hl,(gs_now+2)
        ld (gs_deadline+2),hl
        call gs_move
        call gs_clear_offs      ; the cut releases every note
        ld a,GS_TASK_CUT
        ld (gs_task),a
        xor a
        ld (gs_task_index),a
        ld (gs_task_index+1),a
        call gs_read_delta
        jp c,.bad_record
        call gs_leave
        pop ix
        ld a,(gs_state)
        or a
        ret
.bad:
        ld hl,(gs_save_pos)
        ld (gs_pos),hl
        ld a,(gs_save_pos+2)
        ld (gs_pos+2),a
        call gs_reset_run
        call gs_leave
        pop ix
        ld a,GS_ERR_LABEL
        scf
        ret
.bad_record:
        call gs_leave
        pop ix
        ld a,GS_ERR_RECORD
        scf
        ret

; Z if hook B fires with A armed: B = 0 always, otherwise B = A.
gs_hook_taken:
        ld c,a
        ld a,b
        or a
        ret z
        cp c
        ret

; A = hook number. Z if it is disarmed when used (1-127).
gs_one_shot:
        dec a                   ; 1-127 -> 0-126
        cp 127
        sbc a,a                 ; $ff for 1-127, else 0
        inc a                   ; Z for 1-127
        ret

; HL = 1 << A (A = channel 0-15). Uses A.
gs_bit:
        ld hl,1
        and $0f
        ret z
.shift:
        add hl,hl
        dec a
        jp nz,.shift
        ret

; HL = address of a 16-bit channel mask. Z if it is empty; otherwise NZ,
; B = its lowest channel, and that bit is cleared.
gs_take_bit:
        ld e,(hl)
        inc hl
        ld d,(hl)
        dec hl
        ld a,d
        or e
        ret z
        ld b,0
.find:
        srl d
        rr e
        jp c,.found
        inc b
        jp .find
.found:
        push hl
        ld a,b
        call gs_bit
        ld a,l
        cpl
        ld e,a
        ld a,h
        cpl
        ld d,a
        pop hl
        ld a,(hl)
        and e
        ld (hl),a
        inc hl
        ld a,(hl)
        and d
        ld (hl),a
        or 1                    ; NZ
        ret

; A = channel, B = 0 silences the layer, otherwise brings it back. A silenced
; channel gets CC123 and CC64=0 at the next pump, and only its Note Ons are
; dropped: program changes and controllers still go out, so it sounds right
; when it comes back. Its keys are forgotten, so a resume does not strike them.
gs_set_layer:
        and $0f
        ld c,a
        call gs_bit
        ex de,hl                ; DE = channel bit
        ld a,b
        or a
        jp nz,.on
        ld hl,gs_mute
        call gs_or_mask
        ld hl,gs_mute_send
        call gs_or_mask
        ld hl,(gs_keys)
        ld a,h
        or l
        ret z
        ld a,c                  ; keys + channel x 128
        rrca
        and $87
        ld d,a
        and $07
        ld e,a                  ; E = channel >> 1
        ld a,d
        and $80
        ld d,e
        ld e,a                  ; DE = channel x 128
        add hl,de
        ld (hl),0
        ld d,h
        ld e,l
        inc de
        ld bc,127
        ldir
        ret
.on:
        ld a,d
        cpl
        ld d,a
        ld a,e
        cpl
        ld e,a
        ld hl,gs_mute
        call gs_and_mask
        ld hl,gs_mute_send
        jp gs_and_mask

; (HL) |= DE and (HL) &= DE, 16-bit masks. Preserve BC, DE.
gs_or_mask:
        ld a,(hl)
        or e
        ld (hl),a
        inc hl
        ld a,(hl)
        or d
        ld (hl),a
        ret
gs_and_mask:
        ld a,(hl)
        and e
        ld (hl),a
        inc hl
        ld a,(hl)
        and d
        ld (hl),a
        ret

; Z if the channel message just copied is a Note On (velocity above 0) on a
; silenced layer: it must not go out.
gs_muted_note:
        ld a,(gs_status)
        and $f0
        cp $90
        jp nz,.keep
        call gs_last_two        ; E = velocity
        ld a,e
        or a
        jp z,.keep
        ld a,(gs_status)
        call gs_bit
        ld a,(gs_mute)
        and l
        ld b,a
        ld a,(gs_mute+1)
        and h
        or b
        jp z,.keep
        xor a
        ret
.keep:
        or 1
        ret

; A = channel. A = the CC7 that goes out: the music's (gs_volume) times the
; part volume (high byte of gs_pv, 0-127; 127 leaves it as it is).
gs_scaled:
        ld c,a
        ld b,0
        ld hl,gs_volume
        add hl,bc
        ld e,(hl)
        ld hl,gs_pv+1
        add hl,bc
        add hl,bc
        ld a,(hl)
        cp 127
        ld a,e
        ret nc
        ld a,(hl)               ; m = pv + pv/64, so 127 would give 128
        ld d,a
        rlca
        rlca
        and 1
        add a,d
        ld hl,0                 ; HL = E x m
        ld d,0
        ld b,8
.mul:
        add hl,hl
        rla
        jp nc,.no_add
        add hl,de
.no_add:
        djnz .mul
        add hl,hl               ; / 128
        ld a,h
        ret

; gs_tmp = gs_clock - (gs_now - gs_deadline): the clock at the time of the
; record being read (the pump may be late). Preserves BC.
gs_late:
        ld hl,(gs_now)
        ld de,(gs_deadline)
        or a
        sbc hl,de
        ld (gs_tmp),hl
        ld hl,(gs_now+2)
        ld de,(gs_deadline+2)
        sbc hl,de
        ld (gs_tmp+2),hl
        ld hl,(gs_clock)
        ld de,(gs_tmp)
        or a
        sbc hl,de
        ld (gs_tmp),hl
        ld hl,(gs_clock+2)
        ld de,(gs_tmp+2)
        sbc hl,de
        ld (gs_tmp+2),hl
        ret

; Note Off of note B on channel C at gs_tmp + DE (clock). If the table is
; full the channel is cut instead (CC123), so no note is left hanging.
gs_add_off:
        ld hl,gs_offs
        push bc
        ld b,GS_OFF_COUNT
.find:
        ld a,(hl)
        or a
        jp z,.free
        push de
        ld de,GS_OFF_SIZE
        add hl,de
        pop de
        djnz .find
        pop bc
        ld a,c
        call gs_bit
        ex de,hl
        ld hl,gs_mute_send
        jp gs_or_mask
.free:
        pop bc
        ld a,c
        and $0f
        or $80
        ld (hl),a
        inc hl
        ld (hl),b
        inc hl
        push hl
        ld hl,(gs_tmp)
        add hl,de
        ex de,hl                ; DE = time, low word
        ld hl,(gs_tmp+2)
        jp nc,.high
        inc hl
.high:
        ld b,h
        ld c,l
        pop hl
        ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ld (hl),c
        inc hl
        ld (hl),b
        ld hl,gs_offs_used
        inc (hl)
        ret

gs_clear_offs:
        ld hl,gs_offs
        ld (hl),0
        ld d,h
        ld e,l
        inc de
        ld bc,191               ; GS_OFF_COUNT x GS_OFF_SIZE - 1
        ldir
        xor a
        ld (gs_offs_used),a
        ret

; Move to gs_move_to: offset in the data (3) and sequence time there (4).
; now -= deadline - time; deadline = time.
gs_move:
        ld hl,(gs_deadline)
        ld de,(gs_move_to+3)
        or a
        sbc hl,de
        ld (gs_tmp),hl
        ld hl,(gs_deadline+2)
        ld de,(gs_move_to+5)
        sbc hl,de
        ld (gs_tmp+2),hl
        ld hl,(gs_now)
        ld de,(gs_tmp)
        or a
        sbc hl,de
        ld (gs_now),hl
        ld hl,(gs_now+2)
        ld de,(gs_tmp+2)
        sbc hl,de
        ld (gs_now+2),hl
        ld hl,(gs_move_to+3)
        ld (gs_deadline),hl
        ld hl,(gs_move_to+5)
        ld (gs_deadline+2),hl
        ld de,(gs_data_start)
        ld hl,(gs_move_to)
        add hl,de
        ld (gs_pos),hl
        ld a,(gs_move_to+2)
        adc a,0
        ld (gs_pos+2),a
        jp gs_reset_run

; HL = channels, A = target 0-127, DE = ms, B bit 0 = silence at 0.
gs_fade_mask:
        ld (gs_fmask),hl
        ld (gs_ftgt),a
        ld a,b
        ld (gs_fflags),a
        ex de,hl                ; steps = ms / 32
        ld b,5
.steps:
        srl h
        rr l
        djnz .steps
        ld (gs_fsteps),hl
        ld de,(gs_fmask)        ; silence at 0: set or clear these bits
        ld hl,gs_fade_mute
        ld a,(gs_fflags)
        rrca
        jp c,.mute_on
        ld a,d
        cpl
        ld d,a
        ld a,e
        cpl
        ld e,a
        call gs_and_mask
        jp .channels
.mute_on:
        call gs_or_mask
.channels:
        ld c,0
.channel:
        ld hl,(gs_fmask)
        srl h
        rr l
        ld (gs_fmask),hl
        jp nc,.next
        push bc
        call gs_fade_one
        pop bc
.next:
        inc c
        ld a,c
        cp 16
        jp c,.channel
        ret

; One channel C of gs_fade_mask.
gs_fade_one:
        ld b,0
        ld hl,gs_ftarget
        add hl,bc
        ld a,(gs_ftgt)
        ld (hl),a
        ld hl,gs_pv
        add hl,bc
        add hl,bc
        ld e,(hl)
        inc hl
        ld d,(hl)               ; DE = part volume, 8.8
        ld hl,(gs_fsteps)
        ld a,h
        or l
        jp nz,.gradual
        ld hl,gs_fleft          ; at once: the target, as the last step does
        add hl,bc
        add hl,bc
        ld (hl),1
        inc hl
        ld (hl),0
        ld hl,gs_fstep
        add hl,bc
        add hl,bc
        ld (hl),0
        inc hl
        ld (hl),0
        jp .start
.gradual:
        push bc
        ld a,(gs_ftgt)          ; HL = target x 256 - DE (signed)
        ld h,a
        ld l,0
        or a
        sbc hl,de
        ld a,h
        push af                 ; sign
        jp p,.positive
        ld a,h                  ; negate
        cpl
        ld h,a
        ld a,l
        cpl
        ld l,a
        inc hl
.positive:
        ld de,(gs_fsteps)
        call gs_div16           ; HL = |difference| / steps
        pop af
        or a
        jp p,.store
        ld a,h
        cpl
        ld h,a
        ld a,l
        cpl
        ld l,a
        inc hl
.store:
        pop bc
        ex de,hl
        ld hl,gs_fstep
        add hl,bc
        add hl,bc
        ld (hl),e
        inc hl
        ld (hl),d
        ld hl,gs_fleft
        add hl,bc
        add hl,bc
        ld de,(gs_fsteps)
        ld (hl),e
        inc hl
        ld (hl),d
.start:
        ld a,(gs_fading)        ; the first fade sets the next tick, one tick on
        or a
        jp nz,.running
        ld hl,(gs_clock)
        ld de,GS_FADE_MS
        add hl,de
        ld (gs_fade_tick),hl
        ld hl,(gs_clock+2)
        ld de,0
        adc hl,de
        ld (gs_fade_tick+2),hl
.running:
        ld a,1
        ld (gs_fading),a
        ret

; HL = HL / DE, unsigned, DE above 0 and below 32768. Uses A, BC.
gs_div16:
        ld b,h
        ld c,l
        ld hl,0
        ld a,16
.bit:
        sla c
        rl b
        adc hl,hl
        or a
        sbc hl,de
        jp nc,.one
        add hl,de
        jp .next
.one:
        inc c
.next:
        dec a
        jp nz,.bit
        ld h,b
        ld l,c
        ret

; Every GS_FADE_MS ms of the clock, one step of each fade; the last step
; lands on the target, and a fade to 0 may silence the layer.
gs_fade_step:
        ld a,(gs_fading)
        or a
        ret z
        ld hl,(gs_clock)
        ld de,(gs_fade_tick)
        or a
        sbc hl,de
        ld hl,(gs_clock+2)
        ld de,(gs_fade_tick+2)
        sbc hl,de
        ret c                   ; not yet
        ld hl,(gs_fade_tick)
        ld de,GS_FADE_MS
        add hl,de
        ld (gs_fade_tick),hl
        jp nc,.ticked
        ld hl,(gs_fade_tick+2)
        inc hl
        ld (gs_fade_tick+2),hl
.ticked:
        xor a
        ld (gs_fading),a
        ld c,0
.channel:
        ld b,0
        ld hl,gs_fleft
        add hl,bc
        add hl,bc
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,d
        or e
        jp z,.next
        dec de
        ld (hl),d
        dec hl
        ld (hl),e
        ld a,1
        ld (gs_fading),a
        push de
        ld hl,gs_fstep
        add hl,bc
        add hl,bc
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,gs_pv
        add hl,bc
        add hl,bc
        push hl
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        add hl,de
        ex de,hl
        pop hl
        ld (hl),e
        inc hl
        ld (hl),d
        pop de
        ld a,d
        or e
        jp nz,.send
        push hl                 ; last step: exactly the target
        ld hl,gs_ftarget
        add hl,bc
        ld a,(hl)
        pop hl
        ld (hl),a
        dec hl
        ld (hl),0
        or a
        jp nz,.send
        ld a,c
        call gs_bit
        ld a,(gs_fade_mute)
        and l
        ld e,a
        ld a,(gs_fade_mute+1)
        and h
        or e
        jp z,.send
        push bc
        ld a,c
        ld b,0
        call gs_set_layer
        pop bc
.send:
        ld a,c
        call gs_bit
        ex de,hl
        ld hl,gs_cc7_send
        call gs_or_mask
.next:
        inc c
        ld a,c
        cp 16
        jp c,.channel
        ret

; Before the music in each pump: fades, then what they and the hooks left to
; send (cuts, pedal releases, CC7), then the Note Offs that are due.
gs_extra:
        call gs_fade_step
.cut:
        ld a,(gs_used)
        cp GS_OUT_SIZE-5
        ret nc
        ld hl,gs_mute_send
        call gs_take_bit
        jp z,.pedal
        ld a,b
        or $b0
        ld b,a
        call gs_put
        ld a,123
        call gs_put
        xor a
        call gs_put
        ld a,b
        call gs_put
        ld a,64
        call gs_put
        xor a
        call gs_put
        jp .cut
.pedal:
        ld a,(gs_used)
        cp GS_OUT_SIZE-2
        ret nc
        ld hl,gs_pedal_send
        call gs_take_bit
        jp z,.cc7
        ld a,b
        or $b0
        call gs_put
        ld a,64
        call gs_put
        xor a
        call gs_put
        jp .pedal
.cc7:
        ld a,(gs_used)
        cp GS_OUT_SIZE-2
        ret nc
        ld hl,gs_cc7_send
        call gs_take_bit
        jp z,.offs
        ld a,b
        push bc
        call gs_scaled
        pop bc
        ld c,a
        ld a,b
        or $b0
        call gs_put
        ld a,7
        call gs_put
        ld a,c
        call gs_put
        jp .cc7
.offs:
        ld a,(gs_offs_used)
        or a
        ret z
        ld hl,gs_offs
        ld b,GS_OFF_COUNT
.off:
        ld a,(hl)
        or a
        jp z,.off_next
        push hl
        push bc
        inc hl
        inc hl
        ld e,(hl)               ; due if clock - time does not borrow
        inc hl
        ld d,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld b,(hl)
        ld hl,(gs_clock)
        or a
        sbc hl,de
        ld hl,(gs_clock+2)
        sbc hl,bc
        pop bc
        pop hl
        jp c,.off_next
        ld a,(gs_used)
        cp GS_OUT_SIZE-2
        ret nc
        ld a,(hl)
        and $0f
        or $80
        ld d,a
        inc hl
        ld e,(hl)               ; note
        dec hl
        ld (hl),0               ; free the entry
        push hl
        ld a,d                  ; gs_put keeps DE, not HL
        call gs_put
        ld a,e
        call gs_put
        xor a
        call gs_put
        pop hl
        ld a,(gs_offs_used)
        dec a
        ld (gs_offs_used),a
.off_next:
        ld de,GS_OFF_SIZE
        add hl,de
        djnz .off
        ret

; gs_start: the phase 2 state back to rest; every part at full volume.
gs_reset_interactive:
        ld hl,gs_phase2
        ld (hl),0
        ld d,h
        ld e,l
        inc de
        ld bc,GS_PHASE2_SIZE-1
        ldir
        ld hl,gs_pv
        ld b,16
.pv:
        ld (hl),0
        inc hl
        ld (hl),127
        inc hl
        djnz .pv
        ret

; ---------------------------------------------------------------------------
; State.
gs_out:          dw 0
gs_mmu_reg:      db $57
gs_window:       db $e0
gs_keys:         dw 0
gs_keys_dirty:   db 1
gs_banks:        dw 0
gs_bank_count:   db 0
gs_state:        db 0
gs_errcode:        db 0
gs_task:         db 0
gs_task_index:   dw 0
gs_open_flag:    db 0
gs_loop_flag:    db 0
gs_out_len:      db 0
gs_used:         db 0
gs_msg_start:    db 0
gs_direct_len:   db 0
gs_long_ptr:     dw 0
gs_long_left:    dw 0
gs_long_started: db 0
gs_direct:       ds GS_OUT_SIZE
gs_records:      db 0
gs_status:       db 0
gs_order:        db 0
gs_notice:       db 0
gs_loops:        dw 0
gs_sysex_left:   dw 0
gs_last_now:     dw 0
gs_sense_at:     dw 0   ; gs_last_now when a byte last went out
gs_now:          ds 4
gs_deadline:     ds 4
gs_vlq:          ds 4
gs_tmp:          ds 4
gs_pos:          ds 3
gs_end:          ds 3
gs_left:         ds 3
gs_sum:          dw 0
gs_data_start:   dw 0
gs_offset:       dw 0
gs_channels:     dw $ffff
gs_data_end:     ds 3
gs_mapped:       db $ff
gs_run:          dw 0
gs_budget:       db 1
gs_ptr:          dw 0
gs_saved_bank:   db 0
gs_saved_select: db 0
gs_header:       ds 32
gs_info:         ds 14
gs_volume:       ds 16
; Phase 2 state (gs_reset_interactive clears GS_PHASE2_SIZE bytes from here)
gs_phase2:
gs_clock:        ds 4   ; ms of playing time; never moved back
gs_armed_jump:    db 0   ; armed hooks; 0 = none
gs_armed_wait:    db 0
gs_armed_layer:   db 0
gs_armed_volume:  db 0
gs_mute:         dw 0   ; silenced layers
gs_mute_send:    dw 0   ; channels to cut (CC123, CC64=0)
gs_pedal_send:   dw 0   ; channels to release the pedal (CC64=0)
gs_pedal_down:   dw 0   ; channels whose pedal went out down
gs_cc7_send:     dw 0   ; channels whose CC7 must go out again
gs_mark:         db 0
gs_mark_count:   db 0
gs_mark_jump:    db 0   ; gs_jump_at_mark
gs_mark_hook:    db 0
gs_fading:       db 0
gs_fade_mute:    dw 0
gs_fade_tick:    ds 4
gs_offs_used:    db 0
gs_fleft:        ds 32  ; fade steps left per channel
gs_fstep:        ds 32  ; signed step per tick, 8.8
gs_ftarget:      ds 16
gs_offs:         ds 192     ; GS_OFF_COUNT x GS_OFF_SIZE
GS_PHASE2_SIZE  equ 302      ; bytes from gs_phase2 to gs_pv (checked in CI)
gs_pv:           ds 32  ; part volume per channel, 8.8 (127.0 = as the music)
gs_move_to:      ds 7
gs_save_pos:     ds 3
gs_fmask:        dw 0
gs_fsteps:       dw 0
gs_ftgt:         db 0
gs_fflags:       db 0

