# The programs of tools/bench/runtime built by l2s with -O3 (the SSA form) against the same built with -O1
# (no word through it), runs interleaved: a program more than 10% slower with -O3 fails it.
# (Was o3-bench in test.yml.)

import ci.sl

[*] -> [* | code:int]
word main
    "build l2s and the benchmark" "./build.sh bench_runtime" run
    "-O3 against -O1" "build/bench_runtime --flags=-O3 --vs-flags=-O1 -n 5 --max-regression 10" run
    0
end
