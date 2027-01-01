#!/bin/bash
# Instructions (user space) of this checkout against another one (the base):
#
#   tools/bench/perf_gate.sh compile ../l2-base [MAX_PERCENT]   # l2s compiling a fixed set of files
#   tools/bench/perf_gate.sh runtime ../l2-base [MAX_PERCENT]   # tools/bench/runtime programs, built by each l2s, run
#
# Each checkout's own selfhost/l2s is used (build it first); the files and
# programs are this checkout's; one the base's l2s cannot build (it uses
# something newer) is left out.  The comparison is always printed; the exit
# status is 1 only when the total is more than MAX_PERCENT (default 5)
# higher than the base's.  Without perf counters (no perf, or the kernel
# refuses them) it prints that and exits 0: the numbers are only reported.
set -u
mode=${1:?usage: perf_gate.sh compile|runtime BASE_TREE [MAX_PERCENT]}
base=${2:?usage: perf_gate.sh compile|runtime BASE_TREE [MAX_PERCENT]}
max=${3:-5}
cd "$(dirname "$0")/../.." || exit 2
here=$PWD
base=$(cd "$base" && pwd) || exit 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if ! command -v perf >/dev/null || ! perf stat -x, -e instructions:u true >/dev/null 2>&1; then
    echo "perf-gate ($mode): no perf counters on this runner (perf missing or refused): nothing is compared, the gate only reports"
    exit 0
fi

# insns CMD...: the user-space instructions the command ran
insns() {
    perf stat -x, -e instructions:u -o "$tmp/perf.out" -- "$@" >/dev/null 2>&1
    awk -F, '/instructions/ { print $1 }' "$tmp/perf.out"
}

compile_files="tools/bench/compile/eval_runtime.sl tools/bench/compile/game_of_life.sl tools/bench/compile/hma_test.sl tools/bench/compile/snake.sl tools/bench/compile/time_accuracy.sl extra_tests/fn_dsl_test.sl tests/integration_core.sl tools/bench/large_generated.sl"
[ -f tools/bench/large_generated.sl ] || compile_files=${compile_files% tools/bench/large_generated.sl}

printf '%-34s %16s %16s %8s\n' item base here change
total_a=0 total_b=0
measure() { # name, command for the base side, command for this side
    local name=$1 a b
    a=$(eval "$2"); b=$(eval "$3")
    if [ -z "$a" ] || [ -z "$b" ] || [ "$a" = "<not counted>" ] || [ "$b" = "<not counted>" ]; then
        printf '%-34s %s\n' "$name" "(not measured)"; return
    fi
    total_a=$((total_a + a)); total_b=$((total_b + b))
    printf '%-34s %16d %16d %+7.2f%%\n' "$name" "$a" "$b" "$(awk -v a="$a" -v b="$b" 'BEGIN { printf "%f", (b - a) * 100 / a }')"
}

if [ "$mode" = compile ]; then
    for f in $compile_files; do
        if ! (cd "$base" && ./selfhost/l2s "$here/$f" --emit-asm --no-cache -o "$tmp/a.asm") >/dev/null 2>&1; then
            printf '%-34s %s\n' "$f" "(the base cannot build it: not compared)"; continue
        fi
        measure "$f" \
            "(cd $base && insns ./selfhost/l2s $here/$f --emit-asm --no-cache -o $tmp/a.asm)" \
            "(cd $here && insns ./selfhost/l2s $f --emit-asm --no-cache -o $tmp/b.asm)"
    done
else
    for f in tools/bench/runtime/*.sl; do
        n=$(basename "$f" .sl)
        if ! "$base/selfhost/l2s" "$here/$f" -o "$tmp/a_$n" >/dev/null 2>&1; then
            printf '%-34s %s\n' "$n" "(the base cannot build it: not compared)"; continue
        fi
        "$here/selfhost/l2s" "$f" -o "$tmp/b_$n" >/dev/null 2>&1
        measure "$n" "insns $tmp/a_$n" "insns $tmp/b_$n"
    done
fi

if [ "$total_a" -eq 0 ]; then
    echo "perf-gate ($mode): nothing was measured: only reported"
    exit 0
fi
change=$(awk -v a="$total_a" -v b="$total_b" 'BEGIN { printf "%.2f", (b - a) * 100 / a }')
echo "perf-gate ($mode): total instructions:u $total_a -> $total_b ($change%)"
if awk -v c="$change" -v m="$max" 'BEGIN { exit !(c > m) }'; then
    echo "perf-gate ($mode): FAILED, more than +$max% instructions:u"
    exit 1
fi
echo "perf-gate ($mode): ok (limit +$max%)"
