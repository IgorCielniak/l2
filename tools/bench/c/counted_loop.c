// tools/bench/runtime/counted_loop.sl in C, for comparison: cc -O2 counted_loop.c
#include <stdio.h>
int main(void) {
    unsigned long x = 0;
    for (unsigned long i = 200000000; i > 0; i--) x = (x ^ i) * 3;
    printf("%ld\n", (long)x);
}
