# l2: one entry point for the L2 toolchain (`./l2`, and the installed
# `l2`): it builds, runs, tests and formats L2 programs with l2c or l2s and
# the tools written in L2.  The usage text below lists the commands.
#
#   build/l2c tools/l2.sl -o build/l2     (make builds it; ./l2 runs it)
#
# The tree it belongs to (its stdlib, tools and compilers) is the
# directory the executable is in when that has a stdlib (an install's
# SHARE), else the one above it (a checkout's build/).

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import hash.sl
import errno.sl

#usage [*] -> [*, addr | len]
word usage
    "l2: one entry point for the L2 toolchain.

    l2 build [OPTIONS] [FILE]          compile FILE, or the project (project.sl)
    l2 run [OPTIONS] [FILE [ARGS]]     compile and run; what follows FILE goes to the program
    l2 debug [OPTIONS] [FILE [ARGS]]   build with --debug and run it in gdb (l2-stack, l2-bt, ...)
    l2 db [OPTIONS] [FILE [ARGS]]      build with --debug and run it in l2db, the L2 debugger
                                       (breakpoints, step, next, the stacks; help at its prompt)
    l2 cov [OPTIONS] [FILE [ARGS]]     build with --coverage, run, and report the lines and words that ran
    l2 prof [OPTIONS] [FILE [ARGS]]    build with --profile, run, and report the busiest words
                                       (l2prof.out stays; l2prof --hot writes --hot-words input)
    l2 check [OPTIONS] [FILE]          parse and compile without writing anything
    l2 lint [OPTIONS] [FILE]           check with every lint on (--lint)
    l2 asm [OPTIONS] [FILE]            print the assembly, with source lines (--annotate-asm)
    l2 ir [OPTIONS] [FILE]             print the program's op lists (--emit-ir)
    l2 tokens FILE                     print the file's tokens (--emit-tokens)
    l2 test [PATH...]                  run the project's tests (tests/*.sl against NAME.expected)
    l2 new NAME                        create a project in the directory NAME
    l2 fmt [--check] FILE...           format source files (4-space indentation)
    l2 stack FILE WORD                 the stack after each token of WORD (names from effect comments)
    l2 lsp                             the language server (LSP on stdin/stdout) for editors
    l2 docs [OPTIONS] [QUERY]          the documentation explorer: the library's words, the
                                       language and compile-time references (a listing
                                       when not on a terminal; --help lists its options)
    l2 lev [FILE...]                   the editor (modal, as vi; lev --help)
    l2 repl                            the interactive prompt
    l2 explain CODE                    what a diagnostic code means
    l2 clean                           remove the build directory's artifacts
    l2 version                         print the version

The project is the nearest project.sl in the current directory or a parent:
an L2 file whose `flags` pragmas hold the build settings (`flags \"-o
build/app -O2\"`) and whose imports are the program.  l2s (selfhost/l2s,
an installed one, or one on the PATH; l2c when there is none) builds;
`--compiler l2c` (or l2s, or a path) before the command's other options
chooses the compiler, as do L2_COMPILER and a `# compiler: l2c` line in
project.sl.  `--release`
builds with -O3.  A file starting with `#!/usr/bin/env -S l2 run` runs as
a script."
end

global g_root           # the tree (a path)
global g_rootn
global g_compiler       # the compiler's command line (a string list: the program, then -O3)

#root [*] -> [*, addr | len]
word root g_root @ g_rootn @ end

#root-path [*, addr | len] -> [*, addr | len]
# A path in the tree (a new string).
word root-path root 2swap path_join end

#fail [*, addr | len] -> [*]
# The message on stderr, and exit status 1.
word fail eputs 1 exit end

#set-root [*] -> [*]
word set-root
    "/proc/self/exe" realpath drop path_dir
    2dup "stdlib" path_join is_dir? not if path_dir end
    str_copy g_rootn swap ! g_root swap !
end

# ---------------------------------------------------------------------------
#  The compiler
# ---------------------------------------------------------------------------

