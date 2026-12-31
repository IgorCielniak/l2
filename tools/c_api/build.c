/* bindings/l2.h's l2_build_* from a C host (tools/l2tests/test_l2_ctx.sl builds
 * and runs it): programs compiled from texts in memory, their diagnostics as
 * structs, and compile-time code that crashes, exits or never ends, which
 * the host outlives.  argv[1] is a directory to write to. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include "l2.h"

static volatile sig_atomic_t children;
static void on_child(int sig) { (void)sig; children++; }

static void report(const char *what, l2_build *b) {
    printf("%s: %d", what, l2_build_run(b));
    printf(", %d diagnostics\n", l2_build_diag_count(b));
    l2_diagnostic d;
    for (int i = 0; l2_build_diag(b, i, &d); i++) {
        const char *base = d.path ? strrchr(d.path, '/') : NULL;
        printf("  %s:%ld:%ld+%ld: %s [%s] %s\n", base ? base + 1 : "(none)", (long)d.line,
               (long)d.column, (long)d.length, d.severity, d.code, d.message);
    }
}

/* a build of one text that is only checked */
static l2_build *checking(const char *text) {
    l2_build *b = l2_build_new();
    l2_build_source(b, "main.sl", text, -1);
    l2_build_option(b, "--check");
    return b;
}

int main(int argc, char **argv) {
    if (argc < 2 || chdir(argv[1])) return 2;
    signal(SIGCHLD, on_child);

    /* a program and what it imports, neither a file */
    l2_build *b = l2_build_new();
    l2_build_source(b, "main.sl",
        "import stdlib.sl\nimport sub/util.sl\nimport again.sl\nword main twelve puti cr 0 end\n", -1);
    l2_build_source(b, "sub/util.sl", "[*] -> [* | int]\nword twelve 12 end\nnot this", 35);
    l2_build_source(b, "again.sl", "import sub/util.sl\n", -1);
    l2_build_option(b, "-o");
    l2_build_option(b, "app");
    report("app", b);
    fflush(stdout);
    if (system("./app")) return 1;
    children = 0;

    /* the same build again, now with an error; the host's evals see nothing
     * of it, nor it of theirs */
    int64_t v = 0;
    const char *mine = "import stdlib.sl\nword nope 5 end\nnope";
    int e = l2_eval_ex(mine, strlen(mine), &v);
    printf("eval: %d %ld\n", e, (long)v);
    l2_build_free(b);
    b = checking("import stdlib.sl\nword main\n    \"\\\"\u00e9\\\"\" 2drop nope 0\nend\n");
    report("error", b);
    report("again", b);
    l2_diagnostic d;
    l2_build_diag(b, 0, &d);
    printf("json: %.40s\n", d.json);
    printf("beyond: %d %d\n", l2_build_diag(b, -1, &d), l2_build_diag(b, 1000, &d));
    l2_build_free(b);

    /* what compile-time code prints */
    b = checking("import stdlib.sl\n[*] -> [*]\nword say \"from the build\" puts end\ncompile-time say\nword main 0 end\n");
    report("prints", b);
    long len = 0;
    const char *out = l2_build_output(b, &len);
    printf("output: %ld %s", len, out);
    l2_build_free(b);

    /* compile-time code that does not end, crashes, exits */
    b = checking("import stdlib.sl\nword spin while 1 do end end\ncompile-time spin\nword main 0 end\n");
    l2_build_set_timeout(b, 1000);
    report("endless", b);
    l2_build_free(b);
    b = checking("import stdlib.sl\nword bad 8 @ drop end\ncompile-time bad\nword main 0 end\n");
    int status = l2_build_run(b);
    printf("crash: %s\n", status ? "failed" : "ok");
    l2_build_free(b);
    b = checking("import stdlib.sl\nword leave 9 exit end\ncompile-time leave\nword main 0 end\n");
    printf("exit: %d\n", l2_build_run(b));
    l2_build_free(b);

    /* a file, one that is not there, and refusals */
    b = l2_build_new();
    l2_build_source(b, "none.sl", NULL, 0);
    report("missing", b);
    printf("refused: %d %d %d\n", l2_build_option(b, NULL), l2_build_option(NULL, "-O2"),
           l2_build_source(b, NULL, "", 0));
    l2_build_free(b);
    l2_build_free(NULL);

    /* no child is left, nor was the host told of one */
    printf("children: %d %d\n", (int)children, (int)waitpid(-1, NULL, WNOHANG));
    e = l2_eval_ex("nope 1 +", 8, &v);
    printf("eval: %d %ld\n", e, (long)v);
    return 0;
}
