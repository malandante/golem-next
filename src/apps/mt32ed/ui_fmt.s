; MT-32 editor: values written as Roland's sheets show them. MIT licence.
; Plain Z80 only. Included by main.s.

; ---------------------------------------------------------------------------
; Formatting into fmt_buf

fmt_start:
        ld hl,fmt_buf
        ld (fmt_ptr),hl
        ret

; fmt_end: fmt_buf ended with 0, A = its length.
fmt_end:
        ld hl,(fmt_ptr)
        ld (hl),0
        ; fall through
fmt_length:
        ld hl,fmt_buf
        ld b,0
.l:     ld a,(hl)
        or a
        jr z,.n
        cp 16                       ; colour codes take no cell
        jr c,.c
        inc b
.c:     inc hl
        jr .l
.n:     ld a,b
        ret

; fmt_char: A added. Keeps BC, DE, HL.
fmt_char:
        push hl
        ld hl,(fmt_ptr)
        ld (hl),a
        inc hl
        ld (fmt_ptr),hl
        pop hl
        ret

; fmt_str: DE = string added (without its 0). Keeps BC.
fmt_str:
        ld a,(de)
        or a
        ret z
        call fmt_char
        inc de
        jr fmt_str

fmt_u8: ld l,a
        ld h,0
        ; fall through

; fmt_u16: HL in decimal.
fmt_u16:
        ld c,0
.d:     push bc
        call div10
        pop bc
        push af
        inc c
        ld a,h
        or l
        jr nz,.d
.o:     pop af
        add a,'0'
        call fmt_char
        dec c
        jr nz,.o
        ret

; fmt_2d: A (0-99) in two digits.
fmt_2d: ld l,a
        ld h,0
        call div10
        push af
        ld a,l
        add a,'0'
        call fmt_char
        pop af
        add a,'0'
        jp fmt_char

; fmt_hex: A in two hexadecimal digits.
fmt_hex:
        push af
        rrca
        rrca
        rrca
        rrca
        call .digit
        pop af
.digit: and 15
        add a,'0'
        cp '9' + 1
        jr c,.d
        add a,'A' - '9' - 1
.d:     jp fmt_char

; div10: HL = HL / 10, A = the remainder.
div10:  ld b,16
        xor a
.l:     add hl,hl
        rla
        cp 10
        jr c,.n
        sub 10
        inc l
.n:     djnz .l
        ret

; fmt_value: A = value, DE = parameter -> fmt_buf (started over), A = length.
fmt_value:
        push af
        push de
        call fmt_start
        pop de
        pop af
        call fmt_value_append
        jp fmt_end

; fmt_value_append: A = value, DE = parameter, as Roland's sheets show it.
fmt_value_append:
        ld (fv_v),a
        ld hl,P_KIND
        add hl,de
        ld a,(hl)
        inc hl
        ld c,(hl)                   ; argument
        cp K_RTIMBRE + 1
        jr c,.kind
        xor a
.kind:  add a,a
        ld hl,fv_jumps
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        ld a,(fv_v)
        jp (hl)

fv_jumps:
        dw fv_num, fv_one, fv_list, fv_note, fv_bias, fv_pan, fv_chan
        dw fv_tune, fmt_u8, fmt_u8, fv_mute, fv_struct, fv_rtimbre

fv_num: ld b,a
        ld a,c
        or a
        ld a,b
        jp z,fmt_u8
        sub c
        jr c,.neg
        push af
        ld a,'+'
        call fmt_char
        pop af
        jp fmt_u8
.neg:   neg
        push af
        ld a,'-'
        call fmt_char
        pop af
        jp fmt_u8

fv_one: inc a
        jp fmt_u8

fv_list:                            ; list C, entry A, without trailing spaces
        ld b,a
        ld a,c
        add a,a
        ld hl,ls_table
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        ld c,(hl)                   ; width
        inc hl
        ld a,b
        cp (hl)                     ; beyond the list: the number
        inc hl
        jp nc,fmt_u8
        or a
        jr z,.at
        ld de,0
        ld e,c
.mul:   add hl,de
        djnz .mul
.at:    ld b,c
.copy:  ld a,(hl)
        inc hl
        call fmt_char
        djnz .copy
        ; fall through
fmt_trim:                           ; trailing spaces taken off
        ld hl,(fmt_ptr)
.t:     dec hl
        ld a,(hl)
        cp ' '
        jr nz,.done
        ld de,fmt_buf
        push hl
        or a
        sbc hl,de
        pop hl
        jr nz,.t
        dec hl
.done:  inc hl
        ld (fmt_ptr),hl
        ret

fv_note:                            ; C1 = 0
        ld l,a
        ld h,0
        ld c,0
