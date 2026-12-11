; MT-32 editor: the screens (fields, texts, and what each does of its own).
; MIT licence. Plain Z80 only. Included by main.s after ui.s.

; ---------------------------------------------------------------------------
; Screens

fields_parts:
p = 0
        DUP 8
        FIELD 4+p, 7, 2, FL_RIGHT, RG_SYSTEM, $0D+p, pt_system + (13+p)*P_SIZE
        FIELD 4+p, 11, 19, 0, RG_PARTS, p*16, pd_timbre
        FIELD 4+p, 32, 5, FL_RIGHT, RG_PARTS, p*16+8, pt_part + 7*P_SIZE
        FIELD 4+p, 39, 3, FL_RIGHT, RG_PARTS, p*16+9, pt_part + 8*P_SIZE
        FIELD 4+p, 44, 3, FL_RIGHT, RG_PARTS, p*16+2, pt_part + 2*P_SIZE
        FIELD 4+p, 49, 4, FL_RIGHT, RG_PARTS, p*16+3, pt_part + 3*P_SIZE
        FIELD 4+p, 55, 4, FL_RIGHT, RG_PARTS, p*16+4, pt_part + 4*P_SIZE
        FIELD 4+p, 61, 6, 0, RG_PARTS, p*16+5, pt_part + 5*P_SIZE
        FIELD 4+p, 69, 3, 0, RG_PARTS, p*16+6, pt_part + 6*P_SIZE
        FIELD 4+p, 74, 3, FL_RIGHT, RG_SYSTEM, 4+p, pt_system + (4+p)*P_SIZE
p = p + 1
        EDUP
        FIELD 12, 7, 2, FL_RIGHT, RG_SYSTEM, $0D+8, pt_system + 21*P_SIZE
        FIELD 12, 32, 5, FL_RIGHT, RG_PARTS, 8*16+8, pt_part + 7*P_SIZE
        FIELD 12, 74, 3, FL_RIGHT, RG_SYSTEM, 12, pt_system + 12*P_SIZE
FIELDS_PARTS    equ ($ - fields_parts) / F_SIZE

txt_parts:
        db 3,0,C_LABEL," PART  CH  TIMBRE               LEVEL  PAN  KEY  FINE  BEND  ASSIGN  REV  RES",0
        db 4,1,C_VALUE,"   1",0
        db 5,1,C_VALUE,"   2",0
        db 6,1,C_VALUE,"   3",0
        db 7,1,C_VALUE,"   4",0
        db 8,1,C_VALUE,"   5",0
        db 9,1,C_VALUE,"   6",0
        db 10,1,C_VALUE,"   7",0
        db 11,1,C_VALUE,"   8",0
        db 12,1,C_VALUE,"   R",0
        db 12,11,C_VALUE,"Rhythm set-up",0
        db 12,39,C_LABEL," --   --    --    --  --      --",0
        db 15,1,C_LABEL,"+/- (SYMBOL SHIFT + K / J) change, with CAPS SHIFT x10   EDIT: next screen",0
        db 28,1,C_LABEL,"Cursors or Q A O P move   +/- change   CAPS SHIFT x10   EDIT next screen",0
        db 29,1,C_LABEL,"ENTER on a timbre: browse   SYM+Q quit   Z X C V B N M (S D G H J) play",0
        db 17,1,C_LABEL,"SYSTEM   reverb",0
        db 17,28,C_LABEL,"time",0
        db 17,36,C_LABEL,"level",0
        db 17,45,C_LABEL,"master tune",0
        db 17,63,C_LABEL,"Hz",0
        db 17,67,C_LABEL,"volume",0
        db $ff

; The system line of the parts screen: row, column, width, offset, parameter
sum_parts:
        db 17,17,1 : dw 1, pt_system + 1*P_SIZE     ; width 1: on the left
        db 17,33,1 : dw 2, pt_system + 2*P_SIZE
        db 17,42,1 : dw 3, pt_system + 3*P_SIZE
        db 17,57,5 : dw 0, pt_system
        db 17,74,3 : dw $16, pt_system + 22*P_SIZE
        db $ff

fields_system:
        FIELD 4, 21, 9, 0, RG_SYSTEM, 1, pt_system + 1*P_SIZE
        FIELD 4, 38, 2, FL_RIGHT, RG_SYSTEM, 2, pt_system + 2*P_SIZE
        FIELD 4, 50, 2, FL_RIGHT, RG_SYSTEM, 3, pt_system + 3*P_SIZE
        FIELD 6, 21, 5, FL_RIGHT, RG_SYSTEM, 0, pt_system
        FIELD 6, 40, 3, FL_RIGHT, RG_SYSTEM, $16, pt_system + 22*P_SIZE
        FIELD 8, 21, 9, 0, RGX_ROMSET, 0, pd_romset
p = 0
        DUP 9
        FIELD 11, 22+p*5, 3, FL_RIGHT, RG_SYSTEM, $0D+p, pt_system + (13+p)*P_SIZE
p = p + 1
        EDUP
p = 0
        DUP 9
        FIELD 12, 22+p*5, 3, FL_RIGHT, RG_SYSTEM, 4+p, pt_system + (4+p)*P_SIZE
p = p + 1
        EDUP
FIELDS_SYSTEM   equ ($ - fields_system) / F_SIZE

