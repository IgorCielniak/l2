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
# (built aside: another run in this tree may be running the program)
new=$(mktemp -d build/l2tests/build.XXXXXX) || exit 2
trap 'rm -rf "$new"' EXIT
status=0
for src in "${suites[@]}"; do
    name=$(basename "$src" .sl)
    echo "== $src"
    if ! "${L2C:-selfhost/l2s}" "$src" -o "$new/$name" --no-cache > "$new/$name.build.log" 2>&1; then
        cat "$new/$name.build.log"
        status=1
        continue
    fi
    # (a suite that builds with warnings shows them: a stack effect warning
    # is usually a bug in the suite)
    if grep -q "warning" "$new/$name.build.log"; then
        cat "$new/$name.build.log"
    fi
    mv -f "$new/$name" "$new/$name.build.log" build/l2tests/
    if [ $build_only = 0 ]; then
        "build/l2tests/$name" "${opts[@]}" || status=1
    fi
done
exit $status
