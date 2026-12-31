/* bench/c/callloop.c -- the control for bench/indus/callloop.lang.  gcc -O2
 * inlines step() and turns the loop into an increment; Indus-0 emits a real
 * call, which is the difference the benchmark is there to show. */
#include <stdio.h>

static int step(int x) { return x + 1; }

int main(void) {
    int i = 0;
    while (i < 4000000) i = step(i);
    printf("%d\n", i);
    return 0;
}