txt_system:
        db 4,1,C_HEAD,"REVERB",0
        db 4,15,C_LABEL,"mode",0
        db 4,33,C_LABEL,"time",0
        db 4,44,C_LABEL,"level",0
        db 6,1,C_HEAD,"MASTER",0
        db 6,15,C_LABEL,"tune",0
        db 6,27,C_LABEL,"Hz",0
        db 6,33,C_LABEL,"volume",0
        db 8,1,C_HEAD,"ROMS",0
        db 8,15,C_LABEL,"set",0
        db 8,33,C_LABEL,"changing them restarts the MT-32",0
        db 10,1,C_HEAD,"PART",0
        db 10,24,C_VALUE,"1    2    3    4    5    6    7    8    R",0
        db 11,1,C_LABEL,"MIDI channel",0
        db 12,1,C_LABEL,"Partial reserve",0
        db 12,66,C_LABEL,"total",0
        db 15,1,C_LABEL,"+/- (SYMBOL SHIFT + K / J) change, with CAPS SHIFT x10   EDIT: next screen",0
        db 28,1,C_LABEL,"Cursors or Q A O P move   +/- change   CAPS SHIFT x10   EDIT next screen",0
        db 29,1,C_LABEL,"SYM+Q quit   Z X C V B N M (S D G H J) play the part the cursor is on",0
        db $ff

; ---------------------------------------------------------------------------
; Timbre: the common part of the timbre being edited (te_*)

fields_timbre:
        FIELD 5, 16, 10, 0, RGX_TIMBRE, $00, pt_common
        FIELD 7, 16, 7, 0, RGX_TIMBRE, $0A, pt_common + 1*P_SIZE
        FIELD 8, 16, 7, 0, RGX_TIMBRE, $0B, pt_common + 2*P_SIZE
        FIELD 11, 16, 4, 0, RGX_TIMBRE, $0C, pt_common + 3*P_SIZE
        FIELD 12, 16, 10, 0, RGX_TIMBRE, $0D, pt_common + 4*P_SIZE
FIELDS_TIMBRE   equ ($ - fields_timbre) / F_SIZE

txt_timbre:
        db 4,1,C_HEAD,"TIMBRE",0
        db 5,1,C_LABEL,"Name",0
        db 7,1,C_LABEL,"Structure 1-2",0
        db 8,1,C_LABEL,"Structure 3-4",0
        db 9,16,C_LABEL,"S synth, P PCM; + mixed, R ring modulation (R+ also the",0
        db 10,16,C_LABEL,"first), L/R one each side",0
        db 11,1,C_LABEL,"Partials on",0
        db 11,22,C_LABEL,"1-4 switch one on or off",0
        db 12,1,C_LABEL,"Envelope mode",0
        db 28,1,C_LABEL,"ENTER name: type   1-4 partial on/off   SYM+C copy a ROM preset   EDIT next",0
        db $ff

timbre_hook:                        ; 1-4: a partial on or off
        sub CMD_GROUP
        ccf
        ret nc
        cp 4
        ret nc
        ld b,a
        inc b
        ld a,$80
.bit:   rlca
        djnz .bit
        push af
        ld l,$0c
        call te_get
        pop bc
        xor b
        ld c,a
        ld l,$0c
        call te_put
        scf
        ret

timbre_draw:
        call te_header
        ld a,(te_ro)
        or a
        ret nz
        call fmt_start              ; which parts use it
        ld de,txt_used_by
        call fmt_str
        ld c,0
        ld b,0
.p:     push bc
        ld a,c
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld a,RG_PARTS
        call ed_mirror
        pop bc
        ld a,(hl)
        cp 2
        jr nz,.next
        inc hl
        ld a,(te_num)
        cp (hl)
        jr nz,.next
        ld a,b
        or a
        ld a,','
        call nz,fmt_char
        ld a,' '
        call fmt_char
        ld a,c
        add a,'1'
        call fmt_char
        inc b
.next:  inc c
        ld a,c
        cp 8
        jr c,.p
        call fmt_end
        ld a,PAIR_LABEL
        call scr_pair
        ld bc,15 * 256 + 1
        call scr_at
        ld de,fmt_buf
        jp scr_print

txt_used_by:    db "Used by part(s)",0

; te_header: row 3: the part and the timbre it plays; a ROM preset said so.
te_header:
        call fmt_start
        ld de,txt_te_part
        call fmt_str
        ld a,(te_part)
        add a,'1'
        call fmt_char
        ld a,':'
        call fmt_char
        ld a,' '
        call fmt_char
        ld a,(te_group)
        ld b,a
        ld a,(te_num)
        ld c,a
        call fmt_timbre
        call fmt_end
        ld a,PAIR_VALUE
        call scr_pair
        ld bc,3 * 256
        call scr_at
        ld de,fmt_buf
        call scr_print
        ld a,(te_ro)
        or a
        ret z
        ld de,txt_te_ro
        jp scr_print

txt_te_part:    db " Part ",0
txt_te_ro:      db C_CHG,"  a ROM preset: shown only; SYM+C copies it to memory",0

; ---------------------------------------------------------------------------
; Partial: one of the four partials of the timbre being edited

        MACRO PF row, col, width, flags, i
        FIELD row, col, width, flags, RGX_PARTIAL, i, pt_partial + (i)*P_SIZE
        ENDM

