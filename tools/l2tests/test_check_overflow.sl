# --check-overflow in l2s: the stdlib's signed arithmetic at its limits, at
# every level and under the other checks; the word and the line the report
# names (an inline word's, a macro's call, a quotation's); `wrapping`; a
# library; and nothing of it in a plain build.  The corpus under the option
# is tools/matrix/main.sl's.
#
#   selfhost/l2s tools/l2tests/test_check_overflow.sl -o build/l2tests/test_check_overflow
#   build/l2tests/test_check_overflow

import ./support.sl

# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces) and --no-cache.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat 2dup s sn write-scratch 2drop
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg run
        end
    end
end

# Runs the program NAME of the scratch directory with the arguments.
[*, name:ptr, name_len:int, args:ptr | args_len:int] -> [*]
word exe
    let n nn a an in
        n nn scratch-path scratch 2swap _sup_command a an args run
    end
end

# The last run ended with the report of an overflow in that word, at that
# line and of those values.
[*, text:ptr | text_len:int] -> [*]
word stops
    "error: integer overflow in word: " 2swap str_cat "\n" str_cat
    err 2swap assert-str= code 134 assert=
end

const OPS "import stdlib.sl
import lang/gvars.sl
import str.sl
global mem
word val 8 * argv + @ dup strlen parse_int drop end
word main
    2 val 3 val 1 val
    match
        [0] => +
        [1] => -
        [2] => *
        [3] => drop neg
        [4] => drop abs
        [5] => drop inc
        [6] => drop dec
        [7] => shl
        [8] => sal
        [9] => swap mem swap ! mem swap +! mem @
        [10] => * 3 +
        [_] => 2drop 9223372036854775807 1 +
    end
    puti cr 0
end
"

const MAX "9223372036854775807"
const MIN "-9223372036854775808"

[*, op:int, a:ptr, a_len:int, b:ptr, b_len:int, want:ptr | want_len:int] -> [*]
word fits
    let op a an b bn w wn in
        "ops" op int>s " " str_cat a an str_cat " " str_cat b bn str_cat exe
        err "" assert-str= code 0 assert= out w wn "\n" str_cat assert-str=
    end
end

[*, op:int, a:ptr, a_len:int, b:ptr, b_len:int, line:int, shown:ptr | shown_len:int] -> [*]
word over-at
    let op a an b bn line s sn in
        "ops" op int>s " " str_cat a an str_cat " " str_cat b bn str_cat exe
        "main (ops.sl:" line int>s str_cat "): " str_cat s sn str_cat stops
    end
end

test-each "each word at its limits"
    ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-dstack --check-rstack" ) ( "-O3 --check-dstack --check-rstack" )
    ( "-O3 --crash-handler" ) ( "--backend nasm" )
    let f fn in
        "ops" OPS f fn " --check-overflow -o ops" str_cat build
        err "" assert-str= code 0 assert=
        0 MAX "-1" "9223372036854775806" fits
        0 MIN MAX "-1" fits
        0 MAX "1" 9 "9223372036854775807 + 1" over-at
        0 MIN "-1" 9 "-9223372036854775808 + -1" over-at
        1 "-1" MIN MAX fits
        1 "0" MIN 10 "0 - -9223372036854775808" over-at
        1 MIN "1" 10 "-9223372036854775808 - 1" over-at
        2 "3037000499" "3037000499" "9223372030926249001" fits
        2 MIN "1" MIN fits
        2 "3037000500" "3037000500" 11 "3037000500 * 3037000500" over-at
        2 MIN "-1" 11 "-9223372036854775808 * -1" over-at
        3 MAX "0" "-9223372036854775807" fits
        3 MIN "0" 12 "-9223372036854775808 neg" over-at
        4 "-7" "0" "7" fits
        4 "7" "0" "7" fits
        4 MIN "0" 13 "-9223372036854775808 abs" over-at
        5 "-1" "0" "0" fits
        5 MAX "0" 14 "9223372036854775807 inc" over-at
        6 "0" "0" "-1" fits
        6 MIN "0" 15 "-9223372036854775808 dec" over-at
        # (into the sign bit and out of it whole; bits lost; the counts)
        7 "1" "63" MIN fits
        7 "255" "56" "-72057594037927936" fits
        7 "-1" "63" MIN fits
        7 "0" "63" "0" fits
        7 "5" "0" "5" fits
        7 "3" "63" 16 "3 63 shl" over-at
        7 "-3" "63" 16 "-3 63 shl" over-at
        7 "1" "64" 16 "1 64 shl" over-at
        7 "1" "-1" 16 "1 -1 shl" over-at
        8 "3" "2" "12" fits
        8 "256" "56" 17 "256 56 sal" over-at
        9 "40" "2" "42" fits
        9 MAX "1" 18 "9223372036854775807 + 1" over-at
        10 "4" "5" "23" fits
        10 "3074457345618258602" "3" "9223372036854775809" 2drop 19 "9223372036854775806 + 3" over-at
        # (constants: not computed at compile time)
        11 "0" "0" 20 "9223372036854775807 + 1" over-at
    end
