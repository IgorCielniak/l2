# A program linked with the target's eval library (--word-table, so eval
# calls the program's words) keeps a quotation eval made and calls it
# natively after eval returned, then evals again; a throw eval'd code does not catch
# ends that eval; l2_words_forget; a fault in eval'd code undoes the
# eval's definitions.
#
#   selfhost/l2s tools/l2tests/test_eval_calls.sl -o build/l2tests/test_eval_calls
#   build/l2tests/test_eval_calls

import ./support.sl

[*] -> [*, addr:ptr | len:int]
word host-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
import lang/quot.sl

global g_q

[* | q:any] -> [*]
word keep g_q swap ! end

word main
    \"import stdlib.sl\\nimport lang/quot.sl\\nq( 41 1 + ) keep\" eval
    l2_eval_last_failed puti cr
    g_q @ qcall puti cr
    g_q @ qcall g_q @ qcall + puti cr
    \"5 6 * puti cr\" eval
    # (one the text ends with stays on the stack: lev runs a script so)
    \"q( 6 7 * puti cr )\" eval qcall
    0
end
"
end

@timeout 300000
test "eval checks no effects: none, a wrong one, a wrong argument"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "quiet.sl" "extern eval 2 0
import stdlib.sl
word main
    \"import stdlib.sl\" eval
    \"word twice 2 * end 1.5 twice drop 4 twice puti cr\" eval
    \"[* | int] -> [*, int | int]\nword sq dup * end 3 sq puti cr\" eval
    0
end
" write-scratch 2drop
        l2s "quiet.sl" scratch-path cmd_arg "-o" cmd_arg "quiet" scratch-path cmd_arg
        "--no-dce" cmd_arg "--word-table" cmd_arg "--no-cache" cmd_arg
        "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
        code 0 assert=
        "quiet" scratch-path cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
        out "8\n9\n" assert-str= err "" assert-str=
    end
end

@timeout 300000
test "a quotation eval made, called by the program between evals"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "host.sl" host-source write-scratch
        let p pn in
            "host" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "0\n42\n84\n30\n42\n" assert-str=
            end
        end
    end
end

[*] -> [*, addr:ptr | len:int]
word throw-source
    "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
import except.sl

[*] -> [*]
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
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "throw.sl" throw-source write-scratch
        let p pn in
            "throw" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "3\n0\n1\n1\n0\n42\n0\nin try 1\n0\n" assert-str=
                err "[error] eval: uncaught error: boom\n[error] eval: uncaught error: No such file or directory\n[error] eval: uncaught error: boom\n" assert-str=
            end
        end
    end
end

[*] -> [*, addr:ptr | len:int]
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
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "forget.sl" forget-source write-scratch
        let p pn in
            "forget" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "2\n22\n2\n1\n1\n" assert-str=
                err "unknown word 'two'" assert-contains
            end
        end
    end
end

[*] -> [*, addr:ptr | len:int]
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
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "fault.sl" fault-source write-scratch
        let p pn in
            "fault" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "--no-dce" cmd_arg "--word-table" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "1\n7\n1\n" assert-str=
                err "[error] eval: division by zero or overflow (SIGFPE)" assert-contains
                err "unknown word 'gone'" assert-contains
            end
        end
    end
end

# Texts with an error after what they import and define, then without it.
[*] -> [*, addr:ptr | len:int]
word retry-source
    "import stdlib.sl
import eval.sl
import str.sl
[*, defs:any, dn:any, use:any | un:any] -> [*]
word retry
    let d dn u un in
        d dn \"\\nword q__ nosuch end\" str_cat eval drop
        \"0 puti\" eval drop
        d dn \"\\n1 0 / drop\" str_cat eval drop
        \"1 puti\" eval drop
        d dn \"\\n\" str_cat u un str_cat eval drop cr
    end
