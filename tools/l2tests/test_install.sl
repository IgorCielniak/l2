# `./build.sh install` into a prefix in the scratch directory: the installed
# l2s and l2 compile and run a program from another directory (finding the
# installed stdlib), the installed tools run (the documentation explorer
# finding the installed texts), pkg-config describes libl2, the man pages
# are there, and `./build.sh uninstall` removes everything it installed.
# Then the packages: `./build.sh deb`, unpacked and run where it is, and
# `./build.sh arch`, whose PKGBUILD is read by bash (with
# L2_TEST_MAKEPKG=1 its build() and package() are run too, which takes some
# minutes).  Nothing is installed on this machine.
#
# The install is selfhost/l2s and l2s's libl2 (built for the prefix in
# build/install), whatever the target.
#
#   selfhost/l2s tools/l2tests/test_install.sl -o build/l2tests/test_install
#   build/l2tests/test_install

import ./tools_support.sl

# Runs `./build.sh TARGET PREFIX=prefix`, with selfhost/l2s as it is.
[*, target:ptr, target_len:int, prefix:ptr | prefix_len:int] -> [*]
word build
    let t tn p pn in
        "build.sh" root-path cmd_new "KEEP=1" cmd_arg t tn cmd_arg "PREFIX=" p pn str_cat cmd_arg
        1200000 cmd_timeout run
    end
end

# The shell's lines run in the repository, $S being the scratch directory.
[*, script:ptr | script_len:int] -> [*]
word sh-in-root
    let a n in
        "bash" cmd_new "-c" cmd_arg a n cmd_arg root cmd_cwd "S" "" scratch-path cmd_env 1200000 cmd_timeout run ok
    end
end

# The Debian package installed by dpkg itself, upgraded to a newer one and
# removed, in a root of its own in the scratch directory.  (As root of a user
# namespace, which needs no right; tools/scripts/try_packages.sh tries it, and Arch's, in
# a whole system.)
[*] -> [*]
word with-dpkg
    "dpkg" have? not if ret end
    "test $(id -u) = 0 || unshare -Ur true" sh code 0 != if ret end
    "dpkg.sh" "export PATH=$PATH:/usr/sbin:/sbin LC_ALL=C
mkdir -p r/var/lib/dpkg/updates r/var/lib/dpkg/info && touch -a r/var/lib/dpkg/status
as=; [ $(id -u) = 0 ] || as='unshare -Ur'
$as dpkg --root=$PWD/r --log=/dev/null --force-depends \"$@\"
" write-scratch 2drop
    "sh dpkg.sh -i pkg/l2_*.deb && sh dpkg.sh -V l2 && r/usr/lib/l2/l2 version && r/usr/bin/../lib/l2/l2s --version" sh-ok
    out "Setting up l2 (0.r" assert-contains out "unknown" assert-not-contains
    # (no directory of the machine it was made on)
    "! grep -rlF '" "" root-path str_cat "' r/usr" str_cat sh-ok
    "test -f r/usr/lib/l2/docs/philosophy.md && test -f r/usr/share/man/man1/l2.1.gz && test -L r/usr/bin/l2" sh-ok
    # (a commit later, with a file more and one less)
    "dpkg -x pkg/l2_*.deb newer && rm newer/usr/lib/l2/docs/philosophy.md && rm -r newer/usr/share/doc/l2 && echo new > newer/usr/lib/l2/docs/new-file
