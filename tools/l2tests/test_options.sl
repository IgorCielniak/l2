# The compiler options that no other suite checks for what they do, in the
# compiler under test (support.sl's compiler-path): import paths
# (-I, --include), -D, the stacks' sizes, what reaches the assembly
# (--no-dce, --align, --no-string-dedup, --word-table, --dump-ir), each
# optimizer switch (the code changes, the output does not), --debug's
# code (unoptimized at every -O level), the
# executable's form (--strip, --small, --source-embed), --check, --run,
# --force, --temp-dir, the stack and extern checks' switches, --watch,
# --docs-query, and the library options (--library-dce,
# --extern-runtime, -L).
#
#   selfhost/l2s tools/l2tests/test_options.sl -o build/l2tests/test_options
#   build/l2tests/test_options

import ./support.sl
import time.sl

# A small program: a word with an effect, a word nothing calls,
# the same string twice.
[*] -> [*, addr:ptr | len:int]
word prog
    "import stdlib.sl
[* | any] -> [* | y:any]
word sq dup * end
word unused_word 42 puti cr end
word main 7 sq puti cr \"hello\" puts \"hello\" puts 0 end
"
end

# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces) and --no-cache: code, out
# and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg run
        end
    end
end

# The assembly the compiler writes for the source with the arguments
# (--emit-asm), as a new string.
[*, src:ptr, src_len:int, args:ptr | args_len:int] -> [*, addr:ptr | len:int]
word asm-of
    let s sn a an in
        "asmprog" s sn "--emit-asm -o asmprog.asm " a an str_cat build
        code 0 assert=
        "asmprog.asm" read-scratch
    end
end

# Runs the program NAME of the scratch directory: code, out and err are
# its.
[*, name:ptr | name_len:int] -> [*]
word exe
    scratch-path scratch 2swap _sup_command run
end

# How many lines of the text contain the part.
[*, text:ptr, text_len:int, part:ptr | part_len:int] -> [* | n:int]
word count-lines-with
    let t tn p pn in
        t tn lines
        let sl in
            0
            sl strlist_len for
                sl sl strlist_len r@ - strlist_get p pn contains? if 1 + end
            end
        end
    end
end



# ---------------------------------------------------------------------------
#  Imports and definitions
# ---------------------------------------------------------------------------

# A source importing mymod.sl, which is in the inc directory of the
# scratch directory (written here), and choosing a word with ifdef FAST.
[*] -> [*, addr:ptr | len:int]
word with-module
    "inc" scratch-path mkdir_p ignore
    "inc/mymod.sl" "word helper 5 end\n" write-scratch 2drop
    "import stdlib.sl
import mymod.sl
ifdef FAST
word mode \"fast\" end
elsedef
word mode \"slow\" end
endif
word main helper puti cr mode puts 0 end
"
end

test "an import is found only through -I"
    "imp" with-module "-o imp" build
    code 1 assert=
    err "error[import-unresolved]: cannot import 'mymod.sl'" assert-contains
    "imp" with-module "-I inc -o imp" build
    code 0 assert=
    "imp" exe out "5\nslow\n" assert-str=
end

test "--include is -I"
    "imp" with-module "--include inc -o imp" build
    code 0 assert=
    "imp" exe out "5\nslow\n" assert-str=
end

test "-D defines a symbol for ifdef"
    "imp" with-module "-I inc -D FAST -o imp" build
    code 0 assert=
    "imp" exe out "5\nfast\n" assert-str=
end

# ---------------------------------------------------------------------------
#  The stacks
# ---------------------------------------------------------------------------

# A program keeping 3000 cells on the return stack at its deepest (24000
# bytes), and printing their sum.
[*] -> [*, addr:ptr | len:int]
word deep-rstack
    "import stdlib.sl
[* | n:int] -> [* | sum:any]
word deep dup 0 == if ret end dup >r 1 - deep r> + end
word main 3000 deep puti cr 0 end
"
end

# A program keeping 20000 cells on the data stack (160000 bytes), and
# printing their sum.
[*] -> [*, addr:ptr | len:int]
word deep-dstack
    "import stdlib.sl
word main 20000 for r@ end 0 20000 for + end puti cr 0 end
"
end