fields_partial:
        PF 5,16,4,0,0
        PF 5,42,4,FL_RIGHT,23
        PF 5,68,4,FL_RIGHT,41
        PF 6,16,4,FL_RIGHT,1
        PF 6,42,4,FL_RIGHT,24
        PF 6,68,4,FL_RIGHT,42
        PF 7,16,5,0,2
        PF 7,42,5,0,25
        PF 7,68,4,0,43
        PF 8,16,4,0,3
        PF 8,42,4,0,26
        PF 8,68,4,FL_RIGHT,44
        PF 9,16,5,0,4
        PF 9,42,4,FL_RIGHT,27
        PF 9,68,4,0,45
        PF 10,16,4,FL_RIGHT,5
        PF 10,42,4,FL_RIGHT,28
        PF 10,68,4,FL_RIGHT,46
        PF 11,16,4,FL_RIGHT,6
        PF 11,42,4,FL_RIGHT,29
        PF 11,68,4,FL_RIGHT,47
        PF 12,16,4,FL_RIGHT,7
        PF 12,42,4,FL_RIGHT,30
        PF 12,68,4,FL_RIGHT,48
        PF 13,42,4,FL_RIGHT,31
        PF 13,58,3,FL_RIGHT,49
        PF 13,62,3,FL_RIGHT,50
        PF 13,66,3,FL_RIGHT,51
        PF 13,70,3,FL_RIGHT,52
        PF 13,74,3,FL_RIGHT,53
        PF 14,32,3,FL_RIGHT,32
        PF 14,36,3,FL_RIGHT,33
        PF 14,40,3,FL_RIGHT,34
        PF 14,44,3,FL_RIGHT,35
        PF 14,48,3,FL_RIGHT,36
        PF 14,58,3,FL_RIGHT,54
        PF 14,62,3,FL_RIGHT,55
        PF 14,66,3,FL_RIGHT,56
        PF 14,70,3,FL_RIGHT,57
        PF 15,16,4,FL_RIGHT,8
        PF 15,32,3,FL_RIGHT,37
        PF 15,36,3,FL_RIGHT,38
        PF 15,40,3,FL_RIGHT,39
        PF 15,44,3,FL_RIGHT,40
        PF 16,16,4,FL_RIGHT,9
        PF 17,16,4,FL_RIGHT,10
        PF 18,7,3,FL_RIGHT,11
        PF 18,11,3,FL_RIGHT,12
        PF 18,15,3,FL_RIGHT,13
        PF 18,19,3,FL_RIGHT,14
        PF 19,7,3,FL_RIGHT,15
        PF 19,11,3,FL_RIGHT,16
        PF 19,15,3,FL_RIGHT,17
        PF 19,19,3,FL_RIGHT,18
        PF 19,23,3,FL_RIGHT,19
        PF 22,16,4,FL_RIGHT,20
        PF 23,16,4,FL_RIGHT,21
        PF 24,16,4,FL_RIGHT,22
FIELDS_PARTIAL  equ ($ - fields_partial) / F_SIZE

txt_partial:
        db 4,1,C_HEAD,"WAVE GENERATOR",0
        db 4,26,C_HEAD,"TVF  FILTER",0
        db 4,52,C_HEAD,"TVA  AMPLIFIER",0
        db 5,1,C_LABEL,"Pitch coarse",0
        db 6,1,C_LABEL,"Pitch fine",0
        db 7,1,C_LABEL,"Keyfollow",0
        db 8,1,C_LABEL,"Bender",0
        db 9,1,C_LABEL,"Waveform",0
        db 10,1,C_LABEL,"PCM wave",0
        db 11,1,C_LABEL,"Pulse width",0
        db 12,1,C_LABEL,"PW velocity",0
        db 14,1,C_HEAD,"PITCH ENVELOPE",0
        db 15,1,C_LABEL,"Depth",0
        db 16,1,C_LABEL,"Velocity",0
        db 17,1,C_LABEL,"Time keyfollow",0
        db 18,1,C_LABEL,"Time",0
        db 19,1,C_LABEL,"Level",0
        db 21,1,C_HEAD,"PITCH LFO",0
        db 22,1,C_LABEL,"Rate",0
        db 23,1,C_LABEL,"Depth",0
        db 24,1,C_LABEL,"Modulation",0
        db 5,26,C_LABEL,"Cutoff",0
        db 6,26,C_LABEL,"Resonance",0
        db 7,26,C_LABEL,"Keyfollow",0
        db 8,26,C_LABEL,"Bias point",0
        db 9,26,C_LABEL,"Bias level",0
        db 10,26,C_LABEL,"Env depth",0
        db 11,26,C_LABEL,"Env velocity",0
        db 12,26,C_LABEL,"Depth keyf",0
        db 13,26,C_LABEL,"Time keyf",0
        db 14,26,C_LABEL,"Time",0
        db 15,26,C_LABEL,"Level",0
        db 5,52,C_LABEL,"Level",0
        db 6,52,C_LABEL,"Velocity",0
        db 7,52,C_LABEL,"Bias point 1",0
        db 8,52,C_LABEL,"Bias level 1",0
        db 9,52,C_LABEL,"Bias point 2",0
        db 10,52,C_LABEL,"Bias level 2",0
        db 11,52,C_LABEL,"Time keyf",0
        db 12,52,C_LABEL,"Time velocity",0
        db 13,52,C_LABEL,"Time",0
        db 14,52,C_LABEL,"Level",0
        db 28,1,C_LABEL,"1-4 the partial   SYM+1-4 copy it there   SYM+X swap   SYM+C copy ROM preset",0
        db $ff

