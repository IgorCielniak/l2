#!/usr/bin/env bash
# Build l2s and the L2 runtime library (libl2.{a,so}).
#
# libl2 is l2s's library: selfhost/libl2s.sl, built by
# tools/build_libl2s.sh into build/libl2s.{a,so} and copied to
# build/libl2.{a,so}.  Without selfhost/l2s, the seed builds it first
# (tools/bootstrap_l2s.sh: selfhost/seed/l2s builds selfhost/l2s.sl, then
# each l2s builds the next until two are the same, its fixed point).
#
#   tools/build_l2_lib.sh             # the libraries; selfhost/l2s when missing
#   tools/build_l2_lib.sh --rebuild   # everything again, selfhost/l2s too:
#                                     # the seed builds it, then it builds itself
#                                     # until two builds are the same (its
#                                     # fixed point), which is installed
#
# Historical name: this script was previously called build_l2eval_lib.sh
# and produced libl2eval.{a,so}.  The library has since been renamed to
# libl2 as it now offers more than eval (compile(), runtime helpers,
# etc.).  For backwards compatibility, symlinks with the old name are
# still created alongside the new artifacts.  main.c's compiler and
# library (l2c, libl2c), retired, are built only by `make l2c`.
set -euo pipefail

REBUILD=0
for arg in "$@"; do
    case "${arg}" in
        --rebuild|-f|--force) REBUILD=1 ;;
        -h|--help)
            sed -n '2,/which is installed/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "[error] unknown option '${arg}' (--rebuild, --help)" >&2; exit 2 ;;
    esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
VENDOR_DIR="${ROOT_DIR}/tools/vendor"

if [[ -n "${L2_LIB_FROM:-}" && "${L2_LIB_FROM}" != "l2s" ]]; then
    echo "[error] L2_LIB_FROM: libl2 is l2s's library (main.c's, retired, is make l2c's build/libl2c.*)" >&2
    exit 1
fi

mkdir -p "${BUILD_DIR}"

# Ensure the vendored libkeystone.so is available so the JIT loader
# does not need a system-installed copy.  The fetch script is a no-op
# when the vendored file is already present.
if [[ ! -f "${VENDOR_DIR}/libkeystone.so" ]]; then
    if [[ "${L2_SKIP_KEYSTONE_FETCH:-0}" != "1" ]]; then
        bash "${ROOT_DIR}/tools/fetch_keystone.sh" \
            || echo "[warn] fetch_keystone.sh failed; JIT will be disabled" >&2
    fi
fi

# l2s itself: from the seed, to its fixed point (again with --rebuild, else
# only when there is none).
if [[ "${REBUILD}" == "1" || ! -x "${ROOT_DIR}/selfhost/l2s" ]]; then
    bash "${ROOT_DIR}/tools/bootstrap_l2s.sh"
fi

# libl2: l2s's library, built by l2s.
bash "${ROOT_DIR}/tools/build_libl2s.sh"
for ext in a so; do
    cp -f "${BUILD_DIR}/libl2s.${ext}" "${BUILD_DIR}/libl2.${ext}.tmp"
    mv -f "${BUILD_DIR}/libl2.${ext}.tmp" "${BUILD_DIR}/libl2.${ext}"
done

# Backwards-compat symlinks so consumers that still reference libl2eval
# continue to link successfully.
rm -f "${BUILD_DIR}/libl2eval.a" "${BUILD_DIR}/libl2eval.so"
ln -s libl2.a  "${BUILD_DIR}/libl2eval.a"
ln -s libl2.so "${BUILD_DIR}/libl2eval.so"

# Copy the vendored libkeystone.so alongside the built libraries so
# libl2's runtime loader can find it via a sibling-directory probe
# (dladdr → same dir).  This lets binaries linked against libl2.so
# JIT-assemble without any system libkeystone install.
if [[ -f "${VENDOR_DIR}/libkeystone.so" ]]; then
    cp -f "${VENDOR_DIR}/libkeystone.so" "${BUILD_DIR}/libkeystone.so"
    echo "[info] vendored ${BUILD_DIR}/libkeystone.so"
fi

echo "[info] wrote ${BUILD_DIR}/libl2.a, ${BUILD_DIR}/libl2.so (l2s's)"
echo "[info] compat symlinks: libl2eval.a, libl2eval.so"
