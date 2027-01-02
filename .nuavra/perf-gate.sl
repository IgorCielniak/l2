# l2s's compile time against the commit before (interleaved A/B runs, so machine noise affects both sides
# alike), each checkout's l2s at its fixed point (tools/scripts/build_l2_lib.sh --rebuild: from the seed).
# Also the instructions:u of l2s compiling the files (tools/bench/perf_gate.sh): always printed, a failure
# only above +5%, and only reported when the runner has no perf counters.  (Was perf-gate in test.yml.)

import ci.sl

[*] -> [* | code:int]
word main
    branch "" streq if "a tag: nothing to compare with" skip end
    "the commit before" "git fetch -q --depth 2 http://192.168.1.206/igorson/l2.git \"$NUAVRA_COMMIT\" && git worktree add -q /tmp/l2-base HEAD^" run
    "build l2s in both" "bash tools/scripts/build_l2_lib.sh --rebuild && ./build.sh bench_compile && (cd /tmp/l2-base && bash tools/scripts/build_l2_lib.sh --rebuild)" run
    "compile time" "build/bench_compile --ab /tmp/l2-base --runs 9 --max-file-regression 5 --max-geomean 1" run
    "instructions" "bash tools/bench/perf_gate.sh compile /tmp/l2-base 5" run
    0
end
