#!/usr/bin/env bash
# Makes l2s's seed again from selfhost/l2s.sl: selfhost/seed/l2s, the
# compiler a fresh checkout is built from (tools/bootstrap_l2s.sh), and
# selfhost/seed/l2s.asm, its assembly (--emit-asm of the same build), which
# nasm and ld make into the same compiler.
#
#   tools/refresh_seed.sh               # from selfhost/l2s (./build.sh's)
#   tools/refresh_seed.sh --from L2S    # from another l2s
#
# The compiler it starts from (selfhost/l2s, or --from's) builds l2s.sl to
# its fixed point, at -O3 as the build does (tools/bootstrap_l2s.sh); that
# fixed point is the new seed, and its --emit-asm the new assembly.  The
# new seed then builds l2s.sl once more, and must give itself.
#
# When: before selfhost/l2s.sl (or the stdlib it imports) uses syntax or a
# word the seed does not have.  Add the feature to l2s.sl first without
# using it, build (./build.sh), run this, commit the seed, then use the
# feature in l2s.sl.  The seed is not refreshed otherwise: an older seed
# builds the current l2s.sl, and test_seed checks that both of its forms
# still reach the fixed point.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FROM="${ROOT}/selfhost/l2s"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --from) FROM="$2"; shift 2 ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) echo "refresh_seed.sh: unknown option '$1' (--from, --help)" >&2; exit 2 ;;
    esac
done
if [[ ! -x "${FROM}" ]]; then
    echo "[error] no l2s at ${FROM} (./build.sh builds selfhost/l2s)" >&2
    exit 1
fi
cd "${ROOT}"
work="${ROOT}/build/seed_refresh"
rm -rf "${work}"
mkdir -p "${work}"
bash tools/bootstrap_l2s.sh --seed "${FROM}" -o "${work}/l2s" --stages "${work}/stages"
"${work}/l2s" selfhost/l2s.sl -O3 --no-cache --temp-dir "${work}/tmp" --emit-asm -o "${work}/l2s.asm" >/dev/null
# (the new seed builds itself)
"${work}/l2s" selfhost/l2s.sl -O3 --no-cache --temp-dir "${work}/tmp" -o "${work}/l2s.again" >/dev/null
if ! cmp -s "${work}/l2s" "${work}/l2s.again"; then
    echo "[error] the new seed does not build itself again (see ${work})" >&2
    exit 1
fi
mkdir -p selfhost/seed
install -m 755 "${work}/l2s" selfhost/seed/l2s
install -m 644 "${work}/l2s.asm" selfhost/seed/l2s.asm
rm -rf "${work}"
echo "[info] wrote selfhost/seed/l2s ($(wc -c < selfhost/seed/l2s) bytes) and selfhost/seed/l2s.asm ($(wc -c < selfhost/seed/l2s.asm) bytes)"
echo "[info] commit both: git add selfhost/seed/l2s selfhost/seed/l2s.asm"
