#!/usr/bin/env bash
# Build l2s and the L2 runtime library (libl2.{a,so}): build.sl's target
# libs, with selfhost/l2s kept as it is, when there is one, though its
# sources changed.
#
#   tools/scripts/build_l2_lib.sh             # the libraries; selfhost/l2s when missing
#   tools/scripts/build_l2_lib.sh --update    # the same, but nothing when the libraries
#                                     # are newer than all they are built from
#   tools/scripts/build_l2_lib.sh --rebuild   # everything again, selfhost/l2s too:
#                                     # the seed builds it, then it builds itself
#                                     # until two builds are the same (its
#                                     # fixed point), which is installed
#
# libl2 is l2s's library: selfhost/libl2s.sl, built as build/libl2s.{a,so}
# and copied to build/libl2.{a,so}; libl2eval.{a,so}, its old name, are
# links to it.
set -euo pipefail

REBUILD=0
UPDATE=0
for arg in "$@"; do
    case "${arg}" in
        --rebuild|-f|--force) REBUILD=1 ;;
        --update) UPDATE=1 ;;
        -h|--help)
            sed -n '2,/which is installed/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "[error] unknown option '${arg}' (--rebuild, --update, --help)" >&2; exit 2 ;;
    esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ "${REBUILD}" == 1 ]]; then exec "${ROOT_DIR}/build.sh" -f libs; fi
if [[ "${UPDATE}" == 1 ]]; then exec "${ROOT_DIR}/build.sh" libs KEEP=1; fi
"${ROOT_DIR}/build.sh" l2s KEEP=1
exec "${ROOT_DIR}/build.sh" -f libs L2S=selfhost/l2s
