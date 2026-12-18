# The runtime profiler and profile-guided inlining in the compiler under
# test (support.sl's l2c-path): --profile builds sample where they run into
# l2prof.out (also with the own assembler), tools/l2prof.py attributes the
# samples to words and writes the hot ones (--hot), --hot-words inlines
# them, and `l2 prof` does it in one command.  l2c's and l2s's builds also
# record the words each sample was called from (walked with the frame table
# they emit), which l2prof.py reports as callers, callees, chains, a call
# tree and collapsed stacks; the frame table of an :asm word is the same
# from build/l2c and selfhost/l2s.  l2prof.py's word names and its reading
# of both formats of l2prof.out are checked through its functions (run by
# Python).
#
#   build/l2c tools/l2tests/test_profiler.sl -o build/l2tests/test_profiler
#   build/l2tests/test_profiler

import ./support.sl
import float.sl
import regex.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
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

#magic [*] -> [* | n]
# l2prof.py's MAGIC: the bytes "L2PROF\0\2" as a little-endian cell.
word magic
    8 alloc dup "L2PROF" memcpy 2drop
    dup 6 + 0 c! dup 7 + 2 c! @
end

#field [*, sl, i | j] -> [*, addr | len]
# The j-th word (split at white space) of line i of the list ("" when
# there is no such line or word).
word field
    with sl i j in
        i @ sl @ strlist_len >= if "" ret end
        sl @ i @ strlist_get split_ws
        dup strlist_len j @ <= if drop "" ret end
        j @ strlist_get
    end
end

#more-than? [*, addr, len | n] -> [* | flag]
# Whether the decimal number in the text is more than n (0 when it is not
# a number).
word more-than?
    with a an n in
        a @ an @ str>float not if drop 0 ret end
        n @ int>float f>
    end
end

#after [*, addr, len, sub | sub_len] -> [*, addr | len]
# The text after the first SUB in it (the test fails when it has none).
word after
    with a an s sn in
        a @ an @ s @ sn @ index_of
        dup 0 < if drop "no '" s @ sn @ str_cat "' in:\n" str_cat a @ an @ str_cat fail-test 0 end
        sn @ + a @ over + an @ rot -
    end
end

#l2prof [*, args | args_len] -> [*]
# Runs tools/l2prof.py with the arguments (split at spaces) in the scratch
# directory.
word l2prof
    with a an in
        scratch python-in "tools/l2prof.py" root-path cmd_arg a @ an @ args 300000 cmd_timeout run
    end
end

#in-scratch [*, prog | prog_len] -> [*]
# Runs the program in the scratch directory (300 seconds at most).
word in-scratch cmd_new scratch cmd_cwd 300000 cmd_timeout run end

#profile-build [*, compiler, src, src_len, exe, exe_len, backend, backend_len, flags | flags_len] -> [*]
# Builds SRC into EXE with --no-cache --profile and the flags, in the
# scratch directory, by the command (L2_BACKEND=BACKEND).
word profile-build
    with c s sn e en b bn f fn in
        c @ "L2_BACKEND" b @ bn @ cmd_env
        s @ sn @ cmd_arg "--no-cache --profile" args f @ fn @ args "-o" cmd_arg e @ en @ cmd_arg
        300000 cmd_timeout run
        "the --profile build" ok
    end
end

test-each "profile and hot words" ( "nasm" ) ( "native" )
    with b bn in
        "p.sl" PROGRAM write-scratch
        with src srcn in
            "p_" target-name str_cat "_" str_cat b @ bn @ str_cat scratch-path
            with exe exen in
                scratch l2c-in src @ srcn @ exe @ exen @ b @ bn @ "" profile-build
                exe @ exen @ in-scratch
                code 0 assert= out "180000600\n" assert-str=
                "l2prof.out" scratch-path file_size 80 assert>
                exe @ exen @ " l2prof.out --hot hot.txt" str_cat l2prof
                "l2prof.py" ok
                out lines
                with sl in
                    sl @ 2 2 field "slow" assert-str=
                    sl @ 2 0 field 80 more-than? assert-true
                end
                "hot.txt" read-scratch split_ws "slow" strlist_has? assert-true
                "l2prof.out" scratch-path unlink drop
            end
            # --hot-words inlines the hot word
            scratch l2c-in src @ srcn @ cmd_arg "--no-cache --emit-asm -o -" args 300000 cmd_timeout run
            "--emit-asm" ok
            out "call w_slow" assert-contains
            scratch l2c-in src @ srcn @ cmd_arg "--no-cache --emit-asm -o - --hot-words" args
            "hot.txt" scratch-path cmd_arg 300000 cmd_timeout run
            "--emit-asm --hot-words" ok
            out "call w_slow" assert-not-contains
        end
    end
