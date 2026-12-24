#!/bin/bash
# Builds l2s's library (selfhost/libl2s.sl): build/libl2s.a for L2 programs
# (-l build/libl2s.a, or stdlib/eval.sl's words) and build/libl2s.so for C
# and Python hosts, with the C API of libs/l2.h.  L2S names the l2s to
# build them with (selfhost/l2s by default), L2S_OUT the directory they are
# written to (build/ by default), L2S_ROOT the L2 tree eval'd code imports
# the stdlib from (this checkout by default; make install gives its share
# directory).
#
# --l2-only builds build/libl2s-l2.a alone instead: the library for L2
# programs without its C API (libs/l2.h's SysV entry points, -D
# L2S_NO_CAPI), which an L2 program reaches only through stdlib/eval.sl's
# words; l2s links it in for them when L2S_LIB names it.
set -e
l2_only=0
if [ "${1:-}" = "--l2-only" ]; then l2_only=1; shift; fi
root=$(cd "$(dirname "$0")/.." && pwd)
l2s=${L2S:-$root/selfhost/l2s}
out=${L2S_OUT:-$root/build}
tree=${L2S_ROOT:-$root}
gen=$out/libl2s
mkdir -p "$gen"
# (the tree eval'd code imports the stdlib from, unless L2_ROOT names one)
printf 'word l2s-root-dir "%s/" end\n' "$tree" > "$gen/l2s_root.sl"
# (l2s's diagnostics on stderr, but for the notes that the stdlib's exit is
# below the library's own, which libl2s.sl defines to end an eval, not l2s,
# and that l2s's env-value, envp, add-own-dirs and l2s-exe are below the
# library's, which a C host's getenv, environ and the library's tree answer)
quiet='[note] word exit: priority 0 is below the selected priority 100; retained as a shadowed candidate'
quiet2='[note] word env-value: using priority 1 over 0'
quiet3='[note] word envp: using priority 1 over 0'
quiet4='[note] word add-own-dirs: using priority 1 over 0'
quiet5='[note] word l2s-exe: using priority 1 over 0'
# (a word of libl2s.sl's that has l2s's name by chance would take the
# place of l2s's everywhere: -W redefine finds one, and the build fails)
build() {
    local err status=0
    exec 3>&1
    err=$("$l2s" "$root/selfhost/$1" -I "$gen" -W redefine "${@:2}" 2>&1 1>&3) || status=$?
    exec 3>&-
    if [ -n "$err" ]; then printf '%s\n' "$err" | grep -v -x -F -e "$quiet" -e "$quiet2" -e "$quiet3" -e "$quiet4" -e "$quiet5" >&2 || true; fi
    if [ "$status" = 0 ] && printf '%s\n' "$err" | grep -q '^warning\[warning-redefine\]'; then
        echo "[error] libl2s.sl redefines a word of l2s.sl's (see above)" >&2
        status=1
    fi
    return $status
}
# (--library-dce: the words the C and L2 entry points reach, not l2s's
# command line; -O3: the library compiles what it is given faster)
if [ "$l2_only" = 1 ]; then
    build libl2s.sl -O3 --artifact static --extern-runtime --library-dce -D L2S_NO_CAPI -o "$out/libl2s-l2.a"
    exit 0
fi
build libl2s.sl -O3 --artifact static --extern-runtime --library-dce -o "$out/libl2s.a"
# (--live's: the library and the words that take definitions into a running
# program, selfhost/libl2s_live.sl)
build libl2s_live.sl -O1 --artifact static --extern-runtime --library-dce -D L2S_NO_CAPI -o "$out/libl2s-live.a"
build libl2s.sl -O3 --artifact shared -l c -l m --library-dce -o "$out/libl2s.so"
