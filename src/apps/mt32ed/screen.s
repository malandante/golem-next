; MT-32 editor: the screen, an 80 x 32 tilemap in text mode (one bit per
; pixel, two colours per cell from the attribute) in bank 5. MIT licence.
;
; Everything is drawn in a copy of the tilemap (SCR_BUFFER, after the
; program) and shown with scr_present, a 5K copy right after a frame starts:
; the screen never shows a half-drawn page.
;
; Plain Z80 only (the tests run it in a Z80 simulator): NextRegs through
; ports $243B/$253B, never the NEXTREG instruction.

TILES           equ $4000       ; 128 tiles x 8 bytes
TILEMAP         equ $4400       ; 80 x 32 x 2: tile, attribute ($4400-$57FF)
SCR_W           equ 80
SCR_H           equ 32
SCR_X0          equ 1           ; scr_at's columns start one cell in: the
                                ; left edge is the first a TV cuts

; Colour pairs (background, ink); a cell's attribute is pair x 2. In strings,
; a byte 1-15 switches to pair (byte - 1).
PAIR_NORM       equ 0           ; text
PAIR_LABEL      equ 1           ; labels and help
PAIR_VALUE      equ 2           ; values
PAIR_SEL        equ 3           ; the field under the cursor
PAIR_CHG        equ 4           ; changed since loading
PAIR_BAR        equ 5           ; title and status bars
PAIR_TAB        equ 6           ; the screen being shown
PAIR_HEAD       equ 7           ; group headings
PAIR_SELCHG     equ 8           ; under the cursor and changed
PAIR_KEYW       equ 9           ; the piano
PAIR_KEYB       equ 10
PAIR_KEYLIT     equ 11
C_NORM          equ PAIR_NORM + 1
C_LABEL         equ PAIR_LABEL + 1
C_VALUE         equ PAIR_VALUE + 1
C_SEL           equ PAIR_SEL + 1
C_CHG           equ PAIR_CHG + 1
C_BAR           equ PAIR_BAR + 1
C_TAB           equ PAIR_TAB + 1
C_HEAD          equ PAIR_HEAD + 1

T_HLINE         equ 16          ; tiles of our own (the ROM font is 32-127)
T_BLOCK         equ 17
T_SEP           equ 18          ; the line between two white keys
T_BLACK         equ 19          ; 19-28: S D G H J split over two cells

        MACRO NR reg, val
        ld bc,$243b
        ld a,reg
        out (c),a
        inc b
        ld a,val
        out (c),a
        ENDM

        ; 9-bit colour, Next palette format: RRRGGGBB, then the low blue bit
        MACRO COL r, g, b
        db ((r << 6) | (g << 3) | b) >> 1, ((r << 6) | (g << 3) | b) & 1
        ENDM

scr_palette:                    ; pairs: background, ink
        COL 0,0,2 : COL 5,5,5   ; NORM   navy, grey
        COL 0,0,2 : COL 3,4,5   ; LABEL  navy, light blue
        COL 0,0,2 : COL 7,7,7   ; VALUE  navy, white
        COL 7,6,0 : COL 0,0,0   ; SEL    yellow, black
        COL 0,0,2 : COL 7,4,2   ; CHG    navy, orange
        COL 1,2,5 : COL 7,7,7   ; BAR    blue, white
        COL 5,5,5 : COL 0,0,2   ; TAB    grey, navy
        COL 0,0,2 : COL 2,6,7   ; HEAD   navy, cyan
        COL 7,4,2 : COL 0,0,0   ; SELCHG orange, black
        COL 7,7,7 : COL 0,0,0   ; KEYW   a white key: white, black
        COL 0,0,0 : COL 7,7,7   ; KEYB   a black key: black, white
        COL 7,6,0 : COL 0,0,0   ; KEYLIT a key held: yellow, black
SCR_PALETTE_SIZE equ ($ - scr_palette) / 2

scr_own_tiles:
        db 0,0,0,$ff,0,0,0,0                    ; T_HLINE
        db $ff,$ff,$ff,$ff,$ff,$ff,$ff,$ff      ; T_BLOCK
        db 1,1,1,1,1,1,1,1                      ; T_SEP
scr_black_letters: db "SDGHJ"

; scr_init: font, palette and the tilemap on (80 x 32, text mode), the ULA off.
scr_init:
        ld hl,TILES                 ; tiles 0-31 empty, then the ROM's font
        ld de,TILES + 1
        ld bc,32 * 8 - 1
        ld (hl),0
        ldir
        ld hl,$3d00
        ld de,TILES + 32 * 8
        ld bc,96 * 8
        ldir
        ld hl,scr_own_tiles
        ld de,TILES + T_HLINE * 8
        ld bc,3 * 8
        ldir
        ld hl,scr_black_letters     ; the black keys' letters, each across
        ld de,TILES + T_BLACK * 8   ; two tiles: shifted 4 pixels right
        ld b,5
.letter:
        push bc
        push hl
        ld l,(hl)
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld bc,$3d00 - 32 * 8
        add hl,bc                   ; the ROM's glyph
        ld b,8
.left:  ld a,(hl)                   ; left half: the glyph >> 4
        rrca
        rrca
        rrca
        rrca
        and $0f
        ld (de),a
        inc hl
        inc de
        djnz .left
        ld bc,-8
        add hl,bc
        ld b,8
