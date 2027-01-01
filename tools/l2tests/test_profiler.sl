# The runtime profiler and profile-guided inlining in the compiler under
# test (support.sl's compiler-path): --profile builds sample where they run into
# l2prof.out (also with the own assembler), tools/prof/main.sl attributes the
# samples to words and writes the hot ones (--hot), --hot-words inlines
# them, --profile-use steers -O3 by the profile, and `l2 prof` does it in one command.  The builds also record the
# words each sample was called from (walked with the frame table they
# emit), which l2prof reports as callers, callees, chains, a call tree and
# collapsed stacks; the frame table of an :asm word has the distances
# expected of it.  l2prof's word names (tools/prof/profile.sl's,
# called here) and its reading of both formats of l2prof.out are checked
# too.
#
#   selfhost/l2s tools/l2tests/test_profiler.sl -o build/l2tests/test_profiler
#   build/l2tests/test_profiler

import ./support.sl
import float.sl
import regex.sl
import ../prof/profile.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

const PROGRAM "import stdlib.sl
word slow 0 swap for r@ 3 * 7 % + end end
word main
    0 300 for 200000 slow + end puti cr
    0
end
"

# (leaf's time is spent through mid (not a tail call), top and main: the
# chain the walk must find, at every level of optimization)
const CHAINS "import stdlib.sl
word leaf 0 swap for r@ 3 * 7 % + end end noinline
word mid 2 * leaf 1 + end noinline
word top 0 200 for 100000 mid + end end noinline
word main top puti cr 0 end
"

# (each line's distance from rsp to the return address, before it: mov
# r14, rsp ... mov rsp, r14 brings it back after rsp is aligned)
const FRAMES "import stdlib.sl
:asm frames {
    push rbx
    sub rsp, 24
    mov rbx, rsp
    mov r14, rsp
    and rsp, -16
    mov rsp, r14
    add rsp, 24
    pop rbx
} ;
word main frames 0 end
"
const FRAMES_STATES "push rbx=0
sub rsp, 24=8
mov rbx, rsp=32
mov r14, rsp=32
and rsp, -16=32
mov rsp, r14=-1
add rsp, 24=32
pop rbx=8
ret=0
"

# The first cell of a profile with call chains: the bytes "L2PROF\0\2" as
# a little-endian cell.
[*] -> [* | n:int]
word magic
    8 alloc dup "L2PROF" memcpy 2drop
    dup 6 + 0 u8! dup 7 + 2 u8! @
end

# The j-th word (split at white space) of line i of the list ("" when
# there is no such line or word).
[*, sl:List(str), i:int | j:int] -> [*, addr:ptr | len:int]
word field
    let sl i j in
        i sl strlist_len >= if "" ret end
        sl i strlist_get split_ws
        dup strlist_len j <= if drop "" ret end
        j strlist_get
    end
end

# Whether the decimal number in the text is more than n (0 when it is not
# a number).
[*, addr:ptr, len:int | n:int] -> [* | bool]
word more-than?
    let a an n in
        a an str>float not if drop 0 ret end
        n int>float f>
    end
end

# The text after the first SUB in it (the test fails when it has none).
[*, addr:ptr, len:int, sub:ptr | sub_len:int] -> [*, addr:ptr | len:int]
word after
    let a an s sn in
        a an s sn index_of
        dup 0 < if drop "no '" s sn str_cat "' in:\n" str_cat a an str_cat fail-test 0 end
        sn + a over + an rot -
    end
end

# Runs the profile tool (tools/prof/main.sl) with the arguments (split at
# spaces) in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2prof
    let a an in
        l2prof-cmd a an args 300000 cmd_timeout run
    end
end

# Runs the program in the scratch directory (300 seconds at most).
[*, prog:ptr | prog_len:int] -> [*]
word in-scratch cmd_new scratch cmd_cwd 300000 cmd_timeout run end

# Builds SRC into EXE with --no-cache --profile and the flags, in the
# scratch directory, by the command (L2_BACKEND=BACKEND).
[*, compiler:ptr, src:ptr, src_len:int, exe:ptr, exe_len:int, backend:ptr, backend_len:int, flags:ptr | flags_len:int] -> [*]
word profile-build
    let c s sn e en b bn f fn in
        c "L2_BACKEND" b bn cmd_env
        s sn cmd_arg "--no-cache --profile" args f fn args "-o" cmd_arg e en cmd_arg
        300000 cmd_timeout run
        "the --profile build" ok
    end
