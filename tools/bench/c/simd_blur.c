// tools/bench/runtime/simd_blur.sl in C, for comparison: cc -O2 -ffp-contract=off simd_blur.c
#include <emmintrin.h>
#include <stdio.h>
#include <stdlib.h>
#define SIZE 1024L
#define TIMES 40
static inline __m128 row(const float *p) {
    return _mm_add_ps(_mm_add_ps(_mm_loadu_ps(p - 1), _mm_loadu_ps(p)), _mm_loadu_ps(p + 1));
}
__attribute__((noinline)) static void blur(float *to, const float *from) {
    __m128 k = _mm_set1_ps((float)(1.0 / 9.0));
    for (long y = 1; y < SIZE - 1; y++)
        for (long i = y * SIZE + 1; i < y * SIZE + 1 + SIZE - 4; i += 4)
            _mm_storeu_ps(to + i, _mm_mul_ps(_mm_add_ps(_mm_add_ps(row(from + i - SIZE), row(from + i)), row(from + i + SIZE)), k));
}
int main(void) {
    float *a = malloc(SIZE * SIZE * 4), *b = malloc(SIZE * SIZE * 4);
    double sum = 0;
    for (long i = 0; i < SIZE * SIZE; i++) a[i] = b[i] = i * 2654435761L >> 24 & 255;
    for (int t = 0; t < TIMES / 2; t++) {
        blur(b, a);
        blur(a, b);
    }
    for (long i = 0; i < SIZE * SIZE; i++) sum += a[i];
    printf("%ld\n", (long)sum);
}
