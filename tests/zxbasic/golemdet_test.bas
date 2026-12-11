' Test program for src/lib/golemdet.bas (tools/ci/test_golemdet_bas.py):
' GolemDetect with the frames poked at $BFFF; the result goes to $C000 and
' gdStatus to $C001-$C007.
#include "../../src/lib/golemdet.bas"

dim r,i as ubyte
r=GolemDetect(peek($BFFF))
poke $C000,r
for i=0 to 6
    poke $C001+i,gdStatus(i)
next i