partial_hook:                       ; 1-4: which partial; SYM+1-4, SYM+X
        cp CMD_PSWAP
        jr z,.swap
        cp CMD_PCOPY
        jr c,.which
        cp CMD_PCOPY + 4
        jr nc,.which
        sub CMD_PCOPY
        call pa_copy
        scf
        ret
.swap:  call pa_check
        ccf
        ret nc                      ; (the error set)
        call notes_off
        ld a,ASK_SWAP
        ld (ui_ask),a
        scf
        ret
.which: sub CMD_GROUP
        ccf
        ret nc
        cp 4
        ret nc
        ld (te_partial),a
        scf
        ret

; pa_check: carry, with the error set, when the timbre is a ROM preset.
pa_check:
        ld a,(te_ro)
        or a
        ret z
        ld a,ERR_RO
        ld (ui_err),a
        scf
        ret

; pa_copy: A = partial (0-3): the one being edited copied onto it.
pa_copy:
        ld b,a
        ld a,(te_partial)
        cp b
        ret z                       ; onto itself: nothing
        ld a,b
        ld (pa_other),a
        call pa_check
        ret c
        ld a,(te_partial)
        ld de,ed_buf
        call pa_read
        ld a,(pa_other)
        ld de,ed_buf
        call pa_write
        jp c,uc_done_err
        ld de,txt_pcopied
        ld hl,txt_pcopied2
        jr pa_said

; pa_swap: A = partial (0-3): the one being edited and that one swapped.
pa_swap:
        ld b,a
        ld a,(te_partial)
        cp b
        ret z
        ld a,b
        ld (pa_other),a
        call pa_check
        ret c
        ld a,(te_partial)
        ld de,ed_buf
        call pa_read
        ld a,(pa_other)
        ld de,ed_buf + PA_SIZE
        call pa_read
        ld a,(te_partial)
        ld de,ed_buf + PA_SIZE
        call pa_write
        jp c,uc_done_err
        ld a,(pa_other)
        ld de,ed_buf
        call pa_write
        jp c,uc_done_err
        ld de,txt_pswapped
        ld hl,txt_pswapped2
        ; fall through

; pa_said: the message DE, the partial being edited, HL, the other.
pa_said:
        push hl
        call fmt_start
        call fmt_str
        ld a,(te_partial)
        add a,'1'
        call fmt_char
        pop de
        call fmt_str
        ld a,(pa_other)
        add a,'1'
        call fmt_char
        call fmt_end
        ld hl,fmt_buf
        ld de,ui_msg
        ld bc,40
        ldir
        ret

PA_SIZE         equ $3a         ; a partial's bytes

; pa_at: A = partial -> HL = its offset in the region of the timbre edited.
pa_at:  ld hl,(te_base)
        ld de,$0e
        add hl,de
        or a
        ret z
        ld b,a
        ld de,PA_SIZE
.p:     add hl,de
        djnz .p
        ret

; pa_read: A = partial, DE = where its bytes go.
pa_read:
        push de
        call pa_at
        pop de
        ld b,PA_SIZE
.b:     push bc
        push de
        push hl
        ld a,(te_rg)
        call ed_get
        pop hl
        pop de
        pop bc
        ld (de),a
        inc de
        inc hl
        djnz .b
        ret

; pa_write: A = partial, DE = its new bytes: written (carry: A = error).
pa_write:
        push de
        call pa_at
        pop de
        ld a,(te_rg)
        ld bc,PA_SIZE
        jp ed_put_block

txt_pcopied:    db " Partial ",0
txt_pcopied2:   db " copied onto partial ",0
txt_pswapped:   db " Swapped partials ",0
txt_pswapped2:  db " and ",0
pa_other:       db 0

partial_draw:
        call te_header
        call fmt_start
        ld de,txt_pa_1
        call fmt_str
        ld a,(te_partial)
        add a,'1'
        call fmt_char
        ld de,txt_pa_2
        call fmt_str
        ld a,(te_partial)           ; the structure of its pair
        srl a
        add a,$0a
        ld l,a
        call te_get
        ld de,pt_common + 1*P_SIZE
        call fmt_value_append
        ld de,txt_pa_3
        call fmt_str
        ld l,$0c
        call te_get
        ld de,pt_common + 3*P_SIZE
        call fmt_value_append
        call fmt_end
        ld a,PAIR_VALUE
        call scr_pair
        ld bc,3 * 256 + 36
        ld a,(te_ro)
        or a
        jr z,.at
        ld b,25                     ; a ROM preset: the row 3 is taken
        ld c,1
.at:    call scr_at
        ld de,fmt_buf
        jp scr_print

txt_pa_1:       db C_HEAD,"PARTIAL ",0
txt_pa_2:       db C_LABEL," of 4  structure",C_VALUE,0
txt_pa_3:       db C_LABEL,"  on ",C_VALUE,0

; ---------------------------------------------------------------------------
; Rhythm: the keys, RH_ROWS at a time from key 24 + rh_top

