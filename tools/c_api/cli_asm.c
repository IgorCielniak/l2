/* libl2's l2_cli and l2_ks_assemble from a C host (tools/l2tests/
 * test_l2_ctx.sl builds and runs it): argv[1] a program to compile, argv[2]
 * where to write it.  The compile runs in a child of the host, so a failed
 * one returns its status and the host goes on (--version names the tree's
 * l2s, not the host); l2_ks_assemble's bytes are
 * the host's to free (keystone's in libl2c, when it has it; l2s's own
 * assembler in libl2s). */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include "l2.h"

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    printf("before\n");
    char *good[] = {"l2", argv[1], "-o", argv[2], "--no-cache", NULL};
    int rc = l2_cli(5, good);
    printf("cli: %d\n", rc);
    char *bad[] = {"l2", "/nonexistent/none.sl", NULL};
    rc = l2_cli(2, bad);
    printf("cli missing: %d\n", rc);
    /* (--version's commit is the tree's l2s's, not the host's) */
    char *ver[] = {"l2", "--version", NULL};
    rc = l2_cli(2, ver);
    printf("cli version: %d\n", rc);
    if (l2_ks_available()) {
        uint8_t *buf = NULL;
        size_t n = 0;
        rc = l2_ks_assemble("mov eax, 42\nadd rax, rbx\nret\n", &buf, &n);
        printf("asm: %d", rc);
        for (size_t i = 0; i < n; i++) printf(" %02x", buf[i]);
        printf("\n");
        free(buf);
        rc = l2_ks_assemble("frob eax\n", &buf, &n);
        printf("asm bad: %d %zu\n", rc, n);
    } else {
        printf("asm: unavailable\n");
    }
    int64_t v = 0;
    rc = l2_eval_ex("2 3 +", 5, &v);
    printf("eval: %d %ld\n", rc, (long)v);
    return 0;
}
