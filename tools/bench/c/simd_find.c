// tools/bench/runtime/simd_find.sl in C, for comparison: cc -O2 simd_find.c
#include <emmintrin.h>
#include <stdio.h>
#include <stdlib.h>
#define BYTES 1048576L
#define TIMES 100
__attribute__((noinline)) static const char *find_byte(const char *p, const char *end, int ch) {
    __m128i c = _mm_set1_epi8((char)ch);
    for (; p < end; p += 16) {
        int m = _mm_movemask_epi8(_mm_cmpeq_epi8(_mm_loadu_si128((const __m128i *)p), c));
        if (m) {
            p += __builtin_ctz(m);
            return p < end ? p : end;
        }
    }
    return end;
}
// (noipa, not noinline: gcc would see that each round counts the same and count
// only once)
__attribute__((noipa)) static long count_byte(const char *p, long n, int ch) {
    __m128i c = _mm_set1_epi8((char)ch), zero = _mm_setzero_si128(), sum = zero;
    for (long i = 0; i < n; i += 16) {
        __m128i in = _mm_cmpeq_epi8(_mm_loadu_si128((const __m128i *)(p + i)), c);
        sum = _mm_add_epi64(sum, _mm_sad_epu8(_mm_sub_epi8(zero, in), zero));
    }
    return _mm_cvtsi128_si64(sum) + _mm_cvtsi128_si64(_mm_unpackhi_epi64(sum, sum));
}
int main(void) {
    char *text = malloc(BYTES + 16);
    long lines = 0, spaces = 0;
    for (long i = 0; i < BYTES; i++) {
        long r = i * 2654435761L >> 20 & 63;
        text[i] = r == 0 ? 10 : r < 9 ? 32 : r + 64;
    }
    for (int t = 0; t < TIMES; t++) {
        for (const char *p = text; (p = find_byte(p, text + BYTES, 10)) != text + BYTES; p++) lines++;
        spaces += count_byte(text, BYTES, 32);
    }
    printf("%ld %ld\n", lines, spaces);
}
