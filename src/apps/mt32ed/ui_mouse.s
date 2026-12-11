; MT-32 editor: the Kempston mouse. MIT licence. Plain Z80 only.
;
; A pointer (sprite 0, shown once the mouse moves): a click selects the field
; under it, or a screen's tab, or a timbre in the browser; held on a key of
; the piano it plays it; the right button selects and does what ENTER does;
; the wheel (up: more), or dragging up and down with the left button held,
; changes the value.

MS_PORT_X       equ $fbdf       ; grows to the right
MS_PORT_Y       equ $ffdf       ; grows upwards
MS_PORT_B       equ $fadf       ; bits 0 right, 1 left, 2 middle (0 held);
                                ; bits 4-7 the wheel
MS_DRAG         equ 4           ; pixels of drag a step

ms_init:
        ld bc,$303b                 ; the arrow: pattern 0
        xor a
        out (c),a
        ld hl,ms_arrow
        ld bc,$005b                 ; 256 bytes
        otir
        NR $15,%00000011            ; sprites on, over the border too
        ld hl,160
        ld (ms_x),hl
        ld a,128
        ld (ms_y),a
        ld a,1
        ld (ms_first),a
        xor a
        ld (ms_on),a
        ld (ms_drag),a
        dec a
        ld (ms_note),a
        ; fall through

; ms_sprite: sprite 0 where the pointer is (shown once the mouse moved).
ms_sprite:
        ld bc,$303b
        xor a
        out (c),a
        ld a,(ms_x)
        out ($57),a
        ld a,(ms_y)
        out ($57),a
        ld a,(ms_x + 1)
        and 1
        out ($57),a
        ld a,(ms_on)
        rrca
        and $80                     ; visible, pattern 0
        out ($57),a
        ret

; ms_update: each frame.
ms_update:
        ld bc,MS_PORT_X
        in a,(c)
        ld e,a
        ld bc,MS_PORT_Y
        in a,(c)
        ld d,a
        ld bc,MS_PORT_B
        in a,(c)
        ld (ms_b),a
        ld a,(ms_first)             ; the first reading: only kept
        or a
        jr z,.go
        xor a
        ld (ms_first),a
        ld a,e
        ld (ms_lx),a
        ld a,d
        ld (ms_ly),a
        ld a,(ms_b)
        ld (ms_lb),a
        ret
.go:    ld a,(ms_lx)
        ld b,a
        ld a,e
        ld (ms_lx),a
        sub b
        ld (ms_dx),a
        ld a,(ms_ly)
        ld b,a
        ld a,d
        ld (ms_ly),a
        sub b
        neg                         ; down the screen: positive
        ld (ms_dy),a
        ld b,a
        ld a,(ms_dx)
        or b
        jp z,.buttons
        ld a,1
        ld (ms_on),a
        ld a,(ms_dx)                ; x: 0-319
        ld e,a
        add a,a
        sbc a,a
        ld d,a
        ld hl,(ms_x)
        add hl,de
        bit 7,h
        jr z,.xpos
        ld hl,0
.xpos:  ld de,319
        push hl
        or a
        sbc hl,de
        pop hl
        jr c,.xok
        ex de,hl
.xok:   ld (ms_x),hl
        ld a,(ms_dy)                ; y: 0-255
        ld e,a
        add a,a
        sbc a,a
        ld d,a
        ld a,(ms_y)
        ld l,a
        ld h,0
        add hl,de
        bit 7,h
        jr z,.ypos
        ld hl,0
.ypos:  ld a,h
        or a
        jr z,.yok
        ld l,255
.yok:   ld a,l
        ld (ms_y),a
        call ms_sprite
        ld a,(ms_drag)              ; dragging a value: up is more
        or a
        jr z,.buttons
        ld a,(ms_dy)
        neg
        ld b,a
        ld a,(ms_acc)
        add a,b
        ld (ms_acc),a