RH_ROWS         equ 21
RH_KEYS         equ 85

fields_rhythm:
p = 0
        DUP RH_ROWS
        FIELD 4+p, 11, 16, 0, RGX_RHYTHM, p*4, pt_rhythm
        FIELD 4+p, 31, 3, FL_RIGHT, RGX_RHYTHM, p*4+1, pt_rhythm + 1*P_SIZE
        FIELD 4+p, 38, 3, FL_RIGHT, RGX_RHYTHM, p*4+2, pt_rhythm + 2*P_SIZE
        FIELD 4+p, 43, 3, 0, RGX_RHYTHM, p*4+3, pt_rhythm + 3*P_SIZE
p = p + 1
        EDUP
FIELDS_RHYTHM   equ ($ - fields_rhythm) / F_SIZE

txt_rhythm:
        db 3,0,C_LABEL," KEY      TIMBRE              LEVEL  PAN  REV",0
        db 28,1,C_LABEL,"Moving plays the key   +/- change, CAPS x10   Z-M play drums   EDIT next",0
        db $ff

rhythm_hook:
        cp CMD_UP
        jr z,.up
        cp CMD_DOWN
        jr z,.down
        cp CMD_INC
        ccf
        ret nc                      ; NC: not ours
        cp CMD_DEC10 + 1
        ret nc
        ld b,a
        ld c,1
        cp CMD_INC
        jr z,.ch
        ld c,-1
        cp CMD_DEC
        jr z,.ch
        ld c,10
        cp CMD_INC10
        jr z,.ch
        ld c,-10
.ch:    call ui_change
        jr .play
.up:    ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        cp 4
        jr nz,.move
        ld a,(rh_top)               ; the top row: scroll
        or a
        jr z,.play
        dec a
        ld (rh_top),a
        jr .play
.down:  ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        cp 4 + RH_ROWS - 1
        jr nz,.move
        ld a,(rh_top)
        cp RH_KEYS - RH_ROWS
        jr nc,.play
        inc a
        ld (rh_top),a
        jr .play
.move:  ld a,(uc_cmd)
        cp CMD_UP
        push af
        call z,nav_up
        pop af
        call nz,nav_down
.play:  call rh_audition
        scf
        ret

; rh_audition: the key under the cursor played on the rhythm part's channel.
rh_audition:
        ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        sub 4
        ld b,a
        ld a,(rh_top)
        add a,b
        add a,24
        ld (nb_msg + 1),a
        ld a,8 + $0d
        ld l,a
        ld h,0
        ld a,RG_SYSTEM
        call ed_get
        cp 16
        ret nc
        ld b,a
        or $90
        ld (nb_msg),a
        ld a,100
        ld (nb_msg + 2),a
        push bc
        call midi_msg
        pop bc
        ld a,b
        or $80
        ld (nb_msg),a
        xor a
        ld (nb_msg + 2),a
        jp midi_msg

rhythm_draw:                        ; the keys of the rows shown
        ld c,0
.r:     push bc
        ld a,(rh_top)
        add a,c
        add a,24
        ld (rd_key),a
        ld a,(ed_cm)                ; an MT-32 plays only keys 35-76
        or a
        ld a,PAIR_VALUE
        jr nz,.pair
        ld a,(rd_key)
        cp 35
        ld a,PAIR_LABEL
        jr c,.pair
        ld a,(rd_key)
        cp 77
        ld a,PAIR_LABEL
        jr nc,.pair
        ld a,PAIR_VALUE
.pair:  call scr_pair
        call fmt_start
        ld a,(rd_key)
        call fmt_note_key
        call fmt_end
        pop bc
        push bc
        ld a,c
        add a,4
        ld b,a
        ld c,1
        call scr_at
        ld de,fmt_buf
        call scr_print
        pop bc
        inc c
        ld a,c
        cp RH_ROWS
        jr c,.r
        ld a,PAIR_LABEL             ; more above, more below
        call scr_pair
        ld a,(rh_top)
        or a
        jr z,.below
        ld bc,4 * 256 + 50
        ld de,txt_more_up
        call scr_print_at
.below: ld a,(rh_top)
        cp RH_KEYS - RH_ROWS
        ret nc
        ld bc,(4 + RH_ROWS - 1) * 256 + 50
        ld de,txt_more_down
        jp scr_print_at

txt_more_up:    db "more above (cursor up)",0
txt_more_down:  db "more below (cursor down)",0

; ---------------------------------------------------------------------------
; Files: save the set-up or everything as .SYX or .MID, load a .SYX

pd_fname:       db 0,0,0,K_FNAME,0
                dw pl_fname
pl_fname:       db "File name",0
pd_format:      db 0,1,1,K_LIST,LS_FILEFORMAT
                dw pl_format
pl_format:      db "Format",0
pd_include:     db 0,1,1,K_LIST,LS_INCLUDE
                dw pl_include
pl_include:     db "What goes in",0
pd_save:        db 0,0,0,K_BUTTON,0
                dw pl_save
pl_save:        db "SAVE",0
pd_load:        db 0,0,0,K_BUTTON,1
                dw pl_load
pl_load:        db "LOAD .SYX",0

