# libl2's contexts (l2_ctx_*) in the shared library (lib-so:
# build/libl2s.so): separate definitions, the
# sandbox and evals from threads (tools/l2tests/data/c_api/ctx_threads.c, built with
# cc; ctx_storm.c: with failing evals between), contexts freed (tools/l2tests/data/c_api/ctx_many.c), l2_cli and l2_ks_assemble (tools/l2tests/data/c_api/cli_asm.c), the arguments
# the C API refuses and contexts kept apart (tools/l2tests/data/c_api/api_edges.c),
# compiles from texts in memory (tools/l2tests/data/c_api/build.c, and stdlib's
# l2build.sl from L2),
# and the Python bindings (bindings/l2.py, run as a Python program with
# L2_LIB naming that library).
#
#   selfhost/l2s tools/l2tests/test_l2_ctx.sl -o build/l2tests/test_l2_ctx
#   build/l2tests/test_l2_ctx

import ./support.sl

# The target's shared library (the test is skipped, or fails under
# L2_REQUIRE_TARGET=1, when it is not built).
[*] -> [*, addr:ptr | len:int]
word need-lib
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
end

test "C contexts and threads"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "ctx_threads" scratch-path cmd_arg
        "tools/l2tests/data/c_api/ctx_threads.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg
        "-ldl" cmd_arg "-lpthread" cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "ctx_threads" scratch-path cmd_new root cmd_cwd 300000 cmd_timeout run
    code 0 assert=
    out "a: 42
b: 3
sandbox syscall: 1
hi
sandbox puts: 0 7
sandbox asm: 1
thread 0: 100
thread 1: 200
thread 2: 300
thread 3: 400
" assert-str=
    err "[eval-sandboxed] 'syscall' is not allowed" assert-contains
    err "[eval-sandboxed] an :asm definition is not allowed" assert-contains
end

test "contexts on eight threads at once, with evals that fail"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "ctx_storm" scratch-path cmd_arg
        "tools/l2tests/data/c_api/ctx_storm.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg "-lpthread" cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "ctx_storm" scratch-path cmd_new root cmd_cwd 300000 cmd_timeout run
    code 0 assert=
    out "wrong: 0\n" assert-str=
end

