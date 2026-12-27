// tools/bench/runtime/word_calls.sl in C, for comparison: cc -O2 word_calls.c
#include <stdio.h>
// (noinline: the L2 words are)
#define NOINLINE __attribute__((noinline))
NOINLINE static unsigned long add3(unsigned long x) { return x + 3; }
NOINLINE static unsigned long sub1(unsigned long x) { return x - 1; }
NOINLINE static unsigned long twice(unsigned long x) { return x + x; }
NOINLINE static unsigned long mix(unsigned long x) { return sub1(twice(add3(x))); }
int main(void) {
    unsigned long x = 0;
    for (unsigned long i = 50000000; i > 0; i--) x = mix(x ^ i);
    printf("%ld\n", (long)x);
}
