' Harness test of the phase 2 calls of the ZX Basic binding (src/lib/gseq.bas):
' GsArm, GsFade, GsLayer, GsJumpAtMark and the 14-byte GsQuery block. The
' harness (tools/ci/test_gseq_binding.py) maps the library bank 40 in slot 7
' and the .GSQ file from bank 41 on through the window in slot 5, serves
' GOLEM.DRV and gives a millisecond clock on ports $0B0B (low) and $0C0B
' (high). At the end the program prints the information block. Not part of
' any product.
#include "../../src/lib/gseq.bas"

dim t as uinteger
dim st,i,armed,faded,layered as ubyte

function Clock() as uinteger
    asm
        ld bc,$0c0b
        in h,(c)
        ld bc,$0b0b
        in l,(c)
    end asm
end function

sub fastcall PutChar(c as ubyte)
    asm
        push ix
        rst $10
        pop ix
    end asm
end sub

sub OutNum(v as ubyte)
    PutChar(48+v/100): PutChar(48+(v/10) mod 10): PutChar(48+v mod 10): PutChar(32)
end sub

GsSetLibrary(40,$57)
if GsInit($55,0,0)=GS_FAILED then PutChar(73): OutNum(gsError): stop
gsBankTable(0)=peek(23296)
for i=1 to gsBankTable(0)
    gsBankTable(i)=40+i
next i
if GsOpen(0)=GS_FAILED then PutChar(79): OutNum(gsError): stop
st=GsStart(Clock())
armed=0: faded=0: layered=0
do
    t=Clock()
    if armed=0 and t>=300 then st=GsArm(GS_HOOK_JUMP,1): armed=1
    if faded=0 and t>=1100 then st=GsFade(%100,0,320,1): faded=1
    if layered=0 and t>=1700 then st=GsLayer(3,1): layered=1
    st=GsPump(t,4)
loop until t>=2300
st=GsQuery()
for i=0 to 13
    OutNum(gsInfo(i))
next i
PutChar(13)