fields_files:
        FIELD 6, 16, 8, 0, RGX_VAR, 0, pd_fname
        FIELD 7, 16, 4, 0, RGX_VAR, 0, pd_format
        FIELD 8, 16, 17, 0, RGX_VAR, 1, pd_include
        FIELD 10, 16, 4, 0, RGX_VAR, 0, pd_save
        FIELD 10, 24, 9, 0, RGX_VAR, 0, pd_load
FIELDS_FILES    equ ($ - fields_files) / F_SIZE

txt_files:
        db 4,1,C_HEAD,"FILES",0
        db 6,1,C_LABEL,"File name",0
        db 7,1,C_LABEL,"Format",0
        db 8,1,C_LABEL,"What goes in",0
        db 15,1,C_LABEL,"Files go to the folder MT32ED.NEX was started from",0
        db 16,1,C_LABEL,".MID: the SysEx spaced as an MT-32 needs, then an empty bar for the music",0
        db 17,1,C_LABEL,"LOAD sends the file's DT1 messages to the Golem and reads the state back",0
        db 28,1,C_LABEL,"Cursors move   +/- change   ENTER: type the name, or SAVE / LOAD   EDIT next",0
        db 29,1,C_LABEL,"SYM+Q quit   Z X C V B N M (S D G H J) play the part last edited",0
        db $ff

files_draw:
        call fi_path_make           ; the file's whole name
        ld a,PAIR_VALUE
        call scr_pair
        ld bc,6 * 256 + 26
        ld de,fi_path
        call scr_print_at
        call fi_size                ; and how big it is
        push hl
        call fmt_start
        pop hl
        call fmt_u16
        ld de,txt_bytes
        call fmt_str
        call fmt_end
        ld a,PAIR_LABEL
        call scr_pair
        ld bc,8 * 256 + 36
        ld de,fmt_buf
        jp scr_print_at

txt_bytes:      db " bytes of SysEx",0

; fi_path_make: fi_path = ui_fname + .SYX or .MID (by the format chosen).
fi_path_make:
        ld hl,ui_fname
        ld de,fi_path
.c:     ld a,(hl)
        or a
        jr z,.ext
        ld (de),a
        inc hl
        inc de
        jr .c
.ext:   ld hl,txt_syx
        ld a,(ui_vars)
        or a
        jr z,.e
        ld hl,txt_mid
.e:     ld bc,5
        ldir
        ret

txt_syx:        db ".SYX",0
txt_mid:        db ".MID",0

; fi_size: HL = bytes of SysEx the choice makes (counted, nothing written).
fi_size:
        ld a,(ui_vars + 1)
        ld (ed_what),a
        ld a,1
        ld (ed_dry),a
        ld hl,0
        ld (ed_count),hl
        ld hl,ed_fwrite
        ld (ed_sink),hl
        call ed_dump
        xor a
        ld (ed_dry),a
        ld hl,(ed_count)
        ret

; fi_button: A = 0 SAVE, 1 LOAD.
fi_button:
        push af
        ld a,(ui_fname)
        or a
        ld a,ERR_NONAME
        jr nz,.named
        pop bc
        jp uc_done_err
.named: pop af
        or a
        jr nz,fi_load
        call fi_path_make           ; there already? asked first
        ld hl,fi_path
        call ed_fopen_read
        jr c,fi_save_now
        or a
        call ed_fclose_keep
        ld a,ASK_OVER
        ld (ui_ask),a
        ret

fi_save_now:
        call notes_off
        call fi_path_make
        ld de,txt_saving
        call fi_say
        ld a,(ui_vars + 1)
        ld hl,fi_path
        ld b,a
        ld a,(ui_vars)
        or a
        ld a,b
        jr nz,.mid
        call syx_save
        jr .done
.mid:   call mid_save
.done:  jp c,uc_done_err
        call ed_snapshot
        call fi_named
        ld de,txt_saved
        jp fi_msg

fi_load:
        call notes_off
        ld a,0                      ; always a .SYX
        ld (ui_vars),a
        call fi_path_make
        ld de,txt_loading
        call fi_say
        ld hl,fi_progress
        ld (ed_progress),hl
        ld hl,fi_path
        call syx_load
        ld hl,0
        ld (ed_progress),hl
        jp c,uc_done_err
        call ed_snapshot
        call fi_named
        ld de,txt_loaded
        jp fi_msg

; fi_progress: HL = bytes of the file sent so far, on the status line.
fi_progress:
        push hl
        ld de,txt_loading
        call fi_msg
        call fmt_start
        ld de,ui_msg
        call fmt_str
        ld de,txt_sent
        call fmt_str
        pop hl
        call fmt_u16
        ld de,txt_sent2
        call fmt_str
        call fmt_end
        ld hl,fmt_buf
        ld de,ui_msg
        ld bc,64
        ldir
        call draw_status
        jp scr_present

txt_sent:       db ": ",0
txt_sent2:      db " bytes sent",0

; fi_named: the title shows the file.
fi_named:
        ld hl,fi_path
        ld de,ui_file
        ld bc,13
        ldir
        ret

; fi_say: DE = message shown at once (the work that follows takes a while).
fi_say: call fi_msg
        call draw_status
        jp scr_present

; fi_msg: ui_msg = DE + fi_path.
fi_msg: ld hl,ui_msg
        ex de,hl
.c:     ld a,(hl)
        or a
        jr z,.path
        ld (de),a
        inc hl
        inc de
        jr .c