#installed [*, name | name_len] -> [*, addr, len | found]
# An installed program beside the tree (PREFIX/bin/NAME for the tree
# PREFIX/share/l2), else one in the PATH.
word installed
    with na nn in
        root path_dir path_dir "bin" path_join na @ nn @ path_join
        2dup is_file? if 1 ret end
        2drop na @ nn @ which
    end
end

#l2c-path [*] -> [*, addr | len]
# build/l2c of the tree, an installed l2c, or one in the PATH (build/l2c
# when there is none).
word l2c-path
    "build/l2c" root-path 2dup is_file? if ret end
    2drop "l2c" installed if ret end
    2drop "build/l2c" root-path
end

#l2s-path [*] -> [*, addr | len]
# selfhost/l2s of the tree, an installed l2s, or one in the PATH.
word l2s-path
    "selfhost/l2s" root-path 2dup is_file? if ret end
    2drop "l2s" installed if ret end
    2drop "selfhost/l2s" root-path
end

#named-compiler [*, name | name_len] -> [*, addr | len]
# l2c, l2s, or a path, as its program.
word named-compiler
    with na nn in
        na @ nn @ "l2c" streq na @ nn @ "c" streq or if l2c-path ret end
        na @ nn @ "l2s" streq if l2s-path ret end
        na @ nn @ "python" streq na @ nn @ "py" streq or na @ nn @ "main.py" streq or if
            "l2: the Python compiler is gone (l2c or l2s)" fail
        end
        na @ nn @
    end
end

#project-compiler [*, path | path_len] -> [*, addr, len | found]
# The `# compiler: NAME` line of a project file.
word project-compiler
    file_read not if 2drop 0 0 0 ret end
    lines
    with sl in
        0
        while dup sl @ strlist_len < do
            sl @ over strlist_get trim 2dup "# compiler:" starts_with? if
                11 - swap 11 + swap trim rot drop 1 ret
            end
            2drop 1 +
        end
        drop 0 0 0
    end
end

#find-project [*] -> [*, addr, len | found]
# The nearest project.sl in the working directory or a parent.
word find-project
    getcwd
    while 1 do
        2dup "project.sl" path_join 2dup is_file? if 2swap 2drop 1 ret end
        2drop
        2dup "/" streq if 2drop 0 0 0 ret end
        path_dir
    end
end

#sl-remove [*, sl | i] -> [* | sl]
# The list without its string i.
word sl-remove
    2 *
    with sl j in
        sl @ j @ da_remove drop j @ da_remove drop
    end
end

#take-flag [*, args, name | name_len] -> [* | found]
# Takes the argument from the list.
word take-flag
    with sl na nn in
        0
        while dup sl @ strlist_len < do
            sl @ over strlist_get na @ nn @ streq if sl @ swap sl-remove drop 1 ret end
            1 +
        end
        drop 0
    end
end

#take-option [*, args, name | name_len] -> [*, addr, len | found]
# Takes the option and its value from the list.
word take-option
    with sl na nn in
        0
        while dup 1 + sl @ strlist_len < do
            sl @ over strlist_get na @ nn @ streq if
                sl @ over 1 + strlist_get rot
                with i in
                    sl @ i @ sl-remove i @ sl-remove drop
                end
                1 ret
            end
            1 +
        end
        drop 0 0 0
    end
end

#compiler-cmd [* | args] -> [*]
# The compiler's command line (g_compiler) from the driver's options,
# which it takes from the arguments: --compiler NAME (or --l2c, --l2s),
# else L2_COMPILER, else the project's, else l2s (l2c when there is no
# l2s); --release adds -O3.
word compiler-cmd
    with args in
        args @ "--release" take-flag
        args @ "--python" take-flag if "python" named-compiler 2drop end
        args @ "--l2s" take-flag if
            "l2s" str_copy
        else
            args @ "--l2c" take-flag if "l2c" str_copy else 0 0 end
        end
        with release na nn in
            args @ "--compiler" take-option if nn swap ! na swap ! else 2drop end
            nn @ 0 == if
                "L2_COMPILER" getenv over 0 > and if nn swap ! na swap ! else 2drop end
            end
            nn @ 0 == if
                find-project if project-compiler if nn swap ! na swap ! else 2drop end else 2drop end
            end
            nn @ 0 == if
                l2s-path 2dup is_file? if nn swap ! na swap ! else 2drop "l2c" nn swap ! na swap ! end
            end
            na @ nn @ named-compiler
            with pa pn in
                pa @ pn @ is_file? not if
                    "l2: " pa @ pn @ str_cat " does not exist (build it with make)" str_cat fail
                end
                strlist_new pa @ pn @ strlist_push
                release @ if "-O3" strlist_push end
                g_compiler swap !
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running programs
# ---------------------------------------------------------------------------

