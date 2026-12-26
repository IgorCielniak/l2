# `./build.sh install` into a prefix in the scratch directory: the installed
# l2s and l2 compile and run a program from another directory (finding the
# installed stdlib), the installed tools run (the documentation explorer
# finding the installed texts), pkg-config describes libl2, the man pages
# are there, and `./build.sh uninstall` removes everything it installed.
#
# The install is selfhost/l2s and l2s's libl2 (built for the prefix in
# build/install), whatever the target.
#
#   selfhost/l2s tools/l2tests/test_install.sl -o build/l2tests/test_install
#   build/l2tests/test_install

import ./tools_support.sl

#build [*, target, target_len, prefix | prefix_len] -> [*]
# Runs `./build.sh TARGET PREFIX=prefix`, with selfhost/l2s as it is.
word build
    let t tn p pn in
        "build.sh" root-path cmd_new "KEEP=1" cmd_arg t tn cmd_arg "PREFIX=" p pn str_cat cmd_arg
        1200000 cmd_timeout run
    end
end

@timeout 1800000
test "build.sh install and uninstall"
    "prefix" scratch-path
    let p pn in
        "install" p pn build ok
        "bin/l2 bin/l2s share/l2/l2s lib/libl2.a lib/libl2.so lib/pkgconfig/libl2.pc include/l2.h share/man/man1/l2s.1 share/man/man1/l2.1 share/l2/stdlib/stdlib.sl share/l2/tools/l2fmt share/l2/tools/l2cov share/l2/tools/l2prof share/l2/tools/l2fuzz share/l2/tools/l2lsp share/l2/tools/l2docs share/l2/tools/lev share/l2/tools/l2db share/l2/tools/l2merge share/l2/tools/l2extract share/l2/tools/l2rewrite share/l2/tools/l2learn share/l2/docs/README.md share/l2/docs/reference/README.md share/l2/docs/reference/compile_time_api.md share/l2/docs/faq.md share/l2/docs/philosophy.md share/l2/docs/tutorials/getting_started.md share/l2/LICENSE share/l2/editors/vim/plugin/l2.vim"
        split_ws
        let files in
            files strlist_len upto
                files swap strlist_get p pn 2swap path_join exists? assert-true
            end
        end
        "work" mkdir-scratch
        let w wn in
            "work/p.sl" "import stdlib.sl\nword main \"installed\" puts 0 end\n" write-scratch 2drop
            # (L2_COMPILER=l2s: the installed l2 runs the installed l2s, or
            # fails, not falling back to another)
            p pn "bin/l2" path_join cmd_new "run" cmd_arg "p.sl" cmd_arg w wn cmd_cwd
            "XDG_CACHE_HOME" w wn ".cache" path_join cmd_env "L2_COMPILER" "l2s" cmd_env run
            code 0 assert=
            out "installed\n" assert-str=
            # (the installed tools: l2 fmt, cov, prof and stack run them)
            p pn "bin/l2" path_join cmd_new "fmt" cmd_arg "-" cmd_arg "word main\n0\nend\n" cmd_stdin run
            code 0 assert= out "word main\n    0\nend\n" assert-str=
            p pn "bin/l2" path_join cmd_new "cov" cmd_arg "p.sl" cmd_arg w wn cmd_cwd
            "XDG_CACHE_HOME" w wn ".cache" path_join cmd_env "L2_COMPILER" "l2s" cmd_env run
            code 0 assert= out "p.sl: 1/1 lines (100.0%)" assert-contains
            p pn "bin/l2" path_join cmd_new "prof" cmd_arg "p.sl" cmd_arg w wn cmd_cwd
            "XDG_CACHE_HOME" w wn ".cache" path_join cmd_env "L2_COMPILER" "l2s" cmd_env run
            out "installed\n" assert-contains
            # (the installed l2s, beside its stdlib, and l2 running it)
            p pn "bin/l2s" path_join cmd_new "p.sl" cmd_arg "-o" cmd_arg "ps" cmd_arg w wn cmd_cwd run ok
            "work/ps" exe-out "installed\n" assert-str=
            p pn "bin/l2s" path_join cmd_new "--version" cmd_arg w wn cmd_cwd run
            out "unknown" assert-not-contains out "(l2s)" assert-contains
            p pn "bin/l2" path_join cmd_new "run" cmd_arg "--compiler" cmd_arg "l2s" cmd_arg "p.sl" cmd_arg
            w wn cmd_cwd "XDG_CACHE_HOME" w wn ".cache" path_join cmd_env run
            code 0 assert= out "installed\n" assert-str=
            p pn "bin/l2" path_join cmd_new "version" cmd_arg "--compiler" cmd_arg "l2s" cmd_arg run
            out "(l2s)" assert-contains
            p pn "bin/l2" path_join cmd_new "stack" cmd_arg "p.sl" cmd_arg "main" cmd_arg w wn cmd_cwd run
            code 0 assert= out "\"installed\"  [addr len]" assert-contains
            # (--live: the library the installed l2s links to it)
            "work/v.sl" "import stdlib.sl\nimport time.sl\nword v 1 end\nword main 500 for v 2 == if 2 puti cr 500 sleep_ms 0 ret end 20 sleep_ms end 1 end\n" write-scratch 2drop
            "cd work && mkdir -m 700 rt && export XDG_RUNTIME_DIR=/proc/self/cwd/rt && P='" p pn str_cat "'
