# The runtime checks, in the compiler under test (support.sl's compiler-path)
# and with the nasm and native backends: --crash-handler names the signal,
# the word and its callers; --stack-guard turns a stack overflow into a
# crash it can name; --check-dstack stops a word whose data stack lacks the
# inputs of its effect comment; --debug turns all three on; --stack-size
# sets the data stack.  A library keeps the data stack checks of its words;
# --coverage needs a program.  In a thread (threads.sl) the crash handler
# runs on the thread's alternate signal stack and reports the thread's
# stacks.
#
#   selfhost/l2s tools/l2tests/test_runtime_checks.sl -o build/l2tests/test_runtime_checks
#   build/l2tests/test_runtime_checks

import ./support.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

const SOURCE "import stdlib.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
#takes3 [*, a, b | c] -> [* | d]
word takes3 + + end noinline
word deep dup if dup 1 - deep + else end end noinline
word main
    argc 2 == if boom end
    argc 3 == if grow end
    argc 4 == if rgrow end
    argc 5 == if 1 takes3 end
    argc 6 == if 3000 deep end
    1 2 3 + puti cr 0
end
"

#build [*, name, name_len, flags | flags_len] -> [*, exe | exe_len]
# Compiles SOURCE (crash.sl in the scratch directory) to NAME there with
# --no-cache and the flags, in the root: the executable.
word build
    with n nn f fn in
        "crash.sl" SOURCE write-scratch
        with s sn in
            n @ nn @ scratch-path
            with e en in
                l2s s @ sn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg f @ fn @ args run
                "compiling with '" f @ fn @ str_cat "'" str_cat ok
                e @ en @
            end
        end
    end
end

#run-with [*, exe, exe_len, args | args_len] -> [*]
# Runs the program with the arguments (split at spaces), 30 seconds at
# most; rc, out and err give what it did.
word run-with
    2swap cmd_new -rot args 30000 cmd_timeout run
end

test-each "the checks" ( "nasm" "--debug" ) ( "native" "--stack-guard" )
    with b bn f fn in
        "checked" f @ fn @ " --crash-handler --check-dstack --backend " str_cat b @ bn @ str_cat build
        let e en in
            e en "" run-with
            rc 0 assert= out "5\n" assert-str= err "" assert-str=
            e en "a" run-with
            rc 136 assert=
            err "error: arithmetic error in word boom" assert-contains
            err "called from main" assert-contains
            e en "a b" run-with
            rc 139 assert=
            err "segmentation fault (data stack overflow) in word grow" assert-contains
            e en "a b c" run-with
            rc 139 assert=
            err "(return stack overflow or data stack underflow) in word rgrow" assert-contains
            e en "a b c d" run-with
            rc 134 assert= err "error: data stack underflow in word: takes3\n" assert-str=
        end
    end
end

# -O3's SSA form writes the checks too (with --check-rstack's), with the
# reports of -O2's.
test "-O3: the checks as -O2's"
    "o2" "-O2 --crash-handler --check-dstack --check-rstack --stack-guard" build
    "o3" "-O3 --crash-handler --check-dstack --check-rstack --stack-guard" build
    let e2 e2n e3 e3n in
        e3 e3n "" run-with
        rc 0 assert= out "5\n" assert-str= err "" assert-str=
        e3 e3n "a" run-with
        rc 136 assert=
        err "error: arithmetic error in word boom\n  called from main\n  called from _start\n" assert-contains
        # (stderr: the depth of the data stack is -O3's)
        e3 e3n "a b c" run-with rc int>s err str_cat
        e2 e2n "a b c" run-with rc int>s err str_cat assert-str=
        e3 e3n "a b c d" run-with rc int>s err str_cat
        e2 e2n "a b c d" run-with rc int>s err str_cat assert-str=
        err "error: data stack underflow in word: takes3\n" assert-str=
    end
end

test "--crash-handler alone guards the stacks"
    # (its tables sat below the data stack, which an unguarded overflow
    # wrote over: the report was garbage)
    "plain" "--crash-handler" build
    let e en in
        e en "a b" run-with
        rc 139 assert=
        err "error: segmentation fault (data stack overflow) in word grow\n  called from grow\n" assert-contains
        e en "a b c" run-with
        rc 139 assert=
        err "(return stack overflow or data stack underflow) in word rgrow" assert-contains
    end
end

test "--stack-size"
    "small" "--stack-guard --crash-handler --stack-size 16384" build "a b c d e" run-with
    err "data stack overflow" assert-contains
    "big" "--stack-size 1048576" build "a b c d e" run-with
    rc 0 assert=
    l2s "crash.sl" scratch-path cmd_arg "--no-artifact --stack-size 100" args run
    code 0 assert!=
    err "multiple of 16" assert-contains
end

test "in a thread"
    "t.sl" "import stdlib.sl
import threads.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
word ngrow ngrow 0 end noinline
word worker
    dup 1 == if boom end
    dup 2 == if grow end
    dup 3 == if rgrow end
    dup 4 == if ngrow end
end
word main argc 1 - &worker swap thread_spawn thread_join drop 0 end
" write-scratch
    let s sn in
        "t" scratch-path
        let e en in
            l2s s sn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache --crash-handler --stack-guard" args run
            "compiling t.sl" ok
            e en "a" run-with
            rc 136 assert=
            err "error: arithmetic error in word boom\n  called from worker\n" assert-contains
            err "error:" count_of 1 assert=
            e en "a b" run-with
            rc 139 assert=
            err "(data stack overflow) in word grow" assert-contains
            # (the thread's 64 KiB, less the 64 bytes threads.sl keeps free
            # above its top: optimized code may read a cell or two above an
            # empty stack)
            err "data stack: 8184 cells" assert-contains
            e en "a b c" run-with
            rc 139 assert=
            err "(return stack overflow or data stack underflow) in word rgrow" assert-contains
            e en "a b c d" run-with
            rc 139 assert=
            err "error: segmentation fault in word ngrow" assert-contains
        end
    end
end

test-each "a library" ( "shared" ) ( "static" ) ( "obj" )
    with a an in
        "lib.sl" "import stdlib.sl\n#add3 [*, a, b | c] -> [* | d]\nword add3 + + end\n" write-scratch
        with s sn in
            "--check-dstack" "--debug"
            2 for
                with f fn in
                    l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
                    "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache" cmd_arg f @ fn @ cmd_arg run
                    f @ fn @ ok
                end
            end
            l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
            "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache --coverage" args run
            code 0 assert!=
            err "--coverage requires --artifact exe" assert-contains
            a @ an @ "shared" streq if
                l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
                "--check-dstack --no-cache --emit-asm -o" args "out.asm" scratch-path cmd_arg run
                "--emit-asm" ok
                "out.asm" read-scratch "__l2_dstack_fail:" assert-contains
            end
        end
    end
end