.path:  ld hl,fi_path
        ld bc,14
        ldir
        ret

txt_saving:     db " Saving ",0
txt_saved:      db " Saved ",0
txt_loading:    db " Loading ",0
txt_loaded:     db " Loaded ",0
fi_path:        ds 14
rd_key:         db 0

; ---------------------------------------------------------------------------
; Parts and system: their own drawing

parts_draw:
        ld hl,sum_parts             ; the system's line
.sum:   ld a,(hl)
        cp $ff
        ret z
        ld b,a
        inc hl
        ld c,(hl)
        inc hl
        ld a,(hl)
        ld (df_w),a
        inc hl
        ld e,(hl)
        inc hl
        inc hl                      ; offsets are below 256
        push hl
        push bc
        ld a,RG_SYSTEM
        ld l,e
        ld h,0
        call ed_get
        pop bc
        pop hl
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        push hl
        push bc
        call fmt_value
        pop bc
        ld a,PAIR_VALUE
        call scr_pair
        ld a,(df_w)
        ld e,a
        call put_padded_right
        pop hl
        jr .sum

system_draw:                        ; the partial reserve's total
        xor a
        ld hl,4
        call ed_mirror
        ld b,9
        xor a
.add:   add a,(hl)
        inc hl
        djnz .add
        push af
        call fmt_start
        pop af
        push af
        call fmt_u8
        ld de,txt_of32
        call fmt_str
        call fmt_end
        pop af
        cp 33
        ld a,PAIR_VALUE
        jr c,.fits
        ld a,PAIR_CHG
.fits:  call scr_pair
        ld bc,12 * 256 + 72
        call scr_at
        ld de,fmt_buf
        jp scr_print

txt_of32:       db "/32",0

; ---------------------------------------------------------------------------
; The screens: fields, how many, texts, own drawing, own keys, flags (tab;
; SF_COMPACT for one listening line)
screens:
        dw fields_parts : db FIELDS_PARTS : dw txt_parts, parts_draw, 0 : db 0
        dw fields_timbre : db FIELDS_TIMBRE : dw txt_timbre, timbre_draw, timbre_hook : db 1 | SF_COMPACT
        dw fields_partial : db FIELDS_PARTIAL : dw txt_partial, partial_draw, partial_hook : db 2 | SF_COMPACT
        dw fields_rhythm : db FIELDS_RHYTHM : dw txt_rhythm, rhythm_draw, rhythm_hook : db 3 | SF_COMPACT
        dw fields_system : db FIELDS_SYSTEM : dw txt_system, system_draw, 0 : db 4
        dw fields_files : db FIELDS_FILES : dw txt_files, files_draw, 0 : db 5
        dw 0 : db 0 : dw 0, br_draw, br_hook : db 1

tabs:   db 2,"PARTS",0
        db 10,"TIMBRE",0
        db 19,"PARTIAL 1-4",0
        db 33,"RHYTHM",0
        db 42,"SYSTEM",0
        db 51,"FILES",0
        db $ff

txt_frame:
        db 21,26,C_LABEL,"LISTEN   part",0
        db 21,43,C_LABEL,"channel",0
        db 21,57,C_LABEL,"velocity 100",0
        db 23,26,C_LABEL,"SYM+O / SYM+P octave down / up",0
        db $ff


; ---------------------------------------------------------------------------
; The timbre browser: the 64 timbres of a group in four columns. Moving the
; cursor gives the part that timbre at once, so the keys play it; ENTER keeps
; it, EDIT puts back the one it had.

br_groups:
        db 1,"A  presets 1-64",0
        db 20,"B  presets 65-128",0
        db 41,"I  memory",0
        db 54,"R  rhythm",0
txt_footer_br:
        db 28,1,C_LABEL,"Cursors or Q A O P move: the part plays it   1-4 or past the edge: group",0
        db 29,1,C_LABEL,"ENTER keep it   EDIT back as it was   SYM+O / SYM+P octave",0
        db 3,67,C_LABEL,"for part",0
        db $ff

; br_open: HL = the field of a part's timbre.
br_open:
        ld a,(hl)
        sub 4
        ld (br_part),a
        call br_offset
        push hl
        ld a,RG_PARTS
        call ed_get
        and 3
        ld (br_group),a
        ld (br_orig),a
        pop hl
        inc hl
        ld a,RG_PARTS
        call ed_get
        and 63
        ld (br_index),a
        ld (br_orig + 1),a
        call ui_cur_slot            ; the parts' cursor kept for the way back
        ld a,(ui_cur)
        ld (hl),a
        ld a,SCR_BROWSER
        ld (ui_screen),a
        jp ui_set_screen

br_hook:
        call br_command
        scf
        ret

; br_offset: HL = the part's offset in the parts region (part x 16).
br_offset:
        ld a,(br_part)
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ret

br_command:
        cp CMD_UP
        jr z,.up
        cp CMD_DOWN
        jr z,.down
        cp CMD_LEFT
        jr z,.left
        cp CMD_RIGHT
        jr z,.right
        cp CMD_ENTER
        jp z,br_back
        cp CMD_SCREEN
        jp z,.cancel
        cp CMD_OCTDN
        jp z,ui_command.down
        cp CMD_OCTUP
        jp z,ui_command.up
        cp CMD_QUIT
        jr z,.quit
        sub CMD_GROUP
        ret c
        cp 4
        ret nc
        ld (br_group),a
        jr br_select
