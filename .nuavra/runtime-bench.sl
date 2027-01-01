# Speed of the compiled programs (tools/bench/runtime), built by each checkout's l2s, against the commit
# before, runs interleaved; a program more than 15% slower fails it.  Also the instructions:u of the
# programs (tools/bench/perf_gate.sh): always printed, a failure only above +5%, and only reported when the
# runner has no perf counters.  (Was runtime-bench in test.yml.)

import ci.sl

[*] -> [* | code:int]
word main
    branch "" streq if "a tag: nothing to compare with" skip end
    "the commit before" "git fetch -q --depth 2 http://192.168.1.206/igorson/l2.git \"$NUAVRA_COMMIT\" && git worktree add -q /tmp/l2-base HEAD^" run
    "build l2s in both" "bash tools/scripts/build_l2_lib.sh --rebuild && ./build.sh bench_runtime && (cd /tmp/l2-base && bash tools/scripts/build_l2_lib.sh --rebuild)" run
    "runtime speed" "build/bench_runtime --ab /tmp/l2-base -n 5 --max-regression 15" run
    "instructions" "bash tools/bench/perf_gate.sh runtime /tmp/l2-base 5" run
    0
end
