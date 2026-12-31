# Coverage in the compiler under test (support.sl's compiler-path): a
# --coverage build records the source lines it reaches in l2cov.out (also
# when the program exits through a syscall); OUTPUT.covmap lists the
# points; a label's line counts when a jump reaches it; tools/cov/main.sl
# reports the lines not run and the words that never ran; `l2 cov` does it
# in one command.
#
#   selfhost/l2s tools/l2tests/test_coverage.sl -o build/l2tests/test_coverage
#   build/l2tests/test_coverage

import ./support.sl
import lang/short_circuit.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

# Builds SRC with --coverage into EXE, in the scratch directory.
[*, src:ptr, src_len:int, exe:ptr | exe_len:int] -> [*]
word cov-build
    let s sn e en in
        scratch l2s-in s sn cmd_arg "--no-cache --coverage -o" args e en cmd_arg
        300000 cmd_timeout run
        "the --coverage build" ok
    end
end

# Runs the program in the scratch directory (60 seconds at most).
[*, prog:ptr | prog_len:int] -> [*]
word in-scratch cmd_new scratch cmd_cwd 60000 cmd_timeout run end

# Runs the coverage tool (tools/cov/main.sl) on the program, in the scratch
# directory.
[*, exe:ptr | exe_len:int] -> [*]
word l2cov
    let e en in
        l2cov-cmd e en cmd_arg 60000 cmd_timeout run
    end
end

# The lines of SRC that have points in EXE.covmap, in order, each with
# whether one of its points ran (a nonzero byte at its index in
# l2cov.out): "4:1 5:1 7:0 ..." (a new string).
[*, exe:ptr, exe_len:int, src:ptr | src_len:int] -> [*, addr:ptr | len:int]
word point-lines
    let e en s sn in
        64 cells alloc dup 64 cells 255 memset
        e en ".covmap" str_cat file_read not if "no .covmap" fail-test end lines
        "l2cov.out" scratch-path file_read not if "no l2cov.out" fail-test end
        let seen sl c cn in
            sl strlist_len for i in
                sl i strlist_get 9 split_char
                let f in
                    f strlist_len 3 assert=
                    f 0 strlist_get s sn streq if
                        f 1 strlist_get parse_int drop
                        let line in
                            line 0 >= line 64 < and if
                                i cn < and-if c i + u8@ 0 != end
                                seen line cells + @ 1 == or
                                seen line cells + swap !
                            end
                        end
                    end
                end
            end
            ""
            64 for j in
                j seen over cells + @ dup 0 < if 2drop else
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
            # the same lines for other programs
            l2cov-cmd exe exen cmd_arg "--lcov" cmd_arg "c.info" cmd_arg scratch cmd_cwd 60000 cmd_timeout run
            code 0 assert= out "6/7 lines (85.7%)" assert-contains
            "c.info" scratch-path file_read not if "no c.info" fail-test end
            "SF:" src srcn str_cat "\nDA:4,1\nDA:5,1\nDA:6,1\nDA:7,0\nDA:8,1\nDA:11,1\nDA:12,1\nLF:7\nLH:6\nend_of_record\n" str_cat assert-str=
            l2cov-cmd exe exen cmd_arg "--lcov" cmd_arg "no/such/c.info" cmd_arg scratch cmd_cwd 60000 cmd_timeout run
            code 1 assert= err "cannot write no/such/c.info" assert-contains
        end
    end
end

test "inlined words ran"
    # A word inlined into its callers ran when its code did (its points
    # are the caller's in the map).
    "i.sl" "import stdlib.sl
[* | n:int] -> [* | n2:any]
word sq dup * end
inline word twice 2 * end
word unused 1 drop end
word main
    5 sq puti cr
    3 twice puti cr
    0
end
" write-scratch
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
        "l2" root-path cmd_new "cov" cmd_arg "--lcov" cmd_arg "e.info" cmd_arg src srcn cmd_arg scratch cmd_cwd
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env 300000 cmd_timeout run
        out "before" assert-contains
        out "the program exited with 3" assert-contains
        out "2/3 lines" assert-contains
        out "not run 5: \"after\" puts" assert-contains
        "e.info" scratch-path file_read not if "no e.info" fail-test end "DA:5,0\nLF:3\nLH:2\n" assert-contains
    end
end

# Builds SRC with --coverage and the optimization level OPT into EXE.
[*, src:ptr, src_len:int, exe:ptr, exe_len:int, opt:ptr | opt_len:int] -> [*]
word cov-build-at
    let s sn e en o on in
        scratch l2s-in s sn cmd_arg o on cmd_arg "--no-cache --coverage -o" args e en cmd_arg
        300000 cmd_timeout run
        "the --coverage build" ok
    end
end

# SRC built with --coverage at OPT and run: its points' lines (as
# point-lines), its output and the report of l2cov.
[*, src:ptr, src_len:int, opt:ptr | opt_len:int] -> [*, points:ptr, points_len:int, out:ptr, out_len:int, report:ptr | report_len:int]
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
[* | n:int] -> [* | k:any]
word classify
    dup 0 < if drop -1 ret end
    match
        [0] => 10
        [1..3] => 20
        [*] when 100 > => 30
        [_] => 40
    end
