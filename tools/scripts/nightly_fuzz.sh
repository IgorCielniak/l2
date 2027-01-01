#!/bin/bash
# The fuzzers with a new random seed (the nightly CI job):
#
#   tools/scripts/nightly_fuzz.sh          # a random seed
#   tools/scripts/nightly_fuzz.sh 4711     # that seed again
#
# Each suite's line says how to run it again alone.  The counts are longer
# than the suites' own; set the variable named to change one.  The exit
# status is 1 when a suite failed.
set -u
cd "$(dirname "$0")/../.." || exit 2
seed=${1:-$(($(od -An -N3 -tu4 /dev/urandom)))}
echo "nightly fuzz: seed $seed (tools/scripts/nightly_fuzz.sh $seed runs it all again)"
status=0
failed=

# fuzz SUITE VAR=VALUE... [-- OPTION...]
fuzz() {
    local suite=$1
    shift
    local vars=()
    while [ $# -gt 0 ] && [ "$1" != -- ]; do
        vars+=("$1")
        shift
    done
    [ $# -gt 0 ] && shift
    local again="${vars[*]} tools/l2tests/run.sh tools/l2tests/$suite.sl${*:+ -- $*}"
    echo
    echo "nightly fuzz: $again"
    if ! env "${vars[@]}" tools/l2tests/run.sh "tools/l2tests/$suite.sl" -- "$@"; then
        status=1
        failed+="  $again"$'\n'
    fi
}

fuzz test_diff_fuzz L2_FUZZ_SEED="$seed" L2_FUZZ_ITERATIONS="${L2_FUZZ_ITERATIONS:-200}"
fuzz test_ir L2_IR_SEED="$seed" L2_IR_N="${L2_IR_N:-1000}"
fuzz test_stack_cache L2_STACK_CACHE_SEED="$seed" L2_STACK_CACHE_N="${L2_STACK_CACHE_N:-500}"
fuzz test_x86_encoder L2_X86_SEED="$seed" L2_X86_FUZZ="${L2_X86_FUZZ:-100000}"
fuzz test_fold_property L2_FOLD_SEED="$seed" L2_FOLD_COUNT="${L2_FOLD_COUNT:-2000}"
fuzz test_stdlib_fuzz L2_FUZZ_SEED="$seed" L2_STDLIB_FUZZ_SECONDS="${L2_STDLIB_FUZZ_SECONDS:-60}" -- -j 2
if [ -f tools/l2tests/test_feature_fuzz.sl ]; then
    # (new programs from the seed on, for this long in each shard)
    fuzz test_feature_fuzz L2_FUZZ_SEED="$seed" L2_FUZZ_SECONDS="${L2_FUZZ_SECONDS:-600}" -- -j 2
fi

echo
if [ $status = 0 ]; then
    echo "nightly fuzz: seed $seed passed"
else
    printf 'nightly fuzz: seed %s FAILED; again:\n%s' "$seed" "$failed"
fi
exit $status