end

const WHERE "import stdlib.sl
import lang/quot.sl
word big 9223372036854775807 end noinline
inline word twice
    dup + end
word looped 0 swap for
    big 2 / 1 + + end end noinline
macro bump () `big 1 +` emit ;
word quoted
    big q( 7
      + ) qcall end
word half big 2 * end wrapping
inline word both 3 * end wrapping
word inner big q( 5 * ) qcall end wrapping
word plain 1 + end noinline
word calls big plain end wrapping
word main argc match
        [2] => big twice
        [3] => 4 looped
        [4] =>
               bump
        [5] => quoted
        [6] => calls
        [_] => half 2 both + inner +
    end
    puti cr 0
end
"

test-each "the place named, and wrapping" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" )
    let f fn in
        "where" WHERE f fn " --check-overflow -o where" str_cat build
        err "" assert-str= code 0 assert=
        "where" "" exe
        err "" assert-str= code 0 assert= out "9223372036854775807\n" assert-str=
        "where" "a" exe
        f fn "--debug" streq if
            err "(where.sl:5): 9223372036854775807 + 9223372036854775807\n" assert-contains
        else
            "twice (where.sl:5): 9223372036854775807 + 9223372036854775807" stops
        end
        "where" "a b" exe
        "looped (where.sl:7): 4611686018427387904 + 4611686018427387904" stops
        "where" "a b c" exe
        "main (where.sl:21): 9223372036854775807 + 1" stops
        "where" "a b c d" exe
        "quoted (where.sl:11): 9223372036854775807 + 7" stops
        # (a word called from a `wrapping` one is checked)
        "where" "a b c d e" exe
        "plain (where.sl:15): 9223372036854775807 + 1" stops
    end
end

test "a word named as one of the stdlib's is not checked"
    "own" "import stdlib.sl\nword plus + end wrapping\nword inc 2 plus end\nword main 9223372036854775807 inc puti cr 0 end\n" "--check-overflow -o own" build
    code 0 assert=
    "own" "" exe
    code 0 assert= out "-9223372036854775807\n" assert-str=
end

test "--ct-run-main and --leak-check"
    "ct" "import stdlib.sl\nword f 9223372036854775807 + end noinline\nword main 1 f puti cr 0 end\n" "--check-overflow --ct-run-main --no-artifact" build
    code 134 assert=
    err "error: integer overflow in word: f (ct.sl:2): 1 + 9223372036854775807\n" assert-contains
    "ct" "import stdlib.sl\nword f 9223372036854775807 + end noinline\nword main 1 f puti cr 0 end\n" "--check-overflow --leak-check" build
    code 134 assert=
    err "error: integer overflow in word: f (ct.sl:2): 1 + 9223372036854775807\n" assert-contains
end

test-each "a library" ( "shared" ) ( "static" ) ( "obj" )
    let a an in
        "lib" "import stdlib.sl\n[*, a:any, b:any | c:any] -> [* | d:any]\nword add3 + + end\n" "--check-overflow --o3-fallbacks -O3 --emit-asm -o lib.asm --artifact " a an str_cat build
        code 0 assert=
        "lib.asm" read-scratch
        2dup "__l2_ov_fail:" assert-contains
        "    jo L2OV_" assert-contains
    end
end

test-each "without the option: wrapping changes nothing" ( "-O0" ) ( "-O2" ) ( "-O3" )
    let f fn in
        "a" "import stdlib.sl\n[*, a:any | b:any] -> [* | c:any]\nword f * 1 + end\nword main argc 3 f puti cr 0 end\n" f fn " --emit-asm -o -" str_cat build
        code 0 assert=
        out "" str_cat
        let p pn in
            "a" "import stdlib.sl\n[*, a:any | b:any] -> [* | c:any]\nword f * 1 + end wrapping\nword main argc 3 f puti cr 0 end\n" f fn " --emit-asm -o -" str_cat build
            code 0 assert=
            out p pn assert-str=
            out "L2OV" assert-not-contains
        end
    end
end

test "wrapping is a suffix modifier"
    "bad" "wrapping\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'wrapping' must follow a definition" assert-contains
    "bad" "import stdlib.sl\nwrapping\nword main 0 end\n" "-o bad" build
    code 1 assert=
    err "error[definition-modifier-invalid]: 'wrapping' must follow a definition in this file" assert-contains
    # (modifier_forms.sl's: the flag set through the compile-time words)
    "modifier_forms.sl" "tools/l2tests/modifier_forms.sl" root-path file_read ignore write-scratch 2drop
    "flag" "import stdlib.sl\nimport modifier_forms.sl\nword f 9223372036854775807 * end noinline wrapping\nword main 3 f puti cr 0 end\n" "--check-overflow -o flag" build
    code 0 assert=
    "flag" "" exe
    code 0 assert= out "9223372036854775805\n" assert-str=
end
