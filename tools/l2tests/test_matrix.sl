# The matrix (tools/matrix.sl) and the corpus runner (tools/l2test.sl):
#
# * --changed, in a repository of its own whose suites are shell scripts:
#   what is left out and when, what is said of it, and which runs record
#   the commit a suite passed at;
# * tools/build_l2_lib.sh --update, the matrix's build of the libraries;
# * l2test: a program that fails, and the CPU time in its summary.
#
#   tools/l2tests/run.sh tools/l2tests/test_matrix.sl

import ./tools_support.sl

global __mx_tool            # the matrix this suite built (a path), or 0
global __lt_tool            # the corpus runner this suite built, or 0

#repo [*] -> [*]
# A repository r in the scratch directory with the files the matrix needs:
# its build scripts do nothing, each suite passes unless there is a file
# fail (r/ran lists those that ran), and one commit holds it all.
word repo
    __mx_tool "matrix" _sup_tool drop
    "r.sh" "set -e
mkdir -p r/tools/l2tests r/selfhost r/stdlib r/libs r/tests r/build/l2tests
cd r
printf 'build/\\nran\\nfail\\nselfhost/l2s\\n' > .gitignore
echo true > tools/build_l2_lib.sh
cat > tools/l2tests/run.sh <<'X'
[ \"$1\" = --build-only ] && exit 0
echo \"$1 large=$L2_OWN_ASM_LARGE store=$L2_NASM_CACHE_DIR nasm=$(command -v nasm) corpus=$L2_CORPUS_JOBS changed=$L2_CHANGED\" >> ran
[ ! -e fail ]
X
cat > build/l2tests/l2test <<'X'
#!/bin/sh
echo \"l2test $L2_BACKEND$(printf ' [%s]' \"$@\")\" >> ran
[ ! -e fail ]
X
chmod +x build/l2tests/l2test
for f in tools/lev.sl tools/l2test.sl tools/l2tests/test_lev.sl tools/l2tests/test_seed.sl \\
    tools/l2tests/test_other.sl tools/l2tests/test_own_asm.sl selfhost/l2s.sl stdlib/core.sl libs/text.sl tests/a.sl; do echo \"# $f\" > $f; done
printf 'a\\n# ---- The own assembler and ELF writer (x) ---\\nb\\n# ---- The frame table (y)\\nc\\n' > selfhost/l2s.sl
echo l2s > selfhost/l2s
git init -q . && git config user.email t && git config user.name t
git add . && git commit -qm one
" write-scratch 2drop
    "sh r.sh" sh-ok
    "cp '" __mx_tool @ dup strlen str_cat "' r/build/l2matrix" str_cat sh-ok
end

#matrix [*, args | args_len] -> [*]
# The matrix of r with the arguments; r/ran is then what it ran.
word matrix
    "cd r && rm -f ran && env -u L2_BACKEND -u L2C -u L2_LIB -u L2_LIB_STATIC -u L2_NASM_CACHE_DIR build/l2matrix -j 2 " 2swap str_cat sh
end

#ran? [*, text | len] -> [* | flag]
# Whether the last matrix ran a suite whose command has the text.
word ran? "r/ran" read-scratch 2swap contains? end

test "--changed: a slow suite is left out until a file it depends on changes"
    "git" have? not if "needs git" skip-test end
    repo
    # (nothing recorded: everything runs, and is recorded)
    "--changed" matrix ok
    out "[RUNS ] L2: tools/l2tests/test_lev.sl: no commit is recorded that it passed at" assert-contains
    "test_lev" ran? assert-true "test_seed" ran? assert-true "l2test nasm" ran? assert-true
    # (nothing changed: the four are left out, each with its line; the others run)
    "--changed" matrix ok
    out "[SKIP ] L2: tools/l2tests/test_lev.sl: it passed at " assert-contains
    out "[SKIP ] L2: tools/l2tests/test_seed.sl: it passed at " assert-contains
    out "[SKIP ] l2s nasm backend: it passed at " assert-contains
    out "[SKIP ] l2s -O3 nasm backend: it passed at " assert-contains
    out ", 4 left out (--changed)" assert-contains
    "test_lev" ran? assert-false "test_seed" ran? assert-false "l2test nasm" ran? assert-false
    "test_other" ran? assert-true "--leak-check" ran? assert-true
    # (without the option all run)
    "" matrix ok
    out "SKIP" assert-not-contains out "left out" assert-not-contains
    "test_lev" ran? assert-true "test_seed" ran? assert-true "l2test nasm" ran? assert-true
    # (a commit of a file of lev's alone)
    "cd r && echo 2 >> libs/text.sl && git commit -qam two" sh-ok
    "--changed" matrix ok
    out "[RUNS ] L2: tools/l2tests/test_lev.sl: libs/text.sl differs from " assert-contains
    out "[SKIP ] L2: tools/l2tests/test_seed.sl: " assert-contains
    out "[RUNS ] l2s nasm backend: libs/text.sl differs from " assert-contains
    "test_lev" ran? assert-true "test_seed" ran? assert-false
    # (a file git does not track yet counts)
    "touch r/tests/new.sl" sh-ok
    "--changed" matrix ok
    out "[RUNS ] l2s nasm backend: tests/new.sl differs from " assert-contains
    out "[SKIP ] L2: tools/l2tests/test_lev.sl: " assert-contains
end

test "--changed: what does not count as passing at a commit"
    "git" have? not if "needs git" skip-test end
    repo
    # (changes not committed: it passes, but at no commit)
    "echo 2 >> r/tools/lev.sl" sh-ok
    "--changed" matrix ok "--changed" matrix ok
    out "[RUNS ] L2: tools/l2tests/test_lev.sl: no commit is recorded" assert-contains
    out "[SKIP ] L2: tools/l2tests/test_seed.sl: " assert-contains
    "cd r && git commit -qam two" sh-ok
    "--changed" matrix ok "--changed" matrix ok
    out "[SKIP ] L2: tools/l2tests/test_lev.sl: " assert-contains
    # (a compiler older than its sources)
    "cd r && echo 2 >> stdlib/core.sl && git commit -qam three && touch -d @1000 selfhost/l2s" sh-ok
    "--changed" matrix ok "--changed" matrix ok
    out "[RUNS ] L2: tools/l2tests/test_seed.sl: stdlib/core.sl differs from " assert-contains
    "touch r/selfhost/l2s && find r/selfhost r/stdlib -name '*.sl' -exec touch -d @1000 {} +" sh-ok
    # (another configuration: neither left out nor recorded)
    "--changed" matrix ok
    "cd r && rm ran && L2_BACKEND=nasm build/l2matrix --changed" sh ok
    out "[RUNS ] L2: tools/l2tests/test_seed.sl: L2_BACKEND=nasm is set" assert-contains
    "test_seed" ran? assert-true
    # (a failure in a full run takes the record away)
    "--changed" matrix ok
    out "[SKIP ] L2: tools/l2tests/test_seed.sl: " assert-contains
    "touch r/fail" sh-ok
    "" matrix code 1 assert=
    "rm r/fail" sh-ok
    "--changed" matrix ok
    out "[RUNS ] L2: tools/l2tests/test_seed.sl: no commit is recorded" assert-contains
    # (the worktrees share the records)
    "cd r && git worktree add -q ../w && cp -r build selfhost ../w/ && cd ../w && build/l2matrix --changed" sh ok
    out "[SKIP ] L2: tools/l2tests/test_seed.sl: " assert-contains
end

test "build_l2_lib.sh --update: the libraries built only when older than what they are built from"
    "u.sh" "set -e
mkdir -p u/tools u/selfhost u/stdlib && cd u
cp \"$1\" tools/build_l2_lib.sh
echo 'echo built >> log; mkdir -p build; echo a > build/libl2s.a; echo live > build/libl2s-live.a; echo so > build/libl2s.so' > tools/build_libl2s.sh
echo x > selfhost/l2s; chmod +x selfhost/l2s; echo x > selfhost/l2s.sl; echo x > stdlib/core.sl
find tools selfhost stdlib -type f -exec touch -d @1000 {} +
u() { bash tools/build_l2_lib.sh --update > out; echo \"$1 $(wc -l < log)\"; }
u new; u again
touch stdlib/core.sl; u stdlib; touch -d @1000 stdlib/core.sl
touch selfhost/l2s; u l2s; touch -d @1000 selfhost/l2s; u again
echo b > build/libl2s.a; touch -d @2000 build/libl2.a; u uncopied
rm build/libl2.so; u missing; u again
bash tools/build_l2_lib.sh > out; echo \"always $(wc -l < log)\"
" write-scratch 2drop
    "sh u.sh '" "tools/build_l2_lib.sh" root-path str_cat "'" str_cat sh-ok
    out "new 1\nagain 1\nstdlib 2\nl2s 3\nagain 3\nuncopied 4\nmissing 5\nagain 5\nalways 6\n" assert-str=
end

test "--changed: test_own_asm without its largest objects until the assembler changes"
    "git" have? not if "needs git" skip-test end
    repo
    "--changed --only own_asm" matrix ok
    out "[RUNS ] test_own_asm's largest objects: no commit is recorded" assert-contains
    "test_own_asm.sl large= " ran? assert-true
    # (code around the assembler changes: they are left out, the rest runs)
    "cd r && sed -i 's/^a$/a2/; s/^c$/c2/' selfhost/l2s.sl && git commit -qam two" sh-ok
    "--changed --only own_asm" matrix ok
    out "[SKIP ] test_own_asm's largest objects: it passed at " assert-contains
    "test_own_asm.sl large=0 " ran? assert-true
    # (a complete run has them)
    "--only own_asm" matrix ok
    "test_own_asm.sl large= " ran? assert-true
    # (the assembler changes; a run without them passing would not count)
    "cd r && sed -i 's/^b$/b2/' selfhost/l2s.sl && git commit -qam three" sh-ok
    "--changed --only own_asm" matrix ok
    out "[RUNS ] test_own_asm's largest objects: the own assembler (in selfhost/l2s.sl) differs from " assert-contains
    "test_own_asm.sl large= " ran? assert-true
    # (the encoder's tables, and headings that are not found)
    "cd r && echo t > selfhost/l2s_ssa_c.sl" sh-ok
    "--changed --only own_asm" matrix ok
    out "largest objects: selfhost/l2s_ssa_c.sl differs from " assert-contains
    "cd r && rm selfhost/l2s_ssa_c.sl && sed -i 's/frame table/frames/' selfhost/l2s.sl" sh-ok
    "--changed --only own_asm" matrix ok
    out "[RUNS ] test_own_asm's largest objects: the own assembler" assert-contains
end

test "the suites' nasm is the cache, with one store for the worktrees, unless --no-cache"
    "git" have? not if "needs git" skip-test end
    "nasm" have? not if "needs nasm" skip-test end
    repo
    "ln -s \"$(command -v nasm)\" r/build/l2tests/nasm_cache" sh-ok
    "--only test_other" matrix ok
    "store=" "r/.git/l2-nasm-cache nasm=" scratch-path str_cat "r/build/l2tests/nasm-cache/nasm" scratch-path str_cat
    ran? assert-true
    "--no-cache --only test_other" matrix ok
    # (nor the PATH's: this suite's own may have the cache first)
    "store= nasm=" ran? assert-true "nasm=" "r/build/l2tests/nasm-cache" scratch-path str_cat ran? assert-false
end

test "what the suites are told: the corpus's jobs in the run, --changed"
    "git" have? not if "needs git" skip-test end
    repo
    "" matrix ok "corpus=1 changed=\n" ran? assert-true
    # (the nasm backend's left out by --changed: it passed)
    "--changed" matrix ok "l2test nasm" ran? assert-false "corpus=1 changed=1\n" ran? assert-true
    "--only runtime --only test_other" matrix ok "corpus= changed=\n" ran? assert-true "corpus=1" ran? assert-false
end

test "a suite's compiler flags are one argument of l2test, its own options others"
    "git" have? not if "needs git" skip-test end
    repo
    "--only check" matrix ok
    " [--flags=--check-memory --check-overflow] " ran? assert-true
    " [--flags=--check-overflow] " ran? assert-true
    " [--flags=-O3 --check-overflow] " ran? assert-true
    " [--leak-check] " ran? assert-true
    " [--flags=-O3] [--leak-check] " ran? assert-true
end

test "l2test: a failing program, the CPU time of building and running"
    __lt_tool "l2test" _sup_tool drop
    "mkdir -p c" sh-ok
    "c/good.sl" "import stdlib.sl\nword main \"hi\" puts 0 end\n" write-scratch 2drop
    "c/good.expected" "hi\n" write-scratch 2drop
    "c/bad.sl" "import stdlib.sl\nword main \"no\" puts 0 end\n" write-scratch 2drop
    "c/bad.expected" "hi\n" write-scratch 2drop
    __lt_tool @ dup strlen cmd_new "--root" cmd_arg root cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
    "--no-compile-examples" cmd_arg "--tests-dir" cmd_arg "c" scratch-path cmd_arg
    "--build-dir" cmd_arg "b" scratch-path cmd_arg "/c/" cmd_arg run
    code 1 assert=
    out "Total: 2, passed: 1, updated: 0, skipped: 0, failed: 1\n" assert-contains
    out "\nCPU: [0-9]+\\.[0-9][0-9]s building, [0-9]+\\.[0-9][0-9]s running\n" assert-match
end
