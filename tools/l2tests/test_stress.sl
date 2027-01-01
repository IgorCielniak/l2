# `l2 test --stress` (tools/l2stress.sl): tests that pass always, sometimes
# and never; `l2 test --order`: tests in other orders of their threads.  Run it with tools/l2tests/run.sh.

import ./tools_support.sl

# `l2 ARGS` in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2-here
    let a an in
        "l2" root-path cmd_new a an args "." scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
        run
    end
end

# (fails when it may use one CPU only: half of the runs)
test "tests that pass sometimes, always and never"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "tests" scratch-path mkdir_p ignore
    "tests/a_one.sl" "import stdlib.sl\nimport threads.sl\nword main cpu_count 1 == if \"one CPU\" puts 5 else 0 end end\n" write-scratch 2drop
    "tests/b_good.sl" "import stdlib.sl\nword main 7 putiln 0 end\n" write-scratch 2drop
    "tests/b_good.expected" "7\n" write-scratch 2drop
    "tests/c_bad.sl" "import stdlib.sl\nword main \"no luck\" eputs 3 end\n" write-scratch 2drop
    "tests/d_out.sl" "import stdlib.sl\nword main \"x\" puts \"y\" puts 0 end\n" write-scratch 2drop
    "tests/d_out.expected" "x\nz\n" write-scratch 2drop
    "tests/e_sig.sl" "import stdlib.sl\nword main 0 as ptr u8@ drop 0 end\n" write-scratch 2drop
    "tests/f_no.sl" "import stdlib.sl\nword main nothing-of-that-name end\n" write-scratch 2drop
    "test --stress --runs 8" l2-here
    code 1 assert=
    out "FAIL tests/f_no.sl (does not compile)" assert-contains
    out "PASS tests/b_good.sl (8 runs)\n" assert-contains
    out "FAIL tests/c_bad.sl: every run failed; run 1, on all CPUs: exit code 3\n  its stderr:\n    no luck\n" assert-contains
    out "FAIL tests/d_out.sl: every run failed; run 1, on all CPUs: its output differs\n  line 2: expected z, got y\n" assert-contains
    out "FAIL tests/e_sig.sl: every run failed; run 1, on all CPUs: ended by SIGSEGV\n" assert-contains
    cpu_count 1 > if
        out "SOMETIMES tests/a_one.sl: 4 of 8 runs failed; run 3, on one CPU: exit code 5\n  its output:\n    one CPU\n" assert-contains
        out "1 passed every run, 4 did not\n" assert-contains
    end
    "test --stress --runs 4 tests/b_good.sl" l2-here
    code 0 assert=
    out "PASS tests/b_good.sl (4 runs)\n1 passed every run, 0 did not\n" assert-str=
    "test --stress --runs none tests/b_good.sl" l2-here
    code 2 assert=
    err "usage: l2 test --stress" assert-contains
    "test tests/b_good.sl" l2-here
    code 0 assert=
    out "PASS tests/b_good.sl\n1 passed, 0 failed\n" assert-str=
end

test "each test in other orders of its threads"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "tests" scratch-path mkdir_p ignore
    "import stdlib.sl
import threads.sl
global total
global m
[*] -> [*]
word more total @ 1 + total! end
[* | int] -> [* | int]
word job " str_copy let head:str in
        "\nend\nword main\n    &job 0 thread_spawn ignore let t in 0 job drop t thread_join drop end\n    total @ putiln 0\nend\n" let tail:str in
            "tests/a_race.sl" head "3 for more end" str_cat tail str_cat write-scratch 2drop
            "tests/b_lock.sl" head "3 for m mutex_lock more m mutex_unlock end" str_cat tail str_cat write-scratch 2drop
        end
    end
    "tests/a_race.expected" "6\n" write-scratch 2drop
    "tests/b_lock.expected" "6\n" write-scratch 2drop
    "tests/c_one.sl" "import stdlib.sl\nword main \"seen\" puts 4 end\n" write-scratch 2drop
    "tests/c_one.expected" "seen\n" write-scratch 2drop
    "test --order 1:20" l2-here
    code 1 assert=
    out "FAIL tests/a_race.sl\n" assert-contains
    out ": line 1: expected 6, got " assert-contains
    out "then record order " assert-contains
    out "PASS tests/b_lock.sl (every order)\nPASS tests/c_one.sl (one thread)\n2 passed, 1 failed\n" assert-ends-with
end