end

test-each "profile and hot words" ( "nasm" ) ( "native" )
    let b bn in
        "p.sl" PROGRAM write-scratch
        let src srcn in
            "p_" "l2s" str_cat "_" str_cat b bn str_cat scratch-path
            let exe exen in
                scratch l2s-in src srcn exe exen b bn "" profile-build
                exe exen in-scratch
                code 0 assert= out "180000600\n" assert-str=
                "l2prof.out" scratch-path file_size 0 assert= 80 assert>
                exe exen " l2prof.out --hot hot.txt" str_cat l2prof
                "l2prof" ok
                out lines
                let sl in
                    sl 2 2 field "slow" assert-str=
                    sl 2 0 field 80 more-than? assert-true
                end
                "hot.txt" read-scratch split_ws "slow" strlist_contains? assert-true
                "l2prof.out" scratch-path unlink ignore
            end
            # --hot-words inlines the hot word
            scratch l2s-in src srcn cmd_arg "--no-cache -O1 --emit-asm -o -" args 300000 cmd_timeout run
            "--emit-asm" ok
            out "call w_slow" assert-contains
            scratch l2s-in src srcn cmd_arg "--no-cache -O1 --emit-asm -o - --hot-words" args
            "hot.txt" scratch-path cmd_arg 300000 cmd_timeout run
            "--emit-asm --hot-words" ok
            out "call w_slow" assert-not-contains
        end
    end
end

# (big is copied only into the hot loop with a profile, sum's loop is
# unrolled (one that would get vectors is not), and what never ran goes after
# the rest)
const GUIDED "import stdlib.sl
word big
    let a b in
        a b bxor 13 shl b + 7 * dup 11 shr bxor
        b a bxor 17 shl a + 5 * dup 13 shr bxor +
        a b + 3 * dup 5 shr bxor a 9 * + b 11 bxor + 21 * +
        dup 7 band 3 == if a + else b - end
        dup 31 band 9 == if b 3 * + else a 9 / + end
        dup 15 band 5 == if b 11 * + end
    end
end
word hot 0 swap for r@ 7 big + end end noinline
word cold 3 4 big 1 + end noinline
word sum
    0 0
    let a n i s in
        while i n < do a i + u8@ s 3 * + s! 1 i+! end
        s
    end
end noinline
word main
    4096 alloc dup 4096 1 memset
    let a in
        0 60000 for drop a 4093 sum end puti cr
        20000000 hot puti cr
        cold puti cr
    end
    0
end
"

# How many times the last run's assembly has CALLEE called in WORD's code.
[*, word:ptr, word_len:int, callee:ptr | callee_len:int] -> [* | n:int]
word calls
    let w wn c cn in
        out "\n" w wn str_cat ":" str_cat split
        let parts in
            parts strlist_len 2 assert=
            parts 1 strlist_get "\nw" split 0 strlist_get c cn count_of
        end
    end
end

