# The repository's build script (build.sl, run by ./build.sh) in a small
# tree of its own, with a stand-in for l2s: which targets run after which
# change, l2s built from the seed to its fixed point, the options, and the
# scripts and make targets that hand over to it.
#
# The stand-in l2s writes "BUILDER SOURCE" to the file log for each compile,
# BUILDER the first line of its own text after #!, and for --build runs the
# real program of build.sl, compiled once.  Its build of l2s.sl is itself
# without the seed's mark, so the second stage is the fixed point.
#
#   selfhost/l2s tools/l2tests/test_repo_build.sl -o build/l2tests/test_repo_build
#   build/l2tests/test_repo_build

import ./tools_support.sl

# The tree t in the scratch directory: build.sl's program, the scripts, the
# stand-in as the seed, and an empty file for each source.
[*] -> [*]
word tree
    compiler-path cmd_new "build.sl" root-path cmd_arg "-o" cmd_arg "program" scratch-path cmd_arg run ok
    "seed" "#!/bin/sh
#seed
by=$(sed -n '2s/^#//p' \"$0\")
[ \"$1\" = --build ] && { while [ \"$1\" != -- ]; do shift; done; shift; L2S=$0 exec ../program \"$@\"; }
out=; src=
while [ $# -gt 0 ]; do
    case \"$1\" in
    -o) out=$2; shift ;;
    --temp-dir|--time-report|--time-report-format|--diagnostics-format|--artifact|-I|-D|-l|-W) shift ;;
    *.sl) src=$1 ;;
    esac
    shift
done
echo \"$by ${src##*/}\" >> log
[ \"$src\" = \"$FAIL\" ] && exit 1
case \"$src\" in
*/l2s.sl) sed '2s/.*/#l2s/' \"$0\" > \"$out\" ;;
*/matrix.sl) printf '#!/bin/sh\\necho matrix \"$@\"\\nexit 3\\n' > \"$out\" ;;
*) echo \"$src\" > \"$out\" ;;
esac
chmod 755 \"$out\"
echo \"[info] built $out\"
" write-scratch 493 chmod ignore
    "mkdir -p t/selfhost/seed t/stdlib/meta t/libs t/tools && mv seed t/selfhost/seed/l2s && cd t && cp '" root str_cat
    "'/build.sh . && cp '" str_cat root str_cat "'/tools/build_*.sh '" str_cat root str_cat
    "'/tools/bootstrap_l2s.sh tools/ && touch selfhost/l2s.sl selfhost/libl2s.sl selfhost/libl2s_live.sl stdlib/core.sl stdlib/meta/default.sl" str_cat
    " && for f in l2fmt l2cov l2prof l2fuzz l2lsp l2docs lev lev_debug lev_ctdebug lev_prof lev_live lev_extract lev_repeat lev_rewrite lev_learn lev_hex l2db l2db_ct l2db_record l2db_rthreads l2merge l2extract l2rewrite l2learn l2bisect l2stress l2fail l2reduce l2upgrade l2top l2dbview l2mux l2find l2doctor l2 migrate asm_same matrix l2package gen_man testsuite bench_compile bench_runtime bench_sqlite bench_history; do touch tools/$f.sl; done" str_cat
    " && for f in l2fmt l2cov l2prof elf l2lsp l2extract l2repeat l2rewrite l2learn lsp tui text tui_ev tui_table tui_chart proc bpf bpf_code bpf_net l2top_net l2cache l2leftovers l2top l2top_history dbview vt mux mux_layout mux_keys mux_format mux_copy mux_draw mux_cmd mux_loop mux_net formats l2editor; do touch libs/$f.sl; done" str_cat
    # (what a program imports is found: a library's library too)
    " && echo 'import l2fmt.sl' > tools/l2fmt.sl && echo 'import  l2lsp.sl' > tools/l2lsp.sl && echo '    import l2fmt.sl as f' > libs/l2lsp.sl" str_cat
    " && printf '# import l2fmt.sl\\nimport ./lev_hex.sl\\nimport nosuch.sl\\n' > tools/lev.sl && echo 'import \"l2lsp.sl\"' > tools/lev_hex.sl" str_cat
    " && echo 'import meta/options.sl' > selfhost/l2s.sl && echo 'import compiler_options.sl' > stdlib/meta/options.sl && touch stdlib/meta/compiler_options.sl" str_cat
    " && find . -exec touch -h -d @1000 {} + && touch build.sl -d @1000" str_cat
    sh-ok
