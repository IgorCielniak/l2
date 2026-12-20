# A program linked with the target's eval library (--word-table, so eval
# calls the program's words) keeps a quotation eval made and calls it
# natively after eval returned, then evals again: libl2c's eval held the
# compile-time VM's lock after it returned, and the quotation's stub, which
# takes it, waited for ever.
#
#   build/l2c tools/l2tests/test_eval_calls.sl -o build/l2tests/test_eval_calls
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
