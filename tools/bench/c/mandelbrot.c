// tools/bench/runtime/mandelbrot.sl in C, for comparison: cc -O2 -ffp-contract=off mandelbrot.c
#include <stdio.h>
#define SIZE 1000
#define ROUNDS 100
static int rounds(double cr, double ci) {
    double zr = 0, zi = 0;
    int n = 0;
    while (n < ROUNDS && zr * zr + zi * zi <= 4.0) {
        double t = zr * zr - zi * zi + cr;
        zi = 2.0 * zr * zi + ci;
        zr = t;
        n++;
    }
    return n;
}
int main(void) {
    long inside = 0, sum = 0;
    for (int y = 0; y < SIZE; y++) {
        double ci = y * 2.0 / SIZE - 1.0;
        for (int x = 0; x < SIZE; x++) {
            int n = rounds(x * 2.0 / SIZE - 1.5, ci);
            if (n == ROUNDS) inside++;
            sum += n;
        }
    }
    printf("%ld %ld\n", inside, sum);
}