end

test "l2prof.py names the missing file"
    # (no traceback): the program, or the profile ("/proc/self/exe" is
    # the Python interpreter, a program that is there)
    "nope" scratch-path l2prof
    code 2 assert= err "no program" assert-contains err "Traceback" assert-not-contains
    "/proc/self/exe " "none.out" scratch-path str_cat l2prof
    code 2 assert= err "no profile" assert-contains err "Traceback" assert-not-contains
end

test "l2 prof"
    "p.sl" PROGRAM write-scratch
    with src srcn in
        "l2" root-path cmd_new "prof" cmd_arg src @ srcn @ cmd_arg scratch cmd_cwd
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env 300000 cmd_timeout run
        "l2 prof" ok
        out "180000600" assert-contains
        out "slow" assert-contains
        "l2prof.out" scratch-path exists? assert-true
    end
end

#chain-counts [*, addr | len] -> [*, whole | total]
# The collapsed stacks' count of _start;main;top;mid;leaf and the sum of
# all counts.
word chain-counts
    lines
    with sl in
        0 0
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup " " last_index_of
            dup 0 < if drop 2drop else
                with a an i in
                    a @ i @ + 1 + an @ i @ - 1 - parse_int drop
                    a @ i @ "_start;main;top;mid;leaf" streq if
                        dup rot + swap rot + swap
                    else + end
                end
            end
        end
    end
end

@timeout 600000
test-each "call chains" ( "-O0" "nasm" ) ( "-O0" "native" ) ( "-O3" "nasm" ) ( "-O3" "native" )
    with lv lvn b bn in
        "c.sl" CHAINS write-scratch
        with src srcn in
            "c" lv @ lvn @ str_cat "_" str_cat b @ bn @ str_cat scratch-path
            with exe exen in
                l2c-path "the compiler under test" require
                l2c-path cmd_new scratch cmd_cwd src @ srcn @ exe @ exen @ b @ bn @ lv @ lvn @ profile-build
                exe @ exen @ in-scratch
                "the program" ok
                "l2prof.out" read-scratch
                24 assert>=
                dup @ magic assert=
                16 + @ 64 assert=
                exe @ exen @ " l2prof.out --callers leaf --callees top --tree --collapsed stacks.txt" str_cat l2prof
                "l2prof.py" ok
                out lines 0 strlist_get
                "([\\d.]+)% with their whole call chain" 0 regex_compile
                with fa fan re in
                    re @ fa @ fan @ regex_search assert-true
                    re @ 1 regex_group over - fa @ rot + swap
                    95 more-than? assert-true
                end
                out "callers of leaf" after lines
                dup 2 3 field "mid" assert-str=
                2 0 field 95 more-than? assert-true
                out "callees of top" after lines 2 3 field "mid" assert-str=
                "stacks.txt" read-scratch chain-counts
                with whole total in
                    whole @ 10 * total @ 9 * assert>
                end
                "l2prof.out" scratch-path unlink drop
            end
        end
    end
end

#frame-states [*, asm, asm_len, label | label_len] -> [*, addr | len]
# The code lines from LABEL to the next label not local to it, a line
# each as "CODE=DISTANCE", the distance the frame table gives it (None
# when it gives none).
word frame-states
    with a an l ln in
        a @ an @ lines
        strlist_new strlist_new
        "^\\s*dq (\\.\\.@l2pf_\\d+), (-?\\d+)$" 0 regex_compile
        with sl keys vals re in
            # the table: dq LABEL, DISTANCE
            sl @ strlist_len upto
                sl @ swap strlist_get
                with t tn in
                    re @ t @ tn @ regex_search if
                        keys @ re @ 1 regex_group over - swap t @ + swap strlist_push keys swap !
                        vals @ re @ 2 regex_group over - swap t @ + swap strlist_push vals swap !
                    end
                end
            end
            "" "None" 0
            with state staten inside in
                sl @ strlist_len upto
                    sl @ swap strlist_get
                    59 str_cut drop 2drop trim
                    with c cn in
                        cn @ 0 == if
                        else c @ cn @ "..@l2pf_" starts_with? c @ cn @ ":" ends_with? and if
                            keys @ c @ cn @ 1 - strlist_index_of
                            dup 0 < if drop "None" else vals @ swap strlist_get end
                            staten swap ! state swap !
                        else c @ cn @ "^[A-Za-z_][\\w.]*:$" regex_matches? if
                            inside @ if break end
                            c @ cn @ l @ ln @ ":" str_cat streq inside swap !
                        else inside @ if
                            c @ cn @ str_cat "=" str_cat state @ staten @ str_cat "\n" str_cat
                        end end end end
                    end
                end
            end
        end
    end
