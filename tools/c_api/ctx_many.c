/* libl2 contexts made, used and freed one after another: 50 rounds leave the
 * address space as large as it was (each context maps over a TiB, most of it
 * reserved only, and has a heap of its own; tools/l2tests/test_l2_ctx.sl
 * builds and runs it). */
#include <stdio.h>
#include <string.h>
#include "l2.h"
static long pages(void) {
    long n = 0;
    FILE *f = fopen("/proc/self/statm", "r");
    if (!f || fscanf(f, "%ld", &n) != 1) n = -1;
    if (f) fclose(f);
    return n;
}
static int one(long k) {
    l2_ctx *ctx = l2_ctx_new();
    char src[160];
    int64_t out = 0;
    snprintf(src, sizeof src, "import stdlib.sl\nword k %ld end\nk", k);
    int bad = l2_ctx_eval(ctx, src, strlen(src), &out) != 0 || out != k;
    l2_ctx_free(ctx);
    return bad;
}
int main(void) {
    int bad = 0;
    for (long k = 1; k <= 5; k++) bad += one(k);
    long before = pages();
    for (long k = 6; k <= 55; k++) bad += one(k);
    long kept = pages() - before;
    printf("failed: %d\n", bad);
    if (kept <= 256) printf("kept: nothing\n");
    else printf("kept: %ld pages\n", kept);
    return 0;
}
