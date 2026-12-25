# Repeated eval through libl2 does not grow the host's memory by more than
# a small bound per call (tools/l2_eval_leak.c, built with cc against the
# shared library, build/libl2s.so).
# Each eval kept about 4.4 KB before its tokens, top-level ops, their
# places and the import map were freed; then about
# 1 KB before an eval's top-level code (its words or definitions,
# records, tokens, text and code) was given back after it ran.
#
#   selfhost/l2s tools/l2tests/test_eval_leaks.sl -o build/l2tests/test_eval_leaks
#   build/l2tests/test_eval_leaks

import ./support.sl

#rss-growth [*, exe, exe_len, src, src_len | rounds] -> [* | kb]
# Runs the leak program for ROUNDS evals of the source: how many KB its
# resident size grew between the warm-up and the end.
word rss-growth
    let e en s sn n in
        e en cmd_new n int>s cmd_arg s sn cmd_arg 600000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        # "rss_before_kb=N rss_after_kb=M rounds=R"
        out split_ws
        let sl in
            sl strlist_len 2 < if "unexpected output: " out str_cat fail-test end
            sl 1 strlist_get "rss_after_kb=" strip_prefix drop parse_int drop
            sl 0 strlist_get "rss_before_kb=" strip_prefix drop parse_int drop
            -
        end
    end
end

test-each "the memory kept per eval"
    # (top-level code alone keeps none)
    ( "top-level" "1 2 + 3 * drop" 256 )
    # (a definition is kept, its record, text, ops and code; the arrays of
    # the size of the dictionary are not made again larger each time)
    ( "definition" "word leak-w dup * end 5 leak-w drop" 8192 )
    let name nn src srcn most in
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    let lib libn in
        "cc" cmd_new "-O1" cmd_arg "-o" cmd_arg "leak" scratch-path cmd_arg
        "tools/l2_eval_leak.c" root-path cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
        "leak" scratch-path src srcn 500 rss-growth
        "leak" scratch-path src srcn 3000 rss-growth
        # (bytes per eval over the 2500 more)
        swap - 1024 *
        let kept in
            kept most 2500 * < not if
                name nn ": " str_cat kept 2500 / int>s str_cat " bytes kept per eval" str_cat fail-test
            end
        end
    end
    end
end

