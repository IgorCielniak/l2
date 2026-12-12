#!/bin/bash
# Builds the L2 test suites of tools/l2tests with build/l2c (or the compiler
# L2C names, which the suites then test too) and runs them from the
# repository's root: every test_*.sl, or the programs named (into
# build/l2tests/NAME).  Options after "--" go to each (for example -- -j 4
# -v); L2TEST_OPTS works too for the suites.  The exit status is 1 when one
# failed or did not build.
#
#   tools/l2tests/run.sh
#   tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v 'explain*'
#   tools/l2tests/run.sh tools/l2test.sl -- --compiler build/l2c   # the corpus
set -u
cd "$(dirname "$0")/../.." || exit 2

suites=()
opts=()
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

# The compile-time assembler: the Python keystone package's library, as
# test.py finds it, when the environment does not name one.
if [ -z "${L2_KEYSTONE_PATH:-}" ]; then
    for lib in .venv/lib/python*/site-packages/keystone/libkeystone.so; do
        if [ -f "$lib" ]; then
            export L2_KEYSTONE_PATH="$PWD/$lib"
        fi
    done
fi

mkdir -p build/l2tests
status=0
for src in "${suites[@]}"; do
    name=$(basename "$src" .sl)
    echo "== $src"
    if ! "${L2C:-build/l2c}" "$src" -o "build/l2tests/$name" --no-cache > "build/l2tests/$name.build.log" 2>&1; then
        cat "build/l2tests/$name.build.log"
        status=1
        continue
    fi
    "build/l2tests/$name" "${opts[@]}" || status=1
done
exit $status
