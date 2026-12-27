// tools/bench/runtime/sieve.sl in C, for comparison: cc -O2 sieve.c
#include <stdio.h>
#include <stdlib.h>
static long sieve(long n, unsigned char *buf) {
    for (long i = 0; i < n; i++) buf[i] = 1;
    buf[0] = buf[1] = 0;
    for (long i = 2; i * i < n; i++)
        if (buf[i])
            for (long j = i * i; j < n; j += i) buf[j] = 0;
    long count = 0;
    for (long i = 0; i < n; i++) count += buf[i];
    return count;
}
int main(void) {
    long n = 20000000, count = 0;
    unsigned char *buf = malloc(n);
    for (int i = 0; i < 3; i++) count = sieve(n, buf);
    printf("%ld\n", count);
    free(buf);
}
