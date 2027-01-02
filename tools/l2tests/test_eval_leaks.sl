# Repeated eval through libl2 does not grow the host's memory by more than
# a small bound per call (tools/l2tests/data/c_api/eval_leak.c, built with cc against the
# shared library, build/libl2s.so).
# Each eval kept about 4.4 KB before its tokens, top-level ops, their
# places and the import map were freed; then about
# 1 KB before an eval's top-level code (its words or definitions,
# records, tokens, text and code) was given back after it ran.
#
#   selfhost/l2s tools/l2tests/test_eval_leaks.sl -o build/l2tests/test_eval_leaks
#   build/l2tests/test_eval_leaks

import ./support.sl

# Runs the leak program for ROUNDS evals of the source: how many KB its
# resident size grew between the warm-up and the end.
[*, exe:ptr, exe_len:int, src:ptr, src_len:int | rounds:int] -> [* | kb:int]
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
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
    let lib libn in
        "cc" cmd_new "-O1" cmd_arg "-o" cmd_arg "leak" scratch-path cmd_arg
        "tools/l2tests/data/c_api/eval_leak.c" root-path cmd_arg lib libn cmd_arg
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
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
    "host.c" "#include \"l2.h\"
#include <stdio.h>
int main(int n, char **v) {
    for (int i = 1; i < n; i++) { int r = l2_eval_cstr(v[i]); printf(\"%d %d\\n\", l2_eval_last_failed(), r); fflush(stdout); }
    return 0;
}
" write-scratch 2drop
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "host" scratch-path cmd_arg "host.c" scratch-path cmd_arg
        "-I" "bindings" root-path str_cat cmd_arg lib libn cmd_arg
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
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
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
        "-I" "bindings" root-path str_cat cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
    end
    "ctx" scratch-path cmd_new run
    code 0 assert=
    out "2\n45\n" assert-str=
end

# The C host src (its main calls run(TEXT), which prints the eval's status
# and result) built and run; its output is `out`.
[*, src:ptr | src_len:int] -> [*]
word evals
    let s sn in
        "cc" have? not if "needs cc" skip-test end
        lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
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
            "-I" "bindings" root-path str_cat cmd_arg lib libn cmd_arg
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
    run(\"[*] -> [*] :asm i { ud2 } ; compile-time i\");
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
    for (int i = 0; i < 70000; i++) if (!ev(\"word q 3 for let x in x defer\")) return 3;
    run(\"word c let x in defer x end x 1 + end end 4 c +\");
    run(\"word d 0 5 for i in i 3 == if break end i + end end d\");
" evals
    out "0 7\n0 9\n0 3\n" assert-str=
end

test "a failed eval's :asm word is not run in place of a later one's"
    # (the code assembled for compile-time code was found by the word's
    # entry, which the next definition took)
    "    run(\"[*] -> [* | n:int:rax] :asm a { mov rax, 1 } ; compile-time a nosuch\");
    run(\"[*] -> [* | n:int:rax] :asm b { mov rax, 2 } ; macro m () `$( b )` emit ; m\");
    run(\"[*] -> [* | n:int:rax] :asm a { mov rax, 3 } ; compile-time a 0 @\");
    run(\"[*] -> [* | n:int:rax] :asm c { mov rax, 4 } ; macro m2 () `$( c )` emit ; m2\");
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
    run(\"type Metre int struct Pair field x int field y int end nosuch\");
    run(\"type Metre float struct Pair field y int end Pair.size\");
" evals
    out "0 1\n1 0\n0 1\n1 0\n0 1\n1 0\n0 8\n" assert-str=
end

test "a block word of a failed eval's import is made again by the next one"
    # (the name of its operation was in the failed eval's memory)
    "    run(\"import str.sl nosuch\"); run(\"import arena.sl nosuch\");
    run(\"import arena.sl nosuch\");
    run(\"import arena.sl word a arena-scope 8 drop end 7 end a\");
" evals
    out "1 0\n1 0\n1 0\n0 7\n" assert-str=
end

# A C host: grow SETUP WARM N KB TEXT...: each TEXT eval'd WARM + N times, and
# by how much the N evals made its resident size grow when it is KB or more.
[*] -> [*, exe:ptr | exe_len:int]
word grow-host
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
    "grow.c" "#include \"l2.h\"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <sys/prctl.h>
/* What it has of its own: pages of files come and go with the memory that is free, and its own
   go to the swap and come back.  Each mapping's, in m: how many. */
struct map { unsigned long from, to; long kb; } before[9999], after[9999];
static int maps(struct map *m) {
    char l[4096]; int n = -1;
    FILE *f = fopen(\"/proc/self/smaps\", \"r\");
    while (n < 9998 && fgets(l, sizeof l, f)) {
        unsigned long a, b;
        if (sscanf(l, \"%lx-%lx \", &a, &b) == 2) m[++n] = (struct map){a, b, 0};
        else if (!strncmp(l, \"Anonymous:\", 10)) m[n].kb += atol(l + 10);
        else if (!strncmp(l, \"Swap:\", 5)) m[n].kb += atol(l + 5);
    }
    fclose(f);
    return n + 1;
}
/* The mappings that have more than those at the same place had (new ones: all). */
static void grown(int nb, int na) {
    for (int i = 0; i < na; i++) {
        long had = 0;
        for (int j = 0; j < nb; j++) if (before[j].from < after[i].to && before[j].to > after[i].from) had += before[j].kb;
        if (after[i].kb > had) printf(\"  %lx-%lx: %ld -> %ld KB\\n\", after[i].from, after[i].to, had, after[i].kb);
    }
}
int main(int n, char **v) {
    /* (no large pages: the kernel makes one of small ones when it has the time, and 2 MB more are counted) */
    prctl(PR_SET_THP_DISABLE, 1, 0, 0, 0);
    long warm = atol(v[2]), evals = atol(v[3]), most = atol(v[4]);
    l2_eval_cstr(v[1]);
    if (l2_eval_last_failed()) puts(\"the setup failed\");
    for (int i = 5; i < n; i++) {
        long k = 0, failed = 0;
        int nb = 0, na;
        /* (one that grew is run as often once more: what is kept once - a table made bigger
           somewhere behind the warming - is no leak, and does not come again) */
        for (int again = 0; again < 2 && (!again || k >= most); again++) {
            long first = again ? 0 : warm;
            k = failed = 0;
            for (long j = 0; j < first + evals; j++) {
                if (j == first) nb = maps(before);
                l2_eval_cstr(v[i]);
                failed += l2_eval_last_failed();
                if (!j && !again && !freopen(\"/dev/null\", \"w\", stderr)) return 2;
            }
            na = maps(after);
            for (int j = 0; j < na; j++) k += after[j].kb;
            for (int j = 0; j < nb; j++) k -= before[j].kb;
            if (failed != first + evals) printf(\"%s: %ld failed\\n\", v[i], failed);
        }
        if (k >= most) { printf(\"%s: %ld KB\\n\", v[i], k); grown(nb, na); }
    }
    puts(\"done\");
    return 0;
}
" write-scratch 2drop
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "grow" scratch-path cmd_arg "grow.c" scratch-path cmd_arg
        "-I" "bindings" root-path str_cat cmd_arg lib libn cmd_arg
        "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
    end
    "grow" scratch-path
end

# The setup with an :asm word of so many lines that the assembler's memo of
# lines is full (1 MB at most): it does not grow during the evals then.
[* | setup:str] -> [* | setup:str]
word memo-full
    100000 strbuf_new -rot strbuf_append "\n[*] -> [*]\n:asm memo_full {\n" strbuf_append
    4000 for j in j 100000 + swap "mov rax, " strbuf_append swap strbuf_append_int "\n" strbuf_append end
    "} ;\n" strbuf_append strbuf_detach
end

# What a failing eval made is given back when it ends: 0 KB over 10000 of a
# kind (the limit is for what the C library and the kernel round).
@timeout 600000
test "10000 failing evals of a kind keep no memory"
    grow-host cmd_new "import lang/gvars.sl import except.sl import fmt.sl" memo-full cmd_arg "500" cmd_arg "10000" cmd_arg "64" cmd_arg
    # (an unknown word; what is left open)
    "nosuch" cmd_arg
    "begin" cmd_arg
    "word q if end" cmd_arg
    # (an effect above its word, with a type that has an effect)
    "[*, a:int, b:ptr | cmp:(int -> bool)] -> [* | n:int]\nword q drop drop nosuch end" cmd_arg
    "word q let a in" cmd_arg
    "word q defer nosuch end end" cmd_arg
    "word q for i in i nosuch end end" cmd_arg
    "word q 5 match [1] => 2 nosuch end end" cmd_arg
    "word q 5 match [\"a\"|\"b\"] => 2 [_] =>" cmd_arg
    "word q try 1 drop catch nosuch end end" cmd_arg
    "word q \"abc" cmd_arg
    # (what a definition's tables have)
    "word q 1.5 \"s\" [ 1 2 ] nosuch end" cmd_arg
    "struct S field a int field b S* end nosuch" cmd_arg
    # (the records of calls with a literal format)
    "word q 1 \"%d\" printf 2 \"%v\" printf nosuch end" cmd_arg
    "const K 5 K nosuch" cmd_arg
    "global g 5 g! nosuch" cmd_arg
    "extern strlen 1 1 strlen nosuch" cmd_arg
    "macro m (a) `$a nosuch` emit ; m 1" cmd_arg
    ":asm q { foo rax } ;" cmd_arg
    "import nosuch.sl" cmd_arg
    # (compile-time code)
    "word a list-new 5 list-append drop end compile-time a nosuch" cmd_arg
    "word a map-new \"x\" 5 map-set drop end immediate word b a nosuch end" cmd_arg
    "word a 0 @ drop end compile-time a" cmd_arg
    "word a 0 static-assert end compile-time a" cmd_arg
    # (the code's own errors)
    "0 @" cmd_arg
    "1 0 /" cmd_arg
    "drop" cmd_arg
    "\"abc\" drop drop 1.5 drop 0 @" cmd_arg
    "word q dup * end 5 q 0 @" cmd_arg
    "word q q q end q" cmd_arg
    "3 throw" cmd_arg 590000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
end

@timeout 600000
test "failing evals that import, or use compile-time libraries, keep no memory"
    grow-host 2dup cmd_new "import stdlib.sl" memo-full cmd_arg "100" cmd_arg "300" cmd_arg "64" cmd_arg
    "import str.sl nosuch" cmd_arg "import json.sl nosuch" cmd_arg
    "import lang/enum.sl enum E a b end nosuch" cmd_arg "import lang/template.sl nosuch" cmd_arg 290000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
    cmd_new "import lang/enum.sl import lang/derive.sl import lang/modifiers.sl" memo-full cmd_arg "100" cmd_arg "2000" cmd_arg "64" cmd_arg
    "enum E a b c end nosuch" cmd_arg "bits B x y end nosuch" cmd_arg
    "variant V case none case some v int end nosuch" cmd_arg
    "struct P field x int field y int end\nderive eq hash for P\nnosuch" cmd_arg
    "word q 5 drop end timed \"x\" nosuch" cmd_arg
    "enum E a b c end E.b 0 @" cmd_arg 290000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
end

@timeout 600000
test "failing imports of modules that rename the library's words or change the rules keep no memory"
    # (the few KB are tables that grow; each of these evals takes up to 47 MB)
    grow-host cmd_new "import stdlib.sl" cmd_arg "10" cmd_arg "10" cmd_arg "1500" cmd_arg
    "import async_uring.sl nosuch" cmd_arg "import async_test.sl nosuch" cmd_arg "import sqlite/tables.sl nosuch" cmd_arg
    "import lang/typeinfo.sl nosuch" cmd_arg "import web/login.sl nosuch" cmd_arg 290000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
end

# What compile-time code maps itself (`alloc`, a large block of the heap), and the words
# it has for a struct's fields, go with the eval too; and what the assembler takes for the
# :asm words it calls (memset's has lines with xmm registers).
@timeout 600000
test "a failing eval whose compile-time code maps memory or reads structs keeps none"
    # (the library's own heap is now more and now less full, by some 200 KB, for 1500 evals as for
    # 8000: so many evals that half a KB for each is much more)
    grow-host cmd_new "import stdlib.sl" memo-full cmd_arg "400" cmd_arg "3000" cmd_arg "300" cmd_arg
    "word zz 9000 alloc 9000 1 memset end compile-time zz nosuch" cmd_arg
    # (the heap itself is the eval's: one from before it would keep the block)
    "import hma.sl word zz 3000000 halloc 3000000 1 memset end compile-time zz nosuch" cmd_arg
    "struct Q9 field a int field b int end word zz 4096 alloc as Q9 let q:Q9 in 1 q.a! q.a@ q.b! end end compile-time zz nosuch" cmd_arg 290000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
end

test "a word a failed eval gave another name has its own again"
    "    run(\"word fa 1 end word fb 2 end word fa 3 end fa\");
    run(\"word ren \\\"fa\\\" \\\"fz\\\" ct-def-rename \\\"fa\\\" \\\"fy\\\" ct-def-rename \\\"fb\\\" \\\"fa\\\" ct-def-rename end compile-only compile-time ren word fb 9 end nosuch\");
    run(\"fa fb 10 * +\");
    run(\"fz\");
    run(\"word ren \\\"fb\\\" \\\"fz\\\" ct-def-rename end compile-only compile-time ren word fb 9 end 0 @\");
    run(\"fa fb 10 * +\");
    run(\"word ren \\\"fb\\\" \\\"fz\\\" ct-def-rename end compile-only compile-time ren word fb 9 end fb fz +\");
    run(\"fb fz +\");
" evals
    out "0 3\n1 0\n0 23\n1 0\n1 0\n0 23\n0 11\n0 11\n" assert-str=
end

# (Where the importer of a file went on was kept by the file's number, in
# memory the failed eval gave back: the next file of the number crashed.)
test "a file a failed eval imported is read again by the next"
    "again_b.sl" "import lang/short_circuit.sl\nword b1 let a in a 1 > and-if a 5 < end end end\n" write-scratch 2drop
    "again_a.sl" "import stdlib.sl\nimport again_b.sl\nimport lang/is.sl
word a1 let a in a is? [1 | 5..7] and-if a b1 end if 1 else 2 end end end\n" write-scratch
    let p pn in
        "    char t[2000]; int n = 0;
    if (!freopen(\"/dev/null\", \"w\", stderr)) return 1;
    for (int k = 1; k < 6; k++)
        for (int i = 0; i < 40; i++) {
            snprintf(t, sizeof t, \"import %s nosuch\", \"" p pn str_cat "\"); n += ev(t) != 0;
            for (int j = 0; j < k; j++) {
                snprintf(t, sizeof t, \"word w%d \\\"str%d\\\" let a k in a k + end end\", j, i); n += ev(t);
            }
        }
    printf(\"%d\\n\", n);
" str_cat evals
    end
    out "200\n" assert-str=
end

# What stays of an eval whose code ran and failed: what the host may have an
# address in, the code of a text that took one and a global's place, about 100
# bytes (its text, ops and names do not stay).
test "a failing eval that took a word's address, or made a global, keeps their place only"
    grow-host cmd_new "import lang/gvars.sl" cmd_arg "7000" cmd_arg "10000" cmd_arg "1500" cmd_arg
    "word q 1 end &q 0 @" cmd_arg "global g g @ 0 @" cmd_arg 100000 cmd_timeout run
    code 0 assert=
    out "done\n" assert-str=
end

# An L2 host: each text 8000 times, then the growth of what it has of its own (the
# resident size without the pages of files, which come and go) in pages
# over 10000 more when it is 16 or more.
[*] -> [*, addr:ptr | len:int]
word l2-host-source
    "import stdlib.sl
import eval.sl
import fs.sl
import str.sl
[*] -> [* | n:int]
word pages
    \"/proc/self/statm\" file_read ignore
    split_ws let l:List(str) in l 1 strlist_get parse_int drop l 2 strlist_get parse_int drop - end
end
[*, text:any | n:int] -> [*]
word grows
    let a n in
        8000 for a n eval drop end
        pages 10000 for a n eval drop end
        pages swap - 16 >= if a n puts end
    end
end
word main
    \"nosuch\" grows
    \"word q 5 match [1] => 2 nosuch end end\" grows
    \"word q let a in\" grows
    \"struct S field a int end nosuch\" grows
    \"\\\"abc\\\" drop drop 0 @\" grows
    \"word q dup * end 5 q 1 0 /\" grows
    \"word w 6 7 * end w\" eval drop puti cr
    0
end
"
end

@timeout 600000
test "failing evals keep no memory in an L2 host"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "l2host.sl" l2-host-source write-scratch
        let p pn in
            "l2host" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 300000 cmd_timeout run
                code 0 assert=
                out "42\n" assert-str=
            end
        end
    end
end

# Failing evals between good ones, in a random order: what the good ones
# defined (words, by calls and inlined; strings, matches, macros, consts,
# globals) is theirs when it is used later, also when a failing text defined
# the name again.
test "evals that fail between those that do not: what is defined stays right"
    "    static long val[64], glob[64]; static int kind[64], of[64], nwas[64]; static long was[64][400];
    static const char *bad[] = {
        \"nosuch\", \"word z let a b in\", \"word z 5 match [1] => 2 nosuch end end\",
        \"struct T field a int end word t T.size end t nosuch\", \"\\\"xy\\\" drop u8@ 0 @\", \"1.5 drop 0 @\",
        \"macro z (a) `$a nosuch` emit ; z 1\", \"word z 3 for i in i drop end end z 1 0 /\",
        \"[*] -> [* | n:int:rax] :asm z { mov rax, 5 } ; compile-time z z 0 @\",
        \"word z list-new 1 list-append drop end compile-time z nosuch\", \"import str.sl nosuch\",
        \"import except.sl 3 throw\", \"word z &z drop 0 @ end z\", \"\\\"str7\\\" drop 5 + 0 @\" };
    static const char *again[] = {
        \"word w%d %ld end nosuch\", \"word w%d %ld end word y w%d end y 0 @\", \"const w%d %ld nosuch\",
        \"macro w%d (a) $a %ld ; nosuch\", \"inline word w%d %ld end w%d 1 0 /\", \"word w%d [ %ld 2 ] drop end w%d 0 @\" };
    unsigned long s = 7; char t[256]; long bads = 0, uses = 0;
#define RND(n) ((s = s * 6364136223846793005UL + 1442695040888963407UL) >> 33) % (n)
    ev(\"import lang/gvars.sl\");
    if (!freopen(\"/dev/null\", \"w\", stderr)) return 1;
    for (int step = 0; step < 6000; step++) {
        int i = RND(64); long n = RND(100000);
        for (int k = RND(3); k > 0; k--, bads++) {
            if (RND(3)) snprintf(t, sizeof t, \"%s\", bad[RND(14)]);
            else snprintf(t, sizeof t, again[RND(6)], i, n + 1, i);
            if (!ev(t)) { printf(\"did not fail: %s\\n\", t); return 1; }
        }
        if (RND(3) == 0) {
            int j = RND(64); val[i] = n;
            switch (kind[i] = 1 + RND(7)) {
            case 1: snprintf(t, sizeof t, \"word w%d %ld end\", i, n); break;
            case 2: snprintf(t, sizeof t, \"word w%d 3 match [1] => 2 [3] => %ld [_] => 4 end end\", i, n); break;
            case 3: snprintf(t, sizeof t, \"word w%d \\\"str%ld\\\" let a k in a 3 + u8@ k 0 * + end end\", i, n); { char d[32]; snprintf(d, 32, \"%ld\", n); val[i] = d[0]; } break;
            case 4: snprintf(t, sizeof t, \"const w%d %ld\", i, n); break;
            case 5: snprintf(t, sizeof t, \"[*] -> [* | n:int:rax] inline :asm w%d { mov rax, %ld } ;\", i, n); break;
            case 6: snprintf(t, sizeof t, \"word w%d 0 %ld for i in i + end end\", i, n % 50); val[i] = (n % 50) * (n % 50 - 1) / 2; break;
            default: if (!kind[j] || kind[j] == 7 || j == i) { kind[i] = 1; snprintf(t, sizeof t, \"word w%d %ld end\", i, n); }
                     else { snprintf(t, sizeof t, \"word w%d w%d 1 + end\", i, j); val[i] = val[j] + 1; of[i] = j; } break;
            }
            if (ev(t)) { printf(\"failed: %s\\n\", t); return 1; }
            was[i][nwas[i]++] = val[i];
        } else if (RND(4) == 0) {
            if (glob[i]) snprintf(t, sizeof t, \"g%d @ %ld + g%d! g%d @\", i, n, i, i);
            else snprintf(t, sizeof t, \"global g%d g%d @ %ld + g%d! g%d @\", i, i, n, i, i);
            glob[i] += n;
            if (ev(t) || r != glob[i]) { printf(\"%s: %ld, not %ld\\n\", t, (long)r, glob[i]); return 1; }
        } else if (kind[i]) {
            uses++;
            snprintf(t, sizeof t, \"w%d\", i);
            if (ev(t)) { printf(\"%s failed\\n\", t); return 1; }
            /* (a word it calls that was defined again since: one of its later values, when not inlined) */
            if (r != val[i] && kind[i] == 7) {
                int k = 0;
                while (k < nwas[of[i]] && was[of[i]][k] + 1 != r) k++;
                if (k < nwas[of[i]]) continue;
            }
            if (r != val[i]) { printf(\"step %d %s (%d): %ld, not %ld\\n\", step, t, kind[i], (long)r, val[i]); return 1; }
        }
    }
    printf(\"%d %d\\n\", bads > 4000, uses > 1500);
" evals
    out "1 1\n" assert-str=
end

# What a failed eval's checks were still to look at goes with it.
test "a good eval after one that failed late, or after a priority alone"
    "    const char *bad[] = {
        \"5 match [nothere 1] => 1 [_] => 2 end\",
        \"5 match [nothere] => 1 [_] => 2 end\",
        \"[* | a:ptr] -> [* | any] word impure @ end pure\",
        \"import stdlib.sl [* | a:ptr] -> [* | any] word impure2 @ end pure 1 drop\",
    };
    int n = 0;
    if (!freopen(\"/dev/null\", \"w\", stderr)) return 1;
    for (int i = 0; i < 4; i++) {
        n += ev(bad[i]) != 0;
        n += ev(\"4 3 +\") == 0 && r == 7;
        n += ev(\"word late_user 5 match [late_one] => 8 [_] => 9 end end word late_one 5 end late_user\") == 0 && r == 8;
    }
    ev(\"priority 4\");
    n += ev(\"1 2 +\") != 0;
    n += ev(\"1 2 +\") == 0 && r == 3;
    /* (what the output held before is not the failed text's to replace; the words made
       when they are used are found after it) */
    ev(\"import stdlib.sl import lang/gvars.sl import lang/enum.sl global gone 5 gone!\");
    n += ev(\"[*] -> [*] word wipe list-new ct-output-set-data list-new ct-output-set-bss end compile-only compile-time wipe nosuch\") != 0;
    n += ev(\"gone@\") == 0 && r == 5;
    n += ev(\"[*] -> [*] word own list-new \\\"kept: dq 41\\\" list-append ct-output-set-data end compile-only compile-time own [*] -> [* | int] :asm kept_value { sub r12, 8\\n mov rax, [rel kept]\\n mov [r12], rax } ; kept_value\") == 0 && r == 41;
    n += ev(\"gone@ kept_value +\") == 0 && r == 46;
    n += ev(\"1 nosuch\") != 0;
    n += ev(\"global gtwo 7 gtwo! gtwo@\") == 0 && r == 7;
    printf(\"%d\\n\", n);
" evals
    out "20\n" assert-str=
end