#command [* | sl] -> [* | cmd]
# A command of the list's strings (the program first).
word command
    with sl in
        sl @ 0 strlist_get cmd_new
        1
        while dup sl @ strlist_len < do
            swap sl @ 2 pick strlist_get cmd_arg swap
            1 +
        end
        drop
    end
end

#run-list [* | sl] -> [* | code]
# Runs the command (stdin, stdout and stderr the driver's): its exit code.
word run-list command dup cmd_run swap cmd_free end

#exec-list [* | sl] -> [*]
# Replaces the driver with the command.
word exec-list
    dup command cmd_exec
    swap 0 strlist_get "l2: cannot run " 2swap str_cat ": " str_cat rot neg strerror str_cat fail
end

#append [*, sl | from] -> [* | sl]
# The strings of FROM added to the list.
word append strlist_extend end

#tool [*, name | name_len] -> [*, addr, len | ok]
# A tool written in L2 (tools/NAME.sl): installed in the tree (tools/NAME),
# else build/NAME, built by l2c when it is missing or older than its
# sources (tools/NAME.sl, libs/*.sl, the stdlib).
word tool
    with na nn in
        "tools/" na @ nn @ str_cat root-path
        2dup is_file? if 1 ret end
        ".sl" str_cat
        "build/" na @ nn @ str_cat root-path
        with sa sn ba bn in
            sa @ sn @ file_mtime
            "libs" root-path newest max "stdlib" root-path newest max
            ba @ bn @ is_file? if
                ba @ bn @ file_mtime <= if ba @ bn @ 1 ret end
            else
                drop
            end
            "build/l2c" root-path
            with ca cn in
                ca @ cn @ is_file? not if
                    "l2: " na @ nn @ str_cat " needs l2c to be built (make builds it)" str_cat eputs 0 0 0 ret
                end
                ca @ cn @ cmd_new sa @ sn @ cmd_arg "--no-cache" cmd_arg "-o" cmd_arg ba @ bn @ cmd_arg
                root cmd_cwd dup cmd_capture
                with cmd oa on ea en code in
                    cmd @ cmd_free
                    code @ 0 != if oa @ on @ ewrite_buf ea @ en @ ewrite_buf 0 0 0 ret end
                end
                ba @ bn @ 1
            end
        end
    end
end

#newest [*, dir | dir_len] -> [* | seconds]
# The newest modification time of the .sl files in the directory.
word newest
    with da dn in
        da @ dn @ listdir
        dup 0 < if drop 0 ret end
        0
        with dl t in
            0
            while dup dl @ dl_len < do
                dl @ over dl_name 2dup ".sl" ends_with? if
                    da @ dn @ 2swap path_join file_mtime t @ max t swap !
                else
                    2drop
                end
                1 +
            end
            drop
            t @
        end
    end
end

#cache-dir [*] -> [*, addr | len]
# $XDG_CACHE_HOME/l2/run, else ~/.cache/l2/run.
word cache-dir
    "XDG_CACHE_HOME" getenv over 0 > and if "l2/run" path_join ret end
    2drop "HOME" getenv drop ".cache/l2/run" path_join
end

#split-file [* | args] -> [* | index]
# The index of the file (the first argument ending in .sl, not an
# option), or -1.
word split-file
    with sl in
        0
        while dup sl @ strlist_len < do
            sl @ over strlist_get
            2dup ".sl" ends_with? -rot "-" starts_with? not and if ret end
            1 +
        end
        drop -1
    end
end

