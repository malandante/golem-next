; MT-32 editor: the keyboard, typing and the listening keys. MIT licence.
; Plain Z80 only. Included by main.s.

; The listening keys: key, its column, the note's column, black (1)
listen_keys:
        db 'Z',4,40,0, 'S',6,42,1, 'X',8,44,0, 'D',10,46,1
        db 'C',12,48,0, 'V',16,52,0, 'G',18,54,1, 'B',20,56,0
        db 'H',22,58,1, 'N',24,60,0, 'J',26,62,1, 'M',28,64,0
note_names:     db "C C#D D#E F F#G G#A A#B "

; Their place in the keyboard matrix: half-row (kb_rows index), bit mask
note_keys:
        db 0,$02, 1,$02, 0,$04, 1,$04, 0,$08, 0,$10
        db 1,$10, 7,$10, 6,$10, 7,$08, 6,$08, 7,$04

; ---------------------------------------------------------------------------
; Keyboard

kb_scan:
        ld hl,kb_rows
        ld b,$fe
        ld d,8
.r:     ld a,b
        in a,($fe)
        cpl
        and $1f
        ld (hl),a
        inc hl
        rlc b
        dec d
        jr nz,.r
        ret

        MACRO KEY row, mask, cmd
        ld a,(kb_rows + row)
        and mask
        ld a,cmd
        ret nz
        ENDM

; kb_decode: A = the command the keys held make, or 0.
kb_decode:
        ld a,(kb_rows + 7)
        and $02                     ; SYMBOL SHIFT
        jr nz,.sym
        ld a,(kb_rows)
        and $01                     ; CAPS SHIFT
        jr z,.plain
        KEY 3,$10,CMD_LEFT          ; 5
        KEY 4,$10,CMD_DOWN          ; 6
        KEY 4,$08,CMD_UP            ; 7
        KEY 4,$04,CMD_RIGHT         ; 8
        KEY 3,$01,CMD_SCREEN        ; 1: EDIT
        xor a
        ret
.plain: KEY 2,$01,CMD_UP            ; Q
        KEY 1,$01,CMD_DOWN          ; A
        KEY 5,$02,CMD_LEFT          ; O
        KEY 5,$01,CMD_RIGHT         ; P
        KEY 6,$01,CMD_ENTER
        KEY 3,$01,CMD_GROUP         ; 1-4
        KEY 3,$02,CMD_GROUP + 1
        KEY 3,$04,CMD_GROUP + 2
        KEY 3,$08,CMD_GROUP + 3
        xor a
        ret
.sym:   ld a,(kb_rows)
        and $01
        jr z,.sym1
        KEY 6,$04,CMD_INC10         ; K: +
        KEY 6,$08,CMD_DEC10         ; J: -
.sym1:  KEY 6,$04,CMD_INC
        KEY 6,$08,CMD_DEC
        KEY 5,$02,CMD_OCTDN         ; O
        KEY 5,$01,CMD_OCTUP         ; P
        KEY 2,$01,CMD_QUIT          ; Q
        KEY 0,$08,CMD_COPY          ; C
        KEY 0,$04,CMD_PSWAP         ; X
        KEY 3,$01,CMD_PCOPY         ; 1-4
        KEY 3,$02,CMD_PCOPY + 1
        KEY 3,$04,CMD_PCOPY + 2
        KEY 3,$08,CMD_PCOPY + 3
        xor a
        ret

; kb_command: A = a command once when pressed; movement and values repeat.
kb_command:
        call kb_decode
        ld hl,kb_last
        cp (hl)
        jr z,.same
        ld (hl),a
        ld b,a
        ld a,20
        ld (kb_delay),a
        ld a,b
        ret
.same:  or a
        ret z
        ld b,a
        ld a,(kb_delay)
        dec a
        ld (kb_delay),a
        jr nz,.none
        ld a,3
        ld (kb_delay),a
        ld a,b
        cp CMD_SCREEN
        ret c
.none:  xor a
        ret

; ---------------------------------------------------------------------------
; Typing a name (a timbre's, 10 characters, or the file's, 8) or a value as
; the field shows it

; The keyboard's characters, by half-row and bit (0: a shift)
kc_table:
        db 0,'Z','X','C','V'
        db 'A','S','D','F','G'
        db 'Q','W','E','R','T'
        db '1','2','3','4','5'
        db '0','9','8','7','6'
        db 'P','O','I','U','Y'
        db 13,'L','K','J','H'
        db ' ',0,'M','N','B'