test-each "--rstack-size" ( "--rstack-size 8192" 139 ) ( "--rstack-size 1048576" 0 ) ( "" 0 )
    let a an want in
        # (-O1: else the word that calls itself keeps the value on the native stack)
        "rs" deep-rstack "-O1 -o rs --stack-guard " a an str_cat build
        code 0 assert=
        "rs" exe code want assert=
        want 0 == if out "4501500\n" assert-str= end
    end
end

test-each "--stack-size" ( "--stack-size 65536" 139 ) ( "--stack-size 1048576" 0 )
    let a an want in
        "ds" deep-dstack "-o ds --stack-guard " a an str_cat build
        code 0 assert=
        "ds" exe code want assert=
        want 0 == if out "200010000\n" assert-str= end
    end
end

# ---------------------------------------------------------------------------
#  What reaches the assembly
# ---------------------------------------------------------------------------

test "--no-dce emits the words nothing calls"
    prog "" asm-of "unused_word" count-lines-with 0 assert=
    prog "--no-dce" asm-of "unused_word" count-lines-with 0 assert>
end

test "--no-dce leaves an inline word in its callers"
    # (its code is only where it is used, with dead code kept or not; its
    # address taken, it is a word of its own)
    "import stdlib.sl\ninline word bump_one 1 + end\nword main 1 bump_one puti cr 0 end\n"
    "--no-dce" asm-of "bump_one:" count-lines-with 0 assert=
    "taken" "import stdlib.sl\ninline word bump_one 1 + end\nword main 1 &bump_one call puti cr 0 end\n"
    "--no-dce -o taken" build
    code 0 assert=
    "taken" exe out "2\n" assert-str=
end

test "--align aligns words and loop heads"
    prog "" asm-of "align 16" count-lines-with
    prog "--align" asm-of "align 16" count-lines-with
    assert<
end

test "--no-string-dedup keeps each literal"
    # (the literal's bytes: "hello" as 104, 101, 108, 108, 111)
    prog "" asm-of "104, 101, 108, 108, 111" count-lines-with 1 assert=
    prog "--no-string-dedup" asm-of "104, 101, 108, 108, 111" count-lines-with 2 assert=
end

test "--word-table emits l2_word_table"
    prog "" asm-of "l2_word_table" count-lines-with 0 assert=
    prog "--word-table" asm-of "l2_word_table" count-lines-with 0 assert>
end

test "--word-table with -O2: without the copies of words made for a quotation"
    "import stdlib.sl\nimport dyn_arr.sl\nword main 4 da_new 3 da_push 1 da_push dup q( - ) da_sort_by 0 da_get puti cr drop 0 end\n"
    let p pn in
        # (da_sort_by has a copy, da_sort_by[quot_N]: called, its name not in the
        # table; 93: the ])
        p pn "-O2 --word-table" asm-of
        let a n in
            a n "call w_da_sort_by_5bquot_" count-lines-with 0 assert>
            a n "l2_wtab_name_" count-lines-with 0 assert>
            a n lines let ls in
                ls strlist_len for j in
                    j ls swap strlist_get 2dup "l2_wtab_name_" starts_with? if " 93, 0" ends_with? else 2drop 0 end
                    if "a copy's name is in the table" fail-test end
                end
            end
        end
    end
end

test-each "eval in a program with copies of words made for a quotation or a word" ( "" ) ( "-O2" ) ( "-O3" )
    let o on in
        "copies" "import stdlib.sl
import arr.sl
import float.sl
import eval.sl
[*, a:any | b:any] -> [* | n:int]
word by - end
[*, a:any, b:any | fn:any] -> [*]
word each2 let a b fn in a fn call b fn call end end
[* | n:int] -> [*]
word show puti cr end
[* | float] -> [* | y:float]
word half 2.0 f/ end
word main
    [ 3 1 2 ] let l in l 8 + l @ &by quot sort_by l 8 + @ puti cr end
    5 6 &show each2 1.0 half fputln
    \"7 show 3.0 half fputln\" eval drop
    0
end
" "--word-table --no-dce -o copies " o on str_cat build
        code 0 assert=
        "copies" exe code 0 assert=
        out "1\n5\n6\n0.500000\n7\n1.500000\n" assert-str=
        err "" assert-str=
    end
end

