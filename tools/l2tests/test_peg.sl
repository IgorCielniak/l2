# peg.sl: the errors of a grammar, what the stack checker says of its actions, a
# grammar of a library imported AS, a private one, the REPL, the depth, a JSON
# grammar beside json.sl on damaged texts.
#
#   tools/l2tests/run.sh tools/l2tests/test_peg.sl

import ./support.sl

# Compiles the source, after two imports, with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\nimport peg.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of a grammar"
    ( "rule a = a \"x\"" "'a' is left recursive (a -> a): it would call itself without an end; write `x (op x)*`, or operators" "4:10" )
    ( "rule a = b? c\nrule b = \"x\"\nrule c = !\"z\" a" "'a' is left recursive (a -> c -> a)" "6:15" )
    ( "rule a = \"x\"?*" "one of * + ? is enough" "4:14" )
    ( "rule a = (\"x\"?)*" "what is repeated can match nothing: this would not end" "4:10" )
    ( "rule a = \"<\" / \"<=\"" "this way is never taken: '<' before it matches first; put the longer one first" "4:16" )
    ( "rule a = / \"y\"" "nothing always matches: the ways after it are never tried" "4:10" )
    ( "rule a = b" "no token or rule 'b' in this grammar" "4:10" )
    ( "token a = { 1 }\nrule b = a" "a token has no actions: write it in a rule" "4:11" )
    ( "token a = <\"a\">*\nrule b = a" "a < > of a token stands in no choice, repetition or other < >" "4:11" )
    ( "token a = b\nrule b = \"x\"" "'b' is a rule: only tokens in a token" "4:11" )
    ( "skip a\nrule a = \"x\"" "'a' is a rule: only tokens in a token" "4:6" )
    ( "rule a -> int = \"x\"" "this way has no value: end it with an action that leaves it, { ... }" "4:17" )
    ( "rule a -> int = b b\nrule b -> int = \"x\" { 1 }" "this way has more than one value: " "4:17" )
    ( "rule a -> int = <\"x\">" "this way's value is of the kind str, the rule's of int" "4:17" )
    ( "rule a = x:\"a\"" "'x' has no value here" "4:10" )
    ( "rule a = x:b*\nrule b -> int = \"x\" { 1 }" "'x' has no value here: a repetition's values are collected by an action in it" "4:10" )
    ( "rule a = [z-a]" "a range of a class goes from the smaller byte to the larger" "4:11" )
    ( "rule a = [ \\t]" "a blank in a class: write it as ' ', and the rest without blanks between" "4:12" )
    ( "rule a = [\\q]" "no such escape: \\n \\t \\r \\0 \\e \\a \\b \\f \\v \\xNN \\u{N...}, or \\ before a sign" "4:11" )
    ( "rule a = (\"x\"" "this ( has no )" "4:10" )
    ( "rule a = \"x\" )" "')' does not fit here" "4:14" )
    ( "rule a = \"x\" { ret }" "an action cannot leave with `ret`" "4:16" )
    ( "rule a = ~\"x\"" "~ stands in a token only" "4:10" )
    ( "token a = ~b\nrule b = a" "a string expected, not 'b'" "4:12" )
    ( "rul a = \"x\"" "skip, token, rule, node or operators expected, not 'rul'" "4:1" )
    ( "rule a = \"x\"\nrule a = \"y\"" "'a' is defined already" "5:6" )
    ( "token a = \"x\"" "a grammar needs a rule" "3:9" )
    ( "operators a -> int = b\nleft \"+\"\nrule b -> int = \"x\" { 1 }" "an operator needs an action, as in \"+\" { + }" "5:6" )
    ( "operators a -> int = b\nleft \"+\" { + }\nrule b = \"x\"" "the operand 'b' is a rule without a value, the operators of int" "4:22" )
    let s sn m mn w wn in
        "bad" "grammar G\n" s sn str_cat "\nend\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[peg-invalid]: " m mn str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "errors in an action are at its words"
    "bad" "grammar G\nrule a = \"x\" { nothere }\nend\nword main 0 end\n" "--check" compile-src
    code 1 assert=
    err "unknown word 'nothere'" assert-contains
    err "bad.sl:4:16\n" assert-contains
    "bad" "grammar G\noperators a -> int = b\nleft \"+\" { 1 + }\nprefix \"-\" { drop }\nrule b -> int = \"x\" { 1 } / \"y\" { 1 2 }\nend\nword main \"\" G.parse 2drop drop 0 end\n" "-o bad" compile-src
    code 0 assert=
    err "word 'G.__a_1' has the effect [2 in] -> [1 out] (net -1) but its net effect is +0" assert-contains
    err "word 'G.__a_2' has the effect" assert-contains
    err "word 'G.__b' returns with different stack effects" assert-contains
