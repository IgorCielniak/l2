#!/bin/bash
# Builds l2s's library (selfhost/libl2s.sl): build/libl2s.a for L2 programs
# (-l build/libl2s.a, or stdlib/eval.sl's words) and build/libl2s.so for C
# and Python hosts, with the C API of libs/l2.h.  L2S names the l2s to
# build them with (selfhost/l2s by default), L2S_OUT the directory they are
# written to (build/ by default).
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
l2s=${L2S:-$root/selfhost/l2s}
out=${L2S_OUT:-$root/build}
gen=$out/libl2s
mkdir -p "$gen"
# (the tree eval'd code imports the stdlib from, unless L2_ROOT names one)
printf 'word l2s-root-dir "%s/" end\n' "$root" > "$gen/l2s_root.sl"
"$l2s" "$root/selfhost/libl2s.sl" -I "$gen" --artifact static --extern-runtime -o "$out/libl2s.a"
"$l2s" "$root/selfhost/libl2s.sl" -I "$gen" --artifact shared -l c -o "$out/libl2s.so"
