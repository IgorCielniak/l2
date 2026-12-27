// tools/bench/runtime/fib.sl in C, for comparison: cc -O2 fib.c
#include <stdio.h>
static long fib(long n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
int main(int argc, char **argv) {
    (void)argv;
    printf("%ld\n", fib(argc + 36));
}
