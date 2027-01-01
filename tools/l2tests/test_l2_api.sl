# libl2's scalar-evaluation C API (l2_eval_ex, l2_eval) of the
# shared library (support.sl's lib-so: build/libl2s.so).  Each test builds a small L2
# program calling the API through extern, linked with that library, and
# checks what it prints.
#
#   selfhost/l2s tools/l2tests/test_l2_api.sl -o build/l2tests/test_l2_api
#   build/l2tests/test_l2_api

import ./support.sl

# Builds a program whose main runs BODY, with `ev` ([*, src:ptr | src_len:int] -> [*]: l2_eval_ex on the source, then prints its status and its result, a
# line each; the result cell starts as 77) and the two functions declared,
# linked with the target's library; runs it (code, out and err give what
# it did).
[*, body:ptr | body_len:int] -> [*]
word api-run
    lib-so 2dup "the target's eval library (tools/scripts/build_l2_lib.sh)" require
    let b bn lib libn in
        "import stdlib.sl
import lang/gvars.sl
extern int l2_eval_ex(const char* src, long n, long* out)
extern int l2_eval(const char* src, long n)
extern eval_program 2 1
global res
word ev
    res 77 !
    res l2_eval_ex puti cr res @ puti cr
end
word main
" b bn str_cat "\n    0\nend\n" str_cat
        "api.sl" 2swap write-scratch
        let p pn in
            l2s p pn cmd_arg "-o" cmd_arg "api" scratch-path cmd_arg
            "-l" cmd_arg lib libn cmd_arg "--no-cache" cmd_arg run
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
    let sl in
        sl 0 strlist_get "1" assert-str=
        sl 1 strlist_get "1" assert-str=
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
    let sl in
        sl strlist_len 10 assert=
        sl 0 strlist_get "1" assert-str=
        sl 2 strlist_get "1" assert-str=
        sl 4 strlist_get "1" assert-str=
        sl 6 strlist_get "1" assert-str=
        sl 8 strlist_get "0" assert-str=
        sl 9 strlist_get "5" assert-str=
    end
end

test "the legacy API keeps its int width"
    "\"4294967297\" l2_eval puti cr" api-run
    code 0 assert=
    out "1\n" assert-str=
end

# eval_program's status is what a shell gives for the program l2s builds from
# the text: each of these is run both ways.
test "eval_program: the status of each way a program ends"
    "word main end
     word main 7 end
     word main 1 300 end
     word main -1 end
     word main 4 exit end
     word main 5 0 exit end
     word q 6 exit end word main 1 2 q 3 end
     import threads.sl word main 1 9 exit_process end
     import except.sl word main 3 throw end
     import except.sl word main try 3 throw catch drop 8 end end
     word main 0 @ end
     word main 1 0 / end
     word main syscall.getpid 15 syscall.kill end"
    lines
    let texts in
        4096 strbuf_new
        texts strlist_len for i in
            "\"import stdlib.sl\n" strbuf_append
            texts i strlist_get strbuf_append
            "\" eval_program puti cr\n" strbuf_append
        end
        let sb in
            sb strbuf_str api-run
        end
        code 0 assert=
        out "0\n7\n44\n255\n4\n0\n6\n9\n70\n8\n139\n136\n143\n" assert-str=
        out lines
        let got in
            texts strlist_len for i in
                "p.sl" "import stdlib.sl\n" texts i strlist_get str_cat write-scratch
                let p pn in l2s p pn cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg "--no-cache" cmd_arg run end
                code 0 assert=
                "sh" cmd_new "-c" cmd_arg "\"$1\"; echo $?" cmd_arg "sh" cmd_arg "p" scratch-path cmd_arg run
                out trim got i strlist_get assert-str=
            end
        end
    end
end

test "eval_program: a text that is no program, an empty stack's value, compile-time mains, evals before it and around it"
    "\"word main nosuch end\" eval_program puti cr
    \"word q 1 end\" eval_program puti cr
    \"\" eval_program puti cr
    0 5 eval_program puti cr
    \"import stdlib.sl word main drop drop end\" eval_program puti cr
    \"import stdlib.sl word main list-new 1 list-append list-length 8 + end\" eval_program puti cr
    \"import stdlib.sl word main list-new 0 list-get end\" eval_program puti cr
    \"import except.sl 3 throw\" ev
    \"word main 5 end\" eval_program puti cr
    \"extern eval_program 2 1 \\\"word main 0 @ end\\\" eval_program\" ev
    \"extern eval_program 2 1 \\\"word main 3 exit end\\\" eval_program\" ev" api-run
    code 0 assert=
    out "1\n1\n1\n-1\n139\n9\n1\n1\n77\n5\n0\n139\n0\n3\n" assert-str=
end