test "eval'd code that fills the stack a C host lends it ends that eval, not the host"
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    "host.c" "#include \"l2.h\"
#include <stdio.h>
int main(int n, char **v) {
    for (int i = 1; i < n; i++) { int r = l2_eval_cstr(v[i]); printf(\"%d %d\\n\", l2_eval_last_failed(), r); fflush(stdout); }
    return 0;
}
" write-scratch 2drop
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "host" scratch-path cmd_arg "host.c" scratch-path cmd_arg
        "-I" "libs" root-path str_cat cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
    end
    "host" scratch-path cmd_new "1 2 +" cmd_arg "word f begin 1 again end f" cmd_arg "3 4 +" cmd_arg
    "word g 3 for r@ drop g end end noinline g" cmd_arg "5 6 +" cmd_arg run
    code 0 assert=
    out "0 3\n1 -1\n0 7\n1 -1\n0 11\n" assert-str=
    err "[error] eval: data stack overflow (calls too deep)
[error] eval: return stack overflow (calls too deep)
" assert-str=
end

test "what l2_compile and l2_jit_from_asm made stays when a context used before is freed"
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    "ctx.c" "#include \"l2.h\"
#include <stdio.h>
int main(void) {
    int64_t cells[64] = {0}, r = 0;
    l2_ctx *c = l2_ctx_new();
    l2_ctx_eval(c, \"word w 1 end w\", 14, &r);
    void *f = l2_compile_cstr(\"dup 3 * +\");
    l2_ctx_eval(c, \"w 1 +\", 5, &r);
    printf(\"%ld\\n\", (long)r);
    void *g = l2_jit_from_asm_cstr(\"add qword [r12], 5\\nret\");
    l2_ctx_free(c);
    cells[32] = 10;
    l2_invoke_trampoline(f, (uint64_t)&cells[32]);
    l2_invoke_trampoline(g, (uint64_t)&cells[32]);
    printf(\"%ld\\n\", (long)cells[32]);
    return 0;
}
" write-scratch 2drop
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "ctx" scratch-path cmd_arg "ctx.c" scratch-path cmd_arg
        "-I" "libs" root-path str_cat cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
    end
    "ctx" scratch-path cmd_new run
    code 0 assert=
    out "2\n45\n" assert-str=
end

#evals [*, src | src_len] -> [*]
# The C host src (its main calls run(TEXT), which prints the eval's status
# and result) built and run; its output is `out`.
word evals
    let s sn in
        "cc" have? not if "needs cc" skip-test end
        lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
        "h.c" "#include \"l2.h\"
#include <stdio.h>
#include <string.h>
#include <unistd.h>
static int64_t r;
static int ev(const char *s) { r = 0; return l2_eval_ex(s, strlen(s), &r); }
static void run(const char *s) { int f = ev(s); printf(\"%d %ld\\n\", f, f ? 0L : (long)r); fflush(stdout); }
int main(void) {
    alarm(60);
" s sn str_cat "    return 0;\n}\n" str_cat write-scratch 2drop
        let lib libn in
            "cc" cmd_new "-o" cmd_arg "h" scratch-path cmd_arg "h.c" scratch-path cmd_arg
            "-I" "libs" root-path str_cat cmd_arg lib libn cmd_arg
            "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
            code 0 assert=
        end
        "h" scratch-path cmd_new run
        code 0 assert=
    end
end

test "a failed eval's tries, finally parts and arenas are closed"
    "    run(\"import except.sl import arena.sl\");
    run(\"word a try 1000 @ drop catch drop end end a\");
    run(\"word b try 3 throw finally 1000 @ drop end end b\");
    run(\"word c arena-scope try 1000 @ drop finally 5 drop end end end c\");
    run(\"word d try drop drop catch drop end end compile-time d\");
    run(\"arena-scope try 3 exit catch drop end end 5\");
    run(\"exc_depth arena_current +\");
    run(\"try 7 throw catch 1 + end\");
" evals
    out "0 0\n1 0\n1 0\n1 0\n1 0\n0 3\n0 0\n0 8\n" assert-str=
end

test "a fault of compile-time code ends that eval, not the host"
    "    run(\"word z 0 @ drop end compile-time z\");
    run(\":asm i [*] -> [*] { ud2 } ; compile-time i\");
    run(\"3 4 +\");
" evals
    out "1 0\n1 0\n0 7\n" assert-str=
    err "error[ct-memory-fault]" assert-contains
end

test "compile-time code runs after a thousand evals whose compile-time code failed"
    "    ev(\"word a drop end word f 5 0 swap for i in i + end drop end\");
    if (!freopen(\"/dev/null\", \"w\", stderr)) return 1;
    for (int i = 0; i < 1500; i++) if (!ev(\"compile-time a\")) return 2;
    run(\"compile-time f 6\");
" evals
    out "0 6\n" assert-str=
end

test "what a failed eval left open does not reach the next one's text"
    # (the locals of a let not closed were seen by the next definitions: b
    # took a's cell for the word a; and each block left open counted, until
    # no definition with one more could be read)
    "    ev(\"import except.sl\");
    if (!freopen(\"/dev/null\", \"w\", stderr)) return 1;
    if (!ev(\"word q let a in\")) return 2;
    run(\"word a 7 end word b a end b\");
    for (int i = 0; i < 70000; i++) if (!ev(\"word q 3 for with x in x defer\")) return 3;
    run(\"word c let x in defer x end x 1 + end end 4 c +\");
    run(\"word d 0 5 for i in i 3 == if break end i + end end d\");
" evals
    out "0 7\n0 9\n0 3\n" assert-str=
end

test "a failed eval's :asm word is not run in place of a later one's"
    # (the code assembled for compile-time code was found by the word's
    # entry, which the next definition took)
    "    run(\":asm a [*] -> [* | n:int:rax] { mov rax, 1 } ; compile-time a nosuch\");
    run(\":asm b [*] -> [* | n:int:rax] { mov rax, 2 } ; macro m () `$( b )` emit ; m\");
    run(\":asm a [*] -> [* | n:int:rax] { mov rax, 3 } ; compile-time a 0 @\");
    run(\":asm c [*] -> [* | n:int:rax] { mov rax, 4 } ; macro m2 () `$( c )` emit ; m2\");
" evals
    out "1 0\n0 2\n1 0\n0 4\n" assert-str=
end

test "what the tables keep of a failed eval's words is not taken for the next ones'"
    # (their entries are the next definitions': a match took the literal of
    # the word c for d's, and a kind stayed defined)
    "    run(\"word a 6 end word b match [a] => 1 [_] => 0 end end 6 b\");
    run(\"word c 9 end nosuch\");
    run(\"word d 6 end word e match [d] => 1 [_] => 0 end end 6 e\");
    run(\"word c 9 end 0 @\");
    run(\"word d2 6 end word e2 match [d2] => 1 [_] => 0 end end 6 e2\");
    run(\"kind Metre int struct Pair field x int field y int end nosuch\");
    run(\"kind Metre float struct Pair field y int end Pair.size\");
" evals
    out "0 1\n1 0\n0 1\n1 0\n0 1\n1 0\n0 8\n" assert-str=
end

test "failing evals keep little memory"
    # (the ops of the definition an error came in stayed, 2 KB each)
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    "grow.c" "#include \"l2.h\"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
static long rss(void) {
    char l[256]; long k = 0;
    FILE *f = fopen(\"/proc/self/status\", \"r\");
    while (fgets(l, sizeof l, f)) if (!strncmp(l, \"VmRSS:\", 6)) k = atol(l + 6);
    fclose(f);
    return k;
}
int main(int n, char **v) {
    for (int i = 1; i + 1 < n; i += 2) {
        long k = 0;
        for (int j = 0; j < 4000; j++) { if (j == 1000) k = rss(); l2_eval_cstr(v[i]); }
        k = rss() - k;
        printf(\"%s: %s\\n\", v[i], k < atol(v[i + 1]) ? \"ok\" : \"grows\");
        if (k >= atol(v[i + 1])) printf(\"%ld KB\\n\", k);
    }
    return 0;
}
" write-scratch 2drop
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "grow" scratch-path cmd_arg "grow.c" scratch-path cmd_arg
        "-I" "libs" root-path str_cat cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
    end
    # (KB for 3000 evals)
    "grow" scratch-path cmd_new "word q if end" cmd_arg "4000" cmd_arg "begin" cmd_arg "4000" cmd_arg run
    code 0 assert=
    out "word q if end: ok\nbegin: ok\n" assert-str=
end
