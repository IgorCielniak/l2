#!/usr/bin/env bash
# Builds l2s (selfhost/l2s.sl) to its fixed point from a seed: the seed
# builds stage 1, each stage builds the next, until two stages are byte for
# byte the same (within five builds); that one is the output.  Every stage
# is built at -O3, the level l2s is built at.  build.sl's target l2s does
# it (./build.sh -f l2s, with other paths than its own):
#
#   tools/scripts/bootstrap_l2s.sh                        # selfhost/seed/l2s -> selfhost/l2s
#   tools/scripts/bootstrap_l2s.sh --seed X -o OUT        # another seed, another output
#   tools/scripts/bootstrap_l2s.sh --stages DIR           # the stages in DIR (default
#                                                 # build/l2s_stages), kept
#
# The seed (selfhost/seed/l2s, committed with its assembly,
# selfhost/seed/l2s.asm) is an l2s built from an earlier selfhost/l2s.sl;
# tools/scripts/refresh_seed.sh makes a new one.  The stages live in the repository
# (build/l2s_stages by default), where l2s finds the stdlib by looking up
# from its executable (L2_ROOT names another tree).  The stage directory is
# removed after a fixed point unless --stages named it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
args=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --seed) args+=("SEED=$(realpath -m "$2")"); shift 2 ;;
        -o) args+=("OUT=$(realpath -m "$2")"); shift 2 ;;
        --stages) args+=("STAGES=$(realpath -m "$2")"); shift 2 ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) echo "bootstrap_l2s.sh: unknown option '$1' (--seed, -o, --stages, --help)" >&2; exit 2 ;;
    esac
done
exec "${ROOT}/build.sh" -f l2s ${args[@]+"${args[@]}"}
