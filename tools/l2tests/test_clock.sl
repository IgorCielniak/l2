# core.sl's clock_read, on which time and time.sl's words are: that a
# program finds the kernel's vDSO however it was built, and needs no system
# call then (it runs under a seccomp filter that ends a program at one);
# compile-time code; the promises of never.sl; the profile.  (What it reads:
# tests/general/clock_test.sl.)
#
#   tools/l2tests/run.sh tools/l2tests/test_clock.sl

import ./support.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

# The program compiled with the flags (split at spaces), without -o.
[*, text:ptr, text_len:int, flags:ptr | flags_len:int] -> [*]
word built
    let t tn f fn in
        "p.sl" t tn write-scratch
        let p pn in
            scratch compiler-path _sup_command p pn cmd_arg "--no-cache" cmd_arg f fn args
            target-env 120000 cmd_timeout run
        end
    end
end

# (PR_SET_SECCOMP, SECCOMP_MODE_STRICT: read, write and exit only)
const STRICT "import stdlib.sl
import time.sl
word main
    EXTRA
    monotonic_ns time realtime_ns 1000000000 / - abs 1 <= swap monotonic_ns <= and
    tls 49456 + @ 1 > and puti cr
    0
end
"

test-each "no system call" ( "-O0" ) ( "-O3" ) ( "--debug" ) ( "--pie" ) ( "--check-memory" ) ( "--check-threads" )
    " -o p" str_cat
    let f fn in
        STRICT "EXTRA" "22 1 0 0 0 syscall.prctl drop" replace f fn built
        "the compiler" ok
        "p" scratch-path cmd_new 60000 cmd_timeout run
        out "1\n" assert-str=
        code 0 assert=
    end
end

test "started by the C library"
    STRICT "EXTRA" "" replace "--libc -o p" built
    "the compiler" ok
    "p" scratch-path cmd_new 60000 cmd_timeout run
    out "1\n" assert-str=
    code 0 assert=
end

test-each "compile-time code" ( "--script" ) ( "--ct-run-main --no-artifact" )
    let f fn in
        "import stdlib.sl\nimport time.sl\nword main monotonic_ns monotonic_ns <= puti time 1700000000 > puti cr 0 end\n" f fn built
        "the compiler" ok
        out+err "11\n" assert-contains
    end
end

test "promises: a clock takes no memory, but may be a system call"
    "import stdlib.sl\nimport time.sl\nimport lang/never.sl\nword tick monotonic_ns end no-alloc\nword main tick drop 0 end\n" "--check" built
    "no-alloc" ok
    "import stdlib.sl\nimport time.sl\nimport lang/never.sl\nword tick monotonic_ns end never syscall\nword main tick drop 0 end\n" "--check" built
    code 1 assert=
    out+err "tick -> monotonic_ns -> clock_read -> syscall" assert-contains
end

test "the profile: the kernel's code under a name of its own"
    "import stdlib.sl\nimport time.sl\nword main 3000000 for monotonic_ns drop end 0 end\n" "--profile -o p" built
    "the compiler" ok
    scratch "p" scratch-path _sup_command 60000 cmd_timeout run
    "the program" ok
    l2prof-cmd "p --hot hot.txt" args 60000 cmd_timeout run
    "l2prof" ok
    out "[outside]" assert-contains
    "hot.txt" read-scratch "[" assert-not-contains
end