test "--profile-use"
    "g.sl" GUIDED write-scratch
    let src srcn in
        "g" scratch-path "g2" scratch-path
        let a an b bn in
            scratch l2s-in src srcn a an "native" "-O3" profile-build
            a an in-scratch "the training run" ok
            out str_copy
            let want wantn in
                # (the profile of an -O3 build, with its lines: l2prof reads it)
                a an " l2prof.out" str_cat l2prof "l2prof" ok
                out "hot" assert-contains
                scratch l2s-in src srcn cmd_arg "--no-cache -O3 --emit-asm -o -" args 300000 cmd_timeout run
                "wr_hot" "call wr_big" calls 1 assert=
                scratch l2s-in src srcn cmd_arg "--no-cache -O3 --emit-asm -o - --profile-use l2prof.out" args 300000 cmd_timeout run
                "--profile-use" ok
                "wr_hot" "call wr_big" calls 0 assert=
                "wr_cold" "call wr_big" calls 1 assert=
                # (4 rounds and the loop itself)
                "wr_sum" "movzx" calls 5 assert=
                # (lines put above leave the profile good)
                "g.sl" "# a line\n# more\n" GUIDED str_cat write-scratch 2drop
                scratch l2s-in src srcn cmd_arg "--no-cache -O3 --profile-use l2prof.out -o" args b bn cmd_arg 300000 cmd_timeout run
                "--profile-use of the changed file" ok
                b bn in-scratch "the program" ok
                out want wantn assert-str=
                scratch l2s-in src srcn cmd_arg "--no-cache -O3 --emit-asm -o - --profile-use l2prof.out" args 300000 cmd_timeout run
                "wr_hot" "call wr_big" calls 0 assert=
            end
            scratch l2s-in src srcn cmd_arg "-O2 --profile-use l2prof.out -o g2" args run
            code 2 assert= err "[error] --profile-use needs -O3" assert-contains
            # (one of an -O2 build has no lines)
            scratch l2s-in src srcn a an "native" "-O2" profile-build
            a an in-scratch "the -O2 build" ok
            scratch l2s-in src srcn cmd_arg "-O3 --profile-use l2prof.out -o g2" args run
            code 1 assert=
            err "l2prof.out is no profile of a program built with -O3 --profile" assert-contains
            scratch l2s-in src srcn cmd_arg "-O3 --profile-use none.out -o g2" args run
            code 1 assert= err "[error] --profile-use: cannot read none.out" assert-contains
        end
    end
end

# (compile-time code that runs has a timer of its own: a profile went on without samples
# after the program's first eval)
test "a program that evals"
    "e.sl" "extern eval 2 0\n" PROGRAM str_cat "word main" "word early 1 end immediate compile-only\nword main\n    \"word now 1 drop end immediate now\" eval" replace write-scratch 2drop
    scratch l2s-in "e.sl --no-cache --profile -l" args "build/libl2.a" root-path cmd_arg "-o e" args 300000 cmd_timeout run
    "the build" ok
    "e" scratch-path in-scratch
    code 0 assert=
    "e l2prof.out --hot hot.txt" l2prof
    "l2prof" ok
    "l2prof.out" scratch-path file_size 0 assert= 800 assert>
    "hot.txt" read-scratch split_ws "slow" strlist_contains? assert-true
end

# (--profile's plugin takes nothing from the program: neither the stdlib
# it does not import nor a word of the same name)
test "--profile of a program without the stdlib, and beside a plugins/profile.sl of its own"
    "plugins" scratch-path mkdir_p ignore
    "plugins/profile.sl" "word plugin-init nosuchword end compile-only\n" write-scratch 2drop
    "own.sl" ":asm puts { mov rdi, 7 } ;\nword main puts 3 end\n" write-scratch 2drop
    scratch l2s-in "own.sl --no-cache --profile -o own" args run
    "the build" ok
    err "" assert-str=
    "own" scratch-path in-scratch
    code 3 assert=
    "l2prof.out" read-scratch nip 24 assert>=
end

test "l2prof names the missing file"
    # the program, or the profile ("/proc/self/exe" is the tool, a
    # program that is there)
    "nope" scratch-path l2prof
    code 2 assert= err "no program" assert-contains
    "/proc/self/exe " "none.out" scratch-path str_cat l2prof
    code 2 assert= err "no profile" assert-contains
end

test "l2 prof"
    "p.sl" PROGRAM write-scratch
    let src srcn in
        "l2" root-path cmd_new "prof" cmd_arg src srcn cmd_arg scratch cmd_cwd
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env 300000 cmd_timeout run
        "l2 prof" ok
        out "180000600" assert-contains
        out "slow" assert-contains
        "l2prof.out" scratch-path exists? assert-true
    end
end

# The collapsed stacks' count of _start;main;top;mid;leaf and the sum of
# all counts.
[*, addr:ptr | len:int] -> [*, whole:any | total:any]
word chain-counts
    lines
    let sl in
        0 0
        sl strlist_len for j in
            j sl swap strlist_get
            2dup " " last_index_of
            dup 0 < if drop 2drop else
                let a an i in
                    a i + 1 + an i - 1 - parse_int drop
                    a i "_start;main;top;mid;leaf" streq if
                        dup rot + swap rot + swap
                    else + end
                end
            end
        end
    end