# (the last one runs compile-time code after an eval whose memory was given
# back, 1 2 +)
test "an error in a thread the text's compile-time code started fails the eval"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    "t.c" "#include \"l2.h\"
#include <stdio.h>
#include <string.h>
static void ev(const char *t)
{
	int64_t r = 0;
	int st = l2_eval_ex(t, (long)strlen(t), &r);
	printf(\"[%d %ld]\\n\", st, (long)r);
	fflush(stdout);
}
int main(void)
{
	ev(\"import stdlib.sl\\nimport threads.sl\\nimport except.sl\");
	ev(\"word bad throw end word go &bad 7 thread_spawn ignore dup thread_join drop thread_free end compile-time go\");
	ev(\"1 2 +\");
	ev(\"word sq dup * end word go2 &sq 7 thread_spawn ignore dup thread_join puti cr thread_free end compile-time go2\");
	return 0;
}
" write-scratch
    let lib libn src srcn in
        "cc" cmd_new "-o" cmd_arg "t" scratch-path cmd_arg src srcn cmd_arg
        "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "t" scratch-path cmd_new root cmd_cwd 60000 cmd_timeout run
    code 0 assert=
    out "[0 0]\n[1 0]\n[0 3]\n49\n[0 0]\n" assert-str=
    err "error[ct-uncaught-throw]" assert-contains
end

test "no address space for the session: a failed eval, and a good one once there is"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    "t.c" "#include \"l2.h\"
#include <stdio.h>
#include <sys/resource.h>
static void ev(void)
{
	int64_t r = 0;
	int st = l2_eval_ex(\"1 2 +\", 5, &r);
	printf(\"[%d %ld]\\n\", st, (long)r);
}
int main(void)
{
	struct rlimit all, l;
	getrlimit(RLIMIT_AS, &all);
	l = all;
	l.rlim_cur = 3L << 30;
	setrlimit(RLIMIT_AS, &l);
	ev();
	setrlimit(RLIMIT_AS, &all);
	ev();
	return 0;
}
" write-scratch
    let lib libn src srcn in
        "cc" cmd_new "-o" cmd_arg "t" scratch-path cmd_arg src srcn cmd_arg
        "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "t" scratch-path cmd_new root cmd_cwd 60000 cmd_timeout run
    code 0 assert=
    out "[1 0]\n[0 3]\n" assert-str=
    err "[error] eval: cannot map memory\n" assert-str=
end

test "50 contexts used and freed leave the address space as it was"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "ctx_many" scratch-path cmd_arg
        "tools/l2tests/data/c_api/ctx_many.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "ctx_many" scratch-path cmd_new root cmd_cwd 300000 cmd_timeout run
    code 0 assert=
    out "failed: 0\nkept: nothing\n" assert-str=
end

test "l2_cli and l2_ks_assemble from C"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "cli_asm" scratch-path cmd_arg
        "tools/l2tests/data/c_api/cli_asm.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "prog.sl" "import stdlib.sl\nword main \"built by l2_cli\" puts 0 end\n" write-scratch 2drop
    "cli_asm" scratch-path cmd_new "prog.sl" scratch-path cmd_arg "prog" scratch-path cmd_arg
    300000 cmd_timeout run
    code 0 assert=
    # (the compile's [info] line between: the child's, on the same stdout)
    out "before\n" assert-starts-with
    out "cli: 0\ncli missing: 1\n" assert-contains
    # (--version: the tree's commit, as the tree's l2s prints it, with the
    # host outside the tree)
    "selfhost/l2s" root-path cmd_new "--version" cmd_arg run
    out str_copy
    "l2cli" mkdtemp
    let va vn da dn res in
        res 0 assert=
        "cp" cmd_new "cli_asm" scratch-path cmd_arg da dn cmd_arg run
        da dn "cli_asm" path_join cmd_new "prog.sl" scratch-path cmd_arg "prog" scratch-path cmd_arg
        300000 cmd_timeout run
        da dn "cli_asm" path_join unlink ignore da dn rmdir ignore
        out va vn "cli version: 0\n" str_cat assert-contains
    end
    out "asm: unavailable" contains? not if
        out "asm: 0 b8 2a 00 00 00 48 01 d8 c3\nasm bad: -1 0\n" assert-contains
    end
    out "eval: 0 5\n" assert-ends-with
    err "failed to read /nonexistent/none.sl" assert-contains
    "prog" scratch-path cmd_new run
    out "built by l2_cli\n" assert-str=
end

# The C API given no text, a length below 0, no out or no context: errors,
# not faults; a failed context eval leaves *out as it was; a text of no
# instructions is an error of l2_ks_assemble and l2_jit_from_asm, not a
# fault; and a new context sees nothing of another's state (a `noreturn`
# with no definition before it in its own text is an error; a module named
# as one another context imported gets the same unit name).
test "the C API's refusals and contexts kept apart"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-o" cmd_arg "api_edges" scratch-path cmd_arg
        "tools/l2tests/data/c_api/api_edges.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg
        "-ldl" cmd_arg "-lpthread" cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "api_edges" scratch-path cmd_new scratch cmd_arg root cmd_cwd 300000 cmd_timeout run
    code 0 assert=
    out "eval_ex no out: 1
eval_ex no text: 1
eval_ex length below 0: 1 77
eval_cstr no text: -1
compile_cstr no text: null
jit no text: null
ctx_eval no context: 1 77
ctx_eval no out: 1
ctx_eval no text: 1
ctx_eval failed: 1 77
ctx a: 0 42
ctx b noreturn: 1 77
ctx b: 0 5
ctx a again: 0 41
ctx a module: 0 1
ctx b module: 0 2
" assert-starts-with
    out "asm empty" contains? if
        out "asm empty: -1 0\nasm comment: -1 0\njit comment: null\n" assert-contains
    end
    out "done\n" assert-ends-with
    err "'noreturn' must follow a definition" assert-contains
end

# Programs compiled from texts in memory (l2_build_*): imports among the
# texts, diagnostics, and compile-time code that crashes, exits or never ends,
# in a child the host is not told of.
test "builds from C: l2_build_*"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    let lib libn in
        "cc" cmd_new "-Wall" cmd_arg "-Werror" cmd_arg "-o" cmd_arg "builds" scratch-path cmd_arg
        "tools/l2tests/data/c_api/build.c" root-path cmd_arg "-I" "bindings" root-path str_cat cmd_arg
        lib libn cmd_arg "-Wl,-rpath," lib libn path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "builds" scratch-path cmd_new scratch cmd_arg 300000 cmd_timeout run
    code 0 assert=
    out "app: 0, 0 diagnostics
12
eval: 0 5
error: 1, 1 diagnostics
  main.sl:3:19+1: error [emission-unknown-word] unknown word 'nope'
again: 1, 1 diagnostics
  main.sl:3:19+1: error [emission-unknown-word] unknown word 'nope'
json: {\"severity\":\"error\",\"code\":\"emission-unk
beyond: 0 0
prints: 0, 0 diagnostics
output: 15 from the build
endless: -2, 0 diagnostics
crash: failed
exit: 0
missing: 1, 1 diagnostics
  (none):0:0+0: error [] failed to read none.sl
refused: -1 -1 -1
children: 0 -1
eval: 0 6
" assert-str=
end

# The same from L2 (stdlib/l2build.sl), in a program that evals too: its
# words are not the build's.
test "builds from L2: l2build.sl"
    need-lib 2drop
    "b.sl" "import stdlib.sl
import eval.sl
import l2build.sl
word run-it
    let b in
        b l2_build_run puti cr
        b l2_build_diags for i in
            b i l2_build_diag
            let d in
                d BuildDiag.line@ puti \":\" write_buf d BuildDiag.column@ puti \" \" write_buf
                d BuildDiag.message@ dup strlen puts
            end
        end
        b l2_build_output puts
    end
end
word main
    \"word mine 41 end mine 1 +\" eval drop puti cr
    l2_build_new
    let b in
        b \"main.sl\" \"import util.sl\\nword main twelve mine 0 end\" l2_build_source
        b \"util.sl\" \"import stdlib.sl\\n[*] -> [* | int]\\nword twelve 12 end\" l2_build_source
        b \"--check\" l2_build_option
        b 60000 l2_build_timeout
        b run-it
        b 0 l2_build_diag 0 != puti b 1 l2_build_diag as int puti cr
        b l2_build_free
    end
    l2_build_new
    let b in
        b \"main.sl\" \"import stdlib.sl\\n[*] -> [*]\\nword hi \\\"hi\\\" puts end\\ncompile-time hi\\nword main 0 end\" l2_build_source
        b \"--check\" l2_build_option
        b run-it
        b l2_build_free
    end
    0 l2_build_free
    \"mine\" eval drop puti cr
    0
end
" write-scratch
    let p pn in
        compiler-path cmd_new p pn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "b" scratch-path cmd_arg
        "L2S_LIB" lib-so cmd_env run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "b" scratch-path cmd_new scratch cmd_cwd 300000 cmd_timeout run
    code 0 assert=
    out "42\n1\n2:18 unknown word 'mine'\n\n10\n0\nhi\n\n41\n" assert-str=
end

test "the Python bindings"
    need-lib
    ".venv/bin/python" root-path is_file? not if
        "python3" have? not if "Python is not installed" skip-test end
    end
    let lib libn in
        root python-in "-c" cmd_arg
        "import sys
sys.path.insert(0, \"" "bindings" root-path str_cat "\")
import l2
with l2.Context() as c:
    c.eval(\"import stdlib.sl\\nword sq dup * end\")
    print(c.eval(\"7 sq\"))
    try:
        c.eval(\"nosuchword\")
    except l2.L2Error:
        print(\"error\")
s = l2.Context(sandbox=True)
try:
    s.eval(\"extern int getpid()\")
except l2.L2Error:
    print(\"refused\")
print(l2.eval(\"import stdlib.sl\\n3 4 +\"))
" str_cat cmd_arg
        "L2_LIB" lib libn cmd_env 300000 cmd_timeout run
    end
    out "49\nerror\nrefused\n7\n" assert-str=
end