test "--no-gs, and which programs find the thread's block through GS"
    "import stdlib.sl\nimport except.sl\n[* | n:int] -> [*]\nword may 0 < if 7 throw end end\nword f defer 1 puti cr end -1 may end\nword main try f catch puti cr end 0 end\n"
    let p pn in
        p pn "" asm-of 2dup "[gs:152]" count-lines-with 0 assert>
        "call l2_gs_start" count-lines-with 1 assert=
        p pn "--no-gs" asm-of 2dup "[gs:152]" count-lines-with 0 assert=
        "l2_gs_start" count-lines-with 0 assert=
        # (an object has all words: the two that reach it, which nothing calls there)
        p pn "--artifact obj" asm-of "[gs:152]" count-lines-with 2 assert=
        # (no such scope: no system call)
        prog "" asm-of "l2_gs_start" count-lines-with 0 assert=
        "gs" p pn "-o gs --no-gs" build code 0 assert=
        "gs" exe out "1\n7\n" assert-str=
    end
end

test "--dump-ir prints the SSA form of -O3"
    "ir" prog "-O3 --dump-ir --no-artifact" build
    code 0 assert=
    out+err "[ir] word sq\n  b0():\n    v1 = mul v0 v0" assert-contains
    out+err "[ir] word main" assert-contains
    "ir" prog "--dump-ir --no-artifact" build
    out+err "[ir] word" assert-not-contains
end

test-each "-O3 with an option it works with: no note, the SSA form" ( "--profile" ) ( "--heap-profile" ) ( "--crash-handler" ) ( "--leak-check" ) ( "--coverage" ) ( "--annotate-asm" ) ( "--check-rstack" ) ( "--check-dstack" )
    let a an in
        "o3w" prog "-O3 --ir-report --no-artifact " a an str_cat build
        code 0 assert=
        err "[note]" assert-not-contains
        err "[ir] sq: compiled" assert-contains
    end
end

test-each "--leak-check: not with what keeps something open itself" ( "--profile" "would be its leak" ) ( "--coverage" "would be the program's leak" )
    let a an m mn in
        "lk" prog "--leak-check " a an str_cat build
        code 2 assert= err a an " cannot be used with --leak-check: " str_cat assert-contains err m mn assert-contains
    end
end

test "-O3 --check: no note"
    "o3c" prog "-O3 --check" build
    code 0 assert=
    out+err "[note]" assert-not-contains
end

# ---------------------------------------------------------------------------
#  The optimizer's switches: other code, the same output
# ---------------------------------------------------------------------------

# A program for every optimization: arithmetic of constants, a loop, small
# words to inline, foldable stdlib words, a shuffle the peephole pass
# removes, a list whose address the pass over the assembly keeps in a register.
[*] -> [*, addr:ptr | len:int]
word opt-prog
    "import stdlib.sl
[*, a:any, b:any | c:any] -> [* | d:any]
word add3 + + end
[* | any] -> [* | y:any]
word twice 2 * end
word main
    2 3 + puti cr
    0 4 for 1 + end puti cr
    1 2 3 add3 twice puti cr
    5 dup drop 0 + puti cr
    3 7 max puti cr -5 abs puti cr 100 7 / puti cr
    [ 1 2 3 ] 8 + @ puti cr
    0
end
"
end

test-each "an optimizer switch" ( "--no-folding" ) ( "--no-peephole" ) ( "--no-loop-unroll" )
    ( "--no-auto-inline" ) ( "--no-asm-opt" ) ( "-O0" ) ( "-O3" ) ( "--fast-build" )
    let a an in
        opt-prog "-O1" asm-of opt-prog a an asm-of assert-str!=
        "opt" opt-prog "-o opt " a an str_cat build
        code 0 assert=
        "opt" exe code 0 assert=
        out "5\n4\n12\n5\n7\n5\n14\n1\n" assert-str=
    end
end

# A program without a loop.
[*] -> [*, addr:ptr | len:int]
word straight-prog
    "import stdlib.sl
word main 2 3 + puti cr 7 2 max puti cr 0 end
"
end

test "without a loop the default is -O1 (and -O2)"
    straight-prog "" asm-of straight-prog "-O1" asm-of assert-str=
    straight-prog "" asm-of straight-prog "-O2" asm-of assert-str=
end

