#!/usr/bin/env bash
# Builds l2s (selfhost/l2s.sl) to its fixed point from a seed: the seed
# builds stage 1, each stage builds the next, until two stages are byte for
# byte the same (within five builds); that one is the output.  Every stage
# is built at -O3, the level l2s is built at.
#
#   tools/bootstrap_l2s.sh                        # selfhost/seed/l2s -> selfhost/l2s
#   tools/bootstrap_l2s.sh --seed X -o OUT        # another seed, another output
#   tools/bootstrap_l2s.sh --stages DIR           # the stages in DIR (default
#                                                 # build/l2s_stages), kept
#
# The seed (selfhost/seed/l2s, committed with its assembly,
# selfhost/seed/l2s.asm) is an l2s built from an earlier selfhost/l2s.sl;
# tools/refresh_seed.sh makes a new one.  The stages live in the repository
# (build/l2s_stages by default), where l2s finds the stdlib by looking up
# from its executable (L2_ROOT names another tree).  The stage directory is
# removed after a fixed point unless --stages named it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SEED="${ROOT}/selfhost/seed/l2s"
OUT="${ROOT}/selfhost/l2s"
STAGES=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --seed) SEED="$2"; shift 2 ;;
        -o) OUT="$2"; shift 2 ;;
        --stages) STAGES="$2"; shift 2 ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) echo "bootstrap_l2s.sh: unknown option '$1' (--seed, -o, --stages, --help)" >&2; exit 2 ;;
    esac
done

if [[ ! -x "${SEED}" ]]; then
    echo "[error] no seed at ${SEED} (selfhost/seed/l2s is in the repository; tools/refresh_seed.sh makes one)" >&2
    exit 1
fi
keep=1
if [[ -z "${STAGES}" ]]; then
    STAGES="${ROOT}/build/l2s_stages"
    keep=0
fi
rm -rf "${STAGES}"
mkdir -p "${STAGES}"
# (an absolute seed: the stages are built from the root)
SEED="$(cd "$(dirname "${SEED}")" && pwd)/$(basename "${SEED}")"
cd "${ROOT}"
prev="${SEED}"
fixed=""
for n in 1 2 3 4 5; do
    echo "[info] building l2s stage ${n} with $([[ ${n} == 1 ]] && echo "the seed (${SEED#"${ROOT}"/})" || echo "stage $((n - 1))")"
    "${prev}" selfhost/l2s.sl -O3 --no-cache --temp-dir "${STAGES}/tmp" -o "${STAGES}/l2s${n}" >/dev/null
    # (a compiler that built itself again, byte for byte, is l2s's fixed
    # point: a stage the same as the one before it, or the seed's own build
    # of the same seed)
    if cmp -s "${prev}" "${STAGES}/l2s${n}"; then
        fixed="${STAGES}/l2s${n}"
        break
    fi
    prev="${STAGES}/l2s${n}"
done
if [[ -z "${fixed}" ]]; then
    echo "[error] l2s did not reach a fixed point in 5 stages (see ${STAGES})" >&2
    exit 1
fi
mkdir -p "$(dirname "${OUT}")"
cp -f "${fixed}" "${OUT}.tmp"
mv -f "${OUT}.tmp" "${OUT}"
[[ ${keep} == 1 ]] || rm -rf "${STAGES}"
echo "[info] built ${OUT} (its fixed point, stage ${n})"
