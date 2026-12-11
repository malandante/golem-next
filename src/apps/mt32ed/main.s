; MT32ED.NEX: an editor for the Golem's MT-32 on the ZX Spectrum Next
; (docs/mt32-editor.md). MIT licence.
;
;   sjasmplus --zxnext src/apps/mt32ed/main.s
;
; writes MT32ED.NEX, and mt32ed.bin (the code from $8000, for the simulator
; tests). Memory: bank 5 holds the tiles ($4000), the tilemap ($4400-$57FF),
; two buffers where the ULA's attributes were ($5800-$59FF: ed_buf, mk_ch;
; the ULA is off), the ROM's system variables and the stack ($5D00-$5FFF);
; MMU3 ($6000-$7FFF)
; is the window onto the engine's mirror banks; the program is at $8000.

        DEVICE ZXSPECTRUMNEXT

GP_MAX_DATA     equ 256
STACK_TOP       equ $6000

        include "../../../include/mt32_api.inc"

        org $8000
        jp start

        include "screen.s"

start:
        di
        ld sp,STACK_TOP
        ld iy,$5c3a                 ; the ROM's interrupt routine needs it
        NR $07,3                    ; 28 MHz
        call scr_init
        call ms_init
        call ui_splash
        im 1
        ei
        call ed_open
        jr nc,.online
        cp ED_ERR_MEMORY
        jr z,fatal
        call ed_open_banks          ; offline: ed_open set no read, no write
        jr c,fatal
        jr .ready
.online:
        call ed_engine_mt32         ; whatever it answers, the read decides
        ld hl,ui_progress
        ld (ed_progress),hl
        call ed_read_all
        jr nc,.read
        ld (ui_first_err),a         ; no answer: writes only
        ld a,1
        ld (ed_no_read),a
.read:  ld hl,0
        ld (ed_progress),hl
.ready: call ed_snapshot
        call mk_init                ; a MIDI keyboard on the Pi plays the part
        jp ui_start

; Not enough memory: a message, then back to NextZXOS on a key.
fatal:  call ed_close
        ld bc,13 * 256 + 10
        ld de,txt_fatal
        call scr_print_at
        call scr_present
.key:   ei
        halt
        xor a
        in a,($fe)
        cpl
        and $1f
        jr z,.key
        ; fall through

; app_quit: the notes off, the driver and the banks given back, and a soft
; reset (NextZXOS's menu).
app_quit:
        call notes_off
        call mk_close
        call ed_close
        NR $02,1
        jr $

txt_fatal:      db C_VALUE,"MT32ED needs three free 8K banks. Press a key.",0
ui_first_err:   db 0

        include "ui.s"
        include "ui_screens.s"
        include "ui_fmt.s"
        include "ui_keys.s"
        include "ui_mouse.s"
        include "model.s"
        include "params.s"
        include "../../lib/gparam.s"
        include "../../lib/midiin.s"
end:
SCR_BUFFER      equ end             ; the page being drawn, 5K
        ASSERT SCR_BUFFER + 80 * 32 * 2 <= $10000

        SAVEBIN "mt32ed.bin", $8000, end - $8000
        SAVENEX OPEN "MT32ED.NEX", start, STACK_TOP
        SAVENEX CORE 3, 0, 0
        SAVENEX CFG 1
        SAVENEX AUTO
        SAVENEX CLOSE
