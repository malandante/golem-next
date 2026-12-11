; MT-32 editor: the copy of the MT-32's memory and the talk with the Golem
; (docs/mt32-editor.md). MIT licence.
;
; The editor keeps a mirror of the parts of the MT-32's memory it edits, in
; three 8K banks of its own seen through MMU3 ($6000-$7FFF), and writes each
; change to the Golem at once (sound-parameter protocol, area 00, through
; gparam.s, without confirmation). Every routine maps the bank it needs in
; MMU3 and leaves it mapped: a caller that reads the mirror itself uses
; ed_mirror or ed_get.
;
; Needs include/mt32_api.inc and src/lib/gparam.s (GP_MAX_DATA 256).
; Calls: carry set on failure with A = error: the Golem's code (01-08), the
; library's GP_ERR_* ($20-$25) or ED_ERR_* ($40-); ed_detail = the position the
; Golem gave, ed_file_err = esxDOS's code. IX and IY are kept; AF, BC, DE, HL
; are not. The ROM must be in MMU0/MMU1 and interrupts on: each wait is a
; HALT per frame, and CAPS SHIFT + SPACE stops it.
;
; Plain Z80 only (no Z80N instructions): the tests run it in a Z80 simulator.

ED_ERR_DRIVER   equ $40         ; no GOLEM.DRV, or it cannot receive
ED_ERR_BUSY     equ $41         ; GOLEM.DRV held by another program
ED_ERR_MEMORY   equ $42         ; no free banks
ED_ERR_STOPPED  equ $43         ; CAPS SHIFT + SPACE during a wait
ED_ERR_FILE     equ $44         ; esxDOS refused (ed_file_err)
ED_ERR_FORMAT   equ $45         ; not a .SYX the editor can load
ED_ERR_NOANSWER equ $46         ; the Golem did not answer (or cannot be read)

ED_WINDOW       equ $6000       ; MMU3
ED_NXR_MMU3     equ $53
ED_NEXTREG_SELECT equ $243b
ED_M_P3DOS      equ $94
ED_IDE_BANK     equ $01bd
ED_F_OPEN       equ $9a
ED_F_CLOSE      equ $9b
ED_F_READ       equ $9d
ED_F_WRITE      equ $9e
ED_FA_READ      equ $01
ED_FA_WRITE_NEW equ $0e         ; write, create or truncate

; Mirror banks (ed_banks): 0 the small regions, 1 timbres 0-31, 2 timbres 32-63;
; 3 and 4 the timbres as loaded (to show what changed)
ED_BANKS        equ 5
M_SYSTEM        equ ED_WINDOW + $0000      ; 23 bytes, 10 00 00
M_PARTS         equ ED_WINDOW + $0020      ; 9 x 16 parts, then 85 x 4 rhythm keys
M_RHYTHM        equ M_PARTS + 9 * 16
M_TTEMP         equ ED_WINDOW + $0210      ; 8 x 246: the parts' timbres, 04 00 00
M_PATCHES       equ ED_WINDOW + $0A00      ; 128 x 8 patch memory, 05 00 00
M_ROMNAMES      equ ED_WINDOW + $0E00      ; 192 x 10 names of the ROM timbres
M_TIMBRES       equ ED_WINDOW               ; banks 1-2: 32 x 256 timbres each

ED_ROM_TIMBRES  equ 192         ; area 04: A1-B64, then the rhythm ones
ED_TIMBRE_SIZE  equ 246         ; bytes that matter of a timbre (common + 4 partials)

; Regions: packed Roland address (a2 << 14 | a1 << 7 | a0, 3 bytes), length,
; mirror bank, mirror address
R_ADDR  equ 0
R_LEN   equ 3
R_BANK  equ 5
R_MIRR  equ 6

RG_SYSTEM       equ 0
RG_PARTS        equ 1           ; parts and rhythm keys, one region
RG_TTEMP        equ 2
RG_PATCHES      equ 3
RG_TIMBRES_LO   equ 4           ; timbres 0-31
RG_TIMBRES_HI   equ 5           ; timbres 32-63
RG_COUNT        equ 6

PARTS_SIZE      equ 9 * 16 + 85 * 4

ed_regions:
        d24 $40000 : dw 23 : db 0 : dw M_SYSTEM
        d24 $0C000 : dw PARTS_SIZE : db 0 : dw M_PARTS
        d24 $10000 : dw 8 * ED_TIMBRE_SIZE : db 0 : dw M_TTEMP
        d24 $14000 : dw 128 * 8 : db 0 : dw M_PATCHES
        d24 $20000 : dw 8192 : db 1 : dw M_TIMBRES
        d24 $22000 : dw 8192 : db 2 : dw M_TIMBRES
; Read at the start: all but the memory timbres, which are read one by one
; the first time something looks at them (ed_tensure), 246 bytes each: at the
; cable's 3125 bytes a second, 16K less to wait for.
ED_READ_TOTAL   equ 23 + PARTS_SIZE + 8 * ED_TIMBRE_SIZE + 128 * 8

; ---------------------------------------------------------------------------
; ed_open: GOLEM.DRV acquired, the library ready, the mirror banks allocated
; (and cleared). Whatever it did is undone by ed_close, also after a failure.
ed_open:
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_QUERY
        rst $08
        db NEXTZXOS_M_DRVAPI
        ld a,l                      ; capabilities
        jr c,ed_nodrv
        and MT32_CAP_RX_NONBLOCKING
        jr z,ed_nodrv
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_ACQUIRE
        rst $08
        db NEXTZXOS_M_DRVAPI
        ld a,ED_ERR_BUSY
        ret c
        ld a,1
        ld (ed_acquired),a
        ld hl,ed_io
        call gp_init
        xor a
        ld (ed_no_read),a
        ld (ed_no_write),a
        ; fall through

; ed_open_banks: only the mirror banks (ed_open does it too). For editing
; offline: set ed_no_read and ed_no_write first.
ed_open_banks:
        ld hl,ed_banks
        ld b,ED_BANKS
.bank:  push hl
        push bc
        call ed_alloc_bank
        pop bc
        pop hl
        jr nc,ed_nomem
        ld (hl),a
        inc hl
        ld a,(ed_bank_count)
        inc a
        ld (ed_bank_count),a
        djnz .bank
        ld b,ED_BANKS               ; cleared: a mirror never read is zeros
.clear: ld a,b
        dec a
        call ed_map
        ld hl,ED_WINDOW
        ld de,ED_WINDOW + 1
        ld (hl),0
        push bc
        ld bc,8191
        ldir
        pop bc
        djnz .clear
        or a
        ret
ed_nodrv: ld a,1                     ; offline until a call says otherwise
        ld (ed_no_read),a
        ld (ed_no_write),a
        ld a,ED_ERR_DRIVER
        scf
        ret
ed_nomem: ld a,ED_ERR_MEMORY
        scf
        ret

; ed_close: the banks freed and GOLEM.DRV released (whatever was done).
ed_close:
        ld a,(ed_bank_count)
        or a
        jr z,.freed
        ld b,a
        ld hl,ed_banks
.free:  ld a,(hl)
        inc hl
        push hl
        push bc
        call ed_free_bank
        pop bc
        pop hl
        djnz .free
        xor a
        ld (ed_bank_count),a
.freed: ld a,(ed_acquired)
        or a
        ret z
        xor a
        ld (ed_acquired),a
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_RELEASE
        rst $08
        db NEXTZXOS_M_DRVAPI
        or a
        ret

; Out: carry set and A = bank on success (+3DOS)
ed_alloc_bank:
        ld hl,$0001
        exx
        ld de,ED_IDE_BANK
        ld c,7
        rst $08
        db ED_M_P3DOS
        ld a,e
        ret