old=$(dpkg-deb -f pkg/l2_*.deb Version); n=${old#0.r}; new=0.r$((${n%%.*} + 1)).g000000000000
dpkg --compare-versions $new gt $old && '" "build/l2package" root-path str_cat
    "' deb newer $new 0000000000000000000000000000000000000000 1800000000 'A Tester <a@b.example>' newer.deb
sh dpkg.sh -i newer.deb && sh dpkg.sh -V l2 && test -f r/usr/lib/l2/docs/new-file && test ! -e r/usr/lib/l2/docs/philosophy.md" str_cat sh-ok
    out "Unpacking l2 (0.r" assert-contains out ".g000000000000) over (0.r" assert-contains
    # (nothing is left but dpkg's own)
    "sh dpkg.sh -P l2 && find r -mindepth 1 ! -path 'r/var*'" sh-ok
    out "Removing l2 (" assert-contains out "\nr/" assert-not-contains
end

# deb and arch (in the one test of this file: they use build/install too).
[*] -> [*]
word packages
    "rm -rf build/pkg; ./build.sh KEEP=1 deb arch 'MAINTAINER=A Tester <a@b.example>' >/dev/null && mv build/pkg $S/pkg" sh-in-root
    "ar" have? "tar" have? and if
        "cd pkg && mkdir deb root && cd deb && ar x ../l2_*_amd64.deb && ls && cat debian-binary && tar xzf data.tar.gz -C ../root && tar xzf control.tar.gz && cat control triggers && cd ../root && md5sum --quiet -c ../deb/md5sums && ls -d usr/*" sh-ok
        out "control.tar.gz\ndata.tar.gz\ndebian-binary\n2.0\n" assert-starts-with
        out "Package: l2\nVersion: 0.r" assert-contains out "Maintainer: A Tester <a@b.example>\n" assert-contains
        out "usr/bin\nusr/include\nusr/lib\nusr/share\n" assert-ends-with
        # (no path of this machine in it, no writable file, every file root's)
        "cd pkg && ! grep -rlF \"$OLDPWD\" root && ! tar tvzf deb/data.tar.gz | grep -v '^l' | grep '^.....w' && ! tar tvzf deb/data.tar.gz | grep -v ' root/root '" sh-ok
        out "" assert-str=
        "cd pkg && readlink root/usr/bin/l2 && gzip -dc root/usr/share/man/man1/l2.1.gz | head -1 && gzip -dc root/usr/share/doc/l2/changelog.gz" sh-ok
        out "/usr/lib/l2/l2\n.TH" assert-starts-with out "\n -- A Tester <a@b.example>  " assert-contains
        # (it runs where it was unpacked, eval too, told where its stdlib is)
        "ev.sl" "import stdlib.sl\nimport eval.sl\nword main \"6 7 *\" eval drop puti cr 0 end\n" write-scratch 2drop
        "unset L2_COMPILER; export XDG_CACHE_HOME=$PWD/cache L2_ROOT=$PWD/pkg/root/usr/lib/l2; pkg/root/usr/lib/l2/l2 run ev.sl; pkg/root/usr/lib/l2/l2 upgrade" sh
        code 1 assert= out "42\n" assert-str= err "l2 upgrade: this l2 is a Debian package" assert-contains
        "dpkg-deb" have? if
            "dpkg-deb -f pkg/l2_*.deb Package Architecture && dpkg-deb -c pkg/l2_*.deb | wc -l" sh-ok
            out "Package: l2\nArchitecture: amd64\n" assert-starts-with
        end
        with-dpkg
    end
    "bash" have? "tar" have? and if
        "bash -c 'cd pkg/arch && . ./PKGBUILD && echo \"${sha256sums[0]}  ${source[0]}\" | sha256sum -c && echo $pkgname $arch && tar tzf \"${source[0]}\" | grep -c \"^l2-$pkgver/build.sh$\" && declare -F build package'" sh-ok
        out ": OK\nl2 x86_64\n1\nbuild\npackage\n" assert-ends-with
        # (makepkg takes the static libraries out unless told not to)
        "bash -c '. pkg/arch/PKGBUILD && echo \"${options[*]}\"'" sh-ok out " staticlibs" assert-contains
        "L2_TEST_MAKEPKG" getenv nip nip if
            "bash -ec 'export HOME=$PWD; cd pkg/arch; . ./PKGBUILD; srcdir=$PWD/src pkgdir=$PWD/pkg; mkdir src; tar xzf \"${source[0]}\" -C src; (cd src; build); (cd src; package); cd ../..; unset L2_COMPILER; export L2_ROOT=$PWD/pkg/arch/pkg/usr/lib/l2; pkg/arch/pkg/usr/lib/l2/l2 run ev.sl; cat pkg/arch/pkg/usr/lib/l2/INSTALL; ls pkg/arch/pkg/usr/share/licenses/l2; pkg/arch/pkg/usr/lib/l2/l2 version'" sh-ok
            out "42\nby pacman\n" assert-contains out "LICENSE\nl2 " assert-contains out "unknown" assert-not-contains
        end
    end
    # (a source on a server: the commit is named)
    "./build.sh KEEP=1 arch URL=https://example.org/l2.git >/dev/null && cat build/pkg/arch/PKGBUILD && ls build/pkg/arch && rm -r build/pkg" sh-in-root
    out "::git+https://example.org/l2.git#commit=" assert-contains out "sha256sums=('SKIP')" assert-contains out "\nPKGBUILD\n" assert-ends-with
end

@timeout 1800000
test "build.sh install, uninstall and the packages"
    "prefix" scratch-path
    let p pn in
        "install" p pn build ok
        "bin/l2 bin/l2s share/l2/l2s lib/libl2.a lib/libl2.so lib/pkgconfig/libl2.pc include/l2.h share/man/man1/l2s.1 share/man/man1/l2.1 share/l2/stdlib/stdlib.sl share/l2/tools/l2fmt share/l2/tools/l2cov share/l2/tools/l2prof share/l2/tools/l2fuzz share/l2/tools/l2lsp share/l2/tools/l2docs share/l2/tools/lev share/l2/tools/l2db share/l2/tools/l2merge share/l2/tools/l2extract share/l2/tools/l2rewrite share/l2/tools/l2learn share/l2/tools/l2bisect share/l2/tools/l2stress share/l2/tools/l2fail share/l2/tools/l2reduce share/l2/tools/l2upgrade share/l2/tools/l2migrate share/l2/tools/l2top share/l2/tools/l2mux share/l2/tools/l2find share/l2/tools/l2doctor share/l2/INSTALL share/l2/docs/README.md share/l2/docs/reference/README.md share/l2/docs/reference/compile_time_api.md share/l2/docs/faq.md share/l2/docs/philosophy.md share/l2/docs/tutorials/getting_started.md share/l2/LICENSE share/l2/editors/vim/plugin/l2.vim"
        split_ws
        let files in
            files strlist_len for j in
                j files swap strlist_get p pn 2swap path_join exists? assert-true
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
            # (nothing of the installation is missing or of another version)
            p pn "bin/l2" path_join cmd_new "doctor" cmd_arg w wn cmd_cwd "HOME" w wn cmd_env run
            out "  ok    parts" assert-contains out "  ok    a program with eval.sl" assert-contains
            out "WRONG L2 " assert-not-contains out "WRONG libraries" assert-not-contains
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
            code 0 assert= out "\"installed\"  [addr:ptr len:int]" assert-contains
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
        # (what an upgrade kept goes too)
        "prefix/share/l2-previous/share" mkdir-scratch 2drop "prefix/share/l2-previous/share/l2" "x" write-scratch 2drop
        "uninstall" p pn build ok
        # (the files and links left in the prefix)
        "find" cmd_new p pn cmd_arg "(" cmd_arg "-type" cmd_arg "f" cmd_arg "-o" cmd_arg "-type" cmd_arg
        "l" cmd_arg ")" cmd_arg "-print" cmd_arg run
        out "" assert-str=
    end
    packages
end
