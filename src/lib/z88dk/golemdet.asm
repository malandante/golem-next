; Golem detection for C (z88dk): the binding of ../golemdet.s. MIT licence.
; See golemdet.h. Assembled by z88dk's z80asm; the include path (zcc -Ca-I)
; must reach golemdet.s, mt32_api.inc and golem_api.inc: lib/ in the
; golem-next package, src/lib and include/ in the repository.

        SECTION code_user

        PUBLIC  _golem_detect
        PUBLIC  _golem_status

        INCLUDE "mt32_api.inc"
        INCLUDE "golem_api.inc"
        INCLUDE "golemdet.s"

; unsigned char golem_detect(unsigned char frames) __z88dk_fastcall
_golem_detect:
        ld b,l
        call gd_detect
        ld l,a
        ld h,0
        ret

        defc _golem_status = gd_status
