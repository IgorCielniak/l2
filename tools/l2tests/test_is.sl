# is.sl: the errors of is?, its code against the chain written out, and is? in
# compile-time code, in the REPL and in a template.
#
#   tools/l2tests/run.sh tools/l2tests/test_is.sl

import ./support.sl

#compile-w [*, body, len, args | args_len] -> [*]
# Compiles a word w of the body, which has the value in c.
word compile-w
    let b bn a an in
        "is.sl" "import stdlib.sl\nimport is.sl\nword w let c in " b bn str_cat " end end\nword main 5 w puti 0 end\n" str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of is?"
    ( "c is? []" "is?: an element is missing at the end of its [ ]" )
    ( "c is? [1 |]" "is?: an element is missing at the end of its [ ]" )
    ( "c is? [| 1]" "is?: an element is missing before '|'" )
    ( "c is? [1 | _]" "is?: '_' fits every value: write what it is to be" )
    ( "c is? [1 2]" "is?: a | belongs between two elements" )
    ( "c is? [1 | \"a\"]" "is?: all elements are strings, or none is" )
    ( "c is? [\"a\" | 1]" "is?: all elements are strings, or none is" )
    ( "c is? [\"a\"..\"b\"]" "is?: a string has no range" )
    ( "c is? ['z'..'a']" "is?: nothing is in this range: its first end is the greater one" )
    ( "c is? [1..n]" "is?: a range's ends are numbers or characters, not 'n'" )
    ( "c is? 5" "is? needs its elements after it: c is? ['a'..'z' | '_']" )
    ( "c is? [5" "is?: no ] ends its elements" )
    let s sn m mn in
        s sn "--check" compile-w
        code 1 assert=
        err "error[is-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "is.sl:3:" assert-contains
    end
end

test "a name that is no word is told at its place"
    "c is? [5 | nosuch]" "--check" compile-w
    code 1 assert=
    err "unknown word 'nosuch'" assert-contains
    err "is.sl:3:" assert-contains
    err "|                            ^" assert-contains
end

#asm-of [*, body, len, args | args_len] -> [*, addr | len]
# The assembly of w, without the names of labels' numbers.
word asm-of
    let b bn a an in
        b bn "--emit-asm --no-dce -o w.asm " a an str_cat compile-w
        code 0 assert=
        "w.asm" read-scratch
    end
end

test-each "what is? compiles to"
    ( "c is? ['x']" "c 'x' ==" )
    ( "c is? ['a'..'z']" "c 'a' - 26 u<" )
    ( "c is? ['b' | 'a' | 'c'..'f']" "c 'a' - 6 u<" )
    ( "c is? [0..31 | 127]" "c let v in v 32 u< v 127 == or end" )
    ( "c is? ['a'..'z' | '_' | -1]" "c let v in v -1 == v '_' == or v 'a' - 26 u< or end" )
    ( "\"ab\" is? [\"ab\" | \"cd\"] c drop" "\"ab\" match [\"ab\" | \"cd\"] => 1 [_] => 0 end c drop" )
    ( "c is? [' ' | ',' | '.' | '\\n' | '!' | ':' | ')']" "c 10 - let d in d 64 u< 281563036123137 d shr band end" )
    ( "c is? [' ' | ',' | '.' | '!' | ':' | 200]" "c let v in v 32 - let d in d 64 u< 67129347 d shr band end v 200 == or end" )
    let s sn m mn in
        # (n:gensym's names are in no code)
        [ "-O1" "-O3" ] let levels in
            2 for k in
                k 2 * 1 + 8 * levels + @ k 2 * 2 + 8 * levels + @ let l ln in
                    s sn l ln asm-of m mn l ln asm-of assert-str=
                end
            end
            levels arr_free
        end
    end
end

test "in compile-time code, and in a macro's text"
    "ct.sl" "import stdlib.sl
import is.sl
word vowels 0 let k in 128 for c in c is? ['a' | 'e' | 'i' | 'o' | 'u'] if 1 k+! end end k end end compile-only
static-assert vowels 5 == \"vowels\" end
word odd is? [1 | 3 | 5 | 7 | 9 | 200] end
static-assert 7 odd 8 odd not and \"odd\" end
macro digit? (v) `$v is? ['0'..'9']` emit ;
word main 7 odd puti 8 odd puti digit? '4' puti digit? 'x' puti cr 0 end
" write-scratch let p pn in
        l2s "--script" cmd_arg p pn cmd_arg run
        code 0 assert= out "1010\n" assert-str=
    end
end

test "in the REPL"
    l2s "--repl" cmd_arg "import is.sl
'q' is? ['a'..'z'] puti
word w is? [\"on\" | \"yes\"] end
\"yes\" w puti \"no\" w puti
" cmd_stdin run
    out "l2> 1l2> " assert-contains
    out "10l2> " assert-contains
end

test "a value far below a range is no overflow"
    "far.sl" "import stdlib.sl
import is.sl
word main -9223372036854775808 let c in
    c is? [5..9] puti c is? [' ' | ',' | '.' | '!' | ':'] puti cr
end 0 end
" write-scratch let p pn in
        scratch l2s-in p pn cmd_arg "--check-overflow" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "far" cmd_arg run
        code 0 assert=
        "far" scratch-path cmd_new run
        code 0 assert= out "00\n" assert-str=
    end
end
