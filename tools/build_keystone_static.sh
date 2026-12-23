#!/usr/bin/env bash
# Build keystone as a static library, tools/vendor/libkeystone.a, from its
# source (x86 only).  With it, l2s links keystone into the helper that
# assembles its compile-time :asm words (and `make l2c` into the retired
# l2c), so neither loads libkeystone.so at run time.
#
# Keystone is GPLv2: a binary that links it is a combined work under the
# GPL.  The library is built here, not kept in the repository.
#
# Needs git, a C++ compiler and python3 (cmake and ninja are installed into
# a temporary virtualenv when they are not on the PATH).
#
# Env vars:
#   KS_REPO     the keystone repository (default: GitHub's)
#   KS_COMMIT   the commit built (default: the one tested with l2)
#   FORCE=1     build again even if the library is there

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VENDOR_DIR="${ROOT_DIR}/tools/vendor"
OUT_A="${VENDOR_DIR}/libkeystone.a"

: "${KS_REPO:=https://github.com/keystone-engine/keystone.git}"
: "${KS_COMMIT:=0d9567f08c0c23e8f604b2cad3d49450c93cfb40}"

if [[ -f "${OUT_A}" && "${FORCE:-0}" != "1" ]]; then
    echo "[info] static keystone already present: ${OUT_A}"
    exit 0
fi

mkdir -p "${VENDOR_DIR}"
tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

if ! command -v cmake >/dev/null || ! command -v ninja >/dev/null; then
    echo "[info] installing cmake and ninja into a temporary virtualenv"
    python3 -m venv "${tmpdir}/venv"
    "${tmpdir}/venv/bin/pip" install -q cmake ninja
    export PATH="${tmpdir}/venv/bin:${PATH}"
fi

echo "[info] fetching keystone ${KS_COMMIT}"
git init -q "${tmpdir}/src"
git -C "${tmpdir}/src" fetch -q --depth 1 "${KS_REPO}" "${KS_COMMIT}"
git -C "${tmpdir}/src" checkout -q FETCH_HEAD

echo "[info] building"
cmake -S "${tmpdir}/src" -B "${tmpdir}/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF -DBUILD_LIBS_ONLY=1 -DLLVM_TARGETS_TO_BUILD=X86 \
    -DCMAKE_POSITION_INDEPENDENT_CODE=ON >/dev/null
ninja -C "${tmpdir}/build" >/dev/null

cp "${tmpdir}/build/llvm/lib/libkeystone.a" "${OUT_A}"
echo "[info] built ${OUT_A}"
