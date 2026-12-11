; MT-32 editor: screens, fields, keyboard and the listening keys
; (docs/mt32-editor.md). MIT licence. Plain Z80 only.
;
; A screen is data (ui_screens.s): static texts, a table of fields (row,
; column, width, flags, region, offset, parameter), a routine that draws what
; is its own and one that takes its own keys. The parameter comes from
; params.s, so a field knows its range, how to show its value and its label.
; A field's region can be one of the engine's or one resolved here (RGX_*):
; the timbre being edited, its partial, the rhythm keys shown, the ROM set,
; the editor's own variables. A change redraws the whole page off screen.

; Field
F_ROW           equ 0
F_COL           equ 1
F_W             equ 2
F_FLAGS         equ 3
F_RG            equ 4
F_OFF           equ 5
F_PARAM         equ 7
F_SIZE          equ 9
FL_RIGHT        equ 1           ; numbers: aligned on the right

        MACRO FIELD row, col, width, flags, rg, off, param
        db row, col, width, flags, rg
        dw off, param
        ENDM

RGX_ROMSET      equ $80         ; the Golem's ROM set (ed_romset)
RGX_TIMBRE      equ $81         ; in the timbre being edited (te_*)
RGX_PARTIAL     equ $82         ; in its partial being edited
RGX_RHYTHM      equ $83         ; in the rhythm keys shown (from rh_top)
RGX_VAR         equ $84         ; the editor's variables (ui_vars)

K_FNAME         equ K_RTIMBRE + 1   ; the file name (ui_fname)
K_BUTTON        equ K_RTIMBRE + 2   ; ENTER does it (argument: which)

; Commands from the keyboard
CMD_UP          equ 1
CMD_DOWN        equ 2
CMD_LEFT        equ 3
CMD_RIGHT       equ 4
CMD_INC         equ 5
CMD_DEC         equ 6
CMD_INC10       equ 7
CMD_DEC10       equ 8
CMD_SCREEN      equ 9           ; from here on, no repeat
CMD_ENTER       equ 10
CMD_OCTDN       equ 11
CMD_OCTUP       equ 12
CMD_QUIT        equ 13
CMD_GROUP       equ 14          ; 14-17: the keys 1-4
CMD_COPY        equ 18          ; SYM+C
CMD_PCOPY       equ 19          ; 19-22: SYM+1-4
CMD_PSWAP       equ 23          ; SYM+X

ASK_QUIT        equ 1
ASK_ROM         equ 2
ASK_OVER        equ 3
ASK_SWAP        equ 4           ; which partial to swap with: 1-4

; The editor's own errors (the engine's are $40 on)
ERR_RO          equ $50         ; a ROM preset: look, do not touch
ERR_NOFREE      equ $51         ; no memory timbre free to copy to
ERR_MEMORY      equ $52         ; a memory timbre already
ERR_NONAME      equ $53         ; no file name
ERR_VALUE       equ $54         ; typed a value the field does not have

