/* libl2 contexts: separate definitions, the sandbox, and evals from four
 * threads at once (tools/l2tests/test_l2_ctx.sl builds and runs it). */
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include "l2.h"
static void *worker(void *arg) {
    l2_ctx *ctx = l2_ctx_new();
    long base = (long)arg;
    int64_t out = 0;
    char src[128];
    snprintf(src, sizeof src, "import stdlib.sl\nword k %ld end", base);
    l2_ctx_eval(ctx, src, strlen(src), &out);
    long sum = 0;
    for (int i = 0; i < 50; i++) {
        l2_ctx_eval(ctx, "k 2 *", 5, &out);
        sum += out;
    }
    l2_ctx_free(ctx);
    return (void *)sum;
}
int main(void) {
    l2_ctx *a = l2_ctx_new(), *b = l2_ctx_new();
    int64_t out = 0;
    l2_ctx_eval(a, "import stdlib.sl\nword x 40 end", 30, &out);
    l2_ctx_eval(b, "import stdlib.sl\nword x 1 end", 29, &out);
    l2_ctx_eval(a, "x 2 +", 5, &out); printf("a: %lld\n", (long long)out);
    l2_ctx_eval(b, "x 2 +", 5, &out); printf("b: %lld\n", (long long)out);
    l2_ctx_set_sandbox(b, 1);
    l2_eval_status_t st = l2_ctx_eval(b, "60 syscall", 10, &out); printf("sandbox syscall: %d\n", st);
    st = l2_ctx_eval(b, "\"hi\" puts 7", 11, &out); printf("sandbox puts: %d %lld\n", st, (long long)out);
    st = l2_ctx_eval(b, ":asm evil { ret } ;", 19, &out); printf("sandbox asm: %d\n", st);
    pthread_t t[4];
    for (long i = 0; i < 4; i++) pthread_create(&t[i], NULL, worker, (void *)(i + 1));
    for (int i = 0; i < 4; i++) { void *r; pthread_join(t[i], &r); printf("thread %d: %ld\n", i, (long)r); }
    l2_ctx_free(a); l2_ctx_free(b);
    return 0;
}