.oct:   ld a,l
        sub 12
        jr c,.name
        ld l,a
        inc c
        jr .oct
.name:  push bc
        ld a,l
        call fmt_note_name
        pop bc
        ld a,c
        inc a
        jp fmt_u8

fv_bias:                            ; < or >, then a note from A1
        push af
        cp 64
        ld a,'<'
        jr c,.lt
        ld a,'>'
.lt:    call fmt_char
        pop af
        and 63
        add a,33
        ld l,a
        ld c,-1
.oct:   ld a,l
        sub 12
        jr c,.name
        ld l,a
        inc c
        jr .oct
.name:  push bc
        ld a,l
        call fmt_note_name
        pop bc
        ld a,c
        jp fmt_u8

; fmt_note_name: A = 0-11.
fmt_note_name:
        add a,a
        ld hl,note_names
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        call fmt_char
        inc hl
        ld a,(hl)
        cp ' '
        ret z
        jp fmt_char

fv_pan: cp 7
        jr z,.centre
        jr c,.right
        sub 7
        push af
        ld a,'L'
        jr .side
.right: ld b,a
        ld a,7
        sub b
        push af
        ld a,'R'
.side:  call fmt_char
        pop af
        jp fmt_u8
.centre:
        ld a,'0'
        jp fmt_char

fv_chan:
        cp 16
        jp nz,fv_one
        ld de,txt_off
        jp fmt_str

fv_tune:
        ld l,a
        ld h,0
        add hl,hl
        ld de,tune_tenths
        add hl,de
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        call div10
        push af
        call fmt_u16
        ld a,'.'
        call fmt_char
        pop af
        add a,'0'
        jp fmt_char

fv_mute:                            ; "12--": the partials on
        ld c,a
        ld b,'1'
.m:     rr c
        ld a,b
        jr c,.on
        ld a,'-'
.on:    call fmt_char
        inc b
        ld a,b
        cp '5'
        jr c,.m
        ret

fv_struct:
        cp 13
        jp nc,fmt_u8                ; not a structure: the number
        ld l,a
        ld h,0
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl
        add hl,hl
        or a
        sbc hl,de                   ; x 7
        ld de,ls_struct
        add hl,de
        ld b,7
.c:     ld a,(hl)
        inc hl
        call fmt_char
        djnz .c
        jp fmt_trim

fv_rtimbre:
        cp 64
        jr nc,.rom
        push af
        ld a,'I'
        call fmt_char
        pop af
        inc a
        jp fmt_2d
.rom:   sub 63
        push af
        ld a,'R'
        call fmt_char
        pop af
        jp fmt_2d

; fmt_timbre: B = group, C = number: "A49 Str Sect 1".
fmt_timbre:
        ld a,b
        ld hl,txt_groups
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        call fmt_char
        ld a,c
        inc a
        push bc
        call fmt_2d
        ld a,' '
        call fmt_char
        pop bc
        ld a,b
        call ed_name                ; HL = 10 characters
        ; fall through

; fmt_name10: HL = a timbre's name (10 characters), without trailing spaces;
; what is not printable shown as a space.
fmt_name10:
        ld b,10
.c:     ld a,(hl)
        inc hl
        cp ' '
        jr c,.dot
        cp 127
        jr c,.ok
.dot:   ld a,' '
.ok:    call fmt_char
        djnz .c
        jp fmt_trim

txt_groups:     db "ABIR"

; fmt_rtimbre: A = a rhythm key's timbre: "R01 name" or "I05 name".
fmt_rtimbre:
        push af
        call fv_rtimbre
        ld a,' '
        call fmt_char
        pop af
        ld c,a
        ld b,2                      ; 0-63 memory timbres
        cp 64
        jr c,.name
        sub 64                      ; then the ROM's rhythm timbres
        ld c,a
        ld b,3
.name:  ld a,b
        call ed_name
        jr fmt_name10

; fmt_note_key: A = MIDI key (C4 = 60): "C4   60".
fmt_note_key:
        ld (fv_v),a
        ld l,a
        ld h,0
        ld c,-1
.oct:   ld a,l
        sub 12
        jr c,.name
        ld l,a
        inc c
        jr .oct
.name:  push bc
        ld a,l
        call fmt_note_name
        pop bc
        ld a,c
        call fmt_u8
        ld hl,(fmt_ptr)             ; the number from column 5
        ld de,fmt_buf
        or a
        sbc hl,de
        ld a,5
        sub l
        jr c,.num
        jr z,.num
        ld b,a
.sp:    ld a,' '
        call fmt_char
        djnz .sp
.num:   ld a,(fv_v)
        cp 100
        jr nc,.n
        ld a,' '
        call fmt_char
.n:     ld a,(fv_v)
        jp fmt_u8

