/* C functions for c_many_args.sl: more arguments than registers. */
long sum8(long a, long b, long c, long d, long e, long f, long g, long h) {
    return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 7 * g + 8 * h;
}

double mix(double a, long b, double c, long d, double e, double f, double g, double h, double i, double j,
           long k, long l, long m, long n) {
    return a + b + c + d + e + f + g + h + i + j + k + l + m + n * 100;
}

double half(double x) { return x / 2; }