$P/bin/l2s v.sl --live --no-cache -o v >/dev/null && { ./v & } && p=$! && sleep 0.3
sed -i 's/v 1 end/v 2 end/' v.sl && $P/bin/l2 live $p v.sl && wait $p" str_cat sh-ok
            out+err "live: replaced 'v'" assert-contains
            # (the libraries eval.sl's and l2build.sl's words are in)
            "work/ev.sl" "import stdlib.sl\nimport eval.sl\nword main \"6 7 *\" eval drop puti cr 0 end\n" write-scratch 2drop
            "work/lb.sl" "import stdlib.sl\nimport l2build.sl\nword main l2_build_new let b in b \"m.sl\" \"import stdlib.sl\\nword main nope 0 end\" l2_build_source b \"--check\" l2_build_option b l2_build_run puti b l2_build_diags puti cr b l2_build_free end 0 end\n" write-scratch 2drop
            "cd work && P='" p pn str_cat "'
for f in ev lb; do $P/bin/l2s $f.sl --no-cache -o $f >/dev/null && ./$f; done" str_cat sh-ok
            out "42\n11\n" assert-ends-with
            # (the installed explorer: the installed stdlib and texts)
            p pn "bin/l2" path_join cmd_new "docs" cmd_arg "str_cat" cmd_arg w wn cmd_cwd run
            code 0 assert= out "str_cat " assert-contains out p pn "share/l2/stdlib/str.sl:" path_join assert-contains
            p pn "bin/l2" path_join cmd_new "docs" cmd_arg "--tab" cmd_arg "ct" cmd_arg "compile-time" cmd_arg
            w wn cmd_cwd run
            code 0 assert= out "share/l2/docs/reference/compile_time_api.md:" assert-contains
        end
        # (the installed editors' files)
        p pn "bin/l2" path_join cmd_new "editor" cmd_arg "vim" cmd_arg "HOME" "home" scratch-path cmd_env run
        code 0 assert= "home/.vim/pack/l2/start/l2/syntax/l2.vim" scratch-path is_file? assert-true
        "pkg-config" have? if
            "pkg-config" cmd_new "--libs" cmd_arg "libl2" cmd_arg
            "PKG_CONFIG_PATH" p pn "lib/pkgconfig" path_join cmd_env run
            out "-ll2" assert-contains
        end
        "uninstall" p pn build ok
        # (the files and links left in the prefix)
        "find" cmd_new p pn cmd_arg "(" cmd_arg "-type" cmd_arg "f" cmd_arg "-o" cmd_arg "-type" cmd_arg
        "l" cmd_arg ")" cmd_arg "-print" cmd_arg run
        out "" assert-str=
    end
end
