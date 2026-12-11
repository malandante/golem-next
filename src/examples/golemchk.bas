' Golem check for the ZX Spectrum Next (ZX Basic / NextBuild). MIT licence.
' Example of golemdet.bas: says what the user has, as a game would before
' choosing between its MIDI and its AY music.
#include "../lib/golemdet.bas"

dim golem as ubyte

golem=GolemDetect(0)
if golem=GD_GOLEM then
    print "Golem: ";
    if gdStatus(GD_ST_ENGINE)=0 then
        print "MT-32"
    elseif gdStatus(GD_ST_ENGINE)=1 then
        print "General MIDI"
    elseif gdStatus(GD_ST_ENGINE)=2 then
        print "OPL3"
    else
        print "engine unknown"
    end if
elseif golem=GD_EXTERNAL then
    print "External MIDI synth"
elseif golem=GD_SILENT then
    print "No answer: AY music"
elseif golem=GD_BUSY then
    print "Driver in use: AY music"
else
    print "No driver: AY music"
end if

' Run from the NextZXOS browser, a program that ends goes straight back to
' the browser: wait for a key so the answer can be read.
print
print "Press any key"
do
loop until inkey$<>""
