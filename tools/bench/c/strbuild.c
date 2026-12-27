// tools/bench/runtime/strbuild.sl in C, for comparison: cc -O2 strbuild.c
// (stdlib/strbuf.sl's buffer: one that doubles, its numbers written two
// digits a turn)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { char *data; long len, cap; } Buf;
static void *need(void *p) {
    if (!p) {
        fputs("out of memory\n", stderr);
        exit(1);
    }
    return p;
}
static Buf *buf_new(long cap) {
    Buf *b = need(malloc(sizeof *b));
    if (cap < 16) cap = 16;
    *b = (Buf){need(malloc(cap)), 0, cap};
    return b;
}
static void buf_free(Buf *b) {
    free(b->data);
    free(b);
}
static void buf_reserve(Buf *b, long extra) {
    long want = b->len + extra;
    if (want <= b->cap) return;
    b->cap = want > b->cap * 2 ? want : b->cap * 2;
    b->data = need(realloc(b->data, b->cap));
}
static void buf_char(Buf *b, char c) {
    if (b->len >= b->cap) buf_reserve(b, 1);
    b->data[b->len++] = c;
}
static void buf_int(Buf *b, long n) {
    char digits[20], *p = digits + 20;
    unsigned long u = n;
    if (n < 0) {
        buf_char(b, '-');
        u = -u;
    }
    while (u >= 100) {
        unsigned pair = u % 100;
        u /= 100;
        *--p = '0' + pair % 10;
        *--p = '0' + pair / 10;
    }
    *--p = '0' + u % 10;
    if (u >= 10) *--p = '0' + u / 10;
    long k = digits + 20 - p;
    buf_reserve(b, k);
    memcpy(b->data + b->len, p, k);
    b->len += k;
}
int main(void) {
    Buf *b = buf_new(16);
    for (long i = 3000000; i > 0; i--) {
        buf_int(b, i);
        buf_char(b, ',');
    }
    printf("%ld\n", b->len);
    buf_free(b);
}
