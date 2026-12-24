# Coverage in the compiler under test (support.sl's compiler-path): a
# --coverage build records the source lines it reaches in l2cov.out (also
# when the program exits through a syscall); OUTPUT.covmap lists the
# points; a label's line counts when a jump reaches it; tools/l2cov.sl
# reports the lines not run and the words that never ran; `l2 cov` does it
# in one command.
#
#   selfhost/l2s tools/l2tests/test_coverage.sl -o build/l2tests/test_coverage
#   build/l2tests/test_coverage

import ./support.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

#cov-build [*, src, src_len, exe | exe_len] -> [*]
# Builds SRC with --coverage into EXE, in the scratch directory.
word cov-build
    let s sn e en in
        scratch l2s-in s sn cmd_arg "--no-cache --coverage -o" args e en cmd_arg
        300000 cmd_timeout run
        "the --coverage build" ok
    end
end

#in-scratch [*, prog | prog_len] -> [*]
# Runs the program in the scratch directory (60 seconds at most).
word in-scratch cmd_new scratch cmd_cwd 60000 cmd_timeout run end

#l2cov [*, exe | exe_len] -> [*]
# Runs the coverage tool (tools/l2cov.sl) on the program, in the scratch
# directory.
word l2cov
    let e en in
        l2cov-cmd e en cmd_arg 60000 cmd_timeout run
    end
end

#point-lines [*, exe, exe_len, src | src_len] -> [*, addr | len]
# The lines of SRC that have points in EXE.covmap, in order, each with
# whether one of its points ran (a nonzero byte at its index in
# l2cov.out): "4:1 5:1 7:0 ..." (a new string).
word point-lines
    let e en s sn in
        64 cells alloc dup 64 cells 255 memset
        e en ".covmap" str_cat file_read not if "no .covmap" fail-test end lines
        "l2cov.out" scratch-path file_read not if "no l2cov.out" fail-test end
        let seen sl c cn in
            sl strlist_len upto
                let i in
                    sl i strlist_get 9 split_char
                    let f in
                        f strlist_len 3 assert=
                        f 0 strlist_get s sn streq if
                            f 1 strlist_get parse_int drop
                            let line in
                                line 0 >= line 64 < and if
                                    i cn < if c i + c@ 0 != else 0 end
                                    seen line cells + @ 1 == or
                                    seen line cells + swap !
                                end
                            end
                        end
                    end
                end
            end
            ""
            64 upto
                seen over cells + @ dup 0 < if 2drop else
                    let line ran in
                        dup if " " str_cat end
                        line int>s str_cat ":" str_cat ran int>s str_cat
                    end
                end
            end
        end
    end
end

test "counts and the report"
    "c.sl" "import stdlib.sl
word unused 1 2 + end
word choose
    0 > if
        \"positive\" puts
    else
        \"not\" puts
    end
end
word main
    5 choose
    0
end
" write-scratch
    let src srcn in
        "c_" "l2s" str_cat scratch-path
        let exe exen in
            src srcn exe exen cov-build
            exe exen in-scratch
            code 0 assert= out "positive\n" assert-str=
            exe exen src srcn point-lines "4:1 5:1 6:1 7:0 8:1 11:1 12:1" assert-str=
            exe exen l2cov
            out "6/7 lines (85.7%)" assert-contains
            out "not run 7: \"not\" puts" assert-contains
            out "words that never ran: unused (2)" assert-contains
        end
    end
end

test "inlined words ran"
    # A word inlined into its callers ran when its code did (its points
    # are the caller's in the map).
    "i.sl" "import stdlib.sl\n#sq [* | n] -> [* | n2]\nword sq dup * end
inline word twice 2 * end\nword unused 1 drop end
word main\n    5 sq puti cr\n    3 twice puti cr\n    0\nend\n" write-scratch
    "i_" "l2s" str_cat scratch-path
    let exe exen in
        exe exen cov-build
        exe exen in-scratch
        out "25\n6\n" assert-str=
        exe exen l2cov
        out "words that never ran: unused (5)\n" assert-contains
    end
end