end
[* | n:int] -> [* | s:any]
word total
    0 swap
    for
        r@ 2 % 0 == if r@ + else 1 + end
    end
    1 +
end
[* | n:int] -> [* | k:any]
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

test "a program without the stdlib, with a word of a name the stdlib has"
    "own.sl" ":asm puts { mov rdi, 7 } ;\nword main puts 3 end\n" write-scratch 2drop
    scratch l2s-in "own.sl --no-cache --coverage -o new/own" args run
    "the build" ok
    err "" assert-str=
    "new/own" scratch-path in-scratch
    code 3 assert=
    "new/own.covmap" read-scratch "\t2\tmain\n" assert-contains
    "l2cov.out" read-scratch nip 4096 assert=
end

# (the reference's example)
test-each "a plugin's points: how often each line runs" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "-O2 --backend nasm" )
    let o on in
        "lines.sl" "[*] -> [*]
:asm start {
  lea rdi, [rel .path]
  mov esi, 578                      ; O_RDWR | O_CREAT | O_TRUNC
  mov edx, 420
  mov eax, 2
  syscall
  mov r8, rax
  mov rdi, rax
  mov esi, __l2_points_size
  mov eax, 77                       ; ftruncate
  syscall
  lea rdi, [rel __l2_points]
  mov esi, __l2_points_size
  mov edx, 3
  mov r10d, 17                      ; MAP_SHARED | MAP_FIXED
  xor r9d, r9d
  mov eax, 9
  syscall
  ret
.path: db \"lines.out\", 0
}
;
word names
  event-payload \"artifact\" map-get if
    \".lines\" string-append ct-program-points ct-file-write drop
  else drop end
end compile-only
word plugin-init
  \"pushfq\\ninc qword [rel __l2_points + % * 8]\\npopfq\" 8 ct-program-point-code
  \"start\" ct-program-at-start
  \"program.emitted\" \"names\" nil ct-event-subscribe drop
end compile-only
" write-scratch 2drop
        "loop.sl" "import stdlib.sl
word main
    0
    50 for
        3 +
    end
    puti cr
    0
end
" write-scratch 2drop
        scratch l2s-in "loop.sl --no-cache -p ./lines.sl -o loop" args o on args run
        "the build" ok
        "loop" scratch-path in-scratch
        code 0 assert=
        out "150\n" assert-str=
        "loop.lines" read-scratch lines "lines.out" read-scratch
        let names c cn in
            0
            names strlist_len for j in
                j let seen i in
                    names i strlist_get "loop.sl\t5\tmain" contains? if c i cells + @ 50 assert= 1 seen+! end
                    names i strlist_get "loop.sl\t7\tmain" contains? if c i cells + @ 1 assert= 1 seen+! end
                    seen
                end
            end
            2 assert=
        end
    end
end

# A line with several branches: with ct-program-point-blocks each block is a
# point, at every level, and the ones that ran are counted.
test-each "ct-program-point-blocks" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--check-dstack" )
    let f fn in
        "blocks.sl" "import stdlib.sl
import plugins/coverage.sl
word plugin-init
    \"mov byte [rel __l2_points + %], 1\" 1 ct-program-point-code
    ct-program-point-blocks
    \"_begin\" ct-program-at-start
    \"program.emitted\" \"_map\" nil ct-event-subscribe drop
end
compile-only
" write-scratch 2drop
        "b.sl" "import stdlib.sl
[* | n:int] -> [* | k:int]
word kind dup 0 < if drop 1 elif dup 10 < if drop 2 elif 100 < if 3 else 4 end end noinline
word main
    argc 1 - kind puti cr
    0
end
" write-scratch 2drop
        0 let plain in
            scratch l2s-in "b.sl --no-cache --coverage -o b" args f fn args run
            "the --coverage build" ok
            "b.covmap" read-scratch "\tkind\n" count_of plain!
            scratch l2s-in "b.sl --no-cache -p ./blocks.sl -o b" args f fn args run
            "the build" ok
            plain 1 >= assert-true
            "b.covmap" read-scratch "\tkind\n" count_of plain 3 + > assert-true
            "b" scratch-path in-scratch out "2\n" assert-str=
        end
    end
end

test "ct-program-point-code: errors"
    "two.sl" "word plugin-init \"nop\" 0 ct-program-point-code end compile-only\n" write-scratch 2drop
    "p.sl" "import stdlib.sl\nword s \"nop\" 0 ct-program-point-code end compile-only\ncompile-time s\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -o p" args run
    code 1 assert=
    err "ct-program-point-code: the program is being read" assert-contains
    "p.sl" "word main 0 end\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache --coverage -p ./two.sl -o p" args run
    code 1 assert=
    err "ct-program-point-code: the points have code already" assert-contains
    "two.sl" "word plugin-init \"nop\" 5000 ct-program-point-code end compile-only\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -p ./two.sl -o p" args run
    code 1 assert=
    err "ct-program-point-code: the room of a point is 0 to 4096 bytes" assert-contains
    "two.sl" "word h drop ct-program-points drop end compile-only\nword plugin-init \"program.emitted\" \"h\" nil ct-event-subscribe drop end compile-only\n" write-scratch 2drop
    scratch l2s-in "p.sl --no-cache -p ./two.sl -o p" args run
    code 1 assert=
    err "ct-program-points: the points are known in" assert-contains
end
