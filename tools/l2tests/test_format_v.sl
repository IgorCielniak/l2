# printf's %v: a value printed by its kind, in every word of fmt.sl, at
# each level, in evals and in the REPL; its errors; the takes-format
# modifier; and the REPL's match on a value, which printf needs there.
#
#   tools/l2tests/run.sh tools/l2tests/test_format_v.sl

import ./support.sl

# Compiles the source, after imports of stdlib.sl, fmt.sl, derive.sl and
# enum.sl, with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\nimport fmt.sl\nimport lang/derive.sl\nimport lang/enum.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

# The same, and runs it: code, out and err are the program's, those of the
# compiler when it fails or says something.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word run-src
    let a an in "-o prog " a an str_cat end compile-src
    code err nip or if ret end
    "prog" scratch-path cmd_new run
end

const TYPES "struct Point field x i32 field y i32 end derive show
enum Color red green 5 blue end
enum Tone low high end derive show
bits Perm r w x end
type Fd int
type Meters float
type Path str
variant Shape case dot case rect w:int h:int end derive show
[*, int | y:int] -> [* | p:Point]
word pt Point.size alloc let p:Point in p.y! p.x! p end end
"

[*, src:ptr | src_len:int] -> [*, text:ptr | len:int]
word typed let s sn in TYPES s sn str_cat end end

test-each "each kind" ( "" ) ( "-O0" ) ( "-O3" ) ( "--debug" ) ( "--Werror -W all" ) ( "-W no-kinds --no-stack-check" ) ( "--fast-build" )
    let flags flags_len in
    "kinds" "[*, p:Point, s:str | f:bool] -> [*]
word one \"%v %v %v\\n\" printf end
word main
    3 4 pt \"text\" 1 one
    42 -7 0 \"%v %v %v\\n\" printf
    1.5 0.1 1e300 \"%v %v %v\\n\" printf
    Color.green 9 as Color Tone.high 7 as Tone \"%v %v %v %v\\n\" printf
    Perm.r Perm.x bor 0 as Perm \"%v %v\\n\" printf
    4096 as ptr 3 as Fd 2.5 as Meters \"/tmp\" as Path \"%v %v %v %v\\n\" printf
    3 4 Shape.rect let s in s \"%v\\n\" printf s Shape.free end
    \"a\" \"b\" \"\" \"[%v%v%v]\\n\" printf
    0
end
" typed flags flags_len run-src
    err "" assert-str=
    out "Point(x: 3, y: 4) text 1
42 -7 0
1.5 0.1 1e+300
green 9 Tone.high Tone(7)
r|x 0
0x1000 3 2.5 /tmp
Shape.rect(w: 3, h: 4)
[ab]
" assert-str=
    end
end

test-each "with the other placeholders, widths and precisions" ( "" ) ( "-O3" )
    let flags flags_len in
    "mix" "word main
    \"n\" 1 2 pt 5 \"%s=%-20v|%3d\\n\" printf
    Color.blue 6 Color.red \"[%8v][%-*v]\\n\" printf
    3.14159 3.14159 3.14159 \"%.2v %8.1v %8v\\n\" printf
    \"abcdef\" \"abcdef\" \"%.3v|%8v|\\n\" printf
    1 2 pt \"%.5v|\\n\" printf
    7 7 \"%04v %+v 100%% %%v\\n\" printf
    0
end
" typed flags flags_len run-src
    err "" assert-str=
    out "n=Point(x: 1, y: 2)   |  5
[    blue][red   ]
3.14      3.1  3.14159
abc|  abcdef|
Point|
0007 +7 100% %v
" assert-str=
    end
end

test-each "all of fmt.sl's words, macros, consts, inline words, loops and branches" ( "" ) ( "-O3" )
    let flags flags_len in
    "words" "const F \"<%v>\"
macro show-v `\"%v;\" printf` emit ;
[*, args ... | fmt:str] -> [*]
word logf \"log: \" printf printf end
takes-format
[* | c:Color] -> [*]
inline word three \"%v!\" printf end
word main
    64 strbuf_new Color.red \"%v,\" strbuf_printf 1 2 pt \"%v\" strbuf_printf strbuf_str puts
    Color.red \"%v\" sprintf 2dup puts str_free
    1 Color.red \"%v\\n\" dprintf
    16 alloc let b in b 16 Color.green 3 \"%v %d\" bprintf \"%v:\" printf b 9 puts end
    Color.red \"%v\" F printf cr
    Color.red F printf 5 F printf cr
    Color.red show-v 1.5 show-v cr
    Color.red \"s\" \"%v %v\\n\" logf
    Color.red three Color.blue three cr
    3 for i in i \"%v \" printf end cr
    argc 0 > if Color.red \"%v\\n\" printf else \"s\" \"%v\\n\" printf end
    1 4096 bw_new 1 2 pt \"%v\\n\" bw_printf bw_flush drop
    Color.red \"%v\\n\" eprintf
    Color.red \"%v\" dief
    0