; With SYMBOL SHIFT
kc_sym: db '0','_', 'J','-', 'M','.', 'N',',', 'K','+', 'B','*', 'V','/'
        db '3','#', 'R','<', 'T','>', 0

; kb_char: A = the character the keys held make (0 none): 13 ENTER, 8
; DELETE (CAPS SHIFT + 0), 27 EDIT (CAPS SHIFT + 1).
kb_char:
        ld hl,kb_rows
        ld de,kc_table
        ld c,8
.row:   ld a,(hl)
        ld b,5
.bit:   rra
        jr nc,.next
        push af
        ld a,(de)
        or a
        jr nz,.hit
        pop af
.next:  inc de
        djnz .bit
        inc hl
        dec c
        jr nz,.row
        xor a
        ret
.hit:   pop bc                      ; (the flags kept)
        ld c,a
        ld a,(kb_rows)
        and $01
        jr z,.nocaps
        ld a,c                      ; CAPS SHIFT
        cp '0'
        ld a,8
        ret z
        ld a,c
        cp '1'
        ld a,27
        ret z
        ld a,c
        cp ' '                      ; BREAK
        ld a,0
        ret z
        ld a,c
        ret
.nocaps:
        ld a,(kb_rows + 7)
        and $02
        ld a,c
        ret z
        ld hl,kc_sym                ; SYMBOL SHIFT
.sym:   ld a,(hl)
        or a
        ret z
        inc hl
        cp c
        ld a,(hl)
        inc hl
        ret z
        jr .sym

; kb_type: A = a character once when pressed, repeating when held.
kb_type:
        call kb_char
        ld hl,kb_last
        cp (hl)
        jr z,.same
        ld (hl),a
        ld b,a
        ld a,20
        ld (kb_delay),a
        ld a,b
        ret
.same:  or a
        ret z
        ld b,a
        ld a,(kb_delay)
        dec a
        ld (kb_delay),a
        jr nz,.none
        ld a,4
        ld (kb_delay),a
        ld a,b
        ret
.none:  xor a
        ret

; tx_begin: HL = the field (a timbre's name, the file's, or a value): typing it.
tx_begin:
        ld (tx_field),hl
        push hl
        call field_kind
        ld (tx_kind),a
        pop hl
        cp K_FNAME
        jr z,.file
        cp K_NAME
        jr z,.name
        push hl                     ; a value: from nothing, as wide as the
        call field_loc              ; field (3 to 10)
        pop hl
        ld a,(fl_ro)
        or a
        ld a,ERR_RO
        jp nz,uc_done_err
        ld de,F_W
        add hl,de
        ld a,(hl)
        cp 3
        jr nc,.w3
        ld a,3
.w3:    cp 11
        jr c,.w10
        ld a,10
.w10:   ld (tx_max),a
        xor a
        ld (tx_buf),a
        ld b,a
        jr .got
.name:  call field_loc              ; a timbre's name
        ld b,a
        ld a,(fl_ro)
        or a
        ld a,ERR_RO
        jp nz,uc_done_err
        ld a,b
        push af
        push hl
        call fmt_start
        pop hl
        pop af
        call ed_mirror
        call fmt_name10
        call fmt_end
        ld hl,fmt_buf
        ld a,10
        jr .start
.file:  ld hl,ui_fname
        ld a,8
.start: ld (tx_max),a
        ld de,tx_buf
        ld bc,11
        ldir
        ld hl,tx_buf
        ld b,0
.len:   ld a,(hl)
        or a
        jr z,.got
        inc hl
        inc b
        jr .len
.got:   ld a,b
        ld (tx_len),a
        call notes_off
        ld a,13                     ; the ENTER that began it is still held
        ld (kb_last),a
        ld a,1
        ld (tx_on),a
        ret

; tx_key: A = a character typed.
tx_key: ld b,a
        ld (tx_last),a
        ld a,1
        ld (ui_dirty),a
        ld a,b
        cp 27
        jp z,.done                  ; EDIT: as it was
        cp 13
        jr z,.keep
        cp 8
        jr z,.delete
        ld a,(tx_kind)              ; a file name: letters, digits, _ and -
        cp K_FNAME
        jr nz,.any
        ld a,b
        cp '_'
        jr z,.any
        cp '-'
        jr z,.any
        cp '0'
        ret c
        cp '9' + 1
        jr c,.any
        cp 'A'
        ret c
        cp 'Z' + 1
        ret nc
.any:   ld a,(tx_max)
        ld c,a
        ld a,(tx_len)
        cp c
        ret nc
        ld hl,tx_buf
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld (hl),b
        inc hl
        ld (hl),0
        ld hl,tx_len
        inc (hl)
        ret
