# The repository's build script: l2s, its libraries, the tools, the tests
# and an install.  ./build.sh runs it, with selfhost/l2s, or with the seed
# (selfhost/seed/l2s) when there is none yet:
#
#   ./build.sh                      # all: l2s, the libraries, the tools, bin/
#   ./build.sh lev l2fmt            # some targets (--list names them)
#   ./build.sh matrix -- -j 8 --only lints
#   ./build.sh install PREFIX=/usr DESTDIR=/tmp/pkg
#   ./build.sh deb                  # build/pkg/l2_VERSION_amd64.deb
#
# A target runs only when it is older than what it is made from (-f: always),
# so a second run does nothing.  l2s is built from the seed to its fixed
# point: the seed builds it, then each l2s the next until two are the same.
# All else is built by that l2s, as many at once as there are CPUs and
# memory for (-j N: at most N).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import build.sl
import lang/short_circuit.sl
import lang/is.sl

[*] -> [*]
word usage
    "usage: ./build.sh [-f] [-j N] [--list] [NAME=VALUE...] [TARGET...] [-- ARGUMENTS]

targets (--list names them all):
  all          l2s, libs, tools and bin (the default)
  l2s          selfhost/l2s, from the seed to its fixed point
  libs         build/libl2.a and build/libl2.so (l2s's library: build/libl2s.*)
  libl2s-full  build/libl2s-full.a: the static library with l2_cli and l2_build_*
  tools        the tools in build/, each a target too: l2fmt l2cov l2prof l2fuzz
               l2lsp l2docs lev l2db l2merge l2extract l2rewrite l2learn l2bisect l2stress l2fail l2reduce l2upgrade
               l2top l2dbview l2mux l2find l2doctor l2 l2migrate asm_same l2matrix l2package
               gen_man
  bin          bin/l2s, bin/lev, bin/l2db and bin/test
  bench        build/bench_compile, build/bench_runtime, build/bench_library, build/bench_sqlite and
               build/bench_history
  man          build/man/man1/l2s.1 and l2.1
  test         the corpus (tools/l2test.sl; ARGUMENTS are its options)
  matrix       every suite (build/l2matrix; ARGUMENTS are its options)
  install      into PREFIX (/usr/local), under DESTDIR
  uninstall    what install put there
  deb          a Debian package, build/pkg/l2_VERSION_amd64.deb (no tool of
               Debian's is needed)
  arch         build/pkg/arch: a PKGBUILD for makepkg, with its source file
  clean        removes build/install, build/man and build/pkg

options:
  -f, --force  the targets again, whether or not they are up to date
  -j N         at most N compilations at once
  -h, --help   this text
  KEEP=1       selfhost/l2s as it is, though its sources are newer
  L2S=PATH     another l2s builds the rest (selfhost/l2s is not built)
  BY=deb, BY=pacman   for install: a package's, which l2 upgrade leaves alone
  PREFIX=DIR, DESTDIR=DIR   for install and uninstall (or in the environment)
  SHARE=DIR    where an install has the stdlib, l2s and the tools (PREFIX/share/l2)
  MAINTAINER='NAME <MAIL>'   for deb and arch: who a package names
  URL=GIT_URL  for arch: the PKGBUILD takes its source from there
  SEED=PATH, OUT=PATH, STAGES=DIR   for l2s: another seed, another output, and
               where the stages are kept
  LIB_DIR=DIR, LIB_ROOT=DIR   for the libraries: where they go (build), and the
               tree whose stdlib eval'd code imports (this one)" puts
end

# ---------------------------------------------------------------------------
#  Options and helpers
# ---------------------------------------------------------------------------

# NAME=VALUE's value, or the default when it is not given or empty.
[*, name:ptr, name_len:int, default:ptr | default_len:int] -> [*, addr:ptr | len:int]
word option
    let na nn da dn in
        na nn build-option
        let va vn found in vn if va vn else da dn end end
    end
end

# The same, the environment's before the default.
[*, name:ptr, name_len:int, default:ptr | default_len:int] -> [*, addr:ptr | len:int]
word env-option
    let na nn da dn in
        na nn getenv
        let ea en found in na nn found en and if ea en else da dn end option end
    end
end

# The l2s that builds all but itself.
[*] -> [*, addr:ptr | len:int]
word compiler "L2S" "selfhost/l2s" option path_abs end

[*] -> [*, addr:ptr | len:int]
word prefix "PREFIX" "/usr/local" env-option end

# Where an install has the stdlib, l2s and the tools.
[*] -> [*, addr:ptr | len:int]
word share "SHARE" prefix "/share/l2" str_cat option end

# A path of an install, under DESTDIR.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word dest "DESTDIR" "" env-option 2swap path_join end

# "build: " and the text on stderr, and exit 1.
[*, addr:ptr | len:int] -> [*]
word fail "build: " 2swap str_cat eputs 1 exit end

# Fails, naming what was tried, when there is an error.
[*, err:Err | what:str] -> [*]
word check
    let err what:str in
        err if what " failed: " str_cat err strerror str_cat fail end
    end
end

# Runs the command (a string list); fails when it does.
[* | sl:List(str)] -> [*]
word run
    let sl in
        sl build-run
        let code in code if sl " " join " failed (" str_cat code int>str str_cat ")" str_cat fail end end
        sl strlist_free
    end
end

# Copies the file with the mode, making the directory; a file there, which
# may be running, is replaced, not written to.
[*, from:ptr, from_len:int, to:ptr, to_len:int | mode:int] -> [*]
word put
    let f fn t tn mode in
        t tn ".new" str_cat
        let na nn in
            f fn na nn build-copy f fn " -> " str_cat t tn str_cat check
            na nn mode chmod "chmod " na nn str_cat check
            na nn t tn rename "replacing " t tn str_cat check
        end
    end
end

[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word write-text
    let p pn a n in p pn a n file_write "writing " p pn str_cat check end
end

# The files are there and byte for byte the same.
[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [* | bool]
word same-files?
    let a an b bn in
        a an file_size ignore b bn file_size ignore != if 0 ret end
        a an file_read b bn file_read
        let ta tn err1 ua un err2 in
            err1 err2 bor 0 == and-if ta tn ua un streq end
            ta tn str_free ua un str_free
        end
    end
end

# ---------------------------------------------------------------------------
#  l2s and its library
# ---------------------------------------------------------------------------

# One stage: l2s.sl built by the l2s BY, at -O3 (the seed may know less of
# kinds than the stdlib does).
[*, by:ptr, by_len:int, dir:ptr, dir_len:int, out:ptr, out_len:int | seed?:bool] -> [* | code:int]
word l2s-stage
    let b bn d dn o on first in
        compilation-new b bn compilation-compiler
        "selfhost/l2s.sl" compilation-add-file o on compilation-output 3 compilation-opt
        "--no-cache" compilation-argument
        first if "-W" compilation-argument "no-kinds" compilation-argument end
        "--temp-dir" compilation-argument d dn "/tmp" str_cat compilation-argument
        let c in
            c compilation-run
            c compilation-print
            c compilation-free
        end
    end
end

# selfhost/l2s, the fixed point: each stage builds the next, from the seed
# on, until one is the same as what built it (within five).
[*] -> [* | code:int]
word build-l2s
    "SEED" "selfhost/seed/l2s" option
    "STAGES" "" option
    "OUT" "selfhost/l2s" option
    let by byn d dn o on in
        dn 0 >
        let keep in
            keep not if "build/l2s_stages" dn! d! end
            by byn is_file? not if "no seed at " by byn str_cat fail end
            by byn path_abs byn! by!
            defer by byn str_free end
            d dn rm_tree ignore
            d dn mkdir_p "making " d dn str_cat check
            5 for i in
                d dn "/l2s" str_cat let base base_n in base base_n i 1 + int>str str_cat base base_n str_free end
                let s sn in
                    defer s sn str_free end
                    "[build] l2s: stage " write_buf i 1 + int>str write_buf " with " write_buf
                    i if "stage " write_buf i int>str else "the seed" end puts
                    by byn d dn s sn i 0 == l2s-stage dup if ret end drop
                    by byn s sn same-files? if
                        s sn o on 0o755 put
                        keep not if d dn rm_tree ignore end
                        0 ret
                    end
                    by byn str_free
                    s sn path_abs byn! by!
                end
            end
            "build: l2s did not reach a fixed point in 5 stages (see " d dn str_cat ")" str_cat eputs
            1
        end
    end
end

# l2s_root.sl's text: the tree eval'd code imports the stdlib from, unless
# L2_ROOT names one.
[*, tree:ptr | tree_len:int] -> [*, addr:ptr | len:int]
word root-text
    let t tn in "[*] -> [* | dir:str]\nword l2s-root-dir \"" t tn str_cat "/\" end\n" str_cat end
end

# A compilation of the library selfhost/SOURCE to DIR/NAME.  --library-dce:
# it has what its entries reach.
[*, dir:ptr, dir_len:int, name:ptr, name_len:int, source:ptr, source_len:int | level:int] -> [* | c:ptr]
word library-of
    let d dn na nn sa sn level in
        compilation-new compiler compilation-compiler
        "selfhost/" sa sn str_cat path_abs compilation-add-file
        d dn "/" str_cat na nn str_cat compilation-output
        d dn "/libl2s" str_cat compilation-include
        level compilation-opt "--library-dce -W redefine" compilation-flags
        # (libl2s.sl defines exit, which ends an eval, not l2s, and what a C
        # host's environment and the library's tree answer, over l2s's)
        "word exit: priority 0 is below the selected priority 100; retained as a shadowed candidate" compilation-expect
        "word env-value: using priority 1 over 0" compilation-expect
        "word envp: using priority 1 over 0" compilation-expect
        "word add-own-dirs: using priority 1 over 0" compilation-expect
        "word l2s-exe: using priority 1 over 0" compilation-expect
    end
end

# l2s's library, at -O3: it compiles what it is given faster.
[*, dir:ptr, dir_len:int, name:ptr | name_len:int] -> [* | c:ptr]
word library "libl2s.sl" 3 library-of end

# For L2 programs, whose runtime it uses.
[* | c:ptr] -> [* | c:ptr]
word static "static" compilation-artifact "--extern-runtime" compilation-argument end

# A word of libl2s.sl's has l2s's name by chance, and took the place of
# l2s's everywhere.
[* | c:ptr] -> [* | bool]
word redefines?
    let c in
        c compilation-diagnostic-count for i in
            c i compilation-diagnostic diagnostic-code "warning-redefine" streq if 1 ret end
        end
        0
    end
end

# Runs the libraries' compilations, at once, in DIR, for a stdlib in TREE,
# and frees them.
[*, dir:ptr, dir_len:int, tree:ptr, tree_len:int | list:ptr] -> [* | code:bool]
word libraries
    let d dn t tn list in
        d dn "/libl2s" str_cat mkdir_p "making " d dn str_cat check
        d dn "/libl2s/l2s_root.sl" str_cat t tn root-text write-text
        list build-jobs compilation-run-all
        let failed in
            list da_len for i in
                list i da_get
                let c in
                    c redefines? if
                        "build: libl2s.sl redefines a word of l2s.sl's (see above)" eputs
                        c compilation-artifact-path unlink ignore
                        1 failed!
                    end
                    c compilation-free
                end
            end
            list da_free
            failed 0 !=
        end
    end
end

# DIR/libl2s.a, the compiler alone (it is linked into every program with an
# eval); DIR/libl2s-live.a, --live's, the compiler and the words that take
# definitions into a running program; and DIR/libl2s.so, for C and Python
# hosts, with l2_cli.
[*, dir:ptr, dir_len:int, tree:ptr | tree_len:int] -> [* | code:bool]
word all-libraries
    let d dn t tn in
        d dn t tn
        4 da_new
        d dn "libl2s.a" library static da_push
        d dn "libl2s-live.a" "libl2s_live.sl" 1 library-of static da_push
        d dn "libl2s.so" library "shared" compilation-artifact "c" compilation-lib "m" compilation-lib
        "L2S_CLI" compilation-define da_push
        libraries
    end
end

[*] -> [*, addr:ptr | len:int]
word libs-dir "LIB_DIR" "build" option path_abs end

[*] -> [*, addr:ptr | len:int]
word libs-root "LIB_ROOT" "." option path_abs end

[*] -> [* | code:bool]
word build-libs-full
    libs-dir libs-root 1 da_new
    libs-dir "libl2s-full.a" library static "L2S_CLI" compilation-define da_push
    libraries
end

# A symbolic link to the target, in the place of one that is there.
[*, target:ptr, target_len:int, link:ptr | link_len:int] -> [*]
word symlink
    let t tn l ln in
        strlist_new "ln" strlist_push "-sfn" strlist_push t tn strlist_push l ln strlist_push run
    end
end

# libl2, the name programs and hosts link, and its old name, libl2eval.
[*] -> [* | code:int]
word copy-libs
    libs-dir "/" str_cat
    let d dn in
        d dn "libl2s.a" str_cat d dn "libl2.a" str_cat 0o644 put
        d dn "libl2s.so" str_cat d dn "libl2.so" str_cat 0o755 put
        "libl2.a" d dn "libl2eval.a" str_cat symlink
        "libl2.so" d dn "libl2eval.so" str_cat symlink
    end
    0
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

# Runs the command (a string list) with the arguments after --.
[* | sl:List(str)] -> [* | code:int]
word run-with-arguments
    build-arguments
    let more in more strlist_len for i in more i strlist_get strlist_push end end
    build-run
end

[*] -> [* | code:int]
word run-test
    strlist_new "bash" strlist_push "tools/l2tests/run.sh" strlist_push "tools/l2test.sl" strlist_push
    "--" strlist_push "--compiler" strlist_push compiler strlist_push run-with-arguments
end

[*] -> [* | code:int]
word run-matrix strlist_new "build/l2matrix" strlist_push run-with-arguments end

# There are no version numbers: the commit is the version (a source package,
# which has no git, has it in selfhost/COMMIT).
[*] -> [*, addr:ptr | len:int]
word version
    "selfhost/COMMIT" file_read 0 == if trim ret end 2drop
    "git rev-parse --short=12 HEAD 2>/dev/null || echo unknown" shell_output drop trim
    dirty? if "-dirty" str_cat end
end

# Whether a file git knows is changed.
[*] -> [* | bool]
word dirty? "git status --porcelain --untracked-files=no 2>/dev/null" shell_output drop trim nip 0 != end

# The directory of the repository into the install's share directory.
[*, name:ptr | name_len:int] -> [*]
word copy-tree
    let n nn in
        strlist_new "cp" strlist_push "-r" strlist_push n nn strlist_push share dest "/" str_cat strlist_push run
        # (what Python leaves beside a module where it is imported)
        share dest "/" str_cat n nn str_cat "/__pycache__" str_cat rm_tree ignore
    end
end

[*] -> [*, addr:ptr | len:int]
word pkg-config-text
    "prefix=" prefix str_cat
    "\nlibdir=${prefix}/lib\nincludedir=${prefix}/include\n\nName: libl2\nDescription: the L2 compiler, compile-time VM and eval runtime\nVersion: " str_cat
    version str_cat "\nLibs: -L${libdir} -ll2 -ldl\nCflags: -I${includedir}\n" str_cat
end

# (each word of a list of names, at one spacing)
const INSTALLED_TOOLS "l2fmt l2cov l2prof l2fuzz l2lsp l2docs lev l2db l2merge l2extract l2rewrite l2learn l2bisect l2stress l2fail l2reduce l2upgrade l2migrate l2top l2dbview l2mux l2find l2doctor"

# git's answer, "" when it has none.
[*, args:ptr | args_len:int] -> [*, addr:ptr | len:int]
word git-line "git " 2swap str_cat " 2>/dev/null" str_cat shell_output if 2drop "" else trim end end

# https://NAME:PASSWORD@HOST/... without what is before the @.
[*, url:ptr | url_len:int] -> [*, addr:ptr | len:int]
word without-login
    let u un in
        u un "http" starts_with? not if u un ret end
        u un "://" index_of 3 +
        let from in
            from
            let k in
                while k un < and-if u k + u8@ 47 != end do
                    u k + u8@ 64 == if u from u k + 1 + un k - 1 - str_cat ret end
                    1 k+!
                end
            end
        end
        u un
    end
end

# Where `l2 upgrade` looks for newer commits: the remote of the branch that
# is checked out (else origin, else this repository) and the branch there.
[*] -> [*, url:ptr, url_len:int, branch:ptr | branch_len:int]
word origin
    "symbolic-ref --short HEAD" git-line
    let b bn in
        bn if "config branch." b bn str_cat ".remote" str_cat git-line else "" end
        let r rn in
            rn if "config branch." b bn str_cat ".merge" str_cat git-line 2dup "refs/heads/" starts_with? if 11 - bn! 11 + b! else 2drop end
            else "origin" rn! r! end
            "remote get-url " r rn str_cat git-line
            let u un in
                un 0 == if "." path_abs un! u! end
                # (a path is this directory's)
                u un "/" starts_with? u un ":" contains? or not if u un path_abs un! u! end
                u un without-login b bn
            end
        end
    end
end

# What an install puts outside of SHARE.
const INSTALLED_FILES "bin/l2 bin/l2s lib/libl2.a lib/libl2.so lib/pkgconfig/libl2.pc include/l2.h share/man/man1/l2s.1 share/man/man1/l2.1"

# What `l2 upgrade` has to know of an install: how it came here, its
# directories, its files outside of SHARE and its commit, and where its
# source is from.  A package's says whose it is.
[*] -> [*, addr:ptr | len:int]
word install-record
    "by " "BY" "build.sh" option str_cat "\nprefix " str_cat prefix str_cat "\nshare " str_cat share str_cat
    "\ncommit " str_cat "rev-parse HEAD" git-line 2dup nip 0 == if 2drop version end str_cat dirty? if "-dirty" str_cat end
    "\nfiles " str_cat INSTALLED_FILES str_cat "\n" str_cat
    "BY" build-option nip nip not if
        origin let u un b bn in "url " str_cat u un str_cat "\nbranch " str_cat b bn str_cat "\n" str_cat end
    end
end

[*] -> [* | code:int]
word install
    # (directories 755, texts 644, whatever the user's umask)
    0o022 syscall.umask drop
    # (its links and l2 find PREFIX two directories up)
    share path_dir path_dir prefix streq not if "SHARE is a directory two levels in PREFIX, as " prefix str_cat "/lib/l2" str_cat fail end
    prefix dest share dest
    let p pn s sn in
        p pn "/lib/pkgconfig" str_cat mkdir_p "making the directories" check
        s sn mkdir_p "making the directories" check
        "build/install/libl2s.a" p pn "/lib/libl2.a" str_cat 0o644 put
        "build/install/libl2s.so" p pn "/lib/libl2.so" str_cat 0o755 put
        p pn "/lib/pkgconfig/libl2.pc" str_cat pkg-config-text write-text
        "bindings/l2.h" p pn "/include/l2.h" str_cat 0o644 put
        "build/man/man1/l2s.1" p pn "/share/man/man1/l2s.1" str_cat 0o644 put
        "build/man/man1/l2.1" p pn "/share/man/man1/l2.1" str_cat 0o644 put
        "stdlib" copy-tree
        # (what l2 mux's configuration imports, as in the repository)
        s sn "/tools/mux" str_cat mkdir_p "making the directories" check
        "tools/mux/api.sl" s sn "/tools/mux/api.sl" str_cat 0o644 put
        "tools/mux/wire.sl" s sn "/tools/mux/wire.sl" str_cat 0o644 put
        # (of an install from before)
        s sn "/libs" str_cat rm_tree ignore
        s sn "/editors" str_cat rm_tree ignore
        "editors" copy-tree
        s sn "/docs" str_cat rm_tree ignore
        "docs" copy-tree
        "build/l2" s sn "/l2" str_cat 0o755 put
        # (l2s finds its stdlib by looking up from its executable: beside it)
        compiler s sn "/l2s" str_cat 0o755 put
        s sn "/COMMIT" str_cat version "\n" str_cat write-text
        s sn "/INSTALL" str_cat install-record write-text
        "CHANGELOG.md" s sn "/CHANGELOG.md" str_cat 0o644 put
        # (what --live, eval.sl and l2build.sl link: l2s looks for them in
        # build/ beside its stdlib)
        "build/install/libl2s-live.a" s sn "/build/libl2s-live.a" str_cat 0o644 put
        "../../../lib/libl2.a" s sn "/build/libl2s.a" str_cat symlink
        "../../../lib/libl2.so" s sn "/build/libl2s.so" str_cat symlink
        INSTALLED_TOOLS split_ws
        let l in
            l strlist_len for i in
                # (lev has its own library's root in it: the installed tree)
                l i strlist_get "lev" streq if "build/install/" else "build/" end l i strlist_get str_cat
                s sn "tools" path_join let from from_n dir dir_n in
                    dir dir_n l i strlist_get path_join let to to_n in
                        from from_n to to_n 0o755 put
                        to to_n str_free
                    end
                    from from_n str_free dir dir_n str_free
                end
            end
        end
        "LICENSE" s sn "/LICENSE" str_cat 0o644 put
        p pn "/bin" str_cat mkdir_p "making the directories" check
        share "/l2" str_cat p pn "/bin/l2" str_cat symlink
        share "/l2s" str_cat p pn "/bin/l2s" str_cat symlink
    end
    0
end

# (l2c and its page: of an install from before the compiler in C was removed)
[*] -> [* | code:int]
word uninstall
    INSTALLED_FILES " bin/l2c share/man/man1/l2c.1" str_cat split_ws
    let l in l strlist_len for i in
        prefix l i strlist_get path_join let in_prefix in_prefix_n in
            in_prefix in_prefix_n dest let p pn in p pn unlink ignore p pn str_free end
            in_prefix in_prefix_n str_free
        end
    end end
    share dest rm_tree ignore
    # (what l2 upgrade keeps of the version before)
    share dest "-previous" str_cat rm_tree ignore
    0
end

# ---------------------------------------------------------------------------
#  Packages
# ---------------------------------------------------------------------------

# A version for package managers, which must see that a later commit is
# newer: 0.rCOMMITS.HASH, and .dirty for a tree with changes (when asked).
[* | changes:int] -> [*, addr:ptr | len:int]
word package-version
    dirty? and "rev-list --count HEAD" git-line
    let changed n nn in
        nn 0 == if "a package is made from a git repository" fail end
        "0.r" n nn str_cat ".g" str_cat "rev-parse --short=12 HEAD" git-line str_cat
        changed if ".dirty" str_cat end
    end
end

[*] -> [*, addr:ptr | len:int]
word packager "MAINTAINER" "The L2 project <l2@localhost>" option end

# The options of an install where a distribution wants it.
[* | sl:List(str)] -> [* | sl:List(str)]
word as-package
    "PREFIX=/usr" strlist_push "SHARE=/usr/lib/l2" strlist_push
    "L2S" build-option if "L2S=" 2swap str_cat strlist_push else 2drop end
    "KEEP" build-option if "KEEP=" 2swap str_cat strlist_push else 2drop end
end

[*] -> [* | code:int]
word make-deb
    "build/pkg/deb" rm_tree ignore
    "build/pkg/deb" mkdir_p "making build/pkg/deb" check
    strlist_new "./build.sh" strlist_push "install" strlist_push as-package
    "DESTDIR=" "build/pkg/deb" path_abs str_cat strlist_push "BY=deb" strlist_push run
    # (the manual is compressed there)
    "l2 l2s" split_ws
    let l in
        l strlist_len for i in
            "build/pkg/deb/usr/share/man/man1/" l i strlist_get str_cat let page page_n in page page_n ".1" str_cat page page_n str_free end
            let p pn in
                strlist_new "build/l2package" strlist_push "gzip" strlist_push p pn strlist_push p pn ".gz" str_cat strlist_push run
                p pn unlink ignore
            end
        end
    end
    1 package-version
    let v vn in
        strlist_new "build/l2package" strlist_push "deb" strlist_push "build/pkg/deb" strlist_push v vn strlist_push
        "rev-parse HEAD" git-line strlist_push "log -1 --format=%ct" git-line strlist_push packager strlist_push
        "build/pkg/l2_" v vn str_cat "_amd64.deb" str_cat
        let f fn in f fn strlist_push run "build/pkg/deb" rm_tree ignore "[build] wrote " f fn str_cat puts end
    end
    0
end

[*] -> [* | code:int]
word make-arch
    "build/pkg/arch" rm_tree ignore
    "build/pkg/arch" mkdir_p "making build/pkg/arch" check
    0 package-version "rev-parse HEAD" git-line "URL" "" option
    let v vn c cn u un in
        un if
            "git+" u un str_cat "#commit=" str_cat c cn str_cat "SKIP"
        else
            # (the commit, without what is changed in the tree)
            "build/pkg/arch/l2-" v vn str_cat ".tar" str_cat
            let t tn in
                strlist_new "git" strlist_push "archive" strlist_push "--format=tar" strlist_push "--prefix=l2-" v vn str_cat "/" str_cat strlist_push
                "-o" strlist_push t tn strlist_push "HEAD" strlist_push run
                strlist_new "build/l2package" strlist_push "gzip" strlist_push t tn strlist_push t tn ".gz" str_cat strlist_push run
                t tn unlink ignore
                "l2-" v vn str_cat ".tar.gz" str_cat
                "build/l2package sha256 " t tn str_cat ".gz" str_cat shell_output drop trim
            end
        end
        let s sn h hn in
            strlist_new "build/l2package" strlist_push "arch" strlist_push v vn strlist_push c cn 12 min strlist_push packager strlist_push
            s sn strlist_push h hn strlist_push "build/pkg/arch" strlist_push run
        end
    end
    "[build] wrote build/pkg/arch/PKGBUILD (makepkg -si there)" puts
    0
end

[*] -> [* | code:int]
word clean
    "build/install" rm_tree ignore "build/man" rm_tree ignore "build/pkg" rm_tree ignore
    0
end

# ---------------------------------------------------------------------------
#  The targets
# ---------------------------------------------------------------------------

global g-stdlib:List(str)        # the stdlib's files, 0 before they were asked for

# The stdlib's files are inputs of the last target (looked for once).
[* | t:ptr] -> [* | t:ptr]
word stdlib-inputs
    g-stdlib@ not if "stdlib/**/*.sl" build-glob g-stdlib! end
    g-stdlib@ strlist_len for i in g-stdlib@ i strlist_get target-input end
end

# The last target is made by l2s: again when l2s, or the stdlib, changed.
[* | t:ptr] -> [* | t:ptr]
word by-l2s
    "L2S" build-option nip nip if compiler target-input else "l2s" target-dep end
    stdlib-inputs
end

# The string list with the file, if there is one, and what it imports from
# places beside it, and those files import (the stdlib is asked for as a whole).
[*, files:ptr, path:ptr | path_len:int] -> [* | files:ptr]
word with-imports
    let files p pn in
        files p pn strlist_contains? p pn exists? not or if files ret end
        files p pn strlist_push files!
        p pn file_read if 2drop files ret end
        let a n in
            a n lines let l in
                l strlist_len for i in
                    l i strlist_get trim let q qn in
                        q qn "import " starts_with? if
                            q 7 + qn 7 - split_ws let w in
                                w strlist_len if
                                    w 0 strlist_get "\"" "" replace let f fn in
                                        p pn path_dir f fn path_from let g:str in
                                            # (the list keeps the one it is given)
                                            files g path_normalize with-imports files!
                                            g str_free
                                        end
                                        f fn str_free
                                    end
                                end
                                w strlist_free
                            end
                        end
                    end
                end
                l strlist_free
            end
            a n str_free
        end
        files
    end
end

# A program of the repository, built at the level ("-O3", or "" for the
# compiler's default), again when a file it imports changed.
[*, t:ptr, name:ptr, name_len:int, source:ptr, source_len:int, output:ptr, output_len:int, level:ptr | level_len:int] -> [* | t:ptr]
word program-at
    let t na nn sa sn oa on fa fn in
        t na nn
        compilation-new compiler compilation-compiler sa sn compilation-add-file oa on compilation-output
        "--no-cache --temp-dir build/tools " fa fn str_cat compilation-flags
        target-compile by-l2s
        strlist_new sa sn with-imports let l in l strlist_len for i in l i strlist_get target-input end l strlist_free end
    end
end

[*, t:ptr, name:ptr, name_len:int, source:ptr, source_len:int, output:ptr | output_len:int] -> [* | t:ptr]
word program "" program-at end

# Where a tool's source is: tools/NAME.sl, or tools/SHORT/main.sl when it has several
# files (SHORT: its name without the l2 in front).
[*, name:ptr | name_len:int] -> [* | path:str]
word tool-source
    let na nn in
        "tools/" na nn str_cat ".sl" str_cat 2dup exists? if ret end str_free
        "tools/" nn 2 > if na nn "l2" strip_prefix drop else na nn end str_cat "/main.sl" str_cat
    end
end

# A tool as build/NAME, built with -O3: one that works on whole files while its user waits.
[*, t:ptr, name:ptr | name_len:int] -> [* | t:ptr]
word fast-tool
    let t na nn in
        t na nn na nn tool-source "build/" na nn str_cat "-O3" program-at
    end
end

# A tool as build/NAME.
[*, t:ptr, name:ptr | name_len:int] -> [* | t:ptr]
word tool
    let t na nn in
        t na nn na nn tool-source "build/" na nn str_cat program
    end
end

# The last target depends on each of the targets named.
[*, t:ptr, names:ptr | names_len:int] -> [* | t:ptr]
word deps
    split_ws
    let l in l strlist_len for i in l i strlist_get target-dep end l strlist_free end
end

# A target made from l2s's sources by l2s, with the options here.
[*, t:ptr, name:ptr, name_len:int | fn:Quot] -> [* | t:ptr]
word library-target
    target-add by-l2s "selfhost/*.sl" build-glob target-inputs "tools/shared/cache.sl" target-input "build.sl" target-input
end

# What l2s itself takes from stdlib/meta: the other files there are for the
# programs it compiles.
[*] -> [* | files:List(str)]
word meta-files
    strlist_new
    "selfhost/l2s.sl" file_read if 2drop ret end
    lines let files l in
        l strlist_len for i in
            l i strlist_get trim let a n in
                a n "import meta/" starts_with? if files "stdlib/" a 7 + n 7 - str_cat with-imports files! end
            end
        end
        l strlist_free
        files
    end
end

# l2s: when it is missing or older than its sources, the stdlib or the
# seed (with KEEP=1 only when missing).
[* | t:ptr] -> [* | t:ptr]
word l2s-target
    "l2s" q( build-l2s ) target-add "OUT" "selfhost/l2s" option target-output
    "KEEP" "0" option "0" streq if
        "selfhost/*.sl" build-glob target-inputs "stdlib/*.sl" build-glob target-inputs "stdlib/core/*.sl" build-glob target-inputs "stdlib/lang/*.sl" build-glob target-inputs meta-files target-inputs "tools/shared/cache.sl" target-input
        "SEED" "selfhost/seed/l2s" option target-input
    end
end

# The install's library is there and has the stdlib of this PREFIX.
[*] -> [* | bool]
word installed-root?
    "build/install/libl2s/l2s_root.sl" file_read
    let a n err in err 0 == and-if a n share root-text streq end end
end

[*] -> [* | t:ptr]
word targets
    targets-new
    "all" 0 target-add "l2s libs tools bin" deps

    "L2S" build-option nip nip if
        "l2s" 0 target-add
    else
        l2s-target
    end

    "libs" q( copy-libs ) target-add "libl2s" target-dep
    libs-dir "/libl2.a" str_cat target-output libs-dir "/libl2.so" str_cat target-output
    "libl2s" q( libs-dir libs-root all-libraries ) library-target
    libs-dir "/libl2s.a" str_cat target-output libs-dir "/libl2s.so" str_cat target-output
    libs-dir "/libl2s-live.a" str_cat target-output
    "libl2s-full" q( build-libs-full ) library-target libs-dir "/libl2s-full.a" str_cat target-output

    "tools" 0 target-add
    "l2fmt l2cov l2prof l2fuzz l2lsp l2docs lev l2db l2merge l2extract l2rewrite l2learn l2bisect l2stress l2fail l2reduce l2upgrade l2top l2dbview l2mux l2find l2doctor l2 l2migrate asm_same l2matrix l2package gen_man" deps
    "l2fmt" fast-tool
    "l2cov" fast-tool
    "l2prof" fast-tool
    "l2fuzz" fast-tool
    "l2lsp" fast-tool
    "l2docs" fast-tool
    # (its flags pragma links build/libl2.a, for its scripts)
    "lev" fast-tool "libs" target-dep
    "l2db" fast-tool
    "l2merge" fast-tool
    "l2bisect" fast-tool
    "l2stress" fast-tool
    "l2fail" fast-tool
    "l2reduce" fast-tool
    "l2upgrade" fast-tool
    "l2top" fast-tool
    "l2dbview" fast-tool
    "l2mux" fast-tool
    "l2find" fast-tool
    "l2doctor" fast-tool
    "l2package" fast-tool
    "l2extract" fast-tool
    "l2rewrite" fast-tool
    "l2learn" fast-tool
    "l2" tool
    "l2migrate" "tools/migrate/main.sl" "build/l2migrate" program
    "asm_same" tool
    "l2matrix" "tools/matrix/main.sl" "build/l2matrix" program
    "gen_man" "tools/gen/man.sl" "build/gen_man" program

    "bin" 0 target-add "bin/l2s bin/lev bin/l2db bin/test" deps
    "bin/l2s" q( compiler "bin/l2s" 0o755 put 0 ) target-add by-l2s "bin/l2s" target-output
    "bin/lev" q( "build/lev" "bin/lev" 0o755 put 0 ) target-add "lev" target-dep "bin/lev" target-output
    "bin/l2db" q( "build/l2db" "bin/l2db" 0o755 put 0 ) target-add "l2db" target-dep "bin/l2db" target-output
    "bin/test" "tools/matrix/testsuite.sl" "bin/test" program

    "bench" 0 target-add "bench_compile bench_runtime bench_library bench_sqlite bench_history" deps
    "bench_compile" "tools/bench/bench_compile.sl" "build/bench_compile" program
    "bench_runtime" "tools/bench/bench_runtime.sl" "build/bench_runtime" program
    "bench_library" "tools/bench/bench_library.sl" "build/bench_library" program
    "bench_sqlite" "tools/bench/bench_sqlite.sl" "build/bench_sqlite" program
    "bench_history" "tools/bench/bench_history.sl" "build/bench_history" program

    # (from what l2s and l2 print with --help and --version, the commit: always)
    "man" q( strlist_new "build/gen_man" strlist_push "build/man" strlist_push build-run ) target-add
    "l2s gen_man l2" deps
    "test" q( run-test ) target-add "all" target-dep
    "matrix" q( run-matrix ) target-add "all" target-dep

    "libl2s-install" q( "build/install" path_abs share all-libraries ) library-target
    "build/install/libl2s.a" target-output "build/install/libl2s.so" target-output
    "build/install/libl2s-live.a" target-output
    installed-root? not if target-force end
    "lev-installed" "tools/lev/main.sl" "build/install/lev" "-O3 -D LEV_INSTALLED" program-at "libl2s-install" target-dep
    "install" q( install ) target-add
    "l2s libl2s-install lev-installed man" deps INSTALLED_TOOLS deps "l2" target-dep
    "uninstall" q( uninstall ) target-add
    "deb" q( make-deb ) target-add "l2package" target-dep
    "arch" q( make-arch ) target-add "l2package" target-dep
    "clean" q( clean ) target-add
end

# --help, and an error for an option there is not.
[*] -> [*]
word check-options
    argc 1 - for i in
        i 1 + arg
        let a n in
            a n "--" streq if ret end
            a n is? ["-h" | "--help"] if usage 0 exit end
            a n "-" starts_with? if
                a n is? ["-f" | "--force" | "--list"] a n "--jobs" starts_with? or
                a n "-j" starts_with? or not if
                    "build.sh: unknown option '" a n str_cat "' (--help)" str_cat eputs 2 exit
                end
            end
        end
    end
end

word main
    # (an l2s from before it did, as the seed may be, leaves the timer of its
    # --ct-time-limit to a script it finds in the cache: SIGPROF after 0.1 s)
    32 halloc let t in t 32 memzero 2 t 0 syscall.setitimer drop t hfree end
    check-options
    # (the names targets-main takes)
    "PREFIX DESTDIR SHARE BY MAINTAINER URL STAGES LIB_ROOT" split_ws
    let l in l strlist_len for i in l i strlist_get build-option drop 2drop end end
    targets targets-main
end
