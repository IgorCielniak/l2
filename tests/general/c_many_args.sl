import stdlib.sl
import float.sl

# C calls with more arguments than registers: eight integers (two on the
# stack), ten doubles and four integers (two doubles on the stack), and a
# double result (with --ct-run-main the VMs make the same calls).  At
# compile time: a C function taking and returning doubles.
extern long sum8(long a, long b, long c, long d, long e, long f, long g, long h)
extern double mix(double a, long b, double c, long d, double e, double f, double g, double h, double i, double j, long k, long l, long m, long n)
extern double half(double x)
extern double pow(double x, double y)

word ct-pow 2.0 10.0 pow 1024.0 == static-assert end compile-only
compile-time ct-pow

word main
    1 2 3 4 5 6 7 8 sum8 puti cr
    1.0 2 3.0 4 5.0 6.0 7.0 8.0 9.0 10.0 11 12 13 14 mix fputln
    9.0 half fputln
    0
end