SCR_PARTS       equ 0
SCR_TIMBRE      equ 1
SCR_PARTIAL     equ 2
SCR_RHYTHM      equ 3
SCR_SYSTEM      equ 4
SCR_FILES       equ 5
SCREENS         equ 6           ; the ones EDIT goes through
SCR_BROWSER     equ 6           ; the timbre browser (ENTER on a part's timbre)

; Screen: fields, how many, texts, its drawing, its keys, flags
S_SIZE          equ 10
SF_TAB          equ $0f         ; the tab it lights
SF_COMPACT      equ $80         ; one listening line instead of the keyboard

ROW_HELP        equ 14          ; the help line: full and compact frames
ROW_HELP_C      equ 27
ROW_LISTEN      equ 20
ROW_FOOTER      equ 27
ROW_LINE_C      equ 26
ROW_LISTEN_C    equ 29
ROW_STATUS      equ 31

; The timbre of a part: group at the offset, number after it
pd_timbre:      db $00,255,255,K_TIMBRE,0
                dw pl_timbre
pl_timbre:      db "Timbre",0
; The ROM set: not in the MT-32's memory but the Golem's setting
pd_romset:      db $00,2,2,K_LIST,LS_ROMSET
                dw pl_romset
pl_romset:      db "ROM set",0

; ---------------------------------------------------------------------------
; Start

ui_start:
        xor a
        ld hl,ui_zero               ; the editor's state from nothing
        ld de,ui_zero + 1
        ld bc,ui_zero_end - ui_zero - 1
        ld (hl),a
        ldir
        ld a,4
        ld (ui_octave),a
        ld a,11                     ; the rhythm keys from 35 (MT-32's first)
        ld (rh_top),a
        call ui_set_screen
        ld a,1
        ld (ui_dirty),a
        ; fall through

ui_loop:
        ei
        halt
        ld a,(ui_present)           ; the page drawn last time, shown now
        or a
        jr z,.keys
        xor a
        ld (ui_present),a
        call scr_present
.keys:  call kb_scan
        call ms_update
        call mk_update
        ld a,(ui_ask)
        or a
        jr nz,.ask
        ld a,(tx_on)
        or a
        jr nz,.typing
        call notes_update
        call kb_command
        or a
        call nz,ui_command
.draw:  ld a,(ui_dirty)
        or a
        jr z,.listen
        xor a
        ld (ui_dirty),a
        ld (ui_keys),a
        call ui_draw
.shown: ld a,1
        ld (ui_present),a
        jr ui_loop
.listen:
        ld a,(ui_keys)              ; a note: only the listening keys
        or a
        jr z,ui_loop
        xor a
        ld (ui_keys),a
        call ui_draw_listen
        jr .shown
.typing:
        call kb_type
        or a
        call nz,tx_key
        jr .draw
.ask:   ld a,(ui_ask)
        cp ASK_SWAP
        jr z,.swap
        ld a,(kb_rows + 5)          ; Y
        and $10
        jr nz,.yes
        ld a,(kb_rows + 7)          ; N
        and $08
        jr z,.draw
.done:  xor a
        ld (ui_ask),a
        inc a
        ld (ui_dirty),a
        jr .draw
.yes:   ld a,(ui_ask)
        cp ASK_QUIT
        jp z,app_quit
        cp ASK_OVER
        jr z,.over
        call ui_rom_change
        jr .done
.over:  call fi_save_now
        jr .done
.swap:  ld a,(kb_rows)              ; CAPS SHIFT (EDIT, BREAK) or N: no
        and $01
        jr nz,.done
        ld a,(kb_rows + 7)
        and $08
        jr nz,.done
        ld a,(kb_rows + 3)          ; 1-4
        and $0f
        jp z,.draw
        ld b,-1
.bit:   inc b
        rra
        jr nc,.bit
        ld a,b
        call pa_swap
        call kb_decode              ; the digit still held is not a command
        ld (kb_last),a
        jr .done

ui_command:
        ld b,a
        xor a
        ld (ui_err),a               ; a key clears the last error and message
        ld (ui_msg),a
        inc a
        ld (ui_dirty),a
        ld a,b
        ld (uc_cmd),a
        ld hl,(ui_hook)             ; the screen's own keys first
        ld a,h
        or l
        jr z,.generic
        ld a,b
        call .hook
        ret c                       ; taken
.generic:
        ld a,(uc_cmd)
        cp CMD_ENTER
        jp z,ui_enter
        cp CMD_UP
        jp z,nav_up
        cp CMD_DOWN
        jp z,nav_down
        cp CMD_LEFT
        jp z,nav_left
        cp CMD_RIGHT
        jp z,nav_right
        cp CMD_INC
        ld c,1
        jp z,ui_change
        cp CMD_DEC
        ld c,-1
        jp z,ui_change
        cp CMD_INC10
        ld c,10
        jp z,ui_change
        cp CMD_DEC10
        ld c,-10
        jp z,ui_change
        cp CMD_SCREEN
        jr z,.screen
        cp CMD_OCTDN
        jr z,.down
        cp CMD_OCTUP
        jr z,.up
        cp CMD_COPY
        jp z,te_copy
        cp CMD_QUIT
        ret nz
        call notes_off
        ld a,ASK_QUIT
        ld (ui_ask),a
        ret
.hook:  jp (hl)
.screen:
        call ui_cur_slot            ; keep the cursor of the one we leave
        ld a,(ui_cur)
        ld (hl),a
        ld a,(ui_screen)
        inc a
        cp SCREENS
        jr c,.set
        xor a
.set:   ld (ui_screen),a
        call ui_cur_slot
        ld a,(hl)
        ld (ui_cur),a
        jp ui_set_screen
.down:  ld a,(ui_octave)
        or a
        ret z
        call notes_off
        ld hl,ui_octave
        dec (hl)
        ret
.up:    ld a,(ui_octave)
        cp 9
        ret nc
        call notes_off
        ld hl,ui_octave
        inc (hl)
        ret

; ui_cur_slot: HL = where the screen shown keeps its cursor.
ui_cur_slot:
        ld a,(ui_screen)
        ld hl,ui_curs
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ret

; ui_enter: ENTER on the field: by its kind.
ui_enter:
        ld a,(ui_nfields)
        or a
        ret z
        ld a,(ui_cur)
        call field_ptr
        push hl
        call field_kind
        pop hl
        cp K_TIMBRE
        jp z,br_open
        cp K_NAME
        jp z,tx_begin
        cp K_FNAME
        jp z,tx_begin
        cp K_BUTTON
        jp nz,tx_begin              ; a value: typed as it is shown
        ld a,c
        jp fi_button

; field_kind: HL = field -> A = its parameter's kind, C = its argument, DE =
; the parameter.
field_kind:
        ld de,F_PARAM
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,P_KIND
        add hl,de
        ld a,(hl)
        inc hl
        ld c,(hl)
        ret

; ui_set_screen: (ui_screen) -> its fields, texts, drawing, keys and flags.
ui_set_screen:
        ld a,(ui_screen)
        ld l,a
        ld h,0
        add hl,hl
        ld b,h
        ld c,l
        add hl,hl
        add hl,hl
        add hl,bc                   ; x 10
        ld de,screens
        add hl,de
        ld de,ui_fields
        ld bc,S_SIZE
        ldir
        ld a,(ui_nfields)           ; the cursor inside the table
        ld b,a
        ld a,(ui_cur)
        cp b
        jr c,.ok
        xor a
        ld (ui_cur),a
.ok:    jp ui_follow

; ui_follow: the part being listened to follows the screen and the cursor.
ui_follow:
        ld a,(ui_screen)
        cp SCR_PARTS
        jr z,.parts
        cp SCR_SYSTEM
        jr z,.system
        cp SCR_RHYTHM
        jr z,.rhythm
        cp SCR_TIMBRE
        jr z,.timbre
        cp SCR_PARTIAL
        ret nz
.timbre:
        ld a,(ui_part)              ; the rhythm part has no timbre: part 1
        cp 8
        ret c
        xor a
        jr .set
.rhythm:
        ld a,3                      ; the rhythm timbres' names, once
        call group_names
        ld a,8
        jr .set
.parts: ld a,(ui_cur)
        call field_ptr
        ld a,(hl)                   ; rows 4-12
        sub 4
        jr .set
.system:
        ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        cp 11
        ret c
        inc hl
        ld a,(hl)                   ; columns 22 + 5n
        sub 22
        ld b,-1
.div:   inc b
        sub 5
        jr nc,.div
        ld a,b
.set:   cp 9
        ret nc
        ld b,a
        ld a,(ui_part)
        cp b
        ret z
        call notes_off
        ld a,b
        ld (ui_part),a
        ret

; ---------------------------------------------------------------------------
; Where a field's value is

; te_update: the timbre the timbre screens edit: the part listened to's memory
; timbre (te_ro 0), or, when it plays a ROM preset, its temporary timbre
; (te_ro 1: shown, not changed; SYM+C copies it to memory).
te_update:
        ld a,(ui_part)
        cp 8
        jr c,.p
        xor a
.p:     ld (te_part),a
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld a,RG_PARTS
        call ed_mirror
        ld a,(hl)
        and 3
        ld (te_group),a
        inc hl
        ld a,(hl)
        and 63
        ld (te_num),a
        ld a,(te_group)
        cp 2
        jr nz,.rom
        ld a,(te_num)
        ld c,a
        call ed_timbre_at
        ld (te_rg),a
        ld (te_base),hl
        xor a
        ld (te_ro),a
        ret
.rom:   ld a,(te_part)
        call ed_ttemp_off
        ld (te_base),hl
        ld a,RG_TTEMP
        ld (te_rg),a
        ld a,1
        ld (te_ro),a
        ret

; te_get: L = offset in the timbre -> A = its value.
te_get: ld h,0
        ld de,(te_base)
        add hl,de
        ld a,(te_rg)
        jp ed_get

; field_loc: HL = field -> A = region (the engine's, RGX_ROMSET or RGX_VAR),
; HL = offset, DE = parameter; fl_ro = 1 when it cannot be changed.
field_loc:
        push hl
        ld de,F_PARAM
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        pop hl
        push de
        ld bc,F_RG
        add hl,bc
        ld a,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld b,(hl)
        ld h,b
        ld l,c
        pop de
        ld b,a
        xor a
        ld (fl_ro),a
        ld a,b
        cp RGX_TIMBRE
        jr z,.timbre
        cp RGX_PARTIAL
        jr z,.partial
        cp RGX_RHYTHM
        ret nz
        push de                     ; the rhythm keys: 144 + 4 x first shown
        ex de,hl
        ld a,(rh_top)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,de
        ld de,9 * 16
        add hl,de
        pop de
        ld a,RG_PARTS
        ret
.partial:
        push de                     ; $0E + partial x $3A in the timbre
        ld de,$0e
        add hl,de
        ld a,(te_partial)
        or a
        jr z,.p0
        ld b,a
        ld de,$3a
.pm:    add hl,de
        djnz .pm
.p0:    pop de
.timbre:
        push de
        ld de,(te_base)
        add hl,de
        pop de
        ld a,(te_ro)
        ld (fl_ro),a
        ld a,(te_rg)
        ret

; fl_get: A = region, HL = offset (from field_loc) -> A = the value.
fl_get: cp RGX_ROMSET
        jr z,.rom
        cp RGX_VAR
        jp nz,ed_get
        ld de,ui_vars
        add hl,de
        ld a,(hl)
        ret
.rom:   ld a,(ed_romset)
        ret

; ---------------------------------------------------------------------------
; Moving

; field_ptr: A = field -> HL = its entry. Keeps BC.
field_ptr:
        ld l,a
        ld h,0
        ld e,l
        ld d,h
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,de                   ; x 9
        ld de,(ui_fields)
        add hl,de
        ret

nav_left:
        ld a,(ui_cur)
        or a
        ret z
        dec a
        jr nav_same_row
nav_right:
        ld a,(ui_nfields)
        ld b,a
        ld a,(ui_cur)
        inc a
        cp b
        ret nc
nav_same_row:                       ; A = candidate: taken if on the same row
        ld c,a
        call field_ptr
        ld b,(hl)
        ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        cp b
        ret nz
        ld a,c
        ld (ui_cur),a
        jp ui_follow

nav_up: ld a,-1
        jr nav_vertical
nav_down:
        ld a,1
nav_vertical:                       ; the nearest field in rows above or below
        ld (nv_dir),a
        ld a,(ui_cur)
        call field_ptr
        ld a,(hl)
        ld (nv_row),a
        inc hl
        ld a,(hl)
        ld (nv_col),a
        ld hl,$ffff
        ld (nv_best),hl
        ld a,(ui_cur)
        ld (nv_pick),a
        xor a
.f:     ld (nv_i),a
        call field_ptr
        ld a,(nv_row)               ; row distance in the direction asked
        ld b,a
        ld a,(nv_dir)
        or a
        ld a,(hl)
        jp m,.above
        sub b                       ; below: row - current
        jr .dist
.above: ld c,a
        ld a,b
        sub c                       ; above: current - row
.dist:  jr c,.next
        jr z,.next
        ld d,a                      ; score: rows x 256 + columns
        inc hl
        ld a,(nv_col)
        sub (hl)
        jr nc,.pos
        neg
.pos:   ld e,a
        ld hl,(nv_best)
        or a
        sbc hl,de
        jr c,.next
        jr z,.next
        ld (nv_best),de
        ld a,(nv_i)
        ld (nv_pick),a
.next:  ld a,(ui_nfields)
        ld b,a
        ld a,(nv_i)
        inc a
        cp b
        jr c,.f
        ld a,(nv_pick)
        ld (ui_cur),a
        jp ui_follow

; ---------------------------------------------------------------------------
; Changing a value: C = step (signed)

ui_change:
        ld a,(ui_nfields)
        or a
        ret z
        ld a,c
        ld (uc_step),a
        ld a,(ui_cur)
        call field_ptr
        call field_loc
        ld (uc_rg),a
        ld (uc_off),hl
        ld (uc_param),de
        cp RGX_ROMSET
        jp z,uc_romset
        ld a,(fl_ro)
        or a
        ld a,ERR_RO
        jp nz,uc_done_err
        ld hl,P_KIND
        add hl,de
        ld a,(hl)
        cp K_TIMBRE
        jr z,.timbre
        cp K_NAME
        ret z
        cp K_FNAME
        ret z
        cp K_BUTTON
        ret z
        ld hl,(uc_param)            ; the maximum, by ROM set
        ld de,P_MAX
        add hl,de
        ld a,(ed_cm)
        or a
        jr z,.mt
        inc hl
.mt:    ld a,(hl)
        ld (uc_max),a
        ld a,(uc_rg)
        ld hl,(uc_off)
        call fl_get
        call uc_step_clamp          ; A = new value, Z if the same
        ret z
        ld c,a
        ld a,(uc_rg)
        cp RGX_VAR
        jr z,.var
        ld hl,(uc_off)
        call ed_put
        jr uc_done
.var:   ld hl,(uc_off)
        ld de,ui_vars
        add hl,de
        ld (hl),c
        ret
.timbre:
        ld a,(uc_rg)                ; group x 64 + number, 0-255
        ld hl,(uc_off)
        call ed_get
        and 3
        rrca
        rrca
        ld b,a
        push bc
        ld a,(uc_rg)
        ld hl,(uc_off)
        inc hl
        call ed_get
        pop bc
        and 63
        or b
        ld b,a
        ld a,255
        ld (uc_max),a
        ld a,b
        call uc_step_clamp
        ret z
        ld b,a
        rlca
        rlca
        and 3
        ld (uc_pair),a              ; group, number
        ld a,b
        and 63
        ld (uc_pair + 1),a
        ld a,(uc_rg)
        ld hl,(uc_off)
        ld de,uc_pair
        ld bc,2
        call ed_put_block
uc_done:
        ret nc
uc_done_err:
        ld (ui_err),a
        ret
uc_romset:                          ; asked first: the MT-32 restarts
        ld a,(ed_no_read)
        or a
        ld a,ED_ERR_NOANSWER
        jr nz,uc_done_err
        ld a,2
        ld (uc_max),a
        ld a,(ed_romset)
        call uc_step_clamp
        ret z
        ld (ui_newrom),a
        call notes_off
        ld a,ASK_ROM
        ld (ui_ask),a
        ret

; te_put: L = offset in the timbre being edited, C = value.
te_put: ld a,(te_ro)
        or a
        ld a,ERR_RO
        jr nz,uc_done_err
        ld h,0
        ld de,(te_base)
        add hl,de
        ld a,(te_rg)
        call ed_put
        jr uc_done

; te_copy: SYM+C: the ROM preset the part plays copied to the first memory
; timbre no part and no rhythm key uses, and the part given it.
te_copy:
        call te_update
        ld a,(te_ro)
        or a
        ld a,ERR_MEMORY
        jr z,uc_done_err
        call ed_used
        ld c,0
.free:  ld a,c
        call ed_is_used
        jr z,.found
        inc c
        ld a,c
        cp 64
        jr c,.free
        ld a,ERR_NOFREE
        jr uc_done_err
.found: ld a,c
        ld (te_new),a
        ld a,(te_part)              ; the part's timbre as it is, from the mirror
        call ed_ttemp_off
        ld a,RG_TTEMP
        call ed_mirror
        ld de,ed_buf
        ld bc,ED_TIMBRE_SIZE
        ldir
        ld a,(te_new)
        ld c,a
        call ed_put_timbre
        jr c,uc_done_err
        ld a,2
        ld (uc_pair),a
        ld a,(te_new)
        ld (uc_pair + 1),a
        ld a,(te_part)
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld a,RG_PARTS
        ld de,uc_pair
        ld bc,2
        call ed_put_block
        jp c,uc_done_err
        ld hl,txt_copied            ; "Copied to I05"
        ld de,ui_msg
        ld bc,txt_copied_n - txt_copied
        ldir
        ld a,(te_new)
        inc a
        ld l,a
        ld h,0
        call div10
        add a,'0'
        ld (ui_msg + txt_copied_n - txt_copied + 1),a
        ld a,l
        add a,'0'
        ld (ui_msg + txt_copied_n - txt_copied),a
        ld hl,txt_copied2
        ld de,ui_msg + txt_copied_n - txt_copied + 2
        ld bc,txt_copied2_n - txt_copied2
        ldir
        ret

txt_copied:     db " Copied to I"
txt_copied_n:
txt_copied2:    db ": now it can be edited",0
txt_copied2_n:

; ui_rom_change: (ui_newrom) set on the Golem, then everything read again.
ui_rom_change:
        call notes_off
        call ui_splash
        ld bc,11 * 256 + 10
        ld de,txt_loading_roms
        call scr_print_at
        call scr_present
        ld a,(ui_newrom)
        call ed_set_rom
        jr nc,.read
        ld (ui_err),a
        ret
.read:  ld hl,ui_progress
        ld (ed_progress),hl
        call ed_read_all
        jr nc,.ok
        ld (ui_first_err),a
        ld a,1
        ld (ed_no_read),a
.ok:    ld hl,0
        ld (ed_progress),hl
        call mk_forget
        jp ed_snapshot

txt_loading_roms: db C_VALUE,"Changing the ROM set: the Golem loads them from its card",0

; uc_step_clamp: A = value -> A = value + (uc_step), within 0-(uc_max); Z if
; it did not change. With (uc_set) on, (uc_target) instead of the step.
uc_step_clamp:
        ld (uc_old),a
        ld a,(uc_set)
        or a
        jr z,.step
        ld a,(uc_target)
        ld l,a
        ld h,0
        jr .pos
.step:  ld a,(uc_old)
        ld l,a
        ld h,0
        ld a,(uc_step)
        ld e,a
        add a,a
        sbc a,a
        ld d,a                      ; sign-extended step
        add hl,de
        bit 7,h
        jr z,.pos
        ld hl,0
.pos:   ld a,(uc_max)
        ld e,a
        ld d,0
        push hl
        or a
        sbc hl,de
        pop hl
        jr c,.ok
        jr z,.ok
        ex de,hl
.ok:    ld a,(uc_old)
        cp l
        ld a,l
        ret

; ---------------------------------------------------------------------------
; Drawing

ui_draw:
        call te_update
        call scr_clear
        call draw_title
        call draw_tabs
        ld b,2
        call scr_hline
        call draw_status
        ld a,(ui_flags)
        and SF_COMPACT
        jr nz,.compact
        ld hl,txt_frame
        call scr_texts
        ld b,ROW_LISTEN
        call scr_hline
        ld b,ROW_FOOTER
        call scr_hline
        call draw_listen
        jr .body
.compact:
        ld b,ROW_LINE_C
        call scr_hline
        call draw_listen_c
.body:  ld hl,(ui_texts)
        ld a,h
        or l
        call nz,scr_texts
        ld a,(ui_nfields)
        or a
        jr z,.extra
        xor a
.f:     ld (df_i),a
        call draw_field
        ld a,(ui_nfields)
        ld b,a
        ld a,(df_i)
        inc a
        cp b
        jr c,.f
        call draw_help
.extra: ld hl,(ui_draw_own)
        ld a,h
        or l
        ret z
        jp (hl)

; ui_draw_listen: only the listening part of the page.
ui_draw_listen:
        ld a,(ui_flags)
        and SF_COMPACT
        jp z,draw_listen
        jp draw_listen_c

; put_padded_right: fmt_buf at B = row, C = column, right-aligned in E cells.
put_padded_right:
        push de
        push bc
        call fmt_length
        pop bc
        pop de
        ld d,a
        ld a,e
        sub d
        jr nc,.pad
        xor a
.pad:   push af
        call scr_at
        pop af
        or a
        jr z,.text
        ld b,a
.sp:    ld a,' '
        call scr_putc
        djnz .sp
.text:  ld de,fmt_buf
        jp scr_print

; draw_field: (df_i)
draw_field:
        ld a,(df_i)
        call field_ptr
        ld (df_f),hl
        ld a,(tx_on)                ; being typed: what is typed so far
        or a
        jr z,.value
        ld a,(ui_cur)
        ld b,a
        ld a,(df_i)
        cp b
        jr nz,.value
        call fmt_start
        ld de,tx_buf
        call fmt_str
        ld a,'_'
        call fmt_char
        call fmt_end
        jr .got
.value: call field_format           ; fmt_buf, A = length
.got:   ld (df_len),a
        ld hl,(df_f)                ; changed?
        call field_loc
        ld b,a
        ld a,(fl_ro)                ; a ROM preset's value: grey
        ld (df_ro),a
        ld a,b
        cp $80
        jr nc,.same
        push af
        push hl
        ld hl,P_KIND
        add hl,de
        ld a,(hl)
        ld b,1
        cp K_TIMBRE
        jr nz,.n1
        ld b,2
.n1:    cp K_NAME
        jr nz,.n2
        ld b,10
.n2:    pop hl
        pop af
        call ed_is_changed
        ld c,PAIR_CHG
        jr nz,.chg
.same:  ld c,PAIR_VALUE
        ld a,(df_ro)
        or a
        jr z,.chg
        ld c,PAIR_NORM
.chg:   ld a,(ui_cur)
        ld b,a
        ld a,(df_i)
        cp b
        jr nz,.pair
        ld a,c
        cp PAIR_CHG
        ld c,PAIR_SEL
        jr nz,.pair
        ld c,PAIR_SELCHG
.pair:  ld a,c
        call scr_pair
        ld hl,(df_f)
        ld b,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld e,(hl)                   ; width
        inc hl
        ld a,(hl)                   ; flags
        and FL_RIGHT
        jr z,.left
        jp put_padded_right
.left:  call scr_at                 ; text, then spaces to the width
        ld a,(df_len)
        ld d,a
        ld a,e
        sub d
        jr nc,.fit
        ld a,e                      ; longer: cut
        ld (df_len),a
        xor a
.fit:   push af
        ld de,fmt_buf
        ld a,(df_len)
        ld b,a
        or a
        jr z,.pad
.ch:    ld a,(de)
        inc de
        call scr_putc
        djnz .ch
.pad:   pop af
        or a
        ret z
        ld b,a
.sp:    ld a,' '
        call scr_putc
        djnz .sp
        ret

; field_format: HL = field -> fmt_buf, A = length.
field_format:
        call field_loc
        ld (ff_rg),a
        ld (ff_off),hl
        ld (ff_param),de
        ld hl,P_KIND
        add hl,de
        ld a,(hl)
        cp K_TIMBRE
        jr z,.timbre
        cp K_NAME
        jr z,.name
        cp K_RTIMBRE
        jr z,.rtimbre
        cp K_FNAME
        jr z,.fname
        cp K_BUTTON
        jr z,.button
        ld a,(ff_rg)
        ld hl,(ff_off)
        call fl_get
        ld de,(ff_param)
        jp fmt_value
.timbre:
        ld a,(ff_rg)
        ld hl,(ff_off)
        call ed_get
        and 3
        ld (ff_g),a
        ld a,(ff_rg)
        ld hl,(ff_off)
        inc hl
        call ed_get
        and 63
        ld c,a
        ld a,(ff_g)
        ld b,a
        call fmt_start
        call fmt_timbre
        jp fmt_end
.name:  call fmt_start
        ld a,(ff_rg)
        ld hl,(ff_off)
        call ed_mirror
        call fmt_name10
        jp fmt_end
.rtimbre:
        ld a,(ff_rg)
        ld hl,(ff_off)
        call ed_get
        push af
        call fmt_start
        pop af
        call fmt_rtimbre
        jp fmt_end
.fname: call fmt_start
        ld de,ui_fname
        call fmt_str
        jp fmt_end
.button:
        call fmt_start
        ld hl,(ff_param)
        ld de,P_LABEL
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        call fmt_str
        jp fmt_end

; draw_title: row 0.
draw_title:
        ld b,0
        ld a,PAIR_BAR
        call scr_bar
        call fmt_start
        ld de,txt_title
        call fmt_str
        ld de,ui_file
        call fmt_str
        call ed_count_changed
        ld a,h
        or l
        jr z,.none
        push hl
        ld a,' '
        call fmt_char
        call fmt_char
        pop hl
        call fmt_u16
        ld de,txt_changed
        call fmt_str
.none:  call fmt_end
        ld bc,0
        call scr_at
        ld de,fmt_buf
        call scr_print
        ld de,txt_offline           ; on the right
        ld a,(ed_no_write)
        or a
        jr nz,.right
        ld de,txt_mt32
        ld a,(ed_cm)
        or a
        jr z,.right
        ld de,txt_cm32l
.right: push de
        call fmt_start
        pop de
        call fmt_str
        call fmt_end                ; A = its length
        ld b,a
        ld a,SCR_W - 2              ; with the margin, it ends at column 78
        sub b
        ld c,a
        ld b,0
        call scr_at
        ld de,fmt_buf
        jp scr_print

txt_title:      db " MT32ED   ",0
txt_changed:    db " changed",0
txt_mt32:       db "Golem: MT-32 ROMs ",0
txt_cm32l:      db "Golem: CM-32L ROMs ",0
txt_offline:    db "No Golem: offline ",0

; draw_tabs: row 1.
draw_tabs:
        ld a,(ui_flags)
        and SF_TAB
        ld (dt_on),a
        ld hl,tabs
        xor a
        ld (dt_i),a
.t:     ld a,(hl)
        cp $ff
        ret z
        ld c,a
        inc hl
        ld b,1
        push hl
        ld a,(dt_on)
        ld d,a
        ld a,(dt_i)
        cp d
        ld a,PAIR_LABEL
        jr nz,.off
        ld a,PAIR_TAB
        call scr_pair
        dec c
        call scr_at
        ld a,' '
        call scr_putc
        jr .name
.off:   call scr_pair
        call scr_at
.name:  pop de
        call scr_print
        ld a,(dt_on)
        ld b,a
        ld a,(dt_i)
        cp b
        ld a,' '
        call z,scr_putc
        ex de,hl
        ld a,(dt_i)
        inc a
        ld (dt_i),a
        jr .t

; draw_help: the field under the cursor: its label, value and range.
draw_help:
        ld a,(ui_cur)
        call field_ptr
        ld (df_f),hl
        call field_kind
        ld (dh_param),de
        ld (dh_kind),a
        ld a,PAIR_VALUE
        call scr_pair
        ld a,(ui_flags)
        and SF_COMPACT
        ld b,ROW_HELP
        jr z,.row
        ld b,ROW_HELP_C
.row:   ld c,1
        call scr_at
        push hl
        ld hl,(dh_param)            ; the label
        ld de,P_LABEL
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        pop hl
        call scr_print
        ld a,(dh_kind)
        cp K_BUTTON
        ld de,txt_button_help
        jr z,dh_put_hl
        ld de,txt_colon
        call scr_print
        ld (dh_at),hl
        ld hl,(df_f)                ; the value
        call field_format
        call dh_put_fmt
        ld a,(fl_ro)
        or a
        ld de,txt_ro_help
        jr nz,dh_put
        ld a,(dh_kind)
        cp K_TIMBRE
        ld de,txt_timbre_help
        jr z,dh_put
        cp K_NAME
        ld de,txt_name_help
        jr z,dh_put
        cp K_FNAME
        jr z,dh_put
        ld de,txt_range
        call dh_put
        xor a                       ; from 0
        ld de,(dh_param)
        call fmt_value
        call dh_put_fmt
        ld de,txt_to
        call dh_put
        ld hl,(dh_param)            ; to the maximum
        ld de,P_MAX
        add hl,de
        ld a,(ed_cm)
        or a
        jr z,.mt
        inc hl
.mt:    ld a,(hl)
        ld de,(dh_param)
        call fmt_value
        call dh_put_fmt
        ld de,txt_type_help
        jr dh_put
dh_put_fmt:
        ld de,fmt_buf
dh_put: ld hl,(dh_at)               ; DE printed where the help line is
dh_put_hl:
        call scr_print
        ld (dh_at),hl
        ret

txt_colon:      db ": ",0
txt_range:      db "     ",C_LABEL,"from ",C_VALUE,0
txt_to:         db C_LABEL," to ",C_VALUE,0
txt_timbre_help: db "     ",C_LABEL,"+/- A, B, I (memory), R   ENTER browses",0
txt_name_help:  db "     ",C_LABEL,"ENTER: type it",0
txt_button_help: db "     ",C_LABEL,"ENTER does it",0
txt_type_help:  db "   ",C_LABEL,"ENTER: type it",0
txt_ro_help:    db "     ",C_CHG,"a ROM preset: SYM+C copies it to memory to edit it",0

; draw_listen: rows 21-23: a piano (one octave, the letter that plays each
; key on it, the keys held lit) and what it plays.
draw_listen:
        call lit_update
        ld a,PAIR_VALUE
        call scr_pair
        ld bc,21 * 256 + 40
        call scr_at
        ld a,(ui_part)
        cp 8
        ld a,'R'
        jr z,.r
        ld a,(ui_part)
        add a,'1'
.r:     call scr_putc
        call fmt_start
        call listen_channel
        cp 16
        jr nc,.off
        inc a
        call fmt_u8
        jr .ch
.off:   ld de,txt_off
        call fmt_str
.ch:    ld a,' '
        call fmt_char
        call fmt_end
        ld bc,21 * 256 + 51
        call scr_at
        ld de,fmt_buf
        call scr_print
        call fmt_start              ; the octave and the notes sounding
        ld a,(ui_octave)
        call fmt_u8
        ld de,txt_playing
        call fmt_str
        ld c,0
.n:     ld hl,note_lit
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        or a
        jr z,.next
        push bc
        ld a,c
        call fmt_note_name
        ld a,(ui_octave)
        call fmt_u8
        ld a,' '
        call fmt_char
        pop bc
.next:  inc c
        ld a,c
        cp 12
        jr c,.n
        call fmt_end
        ld b,22
        ld a,PAIR_NORM              ; the row cleared first (notes come and go)
        call scr_bar
        ld bc,22 * 256 + 26
        ld de,txt_octave
        call scr_print_at
        ld de,fmt_buf
        call scr_print
        ld hl,piano_map             ; the piano
        ld b,21
.row:   ld c,1
.cell:  ld a,(hl)                   ; the key's semitone
        inc hl
        push hl
        push bc
        ld hl,note_lit
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        or a
        ld a,PAIR_KEYLIT
        jr nz,.pair
        ld de,note_lit - key_black ; the same index in key_black
        or a
        sbc hl,de
        ld a,(hl)
        or a
        ld a,PAIR_KEYW
        jr z,.pair
        ld a,PAIR_KEYB
.pair:  call scr_pair
        pop bc
        pop hl
        ld a,(hl)                   ; its tile
        inc hl
        push hl
        call scr_at
        call scr_putc
        pop hl
        inc c
        ld a,c
        cp 22
        jr c,.cell
        inc b
        ld a,b
        cp 24
        jr c,.row
        ret

txt_octave:     db C_LABEL,"octave ",C_VALUE,0
txt_playing:    db "   ",C_LABEL,"playing ",C_VALUE,0
key_black:      db 0,1,0,1,0,0,1,0,1,0,1,0

; The piano: 3 rows of 21 cells, each the key's semitone and its tile. A
; white key is 3 cells wide (a line on its right); the black keys sit
; across two cells, their letter in two tiles of our own.
piano_map:
        db 0,' ', 0,' ', 1,' ', 1,' ', 2,' ', 3,' ', 3,' '
        db 4,' ', 4,T_SEP, 5,' ', 5,' ', 6,' ', 6,' ', 7,' '
        db 8,' ', 8,' ', 9,' ', 10,' ', 10,' ', 11,' ', 11,T_SEP
        db 0,' ', 0,' ', 1,T_BLACK + 0, 1,T_BLACK + 1, 2,' ', 3,T_BLACK + 2, 3,T_BLACK + 3
        db 4,' ', 4,T_SEP, 5,' ', 5,' ', 6,T_BLACK + 4, 6,T_BLACK + 5, 7,' '
        db 8,T_BLACK + 6, 8,T_BLACK + 7, 9,' ', 10,T_BLACK + 8, 10,T_BLACK + 9, 11,' ', 11,T_SEP
        db 0,' ', 0,'Z', 0,T_SEP, 2,' ', 2,'X', 2,T_SEP, 4,' '
        db 4,'C', 4,T_SEP, 5,' ', 5,'V', 5,T_SEP, 7,' ', 7,'B'
        db 7,T_SEP, 9,' ', 9,'N', 9,T_SEP, 11,' ', 11,'M', 11,T_SEP

txt_off:        db "OFF",0

; draw_listen_c: the compact frame's listening line (row 29).
draw_listen_c:
        call lit_update
        ld b,ROW_LISTEN_C
        ld a,PAIR_NORM
        call scr_bar
        call fmt_start
        ld de,txt_lc_part
        call fmt_str
        ld a,(ui_part)
        cp 8
        ld a,'R'
        jr z,.r
        ld a,(ui_part)
        add a,'1'
.r:     call fmt_char
        ld de,txt_lc_chan
        call fmt_str
        call listen_channel
        cp 16
        jr nc,.off
        inc a
        call fmt_u8
        jr .oct
.off:   ld de,txt_off
        call fmt_str
.oct:   ld de,txt_lc_oct
        call fmt_str
        ld a,(ui_octave)
        call fmt_u8
        ld de,txt_lc_keys
        call fmt_str
        ld c,0                      ; the notes sounding
.n:     ld hl,note_lit
        ld a,c
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,(hl)
        or a
        jr z,.next
        push bc
        ld a,' '
        call fmt_char
        pop bc
        push bc
        ld a,c
        call fmt_note_name
        ld a,(ui_octave)
        call fmt_u8
        pop bc
.next:  inc c
        ld a,c
        cp 12
        jr c,.n
        call fmt_end
        ld bc,ROW_LISTEN_C * 256 + 1
        call scr_at
        ld de,fmt_buf
        jp scr_print

txt_lc_part:    db C_LABEL,"LISTEN   part ",C_VALUE,0
txt_lc_chan:    db C_LABEL,"  channel ",C_VALUE,0
txt_lc_oct:     db C_LABEL,"  octave ",C_VALUE,0
txt_lc_keys:    db C_LABEL,"   Z-M, S D G H J   SYM+O/P octave   ",C_SEL,0

; draw_status: row 31.
draw_status:
        ld b,ROW_STATUS
        ld a,PAIR_BAR
        call scr_bar
        ld a,(ui_ask)
        cp ASK_ROM
        jp z,.askrom
        ld de,txt_over
        cp ASK_OVER
        jr z,.print
        cp ASK_SWAP
        jp z,.askswap
        ld de,txt_quit
        or a
        jr nz,.print
        ld a,(ui_err)
        or a
        jr nz,.error
        ld de,ui_msg                ; a message from the last thing done
        ld a,(de)
        or a
        jr nz,.print
        ld a,(tx_on)
        or a
        jr z,.online
        ld de,txt_typing
        ld a,(tx_kind)
        cp K_NAME
        jr z,.print
        cp K_FNAME
        jr z,.print
        ld de,txt_typing_v
        jr .print
.online:        ld de,txt_online
        ld a,(ed_no_read)
        or a
        jr z,.print
        ld de,txt_nogolem
        ld a,(ed_no_write)
        or a
        jr nz,.print
        ld de,txt_stopped
        ld a,(ui_first_err)
        cp ED_ERR_STOPPED
        jr z,.print
        ld de,txt_noread
.print: ld bc,ROW_STATUS * 256
        jp scr_print_at
.error: call fmt_start
        ld de,txt_error
        call fmt_str
        ld a,(ui_err)
        call fmt_hex
        ld hl,err_texts             ; and what it means, when we know
        ld a,(ui_err)
        ld b,a
.find:  ld a,(hl)
        inc hl
        or a
        jr z,.end
        cp b
        jr z,.found
.skip:  ld a,(hl)
        inc hl
        or a
        jr nz,.skip
        jr .find
.found: ex de,hl
        call fmt_str
.end:   call fmt_end
        ld de,fmt_buf
        jr .print
.askrom:
        call fmt_start
        ld de,txt_askrom
        call fmt_str
        ld a,(ui_newrom)
        ld de,pd_romset
        call fmt_value_append
        ld de,txt_askrom2
        call fmt_str
        call fmt_end
        ld de,fmt_buf
        jr .print

.askswap:
        call fmt_start
        ld de,txt_askswap
        call fmt_str
        ld a,(te_partial)
        add a,'1'
        call fmt_char
        ld de,txt_askswap2
        call fmt_str
        call fmt_end
        ld de,fmt_buf
        jr .print

txt_askswap:    db " Swap partial ",0
txt_askswap2:   db " with which one? 1-4   N: none",0
txt_askrom:     db " Change to ",0
txt_askrom2:    db "? The MT-32 restarts; unsaved changes go. Y / N",0
err_texts:
        db $05,": the Golem does not have that (ROMs on its card?)",0
        db $08,": an address the MT-32 does not have",0
        db ED_ERR_STOPPED,": stopped",0
        db ED_ERR_NOANSWER,": the Golem does not answer",0
        db ED_ERR_DRIVER,": GOLEM.DRV refused it",0
        db ED_ERR_FILE,": the card refused it (no such file? full?)",0
        db ED_ERR_FORMAT,": not a .SYX of DT1 messages",0
        db ERR_RO,": a ROM preset can only be looked at (SYM+C copies it)",0
        db ERR_NOFREE,": no memory timbre is free",0
        db ERR_MEMORY,": it is a memory timbre already",0
        db ERR_NONAME,": type a file name first",0
        db ERR_VALUE,": not one of its values (see the help line)",0
        db 0

txt_over:       db " That file is there already: write over it? Y / N",0
txt_typing:     db " Type; DELETE erases, ENTER keeps it, EDIT leaves it as it was",0
txt_typing_v:   db " Type the value as shown; ENTER sets it, DELETE erases, EDIT leaves it",0
txt_quit:       db " Quit MT32ED? Y / N   The Golem keeps what you set; save a file to keep it",0
txt_online:     db " Each change is sent to the Golem at once: play a note to hear it",0
txt_noread:     db " The Golem did not answer: changes are sent, nothing is read back",0
txt_stopped:    db " Reading stopped: changes are sent, nothing is read back",0
txt_nogolem:    db " No GOLEM.DRV: editing offline, nothing is heard",0
txt_error:      db " Error $",0

; ---------------------------------------------------------------------------
; The progress bar while reading (the engine's hook): HL = bytes read.
ROW_BAR         equ 16

ui_progress:
        push hl
        ld a,PAIR_VALUE
        call scr_pair
        pop hl
        push hl
        ld c,0                      ; cells: 60 for ED_READ_TOTAL
        ld de,(ED_READ_TOTAL + 59) / 60
.cells: or a
        sbc hl,de
        jr c,.draw
        inc c
        jr .cells
.draw:  ld a,c
        or a
        jr z,.count
        ld e,a
        ld bc,ROW_BAR * 256 + 10
        ld a,T_BLOCK
        call scr_fill
.count: call fmt_start
        pop hl
        call fmt_u16
        ld de,txt_of_total
        call fmt_str
        call fmt_end
        ld bc,(ROW_BAR + 2) * 256 + 10
        call scr_at
        ld de,fmt_buf
        call scr_print
        jp scr_present

        ASSERT ED_READ_TOTAL < 10000
txt_of_total:   db " of ",'0' + ED_READ_TOTAL / 1000 % 10
                db '0' + ED_READ_TOTAL / 100 % 10,'0' + ED_READ_TOTAL / 10 % 10,'0' + ED_READ_TOTAL % 10
                db " bytes",0

txt_reading:
        db 13,10,C_VALUE,"Reading the MT-32's state from the Golem",0
        db 14,10,C_LABEL,"CAPS SHIFT + SPACE stops it (then nothing is read back)",0
        db $ff

; ui_splash: the screen while reading.
ui_splash:
        call scr_clear
        ld b,0
        ld a,PAIR_BAR
        call scr_bar
        ld bc,0
        ld de,txt_title
        call scr_print_at
        ld hl,txt_reading
        call scr_texts
        ld a,PAIR_LABEL
        call scr_pair
        ld bc,ROW_BAR * 256 + 10
        ld e,60
        ld a,T_HLINE
        call scr_fill
        jp scr_present

; ---------------------------------------------------------------------------
; Variables
ui_zero:                        ; ui_start clears from here to ui_zero_end
ui_screen:      db 0
ui_cur:         db 0
ui_curs:        ds SCREENS + 1
ui_fields:      dw 0            ; the screen shown: as its entry in screens
ui_nfields:     db 0
ui_texts:       dw 0
ui_draw_own:    dw 0
ui_hook:        dw 0
ui_flags:       db 0
ui_part:        db 0            ; 0-7, 8 the rhythm part
ui_dirty:       db 0            ; the whole page to draw again
ui_keys:        db 0            ; only the listening keys
ui_present:     db 0            ; a page drawn, to show after the next HALT
ui_ask:         db 0            ; ASK_*: a question waiting for Y or N
ui_err:         db 0            ; the last error, 0 none
ui_msg:         ds 64           ; the last message, "" none
ui_vars:        ds 8            ; RGX_VAR: 0 format (.SYX, .MID), 1 what
te_partial:     db 0            ; the partial being edited (0-3)
rh_top:         db 0            ; the first rhythm key shown (key 24 + it)
tx_on:          db 0            ; typing a name
note_held:      ds 12
ui_zero_end:
ui_octave:      db 4
ui_newrom:      db 0
uc_cmd:         db 0
br_part:        db 0            ; browser: the part, its group and timbre now,
br_group:       db 0            ; and as it was when it opened
br_index:       db 0
br_orig:        ds 2
ui_file:        db "no file",0
                ds 16
ui_fname:       db "SONG",0     ; the file name typed (8 at most)
                ds 5
te_part:        db 0            ; the timbre being edited: the part's,
te_group:       db 0            ; its group and number,
te_num:         db 0
te_rg:          db 0            ; where it is,
te_base:        dw 0
te_ro:          db 0            ; and 1 if a ROM preset (shown only)
te_new:         db 0
fl_ro:          db 0
ff_rg:          db 0
ff_off:         dw 0
ff_param:       dw 0
ff_g:           db 0
nv_dir:         db 0
nv_row:         db 0
nv_col:         db 0
nv_i:           db 0
nv_pick:        db 0
nv_best:        dw 0
uc_step:        db 0
uc_rg:          db 0
uc_off:         dw 0
uc_param:       dw 0
uc_max:         db 0
uc_old:         db 0
uc_set:         db 0            ; 1: uc_step_clamp gives uc_target
uc_target:      db 0
uc_pair:        ds 2
df_i:           db 0
df_f:           dw 0
df_len:         db 0
df_w:           db 0
df_ro:          db 0
dh_param:       dw 0
dh_at:          dw 0
dh_kind:        db 0
dt_on:          db 0
dt_i:           db 0
dl_pair:        db 0
dl_key:         db 0
dl_note:        db 0
dl_row:         db 0
bd_k:           db 0
bd_len:         db 0
fv_v:           db 0
fmt_ptr:        dw 0
fmt_buf:        ds 96
kb_rows:        ds 8
kb_last:        db 0
kb_delay:       db 0
nu_sym:         db 0
note_ch:        ds 12, $ff
note_num:       ds 12           ; (just after note_ch: note_off counts on it)
note_lit:       ds 12           ; the keys to light: the Next's and the MIDI keyboard's
nb_msg:         ds 3