end
" typed flags flags_len run-src
    code 1 assert=
    err "red\nerror: red\n" assert-str=
    end
end

test-each "a value whose kind is not known" ( "8 alloc @ \"%v\" printf" "say it with 'as KIND'" ) ( "1 2 pt drop 8 alloc as Bare \"%v\" printf" "'Bare', which has no Bare.show (derive show for Bare, or write it)" )
    ( "4 8 alloc @ call \"%v\" printf" "the stack of 'main' could not be followed to it" )
    let body body_len said said_len in
    "bad" "struct Bare field a int end
word main\n    " body body_len str_cat "\n    0\nend\n" str_cat typed "" run-src
    code 1 assert=
    err said said_len assert-contains
    err "bad.sl:" assert-contains
    err "1 error(s)" assert-contains
    end
end

test "the error is at the %v"
    "at" "import stdlib.sl\nword main 1 8 alloc @ \"%d and %5v\" printf 0 end\n" "" run-src
    err "error[format-kind-unknown]: the kind of %v's value is not known here; say it with 'as KIND'" assert-contains
    err "at.sl:6:31" assert-contains
    err "^^^\n" assert-contains
    "ctm" "word w 1 \"%v\" printf end compile-only\ncompile-time w\nword main 0 end\n" "" run-src
    err "error[format-kind-unknown]: %v in compile-time code" assert-contains
    "unk" "word main nosuch \"%v\" printf 0 end\n" "" run-src
    err "unknown word 'nosuch'" assert-contains
    err "format-" assert-not-contains
end

test "a format that is no literal takes the value and its show word"
    "dyn" "[*] -> [*, a:any | n:int]
word f \"%v|%25v|\\n\" end
word main 1 2 pt let p in p &Point.show p &Point.show f printf end 0 end
" typed "" run-src
    err "" assert-str=
    out "Point(x: 1, y: 2)|        Point(x: 1, y: 2)|\n" assert-str=
end

test "types and fmt.sl under other names, a private type"
    "ty.sl" "import stdlib.sl
import fmt.sl as f
import lang/derive.sl
import lang/enum.sl
struct __H field a int end derive show
enum Mode on off end
word hshow __H.size alloc let h:__H in 5 h.a! h 1.5 \"%v %v\\n\" f.printf end end
" write-scratch 2drop
    "nm" "import ./ty.sl as t
import fmt.sl as g
word main t.hshow t.Mode.off \"%v\\n\" g.printf 0.5 \"%v\\n\" g.printf 0 end
" "" run-src
    err "" assert-str=
    out "__H(a: 5) 1.5\noff\n0.5\n" assert-str=
end

test "takes-format"
    "own" "[*, a, args ... | fmt:str] -> [* | a]
word pair printf cr end
takes-format
word main 5 Color.red \"x\" \"%v %v\" pair puti cr 0 end
" typed "" run-src
    err "" assert-str=
    out "red x\n5\n" assert-str=
    "early" "takes-format\nword main 0 end\n" "" compile-src
    err "error[definition-modifier-invalid]: 'takes-format' must follow a definition in this file" assert-contains
end

test "a program without %v is the same"
    "no" "word main 5 \"s\" \"%d %s\\n\" printf 0 end\n" "--emit-asm -o no.asm" compile-src
    code 0 assert=
    "no.asm" scratch-path file_read 1 assert= "_fmt_call_" contains? 0 assert=
end

test "in the REPL"
    l2s "--repl" cmd_arg
    "import fmt.sl\nimport lang/derive.sl\nimport lang/enum.sl\nenum Color red green end
