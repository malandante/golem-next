' Golem detection for ZX Basic (Boriel). MIT licence. The work is done by
' golemdet.s (keep it next to this file with mt32_api.inc and golem_api.inc);
' see the comments there for the details.
'
'     #include "golemdet.bas"
'     dim golem as ubyte
'     golem=GolemDetect(0)        ' frames to wait; 0: half a second
'     if golem=GD_GOLEM then
'         ' gdStatus(GD_ST_ENGINE): 0 MT-32, 1 FluidSynth (General MIDI), 2 OPL3
'         ' gdStatus(GD_ST_ENGINES): bit 0 MT-32, bit 1 FluidSynth, bit 2 OPL3
'     elseif golem=GD_EXTERNAL then
'         ' an external MIDI synth on a joystick port: MIDI music plays on it
'     else
'         ' GD_NONE, GD_SILENT or GD_BUSY: AY music
'     end if
'
' Call it once at start-up, with GOLEM.DRV not acquired, interrupts on and the
' ROM paged in at $0000-$3FFF (ZX Basic's normal state). Without a Golem it
' takes the time given. A program run from the autoexec at power-on may start
' before the Pi has booted: give it a few seconds (250 frames = 5 s at 50 Hz).
' The program must be above $4000 (ZX Basic's default 32768 is fine).

const GD_NONE as ubyte = 0
const GD_SILENT as ubyte = 1
const GD_GOLEM as ubyte = 2
const GD_EXTERNAL as ubyte = 3
const GD_BUSY as ubyte = 4

const GD_ST_CAPS as ubyte = 0
const GD_ST_ENGINES as ubyte = 2
const GD_ST_ENGINE as ubyte = 3
const GD_ST_ROM as ubyte = 4
const GD_ST_SOUNDFONT as ubyte = 5

' The Golem's state after GD_GOLEM; every byte is 127 when it is not known.
dim gdStatus(0 to 6) as ubyte
dim gdStatusAddress as uinteger
dim gdFrames as ubyte
dim gdResult as ubyte

function GolemDetect(frames as ubyte) as ubyte
    gdFrames=frames
    gdStatusAddress=@gdStatus(0)
    ' The assembler below reads these; reading them here as well keeps ZX
    ' Basic from removing them as unused.
    gdStatus(0)=gdFrames bxor cast(ubyte,gdStatusAddress)
    asm
        ld a,(_gdFrames)
        ld b,a
        call gd_detect
        push af
        ld hl,gd_status
        ld de,(_gdStatusAddress)
        ld bc,GD_ST_SIZE
        ldir
        pop af
        ld (_gdResult),a
    end asm
    return gdResult
end function

asm
        jp gd_library_end
#include once "mt32_api.inc"
#include once "golem_api.inc"
#include once "golemdet.s"
gd_library_end:
end asm
