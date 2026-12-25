// tools/bench/runtime/simd_mandelbrot.sl in C, for comparison: cc -O2 -ffp-contract=off simd_mandelbrot.c
#include <emmintrin.h>
#include <stdio.h>
#define SIZE 1000
#define ROUNDS 100
static __m128i rounds(__m128d cr, __m128d ci) {
    __m128d two = _mm_set1_pd(2.0), four = _mm_set1_pd(4.0);
    __m128d zr = _mm_setzero_pd(), zi = _mm_setzero_pd();
    __m128i n = _mm_setzero_si128();
    for (int i = 0; i < ROUNDS; i++) {
        __m128d rr = _mm_mul_pd(zr, zr), ii = _mm_mul_pd(zi, zi);
        __m128d in = _mm_cmple_pd(_mm_add_pd(rr, ii), four);
        if (_mm_movemask_pd(in) == 0) return n;
        n = _mm_sub_epi64(n, _mm_castpd_si128(in));
        zi = _mm_add_pd(_mm_mul_pd(_mm_mul_pd(two, zr), zi), ci);
        zr = _mm_add_pd(_mm_sub_pd(rr, ii), cr);
    }
    return n;
}
int main(void) {
    long inside = 0, sum = 0;
    for (int y = 0; y < SIZE; y++) {
        __m128d ci = _mm_set1_pd(y * 2.0 / SIZE - 1.0);
        for (int x = 0; x < SIZE; x += 2) {
            __m128i n = rounds(_mm_set_pd((x + 1) * 2.0 / SIZE - 1.5, x * 2.0 / SIZE - 1.5), ci);
            long a = _mm_cvtsi128_si64(n), b = _mm_cvtsi128_si64(_mm_unpackhi_epi64(n, n));
            inside += (a == ROUNDS) + (b == ROUNDS);
            sum += a + b;
        }
    }
    printf("%ld %ld\n", inside, sum);
}