ed_free_bank:
        ld e,a
        ld hl,$0003
        exx
        ld de,ED_IDE_BANK
        ld c,7
        rst $08
        db ED_M_P3DOS
        ret

; ed_map: A = mirror bank (0-2) in MMU3. Keeps BC, DE, HL.
ed_map:
        push hl
        push bc
        ld hl,ed_banks
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld l,(hl)
        ld bc,ED_NEXTREG_SELECT
        ld a,ED_NXR_MMU3
        out (c),a
        inc b
        out (c),l
        pop bc
        pop hl
        ret

; ed_region_ptr: A = region -> HL = its entry. Keeps BC, DE.
ed_region_ptr:
        add a,a
        add a,a
        add a,a
        ld hl,ed_regions
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ret

; ed_mirror: A = region, HL = offset -> HL = the byte in the mirror, its bank
; mapped. Keeps BC, DE. A memory timbre not read yet is read first.
ed_mirror:
        cp RG_TIMBRES_LO
        jr c,ed_mirror_raw
        cp RG_TIMBRES_HI + 1
        call c,ed_tensure
        ; fall through

; ed_mirror_raw: as ed_mirror, as the mirror has it.
ed_mirror_raw:
        push de
        push hl
        call ed_region_ptr
        ld de,R_BANK
        add hl,de
        ld a,(hl)
        inc hl
        call ed_map
        ld e,(hl)
        inc hl
        ld d,(hl)
        pop hl
        add hl,de
        pop de
        ret

; ed_tensure: A = RG_TIMBRES_LO or _HI, HL = offset: that memory timbre read
; into the mirror (and into the copy as loaded) unless it has been already.
; Keeps AF, BC, DE, HL. If the Golem fails, nothing more is read
; (ed_no_read), as when it does not answer at the start.
ed_tensure:
        push af
        push bc
        push de
        push hl
        call ed_tbit                ; HL = its bit's byte, A = the mask
        call ed_mark                ; marked first: once, whatever happens
        jr nz,.done
        pop hl
        pop de
        pop bc
        pop af
        push af
        push bc
        push de
        push hl
        ld l,0                      ; the timbre's page
        ld (ed_toff_t),hl
        ld (ed_trg),a
        call ed_set_addr
        ld a,(ed_trg)
        ld hl,(ed_toff_t)
        call ed_mirror_raw
        ex de,hl
        ld bc,ED_TIMBRE_SIZE
        call ed_do_read
        jr nc,.orig
        call ed_stop_reading
        jr .done
.orig:  ld a,(ed_trg)               ; the copy as loaded: banks 3, 4
        sub RG_TIMBRES_LO - 1
        ld (ed_tb),a
        ld hl,(ed_toff_t)
        ld de,M_TIMBRES
        add hl,de
        ld b,8                      ; 8 x 32 bytes, through ed_tbuf
.piece: push bc
        push hl
        ld a,(ed_tb)
        call ed_map
        ld de,ed_tbuf
        ld bc,32
        ldir
        ld a,(ed_tb)
        add a,2
        call ed_map
        pop de
        push de
        ld hl,ed_tbuf
        ld bc,32
        ldir
        pop hl
        ld bc,32
        add hl,bc
        pop bc
        djnz .piece
.done:  pop hl
        pop de
        pop bc
        pop af
        ret

; ed_tbit: A = RG_TIMBRES_LO or _HI, HL = offset -> HL = the timbre's byte in
; ed_tloaded, A = its mask.
ed_tbit:
        sub RG_TIMBRES_LO
        rrca
        rrca
        rrca                        ; 0 or 32
        add a,h
        ld hl,ed_tloaded
        jp ed_bit

; ed_get: A = region, HL = offset -> A = the byte (from the mirror).
ed_get:
        call ed_mirror
        ld a,(hl)
        ret

; ed_set_addr: A = region, HL = offset: area 00 and its address in ed_req.
ed_set_addr:
        push hl
        call ed_region_ptr
        pop de
        ld a,(hl)
        add a,e
        ld (ed_req + GP_REQ_ADDRESS),a
        inc hl
        ld a,(hl)
        adc a,d
        ld (ed_req + GP_REQ_ADDRESS + 1),a
        inc hl
        ld a,(hl)
        adc a,0
        ld (ed_req + GP_REQ_ADDRESS + 2),a
        xor a
ed_set_area:                        ; A = area; flags 0
        ld (ed_req + GP_REQ_AREA),a
        xor a
        ld (ed_req + GP_REQ_FLAGS),a
        ret

; ---------------------------------------------------------------------------
; Transfers: ed_req's area and address set; DE = data, BC = length (1-256).
ed_do_read:
        ld a,(ed_no_read)           ; offline, or a Golem that cannot answer:
        or a                        ; nothing is read (NC)
        ret nz
        ld (ed_req + GP_REQ_DATA),de
        ld (ed_req + GP_REQ_LENGTH),bc
        ld hl,ed_req
        call gp_read
        jr ed_wait

ed_do_write:
        ld a,(ed_no_write)          ; offline: nothing is written (NC)
        or a
        ret nz
        ld (ed_req + GP_REQ_DATA),de
        ld (ed_req + GP_REQ_LENGTH),bc
        ld hl,ed_req
        call gp_write
        ; fall through

; Waits for the operation, a frame at a time. In: carry and A = error if the
; call itself refused it.
ed_wait:
        ret c
.frame: ld a,$7f                    ; CAPS SHIFT + SPACE stops
        in a,($fe)
        rra
        jr c,.go
        ld a,$fe
        in a,($fe)
        rra
        jr nc,.stop
.go:    ei
        halt
        ld b,4                      ; 64 bytes a frame: the cable's speed
        call gp_update
        cp GP_BUSY
        jr z,.frame
        cp GP_DONE
        ret z
        call gp_result
        ld (ed_detail),de
        ld a,b
        scf
        ret
.stop:  ld hl,ed_io                 ; the operation abandoned
        call gp_init
        ld a,ED_ERR_STOPPED
        scf
        ret

; (ed_progress), if not 0, is called with HL = bytes (or names) done so far.
ed_tell_progress:
        ld hl,(ed_progress)
        ld a,h
        or l
        ret z
        push hl
        ld hl,(ed_done_bytes)
        ret

; ---------------------------------------------------------------------------
; ed_read_all: the whole mirror read from the Golem (ED_READ_TOTAL bytes, 256
; at a time), then the ROM set (ed_cm).
ed_read_all:
        ld hl,0
        ld (ed_done_bytes),hl
        ld hl,ed_tloaded            ; no memory timbre (nor name) read yet
        ld b,16
.t:     ld (hl),0
        inc hl
        djnz .t
        xor a
.region:
        ld (ed_ra),a
        call ed_read_region
        ret c
        ld a,(ed_ra)
        inc a
        cp RG_TIMBRES_LO
        jr c,.region
        ; fall through

; ed_read_romset: ed_cm = 1 with the CM-32L ROM set (setting 00 21 = 2), else 0.
ed_read_romset:
        ld a,GP_AREA_SETTINGS
        call ed_set_area
        ld hl,$0021
        ld (ed_req + GP_REQ_ADDRESS),hl
        xor a
        ld (ed_req + GP_REQ_ADDRESS + 2),a
        ld de,ed_value
        ld bc,1
        call ed_do_read
        ret c
        ld a,(ed_value)
        ld (ed_romset),a
        sub 2
        jr z,.cm
        ld a,-1
.cm:    inc a
        ld (ed_cm),a
        or a
        ret