.delete:
        ld a,(tx_len)
        or a
        ret z
        dec a
        ld (tx_len),a
        ld hl,tx_buf
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld (hl),0
        ret
.keep:  ld a,(tx_kind)
        cp K_NAME
        jr z,.timbre
        cp K_FNAME
        jr z,.fname
        call tx_value
        jr .done
.fname: ld hl,tx_buf
        ld de,ui_fname
        ld bc,9
        ldir
        jr .done
.timbre:
        ld hl,ed_buf                ; the name padded with spaces
        ld b,10
.pad:   ld (hl),' '
        inc hl
        djnz .pad
        ld hl,tx_buf
        ld de,ed_buf
        ld a,(tx_len)
        or a
        jr z,.put
        ld c,a
        ld b,0
        ldir
.put:   ld hl,(tx_field)
        call field_loc
        ld de,ed_buf
        ld bc,10
        call ed_put_block
        call c,uc_done_err
.done:  xor a
        ld (tx_on),a
        ld a,(tx_last)              ; the key that ended it, still held, is
        cp 13                       ; not taken again as a command
        ld a,CMD_ENTER
        jr z,.last
        ld a,CMD_SCREEN
.last:  ld (kb_last),a
        ret

; tx_value: the value typed given to the field (the one under the cursor):
; the first value whose text as shown is the one typed (spaces and + left
; out, either case; "442" is 442.0), else the first that begins with it;
; none, ERR_VALUE.
tx_value:
        ld a,(tx_len)
        or a
        ret z
        ld hl,(tx_field)
        ld de,F_PARAM
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (tv_param),de
        ld hl,P_MAX                 ; the maximum, by ROM set
        add hl,de
        ld a,(ed_cm)
        or a
        jr z,.mt
        inc hl
.mt:    ld a,(hl)
        ld (tv_max),a
        xor a
        ld (tv_prefix),a
.pass:  xor a
.v:     ld (tv_v),a
        ld de,(tv_param)
        call fmt_value
        call tv_match
        jr z,.found
        ld a,(tv_max)
        ld b,a
        ld a,(tv_v)
        cp b
        jr nc,.end
        inc a
        jr .v
.end:   ld hl,tv_prefix             ; a second pass: what begins with it
        ld a,(hl)
        or a
        jr nz,.none
        inc (hl)
        jr .pass
.none:  ld a,ERR_VALUE
        jp uc_done_err
.found: ld a,(tv_v)
        ld (uc_target),a
        ld a,1
        ld (uc_set),a
        ld c,0
        call ui_change
        xor a
        ld (uc_set),a
        ret

; tv_match: fmt_buf against tx_buf -> Z if they match (tv_prefix: tx_buf may
; be only the beginning).
tv_match:
        ld hl,fmt_buf
        ld de,tx_buf
.next:  call tv_char
        ld b,a
        ex de,hl
        call tv_char
        ex de,hl
        or a
        jr z,.typed
        cp b
        jr z,.next
        ret                         ; NZ: they differ
.typed: ld a,b
        or a
        ret z                       ; both ended
        cp '.'
        ret z                       ; the whole number of a tenths value
        ld a,(tv_prefix)
        cp 1
        ret                         ; Z only in the second pass

; tv_char: HL = text -> A = its next character in capitals (0 at the end),
; without spaces, + and colour codes; HL moves past it.
tv_char:
        ld a,(hl)
        or a
        ret z
        inc hl
        cp ' '
        jr z,tv_char
        cp '+'
        jr z,tv_char
        cp 16
        jr c,tv_char
        cp 'a'
        ret c
        cp 'z' + 1
        ret nc
        sub 32
        ret

tv_param:       dw 0
tv_max:         db 0
tv_v:           db 0
tv_prefix:      db 0
tx_field:       dw 0
tx_last:        db 0
tx_kind:        db 0
tx_max:         db 0
tx_len:         db 0
tx_buf:         ds 12

; ---------------------------------------------------------------------------
; Listening: the keys play the part the cursor is on.

; listen_channel: A = the part's MIDI channel (16: none).
listen_channel:
        ld a,(ui_part)
        add a,$0d
        ld l,a
        ld h,0
        ld a,RG_SYSTEM
        jp ed_get

notes_update:
        ld a,(kb_rows + 7)
        and $02
        ld (nu_sym),a               ; SYMBOL SHIFT held: no notes
        ld hl,note_keys
        ld c,0
