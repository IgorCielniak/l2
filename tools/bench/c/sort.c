// tools/bench/runtime/sort.sl in C, for comparison: cc -O2 sort.c
#include <stdio.h>
#include <stdlib.h>
static void fill(long *buf, long n) {
    long x = 12345;
    for (long i = 0; i < n; i++) {
        x = (x * 1103515245 + 12345) & 2147483647;
        buf[i] = x % 1000000;
    }
}
static void isort(long *buf, long n) {
    for (long i = 1; i < n; i++) {
        long key = buf[i], j = i - 1;
        while (j >= 0 && buf[j] > key) {
            buf[j + 1] = buf[j];
            j--;
        }
        buf[j + 1] = key;
    }
}
static long checksum(const long *buf, long n) {
    long sum = 0;
    for (long i = 0; i < n; i++) sum += buf[i] * i;
    return sum;
}
int main(void) {
    long n = 20000, *buf = malloc(n * 8);
    fill(buf, n);
    isort(buf, n);
    printf("%ld\n", checksum(buf, n));
    free(buf);
}