global g_file           # the file to compile (a string)
global g_filen
global g_opts           # the options before it (a string list)
global g_rest           # the arguments after it (a string list)
global g_cwd            # the directory to compile in (the project's), or 0
global g_cwdn

#source-or-project [* | args] -> [*]
# The file to compile (the project file when the arguments name none),
# the options, what follows the file, and the directory to compile in.
word source-or-project
    with sl in
        sl @ split-file
        strlist_new g_opts swap ! strlist_new g_rest swap ! g_cwd 0 !
        with at in
            at @ 0 < if
                find-project not if
                    2drop "l2: no FILE given and no project.sl in this directory or a parent (l2 new NAME makes one)" fail
                end
                with pa pn in
                    pa @ pn @ g_filen swap ! g_file swap !
                    pa @ pn @ path_dir str_copy g_cwdn swap ! g_cwd swap !
                end
                g_opts @ sl @ append g_opts swap !
                ret
            end
            sl @ at @ strlist_get str_copy g_filen swap ! g_file swap !
            0
            while dup sl @ strlist_len < do
                dup at @ < if
                    g_opts @ sl @ 2 pick strlist_get strlist_push g_opts swap !
                else
                    dup at @ > if g_rest @ sl @ 2 pick strlist_get strlist_push g_rest swap ! end
                end
                1 +
            end
            drop
        end
    end
end

#drop-dashes [*] -> [*]
# The program's arguments without a leading --.
word drop-dashes
    g_rest @ strlist_len if
        g_rest @ 0 strlist_get "--" streq if g_rest @ 0 sl-remove drop end
    end
end

#hex16 [*, addr | len] -> [*, addr | len]
# The first 16 hex digits of the text's SHA-256 (a new string).
word hex16
    65 alloc
    with out in
        out @ sha256_hex drop 16 str_copy
        out @ 65 free
    end
end

#build-for-run [* | extra] -> [*, addr, len | ok]
# Compiles the file (with the extra options first): a project's output
# where its flags say, a single file into the user's cache, not next to
# it.  The executable's path.
word build-for-run
    with extra in
        g_compiler @ da_clone g_file @ g_filen @ strlist_push extra @ append g_opts @ append
        with sl in
            g_cwd @ 0 == g_opts @ "-o" strlist_has? not and if
                g_file @ g_filen @ path_abs
                with ra rn in
                    cache-dir ra @ rn @ hex16 path_join
                    with da dn in
                        da @ dn @ mkdir_p drop
                        sl @ "-o" strlist_push da @ dn @ ra @ rn @ path_base path_stem path_join strlist_push
                        "--temp-dir" strlist_push da @ dn @ "build" path_join strlist_push sl swap !
                    end
                end
            end
            sl @ command g_cwd @ if g_cwd @ g_cwdn @ cmd_cwd end
            dup cmd_capture
            with cmd oa on ea en code in
                cmd @ cmd_free
                ea @ en @ ewrite_buf
                0 0
                with ba bn in
                    oa @ on @ lines
                    with ls in
                        0
                        while dup ls @ strlist_len < do
                            ls @ over strlist_get
                            with la ln in
                                la @ ln @ "[info] built " starts_with? if
                                    la @ 13 + ln @ 13 - trim bn swap ! ba swap !
                                else
                                    la @ ln @ "[info] " starts_with? la @ ln @ " is up to date" ends_with? and if
                                        la @ 7 + ln @ 7 - 14 - trim bn swap ! ba swap !
                                    else
                                        la @ ln @ "[info] " starts_with? not if la @ ln @ puts end
                                    end
                                end
                            end
                            1 +
                        end
                        drop
                    end
                    code @ 0 != bn @ 0 == or if
                        code @ 0 == if oa @ on @ write_buf end
                        0 0 0 ret
                    end
                    ba @ c@ 47 == if ba @ bn @ 1 ret end
                    g_cwd @ if g_cwd @ g_cwdn @ else getcwd end ba @ bn @ path_join 1
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The commands
# ---------------------------------------------------------------------------

#program [*, exe | exe_len] -> [* | sl]
# The program's command line: the executable and its arguments.
word program
    strlist_new -rot strlist_push g_rest @ append
end

