# The check of each push on Nuavra: L2 is built from its seed, builds itself once more, and runs every test
# there is: the programs of tests/, examples/ and the documentation in each mode, and all suites of
# tools/l2tests (./build.sh matrix).  The runner has to allow it the time (nuavra-runner --minutes).

import ci.sl

[*] -> [* | code:int]
word main
    "build" "./build.sh" run-measured
    "compiler" "selfhost/l2s" file_size ignore "bytes" measured
    "builds itself" "unset L2_ROOT; selfhost/l2s selfhost/l2s.sl -O3 --no-cache -o build/again && build/again selfhost/l2s.sl -O3 --no-cache -o build/third && cmp build/again build/third" run
    "every test" "./build.sh matrix" run
    0
end