end
word main
    \"import lang/enum.sl\" \"enum C a b end C.b puti\" retry
    \"import lang/enum.sl\\nenum E a b end\" \"E.b puti\" retry
    \"import lang/enum.sl\\nvariant V case a n:int case b end\" \"5 V.a match [V.a n] => n puti [V.b] => end\" retry
    \"import lang/enum.sl\\nbits B r w end\" \"B.w puti\" retry
    \"import strbuf.sl\" \"8 strbuf_new strbuf_free 3 puti\" retry
    \"import stdlib.sl\\nstruct P field x int field y int end\" \"P.size puti\" retry
    \"word foo 4 end\" eval drop
    \"word rule list-new \\\"foo\\\" list-append list-new \\\"7\\\" list-append \\\"grammar\\\" nil ct-rewrite-add drop end\\ncompile-time rule\\nfoo puti\"
    let r rn in
        r rn \"\\nnosuch\" str_cat eval drop \"foo puti\" eval drop
        r rn \"\\n1 0 / drop\" str_cat eval drop \"foo puti\" eval drop
        r rn eval drop cr
    end
    0
end
"
end

# What a text that failed had imported and defined does not hinder the next.
@timeout 300000
test "a failed eval leaves no import, type, token hook or rewrite rule behind"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "retry.sl" retry-source write-scratch
        let p pn in
            "retry" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "011\n011\n015\n012\n013\n0116\n4747\n" assert-str=
                err "token hook" assert-not-contains
                err "already" assert-not-contains
            end
        end
    end
end

# A program whose text (--source-embed) the session reads again, with the
# forms whose names are the compiler's: loops' indexes, let, defer, match,
# enums, variants, bits and derived words.
[*] -> [*, addr:ptr | len:int]
word embed-source
    "import stdlib.sl
import eval.sl
import except.sl
import lang/enum.sl
import json.sl
import lang/derive.sl
enum Color red green end derive show
variant Shape case circle r:int case square side:int end
bits Perm read write end
type Fd int
struct Pt field x int field y int end derive show eq
word tax 3 * 100 / end
word pairs 0 let s in 3 for i in 2 for j in i 10 * j + s+! 1 loop-index drop end end s end end
[* | p:Pt] -> [* | n:int]
word px let p:Pt in p.x@ end end
[* | fd:Fd] -> [* | n:Fd]
word fdn let f:Fd in f end end
word late defer \"late\" puts end 5 end
word size match [0] => 0 [*] when 9 > => 2 [_] => 1 end end
word tone match [Color.red] => 1 [Color.green] => 2 end end
word area match [Shape.circle r] => r r * 3 * [Shape.square side] => side side * end end
word nonneg checked ?fail \"negative\" end
word main
    \"700 tax\" eval drop puti cr
    \"pairs puti cr\" eval drop
    \"late puti cr\" eval drop
    \"30 size puti Color.green tone puti 4 fdn puti 6 nonneg puti cr\" eval drop
    0
end
"
end

@timeout 300000
test "--source-embed: eval knows the program's words whatever forms its text uses"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "forms.sl" embed-source write-scratch
        let p pn in
            "forms" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "--source-embed" cmd_arg "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "21\n63\nlate\n5\n2246\n" assert-str=
                err "error" assert-not-contains
            end
        end
    end
end

@timeout 300000
test "an immediate word with an `if` of control.sl's, used in a word the eval runs"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "imm.sl" "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
word main
    \"import core/control.sl
word five 1 if 2 drop end \\\"literal\\\" 5 ct-op-emit end immediate compile-only
word fives five five + end
fives puti cr\" eval
    l2_eval_last_failed puti cr
    \"word late 1 if 2 drop end 5 ct-op-emit end compile-only
word uses late end
uses\" eval
    l2_eval_last_failed puti cr
    0
end
" write-scratch
        let p pn in
            "imm" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                code 0 assert=
                out "10\n0\n1\n" assert-str=
                err "is compile-time only and cannot be used at runtime" assert-contains
            end
        end
    end
end
