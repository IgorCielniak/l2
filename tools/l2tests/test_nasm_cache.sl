# The tests' nasm cache (tools/l2tests/nasm_cache.sl), before a nasm of the
# test's own (a script that lists its runs in log and writes its first
# line and its input into the object): what is taken from the store, what
# is not (another input, name, flag or nasm, a damaged entry, an input that
# reads something else), parallel runs and the store's limit; and, with the
# real nasm, the same object.
#
#   tools/l2tests/run.sh tools/l2tests/test_nasm_cache.sl

import ./tools_support.sl

global __nc_tool            # the cache this suite built (a path), or 0

# c/nasm the cache, real/nasm the script, sh/env.sh what to source for
# both: n ARGS runs the cache, "runs" counts the script's runs.
[*] -> [*]
word setup
    __nc_tool "l2tests/nasm_cache" _sup_tool drop
    "mkdir -p c real" sh-ok
    "cp '" __nc_tool @ dup strlen str_cat "' c/nasm" str_cat sh-ok
    "real/nasm" "#!/bin/sh
echo run >> \"$LOG\"
grep -q BAD \"$3\" && { echo warned >&2; }
grep -q FAIL \"$3\" && exit 3
o=; while [ $# -gt 0 ]; do case $1 in -o) o=$2; shift ;; *.asm) i=$1 ;; esac; shift; done
{ echo one; cat \"$i\"; head -c 20000 /dev/zero; echo end; } > \"$o\"
" write-scratch 2drop
    "env.sh" "LOG=$PWD/log; export LOG; : > log
PATH=$PWD/c:$PWD/real:$PATH; L2_NASM_CACHE_DIR=$PWD/store; export PATH L2_NASM_CACHE_DIR
unset NASMENV
runs() { echo \"$1 $(wc -l < log)\"; : > log; }
" write-scratch 2drop
    "chmod +x real/nasm; echo 'mov eax, 1' > a.asm; echo 'mov eax, 2' > b.asm" sh-ok
end

[*, script:ptr, script_len:int, expected:ptr | expected_len:int] -> [*]
word steps
    2swap ". ./env.sh\n" 2swap str_cat sh-ok
    out 2swap assert-str=
end

test "the same input gives the same object without nasm; anything else runs it"
    setup
    "nasm -f elf64 a.asm -o 1.o; runs first
nasm -f elf64 a.asm -o 2.o; runs again; cmp 1.o 2.o
nasm -f elf64 -o 3.o a.asm; runs output-first; cmp 1.o 3.o
nasm -f elf64 b.asm -o 4.o; runs other-text; grep -c 'eax, 2' 4.o
cp a.asm c.asm; nasm -f elf64 c.asm -o 5.o; runs other-name
nasm -f bin a.asm -o 6.o; nasm -f bin c.asm -o 7.o; runs bin-name
nasm -f elf64 -O1 a.asm -o 8.o; runs flag
nasm -f elf64 --before 'alignmode p6' a.asm -o 9.o; runs before
echo 'mov eax, 3' > a.asm; nasm -f elf64 a.asm -o 1.o; runs changed-text; grep -c 'eax, 3' 1.o
echo 'mov eax, 1' > a.asm; nasm -f elf64 a.asm -o 1.o; runs text-back; cmp 1.o 2.o
" "first 1\nagain 0\noutput-first 0\nother-text 1\n1\nother-name 1\nbin-name 1\nflag 1\nbefore 1\nchanged-text 1\n1\ntext-back 0\n" steps
end

test "another nasm, a damaged entry, NASMENV and no store"
    setup
    "nasm -f elf64 a.asm -o 1.o; runs first
sed -i 's/echo one/echo two/' real/nasm
nasm -f elf64 a.asm -o 2.o; runs new-nasm; grep -ac two 2.o
nasm -f elf64 a.asm -o 2.o; runs again
cp -p real/nasm other; mv other real/nasm; touch real/nasm
nasm -f elf64 a.asm -o 3.o; runs copied-nasm; cmp 2.o 3.o
rm store/.nasm-*; nasm -f elf64 a.asm -o 3.o; runs no-ids; cmp 2.o 3.o
for f in store/.nasm-*; do printf X > $f; done
nasm -f elf64 a.asm -o 3.o; runs bad-ids; cmp 2.o 3.o
for f in store/*; do printf X | dd of=$f bs=1 seek=30 conv=notrunc 2>/dev/null; done
nasm -f elf64 a.asm -o 3.o; runs damaged; cmp 2.o 3.o
for f in store/*; do : > $f; done
nasm -f elf64 a.asm -o 3.o; runs emptied; cmp 2.o 3.o
NASMENV=-g nasm -f elf64 a.asm -o 3.o; runs nasmenv
L2_NASM_CACHE_DIR= nasm -f elf64 a.asm -o 3.o; runs no-store
nasm -f elf64 -l x.lst a.asm -o 3.o; runs listing
" "first 1\nnew-nasm 1\n1\nagain 0\ncopied-nasm 0\nno-ids 0\nbad-ids 0\ndamaged 1\nemptied 1\nnasmenv 1\nno-store 1\nlisting 1\n" steps
end

test "a run that fails, prints, or whose input reads something else is not kept"
    setup
    "echo '; FAIL' > f.asm; nasm -f elf64 f.asm -o f.o; echo $?; nasm -f elf64 f.asm -o f.o; echo $?; runs failed
echo '; BAD' > w.asm; nasm -f elf64 w.asm -o w.o 2>&1; nasm -f elf64 w.asm -o w.o 2>&1; runs warned
for t in 'incbin \"x\"' '  INCBIN \"x\"' '%include \"x\"' '%Include \"x\"' 'dq __TIME__' 'db __?FILE?__' 'db %!HOME' '%depend \"x\"'; do
echo \"$t\" > r.asm; nasm -f elf64 r.asm -o r.o; nasm -f elf64 r.asm -o r.o; done; runs reads-more
echo 'call w___time_utc ; include' > r.asm; nasm -f elf64 r.asm -o r.o; nasm -f elf64 r.asm -o r.o; runs only-names
" "3\n3\nfailed 2\nwarned\nwarned\nwarned 2\nreads-more 16\nonly-names 1\n" steps
end

test "parallel runs, and the store kept under its limit"
    setup
    "for i in $(seq 40); do nasm -f elf64 a.asm -o p$i.o & done; wait
for i in $(seq 40); do cmp p1.o p$i.o || echo differ; done; ls store | wc -l
L2_NASM_CACHE_MB=1 L2_NASM_CACHE_TRIM=1; export L2_NASM_CACHE_MB L2_NASM_CACHE_TRIM
: > log
for i in $(seq 40); do seq $i 10000 > l$i.asm; nasm -f elf64 l$i.asm -o l.o; nasm -f elf64 a.asm -o m.o; done; runs stored
[ $(du -sk store | cut -f1) -le 1100 ] && echo bounded
nasm -f elf64 l40.asm -o m.o; cmp l.o m.o; runs newest
nasm -f elf64 a.asm -o m.o; runs just-used
nasm -f elf64 l1.asm -o m.o; runs oldest
" "1\nstored 40\nbounded\nnewest 0\njust-used 0\noldest 1\n" steps
end

test "the real nasm's object"
    "nasm" have? not if "needs nasm" skip-test end
    setup
    "h.sl" "import stdlib.sl\nword main \"hi\" puts 0 end\n" write-scratch 2drop
    "h.sl --artifact obj --emit-asm -o h.asm" comp ok
    # (the PATH's first nasm may be the matrix's cache, with a store of its
    # own: the entries are counted without it)
    "rm real/nasm; PATH=$(echo \"$PATH\" | tr : '\\n' | grep -v l2tests/nasm-cache | paste -sd:); nasm -f elf64 --before '%use smartalign' h.asm -o r.o
. ./env.sh; for i in 1 2; do nasm -f elf64 --before '%use smartalign' h.asm -o $i.o; cmp r.o $i.o; done; ls store | wc -l" sh-ok
    out "1\n" assert-str=
end

test "a cache before another one: each runs the one after it"
    setup
    "mkdir -p d; cp c/nasm d/nasm; echo >> d/nasm; PATH=$PWD/d:$PATH; export PATH
nasm -f elf64 a.asm -o 1.o; runs first; nasm -f elf64 a.asm -o 2.o; runs again; cmp 1.o 2.o
sed -i 's/echo one/echo two/' real/nasm
nasm -f elf64 a.asm -o 3.o; runs new-nasm; grep -ac two 3.o
L2_NASM_CACHE_DIR= nasm -f elf64 a.asm -o 4.o; runs no-store; cmp 3.o 4.o
" "first 1\nagain 0\nnew-nasm 1\n1\nno-store 1\n" steps
end