end

#state-of [*, addr | len] -> [*, addr | len]
# The distance of a line of frame-states: the text after its last "=".
word state-of
    2dup "=" last_index_of 1 +
    with a n i in a @ i @ + n @ i @ - end
end

#add-built [*, sl, path | path_len] -> [* | sl]
# Adds the path to the list when the file exists and the list does not
# hold it yet.
word add-built
    with sl p pn in
        sl @
        p @ pn @ exists? sl @ p @ pn @ strlist_has? not and if p @ pn @ strlist_push end
    end
end

test "the frame table of an :asm word"
    # The distances of an :asm word's lines, the same from build/l2c and
    # selfhost/l2s (their frame tables are made the same way).
    "f.sl" FRAMES write-scratch
    with src srcn in
        strlist_new
        "build/l2c" root-path add-built "selfhost/l2s" root-path add-built l2c-path add-built
        with built in
            built @ strlist_len 0 == if "no compiler built" skip-test end
            built @ strlist_len upto
                built @ swap strlist_get
                with c cn in
                    "-O0" "-O3"
                    2 for
                        with lv lvn in
                            c @ cn @ cmd_new scratch cmd_cwd src @ srcn @ cmd_arg "--profile" cmd_arg
                            lv @ lvn @ cmd_arg "--emit-asm -o -" args 300000 cmd_timeout run
                            c @ cn @ " " str_cat lv @ lvn @ str_cat ok
                            out "w_frames" frame-states FRAMES_STATES assert-str=
                            out "_start" frame-states lines 0 strlist_get state-of "-2" assert-str=
                        end
                    end
                end
            end
        end
    end
end

#py-l2prof [*, code | code_len] -> [*, addr | len]
# What the Python code prints, run with tools/l2prof.py imported as
# l2prof (in the scratch directory, with sys.argv[1] the scratch
# directory).
word py-l2prof
    with c cn in
        scratch python-in "-c" cmd_arg
        "import sys; sys.path.insert(0, '" "tools" root-path str_cat "'); import l2prof\n" str_cat
        c @ cn @ str_cat cmd_arg
        scratch cmd_arg run
        "python" ok
        out
    end
end

test "l2prof.py's word names"
    "for s in ('w_ir_address', 'wr_vec_2droom', 'w_x_2b_2b', 'w__c3_a9t_c3_a9', '__l2_prof_handler'):
    print(ascii(l2prof.word_name(s)))
" py-l2prof
    "'ir_address'\n'vec-room'\n'x++'\n'\\xe9t\\xe9'\n'__l2_prof_handler'\n" assert-str=
end

test "the two formats of l2prof.out"
    # l2prof.out of the Python compiler's builds (an address a sample) and
    # of l2c's and l2s's (a header, then each sample's chain).
    3 cells alloc
    with b in
        b @ 0 0x401000 cell! b @ 1 0x401010 cell! b @ 2 0x401000 cell!
        "old.out" b @ 3 cells write-scratch 2drop
    end
    11 cells alloc
    with b in
        b @ 0 magic cell! b @ 1 0x401234 cell! b @ 2 64 cell!
        b @ 3 3 cell! b @ 4 0x401000 cell! b @ 5 0x401100 cell! b @ 6 0x401200 cell!
        # (UNKNOWN_FRAME in the high half)
        b @ 7 1 1 32 shl bor cell! b @ 8 0x401010 cell!
        # (cut short)
        b @ 9 5 cell! b @ 10 0x401000 cell!
        "new.out" b @ 11 cells write-scratch 2drop
    end
    "import os
d = sys.argv[1]
p = l2prof.read_profile(os.path.join(d, 'old.out'))
print(p.chains == [(0x401000,), (0x401010,), (0x401000,)], p.walked is False)
p = l2prof.read_profile(os.path.join(d, 'new.out'))
print(p.base == 0x401234, p.walked is True)
print(p.chains == [(0x401000, 0x401100, 0x401200), (0x401010,)])
print(p.ends == [l2prof.COMPLETE, l2prof.UNKNOWN_FRAME])
print(l2prof.MAGIC)
" py-l2prof
    "True True\nTrue True\nTrue\nTrue\n" magic int>s str_cat "\n" str_cat assert-str=
end
