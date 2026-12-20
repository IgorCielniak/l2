# libl2's contexts (l2_ctx_*) in the target's shared library (lib-so:
# build/libl2c.so, or l2s's build/libl2s.so): separate definitions, the
# sandbox and evals from threads (tools/c_api/ctx_threads.c, built with
# cc), l2_cli and l2_ks_assemble (tools/c_api/cli_asm.c), and the Python
# bindings (libs/l2.py, run as a Python program with
# L2_LIB naming that library).
#
#   build/l2c tools/l2tests/test_l2_ctx.sl -o build/l2tests/test_l2_ctx
#   build/l2tests/test_l2_ctx

import ./support.sl

#need-lib [*] -> [*, addr | len]
# The target's shared library (the test is skipped, or fails under
# L2_REQUIRE_TARGET=1, when it is not built).
word need-lib
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
end

test "C contexts and threads"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    with lib libn in
        "cc" cmd_new "-o" cmd_arg "ctx_threads" scratch-path cmd_arg
        "tools/c_api/ctx_threads.c" root-path cmd_arg "-I" "libs" root-path str_cat cmd_arg
        lib @ libn @ cmd_arg "-Wl,-rpath," lib @ libn @ path_dir str_cat cmd_arg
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

test "l2_cli and l2_ks_assemble from C"
    "cc" have? not if "needs cc" skip-test end
    need-lib
    with lib libn in
        "cc" cmd_new "-o" cmd_arg "cli_asm" scratch-path cmd_arg
        "tools/c_api/cli_asm.c" root-path cmd_arg "-I" "libs" root-path str_cat cmd_arg
        lib @ libn @ cmd_arg "-Wl,-rpath," lib @ libn @ path_dir str_cat cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
    "prog.sl" "import stdlib.sl\nword main \"built by l2_cli\" puts 0 end\n" write-scratch 2drop
    "cli_asm" scratch-path cmd_new "prog.sl" scratch-path cmd_arg "prog" scratch-path cmd_arg
    300000 cmd_timeout run
    code 0 assert=
    # (the compile's [info] line between: the child's, on the same stdout;
    # libl2c without keystone has no l2_ks_assemble)
    out "before\n" assert-starts-with
    out "cli: 0\ncli missing: 1\n" assert-contains
    out "asm: unavailable" contains? not if
        out "asm: 0 b8 2a 00 00 00 48 01 d8 c3\nasm bad: -1 0\n" assert-contains
    end
    out "eval: 0 5\n" assert-ends-with
    err "failed to read /nonexistent/none.sl" assert-contains
    "prog" scratch-path cmd_new run
    out "built by l2_cli\n" assert-str=
end

test "the Python bindings"
    need-lib
    ".venv/bin/python" root-path is_file? not if
        "python3" have? not if "Python is not installed" skip-test end
    end
    with lib libn in
        root python-in "-c" cmd_arg
        "import sys
sys.path.insert(0, \"" "libs" root-path str_cat "\")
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
        "L2_LIB" lib @ libn @ cmd_env 300000 cmd_timeout run
    end
    out "49\nerror\nrefused\n7\n" assert-str=
end
