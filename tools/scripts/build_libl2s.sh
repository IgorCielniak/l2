#!/bin/bash
# Builds l2s's library (selfhost/libl2s.sl): build/libl2s.a for L2 programs
# (-l build/libl2s.a, or stdlib/eval.sl's words) and build/libl2s.so for C
# and Python hosts, with the C API of bindings/l2.h.  L2S names the l2s to
# build them with (selfhost/l2s by default), L2S_OUT the directory they are
# written to (build/ by default), L2S_ROOT the L2 tree eval'd code imports
# the stdlib from (this checkout by default; an install gives its share
# directory).  build.sl's targets libl2s and libl2s-full do it.
#
# build/libl2s.a is linked into every program with an eval, so it is the
# compiler alone: all of bindings/l2.h but l2_cli, which runs l2s's whole
# command line.  build/libl2s.so has it; --full builds build/libl2s-full.a
# alone instead, the static library with it, for a program that calls
# l2_cli (L2S_LIB names it for l2s to link).  Which words a library holds
# follows from its entries (--library-dce).  build/libl2s-live.a, built with
# the two, is what --live links.
set -e
target=libl2s
case "${1:-}" in
    "") ;;
    --full) target=libl2s-full ;;
    *) echo "[error] unknown option '$1' (--full)" >&2; exit 2 ;;
esac
root=$(cd "$(dirname "$0")/../.." && pwd)
exec "$root/build.sh" -f $target "L2S=$(realpath -m "${L2S:-$root/selfhost/l2s}")" \
    "LIB_DIR=$(realpath -m "${L2S_OUT:-$root/build}")" "LIB_ROOT=${L2S_ROOT:-$root}"