.drag:  ld a,(ms_acc)
        bit 7,a
        jr nz,.less
        cp MS_DRAG
        jr c,.buttons
        sub MS_DRAG
        ld (ms_acc),a
        ld a,CMD_INC
        call ms_cmd
        jr .drag
.less:  add a,MS_DRAG
        jr z,.down
        bit 7,a
        jr z,.buttons
.down:  ld (ms_acc),a
        ld a,CMD_DEC
        call ms_cmd
        jr .drag
.buttons:
        ld a,(ms_lb)
        ld (ms_old),a
        ld a,(ms_b)
        ld (ms_lb),a
        rrca                        ; the wheel: bits 4-7, a signed step
        rrca
        rrca
        rrca
        and 15
        ld b,a
        ld a,(ms_old)
        rrca
        rrca
        rrca
        rrca
        and 15
        ld c,a
        ld a,b
        sub c
        and 15
        jr z,.press
        ld (ms_w),a
        cp 8                        ; the counter grows when the wheel turns
        jr nc,.wup                  ; down: that is less
.wdown: ld a,CMD_DEC
        call ms_cmd
        ld hl,ms_w
        dec (hl)
        jr nz,.wdown
        jr .press
.wup:   ld a,CMD_INC
        call ms_cmd
        ld a,(ms_w)
        inc a
        and 15
        ld (ms_w),a
        jr nz,.wup
.press: ld a,(ms_b)                 ; left: bit 1 (0 held)
        and 2
        jr nz,.leftup
        ld a,(ms_old)
        and 2
        ret z                       ; still held
        jp ms_click
.leftup:
        xor a
        ld (ms_drag),a
        dec a                       ; a piano key let go
        ld (ms_note),a
        ld a,(ms_b)                 ; right: bit 0, pressed now
        and 1
        ret nz
        ld a,(ms_old)
        and 1
        ret z
        call ms_click
        xor a
        ld (ms_drag),a
        ld a,(ms_hit)
        or a
        ret z
        ld a,CMD_ENTER
        ; fall through

; ms_cmd: A = a command, as from the keyboard (not while typing or asking).
ms_cmd: ld b,a
        ld a,(ui_ask)
        or a
        ret nz
        ld a,(tx_on)
        or a
        ret nz
        ld a,b
        jp ui_command

; ms_click: the left button pressed: what is under the pointer.
ms_click:
        xor a
        ld (ms_hit),a
        ld a,(ui_ask)
        or a
        ret nz
        ld a,(tx_on)
        or a
        ret nz
        ld a,(ms_on)
        or a
        ret z
        ld hl,(ms_x)                ; the cell: 4 x 8 pixels
        srl h
        rr l
        srl h
        rr l
        ld a,l
        dec a                       ; the margin (SCR_X0)
        ld (ms_col),a
        ld a,(ms_y)
        rrca
        rrca
        rrca
        and 31
        ld (ms_row),a
        cp 1
        jp z,ms_tab
        call ms_piano
        ret nc
        ld a,(ui_screen)
        cp SCR_BROWSER
        jp z,ms_browser
        ld a,(ui_nfields)
        or a
        ret z
        ld b,a
        ld c,0
.f:     push bc
        ld a,c
        call field_ptr
        ld a,(ms_row)
        cp (hl)
        jr nz,.no
        inc hl
        ld a,(ms_col)
        sub (hl)
        jr c,.no
        inc hl
        cp (hl)
        jr nc,.no
        pop bc
        ld a,c
        ld (ui_cur),a
        ld a,1
        ld (ms_hit),a
        ld (ms_drag),a
        ld (ui_dirty),a
        xor a
        ld (ms_acc),a
        ld (ui_err),a
        ld (ui_msg),a
        jp ui_follow
.no:    pop bc
        inc c
        djnz .f
        ret