test "words with loops go through the SSA form at the default level and -O2: not at -O1, nor with an option that checks, traces or measures"
    opt-prog "" asm-of opt-prog "-O1" asm-of assert-str!=
    opt-prog "" asm-of opt-prog "" asm-of assert-str=
    opt-prog "-O2" asm-of "L_ir" count-lines-with 0 assert>
    "--crash-handler\n--check-overflow\n--check-dstack\n--check-rstack\n--no-stack-check\n--coverage\n--profile\n--heap-profile\n--annotate-asm\n--no-peephole\n--no-auto-inline"
    '\n' split_char
    let opts in
        opts strlist_len for i in
            opts i strlist_get
            let a an in
                opt-prog a an asm-of opt-prog a an " -O1" str_cat asm-of
                let x xn y yn in x xn y yn streq not if a an "" assert-str= end end
                opt-prog a an " -O2" str_cat asm-of "L_ir" count-lines-with 0 assert=
            end
        end
    end
end

test "a flags line's level is the program's"
    opt-prog "flags -O1\n" 2swap str_cat "" asm-of opt-prog "-O1" asm-of assert-str=
    opt-prog "flags -O2\n" 2swap str_cat "" asm-of opt-prog "-O2" asm-of assert-str=
end

# A program the optimizer changes: a sum of constants squared by a small
# word, inlined and folded to 47775744.
[*] -> [*, addr:ptr | len:int]
word dbg-prog
    "import stdlib.sl
word sq dup * end
word main 1234 5678 + sq puti cr 0 end
"
end

test-each "--debug: the program unoptimized, whatever -O is given" ( "--debug" ) ( "--debug -O2" ) ( "-O3 --debug" )
    let a an in
        dbg-prog "" asm-of "47775744" assert-contains
        dbg-prog a an asm-of
        let t tn in
            t tn "47775744" assert-not-contains
            t tn "call w_sq" assert-contains
            t tn dbg-prog "--debug -O0" asm-of assert-str=
        end
        "dbg" dbg-prog "-o dbg " a an str_cat build
        code 0 assert=
        "dbg" exe code 0 assert=
        out "47775744\n" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  The executable
# ---------------------------------------------------------------------------

# What nm prints for the scratch directory's file NAME (its stdout and
# stderr).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word symbols
    "nm" have? not if 2drop "nm is not installed" skip-test "" ret end
    scratch-path "nm" cmd_new -rot cmd_arg run out+err
end

test "--strip and --small"
    "plain" prog "-o plain" build code 0 assert=
    "stripped" prog "-o stripped --strip" build code 0 assert=
    "small" prog "-o small --small" build code 0 assert=
    "both" prog "-o both --small --strip" build code 0 assert=
    "plain" symbols "no symbols" assert-not-contains
    "stripped" symbols "no symbols" assert-contains
    "small" symbols "no symbols" assert-contains
    "stripped" scratch-path file_size 0 assert= "plain" scratch-path file_size 0 assert= assert<
    "small" scratch-path file_size 0 assert= "stripped" scratch-path file_size 0 assert= assert<=
    # (--strip after --small: still --small)
    "both" scratch-path file_size 0 assert= "small" scratch-path file_size 0 assert= assert=
    "small" exe code 0 assert=
    out "49\nhello\nhello\n" assert-str=
end

test "--source-embed puts the source in the executable"
    "plain" prog "-o plain" build code 0 assert=
    "embedded" prog "-o embedded --source-embed" build code 0 assert=
    "plain" read-scratch "word unused_word 42 puti cr end" assert-not-contains
    "embedded" read-scratch "word unused_word 42 puti cr end" assert-contains
    "embedded" exe out "49\nhello\nhello\n" assert-str=
end

# ---------------------------------------------------------------------------
#  The build
# ---------------------------------------------------------------------------

test "--check compiles without an artifact"
    "chk" prog "--check" build
    code 0 assert=
    "chk" scratch-path exists? assert-false
    # (no --no-artifact line: --check makes none by what it is)
    err "skipped artifact generation" assert-not-contains
    "chk" "import stdlib.sl\nword main nosuchword 0 end\n" "--check" build
    code 1 assert=
    err "unknown word 'nosuchword'" assert-contains
    # (an output path means a build: refused)
    "chk" prog "--check -o chk" build
    code 2 assert=
    "chk" scratch-path exists? assert-false
end

# A dense match (a jump table, `dd` label differences after an `align`)
# and, after it, a word whose loop is a short jump.
[*] -> [*, addr:ptr | len:int]
word table-loop-src
    "import stdlib.sl
