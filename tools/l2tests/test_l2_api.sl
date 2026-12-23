# libl2's scalar-evaluation C API (l2_eval_ex, l2_eval) of the target's
# shared library (support.sl's lib-so: build/libl2c.so, or l2s's
# build/libl2s.so, which has the same API).  Each test builds a small L2
# program calling the API through extern, linked with that library, and
# checks what it prints.
#
#   selfhost/l2s tools/l2tests/test_l2_api.sl -o build/l2tests/test_l2_api
#   build/l2tests/test_l2_api

import ./support.sl

#api-run [*, body | body_len] -> [*]
# Builds a program whose main runs BODY, with `ev` ([*, src | src_len] ->
# [*]: l2_eval_ex on the source, then prints its status and its result, a
# line each; the result cell starts as 77) and the two functions declared,
# linked with the target's library; runs it (code, out and err give what
# it did).
word api-run
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    with b bn lib libn in
        "import stdlib.sl
import gvars.sl
extern int l2_eval_ex(const char* src, long n, long* out)
extern int l2_eval(const char* src, long n)
global res
word ev
    res 77 !
    res l2_eval_ex puti cr res @ puti cr
end
word main
" b @ bn @ str_cat "\n    0\nend\n" str_cat
        "api.sl" 2swap write-scratch
        with p pn in
            l2s p @ pn @ cmd_arg "-o" cmd_arg "api" scratch-path cmd_arg
            "-l" cmd_arg lib @ libn @ cmd_arg "--no-cache" cmd_arg run
            code 0 assert=
            code 0 != if err fail-test end
            "api" scratch-path cmd_new 300000 cmd_timeout run
        end
    end
end

test "negative and full-width integer results"
    "\"-1\" ev \"4294967297\" ev" api-run
    code 0 assert=
    out "0\n-1\n0\n4294967297\n" assert-str=
end

test "an empty stack is success with a result of 0"
    "\"1 drop\" ev" api-run
    code 0 assert=
    out "0\n0\n" assert-str=
end

test "no source and a result that is not an integer are errors"
    # (a NULL source: the status alone)
    "0 0 res l2_eval_ex puti cr \"list-new\" ev" api-run
    code 0 assert=
    out lines
    with sl in
        sl @ 0 strlist_get "1" assert-str=
        sl @ 1 strlist_get "1" assert-str=
    end
end

test "a string result is its length"
    # Eval'd code runs as a compiled program: a string literal is its
    # address and length, so the length is on top.
    "\"\\\"text\\\"\" ev" api-run
    code 0 assert=
    out "0\n4\n" assert-str=
end

test "faults and underflow are errors"
    # A fault in eval'd code ends the eval, not the host; the next eval
    # runs as before.
    "\"1 0 /\" ev \"0 @\" ev \"drop\" ev \"word deep 1 + deep 1 + end 0 deep\" ev \"2 3 +\" ev" api-run
    code 0 assert=
    out lines
    with sl in
        sl @ strlist_len 10 assert=
        sl @ 0 strlist_get "1" assert-str=
        sl @ 2 strlist_get "1" assert-str=
        sl @ 4 strlist_get "1" assert-str=
        sl @ 6 strlist_get "1" assert-str=
        sl @ 8 strlist_get "0" assert-str=
        sl @ 9 strlist_get "5" assert-str=
    end
end

test "the legacy API keeps its int width"
    "\"4294967297\" l2_eval puti cr" api-run
    code 0 assert=
    out "1\n" assert-str=
end
