#!/bin/bash
# Builds the L2 test suites of tools/l2tests with selfhost/l2s (or the
# compiler L2C names, which the suites then test too) and runs them from the
# repository's root: every test_*.sl, or the programs named (into
# build/l2tests/NAME).  Options after "--" go to each (for example -- -j 4
# -v); L2TEST_OPTS works too for the suites.  --build-only (first) builds
# the programs and runs none.  The exit status is 1 when one failed or did
# not build.
#
#   tools/l2tests/run.sh
#   tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v 'explain*'
#   tools/l2tests/run.sh tools/l2test.sl -- --compiler selfhost/l2s   # the corpus
#   tools/l2tests/run.sh --build-only tools/l2test.sl              # build/l2tests/l2test
set -u
cd "$(dirname "$0")/../.." || exit 2

suites=()
opts=()
build_only=0
if [ "${1:-}" = "--build-only" ]; then
    build_only=1
    shift
fi
while [ $# -gt 0 ]; do
    if [ "$1" = "--" ]; then
        shift
        opts=("$@")
        break
    fi
    suites+=("$1")
    shift
done
if [ ${#suites[@]} -eq 0 ]; then
    suites=(tools/l2tests/test_*.sl)
fi

mkdir -p build/l2tests
status=0
for src in "${suites[@]}"; do
    name=$(basename "$src" .sl)
    echo "== $src"
    if ! "${L2C:-selfhost/l2s}" "$src" -o "build/l2tests/$name" --no-cache > "build/l2tests/$name.build.log" 2>&1; then
        cat "build/l2tests/$name.build.log"
        status=1
        continue
    fi
    # (a suite that builds with warnings shows them: a stack effect warning
    # is usually a bug in the suite)
    if grep -q "warning" "build/l2tests/$name.build.log"; then
        cat "build/l2tests/$name.build.log"
    fi
    if [ $build_only = 0 ]; then
        "build/l2tests/$name" "${opts[@]}" || status=1
    fi
done
exit $status
