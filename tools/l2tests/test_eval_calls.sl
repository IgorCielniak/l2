# A program linked with the target's eval library (--word-table, so eval
# calls the program's words) keeps a quotation eval made and calls it
# natively after eval returned, then evals again: libl2c's eval held the
# compile-time VM's lock after it returned, and the quotation's stub, which
# takes it, waited for ever.  libl2s's: a throw eval'd code does not catch
# ends that eval; l2_words_forget; a fault in eval'd code undoes the
# eval's definitions.
#
#   selfhost/l2s tools/l2tests/test_eval_calls.sl -o build/l2tests/test_eval_calls
#   build/l2tests/test_eval_calls

import ./support.sl

#host-source [*] -> [*, addr | len]
word host-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
import quot.sl

global g_q

#keep [* | q] -> [*]
word keep g_q swap ! end

word main
    \"import stdlib.sl\\nimport quot.sl\\nq( 41 1 + ) keep\" eval
    l2_eval_last_failed puti cr
    g_q @ qcall puti cr
    g_q @ qcall g_q @ qcall + puti cr
    \"5 6 * puti cr\" eval
    0
end
"
end

@timeout 300000
test "a quotation eval made, called by the program between evals"
    lib-a 2dup "the target's static eval library (tools/build_l2_lib.sh)" require
    with la ln in
        "host.sl" host-source write-scratch
        with p pn in
            "host" scratch-path
            with e en in
                l2c p @ pn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la @ ln @ cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e @ en @ cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "0\n42\n84\n30\n" assert-str=
            end
        end
    end
end

#throw-source [*] -> [*, addr | len]
word throw-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
import except.sl

#boom [*] -> [*]
word boom 7 \"boom\" err_new throw end

word main
    \"1 2 + puti cr\" eval l2_eval_last_failed puti cr
    \"boom\" eval l2_eval_last_failed puti cr
    \"-2 throw\" eval l2_eval_last_failed puti cr
    exc_depth puti cr
    \"40 2 + puti cr\" eval l2_eval_last_failed puti cr
    try \"boom\" eval \"in try \" write_buf l2_eval_last_failed puti cr catch \"host caught\" puts err_free end
    exc_depth puti cr
    0
end
"
end

@timeout 300000
test "a throw eval'd code does not catch ends the eval, not the program"
    # (libl2c's eval, frozen, ends the program: exit 70)
    l2s? not if "libl2s's (libl2c's eval ends the program)" skip-test end
    lib-a 2dup "the target's static eval library (tools/build_l2_lib.sh)" require
    with la ln in
        "throw.sl" throw-source write-scratch
        with p pn in
            "throw" scratch-path
            with e en in
                l2c p @ pn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la @ ln @ cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e @ en @ cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "3\n0\n1\n1\n0\n42\n0\nin try 1\n0\n" assert-str=
                err "[error] eval: uncaught error: boom\n[error] eval: uncaught error: No such file or directory\n[error] eval: uncaught error: boom\n" assert-str=
            end
        end
    end
end

#forget-source [*] -> [*, addr | len]
word forget-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
extern l2_words_mark 0 1
extern l2_words_forget 2 1
import stdlib.sl

word main
    \"import stdlib.sl\\nword hi 1 puti cr end\" eval
    l2_words_mark
    \"word hi 2 puti cr end\\nword two 22 puti cr end\" eval
    l2_words_mark
    \"hi two\" eval
    l2_words_forget puti cr
    \"hi\" eval
    \"two\" eval l2_eval_last_failed puti cr
    0
end
"
end

@timeout 300000
test "l2_words_forget: the definitions between two marks taken away"
    l2s? not if "libl2s's (libl2c keeps every definition)" skip-test end
    lib-a 2dup "the target's static eval library (tools/build_l2_lib.sh)" require
    with la ln in
        "forget.sl" forget-source write-scratch
        with p pn in
            "forget" scratch-path
            with e en in
                l2c p @ pn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la @ ln @ cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e @ en @ cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "2\n22\n2\n1\n1\n" assert-str=
                err "unknown word 'two'" assert-contains
            end
        end
    end
end

#fault-source [*] -> [*, addr | len]
word fault-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl

word main
    \"import stdlib.sl\\nword before 7 puti cr end\" eval
    \"word gone 1 puti cr end\\nword before 8 puti cr end\\n1 0 /\" eval
    l2_eval_last_failed puti cr
    \"before\" eval
    \"gone\" eval l2_eval_last_failed puti cr
    0
end
"
end

# An eval whose code ends in a fault is undone as one whose text fails to
# compile: its definitions go, the ones they hid are seen again.
@timeout 300000
test "a fault in eval'd code undoes its definitions"
    l2s? not if "libl2s's (libl2c's eval ends the program)" skip-test end
    lib-a 2dup "the target's static eval library (tools/build_l2_lib.sh)" require
    with la ln in
        "fault.sl" fault-source write-scratch
        with p pn in
            "fault" scratch-path
            with e en in
                l2c p @ pn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la @ ln @ cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e @ en @ cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "1\n7\n1\n" assert-str=
                err "[error] eval: division by zero or overflow (SIGFPE)" assert-contains
                err "unknown word 'gone'" assert-contains
            end
        end
    end
end
