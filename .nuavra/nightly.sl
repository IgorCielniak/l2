# Once a night on main (by the clock, or started by hand): the complete ./bin/test, the fuzzers with a new
# seed each night (tools/scripts/nightly_fuzz.sh prints it), and one run of the speed history
# (tools/bench/bench_history.sl).  (Was nightly.yml.)
#
# The history is the file speed_history.jsonl on the branch speed-history, which only this check writes.
# It is pushed with the secret NUAVRA_PUSH_TOKEN (a token of an account that may write here); without it
# the history of this run is only handed over, as speed_history.jsonl.
# The runner has to allow it the time: up to 4.5 hours (nuavra-runner --minutes).

import ci.sl

const REPO "http://192.168.1.206/igorson/l2.git"

[*] -> [* | code:int]
word main
    cause "push" streq if "only by the clock, or by hand" skip end
    "all of the history" "git fetch -q --unshallow " REPO str_cat run
    "build" "./build.sh" run
    "the complete test suite" "./bin/test" try-run let tests in
    "fuzz with a new seed" "bash tools/scripts/nightly_fuzz.sh" try-run let fuzz in
    "record the speed history" "
        set -e
        ./build.sh bench_history
        if git fetch -q " REPO str_cat " speed-history; then
            parent=$(git rev-parse FETCH_HEAD)
            git show FETCH_HEAD:speed_history.jsonl > build/speed_history.jsonl
        else
            parent=
            : > build/speed_history.jsonl
        fi
        build/bench_history record --file build/speed_history.jsonl
        cp build/speed_history.jsonl speed_history.jsonl
        if [ -z \"$NUAVRA_PUSH_TOKEN\" ]; then echo 'no secret NUAVRA_PUSH_TOKEN: the history is handed over, not pushed'; exit 0; fi
        blob=$(git hash-object -w build/speed_history.jsonl)
        tree=$(printf '100644 blob %s\\tspeed_history.jsonl\\n' \"$blob\" | git mktree)
        commit=$(GIT_AUTHOR_NAME=nightly GIT_AUTHOR_EMAIL=nightly@localhost \\
                 GIT_COMMITTER_NAME=nightly GIT_COMMITTER_EMAIL=nightly@localhost \\
                 git commit-tree \"$tree\" ${parent:+-p \"$parent\"} -m \"speed history: $(git rev-parse --short HEAD)\")
        auth=$(printf 'igorson:%s' \"$NUAVRA_PUSH_TOKEN\" | base64 -w0)
        git -c http.extraHeader=\"Authorization: Basic $auth\" push -q " str_cat REPO str_cat " \"$commit:refs/heads/speed-history\"
    " str_cat try-run let history in
    "speed_history.jsonl" exists? if "speed_history.jsonl" keep end
    "look for a slow drift" "build/bench_history trend --file build/speed_history.jsonl" try-run let drift in
    tests fuzz or history or drift or if 1 else 0 end
    end end end end
end
