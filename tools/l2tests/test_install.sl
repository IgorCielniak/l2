# `make install` into a prefix in the scratch directory: the installed
# l2c, l2s and l2 compile and run a program from another directory
# (finding the installed stdlib), the installed tools run (the
# documentation explorer finding the installed texts), pkg-config describes
# libl2, the man pages are there, and `make uninstall` removes everything it
# installed.
#
# The install is main.c's l2c and libl2 whatever the target, built in
# build/install: under L2_TARGET=l2s the test is skipped (the l2c run
# checks it, and two runs at once would build build/install together).
#
#   build/l2c tools/l2tests/test_install.sl -o build/l2tests/test_install
#   build/l2tests/test_install

import ./tools_support.sl

#make [*, target, target_len, prefix | prefix_len] -> [*]
# Runs `make -s TARGET PREFIX=prefix` in the root.
word make
    with t tn p pn in
        "make" cmd_new "-s" cmd_arg t @ tn @ cmd_arg "PREFIX=" p @ pn @ str_cat cmd_arg root cmd_cwd
        1200000 cmd_timeout run
    end
end

@timeout 1800000
test "make install and make uninstall"
    l2s? if "make install installs main.c's l2c and libl2 whatever the target (checked in the l2c run)" skip-test end
    "make" have? not if "no make" skip-test end
    "prefix" scratch-path
    with p pn in
        "install" p @ pn @ make ok
        "bin/l2c bin/l2 bin/l2s share/l2/l2s lib/libl2.a lib/libl2.so lib/pkgconfig/libl2.pc include/l2.h share/man/man1/l2c.1 share/man/man1/l2.1 share/l2/stdlib/stdlib.sl share/l2/tools/l2fmt share/l2/tools/l2cov share/l2/tools/l2prof share/l2/tools/l2lsp share/l2/tools/l2docs share/l2/tools/lev share/l2/tools/l2db share/l2/docs/reference.md share/l2/docs/compile_time_reference.txt share/l2/docs/faq.txt share/l2/docs/philosophy.txt share/l2/LICENSE"
        split_ws
        with files in
            files @ strlist_len upto
                files @ swap strlist_get p @ pn @ 2swap path_join exists? assert-true
            end
        end
        "work" mkdir-scratch
        with w wn in
            "work/p.sl" "import stdlib.sl\nword main \"installed\" puts 0 end\n" write-scratch 2drop
            p @ pn @ "bin/l2c" path_join cmd_new "p.sl" cmd_arg "-o" cmd_arg "p" cmd_arg w @ wn @ cmd_cwd run ok
            "work/p" exe-out "installed\n" assert-str=
            # (L2_COMPILER=l2c: the installed l2 runs the installed l2c, or
            # fails, not falling back to l2s)
            p @ pn @ "bin/l2" path_join cmd_new "run" cmd_arg "p.sl" cmd_arg w @ wn @ cmd_cwd
            "XDG_CACHE_HOME" w @ wn @ ".cache" path_join cmd_env "L2_COMPILER" "l2c" cmd_env run
            code 0 assert=
            out "installed\n" assert-str=
            # (the installed tools: l2 fmt, cov, prof and stack run them)
            p @ pn @ "bin/l2" path_join cmd_new "fmt" cmd_arg "-" cmd_arg "word main\n0\nend\n" cmd_stdin run
            code 0 assert= out "word main\n    0\nend\n" assert-str=
            p @ pn @ "bin/l2" path_join cmd_new "cov" cmd_arg "p.sl" cmd_arg w @ wn @ cmd_cwd
            "XDG_CACHE_HOME" w @ wn @ ".cache" path_join cmd_env "L2_COMPILER" "l2c" cmd_env run
            code 0 assert= out "p.sl: 1/1 lines (100.0%)" assert-contains
            p @ pn @ "bin/l2" path_join cmd_new "prof" cmd_arg "p.sl" cmd_arg w @ wn @ cmd_cwd
            "XDG_CACHE_HOME" w @ wn @ ".cache" path_join cmd_env "L2_COMPILER" "l2c" cmd_env run
            out "installed\n" assert-contains
            # (the installed l2s, beside its stdlib, and l2 running it)
            p @ pn @ "bin/l2s" path_join cmd_new "p.sl" cmd_arg "-o" cmd_arg "ps" cmd_arg w @ wn @ cmd_cwd run ok
            "work/ps" exe-out "installed\n" assert-str=
            p @ pn @ "bin/l2s" path_join cmd_new "--version" cmd_arg w @ wn @ cmd_cwd run
            out "unknown" assert-not-contains out "(l2s)" assert-contains
            p @ pn @ "bin/l2" path_join cmd_new "run" cmd_arg "--compiler" cmd_arg "l2s" cmd_arg "p.sl" cmd_arg
            w @ wn @ cmd_cwd "XDG_CACHE_HOME" w @ wn @ ".cache" path_join cmd_env run
            code 0 assert= out "installed\n" assert-str=
            p @ pn @ "bin/l2" path_join cmd_new "version" cmd_arg "--compiler" cmd_arg "l2s" cmd_arg run
            out "(l2s)" assert-contains
            p @ pn @ "bin/l2" path_join cmd_new "stack" cmd_arg "p.sl" cmd_arg "main" cmd_arg w @ wn @ cmd_cwd run
            code 0 assert= out "\"installed\"  [addr len]" assert-contains
            # (the installed explorer: the installed stdlib and texts)
            p @ pn @ "bin/l2" path_join cmd_new "docs" cmd_arg "str_cat" cmd_arg w @ wn @ cmd_cwd run
            code 0 assert= out "str_cat " assert-contains out p @ pn @ "share/l2/stdlib/str.sl:" path_join assert-contains
            p @ pn @ "bin/l2" path_join cmd_new "docs" cmd_arg "--tab" cmd_arg "ct" cmd_arg "compile-time" cmd_arg
            w @ wn @ cmd_cwd run
            code 0 assert= out "share/l2/docs/compile_time_reference.txt:" assert-contains
        end
        "pkg-config" have? if
            "pkg-config" cmd_new "--libs" cmd_arg "libl2" cmd_arg
            "PKG_CONFIG_PATH" p @ pn @ "lib/pkgconfig" path_join cmd_env run
            out "-ll2" assert-contains
        end
        "uninstall" p @ pn @ make ok
        # (the files and links left in the prefix)
        "find" cmd_new p @ pn @ cmd_arg "(" cmd_arg "-type" cmd_arg "f" cmd_arg "-o" cmd_arg "-type" cmd_arg
        "l" cmd_arg ")" cmd_arg "-print" cmd_arg run
        out "" assert-str=
    end
end