; ms_piano: on a key of the piano (full frame: rows 21-23, columns 1-21):
; it plays while the button is held (NC); carry: not on the piano.
ms_piano:
        ld a,(ui_flags)
        and SF_COMPACT
        scf
        ret nz
        ld a,(ms_row)
        sub 21
        ret c                       ; above the piano: not ours
        cp 3
        ccf
        ret c
        ld b,a                      ; row 0-2
        ld a,(ms_col)
        dec a
        cp 21
        ccf
        ret c
        ld c,a                      ; cell 0-20
        ld a,b                      ; piano_map + (row x 21 + cell) x 2
        add a,a
        add a,a
        ld e,a
        add a,a
        add a,a
        add a,e
        add a,b                     ; row x 21
        add a,c
        ld l,a
        ld h,0
        add hl,hl
        ld de,piano_map
        add hl,de
        ld a,(hl)
        ld (ms_note),a
        or a                        ; NC
        ret

; ms_tab: a click on row 1: the screen whose tab it is.
ms_tab: ld hl,tabs
        ld c,0
.t:     ld a,(hl)
        cp $ff
        ret z
        ld d,a                      ; its column, from one before
        dec d
        inc hl
        ld e,2                      ; its width, with a space each side
.len:   ld a,(hl)
        inc hl
        or a
        jr z,.got
        inc e
        jr .len
.got:   ld a,(ms_col)
        sub d
        jr c,.next
        cp e
        jr c,.found
.next:  inc c
        jr .t
.found: ld a,(ui_screen)
        cp SCR_BROWSER
        jr nz,.leave
        push bc
        call br_back                ; the browser: its choice kept
        pop bc
.leave: push bc
        call ui_cur_slot
        ld a,(ui_cur)
        ld (hl),a
        pop bc
        ld a,c
        ld (ui_screen),a
        call ui_cur_slot
        ld a,(hl)
        ld (ui_cur),a
        ld a,1
        ld (ui_dirty),a
        ld (ms_hit),a
        jp ui_set_screen

; ms_browser: a timbre (rows 4-19, four columns of 20) or a group (row 3).
ms_browser:
        ld a,1
        ld (ui_dirty),a
        ld a,(ms_row)
        cp 3
        jr z,.group
        sub 4
        ret c
        cp 16
        ret nc
        ld b,a
        ld a,(ms_col)
        dec a
        ld c,0
.col:   cp 20
        jr c,.in
        sub 20
        inc c
        jr .col
.in:    cp 14
        ret nc
        ld a,c
        cp 4
        ret nc
        add a,a
        add a,a
        add a,a
        add a,a
        add a,b
        ld (br_index),a
        ld a,1
        ld (ms_hit),a
        jp br_select
.group: ld a,(ms_col)
        ld c,0
        cp 19
        jr c,.g
        inc c
        cp 40
        jr c,.g
        inc c
        cp 53
        jr c,.g
        inc c
.g:     ld a,c
        ld (br_group),a
        jp br_select

ms_arrow:
        db $00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$FF,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$FF,$FF,$FF,$00,$00,$00,$00,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$FF,$00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$FF,$00,$E3,$00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$00,$E3,$E3,$00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $00,$E3,$E3,$E3,$E3,$00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $E3,$E3,$E3,$E3,$E3,$00,$FF,$FF,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3
        db $E3,$E3,$E3,$E3,$E3,$E3,$00,$00,$E3,$E3,$E3,$E3,$E3,$E3,$E3,$E3

ms_x:           dw 0            ; the pointer, in sprite pixels (320 x 256)
ms_y:           db 0
ms_on:          db 0            ; 1 once the mouse has moved
ms_first:       db 0
ms_lx:          db 0            ; the ports last time
ms_ly:          db 0
ms_lb:          db 0
ms_b:           db 0
ms_old:         db 0
ms_dx:          db 0
ms_dy:          db 0
ms_w:           db 0
ms_drag:        db 0            ; 1: the left button went down on a field
ms_acc:         db 0
ms_hit:         db 0
ms_note:        db $ff          ; the piano's key the left button holds
ms_col:         db 0
ms_row:         db 0
