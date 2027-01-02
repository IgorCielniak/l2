# The words' code made by several processes at -O3 (selfhost/l2s_team.sl): with L2_JOBS=3
# each program is built so, with L2_JOBS=1 by one process, and nothing tells them apart: the
# exit status, what is printed, the program.
#
#   selfhost/l2s tools/l2tests/test_team.sl -o build/l2tests/test_team
#   build/l2tests/test_team

import ./tools_support.sl

# p.sl built at -O3 with the arguments by so many processes: its status, what it printed and
# the program's bytes (none: not built) in one text.
[*, args:str | jobs:str] -> [* | told:str]
word built
    let args:str jobs:str in
        "x" scratch-path unlink ignore
        "p.sl -O3 --no-cache -o x --temp-dir t " args str_cat comp-cmd
        "L2_JOBS" jobs cmd_env "L2_CACHE_DIR" cmd_unset_env run
        code int>str "\n--- out\n" str_cat out str_cat "\n--- err\n" str_cat err str_cat "\n--- x\n" str_cat "x" read-scratch str_cat
    end
end

const WORDS "import stdlib.sl
import str.sl
import float.sl
import smap.sl
import lang/gvars.sl
struct Pair
    field a int
    field b int
end
global total:int
[*, p:Pair | n:int] -> [*]
word add-to let p:Pair n in n p.a+! p.b@ total@ + total! end end
[* | s:str] -> [*, n:int | err:Err]
word twice parse_int not if -22 else 2 * 0 end end
[* | x:float] -> [* | y:float]
word curve let x:float in x x f* 0.5 f* x 1.25 f* f+ 3.75 f- end end
[* | n:int] -> [* | n:int]
word fall dup 0 > if 1 - rise end end
[* | n:int] -> [* | n:int]
word rise dup 0 > if 1 - fall end end
[* | q:ptr] -> [*]
word thrice let q in q qcall q qcall q qcall end end
[*] -> [* | code:int]
word main
    Pair.size alloc let p:Pair in
        3 p.a! 4 p.b!
        5 for p 1 add-to end
        p.a@ puti cr total@ puti cr
    end
    \"21\" twice if drop 9 end puti cr
    2.0 curve fputln
    7 fall puti cr
    q( \"again\" puts ) thrice
    [ 3 1 2 ] arr_first puti cr
    8 smap_new let m in m \"k\" 5 smap_set drop m \"k\" smap_find drop puti cr m smap_free end
    0
end
"
# Labels of an :asm body that code elsewhere may name: the team leaves those to one process.
const LABELS "import stdlib.sl
[* | n:int] -> [* | n:int]
inline :asm up {
    jmp up_over
up_here:
    dq 40
up_over:
    mov rax, [rel up_here]
    add [r12], rax
}
;
[* | n:int] -> [* | n:int]
word one up end
[* | n:int] -> [* | n:int]
word two up up end
[*] -> [* | code:int]
word main 1 one puti cr 2 two puti cr 0 end
"
const WRONG "import stdlib.sl\n[* | n:int] -> [*]\nword twice 2 * end\n[*] -> [* | code:int]\nword main 4 twice 0 end\n"
const C_AT_COMPILE_TIME "import stdlib.sl
extern long labs(long n)
[*] -> [*]
word ask -5 labs 5 == static-assert end compile-only
compile-time ask
[*] -> [* | code:int]
word main -6 labs puti cr 0 end
"

test-each "one process or three: the same" ( WORDS "" ) ( WORDS "--debug" ) ( WORDS "--check-memory" ) ( WORDS "--no-dce" )
    ( WORDS "--backend nasm" ) ( WORDS "--emit-asm" ) ( WORDS "--check-overflow" ) ( WORDS "--source-embed" )
    ( WORDS "--stack-guard" ) ( WORDS "--artifact obj" ) ( WORDS "--run" ) ( WORDS "--ir-report" ) ( LABELS "" )
    ( LABELS "--no-dce" ) ( WRONG "" ) ( C_AT_COMPILE_TIME "" )
    let text:str args:str in
        "p.sl" text write-scratch 2drop
        args "1" built args "3" built assert-str=
    end
end

test-each "the program of a team" ( WORDS "8\n20\n42\n0.750000\n0\nagain\nagain\nagain\n3\n5\n" ) ( LABELS "41\n82\n" ) ( C_AT_COMPILE_TIME "6\n" )
    let text:str gives:str in
        "p.sl" text write-scratch 2drop
        "" "3" built "0\n" starts_with? assert-true
        "x" exe-out gives assert-str=
    end
end

test "a number of processes that is none"
    "p.sl" WORDS write-scratch 2drop
    "" "1" built "" "many" built assert-str=
end