.n:     ld a,(hl)
        inc hl
        push hl
        ld hl,kb_rows
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        pop hl
        and (hl)
        inc hl
        ld b,0
        jr z,.mouse
        ld a,(nu_sym)
        or a
        jr nz,.mouse
        inc b
        jr .cmp
.mouse: ld a,(ms_note)              ; or the piano's key under the pointer
        cp c
        jr nz,.cmp
        inc b
.cmp:   push hl
        ld hl,note_held
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        cp b
        jr z,.same
        ld (hl),b
        ld a,1
        ld (ui_keys),a
        ld a,b
        or a
        push bc
        call nz,note_on
        pop bc
        ld a,b
        or a
        push bc
        call z,note_off
        pop bc
.same:  pop hl
        inc c
        ld a,c
        cp 12
        jr c,.n
        ret

; note_on: C = key (0-11).
note_on:
        push bc
        call listen_channel
        pop bc
        cp 16
        jr nc,.none
        ld b,a
        ld a,(ui_octave)            ; (octave + 1) x 12 + key: C4 = 60
        inc a
        ld e,a
        add a,a
        add a,e
        add a,a
        add a,a
        add a,c
        cp 128
        jr nc,.none
        ld (nb_msg + 1),a
        ld a,b
        or $90
        ld (nb_msg),a
        ld a,100
        ld (nb_msg + 2),a
        ld hl,note_ch               ; kept for the note off
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld (hl),b
        ld de,12
        add hl,de
        ld a,(nb_msg + 1)
        ld (hl),a
        jp midi_msg
.none:  ld hl,note_ch
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld (hl),$ff
        ret

; note_off: C = key.
note_off:
        ld hl,note_ch
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        cp 16
        ret nc
        ld (hl),$ff
        or $80
        ld (nb_msg),a
        ld de,12
        add hl,de
        ld a,(hl)
        ld (nb_msg + 1),a
        xor a
        ld (nb_msg + 2),a
        jp midi_msg

; notes_off: every key held let go.
notes_off:
        ld c,0
.n:     ld hl,note_held
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        or a
        jr z,.next
        ld (hl),0
        push bc
        call note_off
        pop bc
.next:  inc c
        ld a,c
        cp 12
        jr c,.n
        ret

; midi_msg: the three bytes of nb_msg through GOLEM.DRV WRITE; midi_msg_n:
; the first DE.
midi_msg:
        ld de,3
midi_msg_n:
        ld a,(ed_no_write)
        or a
        ret nz
        ld hl,nb_msg
.w:     ld a,d
        or e
        ret z
        push hl
        push de
        push ix
        push hl
        pop ix
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_WRITE
        rst $08
        db NEXTZXOS_M_DRVAPI
        pop ix
        pop de
        pop hl
        ret c
        ld a,b
        or c
        jr nz,.sent
        ei                          ; the driver is full: a frame
        halt
        jr .w
.sent:  add hl,bc
        ex de,hl
        or a
        sbc hl,bc
        ex de,hl
        jr .w


