// tools/bench/runtime/matmul.sl in C, for comparison: cc -O2 -ffp-contract=off matmul.c
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#define N 400
static long bits(double x) { long n; memcpy(&n, &x, 8); return n; }
static void fill(double *m, double k) {
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++) m[i * N + j] = (i - j) * k + (i + j);
}
static void __attribute__((noinline)) product(double *c, double *a, double *b) {
    for (int i = 0; i < N; i++)
        for (int j = 0; j < N; j++) {
            double s = 0;
            for (int k = 0; k < N; k++) s += a[i * N + k] * b[k * N + j];
            c[i * N + j] = s;
        }
}
int main(void) {
    double *a = malloc(N * N * 8), *b = malloc(N * N * 8), *c = malloc(N * N * 8);
    fill(a, 0.5);
    fill(b, 0.25);
    product(c, a, b);
    printf("%ld %ld %ld\n", bits(c[0]), bits(c[17 * N + 311]), bits(c[N * N - 1]));
}