end

@timeout 600000
test-each "call chains" ( "-O0" "nasm" ) ( "-O0" "native" ) ( "-O3" "nasm" ) ( "-O3" "native" )
    let lv lvn b bn in
        "c.sl" CHAINS write-scratch
        let src srcn in
            "c" lv lvn str_cat "_" str_cat b bn str_cat scratch-path
            let exe exen in
                compiler-path "the compiler under test" require
                compiler-path cmd_new scratch cmd_cwd src srcn exe exen b bn lv lvn profile-build
                exe exen in-scratch
                "the program" ok
                "l2prof.out" read-scratch
                24 assert>=
                # (an -O3 build's has its lines before the samples: format 3)
                dup @ lv lvn "-O3" streq if 1 56 shl - end magic assert=
                16 + @ 64 assert=
                exe exen " l2prof.out --callers leaf --callees top --tree --collapsed stacks.txt" str_cat l2prof
                "l2prof" ok
                out lines 0 strlist_get
                "([\\d.]+)% with their whole call chain" 0 regex_compile
                let fa fan re in
                    re fa fan regex_search assert-true
                    re 1 regex_group over - fa rot + swap
                    95 more-than? assert-true
                end
                out "callers of leaf" after lines
                dup 2 3 field "mid" assert-str=
                2 0 field 95 more-than? assert-true
                out "callees of top" after lines 2 3 field "mid" assert-str=
                "stacks.txt" read-scratch chain-counts
                let whole total in
                    whole 10 * total 9 * assert>
                end
                "l2prof.out" scratch-path unlink ignore
            end
        end
    end
end

# The code lines from LABEL to the next label not local to it, a line
# each as "CODE=DISTANCE", the distance the frame table gives it (None
# when it gives none).
[*, asm:ptr, asm_len:int, label:ptr | label_len:int] -> [*, addr:ptr | len:int]
word frame-states
    let a an l ln in
        a an lines
        strlist_new strlist_new
        "^\\s*dq (\\.\\.@l2pf_\\d+), (-?\\d+)$" 0 regex_compile
        let sl keys_ vals_ re in
            # the table: dq LABEL, DISTANCE
            sl strlist_len for j in
                j sl swap strlist_get
                let t tn in
                    re t tn regex_search if
                        keys_ re 1 regex_group over - swap t + swap strlist_push keys_!
                        vals_ re 2 regex_group over - swap t + swap strlist_push vals_!
                    end
                end
            end
            "" "None" 0
            let state staten inside in
                sl strlist_len for j in
                    j sl swap strlist_get
                    59 str_cut drop 2drop trim
                    let c cn in
                        cn 0 == if
                        elif c cn "..@l2pf_" starts_with? c cn ":" ends_with? and if
                            keys_ c cn 1 - strlist_index_of
                            dup 0 < if drop "None" else vals_ swap strlist_get end
                            staten! state!
                        # (-O3's lines' labels)
                        elif c cn "..@l2ln_" starts_with? if
                        elif c cn "^[A-Za-z_][\\w.]*:$" regex_matches? if
                            inside if break end
                            c cn l ln ":" str_cat streq inside!
                        elif inside if
                            c cn str_cat "=" str_cat state staten str_cat "\n" str_cat
                        end
                    end
                end
            end
        end
    end
end

# The distance of a line of frame-states: the text after its last "=".
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word state-of
    2dup "=" last_index_of 1 +
    let a n i in a i + n i - end
end

# Adds the path to the list when the file exists and the list does not
# hold it yet.
[*, sl:List(str), path:ptr | path_len:int] -> [* | sl:List(str)]
word add-built
    let sl p pn in
        sl
        p pn exists? sl p pn strlist_contains? not and if p pn strlist_push end
    end
end

