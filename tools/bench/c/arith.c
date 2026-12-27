// tools/bench/runtime/arith.sl in C, for comparison: cc -O2 arith.c
#include <stdio.h>
static long step(long x) {
    long y = (long)(x * 3UL + 7);
    long z = x % 13 ^ y;
    return z < 0 ? -z : z;
}
int main(void) {
    long x = 1;
    for (long i = 50000000; i > 0; i--) x = step(x);
    printf("%ld\n", x);
}