; ---------------------------------------------------------------------------
; ed_set_rom: A = ROM set (0 old MT-32, 1 new MT-32, 2 CM-32L): the Golem's
; SET_ROM, waiting for READY (the ROMs are loaded from the Pi's card; up to
; 30 s). The MT-32 restarts: read everything again afterwards (ed_read_all).
; ERROR 05: the Golem does not have those ROMs.
ED_CTL_FRAMES   equ 1500
ED_PARAM_FRAMES equ 50

ed_set_rom:
        ld (ed_ctl + 8),a
        ld hl,ED_CTL_FRAMES
        ld bc,$0201                 ; SET_ROM, one byte
        call ed_control
        ret c
        ld hl,ed_rn_bits            ; other ROMs, other names
        ld b,ED_ROM_TIMBRES / 8
.forget:
        ld (hl),0
        inc hl
        djnz .forget
        or a
        ret

; ed_engine_mt32: the MT-32 engine on, as .mt32 does before playing (#76).
; The Golem reads and writes its MT-32 whatever engine is active: with
; FluidSynth on, the editor worked but every note was a piano (1.4.0 test).
; A short question first
; (SET_PARAM, 1 s), so a Golem that does not answer costs one second, not
; the 30 s an engine switch may take; a firmware without SET_PARAM answers
; ERROR, which is still a Golem. Already active: READY at once, nothing
; restarts. Carry: A = the error (the read that follows decides).
ed_engine_mt32:
        ld bc,$007f                 ; parameter 0, only asked
        call ed_set_param
        jr nc,.golem
        cp ED_ERR_NOANSWER
        scf
        ret z
        cp ED_ERR_STOPPED
        scf
        ret z
.golem: xor a                       ; 0: MT-32
        ld (ed_ctl + 8),a
        ld hl,ED_CTL_FRAMES
        ld bc,$0101                 ; SET_SYNTH, one byte
        jp ed_control

; ed_set_param: B = parameter, C = value ($7F: only asked) -> A = its value
; now; the Golem's SET_PARAM (docs/mt32-pi-control.md). An older firmware
; answers ERROR 03.
ed_set_param:
        ld a,b
        ld (ed_ctl + 8),a
        ld a,c
        ld (ed_ctl + 9),a
        ld hl,ED_PARAM_FRAMES
        ld bc,$0502                 ; SET_PARAM, two bytes
        call ed_control
        ret c
        ld a,(ed_cval)
        ret

; ed_control: B = command, C = bytes of payload (at ed_ctl + 8), HL = frames
; to wait: a control request to the Golem, waiting for READY (carry: A =
; ERROR's code, or ED_ERR_*). ed_cerr, ed_cval: READY's first two bytes.
ed_control:
        ld (ed_left),hl
        ld a,(ed_no_read)
        or a
        ld a,ED_ERR_NOANSWER
        scf
        ret nz
        ld a,b
        ld (ed_ctl + 7),a
        ld a,(ed_ctl + 6)           ; a new transaction
        inc a
        and $7f
        ld (ed_ctl + 6),a
        ld hl,ed_ctl + 8
        ld b,0
        add hl,bc
        ld (hl),$f7
        ld hl,9
        add hl,bc
        ex de,hl
        xor a
        ld (ed_cpos),a
        ld (ed_cdone),a
        ld hl,ed_ctl
        call ed_drv_write
        ret c
.frame: ld hl,ed_fbuf               ; what came back, 16 bytes at a time
        ld de,MT32_MAX_READ
        push ix
        push hl
        pop ix
        ld c,MT32_DRIVER_ID
        ld b,MT32_FN_READ
        rst $08
        db NEXTZXOS_M_DRVAPI
        pop ix
        jr c,.noans
        ld hl,ed_fbuf
.byte:  ld a,b
        or c
        jr z,.wait
        ld a,(hl)
        inc hl
        push hl
        push bc
        call ed_ctl_feed
        pop bc
        pop hl
        dec bc
        ld a,(ed_cdone)
        or a
        jr z,.byte
        dec a                       ; 1 READY, 2 ERROR
        ret z
.error: ld a,(ed_cerr)
        scf
        ret
.wait:  ld a,$7f                    ; CAPS SHIFT + SPACE stops
        in a,($fe)
        rra
        jr c,.go
        ld a,$fe
        in a,($fe)
        rra
        ld a,ED_ERR_STOPPED
        ccf
        ret c
.go:    ei
        halt
        ld hl,(ed_left)
        dec hl
        ld (ed_left),hl
        ld a,h
        or l
        jr nz,.frame
.noans: ld a,ED_ERR_NOANSWER
        scf
        ret

; ed_ctl_feed: A = a byte from the Golem; a frame for our request sets ed_cdone
; (1 READY, 2 ERROR with ed_cerr).
ed_ctl_feed:
        ld c,a
        cp $f0
        jr nz,.not_start
        ld a,1
        ld (ed_cpos),a
        ret
.not_start:
        ld a,(ed_cpos)
        or a
        ret z
        cp 7
        jr nc,.body
        ld hl,ed_ctl                ; the header and our transaction
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,c
        cp (hl)
        jr nz,.drop
.next:  ld hl,ed_cpos
        inc (hl)
        ret
.body:  cp 7
        jr nz,.cmd
        ld a,c
        ld (ed_crr),a               ; ACCEPTED, READY or ERROR
        jr .next
.cmd:   cp 8
        jr nz,.data
        ld a,(ed_ctl + 7)
        cp c
        jr nz,.drop
        jr .next
.data:  ld a,c
        cp $f7
        jr z,.end
        ld a,(ed_cpos)
        cp 10
        jr z,.val
        cp 9
        jr nz,.next
        ld a,c
        ld (ed_cerr),a              ; the first data byte: the error's code
        jr .next
.val:   ld a,c
        ld (ed_cval),a              ; the second
        jr .next
.end:   ld a,(ed_crr)
        cp $41
        ld b,1
        jr z,.done
        cp $42
        jr nz,.drop
        inc b
.done:  ld a,b
        ld (ed_cdone),a
.drop:  xor a
        ld (ed_cpos),a
        ret

; ed_drv_write: HL = bytes, DE = how many, through GOLEM.DRV WRITE.
ed_drv_write:
        ld a,(ed_no_write)
        or a
        ret nz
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
        ld a,ED_ERR_DRIVER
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

; ed_read_region: A = region, read whole into the mirror (ed_done_bytes grows).
ed_read_region:
        ld (ed_rg),a
        call ed_region_ptr
        inc hl
        inc hl
        inc hl
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (ed_left),de
        ld hl,0
        ld (ed_off),hl
.piece: ld hl,(ed_left)
        ld a,h
        or l
        ret z
        ld bc,256
        ld a,h
        or a
        jr nz,.full
        ld c,l
        ld b,a
.full:  sbc hl,bc
        ld (ed_left),hl
        ld (ed_chunk),bc
        ld a,(ed_rg)
        ld hl,(ed_off)
        call ed_set_addr
        ld a,(ed_rg)
        ld hl,(ed_off)
        call ed_mirror
        ex de,hl
        ld bc,(ed_chunk)
        call ed_do_read
        ret c
        ld bc,(ed_chunk)
        ld hl,(ed_off)
        add hl,bc
        ld (ed_off),hl
        ld hl,(ed_done_bytes)
        add hl,bc
        ld (ed_done_bytes),hl
        call ed_tell_progress
        jr .piece

; ed_rom_names: the names of the 192 ROM timbres (area 04) into M_ROMNAMES;
; one the Golem does not have (ERROR 08) is "----------". The progress hook
; gets HL = names read.
ed_rom_names:
        ld hl,0
        ld (ed_done_bytes),hl
.name:  ld a,GP_AREA_MT32_ROM
        call ed_set_area
        ld a,(ed_done_bytes)        ; address n << 8
        ld (ed_req + GP_REQ_ADDRESS + 1),a
        xor a
        ld (ed_req + GP_REQ_ADDRESS),a
        ld (ed_req + GP_REQ_ADDRESS + 2),a
        call ed_rom_name_ptr        ; HL = where it goes, bank 0 mapped
        ex de,hl
        ld bc,10
        call ed_do_read
        jr nc,.got
        cp $08
        scf
        ret nz
        call ed_rom_name_ptr
        ld b,10
.blank: ld (hl),'-'
        inc hl
        djnz .blank
.got:   ld hl,(ed_done_bytes)
        inc hl
        ld (ed_done_bytes),hl
        call ed_tell_progress
        ld a,(ed_done_bytes)
        cp ED_ROM_TIMBRES
        jr c,.name
        ld hl,ed_rn_bits            ; all names known
        ld b,ED_ROM_TIMBRES / 8
.mark:  ld (hl),$ff
        inc hl
        djnz .mark
        or a
        ret

; ed_rom_name_load: A = ROM timbre: its name read unless it is known already.
ed_rom_name_load:
        ld (ed_rn),a
        ld hl,ed_rn_bits
        call ed_bit
        and (hl)
        ret nz
        ld a,GP_AREA_MT32_ROM
        call ed_set_area
        ld a,(ed_rn)
        ld (ed_req + GP_REQ_ADDRESS + 1),a
        xor a
        ld (ed_req + GP_REQ_ADDRESS),a
        ld (ed_req + GP_REQ_ADDRESS + 2),a
        ld a,(ed_rn)
        call ed_rom_name_at
        ex de,hl
        ld bc,10
        call ed_do_read
        jr nc,.got
        cp $08
        scf
        ret nz
        ld a,(ed_rn)
        call ed_rom_name_at
        ld b,10
.blank: ld (hl),'-'
        inc hl
        djnz .blank
.got:   ld a,(ed_rn)
        ld hl,ed_rn_bits
        call ed_bit
        or (hl)
        ld (hl),a
        or a
        ret

; ed_rom_name_ptr: (ed_done_bytes) = n -> HL = its name in M_ROMNAMES.
ed_rom_name_ptr:
        ld a,(ed_done_bytes)
        ; fall through
ed_rom_name_at:                     ; A = ROM timbre
        ld l,a
        ld h,0
        add hl,hl                   ; x 10
        ld e,l
        ld d,h
        add hl,hl
        add hl,hl
        add hl,de
        ld de,M_ROMNAMES
        add hl,de
        xor a
        jp ed_map

; ed_name: A = group (0 A, 1 B, 2 memory, 3 rhythm), C = number -> HL =
; ed_name_buf, the timbre's 10 characters. ROM names need ed_rom_names first.
ed_name:
        cp 2
        jr z,.memory
        ld b,a                      ; ROM: n, 64 + n or 128 + n
        ld a,c
        dec b
        jp m,.rom
        add a,64
        dec b
        jp m,.rom
        add a,64
.rom:   push af
        call ed_rom_name_load       ; a failure leaves the name as it is
        pop af
        call ed_rom_name_at
        jr .copy
.memory:
        call ed_tname
.copy:  ld de,ed_name_buf
        ld bc,10
        ldir
        ld hl,ed_name_buf
        ret

; ed_tname: C = memory timbre -> HL = its name in the mirror, mapped: only
; the name read (10 bytes) if the timbre has not been (the browser shows 64).
; Keeps BC, DE.
ed_tname:
        push bc
        push de
        call ed_timbre_at
        push af
        push hl
        call ed_tbit
        ld b,a
        and (hl)                    ; the whole timbre read: it is there
        jr nz,.raw
        ld de,8                     ; ed_tnamed
        add hl,de
        ld a,b
        call ed_mark
        jr nz,.raw
        pop hl
        pop af
        push af
        push hl
        call ed_set_addr
        pop hl
        pop af
        push af
        push hl
        call ed_mirror_raw
        ex de,hl
        ld bc,10
        call ed_do_read
        call c,ed_stop_reading
.raw:   pop hl
        pop af
        pop de
        pop bc
        jp ed_mirror_raw

; ed_mark: HL = bit's byte, A = mask: NZ if it was set already or nothing is
; read (ed_no_read); then set.
ed_mark:
        ld b,a
        and (hl)
        ret nz
        ld a,b
        or (hl)
        ld (hl),a
        ld a,(ed_no_read)
        or a
        ret

ed_stop_reading:
        ld a,1
        ld (ed_no_read),a
        ret

; ed_timbre_ptr: C = memory timbre (0-63) -> HL = it in the mirror, mapped.
ed_timbre_ptr:
        call ed_timbre_at
        jp ed_mirror

; ed_timbre_at: C = memory timbre -> A = region, HL = offset. Keeps BC.
ed_timbre_at:
        ld a,c
        and 31
        ld h,a
        ld l,0
        ld a,c
        rlca
        rlca
        rlca
        and 1
        add a,RG_TIMBRES_LO
        ret

; ---------------------------------------------------------------------------
; Changes since loading: a copy of the system and the parts (with the rhythm
; keys) taken by ed_snapshot, compared with the mirror.
M_ORIG_SYS      equ ED_WINDOW + $1600
M_ORIG_PARTS    equ ED_WINDOW + $1620

ed_snapshot:
        xor a
        call ed_map
        ld hl,M_SYSTEM
        ld de,M_ORIG_SYS
        ld bc,23
        ldir
        ld hl,M_PARTS
        ld de,M_ORIG_PARTS
        ld bc,PARTS_SIZE
        ldir
        ld hl,ed_tdirty             ; no timbre written since
        ld b,8
.clean: ld (hl),0
        inc hl
        djnz .clean
        ld a,1                      ; the timbres: banks 1, 2 to 3, 4
        call .bank
        ld a,2
.bank:  ld (ed_sb),a
        ld hl,M_TIMBRES
.page:  push hl
        ld a,(ed_sb)
        call ed_map
        ld de,ed_buf
        ld bc,256
        ldir
        ld a,(ed_sb)
        add a,2
        call ed_map
        pop de
        push de
        ld hl,ed_buf
        ld bc,256
        ldir
        pop hl
        inc h
        ld a,h
        cp high (M_TIMBRES + 8192)
        jr c,.page
        ret

; ed_is_changed: A = region, HL = offset, B = bytes (1-255) -> NZ if any of
; them differs from the snapshot. Kept: the system, the parts and the memory
; timbres; Z for the other regions.
ed_is_changed:
        cp RG_TIMBRES_LO
        jr c,.small
        cp RG_TIMBRES_HI + 1
        jr nc,.same
        sub RG_TIMBRES_LO - 1       ; banks 1 or 2, the copy 2 further on
        ld c,a
        ld de,M_TIMBRES
        add hl,de
.tcmp:  ld a,c
        call ed_map
        ld e,(hl)
        ld a,c
        add a,2
        call ed_map
        ld a,(hl)
        cp e
        ret nz
        inc hl
        djnz .tcmp
        xor a
        ret
.small: cp RG_PARTS + 1
        jr nc,.same
        push af
        call ed_mirror
        pop af
        ld de,M_ORIG_SYS - M_SYSTEM
        or a
        jr z,.delta
        ld de,M_ORIG_PARTS - M_PARTS
.delta: push hl
        add hl,de
        ex de,hl
        pop hl
.cmp:   ld a,(de)
        cp (hl)
        ret nz
        inc hl
        inc de
        djnz .cmp
.same:  xor a
        ret

; ed_count_changed: HL = bytes of the system and the parts that differ from
; the snapshot, plus the memory timbres written since.
ed_count_changed:
        xor a
        call ed_map
        ld hl,0
        ld (ed_nchg),hl
        ld hl,M_SYSTEM
        ld de,M_ORIG_SYS
        ld bc,23
        call .run
        ld hl,M_PARTS
        ld de,M_ORIG_PARTS
        ld bc,PARTS_SIZE
        call .run
        ld hl,ed_tdirty             ; and the timbres written
        ld c,8
.byte:  ld a,(hl)
        ld b,8
.bit:   rrca
        jr nc,.nobit
        push hl
        ld hl,(ed_nchg)
        inc hl
        ld (ed_nchg),hl
        pop hl
.nobit: djnz .bit
        inc hl
        dec c
        jr nz,.byte
        ld hl,(ed_nchg)
        ret
.run:   ld a,(de)
        cp (hl)
        jr z,.next
        push hl
        ld hl,(ed_nchg)
        inc hl
        ld (ed_nchg),hl
        pop hl
.next:  inc hl
        inc de
        dec bc
        ld a,b
        or c
        jr nz,.run
        ret

; ---------------------------------------------------------------------------
; Writing

; ed_put: A = region, HL = offset, C = value.
ed_put:
        ld b,a
        ld a,c
        ld (ed_value),a
        ld a,b
        ld de,ed_value
        ld bc,1
        ; fall through

; ed_put_block: A = region, HL = offset, DE = source (not in MMU3), BC =
; length (1-256, inside the region). Written to the Golem, then the mirror.
; A part whose group, timbre or key shift changes reloads its timbre: its
; temporary timbre is read back. A memory timbre written is also written to
; the temporary timbre of each part that uses it (Munt does not refresh them).
ed_put_block:
        ld (ed_rg),a
        ld (ed_off),hl
        ld (ed_src),de
        ld (ed_len),bc
        cp RG_TIMBRES_LO            ; a memory timbre: read before it is
        jr c,.write                 ; written, unless it is written whole
        ld a,l
        or a
        jr nz,.ensure
        ld a,b
        or a
        jr nz,.whole
        ld a,c
        cp ED_TIMBRE_SIZE
        jr c,.ensure
.whole: ld a,(ed_rg)
        call ed_tbit
        or (hl)
        ld (hl),a
        jr .write
.ensure:
        ld a,(ed_rg)
        ld hl,(ed_off)
        call ed_tensure
.write: ld a,(ed_rg)
        ld hl,(ed_off)
        call ed_set_addr
        ld de,(ed_src)
        ld bc,(ed_len)
        call ed_do_write
        ret c
        ld a,(ed_rg)
        ld hl,(ed_off)
        call ed_mirror
        ex de,hl
        ld hl,(ed_src)
        ld bc,(ed_len)
        ldir
        ld a,(ed_rg)
        cp RG_PARTS
        jr z,ed_after_parts
        cp RG_TIMBRES_LO
        ccf
        ret nc
        jp ed_after_timbre

; Parts 1-8 whose bytes 0-2 were written: their temporary timbre read back.
ed_after_parts:
        ld c,0
.part:  ld a,c
        add a,a
        add a,a
        add a,a
        add a,a
        ld e,a
        ld d,0                      ; DE = 16p
        ld hl,(ed_off)
        push bc
        ld bc,(ed_len)
        add hl,bc                   ; end of the write
        pop bc
        or a
        sbc hl,de
        jr c,.no                    ; ends before the part
        jr z,.no
        inc de
        inc de
        inc de
        ld hl,(ed_off)
        or a
        sbc hl,de
        jr nc,.no                   ; starts after byte 2
        ld a,(ed_bulk)              ; loading a file: only noted (syx_load
        or a                        ; reloads at the end)
        jr nz,.note
        push bc
        ld a,c
        call ed_reload_ttemp
        pop bc
        ret c
.no:    inc c
        ld a,c
        cp 8
        jr c,.part
        or a
        ret
.note:  push bc
        ld a,c
        ld hl,ed_reload
        call ed_bit
        or (hl)
        ld (hl),a
        pop bc
        jr .no

; ed_reload_ttemp: A = part (0-7): its temporary timbre read from the Golem.
ed_reload_ttemp:
        call ed_ttemp_off
        push hl
        ld a,RG_TTEMP
        call ed_set_addr
        pop hl
        ld a,RG_TTEMP
        call ed_mirror
        ex de,hl
        ld bc,ED_TIMBRE_SIZE
        jp ed_do_read

; ed_ttemp_off: A = part -> HL = A x 246. Keeps C.
ed_ttemp_off:
        ld hl,0
        or a
        ret z
        ld de,ED_TIMBRE_SIZE
        ld b,a
.m:     add hl,de
        djnz .m
        ret

; The memory timbre written goes also to the parts that use it.
ed_after_timbre:
        ld a,(ed_rg)
        sub RG_TIMBRES_LO
        rrca
        rrca
        rrca                        ; 0 or 32
        ld b,a
        ld a,(ed_off + 1)
        add a,b
        ld (ed_tn),a
        ld hl,ed_tdirty             ; written since the snapshot
        call ed_bit
        or (hl)
        ld (hl),a
        ld a,(ed_bulk)              ; loading a file: syx_load sees to the
        or a                        ; parts at the end
        ret nz
        ld a,(ed_off)               ; offset in the timbre
        cp ED_TIMBRE_SIZE
        ret nc                      ; the padding: no part has it
        ld (ed_toff),a
        ld b,a
        ld a,ED_TIMBRE_SIZE
        sub b
        ld c,a                      ; room to the end of the timbre
        ld hl,(ed_len)
        ld a,h
        or a
        jr nz,.cut
        ld a,l
        cp c
        jr c,.fits
.cut:   ld l,c
        ld h,0
.fits:  ld (ed_len2),hl
        ld c,0
.part:  push bc
        ld a,c
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld a,RG_PARTS
        ld h,0
        call ed_mirror
        ld a,(hl)
        cp 2                        ; group: memory
        jr nz,.no
        inc hl
        ld a,(ed_tn)
        cp (hl)
        jr nz,.no
        pop bc
        push bc
        ld a,c
        call ed_ttemp_off
        ld a,(ed_toff)
        ld e,a
        ld d,0
        add hl,de
        push hl
        ld a,RG_TTEMP
        call ed_set_addr
        ld de,(ed_src)
        ld bc,(ed_len2)
        call ed_do_write
        pop hl
        jr c,.fail
        ld a,RG_TTEMP
        call ed_mirror
        ex de,hl
        ld hl,(ed_src)
        ld bc,(ed_len2)
        ldir
.no:    pop bc
        inc c
        ld a,c
        cp 8
        jr c,.part
        or a
        ret
.fail:  pop bc
        ret

; ed_copy_rom: A = ROM timbre (0-191), C = memory timbre (0-63): the preset
; copied to the memory timbre (and to the parts that use it).
ed_copy_rom:
        ld b,a
        push bc
        ld a,GP_AREA_MT32_ROM
        call ed_set_area
        ld a,b
        ld (ed_req + GP_REQ_ADDRESS + 1),a
        xor a
        ld (ed_req + GP_REQ_ADDRESS),a
        ld (ed_req + GP_REQ_ADDRESS + 2),a
        ld de,ed_buf
        ld bc,ED_TIMBRE_SIZE
        call ed_do_read
        pop bc
        ret c
        ; fall through

; ed_put_timbre: C = memory timbre, ed_buf = its 246 bytes.
ed_put_timbre:
        call ed_timbre_at
        ld de,ed_buf
        ld bc,ED_TIMBRE_SIZE
        jp ed_put_block

; ed_get_timbre: C = memory timbre -> ed_buf = its 246 bytes (from the mirror).
ed_get_timbre:
        call ed_timbre_ptr
        ld de,ed_buf
        ld bc,ED_TIMBRE_SIZE
        ldir
        ret

; ---------------------------------------------------------------------------
; Files: .SYX (DT1 messages to unit 17) and .MID (SMF 0 with them at the
; start). A = what: 0 the song's set-up (system, parts, rhythm keys and the
; memory timbres they use), 1 everything. HL = name (zero-terminated).
;
; The order: memory timbres, patch memory, parts and rhythm, system; so a
; part reloads its timbre after the timbre has arrived.

syx_save:
        ld (ed_what),a
        call ed_fcreate
        ret c
        xor a
        ld (ed_dry),a
        ld hl,ed_fwrite
        ld (ed_sink),hl
        call ed_dump
        jp ed_fclose_keep

; .MID: PPQN 500 at 120 bpm, so a tick is a millisecond. Each SysEx is followed
; by the time it takes on the cable (31250 baud) plus 40 ms, as gseq.py
; --sysex-gap; the track ends one empty 4/4 bar after the bar where the music
; can start.
MID_GAP         equ 40
MID_BAR         equ 2000

mid_save:
        ld (ed_what),a
        call ed_fcreate
        ret c
        ld a,1                      ; first pass: the track's length
        ld (ed_dry),a
        ld hl,0
        ld (ed_count),hl
        call mid_track
        jp c,ed_fclose_keep
        ld hl,(ed_count)
        ld a,h
        ld (mid_header + 20),a
        ld a,l
        ld (mid_header + 21),a
        xor a
        ld (ed_dry),a
        ld hl,mid_header
        ld bc,22
        call ed_fwrite
        call nc,mid_track
        jp ed_fclose_keep

mid_track:
        ld hl,0
        ld (ed_delta),hl
        ld (ed_time),hl
        ld hl,mid_start
        ld bc,mid_start_end - mid_start
        call ed_fwrite
        ret c
        ld hl,mid_sink
        ld (ed_sink),hl
        call ed_dump
        ret c
        ld hl,(ed_time)             ; the music can start here
        ld de,(ed_delta)
        or a
        sbc hl,de
        ld (ed_last),hl             ; time of the last SysEx
        ld hl,0
        ld de,MID_BAR
.bar:   push hl
        ld bc,(ed_time)
        or a
        sbc hl,bc
        pop hl
        jr nc,.round                ; HL >= start: the bar's end
        add hl,de
        jr .bar
.round: add hl,de                   ; and an empty bar
        ld de,(ed_last)
        or a
        sbc hl,de
        call mid_varlen
        ret c
        ld hl,mid_end
        ld bc,3
        jp ed_fwrite

; The sink for .MID: HL = DT1 message, BC = its length.
mid_sink:
        ld (ed_mptr),hl
        ld (ed_mlen),bc
        ld hl,(ed_delta)
        call mid_varlen
        ret c
        ld hl,(ed_mptr)             ; F0
        ld bc,1
        call ed_fwrite
        ret c
        ld hl,(ed_mlen)
        dec hl
        call mid_varlen
        ret c
        ld hl,(ed_mptr)
        inc hl
        ld bc,(ed_mlen)
        dec bc
        call ed_fwrite
        ret c
        ld hl,(ed_mlen)             ; next delta: ceil(len x 8 / 25) + 40
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,24
        add hl,de
        ld de,MID_GAP - 1
        ld bc,-25
.div:   inc de
        add hl,bc
        jr c,.div
        ld (ed_delta),de
        ld hl,(ed_time)
        add hl,de
        ld (ed_time),hl
        or a
        ret

; mid_varlen: HL (0-65535) written as a MIDI variable-length number.
mid_varlen:
        ld a,h
        rlca
        rlca
        and 3
        ld (ed_vl),a                ; bits 14-15
        ld a,l
        and $7f
        ld (ed_vl + 2),a            ; bits 0-6
        add hl,hl
        ld a,h
        and $7f
        ld (ed_vl + 1),a            ; bits 7-13
        ld hl,ed_vl
        ld bc,3
        ld a,(hl)
        or a
        jr nz,.three
        inc hl
        dec c
        ld a,(hl)
        or a
        jr nz,.two
        inc hl
        dec c
        jp ed_fwrite
.three: set 7,(hl)
        ld a,(ed_vl + 1)
        or $80
        ld (ed_vl + 1),a
        jp ed_fwrite
.two:   set 7,(hl)
        jp ed_fwrite

; ed_dump: the DT1 messages of (ed_what), each to (ed_sink).
ed_dump:
        ld a,(ed_what)
        or a
        jr z,.setup
        ld c,0
.all:   push bc
        call ed_dt1_timbre
        pop bc
        ret c
        inc c
        ld a,c
        cp 64
        jr c,.all
        ld hl,0
.patch: push hl
        ld a,RG_PATCHES
        ld bc,256
        call ed_dt1
        pop hl
        ret c
        inc h
        ld a,h
        cp 4
        jr c,.patch
        jr .parts
.setup: call ed_used
        ld c,0
.used:  ld a,c
        call ed_is_used
        jr z,.unused
        push bc
        call ed_dt1_timbre
        pop bc
        ret c
.unused:
        inc c
        ld a,c
        cp 64
        jr c,.used
.parts: ld a,RG_PARTS
        ld hl,0
        ld bc,256
        call ed_dt1
        ret c
        ld a,RG_PARTS
        ld hl,256
        ld bc,PARTS_SIZE - 256
        call ed_dt1
        ret c
        ld a,RG_SYSTEM
        ld hl,0
        ld bc,23
        jr ed_dt1

ed_dt1_timbre:                      ; C = memory timbre
        call ed_timbre_at
        ld bc,ED_TIMBRE_SIZE
        ; fall through

; ed_dt1: A = region, HL = offset, BC = length (1-256): a DT1 from the mirror
; built in ed_msg and given to (ed_sink) with HL = ed_msg, BC = its length.
ed_dt1:
        ld (ed_len),bc
        push hl
        push af
        call ed_set_addr
        pop af
        pop hl
        call ed_mirror
        ld de,ed_msg + 8
        ld bc,(ed_len)
        ldir
        ld hl,dt1_header            ; F0 41 10 16 12: DT1 to unit 17
        ld de,ed_msg
        ld bc,5
        ldir
        ld hl,ed_msg + 5
        ld a,(ed_req + GP_REQ_ADDRESS + 1)
        ld b,a                      ; bits 8-15
        ld a,(ed_req + GP_REQ_ADDRESS + 2)
        add a,a
        add a,a
        ld c,a
        ld a,b
        rlca
        rlca
        and 3
        or c
        and $7f
        ld (hl),a                   ; a2 = bits 14-20
        inc hl
        ld a,(ed_req + GP_REQ_ADDRESS)
        ld c,a
        ld a,b
        add a,a
        ld b,a
        ld a,c
        rlca
        and 1
        or b
        and $7f
        ld (hl),a                   ; a1 = bits 7-13
        inc hl
        ld a,c
        and $7f
        ld (hl),a                   ; a0
        ld hl,ed_msg + 5            ; checksum of address and data
        ld bc,(ed_len)
        inc bc
        inc bc
        inc bc
        xor a
.sum:   add a,(hl)
        inc hl
        dec bc
        ld e,a
        ld a,b
        or c
        ld a,e
        jr nz,.sum
        neg
        and $7f
        ld (hl),a
        inc hl
        ld (hl),$f7
        ld hl,(ed_len)
        ld bc,10
        add hl,bc
        ld b,h
        ld c,l
        ld hl,(ed_sink)
        push hl
        ld hl,ed_msg
        ret

; ed_used: ed_used = the memory timbres used by parts 1-8 (group memory) and
; by the rhythm keys (timbre 0-63).
ed_used:
        ld hl,ed_used_bits
        ld b,8
.clr:   ld (hl),0
        inc hl
        djnz .clr
        ld c,0
.part:  ld a,c
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld a,RG_PARTS
        call ed_mirror
        ld a,(hl)
        cp 2
        jr nz,.pnext
        inc hl
        ld a,(hl)
        and 63
        call ed_set_used
.pnext: inc c
        ld a,c
        cp 8
        jr c,.part
        ld c,0
.key:   ld l,c
        ld h,0
        add hl,hl
        add hl,hl
        ld de,9 * 16
        add hl,de
        ld a,RG_PARTS
        call ed_mirror
        ld a,(hl)
        cp 64
        call c,ed_set_used
        inc c
        ld a,c
        cp 85
        jr c,.key
        ret

; A = timbre (0-63): its bit set. Keeps C.
ed_set_used:
        call ed_used_bit
        or (hl)
        ld (hl),a
        ret

; A = timbre -> NZ if used. Keeps C.
ed_is_used:
        call ed_used_bit
        and (hl)
        ret

; A = timbre -> HL = its byte in ed_used_bits, A = its mask. Keeps C.
ed_used_bit:
        ld hl,ed_used_bits
        ; fall through

; ed_bit: A = n (0-255), HL = bit table -> HL = its byte, A = its mask. Keeps C.
ed_bit:
        ld b,a
        rrca
        rrca
        rrca
        and $1f
        add a,l
        ld l,a
        adc a,h
        sub l
        ld h,a
        ld a,b
        and 7
        ld b,a
        ld a,1
        ret z
.s:     add a,a
        djnz .s
        ret

; ---------------------------------------------------------------------------
; syx_load: HL = name. Each DT1 in the file is written to the Golem and the
; mirror, cut to the regions (bytes outside them are skipped and counted in
; ed_skipped, other SysEx too); then the system and the parts are read back
; (the Golem clips values as the MT-32 does).
syx_load:
        call ed_fopen_read
        ret c
        xor a
        ld (ed_fcnt),a
        ld (ed_skipped),a
        ld (ed_reload),a
        inc a
        ld (ed_bulk),a              ; the parts' timbres seen to at the end
        ld hl,0
        ld (ed_done_bytes),hl
.seek:  call ed_fgetc
        jr c,.end
        cp $f0
        jr nz,.seek
        ld hl,ed_msg
        ld (hl),a
        inc hl
        ld bc,1
.byte:  push hl
        push bc
        call ed_fgetc
        pop bc
        pop hl
        jr c,.trunc
        ld (hl),a
        inc hl
        inc bc
        cp $f7
        jr z,.message
        bit 7,a
        jr nz,.format
        ld a,b                      ; at most 512 bytes
        cp 2
        jr nc,.format
        jr .byte
.message:
        call syx_message
        jr c,.fail
        ld hl,(ed_done_bytes)       ; the progress: bytes of the file sent
        ld bc,(ed_mlen)
        add hl,bc
        ld (ed_done_bytes),hl
        call ed_tell_progress
        jr .seek
.end:   or a                        ; A = 0: the end of the file
        jr z,.eof
        scf
        jr .fail
.eof:   call ed_fclose_keep
        jr c,.out
        ld hl,0
        ld (ed_progress),hl
        ld a,RG_SYSTEM
        call ed_read_region
        jr c,.out
        ld a,RG_PARTS
        call ed_read_region
        jr c,.out
        call syx_parts
.out:   push af
        xor a
        ld (ed_bulk),a
        pop af
        ret
.trunc: or a
        jr nz,.fail1
.format:
        ld a,ED_ERR_FORMAT
.fail1: scf
.fail:  call ed_fclose_keep
        jr .out

; syx_parts: after a file, each part's temporary timbre as the Golem has it.
; A part on a memory timbre: its timbre chosen again (Munt then copies the
; memory timbre, as loaded, into it) and the mirror's copy made here, without
; reading it back. A part on a ROM timbre whose choice the file wrote: read
; back. (Writing a timbre one at a time instead sends every memory timbre
; also to the parts that use it, and reads each part back as it is written.)
syx_parts:
        xor a
.part:  ld (ed_pn),a
        add a,a
        add a,a
        add a,a
        add a,a
        ld l,a
        ld h,0
        ld (ed_poff),hl
        ld a,RG_PARTS
        call ed_mirror
        ld a,(hl)
        cp 2
        jr nz,.rom
        ld de,ed_buf                ; group, number, key shift: written again
        ld bc,3
        ldir
        ld a,(ed_buf + 1)
        ld (ed_tn),a
        ld a,RG_PARTS
        ld hl,(ed_poff)
        ld de,ed_buf
        ld bc,3
        call ed_put_block
        ret c
        ld a,(ed_tn)                ; the memory timbre, from the mirror:
        ld h,a                      ; through ed_buf (one bank at a time)
        ld l,0
        ld a,RG_TIMBRES_LO
        bit 5,h
        jr z,.lo
        res 5,h
        inc a
.lo:    call ed_mirror
        ld de,ed_buf
        ld bc,ED_TIMBRE_SIZE
        ldir
        ld a,(ed_pn)
        call ed_ttemp_off
        ld a,RG_TTEMP
        call ed_mirror
        ex de,hl
        ld hl,ed_buf
        ld bc,ED_TIMBRE_SIZE
        ldir
        jr .next
.rom:   ld a,(ed_pn)
        ld hl,ed_reload
        call ed_bit
        and (hl)
        jr z,.next
        ld a,(ed_pn)
        call ed_reload_ttemp
        ret c
.next:  ld a,(ed_pn)
        inc a
        cp 8
        jr c,.part
        or a
        ret

; syx_message: ed_msg, BC = its length (F0 ... F7).
syx_message:
        ld (ed_mlen),bc
        ld a,c
        sub 11
        ld a,b
        sbc a,0
        jp c,.skip                  ; shorter than a DT1 with one byte
        ld a,(ed_msg + 1)
        cp $41
        jp nz,.skip
        ld a,(ed_msg + 3)
        cp $16
        jp nz,.skip
        ld a,(ed_msg + 4)
        cp $12
        jp nz,.skip
        ld hl,ed_msg + 5            ; address, data and checksum add up to 0
        ld bc,(ed_mlen)
        ld de,-6
        ex de,hl
        add hl,bc
        ld b,h
        ld c,l
        ex de,hl
        xor a
.sum:   add a,(hl)
        inc hl
        dec bc
        ld e,a
        ld a,b
        or c
        ld a,e
        jr nz,.sum
        and $7f
        jp nz,.bad
        ld a,(ed_msg + 6)           ; packed address
        ld b,a                      ; a1
        ld a,(ed_msg + 7)           ; a0
        ld c,a
        ld a,b
        rrca                        ; a1 bit 0 to bit 7
        and $80
        or c
        ld (ed_p),a
        ld a,(ed_msg + 5)           ; a2
        ld c,a
        rrca
        rrca                        ; a2 bits 0-1 to 6-7
        and $c0
        ld e,a
        ld a,b
        srl a
        or e
        ld (ed_p + 1),a
        ld a,c
        srl a
        srl a
        ld (ed_p + 2),a
        ld hl,(ed_mlen)
        ld de,-10
        add hl,de
        ld (ed_n),hl
        ld hl,ed_msg + 8
        ld (ed_srcp),hl
.chunk: ld hl,(ed_n)
        ld a,h
        or l
        ret z
        call ed_find                ; A = region, HL = offset, BC = room
        jr c,.skip
        push af
        push hl
        ld hl,(ed_n)                ; chunk = min(n, room, 256)
        call ed_min
        ld bc,256
        call ed_min
        ld (ed_chunk),hl
        ld b,h
        ld c,l
        pop hl
        pop af
        ld de,(ed_srcp)
        call ed_put_block
        ret c
        ld bc,(ed_chunk)
        ld hl,(ed_srcp)
        add hl,bc
        ld (ed_srcp),hl
        ld hl,(ed_n)
        or a
        sbc hl,bc
        ld (ed_n),hl
        ld hl,(ed_p)
        add hl,bc
        ld (ed_p),hl
        ld a,(ed_p + 2)
        adc a,0
        ld (ed_p + 2),a
        jr .chunk
.skip:  ld hl,ed_skipped
        inc (hl)
        or a
        ret
.bad:   ld a,ED_ERR_FORMAT
        scf
        ret

; HL = min(HL, BC)
ed_min:
        push hl
        or a
        sbc hl,bc
        pop hl
        ret c
        ld h,b
        ld l,c
        ret

; ed_find: (ed_p) = packed address -> A = region, HL = offset, BC = bytes to
; the region's end; carry if no region has it.
ed_find:
        xor a
.region:
        ld (ed_fr),a
        call ed_region_ptr
        ld a,(ed_p)
        sub (hl)
        ld e,a
        inc hl
        ld a,(ed_p + 1)
        sbc a,(hl)
        ld d,a
        inc hl
        ld a,(ed_p + 2)
        sbc a,(hl)
        inc hl
        jr c,.no
        or a
        jr nz,.no
        ld a,(hl)                   ; length
        inc hl
        ld h,(hl)
        ld l,a
        or a
        sbc hl,de
        jr c,.no
        jr z,.no
        ld b,h
        ld c,l
        ex de,hl
        ld a,(ed_fr)
        or a
        ret
.no:    ld a,(ed_fr)
        inc a
        cp RG_COUNT
        jr c,.region
        scf
        ret

; ---------------------------------------------------------------------------
; esxDOS: from a NEX the pointer goes in IX (and HL). Errors: A = ED_ERR_FILE,
; ed_file_err = esxDOS's code.

ed_fcreate:
        ld b,ED_FA_WRITE_NEW
        jr ed_fopen
ed_fopen_read:
        ld b,ED_FA_READ
ed_fopen:
        push ix
        push hl
        pop ix
        ld a,'*'
        rst $08
        db ED_F_OPEN
        pop ix
        jr c,ed_ferror
        ld (ed_handle),a
        ret

ed_ferror:
        ld (ed_file_err),a
        ld a,ED_ERR_FILE
        scf
        ret

; ed_fclose_keep: closes the file; with carry on entry keeps carry and A.
ed_fclose_keep:
        jr c,.failed
        ld a,(ed_handle)
        rst $08
        db ED_F_CLOSE
        jr c,ed_ferror
        ret
.failed:
        push af
        ld a,(ed_handle)
        rst $08
        db ED_F_CLOSE
        pop af
        ret

; ed_fwrite: HL = data, BC = length. With ed_dry only counts (ed_count).
ed_fwrite:
        ld a,(ed_dry)
        or a
        jr z,.write
        push hl
        ld hl,(ed_count)
        add hl,bc
        ld (ed_count),hl
        pop hl
        or a
        ret
.write: ld a,b
        or c
        ret z
        push ix
        push hl
        pop ix
        ld a,(ed_handle)
        rst $08
        db ED_F_WRITE
        pop ix
        jr c,ed_ferror
        ret

; ed_fgetc: A = the next byte of the file; carry at the end (A = 0) or on an
; error (A = ED_ERR_FILE). Keeps BC, DE, HL.
ed_fgetc:
        push hl
        ld a,(ed_fcnt)
        or a
        jr nz,.have
        push bc
        push de
        push ix
        ld hl,ed_fbuf
        push hl
        pop ix
        ld bc,255
        ld a,(ed_handle)
        rst $08
        db ED_F_READ
        pop ix
        pop de
        jr c,.err
        ld a,c
        pop bc
        or a
        jr z,.eof
        ld hl,ed_fbuf
        ld (ed_fpos),hl
.have:  dec a
        ld (ed_fcnt),a
        ld hl,(ed_fpos)
        ld a,(hl)
        inc hl
        ld (ed_fpos),hl
        pop hl
        or a
        ret
.err:   pop bc
        pop hl
        jr ed_ferror
.eof:   pop hl
        xor a
        scf
        ret

dt1_header:
        db $f0,$41,$10,$16,$12
mid_header:
        db "MThd",0,0,0,6,0,0,0,1,high 500,low 500
        db "MTrk",0,0,0,0
mid_start:                          ; tempo 500000 us, 4/4
        db 0,$ff,$51,3,$07,$a1,$20
        db 0,$ff,$58,4,4,2,24,8
mid_start_end:
mid_end:
        db $ff,$2f,0

; ---------------------------------------------------------------------------
; Variables
ed_io:          ds 16
ed_req:         ds GP_REQ_SIZE
ed_banks:       ds ED_BANKS
ed_bank_count:  db 0
ed_acquired:    db 0
ed_no_read:     db 0            ; 1: reads do nothing (offline, or no answer)
ed_no_write:    db 0            ; 1: writes do nothing (offline)
ed_rn:          db 0
ed_rn_bits:     ds ED_ROM_TIMBRES / 8   ; ROM names already read
ed_nchg:        dw 0
ed_tdirty:      ds 8            ; memory timbres written since ed_snapshot
ed_sb:          db 0
ed_romset:      db 0            ; the Golem's ROM set (setting 00 21)
ed_ctl:         db $f0,$7d,$47,$4c,$4d,$01,0,0,0,0,$f7 ; a control request
ed_cpos:        db 0
ed_crr:         db 0
ed_cerr:        db 0
ed_cval:        db 0
ed_bulk:        db 0            ; 1 while syx_load writes
ed_tloaded:     ds 8            ; memory timbres read (bits)
ed_tnamed:      ds 8            ; their names read (just after: ed_tname)
ed_tbuf:        ds 32
ed_toff_t:      dw 0
ed_trg:         db 0
ed_tb:          db 0
ed_reload:      db 0            ; parts whose timbre a file chose (bits)
ed_pn:          db 0
ed_poff:        dw 0
ed_cdone:       db 0
ed_cm:          db 0            ; 1: CM-32L ROM set
ed_progress:    dw 0            ; hook, or 0
ed_done_bytes:  dw 0
ed_detail:      dw 0            ; position of the byte the Golem refused
ed_file_err:    db 0
ed_skipped:     db 0            ; messages (or parts of them) syx_load skipped
ed_value:       db 0
ed_ra:          db 0
ed_rg:          db 0
ed_fr:          db 0
ed_off:         dw 0
ed_left:        dw 0
ed_chunk:       dw 0
ed_src:         dw 0
ed_len:         dw 0
ed_len2:        dw 0
ed_tn:          db 0
ed_toff:        db 0
ed_what:        db 0
ed_dry:         db 0
ed_sink:        dw 0
ed_count:       dw 0
ed_delta:       dw 0
ed_time:        dw 0
ed_last:        dw 0
ed_mptr:        dw 0
ed_mlen:        dw 0
ed_n:           dw 0
ed_srcp:        dw 0
ed_p:           ds 3
ed_vl:          ds 3
ed_handle:      db 0
ed_fcnt:        db 0
ed_fpos:        dw 0
ed_used_bits:   ds 8
ed_name_buf:    ds 10
ed_buf          equ $5800       ; 256 bytes in the ULA's attributes: the
                                ; editor turns the ULA off (main.s)
ed_fbuf:        ds 255
ed_msg:         ds 512 + 2