test "the frame table of an :asm word"
    # The distances of an :asm word's lines, from selfhost/l2s and the
    # compiler under test.
    "f.sl" FRAMES write-scratch
    let src srcn in
        strlist_new
        "selfhost/l2s" root-path add-built compiler-path add-built
        let built in
            built strlist_len 0 == if "no compiler built" skip-test end
            built strlist_len for j in
                j built swap strlist_get
                let c cn in
                    "-O0" "-O3"
                    2 for
                        let lv lvn in
                            c cn cmd_new scratch cmd_cwd src srcn cmd_arg "--profile" cmd_arg
                            lv lvn cmd_arg "--emit-asm -o -" args 300000 cmd_timeout run
                            c cn " " str_cat lv lvn str_cat ok
                            out "w_frames" frame-states FRAMES_STATES assert-str=
                            out "_start" frame-states lines 0 strlist_get state-of "-2" assert-str=
                        end
                    end
                end
            end
        end
    end
end

# The source name l2prof gives the label, in brackets.
[*, symbol:ptr | symbol_len:int] -> [*, addr:ptr | len:int]
word word-name-of
    elf_word_name "[" 2swap str_cat "]" str_cat
end

test "l2prof's word names"
    "w_ir_address" word-name-of "[ir_address]" assert-str=
    "wr_vec_2droom" word-name-of "[vec-room]" assert-str=
    "w_x_2b_2b" word-name-of "[x++]" assert-str=
    "w__c3_a9t_c3_a9" word-name-of "[été]" assert-str=
    "__l2_prof_handler" word-name-of "[__l2_prof_handler]" assert-str=
    # (an incomplete or ill-formed character, and upper-case digits, stay
    # as they are)
    "w__c3x" word-name-of "[_c3x]" assert-str=
    "w__e0_80_80" word-name-of "[_e0_80_80]" assert-str=
    "w__2B" word-name-of "[_2B]" assert-str=
end

test "the two formats of l2prof.out"
    # l2prof.out without a header (an address a sample) and
    # with one (then each sample's chain), read with
    # any program's symbols (the tool's own).
    l2prof-cmd drop
    tools-dir "l2prof" path_join
    let exe exen in
        3 cells alloc
        let b in
            b 0 0x401000 cell! b 1 0x401010 cell! b 2 0x401000 cell!
            "old.out" b 3 cells write-scratch 2drop
        end
        exe exen " old.out --collapsed old.txt" str_cat l2prof
        "l2prof" ok
        out "3 samples (3 ms of CPU time)\n" starts_with? assert-true
        out "whole call chain" assert-not-contains
        "old.txt" read-scratch "[unknown];" starts_with? assert-true
        # (--time: a row of the heat map for each word, 3 ms in all)
        exe exen " old.out --time" str_cat l2prof
        "l2prof" ok
        out "when they ran, by CPU time" after " 100%" assert-contains
        out "when they ran, by CPU time" after "2 ms" assert-contains
        11 cells alloc
        let b in
            b 0 magic cell! b 1 0x401234 cell! b 2 64 cell!
            b 3 3 cell! b 4 0x401000 cell! b 5 0x401100 cell! b 6 0x401200 cell!
            # (UNKNOWN_FRAME in the high half)
            b 7 1 1 32 shl bor cell! b 8 0x401010 cell!
            # (cut short)
            b 9 5 cell! b 10 0x401000 cell!
            "new.out" b 11 cells write-scratch 2drop
        end
        exe exen " new.out --collapsed new.txt" str_cat l2prof
        "l2prof" ok
        out "2 samples (2 ms of CPU time); 50.0% with their whole call chain\n" starts_with? assert-true
        "new.txt" read-scratch lines
        let sl in
            sl strlist_len 2 assert=
            sl 0 strlist_get "[unknown];" starts_with? sl 1 strlist_get "[unknown];" starts_with? != assert-true
        end
    end
end

test "tests run in processes of their own are sampled too"
    "t.sl" "import test.sl
word slow let n in 0 n for i in i 7 % + end end end
noinline
test \"a\" 40000000 slow 0 assert> end
test \"b\" 40000000 slow 0 assert> end
" write-scratch
    let sa sn in
        "t_prof" scratch-path
        let ea en in
            scratch l2s-in sa sn ea en "native" "" profile-build
            ea en in-scratch "the tests" ok
            ea en " l2prof.out" str_cat l2prof "l2prof" ok
            out " slow " assert-contains
            out "__l2t_body_0" assert-contains
            out "__l2t_body_1" assert-contains
        end
    end
end