word m match
    [1] => 3
    [2] => 6
    [3] => 9
    [4] => 12
    [5] => 15
    [6] => 18
    [7] => 21
    [8] => 24
    [9] => 27
    [10] => 30
    [11] => 33
    [12] => 36
    [13] => 39
    [14] => 42
    [15] => 45
    [16] => 48
    [17] => 51
    [18] => 54
    [19] => 57
    [20] => 60
    [21] => 63
    [22] => 66
    [23] => 69
    [24] => 72
    [25] => 75
    [26] => 78
    [27] => 81
    [28] => 84
    [29] => 87
    [30] => 90
    [31] => 93
    [32] => 96
    [33] => 99
    [34] => 102
    [35] => 105
    [36] => 108
    [37] => 111
    [38] => 114
    [39] => 117
    [40] => 120
    [41] => 123
    [42] => 126
    [43] => 129
    [44] => 132
    [45] => 135
    [46] => 138
    [47] => 141
    [48] => 144
    [49] => 147
    [50] => 150
    [51] => 153
    [52] => 156
    [53] => 159
    [54] => 162
    [55] => 165
    [56] => 168
    [57] => 171
    [58] => 174
    [59] => 177
    [60] => 180
    [61] => 183
    [62] => 186
    [63] => 189
    [64] => 192
    [65] => 195
    [66] => 198
    [67] => 201
    [68] => 204
    [69] => 207
    [70] => 210
    [_] => 0
end end
:asm lp {
    mov rcx, 8
.again:
    nop
    loop .again
} ;
word main 3 m drop lp 0 end
"
end

test "--artifact obj lays a short jump after a jump table out itself"
    # (the own assembler sized each instruction at 0 with its labels
    # placed: the loop out of reach, the object left to nasm)
    "tabloop" table-loop-src "--artifact obj --backend native -o tabloop.o" build
    code 0 assert=
    "tabloop.o" scratch-path exists? assert-true
    out+err "using nasm" contains? assert-false
end

test "--run runs the program it built"
    "ran" prog "--run -o ran" build
    code 0 assert=
    out "49\nhello\nhello\n" assert-contains
end

test "--force builds again what is up to date"
    "f" prog "-o f" build code 0 assert=
    "f.sl" scratch-path let p pn in
        scratch l2s-in p pn cmd_arg "-o f" args run
        out+err "f is up to date" assert-contains
        scratch l2s-in p pn cmd_arg "-o f --force" args run
        out+err "[info] built" assert-contains
    end
end

test "--temp-dir holds the build's files"
    "t" prog "-o t --temp-dir tmpd" build
    code 0 assert=
    "tmpd/t.asm" scratch-path exists? assert-true
    "t" exe out "49\nhello\nhello\n" assert-str=
end

# A word whose effect is wrong, called as the comment says.
[*] -> [*, addr:ptr | len:int]
word bad-effect
    "import stdlib.sl
[* | any] -> [*, a:any | b:any]
word two drop end
word main 1 two 2drop 0 end
"
end

test "--no-stack-check"
    "se" bad-effect "--check" build
    err "error[effect-wrong]: 'two' leaves 0 cells, but its effect says 2" assert-contains
    err "error[warning-stack-check]: in 'main'" assert-contains
    "se" bad-effect "--no-artifact --no-stack-check" build
    code 0 assert=
    err "warning" assert-not-contains
end

test "--no-extern-type-check"
    "ext" "import stdlib.sl\nextern long labs(long x)\nword main labs drop 0 end\n" "-o ext" build
    err "error[warning-extern-type-check]: in 'main': extern 'labs' expects 1 argument, but only 0 values on the stack" assert-contains
    "ext" "import stdlib.sl\nextern long labs(long x)\nword main labs drop 0 end\n" "-o ext --no-extern-type-check --no-stack-check" build
    code 0 assert=
    err "extern-type-check" assert-not-contains
end

# Reads the descriptor into the strbuf until the text occurs n times in
# what was read, or the deadline (monotonic_ns) passes: whether it did.
[*, fd:Fd, text:ptr, text_len:int, n:int, deadline:int | buf:ptr] -> [* | found:int]
word read-until
    let fd t tn n dl sb in
        begin
            sb strbuf_str t tn count_of n >= if 1 ret end
            monotonic_ns dl >= if 0 ret end
            8 alloc
            let pfd in
                pfd fd 1 32 shl bor !
                pfd 1 100 syscall.poll
                pfd 8 free
            end
            0 > if
                sb 4096 strbuf_reserve
                dup strbuf_data over strbuf_len + fd swap 4096 syscall.read
                dup 0 <= if 2drop 0 ret end
                over 8 + swap over @ + ! drop
            end
        again
    end
