/* libl2 contexts made, used and freed one after another: the mappings of
 * each (over a TiB of address space, most of it reserved only) are let go of
 * (tools/l2tests/test_l2_ctx.sl builds and runs it). */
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
    int bad = one(1) + one(2);
    long before = pages();
    for (long k = 3; k < 40; k++) bad += one(k);
    printf("failed: %d\n", bad);
    printf("kept: %s\n", pages() - before < 1048576 ? "nothing" : "mappings");
    return 0;
}
