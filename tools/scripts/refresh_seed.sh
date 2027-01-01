#!/usr/bin/env bash
# Makes l2s's seed again from selfhost/l2s.sl: selfhost/seed/l2s, the
# compiler a fresh checkout is built from (tools/scripts/bootstrap_l2s.sh), and
# selfhost/seed/l2s.asm, its assembly (--emit-asm of the same build), which
# nasm and ld make into the same compiler.
#
#   tools/scripts/refresh_seed.sh               # from selfhost/l2s (./build.sh's)
#   tools/scripts/refresh_seed.sh --from L2S    # from another l2s
#   tools/scripts/refresh_seed.sh --force       # although the seed still does
#
# A seed that still builds l2s.sl and reads build.sl is left as it is: each
# new one adds some 3 MB to the repository for good.
#
# The compiler it starts from (selfhost/l2s, or --from's) builds l2s.sl to
# its fixed point, at -O3 as the build does (tools/scripts/bootstrap_l2s.sh); that
# fixed point is the new seed, and its --emit-asm the new assembly.  The
# new seed then builds l2s.sl once more, and must give itself.
#
# The assembly alone makes the seed again (to audit it, or where the
# executable is not trusted): nasm and ld, as test_seed checks,
#
#   nasm -O1 -f elf64 --before '%use smartalign' --before 'alignmode p6' \
#       -o l2s.o selfhost/seed/l2s.asm && ld -z noexecstack -o l2s l2s.o
#
# (-O1: conditional jumps in their long form; nasm's passes that shorten
# them take some twenty minutes on the whole file).  The executable is
# larger than the seed, and builds l2s.sl byte for byte as the seed does.
#
# When: selfhost/l2s.sl (or the stdlib it imports) is to use syntax or a
# word the seed does not have.  Add it to l2s.sl first without using it and
# build (./build.sh: the old seed still builds that); then use it in l2s.sl,
# run this (the l2s just built knows it), and commit the seed with the
# change.  test_seed checks that both of the seed's forms still reach the
# fixed point.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FROM="${ROOT}/selfhost/l2s"
FORCE=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --from) FROM="$2"; shift 2 ;;
        --force) FORCE=1; shift ;;
        -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
        *) echo "refresh_seed.sh: unknown option '$1' (--from, --force, --help)" >&2; exit 2 ;;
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
SEED="${ROOT}/selfhost/seed/l2s"
if [[ ${FORCE} = 0 && -x "${SEED}" ]] \
    && "${SEED}" selfhost/l2s.sl -O3 --no-cache -W no-kinds --temp-dir "${work}/tmp" -o "${work}/old" >/dev/null 2>&1 \
    && "${SEED}" --build . -W no-kinds -- --list >/dev/null 2>&1; then
    rm -rf "${work}"
    echo "[info] the seed still builds the compiler: no new one is needed (--force makes one)"
    exit 0
fi
bash tools/scripts/bootstrap_l2s.sh --seed "${FROM}" -o "${work}/l2s" --stages "${work}/stages"
"${work}/l2s" selfhost/l2s.sl -O3 --no-cache --temp-dir "${work}/tmp" --emit-asm -o "${work}/l2s.asm" >/dev/null
# (the new seed builds itself)
"${work}/l2s" selfhost/l2s.sl -O3 --no-cache --temp-dir "${work}/tmp" -o "${work}/l2s.again" >/dev/null
if ! cmp -s "${work}/l2s" "${work}/l2s.again"; then
    echo "[error] the new seed does not build itself again (see ${work})" >&2
    exit 1
fi
mkdir -p selfhost/seed
install -m 755 "${work}/l2s" selfhost/seed/l2s
# (the files it embeds are written out in it: it is whole without them, wherever it lies)
while IFS= read -r line || [[ -n "${line}" ]]; do
    if [[ "${line}" =~ ^\ *incbin\ \"(.*)\",\ *([0-9]+),\ *([0-9]+) ]]; then
        od -An -v -tu1 -j "${BASH_REMATCH[2]}" -N "${BASH_REMATCH[3]}" "${BASH_REMATCH[1]}" \
            | sed 's/^ */    db /; s/  */, /g; s/^, db, /    db /'
    else
        printf '%s\n' "${line}"
    fi
done < <(grep '^ *incbin ' "${work}/l2s.asm") > "${work}/embedded"
awk -v from="${work}/embedded" '
    /^ *incbin / { n = $0; sub(/^[^,]*, *[0-9]+, */, "", n); n += 0
        while (n > 0 && (getline l < from) > 0) { print l; n -= gsub(/,/, ",", l) + 1 }
        next }
    { print }' "${work}/l2s.asm" > selfhost/seed/l2s.asm
chmod 644 selfhost/seed/l2s.asm
rm -rf "${work}"
echo "[info] wrote selfhost/seed/l2s ($(wc -c < selfhost/seed/l2s) bytes) and selfhost/seed/l2s.asm ($(wc -c < selfhost/seed/l2s.asm) bytes)"
echo "[info] commit both: git add selfhost/seed/l2s selfhost/seed/l2s.asm"
