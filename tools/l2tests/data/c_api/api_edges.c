/* libl2's C API given what it refuses, and its contexts kept apart
 * (tools/l2tests/test_l2_ctx.sl builds and runs it): no text, a length
 * below 0, no out, no context are errors, not faults; a failed context eval
 * leaves *out as it was; a text of no instructions assembled; and a new
 * context sees nothing of another's state (a modifier with no definition
 * before it in its own text is an error; a module of the same file name as
 * one another context imported gets the same unit name, its private words
 * reached by it).  argv[1]: a directory the modules are written in. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <sys/stat.h>
#include "l2.h"

static void put_module(const char *dir, const char *sub, const char *text) {
    char path[4096];
    snprintf(path, sizeof path, "%s/%s", dir, sub);
    mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/%s/m.sl", dir, sub);
    FILE *f = fopen(path, "w");
    if (!f) { perror(path); exit(2); }
    fputs(text, f);
    fclose(f);
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: api_edges DIR\n"); return 2; }
    setvbuf(stdout, NULL, _IONBF, 0);
    int64_t out = 77;
    printf("eval_ex no out: %d\n", (int)l2_eval_ex("5", 1, NULL));
    printf("eval_ex no text: %d\n", (int)l2_eval_ex(NULL, 1, &out));
    printf("eval_ex length below 0: %d %ld\n", (int)l2_eval_ex("5", -3, &out), (long)out);
    printf("eval_cstr no text: %d\n", l2_eval_cstr(NULL));
    printf("compile_cstr no text: %s\n", l2_compile_cstr(NULL) ? "code" : "null");
    printf("jit no text: %s\n", l2_jit_from_asm(NULL, 0) ? "code" : "null");
    printf("ctx_eval no context: %d %ld\n", (int)l2_ctx_eval(NULL, "5", 1, &out), (long)out);
    l2_ctx *a = l2_ctx_new();
    printf("ctx_eval no out: %d\n", (int)l2_ctx_eval(a, "5", 1, NULL));
    printf("ctx_eval no text: %d\n", (int)l2_ctx_eval(a, NULL, 0, &out));
    printf("ctx_eval failed: %d %ld\n", (int)l2_ctx_eval(a, "no-such-word", 12, &out), (long)out);
    printf("ctx a: %d", (int)l2_ctx_eval(a, "import stdlib.sl\nword f 41 end f 1 +", 36, &out));
    printf(" %ld\n", (long)out);
    l2_ctx *b = l2_ctx_new();
    out = 77;
    printf("ctx b noreturn: %d %ld\n", (int)l2_ctx_eval(b, "noreturn", 8, &out), (long)out);
    printf("ctx b: %d", (int)l2_ctx_eval(b, "import stdlib.sl\n2 3 +", 22, &out));
    printf(" %ld\n", (long)out);
    printf("ctx a again: %d", (int)l2_ctx_eval(a, "f", 1, &out));
    printf(" %ld\n", (long)out);
    char src[8192];
    put_module(argv[1], "x", "word __p 1 end\nword px __p end\n");
    put_module(argv[1], "y", "word __p 2 end\n");
    snprintf(src, sizeof src, "import stdlib.sl\nimport %s/x/m.sl\npx", argv[1]);
    printf("ctx a module: %d", (int)l2_ctx_eval(a, src, (int64_t)strlen(src), &out));
    printf(" %ld\n", (long)out);
    snprintf(src, sizeof src, "import %s/y/m.sl\nm.sl:__p", argv[1]);
    printf("ctx b module: %d", (int)l2_ctx_eval(b, src, (int64_t)strlen(src), &out));
    printf(" %ld\n", (long)out);
    l2_ctx_free(a);
    l2_ctx_free(b);
    if (l2_ks_available()) {
        uint8_t *buf = NULL;
        size_t n = 99;
        int rc = l2_ks_assemble("", &buf, &n);
        printf("asm empty: %d %zu\n", rc, n);
        free(buf);
        rc = l2_ks_assemble("; a comment\n", &buf, &n);
        printf("asm comment: %d %zu\n", rc, n);
        free(buf);
        printf("jit comment: %s\n", l2_jit_from_asm_cstr("; a comment\n") ? "code" : "null");
    }
    printf("done\n");
    return 0;
}