end

@timeout 120000
test "--watch builds again when the source changes"
    "w" prog "--check" build
    "w.sl" scratch-path
    let p pn in
        scratch l2s-in p pn cmd_arg "-o w --watch --no-cache" args cmd_spawn_pipes 0 assert=
        let pid in_fd out_fd in
            in_fd syscall.close drop
            4096 strbuf_new
            let sb in
                out_fd "[watch] built" 1 monotonic_ns 60000000000 + sb read-until assert-true
                p pn prog "# changed\n" str_cat file_write ignore
                out_fd "[watch] built" 2 monotonic_ns 60000000000 + sb read-until assert-true
                sb strbuf_str "[watch] w.sl changed; building again" assert-contains
            end
            pid 15 kill ignore
            pid wait_code ignore
            out_fd syscall.close drop
        end
    end
end

# The watcher waits for each build: a failed one is told as failed, with
# its status (and never as built).
@timeout 120000
test "--watch tells a failed build"
    "wbad.sl" "import stdlib.sl\nword main nosuchword 0 end\n" write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "-o wbad --watch --no-cache" args cmd_spawn_pipes 0 assert=
        let pid in_fd out_fd in
            in_fd syscall.close drop
            4096 strbuf_new
            let sb in
                out_fd "[watch] failed (1)" 1 monotonic_ns 60000000000 + sb read-until assert-true
                sb strbuf_str "[watch] built" assert-not-contains
            end
            pid 15 kill ignore
            pid wait_code ignore
            out_fd syscall.close drop
        end
    end
end

test "--docs --docs-query lists the matching words"
    l2s "--docs --docs-query strlist_contains" args "" cmd_stdin run
    code 0 assert=
    out "strlist_contains?" assert-contains
    out "[*, sl:List(str), addr:ptr | len:int] -> [* | bool]" assert-contains
    out "stdlib/str.sl:" assert-contains
end

# ---------------------------------------------------------------------------
#  The library options
# ---------------------------------------------------------------------------

# A library: two preserved words (one calls a helper) and a word nothing
# keeps.
[*] -> [*, addr:ptr | len:int]
word lib-src
    "import stdlib.sl
preserve word kept 1 + end
word dropped 2 + end
word helper 3 + end
preserve word kept2 helper end
"
end

test "--library-dce emits only what the preserved words reach"
    lib-src "--artifact obj" asm-of
    let a an in
        a an "w_dropped:" count-lines-with 0 assert>
        a an "w_kept:" count-lines-with 0 assert>
    end
    lib-src "--artifact obj --library-dce" asm-of
    let a an in
        a an "w_dropped:" count-lines-with 0 assert=
        a an "w_kept:" count-lines-with 0 assert>
        a an "w_kept2:" count-lines-with 0 assert>
    end
end

test "--extern-runtime takes the runtime's labels from the program"
    "lib" lib-src "--artifact obj -o lib.o" build code 0 assert=
    "lib.o" symbols
    let a an in
        a an " dstack\n" contains? assert-true
        a an "U dstack" contains? assert-false
    end
    "lib" lib-src "--artifact obj --extern-runtime -o lib.o" build code 0 assert=
    "lib.o" symbols "U dstack" assert-contains
end

test "-L and a C library"
    "cc" have? not if "cc is not installed" skip-test end
    "clib" scratch-path mkdir_p ignore
    "clib/triple.c" "long triple(long x) { return 3 * x; }\n" write-scratch
    let c cn in
        "cc" cmd_new "-c" cmd_arg c cn cmd_arg "-o" cmd_arg "clib/triple.o" scratch-path cmd_arg run
        code 0 assert=
        "ar" cmd_new "rcs" cmd_arg "clib/libtriple.a" scratch-path cmd_arg "clib/triple.o" scratch-path cmd_arg run
        code 0 assert=
    end
    "tri" "import stdlib.sl\nextern long triple(long x)\nword main 14 triple puti cr 0 end\n"
    "-o tri -L clib -l triple" build
    code 0 assert=
    "tri" exe out "42\n" assert-str=