; ---------------------------------------------------------------------------
; A MIDI keyboard on the Pi (USB). With the Golem's `keys` setting on, what
; it plays also comes to the Next, between the Golem's replies; the editor
; turns it on when it starts and puts it back as it was when it quits. What
; the keyboard plays is sent on to the part being listened to, as the Next's
; own keys are, and lights the piano. Not passed on: program changes (they
; would change the part's timbre) and system messages. When the part already
; listens on the keyboard's channel the Golem has played it: nothing is sent.

GOLEM_PARAM_KEYS equ 4
MK_HELD         equ $80             ; in mk_ch: held, not sent on

; mk_init: the `keys` setting asked, kept and turned on (a Golem that does not
; answer, or a firmware without SET_PARAM: no MIDI keyboard).
mk_init:
        xor a
        ld (mk_on),a
        call mk_forget
        ld a,(ed_no_read)
        or a
        ret nz
        ld hl,mk_rx
        ld de,0
        ld b,0                      ; no SysEx kept
        call mi_init
        ld bc,GOLEM_PARAM_KEYS * 256 + $7f
        call ed_set_param
        ret c
        ld (mk_was),a
        ld bc,GOLEM_PARAM_KEYS * 256 + 1
        call ed_set_param
        ret c
        ld a,1
        ld (mk_on),a
        ret

; mk_close: the notes it sent let go and `keys` as it was.
mk_close:
        ld a,(mk_on)
        or a
        ret z
        call mk_all_off
        xor a
        ld (mk_on),a
        ld a,(mk_was)
        ld c,a
        ld b,GOLEM_PARAM_KEYS
        jp ed_set_param

; mk_forget: no note held (the MT-32 restarted).
mk_forget:
        ld hl,mk_ch
        ld de,mk_ch + 1
        ld bc,127
        ld (hl),0
        ldir
        ret

; mk_update: what has come from the keyboard (once a frame).
mk_update:
        ld a,(mk_on)
        or a
        ret z
        ld b,24                     ; at most this many messages a frame
.m:     push bc
        call mi_get
        jr c,.end
        or a
        jr z,.end
        cp MI_GET_SHORT
        call z,mk_message
        pop bc
        djnz .m
        ret
.end:   pop bc
        ret

; mk_message: a message from the keyboard (mi_message, B = its length).
mk_message:
        ld a,b
        ld (mk_len),a
        ld a,(mi_message)
        cp $f0
        ret nc                      ; system: not passed on
        ld c,a
        and $0f
        ld (mk_inch),a
        ld a,c
        and $f0
        ld (mk_kind),a
        cp $c0
        ret z                       ; program change: not passed on
        cp $80
        jr z,.off
        cp $90
        jr nz,.other
        ld a,(mi_message + 2)
        or a
        jr z,.off                   ; velocity 0: a note off
        call mk_target              ; A = channel, carry: not sent
        ld b,MK_HELD
        jr c,.held
        ld b,a
        inc b
.held:  call mk_slot
        ld (hl),b
        ld a,1
        ld (ui_keys),a
        ld a,b
        cp MK_HELD
        ret z
        dec a
        jr mk_send
.off:   call mk_slot                ; where its note on went
        ld a,(hl)
        ld (hl),0
        ld b,a
        ld a,1
        ld (ui_keys),a
        ld a,b
        or a
        ret z
        cp MK_HELD
        ret z
        dec a
        ld c,a
        ld a,$80
        ld (mk_kind),a
        ld a,c
        jr mk_send
.other: call mk_target
        ret c
        ; fall through

; mk_send: the message with its status (mk_kind) on channel A.
mk_send:
        ld c,a
        ld a,(mk_kind)
        or c
        ld (nb_msg),a
        ld hl,(mi_message + 1)
        ld (nb_msg + 1),hl
        ld a,(mk_len)
        ld e,a
        ld d,0
        jp midi_msg_n

; mk_target: A = the channel of the part being listened to; carry when none,
; or the keyboard's own (the Golem has played it).
mk_target:
        call listen_channel
        cp 16
        ccf
        ret c
        ld c,a
        ld a,(mk_inch)
        cp c
        ld a,c
        scf
        ret z
        or a
        ret

; mk_slot: HL = mk_ch of the note in mi_message + 1.
mk_slot:
        ld a,(mi_message + 1)
        and $7f
        ld hl,mk_ch
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ret

; mk_all_off: every note it sent on let go.
mk_all_off:
        ld c,0
.n:     ld a,c
        ld (mi_message + 1),a
        call mk_slot
        ld a,(hl)
        ld (hl),0
        or a
        jr z,.next
        cp MK_HELD
        jr z,.next
        dec a
        or $80
        ld (nb_msg),a
        ld a,c
        ld (nb_msg + 1),a
        xor a
        ld (nb_msg + 2),a
        push bc
        call midi_msg
        pop bc
.next:  inc c
        bit 7,c
        jr z,.n
        ret

; lit_update: note_lit = the Next's keys held, and the keyboard's notes in the
; octave shown.
lit_update:
        ld a,(ui_octave)            ; (octave + 1) x 12: the octave's C
        inc a
        ld e,a
        add a,a
        add a,e
        add a,a
        add a,a
        ld e,a
        ld hl,note_held
        ld de,note_lit
        ld b,12
        ld c,a
.k:     ld a,(hl)
        push hl
        push af
        ld a,c
        cp 128
        jr nc,.none
        ld hl,mk_ch
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        pop af
        or (hl)
        jr .put
.none:  pop af
.put:   ld (de),a
        pop hl
        inc hl
        inc de
        inc c
        djnz .k
        ret

mk_on:          db 0            ; 1: the keyboard's messages are read
mk_was:         db 0            ; `keys` as it was
mk_inch:        db 0
mk_kind:        db 0
mk_len:         db 0
mk_rx:          ds 16
mk_ch           equ $5900       ; 128 bytes, after ed_buf in the ULA's
                                ; attributes: per note, channel + 1 sent on,
                                ; MK_HELD, or 0