5 \"<%d>\\n\" printf
Color.green 5 \"s\" 1.5 \"<%v %v %v %v>\\n\" printf
struct P field x i32 end derive show
P.size alloc let p:P in 7 p.x! p \"<%v>\\n\" printf end
word f let c:Color in c \"<%v>\\n\" printf end end
Color.red f
5
\"<%v>\\n\" printf
6 \"<%v>\\n\" printf\n" cmd_stdin run
    out "<5>\n" assert-contains
    out "<green 5 s 1.5>\n" assert-contains
    out "<P(x: 7)>\n" assert-contains
    out "<red>\n" assert-contains
    out "<6>\n" assert-contains
    out err str_cat "say it with 'as KIND'" assert-contains
end

test "a match in the REPL tests the value"
    l2s "--repl" cmd_arg
    "word num match [0] => 10 [1 | 2] => 20 [5..7] when 6 > => 70 [_] => 30 end end
word text match [\"ab\"] => 1 [\"c\"] => 2 end end
word none match [1] => 5 end end
0 num 2 num 6 num 7 num 9 num
:stack
\"c\" text \"zz\" text 4 none \"end\" puts
3 match ['a'] => 1 [3] => 33 end puti cr
word brk 3 for i in i match [1] => break [*] => i puti end end cr end
brk\n" cmd_stdin run
    out "l2> end\n" assert-contains
    out "<5> 10:int 20:int 30:int 70:int 30:int\n" assert-contains
    out "33\n" assert-contains
    out "0\n" assert-contains
    err "error" assert-not-contains
end

@timeout 300000
test "in an eval"
    lib-a 2dup "the target's static eval library (tools/scripts/build_l2_lib.sh)" require
    let la ln in
        "host.sl" "extern eval 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl
word main
    \"import stdlib.sl\\nimport fmt.sl\\nimport lang/derive.sl\\nimport lang/enum.sl\\nenum Color red green end\\nColor.green 1.5 \\\"%v %v\\\\n\\\" printf\" eval
    \"8 alloc @ \\\"%v\\\\n\\\" printf\" eval
    l2_eval_last_failed puti cr
    \"struct P field x i32 end derive show\\nP.size alloc let p:P in 7 p.x! p \\\"%v\\\\n\\\" printf end\" eval
    l2_eval_last_failed puti cr
    0
end
" write-scratch
        let p pn in
            "host" scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg
                "-l" cmd_arg la ln cmd_arg "-l" cmd_arg "c" cmd_arg run
                code 0 assert=
                e en cmd_new "L2_ROOT" root cmd_env 20000 cmd_timeout run
                out "green 1.5\n1\nP(x: 7)\n0\n" assert-str=
                err "error[format-kind-unknown]" assert-contains
            end
        end
    end
end

test-each "values a format has no use for"
    ( "n s \"%s %d\\n\" printf" "the 1st value of the format, for %s, is a text, but gets an int" )
    ( "s n \"%d %s\\n\" printf" "the 2nd value of the format, for %s, is a text, but gets an int" )
    ( "s n \"%d %s\\n\" printf" "the 1st value of the format, for %d, is a number, but gets a ptr" )
    ( "n f \"%d %d\\n\" printf" "the 2nd value of the format, for %d, is a number, but gets a float" )
    ( "n \"%.2f\\n\" printf" "the 1st value of the format, for %f, is a float, but gets an int" )
    ( "f \"%x\\n\" printf" "the 1st value of the format, for %x, is a number, but gets a float" )
    ( "n p s \"%d %d %s\\n\" sprintf str_free" "the 2nd value of the format, for %d, is a number, but gets a Point" )
    let code_:str m:str in
        "fits" "[*, n:int, s:str, f:float | p:Point] -> [*]\nword one\n    let n s:str f p in\n        " code_ str_cat "\n    end\nend\nword main 0 end\n" str_cat typed "-o prog" compile-src
        err m assert-contains
    end
end

test "values a format prints"
    "good" "[*, n:int, s:str, f:float, p:Point, d:Fd, t:Tone | u:any] -> [*]
word one
    let n s:str f p d t u in
        n s \"%d %s\\n\" printf
        p n n f \"%p %x %c %.1f\\n\" sprintf str_free
        d t \"%d %d\\n\" printf
        u u \"%d %x\\n\" printf
        n 0 == n \"%d %d\\n\" printf
        5 s \"%*s\\n\" printf
        5 s \"%.*s\\n\" printf
        s.len n \"%d %d%%\\n\" printf
    end
end
word main 0 end
" typed "-W all -o prog" compile-src
    err "of the format" assert-not-contains
end