.right: ld a,(hl)                   ; right half: the glyph << 4
        rlca
        rlca
        rlca
        rlca
        and $f0
        ld (de),a
        inc hl
        inc de
        djnz .right
        pop hl
        inc hl
        pop bc
        djnz .letter
        NR $43,%00110000            ; tilemap first palette, auto-increment
        NR $40,0
        ld hl,scr_palette
        ld d,SCR_PALETTE_SIZE
.pal:   ld bc,$243b
        ld a,$44
        out (c),a
        inc b
        ld a,(hl)
        inc hl
        out (c),a
        ld a,(hl)
        inc hl
        out (c),a
        dec d
        jr nz,.pal
        NR $4a,%00000001            ; fallback colour: navy
        NR $4c,$0f                  ; tilemap transparency index: never a pixel
        NR $6e,high (TILEMAP - $4000)
        NR $6f,high (TILES - $4000)
        NR $6c,0
        NR $1c,%00001000            ; tilemap clip window: the whole screen
        NR $1b,0
        NR $1b,159
        NR $1b,0
        NR $1b,255
        NR $30,0                    ; no scroll
        NR $2f,0
        NR $31,0
        call scr_clear
        call scr_present
        NR $6b,%11001000            ; on, 80 x 32, text mode
        NR $68,%10000000            ; ULA off
        ret

; scr_clear: the whole page spaces in PAIR_NORM.
scr_clear:
        ld hl,SCR_BUFFER
        ld (hl),' '
        inc hl
        ld (hl),PAIR_NORM * 2
        dec hl
        ld de,SCR_BUFFER + 2
        ld bc,SCR_W * SCR_H * 2 - 2
        ldir
        ret

; scr_present: the page drawn shown (best called just after a HALT).
scr_present:
        ld hl,SCR_BUFFER
        ld de,TILEMAP
        ld bc,SCR_W * SCR_H * 2
        ldir
        ret

; scr_at: B = row, C = column -> HL = the cell. Keeps BC.
scr_at:
        push af
        inc c                       ; SCR_X0: a column of margin on the left
        call scr_at_raw
        push de
        push hl
        ld a,78                     ; what is printed from here stops at
        sub c                       ; column 78: two columns free on the right
        ld e,a
        add a,a
        sbc a,a
        ld d,a
        ex de,hl
        add hl,hl
        pop de
        add hl,de
        ld (scr_limit),hl
        ex de,hl
        pop de
        dec c
        pop af
        ret

; scr_at_raw: as scr_at, without the margin (whole rows).
scr_at_raw:
        push de
        ld l,b
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl                   ; x 16
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl                   ; x 64
        add hl,de                   ; x 80
        ld e,c
        ld d,0
        add hl,de
        add hl,hl
        ld de,SCR_BUFFER
        add hl,de
        pop de
        ret

; scr_pair: A = colour pair for what follows.
scr_pair:
        add a,a
        ld (scr_attr),a
        ret

; scr_putc: A = character at HL, in the current pair; HL moves on. Keeps BC, DE.
scr_putc:
        ld (hl),a
        inc hl
        ld a,(scr_attr)
        ld (hl),a
        inc hl
        ret

; scr_print: DE = string (0 ends; 1-15 change the pair) at HL. Keeps BC.
scr_print:
        ld a,(de)
        inc de
        or a
        ret z
        cp 16
        jr nc,.char
        dec a
        call scr_pair
        jr scr_print
.char:  push de                     ; past the row's limit: not drawn
        ld de,(scr_limit)
        push hl
        or a
        sbc hl,de
        pop hl
        pop de
        jr nc,scr_print
        call scr_putc
        jr scr_print

; scr_print_at: B = row, C = column, DE = string.
scr_print_at:
        call scr_at
        jr scr_print

; scr_texts: HL = list of (row, column, string), ended by row $FF.
scr_texts:
        ld a,(hl)
        cp $ff
        ret z
        ld b,a
        inc hl
        ld c,(hl)
        inc hl
        ex de,hl
        call scr_print_at
        ex de,hl
        jr scr_texts

; scr_fill: B = row, C = column, E = cells, A = character, in the current pair.
scr_fill:
        call scr_at
        ld d,a
.f:     ld a,d
        call scr_putc
        dec e
        jr nz,.f
        ret

; scr_bar: B = row, all of it spaces in A = pair.
scr_bar:
        call scr_pair
        ld a,' '
scr_row_fill:                       ; B = row, A = tile across the whole row
        ld c,0
        push af
        call scr_at_raw
        pop af
        ld e,SCR_W
        ld d,a
.f:     ld a,d
        call scr_putc
        dec e
        jr nz,.f
        ret

; scr_hline: B = row, a line across in PAIR_LABEL.
scr_hline:
        ld a,PAIR_LABEL
        call scr_pair
        ld a,T_HLINE
        jr scr_row_fill

; scr_clear_rows: B = first row, E = rows: spaces in PAIR_NORM.
scr_clear_rows:
        push de
        push bc
        ld a,PAIR_NORM
        call scr_bar
        pop bc
        pop de
        inc b
        dec e
        jr nz,scr_clear_rows
        ret

scr_attr:       db 0
scr_limit:      dw 0            ; scr_print draws nothing from here (set by scr_at)