test "an exit by syscall, and l2 cov"
    "e.sl" "import stdlib.sl\nword main\n    \"before\" puts\n    3 exit\n    \"after\" puts\nend\n" write-scratch
    let src srcn in
        "l2" root-path cmd_new "cov" cmd_arg src srcn cmd_arg scratch cmd_cwd
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env 300000 cmd_timeout run
        out "before" assert-contains
        out "the program exited with 3" assert-contains
        out "2/3 lines" assert-contains
        out "not run 5: \"after\" puts" assert-contains
    end
end

#cov-build-at [*, src, src_len, exe, exe_len, opt | opt_len] -> [*]
# Builds SRC with --coverage and the optimization level OPT into EXE.
word cov-build-at
    let s sn e en o on in
        scratch l2s-in s sn cmd_arg o on cmd_arg "--no-cache --coverage -o" args e en cmd_arg
        300000 cmd_timeout run
        "the --coverage build" ok
    end
end

#cov-at [*, src, src_len, opt | opt_len] -> [*, points, points_len, out, out_len, report | report_len]
# SRC built with --coverage at OPT and run: its points' lines (as
# point-lines), its output and the report of l2cov.
word cov-at
    let s sn o on in
        "o" o on str_cat scratch-path
        let e en in
            s sn e en o on cov-build-at
            e en in-scratch
            code 0 assert=
            out
            e en s sn point-lines 2swap
            e en l2cov out
        end
    end
end

test "-O3: the points, the output and the report as -O2's"
    # The SSA form keeps each point where the plain build writes it: a
    # branch's, a loop's, a label's after it, an inline word's, a match's
    # tests' and its guard's.
    "o3.sl" "import stdlib.sl
inline word twice 2 * end
#classify [* | n] -> [* | k]
word classify
    dup 0 < if drop -1 ret end
    match
        [0] => 10
        [1..3] => 20
        [*] when 100 > => 30
        [_] => 40
    end
end
#total [* | n] -> [* | s]
word total
    0 swap
    for
        r@ 2 % 0 == if r@ + else 1 + end
    end
    1 +
end
#walk [* | n] -> [* | k]
word walk
    0 swap
    while dup 0 > do
        swap 1 + swap 2 /
    end
    drop 1 +
end
word main
    -5 classify puti cr
    0 classify puti cr
    2 classify puti cr
    500 classify puti cr
    50 classify puti cr
    10 total puti cr
    100 walk puti cr
    4 twice puti cr
    0
end
" write-scratch
    let src srcn in
        src srcn "-O2" cov-at
        let p2 p2n o2 o2n r2 r2n in
            src srcn "-O3" cov-at
            let p3 p3n o3 o3n r3 r3n in
                o3 o3n o2 o2n assert-str=
                p3 p3n p2 p2n assert-str=
                r3 r3n r2 r2n assert-str=
                o2 o2n "-1\n10\n20\n30\n40\n" assert-contains
            end
        end
    end
end

# (a random program made smaller: the default clause's record held what the
# block had before, taken for the clause's points; a memory fault)
test "-O3: matches in the clauses of others"
    "m.sl" "import except.sl
:asm clob1 { } ;
word mthrow
end
word f5
end
word f7 65536
  let v0 v1 v2 v3 in
    -4 -4387569967448368927 1 bor 9223372036854775807 band u% 65 rol if v1 u>= v0 dup 15 u< if v0 + else v3 bxor end < neg v0! rol v2! else -5 f5 2097152 dup drop u/ 3 u% v1! v2 8589934592 dup drop / -1000 u% v1! v2 -256 v0 -rot bxor - 3 127 shl min 16 % v3! end
    -2147483649 v1 u<= dec 7 band match [100] => v0 1 * 65 rol 7 band match [1] => v0 65535 % 288230376151711744 dup drop % 7 band match [1] => [100] => [2] => [_] => end end end
  end
end
word t7 try f7 end end
word main
  try t7 end
end
" write-scratch
    let src srcn in
        scratch l2s-in src srcn cmd_arg "--no-cache -O3 --coverage -o m" args 300000 cmd_timeout run
        "the -O3 --coverage build" ok
    end
end
