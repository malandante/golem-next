/* Test program for src/lib/z88dk (tools/ci/test_golemdet_c.py): golem_detect
 * with the frames poked at $BFFF; the result goes to $C000 and golem_status
 * to $C001-$C007. No C library: the test links it with its own start-up. */
#include "golemdet.h"

void test(void)
{
    unsigned char i;
    *(unsigned char *)0xC000 = golem_detect(*(unsigned char *)0xBFFF);
    for (i = 0; i < 7; i++)
        ((unsigned char *)0xC001)[i] = golem_status[i];
}
