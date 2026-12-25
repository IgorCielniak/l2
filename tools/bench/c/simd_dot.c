// tools/bench/runtime/simd_dot.sl in C, for comparison: cc -O2 -ffp-contract=off simd_dot.c
#include <emmintrin.h>
#include <stdio.h>
#include <stdlib.h>
#define COUNT 4096
#define TIMES 60000
__attribute__((noinline)) static double dot(const float *a, const float *b, long n) {
    __m128 s = _mm_setzero_ps(), t = s;
    for (const float *end = a + n; a < end; a += 8, b += 8) {
        s = _mm_add_ps(s, _mm_mul_ps(_mm_loadu_ps(a), _mm_loadu_ps(b)));
        t = _mm_add_ps(t, _mm_mul_ps(_mm_loadu_ps(a + 4), _mm_loadu_ps(b + 4)));
    }
    s = _mm_add_ps(s, t);
    s = _mm_add_ps(s, _mm_movehl_ps(s, s));
    s = _mm_add_ss(s, _mm_shuffle_ps(s, s, 1));
    return _mm_cvtss_f32(s);
}
__attribute__((noinline)) static void axpy(float *y, const float *x, long n, double kd) {
    __m128 k = _mm_set1_ps((float)kd);
    for (long i = 0; i < n; i += 4)
        _mm_storeu_ps(y + i, _mm_add_ps(_mm_loadu_ps(y + i), _mm_mul_ps(_mm_loadu_ps(x + i), k)));
}
int main(void) {
    float *a = malloc(COUNT * 4), *b = malloc(COUNT * 4);
    double sum = 0;
    for (long i = 0; i < COUNT; i++) {
        a[i] = (i & 7) * 0.25;
        b[i] = (i & 3) - 1.0;
    }
    for (long i = 0; i < TIMES; i++) {
        sum += dot(a, b, COUNT);
        axpy(b, a, COUNT, i & 1 ? 0.001 : -0.001);
    }
    printf("%ld\n", (long)sum);
}