end

test "-L and -l with a space in them, linked by the own linker and by ld"
    "cc" have? not "ld" have? not or if "cc or ld is not installed" skip-test end
    "c lib" scratch-path mkdir_p ignore
    "c lib/four.c" "long four(long x) { return 4 * x; }\n" write-scratch
    let c cn in
        "cc" cmd_new "-shared" cmd_arg "-fPIC" cmd_arg "-Wl,-soname,libfour x.so" cmd_arg c cn cmd_arg
        "-o" cmd_arg "c lib/libfour x.so" scratch-path cmd_arg run
        code 0 assert=
    end
    "four.sl" "import stdlib.sl\nextern long four(long x)\nword main 5 four puti cr 0 end\n" write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "-L" cmd_arg "c lib" cmd_arg "-l" cmd_arg "four x" cmd_arg
        "-o four --linker own --no-cache" args run
        code 0 assert=
        scratch l2s-in p pn cmd_arg "-L" cmd_arg "c lib" cmd_arg "-l" cmd_arg "four x" cmd_arg
        "-o four --linker ld --no-cache" args run
        code 0 assert=
    end
    "env" cmd_new "LD_LIBRARY_PATH=" "c lib" scratch-path str_cat cmd_arg "four" scratch-path cmd_arg run
    out "20\n" assert-str=
end

# ---------------------------------------------------------------------------
#  --emit-ir
# ---------------------------------------------------------------------------

test "--emit-ir writes a compile-only redefinition's own body"
    # (a compile-only word redefined keeps the earlier definition for the
    # program; the one the file wrote is the one --emit-ir prints)
    "import stdlib.sl
import core/control.sl
word else
    \"word\" \"else-taken\" ct-op-emit
end
immediate
compile-only
control-override else
word main 0 end
" let s sn in "redef" s sn "--emit-ir" build end
    code 0 assert=
    out "word else\n  literal \"word\"\n  literal \"else-taken\"\n  word ct-op-emit\nend\n" assert-contains
    out "ct-control-pop" assert-not-contains
end

test "--emit-ir and --preview write a float literal as the double it reads as"
    # (the fewest digits of the double that read back as it: not the
    # literal's own digits rounded, which may read back as it too)
    "import stdlib.sl
word main 9007199254740993.0 drop 12345678901234567.0 drop 0.30000000000000001 drop 0 end
" let s sn in
        "flt" s sn "--emit-ir" build
        code 0 assert=
        out "  literal 9007199254740992.0\n  word drop\n  literal 1.2345678901234568e+16\n  word drop\n  literal 0.3\n" assert-contains
        "flt" s sn "--preview --no-artifact" build
        code 0 assert=
        out "    9007199254740992.0\n    drop\n    12345678901234568.0\n    drop\n    0.3\n" assert-contains
    end
end

test "--preview and --macro-preview show a token no source could have as it is"
    # (one a rule gives: the compiler reads it from an escape of its own)
    "import stdlib.sl
word eat ct-parser-consume drop end immediate compile-only
macro pass (x) `eat $x` emit ;
word setup
    list-new \"odd\" list-append list-new \"pass\" list-append \"\\\"half end\" list-append \"grammar\" nil ct-rewrite-add drop
end compile-only
compile-time setup
word main odd 0 end
" let s sn in
        "od" s sn "--preview --no-artifact" build
        code 0 assert=
        out "consumed: \"half end\n" assert-contains
        out 1 index_of_byte -1 assert=
        "od" s sn "--macro-preview --no-artifact" build
        code 0 assert=
        err "expand: pass \"half end" assert-contains
        err "expand: eat \"half end" assert-contains
        err 1 index_of_byte -1 assert=
    end
end

test "--ct-run-main in a source's flags needs a program"
    "flags \"--ct-run-main\"
import stdlib.sl
word main \"ran\" puts 0 end
" let s sn in
        "fl" s sn "--artifact obj" build
        code 2 assert=
        err "--ct-run-main requires --artifact exe" assert-contains
        # (a check of the file runs nothing)
        "fl" s sn "--artifact obj --check" build
        code 0 assert=
        out "ran" assert-not-contains
        "fl" s sn "--check" build
        code 0 assert=
        out "ran" assert-contains
    end
end
