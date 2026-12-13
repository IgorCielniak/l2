#!/usr/bin/env bash
# Build l2c and the L2 runtime library (libl2.{a,so}).
#
# libl2 is l2s's library by default: selfhost/libl2s.sl, built by
# tools/build_libl2s.sh into build/libl2s.{a,so} and copied to
# build/libl2.{a,so}.  L2_LIB_FROM=main.c makes it main.c's instead.  Both
# are there either way: main.c's library is always built, as
# build/libl2c.{a,so}, with l2c (main.c's compiler as a program).  Without
# selfhost/l2s, l2c builds it from selfhost/l2s.sl first.
#
#   tools/build_l2_lib.sh             # l2c, the libraries; selfhost/l2s when missing
#   tools/build_l2_lib.sh --rebuild   # everything again, selfhost/l2s too:
#                                     # l2c builds it, then it builds itself
#                                     # until two builds are the same (its
#                                     # fixed point), which is installed
#
# Historical name: this script was previously called build_l2eval_lib.sh
# and produced libl2eval.{a,so}.  The library has since been renamed to
# libl2 as it now offers more than eval (compile(), runtime helpers,
# etc.).  For backwards compatibility, symlinks with the old name are
# still created alongside the new artifacts.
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

LIB_FROM="${L2_LIB_FROM:-l2s}"
if [[ "${LIB_FROM}" != "l2s" && "${LIB_FROM}" != "main.c" ]]; then
    echo "[error] L2_LIB_FROM must be l2s or main.c, not '${LIB_FROM}'" >&2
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

# Static archive: no L2_AS_LIBRARY define, so consumers linking the
# archive get the scalar-returning `l2_eval` for legacy behavior.
cc -O2 -DL2_SOURCE_ROOT=\"${ROOT_DIR}\" -c "${ROOT_DIR}/main.c" -o "${BUILD_DIR}/l2_static.o"
rm -f "${BUILD_DIR}/libl2c.a"
ar rcs "${BUILD_DIR}/libl2c.a" "${BUILD_DIR}/l2_static.o"

# Shared object: L2_AS_LIBRARY defined so `eval` uses the stack-returning
# ABI intended for hosted runtimes.  Link against libdl for the runtime
# keystone-JIT loader (dlopen/dlsym); on glibc >= 2.34 this is a no-op
# but keeping it explicit makes the build portable.
cc -O2 -fPIC -DL2_AS_LIBRARY -DL2_SOURCE_ROOT=\"${ROOT_DIR}\" -c "${ROOT_DIR}/main.c" -o "${BUILD_DIR}/l2_shared.o"
cc -shared -o "${BUILD_DIR}/libl2c.so" "${BUILD_DIR}/l2_shared.o" -ldl

# main.c's compiler as a program (tools/c_compile_parity.py compares what it
# builds with the Python compiler's programs), with keystone linked in when
# tools/build_keystone_static.sh has built tools/vendor/libkeystone.a (as the
# Makefile links it: main.c refers to its functions weakly).
KS_LINK=()
if [[ -f "${VENDOR_DIR}/libkeystone.a" ]]; then
    KS_LINK=(-Wl,-u,ks_open,-u,ks_close,-u,ks_asm,-u,ks_free,-u,ks_errno,-u,ks_strerror,-u,ks_option
             "${VENDOR_DIR}/libkeystone.a" -lstdc++)
fi
cc -O2 -rdynamic -o "${BUILD_DIR}/l2c" "${ROOT_DIR}/tools/l2c_main.c" "${BUILD_DIR}/l2_shared.o" "${KS_LINK[@]}" -ldl -lm

# libl2 itself: l2s's library (built by l2s, which l2c builds when there
# is none), or main.c's.
if [[ "${LIB_FROM}" == "l2s" ]]; then
    if [[ "${REBUILD}" == "1" ]]; then
        # l2c builds l2s, then each l2s builds the next until two are the
        # same: that one is installed.
        stage_dir="${BUILD_DIR}/l2s_stages"
        rm -rf "${stage_dir}"
        mkdir -p "${stage_dir}"
        echo "[info] building l2s stage 1 with l2c"
        "${BUILD_DIR}/l2c" "${ROOT_DIR}/selfhost/l2s.sl" -O3 -o "${stage_dir}/l2s1"
        fixed=""
        for n in 2 3 4 5; do
            echo "[info] building l2s stage ${n} with stage $((n - 1))"
            "${stage_dir}/l2s$((n - 1))" "${ROOT_DIR}/selfhost/l2s.sl" -O3 -o "${stage_dir}/l2s${n}"
            if [[ ${n} -ge 3 ]] && cmp -s "${stage_dir}/l2s$((n - 1))" "${stage_dir}/l2s${n}"; then
                fixed="${stage_dir}/l2s${n}"
                break
            fi
        done
        if [[ -z "${fixed}" ]]; then
            echo "[error] l2s did not reach a fixed point in 5 stages (see ${stage_dir})" >&2
            exit 1
        fi
        cp -f "${fixed}" "${ROOT_DIR}/selfhost/l2s.tmp"
        mv -f "${ROOT_DIR}/selfhost/l2s.tmp" "${ROOT_DIR}/selfhost/l2s"
        rm -rf "${stage_dir}"
        echo "[info] built ${ROOT_DIR}/selfhost/l2s (its fixed point)"
    elif [[ ! -x "${ROOT_DIR}/selfhost/l2s" ]]; then
        echo "[info] building selfhost/l2s with l2c"
        "${BUILD_DIR}/l2c" "${ROOT_DIR}/selfhost/l2s.sl" -O3 -o "${ROOT_DIR}/selfhost/l2s"
    fi
    bash "${ROOT_DIR}/tools/build_libl2s.sh"
    lib_from=libl2s
else
    lib_from=libl2c
fi
for ext in a so; do
    cp -f "${BUILD_DIR}/${lib_from}.${ext}" "${BUILD_DIR}/libl2.${ext}.tmp"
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

echo "[info] wrote ${BUILD_DIR}/libl2c.a, ${BUILD_DIR}/libl2c.so (main.c's)"
echo "[info] wrote ${BUILD_DIR}/l2c"
echo "[info] wrote ${BUILD_DIR}/libl2.a, ${BUILD_DIR}/libl2.so (${LIB_FROM}'s)"
echo "[info] compat symlinks: libl2eval.a, libl2eval.so"
