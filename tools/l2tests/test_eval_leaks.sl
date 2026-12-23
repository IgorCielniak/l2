# Repeated eval through libl2 does not grow the host's memory by more than
# a small bound per call (tools/l2_eval_leak.c, built with cc against the
# target's shared library: build/libl2c.so, or l2s's build/libl2s.so).
# Each eval kept about 4.4 KB before its tokens, top-level ops, their
# places and the import map were freed; then about 0.5 KB (l2c's) and
# 1 KB (l2s's) before an eval's top-level code (its words or definitions,
# records, tokens, text and code) was given back after it ran.
#
#   selfhost/l2s tools/l2tests/test_eval_leaks.sl -o build/l2tests/test_eval_leaks
#   build/l2tests/test_eval_leaks

import ./support.sl

#rss-growth [*, exe, exe_len | rounds] -> [* | kb]
# Runs the leak program for ROUNDS evals: how many KB its resident size
# grew between the warm-up and the end.
word rss-growth
    with e en n in
        e @ en @ cmd_new n @ int>s cmd_arg 600000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        # "rss_before_kb=N rss_after_kb=M rounds=R"
        out split_ws
        with sl in
            sl @ strlist_len 2 < if "unexpected output: " out str_cat fail-test end
            sl @ 1 strlist_get "rss_after_kb=" strip_prefix drop parse_int drop
            sl @ 0 strlist_get "rss_before_kb=" strip_prefix drop parse_int drop
            -
        end
    end
end

test "the memory kept per eval"
    "cc" have? not if "needs cc" skip-test end
    lib-so 2dup "the target's eval library (tools/build_l2_lib.sh)" require
    with lib libn in
        "cc" cmd_new "-O1" cmd_arg "-o" cmd_arg "leak" scratch-path cmd_arg
        "tools/l2_eval_leak.c" root-path cmd_arg lib @ libn @ cmd_arg
        "-Wl,-rpath," lib @ libn @ path_dir str_cat cmd_arg "-ldl" cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
        "leak" scratch-path 2dup 500 rss-growth -rot 3000 rss-growth
        # (bytes per eval over the 2500 more: below 256, as an eval of
        # top-level code alone keeps none)
        swap - 1024 *
        with kept in
            kept @ 256 2500 * < not if
                kept @ 2500 / int>s " bytes kept per eval" str_cat fail-test
            end
        end
    end
end