#cmd-run [* | args] -> [* | code]
word cmd-run
    dup compiler-cmd source-or-project drop-dashes
    strlist_new build-for-run not if 2drop 1 ret end
    program exec-list 1
end

#cmd-debug [* | args] -> [* | code]
# Builds with source line info and no optimization, and runs gdb on it
# with the L2 commands (tools/gdb/l2.py).
word cmd-debug
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--debug" strlist_push "-O0" strlist_push build-for-run not if 2drop 1 ret end
    "gdb" which not if 2drop 2drop "l2 debug: gdb is not installed" fail end
    with ea en ga gn in
        strlist_new ga @ gn @ strlist_push "-q" strlist_push "-ex" strlist_push "set debuginfod enabled off" strlist_push
        "-x" strlist_push "tools/gdb/l2.py" root-path strlist_push "--args" strlist_push
        ea @ en @ strlist_push g_rest @ append exec-list 1
    end
end

#cmd-db [* | args] -> [* | code]
# Builds with source line info and no optimization, and runs l2db on it.
word cmd-db
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--debug" strlist_push "-O0" strlist_push build-for-run not if 2drop 1 ret end
    "l2db" tool not if 2drop 2drop 1 ret end
    with ea en da dn in
        strlist_new da @ dn @ strlist_push ea @ en @ strlist_push g_rest @ append exec-list 1
    end
end

#cmd-cov [* | args] -> [* | code]
# Builds with --coverage, runs the program (it writes l2cov.out here), and
# prints the coverage of its own files.
word cmd-cov
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--coverage" strlist_push build-for-run not if 2drop 1 ret end
    with ea en in
        ea @ en @ program run-list
        dup 0 != if int>str "l2 cov: the program exited with " 2swap str_cat puts else drop end
        "l2cov" tool not if 2drop 1 ret end
        # (L2_ROOT: the stdlib the report leaves out is this tree's)
        cmd_new ea @ en @ cmd_arg "l2cov.out" cmd_arg "L2_ROOT" root cmd_env dup cmd_run swap cmd_free
    end
end

#cmd-prof [* | args] -> [* | code]
# Builds with --profile, runs the program (it writes l2prof.out here),
# and prints the profile.
word cmd-prof
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--profile" strlist_push build-for-run not if 2drop 1 ret end
    with ea en in
        ea @ en @ program run-list
        dup 0 != if int>str "l2 prof: the program exited with " 2swap str_cat puts else drop end
        "l2prof" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push ea @ en @ strlist_push "l2prof.out" strlist_push run-list
    end
end

#cmd-compile [*, args | extra] -> [* | code]
# The compiler on the file (or the project), the extra options first.
word cmd-compile
    with args extra in
        args @ compiler-cmd args @ source-or-project
        g_compiler @ da_clone g_file @ g_filen @ strlist_push extra @ append g_opts @ append g_rest @ append
        command g_cwd @ if g_cwd @ g_cwdn @ cmd_cwd end
        dup cmd_run swap cmd_free
    end
end

#words [*, addr | len] -> [* | sl]
# The text's words (split at spaces), a new list.
word words split_ws end

#cmd-test [* | args] -> [* | code]
# Builds and runs each test (tests/*.sl of the project, or the paths
# given): its output must be NAME.expected's, else it must exit with 0.
# In the L2 repository itself (no arguments, no project), its own suite
# (make test's).
word cmd-test
    with args in
        args @ compiler-cmd
        args @ strlist_len 0 == if
            find-project nip nip not "tools/l2test.sl" is_file? and if
                strlist_new "bash" strlist_push "tools/l2tests/run.sh" strlist_push "tools/l2test.sl" strlist_push
                "--" strlist_push "--compiler" strlist_push g_compiler @ 0 strlist_get strlist_push run-list ret
            end
        end
        strlist_new
        with files in
            args @ strlist_len 0 == if
                find-project if path_dir "tests" path_join else 2drop "tests" str_copy end
                args @ -rot strlist_push args swap !
            end
            0
            while dup args @ strlist_len < do
                args @ over strlist_get
                2dup is_dir? if
                    files @ -rot test-files files swap !
                else
                    files @ -rot str_copy strlist_push files swap !
                end
                1 +
            end
            drop
            files @ strlist_len 0 == if "l2 test: no tests found" puts 1 ret end
            0
            with failed in
                0
                while dup files @ strlist_len < do
                    files @ over strlist_get run-test if failed failed @ 1 + ! end
                    1 +
                end
                drop
                files @ strlist_len failed @ - int>str " passed, " str_cat failed @ int>str str_cat " failed" str_cat puts
                failed @ 0 != if 1 else 0 end
            end
        end
    end