end

test "a library's grammars, imported as something, one private"
    "lib.sl" "import stdlib.sl\nimport peg.sl as P\nP.grammar Num\n  rule n -> int = <[0-9]+> { nip }\nend\nprivate\n    P.grammar Own\n        node a = \"x\" b?\n        node b = \"y\"\n    end\nend\nword own \"xy\" Own.parse exit_if_error dup PegNode.first@ PegNode.first@ PegNode.kind@ Own.b == puti peg_free end\n" write-scratch 2drop
    "p" "import ./lib.sl as m\nword main \"123\" m.Num.parse exit_if_error puti m.own cr 0 end\n" "-o p" compile-src
    code 0 assert=
    err "" assert-str=
    "p" scratch-path cmd_new run
    out "31\n" assert-str=
    "p" "import ./lib.sl\nword main \"\" Own.parse 2drop drop 0 end\n" "--check" compile-src
    code 1 assert=
end

test "~: a text in either case, in ASCII, and no longer word"
    "p" "grammar G
    skip [' ']*
    rule all = (select / name)+
    rule select = w:<select_> { \"<\" write_buf w write_buf \">\" write_buf }
    rule name = n:<[A-Za-z0-9_'[']+> { n write_buf \" \" write_buf }
    token select_ \"SELECT\" = ~\"sel[1\" ![a-zA-Z0-9_]
end
word main
    \"sel[1 SEL[1 sEl[1 sel[1a xsel[1 SEL{1\" G.parse 2drop cr
    \"selection SELECTION\" G.parse 2drop cr
    \"sel;1\" G.parse 2dup puts str_free
    \"sel{1\" G.parse 2dup puts str_free
    0
end
" "-o p" compile-src
    err "" assert-str=
    code 0 assert=
    "p" scratch-path cmd_new run
    out "<sel[1><SEL[1><sEl[1>sel[1a xsel[1 SEL \nselection SELECTION \n" assert-contains
    out "line 1:4: " assert-contains
end

test "a value with a name in a group is not on the stack too"
    "p" "grammar G
    rule all = (item \";\")+
    rule item = n:name (\"/\" m:name)? { n write_buf \"-\" write_buf m puts } / (\"=\" (k:num)?) x:num { k x + puti cr }
    rule name -> str = <[a-z]+>
    rule num -> int = <[0-9]> { drop u8@ '0' - }
end
word main \"ab/c;d;=34;\" G.parse puts 0 end
" "-o p" compile-src
    err "" assert-str=
    code 0 assert=
    "p" scratch-path cmd_new run
    out "ab-c\nd-\n7\n\n" assert-str=
end

const NEST "grammar N
    rule list -> int = '[' v:list? ']' { v 1 + }
end
word main
    1 argv@ dup strlen parse_int drop let n in
        n 2 * halloc let b in
            b n '[' memset_bytes b n + n ']' memset_bytes
            b n 2 * N.parse exit_if_error puti cr
        end
    end
    0
end
"

test-each "the depth" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" )
    let o on in
        "n" "import str.sl\n" NEST str_cat o on " -o n" str_cat compile-src
        code 0 assert=
        "n" scratch-path cmd_new "400" cmd_arg run
        out "400\n" assert-str=
        "n" scratch-path cmd_new "100000" cmd_arg run
        code 1 assert=
        err ": nested too deeply\n" assert-contains
    end
end

const BESIDE "import json.sl
grammar J
    skip [' '\\t\\r\\n]*
    token string = '\"' ([^'\"''\\\\'\\x00-\\x1f] / '\\\\' ['\"''\\\\''/'bfnrt] / \"\\\\u\" [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F])* '\"'
    token number = '-'? ('0' / [1-9][0-9]*) ('.' [0-9]+)? (['e''E'] ['+''-']? [0-9]+)?
    rule value = object / array / string / number / \"true\" / \"false\" / \"null\"
    rule object = '{' (pair (',' pair)*)? '}'
    rule pair = string ':' value
    rule array = '[' (value (',' value)*)? ']'
end
const GOOD \"{\\\"a\\\": [1, -2.5e3, {\\\"b\\\": null}], \\\"c\\\": \\\"x \\\\\\\" \\\\n y\\\", \\\"d\\\": [true, false, [[]], {}]}\"
const BYTES \"{}[]:,\\\"\\\\ 019-+.eEtrufalsn\\n\"
word main
    1 0 0 let seed bad differ in
        GOOD let g gn in
            gn halloc let b in
                20000 for
                    b g gn memcpy 2drop
                    0 let k in
                        while k 2 < do
                            seed 1103515245 * 12345 + 2147483647 band seed!
                            seed 8 shr gn % let at in
                                seed 1103515245 * 12345 + 2147483647 band seed!
                                BYTES let s sn in s seed 8 shr sn % + u8@ b at + swap u8! end
                            end
                            k 1 + seed 64 band if 2 else 1 end max k!
                        end
                    end
                    b gn J.parse let e en in
                        en if e en str_free bad 1 + bad! end
                        b gn json_parse let r in
                            r 0 != en 0 == != if b gn puts differ 1 + differ! end
                            r if r json_free end
                        end
                    end
                end
                b hfree
            end
        end
        differ puti cr
        bad 1000 > bad 19900 < and puti cr
    end
    0
end
"

test "a JSON grammar and json.sl take the same texts"
    "j" BESIDE "-o j" compile-src
    code 0 assert=
    "j" scratch-path cmd_new run
    out "0\n1\n" assert-str=
end

test "in the REPL"
    l2s "--repl" cmd_arg "import peg.sl\ngrammar G\nrule a -> int = \"x\" {\n1 if 7 else 8 end }\nend\n\"x\" G.parse exit_if_error puti cr\n" cmd_stdin run
    out "7\n" assert-contains
    out "error" assert-not-contains
end

test "nothing of a grammar in a program that does not use it"
    "a" "grammar G\nrule a = \"x\"\nend\nword main 0 end\n" "-O3 --emit-asm -o a.asm" compile-src
    code 0 assert=
    "a.asm" read-scratch "G_2e" assert-not-contains
    "a.asm" read-scratch "peg" assert-not-contains
end

test-each "a choice of an action that leaves nothing and a way that ends in a repetition keeps the stack" (
    "( \"+\" b:num { a b + a! } / \"-\" b:num ( \",\" w )* )" "1 - 3 , x , y" "1\n"
) ( "( \"+\" b:num { a b + a! } / \"-\" b:num ( \",\" w )* )" "1 + 3" "4\n"
) ( "( \"+\" b:num { a b + a! } / \"-\" b:num ( \",\" w )* )?" "1 - 3 , x" "1\n"
) ( "( \"+\" b:num { a b + a! } / \"-\" b:num ( \",\" w )* )*" "1 - 3 , x + 2 - 4 + 5" "8\n" )
    let ways ways_len text text_len want want_len in
        "keeps" "grammar G
skip [' ']*
rule top -> int = a:num " ways ways_len str_cat " { a }
rule num -> int = <[0-9]+> { parse_int drop }
token w = <[a-z]+>
end
word main depth let before in \"" str_cat text text_len str_cat "\" G.parse exit_if_error puti cr depth before == not end end
" str_cat "-o keeps" compile-src
        err "" assert-str= code 0 assert=
        "keeps" scratch-path scratch 2swap _sup_command run
        code 0 assert= out want want_len assert-str=
    end
end