.up:    ld a,(br_index)
        and 15
        ret z
        ld hl,br_index
        dec (hl)
        jr br_select
.down:  ld a,(br_index)
        and 15
        cp 15
        ret z
        ld hl,br_index
        inc (hl)
        jr br_select
.left:  ld a,(br_index)
        sub 16
        jr nc,.set
        ld a,(br_group)             ; past the edge: the group before
        or a
        ret z
        dec a
        ld (br_group),a
        ld a,(br_index)
        add a,48
        jr .set
.right: ld a,(br_index)
        add a,16
        cp 64
        jr c,.set
        ld a,(br_group)
        cp 3
        ret z
        inc a
        ld (br_group),a
        ld a,(br_index)
        sub 48
.set:   ld (br_index),a
        jr br_select
.cancel:
        ld a,(br_orig)
        ld (br_group),a
        ld a,(br_orig + 1)
        ld (br_index),a
        call br_select
        jr br_back
.quit:  call notes_off
        ld a,ASK_QUIT
        ld (ui_ask),a
        ret

; br_select: the part gets (br_group, br_index).
br_select:
        ld a,(br_group)
        ld (uc_pair),a
        ld a,(br_index)
        ld (uc_pair + 1),a
        call br_offset
        ld a,RG_PARTS
        ld de,uc_pair
        ld bc,2
        call ed_put_block
        ret nc
        ld (ui_err),a
        ret

br_back:
        ld a,SCR_PARTS
        ld (ui_screen),a
        call ui_cur_slot
        ld a,(hl)
        ld (ui_cur),a
        jp ui_set_screen

br_draw:
        ld hl,txt_footer_br
        call scr_texts
        ld a,PAIR_VALUE
        call scr_pair
        ld bc,3 * 256 + 76
        call scr_at
        ld a,(br_part)
        add a,'1'
        call scr_putc
        ld hl,br_groups             ; the groups, the one shown lit
        ld c,0
.g:     push bc
        ld a,(br_group)
        cp c
        ld a,PAIR_LABEL
        jr nz,.gp
        ld a,PAIR_TAB
.gp:    call scr_pair
        ld c,(hl)
        inc hl
        dec c
        ld b,3
        push hl
        call scr_at
        ld a,' '
        call scr_putc
        pop de
        call scr_print
        ld a,' '
        call scr_putc
        ex de,hl
        pop bc
        inc c
        ld a,c
        cp 4
        jr c,.g
        call br_names
        xor a                       ; the 64 timbres
.k:     ld (bd_k),a
        ld c,a
        ld a,(br_index)
        cp c
        ld a,PAIR_SEL
        jr z,.kp
        ld a,(br_orig)              ; the one the part had: orange
        ld b,a
        ld a,(br_group)
        cp b
        ld a,PAIR_VALUE
        jr nz,.kp
        ld a,(br_orig + 1)
        cp c
        ld a,PAIR_VALUE
        jr nz,.kp
        ld a,PAIR_CHG
.kp:    call scr_pair
        call fmt_start
        ld a,(br_group)
        ld b,a
        ld a,(bd_k)
        ld c,a
        call fmt_timbre
        call fmt_end
        ld (bd_len),a
        ld a,(bd_k)                 ; row 4 + k mod 16, column 1 + 20 (k / 16)
        ld c,a
        and 15
        add a,4
        ld b,a
        ld a,c
        and $30
        rrca
        rrca
        ld c,a                      ; (k / 16) x 4
        add a,a
        add a,a
        add a,c                     ; x 20
        inc a
        ld c,a
        call scr_at
        ld de,fmt_buf
        call scr_print
        ld a,(bd_len)               ; spaces to 14 cells: the cursor's bar
        ld b,a
        ld a,14
        sub b
        jr c,.next
        jr z,.next
        ld b,a
.sp:    ld a,' '
        call scr_putc
        djnz .sp
.next:  ld a,(bd_k)
        inc a
        cp 64
        jr c,.k
        ret

; br_names: the names of a ROM group read first (64 reads, a few seconds the
; first time), with a message on the page shown meanwhile.
br_names:
        ld a,(br_group)
        ; fall through

; group_names: A = group (0 A, 1 B, 3 R): its ROM names read if not yet.
group_names:
        cp 2
        ret z                       ; memory: in the mirror
        ld c,0
        or a
        jr z,.first
        ld c,64
        dec a
        jr z,.first
        ld c,128
.first: ld a,c                      ; already known: its 8 bytes of bits all set
        rrca
        rrca
        rrca
        ld hl,ed_rn_bits
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld b,8
        ld a,$ff
.all:   and (hl)
        inc hl
        djnz .all
        inc a
        ret z
        push bc
        ld b,ROW_STATUS
        ld a,PAIR_BAR
        call scr_bar
        ld bc,ROW_STATUS * 256
        ld de,txt_names
        call scr_print_at
        call scr_present
        pop bc
        ld b,64
.load:  push bc
        ld a,c
        call ed_rom_name_load
        pop bc
        inc c
        djnz .load
        jp draw_status

txt_names:      db " Reading the names of this group from the Golem...",0