end

#test-files [*, list, dir | dir_len] -> [* | list]
# The .sl files in the directory, in name order.
word test-files
    with sl da dn in
        da @ dn @ listdir
        dup 0 < if drop sl @ ret end
        strlist_new swap
        with names dl in
            0
            while dup dl @ dl_len < do
                dl @ over dl_name 2dup ".sl" ends_with? if
                    da @ dn @ 2swap path_join names @ -rot strlist_push names swap !
                else
                    2drop
                end
                1 +
            end
            drop
            names @ strlist_sort names swap !
            sl @ names @ append
        end
    end
end

#run-test [*, path | path_len] -> [* | failed]
# Builds and runs one test: PASS or FAIL and why.
word run-test
    with pa pn in
        pa @ pn @ str_copy g_filen swap ! g_file swap ! strlist_new g_opts swap ! strlist_new g_rest swap ! g_cwd 0 !
        strlist_new build-for-run not if
            2drop "FAIL " pa @ pn @ str_cat " (does not compile)" str_cat puts 1 ret
        end
        2dup cmd_new dup cmd_output
        with ea en cmd oa on code in
            cmd @ cmd_free
            pa @ pn @ 3 - ".expected" str_cat
            with xa xn in
                xa @ xn @ is_file? if
                    xa @ xn @ file_read drop oa @ on @ streq not if
                        "FAIL " pa @ pn @ str_cat " (output differs from " str_cat xa @ xn @ path_base str_cat ")" str_cat
                        puts 1 ret
                    end
                else
                    code @ 0 != if
                        "FAIL " pa @ pn @ str_cat " (exit code " str_cat code @ int>str str_cat ")" str_cat puts 1 ret
                    end
                end
            end
            "PASS " pa @ pn @ str_cat puts 0
        end
    end
end

#project-sl [*, name | name_len] -> [*, addr | len]
word project-sl
    with na nn in
        "# " na @ nn @ str_cat ": the build settings (flags pragmas) and the program's root.
# `l2 build` compiles this file, `l2 run` builds and runs it.
flags \"-o build/" str_cat na @ nn @ str_cat "\"
import src/main.sl
" str_cat
    end
end

#main-sl [*, name | name_len] -> [*, addr | len]
word main-sl
    with na nn in
        "import stdlib.sl

#main [*] -> [* | code]
word main
    \"Hello from " na @ nn @ str_cat "!\" puts
    0
end
" str_cat
    end
end

#test-sl [*] -> [*, addr | len]
word test-sl
    "import stdlib.sl

# A test prints what tests/hello.expected holds (or exits 0 when there is
# no .expected file).
word main
    2 3 + puti cr
    0
end
"
end

#write [*, dir, dir_len, name, name_len, text | text_len] -> [*]
# Writes the file DIR/NAME.
word write
    with da dn na nn ta tn in
        da @ dn @ na @ nn @ path_join ta @ tn @ file_write 0 < if
            "l2 new: cannot write " da @ dn @ na @ nn @ path_join str_cat fail
        end
    end
end