end

# Runs the shell command in the tree, the log empty before it.
[*, command:ptr | command_len:int] -> [*]
word in-tree
    let a n in "cd t && rm -f log && { " a n str_cat "; }" str_cat sh end
end

# The last command exited with 0 and the lines "[build] NAME" for the names,
# in this order, are all it printed.
[*, names:ptr | names_len:int] -> [*]
word built
    split_ws
    let l in
        ok
        "" l strlist_len for i in "[build] " str_cat l i strlist_get str_cat "\n" str_cat end
        out 2swap assert-str=
    end
end

const TOOLS "l2fmt l2cov l2prof l2fuzz l2lsp l2docs lev l2db l2merge l2extract l2rewrite l2learn l2bisect l2stress l2fail l2reduce l2upgrade l2top l2dbview l2mux l2find l2doctor l2 l2migrate asm_same l2matrix l2package gen_man"
const BIN "bin/l2s bin/lev bin/l2db bin/test"

# What building l2s here prints.
[*] -> [*, addr:ptr | len:int]
word stages "[build] l2s\n[build] l2s: stage 1 with the seed\n[build] l2s: stage 2 with stage 1\n" end

test "a fresh tree, then only what changed"
    tree
    "./build.sh -j 1" in-tree
    code 0 assert=
    out stages assert-starts-with
    out "[build] libl2s\n[build] libs\n[build] l2fmt\n" assert-contains
    out "[build] bin/test\n" assert-ends-with
    # (the seed builds l2s alone, and l2s all else)
    "t/log" read-scratch
    let l n in l n "seed l2s.sl\nl2s l2s.sl\n" assert-starts-with l 5 + n 5 - "seed" assert-not-contains end
    "head -2 selfhost/l2s | tail -1; ls bin; ls -d build/l2s_stages; readlink build/libl2eval.a" in-tree
    out "#l2s\nl2db\nl2s\nlev\ntest\nlibl2.a\n" assert-contains
    out "l2s_stages" assert-not-contains
    "t/build/libl2s/l2s_root.sl" read-scratch
    "[*] -> [* | dir:str]\nword l2s-root-dir \"" "t" scratch-path realpath drop str_cat "/\" end\n" str_cat assert-str=
    "./build.sh" in-tree
    ok out "[build] all is up to date\n" assert-str=
    "t/log" scratch-path exists? assert-false
    # (a library file: the programs that import it, and lev's copy)
    "touch libs/l2fmt.sl && ./build.sh" in-tree
    "l2fmt l2lsp lev bin/lev" built
    "t/log" read-scratch "l2s l2fmt.sl" assert-contains
    "touch tools/matrix.sl && ./build.sh l2matrix l2fmt" in-tree
    ok out "[build] l2matrix\n[build] l2fmt is up to date\n" assert-str=
    # (a tool in stdlib/meta: every program, not l2s)
    "touch stdlib/meta/default.sl && ./build.sh" in-tree
    "libl2s libs " TOOLS str_cat " " str_cat BIN str_cat built
    # (what l2s takes from there: all of it)
    "touch stdlib/meta/compiler_options.sl && ./build.sh" in-tree
    ok out stages assert-starts-with
    # (the sources of l2s: all of it)
    "touch selfhost/l2s.sl && ./build.sh" in-tree
    ok out stages assert-starts-with
    "t/log" read-scratch "seed l2s.sl\nl2s l2s.sl\nl2s libl2s" assert-starts-with
    # (missing files)
    "rm build/l2cov bin/lev && ./build.sh" in-tree
    "l2cov bin/lev" built
    "./build.sh -f l2cov" in-tree
    ok out stages "[build] l2cov\n" str_cat assert-str=
