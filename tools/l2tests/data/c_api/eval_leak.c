/* Repeated eval through libl2 (tools/l2tests/test_eval_leaks.sl builds this
 * against the target's library): memory a run keeps grows with each eval
 * only if eval leaks. Prints the resident size after warm-up and at the end.
 * Its arguments: the rounds, the source. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../../../../bindings/l2.h"

static long rss_kb(void) {
    FILE *f = fopen("/proc/self/status", "r");
    char line[256];
    long kb = -1;
    while (f && fgets(line, sizeof line, f)) {
        /* (its own: pages of files come and go with the memory that is free) */
        if (strncmp(line, "RssAnon:", 8) == 0) kb = atol(line + 8);
    }
    if (f) fclose(f);
    return kb;
}

int main(int argc, char **argv) {
    int rounds = argc > 1 ? atoi(argv[1]) : 200;
    const char *src = argc > 2 ? argv[2] : "1 2 + 3 * drop";
    for (int i = 0; i < 20; i++) l2_eval_cstr(src);
    long before = rss_kb();
    for (int i = 0; i < rounds; i++) {
        if (l2_eval_cstr(src) != 0 && l2_eval_last_failed()) {
            fprintf(stderr, "eval failed at round %d\n", i);
            return 1;
        }
    }
    long after = rss_kb();
    printf("rss_before_kb=%ld rss_after_kb=%ld rounds=%d\n", before, after, rounds);
    return 0;
}