#cmd-new [* | args] -> [* | code]
word cmd-new
    with args in
        args @ strlist_len 1 != if "usage: l2 new NAME" fail end
        args @ 0 strlist_get
        with ta tn in
            ta @ tn @ exists? if "l2 new: " ta @ tn @ str_cat " already exists" str_cat fail end
            ta @ tn @ path_base
            with na nn in
                ta @ tn @ "src" path_join mkdir_p 0 < if "l2 new: cannot make " ta @ tn @ str_cat fail end
                ta @ tn @ "tests" path_join mkdir_p drop
                ta @ tn @ "project.sl" na @ nn @ project-sl write
                ta @ tn @ "src/main.sl" na @ nn @ main-sl write
                ta @ tn @ "tests/hello.sl" test-sl write
                ta @ tn @ "tests/hello.expected" "5\n" write
                ta @ tn @ ".gitignore" "build/\n" write
                "created " ta @ tn @ str_cat ": project.sl, src/main.sl, tests/hello.sl" str_cat puts
                "next: cd " ta @ tn @ str_cat " && l2 run" str_cat puts
            end
        end
        0
    end
end

#cmd-tool [*, args, name | name_len] -> [* | code]
# The tool with the arguments.
word cmd-tool
    tool not if 2drop drop 1 ret end
    strlist_new -rot strlist_push swap append run-list
end

#cmd-flag [*, args, flag | flag_len] -> [* | code]
# The compiler with the flag (repl, explain, clean, version).
word cmd-flag
    with args fa fn in
        args @ compiler-cmd
        g_compiler @ da_clone fa @ fn @ strlist_push args @ append
        run-list
    end
end

#dispatch [*, args, cmd | cmd_len] -> [* | code]
word dispatch
    with args ca cn in
        ca @ cn @ "build" streq if args @ strlist_new cmd-compile ret end
        ca @ cn @ "run" streq if args @ cmd-run ret end
        ca @ cn @ "debug" streq if args @ cmd-debug ret end
        ca @ cn @ "db" streq if args @ cmd-db ret end
        ca @ cn @ "prof" streq if args @ cmd-prof ret end
        ca @ cn @ "cov" streq if args @ cmd-cov ret end
        ca @ cn @ "check" streq if args @ "--check" words cmd-compile ret end
        ca @ cn @ "lint" streq if args @ "--lint --no-artifact" words cmd-compile ret end
        ca @ cn @ "asm" streq if args @ "--emit-asm --annotate-asm -o -" words cmd-compile ret end
        ca @ cn @ "ir" streq if args @ "--emit-ir" words cmd-compile ret end
        ca @ cn @ "tokens" streq if args @ "--emit-tokens" words cmd-compile ret end
        ca @ cn @ "test" streq if args @ cmd-test ret end
        ca @ cn @ "new" streq if args @ cmd-new ret end
        ca @ cn @ "fmt" streq if args @ "l2fmt" cmd-tool ret end
        ca @ cn @ "stack" streq if
            args @ strlist_len 2 != if "usage: l2 stack FILE WORD" fail end
            strlist_new "--root" strlist_push root strlist_push "--stack" strlist_push args @ append
            "l2lsp" cmd-tool ret
        end
        ca @ cn @ "lsp" streq if
            "l2lsp" tool not if 2drop 1 ret end
            strlist_new -rot strlist_push "--root" strlist_push root strlist_push
            l2c-path 2dup is_file? if
                with pa pn in "--compiler" strlist_push pa @ pn @ strlist_push end
            else
                2drop
            end
            args @ append exec-list 1 ret
        end
        ca @ cn @ "docs" streq if args @ "l2docs" cmd-tool ret end
        ca @ cn @ "lev" streq if args @ "lev" cmd-tool ret end
        ca @ cn @ "repl" streq if args @ "--repl" cmd-flag ret end
        ca @ cn @ "explain" streq if args @ "--explain" cmd-flag ret end
        ca @ cn @ "clean" streq if args @ "--clean" cmd-flag ret end
        ca @ cn @ "version" streq if args @ "--version" cmd-flag ret end
        "l2: unknown command '" ca @ cn @ str_cat "' (l2 help lists them)" str_cat eputs 2
    end
end

word main
    set-root
    argc 2 < if usage puts 0 ret end
    1 arg
    with ca cn in
        ca @ cn @ "-h" streq ca @ cn @ "--help" streq or ca @ cn @ "help" streq or if usage puts 0 ret end
        strlist_new 2
        with args i in
            while i @ argc < do
                args @ i @ arg strlist_push args swap !
                i i @ 1 + !
            end
            args @ ca @ cn @ dispatch
        end
    end
end