end

test "the options, and the arguments of the programs it runs"
    tree
    "./build.sh all bench > /dev/null && ./build.sh matrix -- -j 8 --only 'a b'" in-tree
    code 3 assert= out "[build] matrix\nmatrix -j 8 --only a b\n" assert-str=
    err "build: target matrix failed (status 3)\n" assert-str=
    # (KEEP=1: l2s as it is)
    "touch selfhost/l2s.sl && ./build.sh KEEP=1 lev" in-tree
    ok out "[build] libl2s\n[build] libs\n[build] lev\n" assert-str=
    # (L2S=: another compiler, and selfhost/l2s left alone)
    "sed '2s/.*/#other/' selfhost/l2s > other && chmod 755 other && ./build.sh L2S=other l2fmt && cat log" in-tree
    ok out "[build] l2fmt\nother l2fmt.sl\n" assert-str=
    # (one that fails stops the build)
    "touch tools/l2db.sl; FAIL=tools/l2db.sl ./build.sh KEEP=1 l2db bin" in-tree
    code 1 assert= out "[build] l2db\n" assert-str= err "l2db" assert-contains
    "./build.sh --force-it" in-tree
    code 2 assert= err "unknown option '--force-it'" assert-contains
    "./build.sh PREFX=/x install" in-tree
    code 2 assert= err "build: no option 'PREFX=/x'\n" assert-str= out "" assert-str=
    "./build.sh nosuch" in-tree
    code 2 assert= err "build: no target 'nosuch'\n" assert-str=
    "./build.sh --help" in-tree
    ok out "usage: ./build.sh" assert-starts-with
    # (each target --help and --list name)
    "./build.sh --list" in-tree
    ok
    "all l2s libs libl2s-full bench man test matrix install uninstall clean " TOOLS str_cat split_ws
    let l in l strlist_len for i in "\n" out str_cat "\n" l i strlist_get str_cat "\n" str_cat assert-contains end end
end

test "the scripts hand over to it"
    tree
    "bash tools/build_l2_lib.sh --update" in-tree
    ok out stages "[build] libl2s\n[build] libs\n" str_cat assert-str=
    "touch selfhost/libl2s.sl; bash tools/build_l2_lib.sh --update" in-tree
    "libl2s libs" built
    "bash tools/build_l2_lib.sh --update" in-tree
    ok out "[build] libs is up to date\n" assert-str=
    "bash tools/build_l2_lib.sh" in-tree
    ok out "[build] l2s is up to date\n[build] libl2s\n[build] libs\n" assert-str=
    "bash tools/build_l2_lib.sh --rebuild" in-tree
    ok out stages "[build] libl2s\n[build] libs\n" str_cat assert-str=
    "cd tools && L2S=../selfhost/l2s L2S_OUT=../out L2S_ROOT=/else bash build_libl2s.sh && cd .. && ls out && cat out/libl2s/l2s_root.sl" in-tree
    ok out "[build] libl2s\nlibl2s\nlibl2s-live.a\nlibl2s.a\nlibl2s.so\n[*] -> [* | dir:str]\nword l2s-root-dir \"/else/\" end\n" assert-str=
    "bash tools/build_libl2s.sh --full && ls build/libl2s-full.a" in-tree
    ok out "[build] libl2s-full\nbuild/libl2s-full.a\n" assert-str=
    "cp selfhost/seed/l2s s && bash tools/bootstrap_l2s.sh --seed s -o o/l2s --stages st && ls o st && cmp o/l2s selfhost/l2s" in-tree
    ok out stages assert-starts-with out "l2s1\nl2s2\n" assert-contains
end
