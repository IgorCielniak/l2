#!/usr/bin/env bash
# Builds l2c, l2s, the editor lev, the debugger l2db and the test runner
# into bin/:
#
#   ./build.sh        # bin/l2c, bin/l2s, bin/lev, bin/l2db, bin/test (and build/: the libraries,
#                     # the tools, build/l2matrix)
#   ./build.sh -f     # (--force) all of it again, whether or not it changed
#   ./bin/test        # then the whole test suite, with l2c and with l2s
#
# Each step runs only when its inputs changed (with -f, always):
# - tools/vendor/libkeystone.a, when it is missing (not with -f: it takes
#   minutes): tools/build_keystone_static.sh fetches keystone and builds
#   it (git, a C++ compiler and python3 or cmake and ninja); l2c and l2s's
#   helper link it, and the tests of the keystone backend need it;
# - selfhost/l2s, when it is missing or older than its sources
#   (selfhost/l2s.sl, l2s_ssa.sl, l2s_ssa_c.sl, libl2s.sl) or the stdlib:
#   tools/build_l2_lib.sh --rebuild builds it to its fixed point (l2c builds
#   it, then it builds itself until two builds are the same), with l2c and
#   the libraries;
# - make: build/l2c, the libraries, the tools and build/l2matrix;
# - bin/l2c, bin/l2s, bin/lev and bin/l2db: copies of build/l2c,
#   selfhost/l2s, build/lev and build/l2db;
# - bin/test: tools/testsuite.sl compiled by build/l2c, when it is missing or
#   older than it, the stdlib or build/l2c (bin/test checks the same itself, and
#   builds itself again).
set -euo pipefail

FORCE=0
for arg in "$@"; do
    case "${arg}" in
        -f|--force) FORCE=1 ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) echo "build.sh: unknown option '${arg}' (-f/--force, -h/--help)" >&2; exit 2 ;;
    esac
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${ROOT}"
JOBS="$(nproc 2>/dev/null || echo 4)"

# newer TARGET FILE...: whether TARGET is missing or a FILE is newer
newer() {
    local target="$1"
    shift
    [[ "${FORCE}" == 1 ]] && return 0
    [[ -e "${target}" ]] || return 0
    local f
    for f in "$@"; do
        [[ "${f}" -nt "${target}" ]] && return 0
    done
    return 1
}

if [[ ! -f tools/vendor/libkeystone.a ]]; then
    echo "[build] tools/vendor/libkeystone.a: fetching and building keystone (once)"
    if ! bash tools/build_keystone_static.sh; then
        echo "build.sh: building keystone failed (tools/build_keystone_static.sh needs git, network access, a C++ compiler and python3)" >&2
        exit 1
    fi
    # (l2c and l2s's helper are linked with it: everything built again)
    FORCE=1
fi

if newer selfhost/l2s selfhost/l2s.sl selfhost/l2s_ssa.sl selfhost/l2s_ssa_c.sl \
        selfhost/libl2s.sl stdlib/*.sl; then
    echo "[build] selfhost/l2s: building it to its fixed point"
    bash tools/build_l2_lib.sh --rebuild
fi

if [[ "${FORCE}" == 1 ]]; then
    # every target again, but selfhost/l2s, just built to its fixed point
    # (make would build it again with l2c)
    make -s -B -o selfhost/l2s -j"${JOBS}" all build/l2matrix
else
    make -s -j"${JOBS}" all build/l2matrix
fi

mkdir -p bin
for pair in "build/l2c:bin/l2c" "selfhost/l2s:bin/l2s" "build/lev:bin/lev" "build/l2db:bin/l2db"; do
    from="${pair%%:*}"
    to="${pair##*:}"
    if [[ "${FORCE}" == 1 ]] || ! cmp -s "${from}" "${to}"; then
        install -m 755 "${from}" "${to}.new"
        mv -f "${to}.new" "${to}"
        echo "[build] ${to}"
    fi
done

if newer bin/test tools/testsuite.sl stdlib/*.sl build/l2c; then
    build/l2c tools/testsuite.sl --no-cache --temp-dir build/tools -o bin/test.new >/dev/null
    mv -f bin/test.new bin/test
    echo "[build] bin/test"
fi
