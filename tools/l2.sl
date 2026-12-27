# l2: one entry point for the L2 toolchain (`./l2`, and the installed
# `l2`): it builds, runs, tests and formats L2 programs with l2s and the
# tools written in L2.  The usage text below lists the commands.
#
#   selfhost/l2s tools/l2.sl -o build/l2     (./build.sh builds it; ./l2 runs it)
#
# The tree it belongs to (its stdlib, tools and compiler) is the
# directory the executable is in when that has a stdlib (an install's
# SHARE), else the one above it (a checkout's build/).

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import hash.sl
import errno.sl
import live_client.sl
import plugins/registry.sl
import ../libs/l2editor.sl
import ../libs/l2leftovers.sl
import ../libs/l2cache.sl
import find.sl

#usage [*] -> [*, addr | len]
word usage
    "l2: one entry point for the L2 toolchain.

    l2 build [OPTIONS] [FILE]          compile FILE, or the project (project.sl)
    l2 build [DIR|FILE] [-- ARGS]      compile and run a build script (DIR/build.sl, a FILE
                                       named build.sl, else ./build.sl) with ARGS
    l2 run [OPTIONS] [FILE [ARGS]]     compile and run; what follows FILE goes to the program
    l2 debug [OPTIONS] [FILE [ARGS]]   build with --debug and run it in gdb
    l2 db [OPTIONS] [FILE [ARGS]]      build with --debug and run it in l2db, the L2 debugger
    l2 db --order SEED:N [OPTIONS] [FILE [ARGS]]
                                       ... or run it in N orders of its threads, each from a
                                       random number, until one goes wrong: what it was, and
                                       exit status 1 (0: none did)
    l2 db --attach PID                 ... or debug a program that runs
                                       (breakpoints, step, next, the stacks; help at its prompt)
    l2 db --core FILE [PROGRAM]        ... or look at a program that crashed, from its core file
    l2 db --dap                        the debugger for an editor: the Debug Adapter Protocol
    l2 db --ct [OPTIONS] [FILE]        the same for its compile-time code: macros, compile-time
                                       words, event handlers, as the compiler runs them
    l2 trace [OPTIONS] WORD... [-- [OPTIONS] [FILE [ARGS]]]
                                       run it and show every call of the words: what each was
                                       given, gave back or threw, and its time (--help)
    l2 trace [OPTIONS] WORD... --attach PID
                                       ... in a program that runs
    l2 cov [OPTIONS] [FILE [ARGS]]     build with --coverage, run, and report the lines and words that ran
    l2 prof [OPTIONS] [FILE [ARGS]]    build with --profile, run, and report the busiest words
                                       (l2prof.out stays; l2prof --hot writes --hot-words input)
    l2 prof --heap [--leaks] [--paths] [OPTIONS] [FILE [ARGS]]
                                       the same with --heap-profile: what each line allocated,
                                       and what was never freed (l2heap.out stays)
    l2 prof --heap --attach PID        the heap of a running --heap-profile program, and what has
                                       grown since the last look (l2prof --heap --help: the options)
    l2 check [OPTIONS] [FILE]          parse and compile without writing anything
    l2 lint [OPTIONS] [FILE]           check with every lint on (--lint)
    l2 asm [OPTIONS] [FILE]            print the assembly, with source lines (--annotate-asm)
    l2 ir [OPTIONS] [FILE]             print the program's op lists (--emit-ir)
    l2 tokens FILE                     print the file's tokens (--emit-tokens)
    l2 test [PATH...]                  run the project's tests (tests/*.sl against NAME.expected),
                                       and test its laws (law.sl)
    l2 fuzz [FILE] WORD [OPTIONS]      inputs that make WORD fail, from the kinds in its effect
                                       comment; --same OLD NEW compares two words, --laws tests the
                                       program's laws (--help)
    l2 new NAME                        create a project in the directory NAME
    l2 add URL [NAME] [--ref REF]      a dependency: a git repository cloned into deps/NAME
                                       (import NAME/FILE.sl), its commit kept in l2.lock
    l2 deps                            the dependencies fetched and checked out at l2.lock's commits
    l2 update [NAME...]                dependencies moved to their REF's (or branch's) newest commit
    l2 remove NAME                     a dependency dropped
    l2 fmt [--check] FILE...           format source files (4-space indentation)
    l2 effects [--write] FILE...       the effect comments FILE's definitions lack, from their
                                       inferred effects (l2s --emit-effects); --write adds them
    l2 merge BASE OURS THEIRS          two changed copies of a file merged by their definitions;
                                       --install makes it git's merge of *.sl in this repository
    l2 bisect GOOD [BAD] -- COMMAND    the commit that broke COMMAND, or made it slower (--time,
                                       --bench FILE.sl), looked for in a worktree of its own (--help)
    l2 reduce FILE.sl -- COMMAND       the smallest program for which COMMAND still ends with 0; also
                                       --error CODE, --crash, --hangs SECONDS, --differs -O0 -O3 (--help)
    l2 migrate --rule NAME PATH...     source written anew for a change of the language, as
                                       bytes: c@ and c! as u8@ and u8! (--write changes it)
    l2 extract --repeated FILE [N NAME]  the code that is in FILE several times; N of it made a
                                       word NAME: the diff, and whether the program does the
                                       same (--write changes FILE; l2 extract --help)
    l2 find EXAMPLE [FILE]             the words that do what an example says: '3 4 -> 7',
                                       '\"hello\" -> \"HELLO\"', '[3 1 2] -> [1 2 3]' (--help)
    l2 find PATTERN [FILE|DIR...]      the places a pattern of tokens matches: 'dup 0 ==',
                                       'if $$body end', '$x:int +' (l2 rewrite --help)
    l2 rewrite PATTERN REPLACEMENT [FILE|DIR...]
                                       what replacing them would change, as a diff; --write does it,
                                       -i asks for each place, --check compiles the files
    l2 stack FILE WORD                 the stack after each token of WORD (names from effect comments)
    l2 stack-depth [OPTIONS] [FILE [WORD]]
                                       how many bytes of the three stacks the program takes: main,
                                       each thread's and task's word (or WORD), and what adds the most
    l2 lsp                             the language server (LSP on stdin/stdout) for editors
    l2 editor NAME                     L2 support installed in an editor, with the language
                                       server: vim, nvim, emacs, vscode or helix
    l2 docs [OPTIONS] [QUERY]          the documentation explorer: the library's words, the
                                       language and compile-time references (a listing
                                       when not on a terminal; --help lists its options)
    l2 top [OPTIONS]                   what the machine does: processor, memory, disks, network,
                                       processes; --once prints it, --json too; --record writes it
                                       to a file, --at 3:00 shows it later (--help)
    l2 dbview FILE [TABLE]             a SQLite database file: its tables and their rows, searched,
                                       sorted, filtered, changed, and queries; without SQLite
                                       (? lists the keys)
    l2 dbview FILE --query SQL         the answer to a SELECT; --csv, --json: in that form;
                                       with a TABLE in its place all of its rows
    l2 mux [COMMAND...]                several terminals in one: sessions of windows, split into
                                       panes, with the keys of tmux (--help)
    l2 lev [FILE...]                   the editor (modal, as vi; lev --help)
    l2 learn [LESSON[/EXERCISE]]       lessons with exercises, in lev: the tests run as you type;
                                       --plain: in any editor, --list: what is done (--help)
    l2 repl [FILE]                     the interactive prompt, with FILE loaded: a source, or a
                                       session :save wrote
    l2 live                            the running programs built with --live
    l2 live PID FILE                   FILE's words into the program PID, while it runs
    l2 explain CODE                    what a diagnostic code means
    l2 clean                           remove the build directory's artifacts
    l2 clean --cache                   empty L2's caches in the home folder (l2 run, l2 find, build
                                       scripts), but for what a program uses now
    l2 clean --leftovers               remove what killed programs of L2 left in the folder for
                                       temporary files, and their sockets; -n: only list it
    l2 version                         print the version
    l2 upgrade [--check] [--rollback]  a newer version from the git repository this installation
                                       came from, the one before kept (--help)
    l2 doctor [--json]                 checks this installation, the environment, the caches and
                                       what the tools left behind: what is wrong, how to mend it
    l2 help COMMAND                    more about a command (as l2 COMMAND --help)
    l2 help options [OPTION]           the compiler's options: those of build, run, check, db ...

The project is the nearest project.sl in the current directory or a parent:
an L2 file whose `flags` pragmas hold the build settings (`flags \"-o
build/app -O2\"`) and whose imports are the program.  l2s (selfhost/l2s,
an installed one, or one on the PATH) builds; `--compiler PATH` (or l2s)
before the command's other options chooses the compiler, as do L2_COMPILER and a
`# compiler: PATH` line in project.sl.  `--release`
builds with -O3.  Dependencies are `# dep NAME URL [REF]` lines in
project.sl (l2 add writes them, and `flags \"-I deps\"`); a build fetches
what deps/ lacks.  A file starting with `#!/usr/bin/env -S l2 run` runs as
a script."
end

global g_name           # the command given (a string)
global g_namen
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
    "/proc/self/exe" realpath ignore path_dir
    2dup "stdlib" path_join is_dir? not if path_dir end
    str_copy g_rootn! g_root!
end

# ---------------------------------------------------------------------------
#  The compiler
# ---------------------------------------------------------------------------

#installed [*, name | name_len] -> [*, addr, len | found]
# An installed program beside the tree (PREFIX/bin/NAME for the tree
# PREFIX/share/l2), else one in the PATH.
word installed
    let na nn in
        root path_dir path_dir "bin" path_join na nn path_join
        2dup is_file? if 1 ret end
        2drop na nn which
    end
end

#l2s-path [*] -> [*, addr | len]
# The tree's selfhost/l2s, or an install's l2s beside its stdlib (not the
# one of another version PREFIX/bin leads to), else one in the PATH.
word l2s-path
    "selfhost/l2s" root-path 2dup is_file? if ret end
    2drop "l2s" root-path 2dup is_file? if ret end
    2drop "l2s" installed if ret end
    2drop "selfhost/l2s" root-path
end

#named-compiler [*, name | name_len] -> [*, addr | len]
# l2s, or a path, as its program.
word named-compiler
    let na nn in
        na nn "l2s" streq if l2s-path ret end
        na nn "python" streq na nn "py" streq or na nn "main.py" streq or if
            "l2: the Python compiler is gone (use l2s)" fail
        end
        na nn
    end
end

#project-compiler [*, path | path_len] -> [*, addr, len | found]
# The `# compiler: NAME` line of a project file.
word project-compiler
    file_read not if 2drop 0 0 0 ret end
    lines
    let sl in
        0
        while dup sl strlist_len < do
            sl over strlist_get trim 2dup "# compiler:" starts_with? if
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
    begin
        2dup "project.sl" path_join 2dup is_file? if 2swap 2drop 1 ret end
        2drop
        2dup "/" streq if 2drop 0 0 0 ret end
        path_dir
    again
end

#sl-remove [*, sl | i] -> [* | sl]
# The list without its string i.
word sl-remove
    2 *
    let sl j in
        sl j da_remove drop j da_remove drop
    end
end

#take-flag [*, args, name | name_len] -> [* | found]
# Takes the argument from the list.
word take-flag
    let sl na nn in
        0
        while dup sl strlist_len < do
            sl over strlist_get na nn streq if sl swap sl-remove drop 1 ret end
            1 +
        end
        drop 0
    end
end

#take-option [*, args, name | name_len] -> [*, addr, len | found]
# Takes the option and its value from the list.
word take-option
    let sl na nn in
        0
        while dup 1 + sl strlist_len < do
            sl over strlist_get na nn streq if
                sl over 1 + strlist_get rot
                let i in
                    sl i sl-remove i sl-remove drop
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
# which it takes from the arguments: --compiler NAME (or --l2s),
# else L2_COMPILER, else the project's, else l2s; --release adds -O3.
word compiler-cmd
    let args in
        args "--release" take-flag
        args "--python" take-flag if "python" named-compiler 2drop end
        args "--l2s" take-flag if "l2s" str_copy else 0 0 end
        with release na nn in
            args "--compiler" take-option if nn swap ! na swap ! else 2drop end
            nn @ 0 == if
                "L2_COMPILER" getenv over 0 > and if nn swap ! na swap ! else 2drop end
            end
            nn @ 0 == if
                find-project if project-compiler if nn swap ! na swap ! else 2drop end else 2drop end
            end
            nn @ 0 == if "l2s" nn swap ! na swap ! end
            na @ nn @ named-compiler
            let pa pn in
                pa pn is_file? not if
                    "l2: " pa pn str_cat " does not exist (build it with ./build.sh)" str_cat fail
                end
                strlist_new pa pn strlist_push
                release @ if "-O3" strlist_push end
                g_compiler!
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
    let sl in
        sl 0 strlist_get cmd_new
        1
        while dup sl strlist_len < do
            swap sl 2 pick strlist_get cmd_arg swap
            1 +
        end
        drop
    end
end

#run-list [* | sl] -> [* | code]
# Runs the command (stdin, stdout and stderr the driver's): its exit code.
word run-list command dup cmd_run swap cmd_free end

#compiling [* | sl] -> [* | cmd]
# The compiler's command: what it says of its options names the driver's.
word compiling command "L2_COMMAND" g_name @ g_namen @ cmd_env end

#exec-list [* | sl] -> [*]
# Replaces the driver with the command.
word exec-list dup command exec-cmd end

#exec-cmd [*, sl | cmd] -> [*]
# The same, of a command made from the list.
word exec-cmd
    cmd_exec
    swap 0 strlist_get "l2: cannot run " 2swap str_cat ": " str_cat rot neg strerror str_cat fail
end

#append [*, sl | from] -> [* | sl]
# The strings of FROM added to the list.
word append strlist_extend end

#tool-source [*, name | name_len] -> [*, addr | len]
# The name its source has in tools/, without the .sl.
word tool-source 2dup "l2migrate" streq if 2drop "migrate" end end

#tool [*, name | name_len] -> [*, addr, len | ok]
# A tool written in L2 (tools/NAME.sl): installed in the tree (tools/NAME),
# else build/NAME, built by l2s when it is missing or older than its
# sources (tools/NAME.sl, libs/*.sl, the stdlib).
word tool
    let na nn in
        "tools/" na nn str_cat root-path
        2dup is_file? if 1 ret end
        2drop "tools/" na nn tool-source str_cat ".sl" str_cat root-path
        "build/" na nn str_cat root-path
        let sa sn ba bn in
            sa sn file_mtime
            "libs" root-path newest max "stdlib" root-path newest max
            # (its parts beside it: l2db_record.sl)
            "tools" root-path na nn tool-source "_" str_cat newest-of max
            ba bn is_file? if
                ba bn file_mtime <= if ba bn 1 ret end
            else
                drop
            end
            l2s-path
            let ca cn in
                ca cn is_file? not if
                    "l2: " na nn str_cat " needs l2s to be built (./build.sh builds it)" str_cat eputs 0 0 0 ret
                end
                ca cn cmd_new sa sn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg ba bn cmd_arg
                root cmd_cwd dup cmd_capture
                let cmd oa on ea en code in
                    cmd cmd_free
                    code 0 != if oa on ewrite_buf ea en ewrite_buf 0 0 0 ret end
                end
                ba bn 1
            end
        end
    end
end

#newest [*, dir | dir_len] -> [* | seconds]
# The newest modification time of the .sl files in the directory.
word newest "" newest-of end

#newest-of [*, dir, dir_len, start | start_len] -> [* | seconds]
# Of those whose names start so.
word newest-of
    let da dn pa pn in
        da dn listdir
        dup 0 < if drop 0 ret end
        0
        with dl t in
            0
            while dup dl @ dl_len < do
                dl @ over dl_name 2dup ".sl" ends_with? dl @ 4 pick dl_name pa pn starts_with? and if
                    da dn 2swap path_join file_mtime t @ max t swap !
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
    cache_home "l2/run" path_join
end

#split-file [* | args] -> [* | index]
# The index of the file (the first argument ending in .sl, not an
# option), or -1.
word split-file
    let sl in
        0
        while dup sl strlist_len < do
            sl over strlist_get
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

#options-known [* | args] -> [*]
# The driver ends when the compiler has not one of the options: it says so.
# (It reads them in order and stops at the first it has not: after them come
# two of those, the first of which may be the value of the last option.)
word options-known
    let args in
        args strlist_len 0 == if ret end
        g_compiler @ da_clone args append "--no-such-option" strlist_push "--no-such-option" strlist_push compiling cmd_capture
        let oa on ea en code in
            code 2 == ea en "unknown option" contains? and ea en "--no-such-option" contains? not and if
                ea en ewrite_buf 2 exit
            end
        end
    end
end

#source-or-project [* | args] -> [*]
# The file to compile (the project file when the arguments name none),
# the options, what follows the file, and the directory to compile in.
word source-or-project
    let sl in
        sl split-file
        strlist_new g_opts! strlist_new g_rest! 0 g_cwd!
        let at in
            at 0 < if
                find-project not if
                    2drop sl options-known
                    "l2 " g_name @ g_namen @ str_cat
                    2dup ": no FILE given and no project.sl in this directory or a parent (" str_cat 2swap str_cat
                    " --help tells more, l2 new NAME makes a project)" str_cat fail
                end
                let pa pn in
                    pa pn g_filen! g_file!
                    pa pn path_dir str_copy g_cwdn! g_cwd!
                    pa pn auto-deps
                end
                g_opts @ sl append g_opts!
                ret
            end
            sl at strlist_get str_copy g_filen! g_file!
            0
            while dup sl strlist_len < do
                dup at < if
                    g_opts @ sl 2 pick strlist_get strlist_push g_opts!
                else
                    dup at > if g_rest @ sl 2 pick strlist_get strlist_push g_rest! end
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
    let out in
        out sha256_hex drop 16 str_copy
        out 65 free
    end
end

global g_held           # the folder of it that is held (a string), and its descriptor
global g_heldn
global g_held_fd

#hold-cache [* | dir:str] -> [*]
# The program's folder made and held until this process ends (or runs the
# program in its place); now and then the cache is cleaned.
word hold-cache
    let d:str in
        d cache_use let fd in
            # (l2 watch comes here each time)
            g_heldn @ if g_held_fd @ syscall.close drop end
            fd 0 >= if d g_heldn! g_held! fd g_held_fd! else 0 g_heldn! end
        end
        cache_clean_sometimes
    end
end

#build-for-run [* | extra] -> [*, addr, len | ok]
# Compiles the file (with the extra options first): a project's output
# where its flags say, a single file into the user's cache, not next to
# it.  The executable's path.
word build-for-run
    let extra in
        g_compiler @ da_clone g_file @ g_filen @ strlist_push extra append g_opts @ append
        with sl in
            g_cwd @ 0 == g_opts @ "-o" strlist_contains? not and if
                g_file @ g_filen @ path_abs
                let ra rn in
                    cache-dir ra rn hex16 path_join
                    let da dn in
                        da dn hold-cache
                        sl @ "-o" strlist_push da dn ra rn path_base path_stem path_join strlist_push
                        "--temp-dir" strlist_push da dn "build" path_join strlist_push sl swap !
                    end
                end
            end
            sl @ compiling g_cwd @ if g_cwd @ g_cwdn @ cmd_cwd end
            dup cmd_capture
            let cmd oa on ea en code in
                cmd cmd_free
                ea en ewrite_buf
                0 0
                with ba bn in
                    oa on lines
                    let ls in
                        0
                        while dup ls strlist_len < do
                            ls over strlist_get
                            let la ln in
                                la ln "[info] built " starts_with? if
                                    la 13 + ln 13 - trim bn swap ! ba swap !
                                else
                                    la ln "[info] " starts_with? la ln " is up to date" ends_with? and if
                                        la 7 + ln 7 - 14 - trim bn swap ! ba swap !
                                    else
                                        la ln "[info] " starts_with? not if la ln puts end
                                    end
                                end
                            end
                            1 +
                        end
                        drop
                    end
                    code 0 != bn @ 0 == or if
                        code 0 == if oa on write_buf end
                        0 0 0 ret
                    end
                    g_cwd @ if g_cwd @ g_cwdn @ else getcwd end ba @ bn @ path_from 1
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Packages: dependencies on git repositories
# ---------------------------------------------------------------------------
#
# project.sl names them with lines `# dep NAME URL [REF]`; each is cloned
# into the project's deps/NAME (one flat directory, a dependency's own
# dependencies there too), which `flags "-I deps"` puts on the import path:
# `import NAME/file.sl`.  l2.lock, beside project.sl, holds the commit of
# each (NAME URL COMMIT lines): `l2 deps` checks them out, `l2 update`
# moves them to their REF's newest commit (a branch or a tag; the default
# branch without one).  Building a project fetches what deps/ lacks.

#dep-lines [*, path | path_len] -> [* | sl]
# The `# dep NAME URL [REF]` lines of a project file: three strings each
# (NAME, URL, REF; REF "" for none), copies; none when the file cannot be
# read.
word dep-lines
    strlist_new
    with pa pn deps in
        pa @ pn @ file_read not if 2drop deps @ ret end
        let ta tn in
            ta tn lines
            let ls in
                ls strlist_len upto
                    ls swap strlist_get trim
                    2dup "# dep " starts_with? if
                        6 - swap 6 + swap split_ws
                        let f in
                            f strlist_len 2 < f strlist_len 3 > or if
                                "l2: " pa @ pn @ str_cat ": a dependency's line is `# dep NAME URL [REF]`" str_cat fail
                            end
                            deps @ f 0 strlist_get str_copy strlist_push
                            f 1 strlist_get str_copy strlist_push
                            f strlist_len 3 == if f 2 strlist_get str_copy else "" str_copy end strlist_push
                            deps swap !
                            f strlist_free
                        end
                    else
                        2drop
                    end
                end
                ls strlist_free
            end
            ta tn str_free
        end
        deps @
    end
end

#lock-lines [*, path | path_len] -> [* | sl]
# l2.lock's entries: three strings each (NAME, URL, COMMIT); none when
# there is no lock file.
word lock-lines
    strlist_new
    with pa pn locks in
        pa @ pn @ file_read not if 2drop locks @ ret end
        let ta tn in
            ta tn lines
            let ls in
                ls strlist_len upto
                    ls swap strlist_get trim
                    2dup "#" starts_with? over 0 == or if
                        2drop
                    else
                        split_ws
                        let f in
                            f strlist_len 3 == if
                                locks @ f 0 strlist_get str_copy strlist_push
                                f 1 strlist_get str_copy strlist_push f 2 strlist_get str_copy strlist_push
                                locks swap !
                            end
                            f strlist_free
                        end
                    end
                end
                ls strlist_free
            end
            ta tn str_free
        end
        locks @
    end
end

#triple-find [*, sl, name | name_len] -> [* | i]
# The entry (of three strings) whose first is the name: its first
# string's index, or -1.
word triple-find
    let sl na nn in
        sl strlist_len 3 / upto
            3 *
            let i in
                sl i strlist_get na nn streq if i ret end
            end
        end
        -1
    end
end

#git [* | sl] -> [*, out, out_len | code]
# git with the arguments (the list, freed): its stdout trimmed (a new
# string) and its exit code; its stderr shown when it fails.
word git
    let sl in
        "git" cmd_new
        sl strlist_len upto sl swap strlist_get cmd_arg end
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free
            code 0 != if ea en ewrite_buf end
            ea en str_free sl strlist_free
            oa on trim str_copy oa on str_free code
        end
    end
end

#git-in [*, dir | dir_len] -> [* | sl]
# git's arguments for a command in DIR (-C DIR), to add to.
word git-in let da dn in strlist_new "-C" strlist_push da dn strlist_push end end

#rev-commit [*, dir, dir_len, rev | rev_len] -> [*, addr, len | ok]
# The commit REV names in the clone DIR (a new string).
word rev-commit
    let da dn ra rn in
        da dn git-in "rev-parse" strlist_push "--verify" strlist_push "--quiet" strlist_push
        ra rn "^{commit}" str_cat strlist_push
        # (rev-parse says nothing on stderr with --quiet)
        git
        0 == over 0 > and
    end
end

#ref-commit [*, dir, dir_len, ref | ref_len] -> [*, addr, len | ok]
# The commit a dependency's REF names: origin's branch of that name, else
# the tag or commit; the default branch (origin/HEAD) for "".
word ref-commit
    let da dn ra rn in
        rn 0 == if da dn "origin/HEAD" rev-commit ret end
        da dn "origin/" ra rn str_cat rev-commit if 1 ret end
        2drop
        da dn ra rn rev-commit
    end
end

#short [*, addr | len] -> [*, addr | len]
# A commit's first 12 digits.
word short 12 min end

#sync-dep [*, dir, dir_len, name, name_len, url, url_len, ref, ref_len, locked, locked_len | update] -> [*, addr | len]
# A dependency cloned when it is missing and checked out at its commit:
# the locked one (when its URL is the lock's), or REF's newest (update
# fetches first).  The commit (a new string).
word sync-dep
    let da dn na nn ua un ra rn la ln upd in
        da dn "deps" path_join na nn path_join 0
        with pa pn fresh in
            pa @ pn @ exists? not if
                fresh 1 !
                da dn "deps" path_join mkdir_p drop
                "l2: fetching " na nn str_cat " from " str_cat ua un str_cat eputs
                strlist_new "clone" strlist_push "--quiet" strlist_push ua un strlist_push pa @ pn @ strlist_push
                git nip nip 0 != if "l2: cannot clone " ua un str_cat fail end
            end
            upd if
                pa @ pn @ git-in "fetch" strlist_push "--quiet" strlist_push "--tags" strlist_push "origin" strlist_push
                git nip nip 0 != if "l2: cannot fetch " na nn str_cat fail end
            end
            ln upd not and if la ln str_copy 1 else pa @ pn @ ra rn ref-commit end
            not if
                # (a clone made for a REF it lacks goes again)
                2drop fresh @ if pa @ pn @ rm_tree ignore end
                "l2: " na nn str_cat ": no " str_cat
                rn if "'" ra rn str_cat "'" str_cat else "default branch" str_copy end str_cat
                " in " str_cat ua un str_cat fail
            end
            let ca cn in
                pa @ pn @ "HEAD" rev-commit drop
                let ha hn in
                    ha hn ca cn streq not if
                        pa @ pn @ git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push
                        ca cn strlist_push git nip nip
                        dup 0 != if
                            # (a commit the clone does not have yet)
                            drop
                            pa @ pn @ git-in "fetch" strlist_push "--quiet" strlist_push "--tags" strlist_push "origin" strlist_push git 2drop drop
                            pa @ pn @ git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push
                            ca cn strlist_push git nip nip
                        end
                        0 != if "l2: " na nn str_cat ": cannot check out " str_cat ca cn str_cat fail end
                        "l2: " na nn str_cat " at " str_cat ca cn short str_cat eputs
                    end
                    ha hn str_free
                end
                ca cn
            end
        end
    end
end

#write-lock [*, dir, dir_len | entries] -> [*]
# l2.lock written: the entries (three strings each).
word write-lock
    let da dn sl in
        256 strbuf_new "# l2.lock: the commit of each dependency (l2 deps checks them out, l2 update moves them)\n" strbuf_append
        sl strlist_len 3 / upto
            3 *
            let i in
                sl i strlist_get strbuf_append 32 strbuf_append_char
                sl i 1 + strlist_get strbuf_append 32 strbuf_append_char
                sl i 2 + strlist_get strbuf_append 10 strbuf_append_char
            end
        end
        let sb in
            da dn "l2.lock" path_join sb strbuf_str file_write 0 < if "l2: cannot write l2.lock" fail end
            sb strbuf_free
        end
    end
end

#sync-deps [*, project, project_len, update | names] -> [* | n]
# Every dependency of the project (and theirs) present at its commit,
# l2.lock written: how many there are.  update moves the ones NAMES has
# (all of them when it is empty) to their REF's newest commit.
word sync-deps
    let pa pn upd names in
        pa pn path_dir
        let da dn in
            pa pn dep-lines da dn "l2.lock" path_join lock-lines strlist_new 0
            with deps locks out i in
                while i @ deps @ strlist_len < do
                    deps @ i @ strlist_get deps @ i @ 1 + strlist_get deps @ i @ 2 + strlist_get
                    let na nn ua un ra rn in
                        out @ na nn triple-find
                        dup 0 >= if
                            out @ swap 1 + strlist_get ua un streq not if
                                "l2: two URLs for the dependency " na nn str_cat fail
                            end
                        else
                            drop
                            locks @ na nn triple-find
                            dup 0 >= if
                                dup locks @ swap 1 + strlist_get ua un streq if
                                    locks @ swap 2 + strlist_get
                                else
                                    drop 0 0
                                end
                            else
                                drop 0 0
                            end
                            upd names strlist_len 0 == names na nn strlist_contains? or and
                            let la ln u in
                                da dn na nn ua un ra rn la ln u sync-dep
                                let ca cn in
                                    out @ na nn strlist_push ua un strlist_push ca cn strlist_push out swap !
                                end
                            end
                            # (its own dependencies, after the project's)
                            da dn "deps" path_join na nn path_join "project.sl" path_join dep-lines
                            let sub in deps @ sub strlist_extend deps swap ! sub strlist_free end
                        end
                    end
                    i i @ 3 + !
                end
                out @ strlist_len 0 > locks @ strlist_len 0 > or if da dn out @ write-lock end
                out @ strlist_len 3 /
            end
        end
    end
end

#project-or-fail [*] -> [*, addr | len]
# The project file, or the driver ends: there is none.
word project-or-fail
    find-project not if 2drop "l2: no project.sl in this directory or a parent (l2 new NAME makes one)" fail end
end

#auto-deps [*, project | project_len] -> [*]
# The project's dependencies fetched when deps/ lacks one.
word auto-deps
    let pa pn in
        pa pn dep-lines
        let deps in
            0
            deps strlist_len 3 / upto
                3 * deps swap strlist_get
                pa pn path_dir "deps" path_join 2swap path_join exists? not if drop 1 end
            end
            if pa pn 0 strlist_new sync-deps drop end
            deps strlist_free
        end
    end
end

#cmd-deps [* | args] -> [* | code]
# l2 deps: the dependencies checked out at l2.lock's commits; each listed.
word cmd-deps
    strlist_len if "usage: l2 deps" fail end
    project-or-fail 2dup 0 strlist_new sync-deps drop
    path_dir "l2.lock" path_join lock-lines
    let locks in
        locks strlist_len 3 / upto
            3 *
            let i in
                locks i strlist_get write_buf "  " write_buf
                locks i 2 + strlist_get short write_buf "  " write_buf
                locks i 1 + strlist_get puts
            end
        end
    end
    0
end command "deps"

#cmd-update [* | args] -> [* | code]
# l2 update [NAME...]: the dependencies (those named) at their REF's newest
# commit.
word cmd-update
    project-or-fail rot
    let pa pn names in
        pa pn dep-lines
        let deps in
            names strlist_len upto
                names swap strlist_get
                let na nn in
                    deps na nn triple-find 0 < if "l2: no dependency named " na nn str_cat fail end
                end
            end
        end
        pa pn 1 names sync-deps drop
    end
    0
end command "update"

#url-name [*, url | url_len] -> [*, addr | len]
# A dependency's default name: its URL's last part without ".git".
word url-name
    path_base
    2dup ".git" ends_with? if 4 - end
end

#cmd-add [* | args] -> [* | code]
# l2 add URL [NAME] [--ref REF]: a dependency added to project.sl (and
# `flags "-I deps"`, and deps/ to .gitignore), then fetched.
word cmd-add
    dup "--ref" take-option not if 2drop "" end
    let args ra rn in
        args strlist_len 1 < args strlist_len 2 > or if "usage: l2 add URL [NAME] [--ref REF]" fail end
        args 0 strlist_get
        args strlist_len 2 == if args 1 strlist_get else 2dup url-name end
        let ua un na nn in
            nn 0 == na nn "/" index_of 0 >= or if "l2 add: no name for the dependency (l2 add URL NAME)" fail end
            project-or-fail
            let pa pn in
                pa pn dep-lines na nn triple-find 0 >= if
                    "l2 add: " na nn str_cat " is a dependency already" str_cat fail
                end
                # (cloned first: a URL or REF that does not work changes nothing)
                pa pn path_dir na nn ua un ra rn 0 0 0 sync-dep str_free
                pa pn file_read ignore
                let ta tn in
                    # (the include path set before the first import: a flags
                    # pragma counts from where it is)
                    ta tn "-I deps" contains? not
                    ta tn lines tn 64 + strbuf_new
                    with need ls sb in
                        ls @ strlist_len upto
                            ls @ swap strlist_get
                            2dup trim "import " starts_with? need @ and if
                                sb @ "flags \"-I deps\"\n" strbuf_append drop need 0 !
                            end
                            sb @ -rot strbuf_append 10 strbuf_append_char drop
                        end
                        need @ if sb @ "flags \"-I deps\"\n" strbuf_append drop end
                        sb @ "# dep " strbuf_append na nn strbuf_append 32 strbuf_append_char ua un strbuf_append
                        rn if 32 strbuf_append_char ra rn strbuf_append end
                        10 strbuf_append_char
                        pa pn rot strbuf_str file_write 0 < if "l2 add: cannot write " pa pn str_cat fail end
                        sb @ strbuf_free ls @ strlist_free
                    end
                    ta tn str_free
                end
                # (deps/ not in the repository: l2.lock names what to fetch)
                pa pn path_dir ".gitignore" path_join
                let ga gn in
                    ga gn file_read if
                        2dup "deps/" contains? not if
                            dup if 2dup + 1 - u8@ 10 != if ga gn "\n" file_append drop end end
                            ga gn "deps/\n" file_append drop
                        end
                        str_free
                    else
                        2drop ga gn "deps/\n" file_write ignore
                    end
                end
                pa pn 0 strlist_new sync-deps drop
                "added " na nn str_cat ": import " str_cat na nn str_cat "/FILE.sl" str_cat puts
            end
        end
    end
    0
end command "add"

#cmd-remove [* | args] -> [* | code]
# l2 remove NAME: the dependency's line gone, and its lock entry and
# deps/NAME unless another dependency needs it (and what only it needed).
word cmd-remove
    dup strlist_len 1 != if "usage: l2 remove NAME" fail end
    0 strlist_get
    project-or-fail
    let na nn pa pn in
        pa pn dep-lines na nn triple-find 0 < if "l2 remove: no dependency named " na nn str_cat fail end
        pa pn file_read ignore
        let ta tn in
            ta tn lines tn strbuf_new
            let ls sb in
                ls strlist_len upto
                    ls swap strlist_get
                    2dup trim 2dup "# dep " starts_with? if
                        6 - swap 6 + swap split_ws
                        dup 0 strlist_get na nn streq swap strlist_free
                    else
                        2drop 0
                    end
                    if 2drop else sb -rot strbuf_append 10 strbuf_append_char drop end
                end
                pa pn sb strbuf_str file_write 0 < if "l2 remove: cannot write " pa pn str_cat fail end
                sb strbuf_free ls strlist_free
            end
            ta tn str_free
        end
        # (the lock written again with what is still needed: NAME stays when
        # another dependency needs it; deps/ keeps only what the lock names)
        pa pn 0 strlist_new sync-deps drop
        pa pn path_dir
        let da dn in
            da dn "l2.lock" path_join lock-lines da dn "deps" path_join
            let locks ea en in
                ea en listdir
                with dl in
                    dl @ 0 < if dl 0 ! end
                    dl @ if dl @ dl_len else 0 end upto
                        dl @ swap dl_name
                        2dup locks -rot triple-find 0 < if ea en 2swap path_join rm_tree ignore else 2drop end
                    end
                    dl @ if dl @ dl_free end
                end
            end
        end
        "removed " na nn str_cat puts
    end
    0
end command "remove"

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
end command "run"

#cmd-debug [* | args] -> [* | code]
# Builds with source line info and no optimization, and runs gdb on it.
word cmd-debug
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--debug" strlist_push "-O0" strlist_push build-for-run not if 2drop 1 ret end
    "gdb" which not if 2drop 2drop "l2 debug: gdb is not installed" fail end
    let ea en ga gn in
        strlist_new ga gn strlist_push "-q" strlist_push "-ex" strlist_push "set debuginfod enabled off" strlist_push
        "--args" strlist_push
        ea en strlist_push g_rest @ append exec-list 1
    end
end command "debug"

#first-ct? [* | args] -> [* | found]
# Takes a --ct that is the first argument.
word first-ct?
    let args in
        args strlist_len if args 0 strlist_get "--ct" streq else 0 end
        dup if args 0 sl-remove drop end
    end
end

#cmd-db [* | args] -> [* | code]
# Builds with source line info and no optimization, and runs l2db on it; or
# l2db on a program that runs (--attach PID), on one that crashed (--core FILE), or on the compile of the file
# (--ct first).
word cmd-db
    "" let args ca cn in
    args first-ct?
    let ct in
        args strlist_len 1 > ct not and if args 0 strlist_get "--order" streq else 0 end if args db-order ret end
        # (--control IN,OUT first: l2db's, for an editor)
        args strlist_len 1 > if args 0 strlist_get "--control" streq if
            args 1 strlist_get cn! ca! args 0 sl-remove 0 sl-remove args!
        end end
        args first-ct? ct or if args ca cn db-ct ret end
    end
    # (the debug adapter; and what it builds with: only the program's path is said)
    args strlist_len if args 0 strlist_get "--dap" streq else 0 end if
        "l2db" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push "--dap" strlist_push "/proc/self/exe" realpath ignore strlist_push exec-list 1 ret
    end
    args strlist_len if args 0 strlist_get "--build" streq else 0 end
    let only in
        only if args 0 sl-remove args! end
    args strlist_len only not and if args 0 strlist_get 2dup "--attach" streq -rot "--core" streq or if
        "l2db" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push
        cn if "--control" strlist_push ca cn strlist_push end
        args append exec-list 1 ret
    end end
    args
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--debug" strlist_push "-O0" strlist_push build-for-run not if 2drop 1 ret end
    only if "[l2 db] built " write_buf puts 0 ret end
    "l2db" tool not if 2drop 2drop 1 ret end
    let ea en da dn in
        strlist_new da dn strlist_push
        cn if "--control" strlist_push ca cn strlist_push end
        ea en strlist_push g_rest @ append exec-list 1
    end
    end
    end
end command "db"

#db-order [* | args] -> [* | code]
# l2 db --order SEED:N: the program run in one order of its threads after the other,
# in a build where they change at each load and store (l2db --order); of a run that
# went wrong --check-threads then says what nothing orders.
word db-order
    dup 1 strlist_get let args oa on in
        args 0 sl-remove drop args 0 sl-remove drop
        args compiler-cmd args source-or-project drop-dashes
        strlist_new "--debug" strlist_push "-O0" strlist_push "--check-threads=order" strlist_push build-for-run not if 2drop 2 ret end
        "l2db" tool not if 2drop 2drop 2 ret end
        let ea en da dn in
            strlist_new da dn strlist_push "--order" strlist_push oa on strlist_push ea en strlist_push g_rest @ append run-list
        end
        let code in
            code 1 == if order-races end
            code 3 == if 1 else code end
        end
    end
end

#order-races [*] -> [*]
# What --check-threads says of the program: it needs no bad luck, so one run tells it.
word order-races
    strlist_new "--debug" strlist_push "-O0" strlist_push "--check-threads" strlist_push build-for-run not if 2drop ret end
    program command 30000 cmd_timeout dup cmd_capture
    let cmd oa on ea en code in
        cmd cmd_free
        ea en lines
        let ls in
            0 0
            let shown some in
                ls strlist_len for i in
                    ls i strlist_get
                    let a n in
                        a n "threadcheck: data race" starts_with? if 1 shown! 1 some! elif a n "  " starts_with? not if 0 shown! end
                        shown if a n puts end
                    end
                end
                some not if "(--check-threads finds no load or store that nothing orders: it is what the threads do one after the other)" puts end
            end
        end
    end
end

#db-ct [*, args, control | control_len] -> [* | code]
# l2 db --ct: the compiler run under l2db, for the file's compile-time code.
word db-ct
    let args ca cn in
        args compiler-cmd args source-or-project
        "l2db" tool not if 2drop 1 ret end
        let da dn in
            strlist_new da dn strlist_push "--ct" strlist_push
            cn if "--control" strlist_push ca cn strlist_push end
            g_compiler @ append g_opts @ append g_rest @ append g_file @ g_filen @ strlist_push
        end
        g_cwd @ if g_cwd @ g_cwdn @ chdir ignore end
        dup compiling exec-cmd 1
    end
end

#trace-words [* | args] -> [*, words | words_len]
# The words l2 trace is asked for, with a comma between.
word trace-words
    64 strbuf_new 0
    let args sb skip in
        args strlist_len for i in
            args i strlist_get let a n in
                skip if 0 skip!
                elif a n "-" starts_with? n 1 > and if
                    "--if --first -o --attach" a n one-of? skip!
                else
                    sb strbuf_len if sb "," strbuf_append sb! end
                    sb a n strbuf_append sb!
                end
            end
        end
        sb strbuf_detach
    end
end

#elf-file? [*, path | path_len] -> [* | flag]
# A program built already.
word elf-file?
    2dup is_file? not if 2drop 0 ret end
    file_read if 2dup 4 < if drop 0 else u32@ 0x464c457f == end -rot str_free else 2drop 0 end
end

#trace-file [* | args] -> [*, args | rest]
# Without a --: a last word that is a program's name (it ends in .sl, or is the
# path of a built one) is the program.
word trace-file
    strlist_new let args rest in
        args "--attach" strlist_contains? if args rest ret end
        args strlist_len for i in
            args i strlist_get let a n in
                a n ".sl" ends_with? a n "/" contains? if a n elf-file? or end not if continue end
                i 0 > if args i 1 - strlist_get "--if --first -o" 2swap one-of? if continue end end
                i args strlist_len 1 - != if
                    "l2 trace: write -- before " a n str_cat ": what follows it is the program and its arguments" str_cat eputs 2 exit
                end
                rest a n strlist_push rest! args i sl-remove args!
            end
        end
        args rest
    end
end

#cmd-trace [* | args] -> [* | code]
# The words before the --, the program after it: built with source line info and
# those words kept whole (-p trace=...), and run by l2db --trace.
word cmd-trace
    strlist_new strlist_new 0
    let args mine rest after in
        args strlist_len for i in
            args i strlist_get let a n in
                after if rest a n strlist_push rest!
                elif a n "--" streq if 1 after!
                else mine a n strlist_push mine! end
            end
        end
        rest strlist_len 0 == if mine trace-file rest! mine! end
        "l2db" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push "--trace" strlist_push mine append
        let cmd in
            mine trace-words let wa wn in
                # (help, a program that runs, a mistake: l2db's own)
                wn 0 == mine "--help" strlist_contains? or mine "-h" strlist_contains? or mine "--attach" strlist_contains? or if cmd exec-list 1 ret end
                rest strlist_len if rest 0 strlist_get elf-file? else 0 end if cmd "--" strlist_push rest append exec-list 1 ret end
                rest dup compiler-cmd source-or-project drop-dashes
                strlist_new
                # (an -O given: the optimized program)
                g_opts @ "-O1" strlist_contains? g_opts @ "-O2" strlist_contains? or g_opts @ "-O3" strlist_contains? or not if
                    "--debug" strlist_push "-O0" strlist_push
                end
                "-p" strlist_push "trace=" wa wn str_cat strlist_push
                build-for-run not if 2drop 1 ret end
                let ea en in cmd "--" strlist_push ea en strlist_push g_rest @ append exec-list 1 end
            end
        end
    end
end command "trace"

#cmd-cov [* | args] -> [* | code]
# Builds with --coverage, runs the program (it writes l2cov.out here), and
# prints the coverage of its own files.
word cmd-cov
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--coverage" strlist_push build-for-run not if 2drop 1 ret end
    let ea en in
        ea en program run-list
        dup 0 != if int>str "l2 cov: the program exited with " 2swap str_cat puts else drop end
        "l2cov" tool not if 2drop 1 ret end
        # (L2_ROOT: the stdlib the report leaves out is this tree's)
        cmd_new ea en cmd_arg "l2cov.out" cmd_arg "L2_ROOT" root cmd_env dup cmd_run swap cmd_free
    end
end command "cov"

#prof-heap [* | args] -> [* | code]
# l2 prof --heap: the program built with --heap-profile and run (it writes
# l2heap.out here), and what it allocated; or a look at a running one.  The
# report's options are l2prof's.
word prof-heap
    let args in
        "l2prof" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push
        args "--attach" strlist_contains? if args append run-list ret end
        "--heap" strlist_push strlist_new
        let report rest in
            0
            let i in
                # (the options before the file)
                while i args strlist_len < do
                    args i strlist_get
                    let a n in
                        a n "--top" streq a n "--by" streq or a n "--at" streq or if
                            report a n strlist_push report!
                            i 1 + i!
                            i args strlist_len < if report args i strlist_get strlist_push report! end
                        elif a n "--leaks" streq a n "--paths" streq or if report a n strlist_push report!
                        elif a n "--heap" streq if
                        else
                            rest a n strlist_push rest!
                            a n "-" starts_with? not if
                                i 1 + i!
                                while i args strlist_len < do rest args i strlist_get strlist_push rest! i 1 + i! end
                            end
                        end
                    end
                    i 1 + i!
                end
            end
            rest compiler-cmd rest source-or-project drop-dashes
            strlist_new "--heap-profile" strlist_push build-for-run not if 2drop 1 ret end
            let ea en in
                ea en program run-list
                dup 0 != if int>str "l2 prof: the program exited with " 2swap str_cat puts else drop end
                report ea en strlist_push "l2heap.out" strlist_push run-list
            end
        end
    end
end

#cmd-prof [* | args] -> [* | code]
# Builds with --profile, runs the program (it writes l2prof.out here),
# and prints the profile.
word cmd-prof
    dup "--heap" strlist_contains? if prof-heap ret end
    dup compiler-cmd source-or-project drop-dashes
    strlist_new "--profile" strlist_push build-for-run not if 2drop 1 ret end
    let ea en in
        ea en program run-list
        dup 0 != if int>str "l2 prof: the program exited with " 2swap str_cat puts else drop end
        "l2prof" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push ea en strlist_push "l2prof.out" strlist_push run-list
    end
end command "prof"

#cmd-compile [*, args | extra] -> [* | code]
# The compiler on the file (or the project), the extra options first.
word cmd-compile
    let args extra in
        args compiler-cmd args source-or-project
        g_compiler @ da_clone g_file @ g_filen @ strlist_push extra append g_opts @ append g_rest @ append
        compiling g_cwd @ if g_cwd @ g_cwdn @ cmd_cwd end
        dup cmd_run swap cmd_free
    end
end

#build-script-at [*, addr | len] -> [*, addr, len | found]
# The build script a path names: DIR/build.sl for a directory that has
# one, the path itself for a file named build.sl (a new string).
word build-script-at
    let a n in
        a n is_dir? if
            a n "build.sl" path_join 2dup is_file? if 1 ret end
            str_free "l2 build: " a n str_cat " has no build.sl" str_cat fail
        end
        a n path_base "build.sl" streq a n is_file? and if a n str_copy 1 ret end
        0 0 0
    end
end

#build-script [* | args] -> [*, addr, len, index | found]
# The build script `l2 build` runs: the one the first argument before --
# that is not an option (nor an option's value) names, else ./build.sl
# when there is no such argument; its index in the arguments (-1 for
# ./build.sl).
word build-script
    let sl in
        0
        while dup sl strlist_len < do
            sl over strlist_get
            let a n in
                a n "--" streq if break end
                a n "--compiler" streq a n "-o" streq or if 1 + else
                    a n "-" starts_with? not if
                        a n build-script-at if rot 1 ret end
                        2drop drop 0 0 0 0 ret
                    end
                end
            end
            1 +
        end
        drop
        "build.sl" is_file? if "build.sl" path_abs -1 1 ret end
        0 0 0 0
    end
end

#cmd-build-script [*, args, script, script_len | index] -> [* | code]
# The compiler's --build of the script, with the options before -- and the
# arguments after it: compiled into the user's cache and run in its
# directory.
word cmd-build-script
    let args sa sn at in
        at 0 >= if args at sl-remove drop end
        args compiler-cmd
        g_compiler @ "--build" strlist_push sa sn strlist_push args append compiling
        dup cmd_exec
        swap cmd_free
        "l2: cannot run " g_compiler @ 0 strlist_get str_cat ": " str_cat
        rot neg strerror str_cat fail
    end
end

#cmd-build [* | args] -> [* | code]
# l2 build: a build script when the arguments name one (or ./build.sl is
# there and they name no file), else the compiler on the file or the
# project.
word cmd-build
    let args in
        args build-script if let sa sn at in args sa sn at cmd-build-script end ret end
        2drop drop
        args strlist_new cmd-compile
    end
end command "build"

#cmd-fuzz [* | args] -> [* | code]
# The fuzzer (tools/l2fuzz.sl), with the compiler this driver would take.
word cmd-fuzz
    let args in
        args compiler-cmd
        g_compiler @ 0 strlist_get path_abs let ca cn in
            args "--compiler" strlist_push ca cn strlist_push
            g_compiler @ strlist_len 1 > if "-O3" strlist_push end
            "l2fuzz" cmd-tool
        end
    end
end command "fuzz"

#cmd-extract [* | args:ptr] -> [* | code]
# Code made a word (tools/l2extract.sl), with the compiler this driver would
# take and this driver, whose `fuzz` it uses.
word cmd-extract
    let args in
        args strlist_len 0 == if args "--help" strlist_push args! end
        args compiler-cmd
        g_compiler @ 0 strlist_get path_abs let ca cn in
            strlist_new "--compiler" strlist_push ca cn strlist_push "--l2" strlist_push "/proc/self/exe" realpath ignore strlist_push
            args append "l2extract" cmd-tool
        end
    end
end command "extract"

#words [*, addr | len] -> [* | sl]
# The text's words (split at spaces), a new list.
word words split_ws end

#laws? [* | file:str] -> [* | flag]
# Whether a file has a law (law.sl) of its own.
word laws?
    file_read not if 2drop 0 ret end
    let a n in
        a n "law " starts_with? a n "trusted-law " starts_with? or a n "\nlaw " contains? or a n "\ntrusted-law " contains? or
        a n str_free
    end
end

global g_laws_found

#laws-below [* | dir:str] -> [*]
# g_laws_found is 1 when a source file in the directory has a law.
word laws-below
    let da dn in
        da dn listdir let dl in
            dl 0 < if ret end
            dl dl_len for i in
                g_laws_found @ if break end
                dl i dl_name let a n in
                    a n "." starts_with? a n "build" streq or if continue end
                    da dn a n path_join let pa pn in
                        a n ".sl" ends_with? if pa pn laws? if 1 g_laws_found! end
                        elif pa pn is_dir? if pa pn laws-below end
                        pa pn str_free
                    end
                end
            end
            dl dl_free
        end
    end
end

#test-laws [* | file:str] -> [* | failed]
# Tests the laws of a program: `l2 fuzz --laws`, for a short time.
word test-laws
    let pa pn in
        strlist_new "--laws" strlist_push pa pn strlist_push "--time" strlist_push "1" strlist_push "--runs" strlist_push "3000" strlist_push
        "--compiler" strlist_push g_compiler @ 0 strlist_get path_abs strlist_push
        "l2fuzz" cmd-tool 0 !=
    end
end

#cmd-test [* | args:ptr] -> [* | code]
# Builds and runs each test (tests/*.sl of the project, or the paths
# given): its output must be NAME.expected's, else it must exit with 0.
# The laws of the project, and those of a test file, are tested too.
# In the L2 repository itself (no arguments, no project), its own suite
# (./build.sh test's).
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
            # (without paths: the project's tests, and its laws)
            "" let ra rn in
                args @ strlist_len 0 == if
                    find-project if 2dup rn! ra! path_dir "tests" path_join else 2drop "tests" str_copy end
                    args @ -rot strlist_push args swap !
                    rn if ra rn path_dir laws-below end
                end
                args @ strlist_len for i in
                    args @ i strlist_get
                    2dup is_dir? if
                        files @ -rot test-files files swap !
                    else
                        files @ -rot str_copy strlist_push files swap !
                    end
                end
                files @ strlist_len g_laws_found @ + 0 == if "l2 test: no tests found" puts 1 ret end
                files @ strlist_len 0 let all failed in
                    files @ strlist_len for i in
                        files @ i strlist_get let fa fn in
                            failed fa fn run-test + failed!
                            fa fn laws? if all 1 + all! failed fa fn test-laws + failed! end
                        end
                    end
                    g_laws_found @ if all 1 + all! failed ra rn test-laws + failed! end
                    all failed - int>str " passed, " str_cat failed int>str str_cat " failed" str_cat puts
                    failed 0 != if 1 else 0 end
                end
            end
        end
    end
end command "test"

#test-files [*, list, dir | dir_len] -> [* | list]
# The .sl files in the directory, in name order.
word test-files
    let sl da dn in
        da dn listdir
        dup 0 < if drop sl ret end
        strlist_new swap
        with names dl in
            0
            while dup dl @ dl_len < do
                dl @ over dl_name 2dup ".sl" ends_with? if
                    da dn 2swap path_join names @ -rot strlist_push names swap !
                else
                    2drop
                end
                1 +
            end
            drop
            names @ strlist_sort names swap !
            sl names @ append
        end
    end
end

#run-test [*, path | path_len] -> [* | failed]
# Builds and runs one test: PASS or FAIL and why.
word run-test
    let pa pn in
        pa pn str_copy g_filen! g_file! strlist_new g_opts! strlist_new g_rest! 0 g_cwd!
        strlist_new build-for-run not if
            2drop "FAIL " pa pn str_cat " (does not compile)" str_cat puts 1 ret
        end
        2dup cmd_new dup cmd_output
        let ea en cmd oa on code in
            cmd cmd_free
            pa pn 3 - ".expected" str_cat
            let xa xn in
                xa xn is_file? if
                    xa xn file_read ignore oa on streq not if
                        "FAIL " pa pn str_cat " (output differs from " str_cat xa xn path_base str_cat ")" str_cat
                        puts 1 ret
                    end
                else
                    code 0 != if
                        "FAIL " pa pn str_cat " (exit code " str_cat code int>str str_cat ")" str_cat puts 1 ret
                    end
                end
            end
            "PASS " pa pn str_cat puts 0
        end
    end
end

#project-sl [*, name | name_len] -> [*, addr | len]
word project-sl
    let na nn in
        "# " na nn str_cat ": the build settings (flags pragmas) and the program's root.
# `l2 build` compiles this file, `l2 run` builds and runs it.
flags \"-o build/" str_cat na nn str_cat "\"
import src/main.sl
" str_cat
    end
end

#main-sl [*, name | name_len] -> [*, addr | len]
word main-sl
    let na nn in
        "import stdlib.sl

#main [*] -> [* | code]
word main
    \"Hello from " na nn str_cat "!\" puts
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
    let da dn na nn ta tn in
        da dn na nn path_join ta tn file_write 0 < if
            "l2 new: cannot write " da dn na nn path_join str_cat fail
        end
    end
end

#cmd-new [* | args] -> [* | code]
word cmd-new
    let args in
        args strlist_len 1 != if "usage: l2 new NAME" fail end
        args 0 strlist_get
        let ta tn in
            ta tn exists? if "l2 new: " ta tn str_cat " already exists" str_cat fail end
            ta tn path_base
            let na nn in
                ta tn "src" path_join mkdir_p 0 < if "l2 new: cannot make " ta tn str_cat fail end
                ta tn "tests" path_join mkdir_p drop
                ta tn "project.sl" na nn project-sl write
                ta tn "src/main.sl" na nn main-sl write
                ta tn "tests/hello.sl" test-sl write
                ta tn "tests/hello.expected" "5\n" write
                ta tn ".gitignore" "build/\n" write
                "created " ta tn str_cat ": project.sl, src/main.sl, tests/hello.sl" str_cat puts
                "next: cd " ta tn str_cat " && l2 run" str_cat puts
            end
        end
        0
    end
end command "new"

#cmd-tool [*, args, name | name_len] -> [* | code]
# The tool with the arguments.
word cmd-tool
    tool not if 2drop drop 1 ret end
    strlist_new -rot strlist_push swap append run-list
end

#cmd-tool-exec [*, args, name | name_len] -> [* | code]
# The same in the place of this program: a signal to it is one to the tool.
word cmd-tool-exec
    tool not if 2drop drop 1 ret end
    strlist_new -rot strlist_push swap append exec-list 1
end

#cmd-flag [*, args, flag | flag_len] -> [* | code]
# The compiler with the flag (repl, explain, clean, version).
word cmd-flag
    with args fa fn in
        args @ compiler-cmd
        g_compiler @ da_clone fa @ fn @ strlist_push args @ append
        compiling dup cmd_run swap cmd_free
    end
end

# ---------------------------------------------------------------------------
#  Effect comments
# ---------------------------------------------------------------------------

#generic-name [*, k | outputs] -> [*, addr | len]
# A cell's name when the source gives none: a b c ... for inputs, x y z
# ... for outputs (then v7, v8, ...), k counting from 0.
word generic-name
    let k out in
        k 6 >= if "v" k 1 + int>str str_cat ret end
        out if "xyzuvw" else "abcdef" end drop k + 1
    end
end

#side-text [*, sb, sl | n] -> [* | sb]
# An effect's side of n cells, the names of the list (bottom first):
# [*], [* | a], [*, a, b | c].
word side-text
    let sb sl n in
        n 0 == if sb "[*]" strbuf_append ret end
        sb "[*" strbuf_append
        n 1 - upto
            sl swap strlist_get
            let a an in ", " strbuf_append a an strbuf_append end
        end
        " | " strbuf_append sl n 1 - strlist_get strbuf_append "]" strbuf_append
    end
end

#def-start [*, sl, name | name_len] -> [* | index]
# Where the tokens of a definition's line name it (`word NAME`, `:asm
# NAME`, after `inline` or not): the index after its name, -1 when they
# do not.
word def-start
    let t na nn in
        t strlist_len 2 < if -1 ret end
        t 0 strlist_get "inline" streq if 1 else 0 end
        let i in
            i 1 + t strlist_len >= if -1 ret end
            t i strlist_get 2dup "word" streq -rot ":asm" streq or not if -1 ret end
            t i 1 + strlist_get na nn streq not if -1 ret end
            i 2 +
        end
    end
end

#def-tokens [*, lines, at, name | name_len] -> [* | sl]
# The tokens of the definition at line AT (from 1) after its name: the
# rest of its line, else its next line that is not blank or a comment
# (empty when the line does not define NAME).
word def-tokens
    let ls at na nn in
        ls at 1 - strlist_get split_ws strlist_new
        with t out in
            t @ na nn def-start
            let from in
                from 0 < if t @ strlist_free out @ ret end
                from t @ strlist_len < if
                    t @ strlist_len from - upto t @ swap from + strlist_get out @ -rot strlist_push out swap ! end
                    t @ strlist_free out @ ret
                end
            end
            t @ strlist_free
            at
            with k in
                begin
                    k @ ls strlist_len >= if break end
                    ls k @ strlist_get trim
                    let a an in
                        an 0 > if a u8@ '#' != else 0 end if
                            a an split_ws
                            let u in
                                u strlist_len upto u swap strlist_get out @ -rot strlist_push out swap ! end
                                u strlist_free
                            end
                            break
                        end
                    end
                    k k @ 1 + !
                again
            end
            out @
        end
    end
end

#with-names [* | tokens] -> [* | sl]
# The names a `with ... in` the tokens start with binds (empty when they
# do not start with one).
word with-names
    strlist_new
    with t wn in
        t @ strlist_len 0 > if t @ 0 strlist_get "with" streq else 0 end if
            1
            with i in
                begin
                    i @ t @ strlist_len >= if wn @ strlist_free strlist_new ret end
                    t @ i @ strlist_get 2dup "in" streq if 2drop wn @ ret end
                    wn @ -rot strlist_push wn swap !
                    i i @ 1 + !
                again
            end
        end
        wn @
    end
end

#name-taken? [*, sl, addr | len] -> [* | flag]
# The list holds the string.
word name-taken?
    let sl a n in
        sl strlist_len upto sl swap strlist_get a n streq if 1 ret end end
        0
    end
end

#effect-comment [*, lines, at, name, name_len, in | out] -> [*, addr | len]
# The comment for the definition at line AT: its inputs named by a `with`
# its body starts with (the top ones, when it binds fewer), others a b c
# ..., its outputs x y z ... (out -1: it does not return, `[*]`).
word effect-comment
    let ls at na nn ni no in
        ls at na nn def-tokens
        let t in
            t with-names strlist_new strlist_new
            with wn ins outs in
                wn @ strlist_len ni > if wn @ strlist_free strlist_new wn swap ! end
                ni wn @ strlist_len - upto 0 generic-name ins @ -rot strlist_push ins swap ! end
                wn @ strlist_len upto wn @ swap strlist_get ins @ -rot strlist_push ins swap ! end
                # (the outputs' names not the inputs')
                0
                no 0 max upto
                    drop
                    while dup 1 generic-name ins @ -rot name-taken? do 1 + end
                    dup 1 generic-name outs @ -rot strlist_push outs swap ! 1 +
                end
                drop
                64 strbuf_new "#" strbuf_append na nn strbuf_append " " strbuf_append
                ins @ ni side-text " -> " strbuf_append outs @ no 0 max side-text
                strbuf_detach
                t strlist_free wn @ strlist_free ins @ strlist_free outs @ strlist_free
            end
        end
    end
end

#commented-above? [*, lines, at, name | name_len] -> [* | flag]
# The comment block above the definition at line AT has a line starting
# `#NAME ` (or `# NAME `).
word commented-above?
    let ls at na nn in
        at 1 -
        with k in
            begin
                k @ 1 < if 0 ret end
                ls k @ 1 - strlist_get trim
                let a an in
                    an 0 == if 0 ret end
                    a u8@ '#' != if 0 ret end
                    a 1 + an 1 - " " strip_prefix drop let b bn in
                        bn nn > if b nn na nn streq b nn + u8@ 32 == and if 1 ret end end
                    end
                end
                k k @ 1 - !
            again
        end
    end
end

#effect-line [*, lines, at, cs, abs, abs_len, line | line_len] -> [* | cs]
# A line of l2s --emit-effects (NAME IN OUT FILE:LINE [commented]): for a
# definition of the file's without an effect comment, its comment added
# to the list, its number (from 1) at its line in AT.
word effect-line
    split_ws
    with ls at cs pa pn f in
        f @ strlist_len 4 != if f @ strlist_free cs @ ret end
        f @ 3 strlist_get 2dup ":" last_index_of
        with fa fn c in
            c @ 0 < if f @ strlist_free cs @ ret end
            fa @ c @ pa @ pn @ streq not if f @ strlist_free cs @ ret end
            fa @ c @ + 1 + fn @ c @ - 1 - parse_int
            f @ 1 strlist_get parse_int
            f @ 2 strlist_get 2dup "noreturn" streq if 2drop -1 1 else parse_int end
            f @ 0 strlist_get
            let line lok ni iok no ook na nn in
                lok iok and ook and not if f @ strlist_free cs @ ret end
                line 1 < line ls @ strlist_len > or if f @ strlist_free cs @ ret end
                at @ ls @ line block-top 8 * + @ if f @ strlist_free cs @ ret end
                ls @ line 1 - strlist_get split_ws
                let hd in
                    hd na nn def-start 0 <
                    hd strlist_free
                end
                if f @ strlist_free cs @ ret end
                ls @ line na nn commented-above? if f @ strlist_free cs @ ret end
                cs @ ls @ line na nn ni no effect-comment strlist_push
                # (above the comment block the definition has, as the stdlib's are)
                dup strlist_len at @ ls @ line block-top 8 * + swap !
                f @ strlist_free
            end
        end
    end
end

#block-top [*, lines | at] -> [* | line]
# The first line of the comment block just above line AT (AT when there
# is none).
word block-top
    let ls at in
        at
        begin
            dup 1 <= if ret end
            ls over 2 - strlist_get trim
            let a an in an 0 > if a u8@ '#' == else 0 end end
            not if ret end
            1 -
        again
    end
end

#effects-text [*, lines, at, cs | size] -> [*, addr | len]
# The file's text with each comment of the list above its definition,
# indented as the definition is.
word effects-text
    let ls at cs size in
        size 1024 + strbuf_new
        ls strlist_len upto
            let i in
                ls i strlist_get
                let la ln in
                    at i 1 + 8 * + @
                    let ci in
                        ci if
                            0
                            with k in
                                while k @ ln < if la k @ + u8@ dup 32 == swap 9 == or else 0 end do k k @ 1 + ! end
                                la k @ strbuf_append
                            end
                            cs ci 1 - strlist_get strbuf_append 10 strbuf_append_char
                        end
                    end
                    la ln strbuf_append 10 strbuf_append_char
                end
            end
        end
        strbuf_detach
    end
end

#effects-file [*, write, file | file_len] -> [* | code]
# l2 effects for one file: its definitions without an effect comment
# (l2s --emit-effects), each with the comment their inferred effect makes,
# printed (FILE:LINE: COMMENT), or with --write put above them.
word effects-file
    with wr fa fn in
        fa @ fn @ realpath 0 < if 2drop "l2: effects: cannot find " fa @ fn @ str_cat eputs 1 ret end
        g_compiler @ da_clone fa @ fn @ strlist_push "--emit-effects" strlist_push command cmd_capture
        with pa pn oa on ea en code in
            defer pa @ pn @ str_free oa @ on @ str_free ea @ en @ str_free end
            code @ 0 != if
                ea @ en @ ewrite_buf "l2: effects: " fa @ fn @ str_cat " does not compile" str_cat eputs 1 ret
            end
            fa @ fn @ file_read not if 2drop "l2: effects: cannot read " fa @ fn @ str_cat eputs 1 ret end
            with ta tn in
                ta @ tn @ lines
                with ls in
                    ls @ strlist_len 1 + 8 * alloc strlist_new
                    with at cs in
                        at @ ls @ strlist_len 1 + 8 * 0 memset_bytes
                        oa @ on @ lines
                        let ol in
                            ol strlist_len upto
                                let i in ls @ at @ cs @ pa @ pn @ ol i strlist_get effect-line cs swap ! end
                            end
                            ol strlist_free
                        end
                        wr @ if
                            cs @ strlist_len if
                                ls @ at @ cs @ tn @ effects-text
                                with na nn in
                                    fa @ fn @ na @ nn @ file_write_atomic 0 < if "l2: effects: cannot write " fa @ fn @ str_cat eputs end
                                    na @ nn @ str_free
                                end
                            end
                        else
                            ls @ strlist_len upto
                                with i in
                                    at @ i @ 1 + 8 * + @
                                    with ci in
                                        ci @ if
                                            fa @ fn @ write_buf ":" write_buf i @ 1 + int>str write_buf ": " write_buf
                                            cs @ ci @ 1 - strlist_get puts
                                        end
                                    end
                                end
                            end
                        end
                        at @ ls @ strlist_len 1 + 8 * free cs @ strlist_free
                    end
                    ls @ strlist_free
                end
                ta @ tn @ str_free
            end
            0
        end
    end
end

#cmd-effects [* | args] -> [* | code]
# l2 effects [--write] FILE...: the effect comments the definitions of
# each file lack, from their inferred effects.
word cmd-effects
    let args in
        args compiler-cmd
        args "--write" take-flag
        let wr in
            args strlist_len 0 == if "usage: l2 effects [--write] FILE..." fail end
            0
            args strlist_len upto
                args swap strlist_get wr -rot effects-file bor
            end
        end
    end
end command "effects"

# The commands of a line, [* | args] -> [* | code] as the others (command:
# plugins/registry.sl).
word cmd-check "--check" words cmd-compile end command "check"
word cmd-lint "--lint --no-artifact" words cmd-compile end command "lint"
word cmd-asm "--emit-asm --annotate-asm -o -" words cmd-compile end command "asm"
word cmd-ir "--emit-ir" words cmd-compile end command "ir"
word cmd-tokens "--emit-tokens" words cmd-compile end command "tokens"
word cmd-fmt "l2fmt" cmd-tool end command "fmt"

#cmd-example [* | args] -> [* | code]
# Words found by an example (tools/l2find.sl), with the compiler this driver would take.
word cmd-example
    let args in
        args compiler-cmd
        args "--compiler" strlist_push g_compiler @ 0 strlist_get path_abs strlist_push "l2find" cmd-tool
    end
end

#cmd-find [* | args] -> [* | code]
# l2 find EXAMPLE: words; l2 find PATTERN: places in files (as l2 rewrite).
word cmd-find
    let args in
        args strlist_len for i in args i strlist_get 2dup find_example? -rot "--words" streq or if args cmd-example ret end end
        args strlist_len 1 == if args 0 strlist_get help? else 0 end if args "l2find" cmd-tool ret end
        args strlist_new "--find" strlist_push swap append "l2rewrite" cmd-tool
    end
end command "find"

#cmd-docs [* | args] -> [* | code]
# The explorer; an example (l2 docs '3 4 -> 7') is l2 find's.
word cmd-docs
    let args in
        args strlist_len for i in args i strlist_get find_example? if args cmd-example ret end end
        args "l2docs" cmd-tool
    end
end command "docs"

#cmd-migrate [* | args] -> [* | code]
# Source written anew for a change of the language (tools/migrate.sl), with
# the compiler this driver would take for what the rules ask it.
word cmd-migrate
    let args in
        args strlist_len 0 == if args "--help" strlist_push args! end
        args compiler-cmd
        g_compiler @ 0 strlist_get path_abs let ca cn in
            strlist_new "--l2s" strlist_push ca cn strlist_push args append "l2migrate" cmd-tool
        end
    end
end command "migrate"

# (in l2's place: who stops `l2 top --record`, stops the one that writes)
word cmd-top "l2top" cmd-tool-exec end command "top"
word cmd-doctor "l2doctor" cmd-tool end command "doctor"
word cmd-dbview "l2dbview" cmd-tool end command "dbview"
word cmd-mux "l2mux" cmd-tool end command "mux"
word cmd-merge "l2merge" cmd-tool end command "merge"
word cmd-bisect "l2bisect" cmd-tool end command "bisect"
# (in l2's place: Ctrl-C and a signal are for it)
word cmd-reduce "l2reduce" cmd-tool-exec end command "reduce"
word cmd-upgrade "l2upgrade" cmd-tool end command "upgrade"

#cmd-rewrite [* | args:ptr] -> [* | code]
# l2 rewrite PATTERN REPLACEMENT [FILE|DIR]...; --check gets the compiler the
# other commands use.
word cmd-rewrite
    let args in
        args "--check" strlist_contains? if
            args compiler-cmd
            strlist_new "--compiler" strlist_push g_compiler @ 0 strlist_get strlist_push args append args!
        end
        args "l2rewrite" cmd-tool
    end
end command "rewrite"

word cmd-lev "lev" cmd-tool end command "lev"
#cmd-learn [* | args] -> [* | code]
# The lessons: in lev, or with an option in the terminal (tools/l2learn.sl).
word cmd-learn
    let args in
        args compiler-cmd
        g_compiler @ 0 strlist_get path_abs let comp:str in
            args strlist_foreach
                "-" starts_with? if strlist_new "--compiler" strlist_push comp strlist_push args append "l2learn" cmd-tool ret end
            end
            args " " join let what:str in
                strlist_new "--compiler" strlist_push comp strlist_push "-c" strlist_push "learn " what str_cat strlist_push
            end
            "lev" cmd-tool
        end
    end
end command "learn"

word cmd-editor root l2editor_run end command "editor"
word cmd-repl "--repl" cmd-flag end command "repl"
word cmd-explain "--explain" cmd-flag end command "explain"

#clean-cache [* | dry:flag] -> [*]
# L2's caches in the user's folder emptied, but for what is in use.
word clean-cache
    let dry in
        dry if
            cache_entries let l in
                l da_len for i in l i da_get as CacheEntry let e:CacheEntry in e.size@ bytes 10 32 pad_left 2dup write_buf str_free "  " write_buf e entry_path puts end end
                l da_len "entry" "entries" counted ", " str_cat l cache_total bytes str_cat puts
            end
        else
            -1 1 cache_shrink let n size in
                cache_entries da_len let kept in
                    "removed " n "entry" "entries" counted str_cat ", " str_cat size bytes str_cat
                    kept if "; " str_cat kept "is" "are" counted str_cat " in use" str_cat end puts
                end
            end
        end
    end
end

#clean-leftovers [* | dry:flag] -> [* | code:int]
# What killed programs left behind removed; 1 when some of it stays.
word clean-leftovers
    leftovers 0 0 0 let dry l n size failed in
        l da_len for i in
            l i da_get as Leftover let k:Leftover in
                k.paths@ strlist_len for j in
                    k.paths@ j strlist_get let p:str in
                        dry if p puts n 1 + n! continue end
                        p rm_tree let r in
                            r 0 < if "l2 clean: cannot remove " ewrite_buf p ewrite_buf ": " ewrite_buf r neg strerror eputs 1 failed!
                            else n 1 + n! end
                        end
                    end
                end
                size k.disk@ + size!
            end
        end
        dry if n "piece" "pieces" counted else "removed " n "piece" "pieces" counted str_cat end
        n if ", " str_cat size bytes str_cat end puts
        failed
    end
end

#cmd-clean [* | args] -> [* | code]
# The compiler's --clean; --cache and --leftovers: what is not in the project.
word cmd-clean
    let args in
        args "--cache" strlist_contains? args "--leftovers" strlist_contains? args "-n" strlist_contains? args "--dry-run" strlist_contains? or let cache left dry in
            cache left or not if args "--clean" cmd-flag ret end
            args strlist_len for i in
                "--cache --leftovers -n --dry-run" args i strlist_get one-of? not if
                    "usage: l2 clean [--cache] [--leftovers] [-n]" eputs 2 ret
                end
            end
            cache if dry clean-cache end
            left if dry clean-leftovers else 0 end
        end
    end
end command "clean"
word cmd-version "--version" cmd-flag end command "version"

#live-program [* | pid] -> [*]
# The line of a program that takes definitions: its PID and what it was
# started as.
word live-program
    let pid in
        "/proc/" pid int>str str_cat "/cmdline" str_cat file_read not if 2drop ret end
        let line n in
            # (a 0 after each argument)
            n for i in line i + u8@ 0 == if line i + ' ' u8! end end
            pid puti " " write_buf line n trim puts
        end
    end
end

#live-list [*] -> [* | code]
# The programs built with --live that run, a line each; the socket of one
# that was killed is removed.
word live-list
    "XDG_RUNTIME_DIR" getenv not if 2drop "l2 live: XDG_RUNTIME_DIR is not set" fail end
    let d dn in
        d dn listdir
        let dl in
            dl 0 < if "l2 live: cannot read " d dn str_cat fail end
            dl dl_len upto
                dl swap dl_name
                let a n in
                    a n "l2-live-" starts_with? if a 8 + n 8 - parse_int else 0 0 end
                    let pid ok in
                        ok if
                            d dn a n path_join let p:str in
                                p pid as Pid live_dead? if p unlink drop
                                elif pid as Pid pid_gone? not if pid live-program end
                            end
                        end
                    end
                end
            end
            dl dl_free
        end
    end
    0
end

#cmd-live [* | args] -> [* | code]
# l2 live [PID FILE]: the file's words into the running program.
word cmd-live
    let args in
        args strlist_len 0 == if live-list ret end
        args strlist_len 2 != if "usage: l2 live [PID FILE]" fail end
        args 0 strlist_get parse_int not if "usage: l2 live [PID FILE]" fail end
        args 1 strlist_get realpath 0 < if 2drop "l2 live: cannot find " args 1 strlist_get str_cat fail end
        let pid pa pn in
            pa pn file_read not if 2drop "l2 live: cannot read " pa pn str_cat fail end
            let t tn in
                pid pa pn 1 t tn live_send
                let r rn status in
                    status 0 < if
                        "l2 live: no program built with --live is process " pid int>str str_cat eputs 1 ret
                    end
                    r rn ewrite_buf
                    status
                end
            end
        end
    end
end command "live"

#cmd-stack [* | args] -> [* | code]
word cmd-stack
    let args in
        args strlist_len 2 != if "usage: l2 stack FILE WORD" fail end
        strlist_new "--root" strlist_push root strlist_push "--stack" strlist_push args append
        "l2lsp" cmd-tool
    end
end command "stack"

#cmd-stack-depth [* | args] -> [* | code]
# l2 stack-depth [OPTIONS] FILE [WORD]: the build's code looked at, by the
# plugin stack-depth.sl.
word cmd-stack-depth
    let args in
        args compiler-cmd args source-or-project
        g_rest @ strlist_len 1 > if "usage: l2 stack-depth [OPTIONS] [FILE [WORD]]" fail end
        g_compiler @ da_clone g_file @ g_filen @ strlist_push g_opts @ append
        "--no-artifact" strlist_push "-p" strlist_push
        g_rest @ strlist_len if "stack-depth=" g_rest @ 0 strlist_get str_cat else "stack-depth" end strlist_push
        compiling g_cwd @ if g_cwd @ g_cwdn @ cmd_cwd end
        dup cmd_run swap cmd_free
    end
end command "stack-depth"

#cmd-lsp [* | args] -> [* | code]
word cmd-lsp
    let args in
        "l2lsp" tool not if 2drop 1 ret end
        strlist_new -rot strlist_push "--root" strlist_push root strlist_push
        l2s-path 2dup is_file? if
            let pa pn in "--compiler" strlist_push pa pn strlist_push end
        else
            2drop
        end
        args append exec-list 1
    end
end command "lsp"

# ---------------------------------------------------------------------------
#  Help
# ---------------------------------------------------------------------------

#help? [*, addr | len] -> [* | flag]
word help? let a n in a n "--help" streq a n "-h" streq or end end

#one-of? [*, list, list_len, name | name_len] -> [* | flag]
# Whether the name is one of the list's (names between spaces).
word one-of? let la ln na nn in " " la ln str_cat " " str_cat " " na nn str_cat " " str_cat contains? end end

#entries [*, cmd | cmd_len] -> [*]
# What the usage text says of a command.
word entries
    "l2 " 2swap str_cat usage lines
    let ca cn ls in
        0
        let of in
            ls strlist_len for i in
                ls i strlist_get
                let a n in
                    n 0 == if 0 of! end
                    a n "    l2 " starts_with? if
                        a 4 + n 4 - ca cn starts_with? n 4 cn + == if 1 else a 4 cn + + u8@ 32 == end and of!
                    end
                    of if a 4 + n 4 - puts end
                end
            end
        end
    end
end

#say-help [*, args, cmd | cmd_len] -> [* | code]
# l2 help COMMAND, l2 COMMAND --help: the tool's own text where the command is
# one with options of its own, else what the usage text says of it, and where
# its options come from.
word say-help
    let args ca cn in
        ca cn "options" streq if strlist_new "--help" strlist_push args append "" cmd-help-flag ret end
        ca cn command-find
        let fn found in
            found not if "l2 help: there is no command '" ca cn str_cat "' (l2 help lists them)" str_cat eputs 2 ret end
            "fmt docs merge migrate bisect reduce upgrade find rewrite fuzz extract lev lsp editor trace top dbview mux doctor" ca cn one-of? if
                strlist_new "--help" strlist_push fn call ret
            end
        end
        ca cn entries
        "build run debug db cov prof check lint asm ir tokens stack-depth" ca cn one-of? if
            "
Without a FILE it is the project: the nearest project.sl here or in a parent.
OPTIONS are the compiler's (l2 help options lists them, l2 help options -O3
explains one), and --compiler PATH, or --release for -O3." puts
        end
        ca cn "test" streq if "
A PATH is a test or a directory of them.  --compiler PATH chooses the compiler." puts end
        "repl explain clean" ca cn one-of? if "" puts strlist_new "--help" strlist_push "--" ca cn str_cat cmd-help-flag ret end
        "db cov prof" ca cn one-of? if
            "" puts
            strlist_new args "--heap" strlist_contains? if "--heap" strlist_push end "--help" strlist_push
            "l2" ca cn str_cat cmd-tool ret
        end
        0
    end
end

#cmd-help-flag [*, args, option | option_len] -> [* | code]
# The compiler's help about the option ("": all of it).
word cmd-help-flag
    let args oa on in
        strlist_new compiler-cmd
        g_compiler @ da_clone args append on if oa on strlist_push end run-list
    end
end

#simple-options [*, cmd | cmd_len] -> [*, list, list_len | simple]
# The options of a command that takes few (0: it, its tool or the compiler reads them).
word simple-options
    let ca cn in
        "deps update remove new stack live version explain" ca cn one-of? if "--compiler --l2s --python --release" 1
        elif ca cn "add" streq if "--ref" 1
        elif ca cn "effects" streq if "--write --compiler --l2s --python --release" 1
        elif ca cn "test" streq if "--compiler --l2s --python --release" 1
        elif ca cn "clean" streq if "--cache --leftovers -n --dry-run --temp-dir --compiler --l2s --python --release" 1
        else "" 0 end
    end
end

#command-names [*] -> [*, addr | len]
# The commands of the usage text, a space after each (a new string).
word command-names
    256 strbuf_new usage lines
    let sb ls in
        ls strlist_len for i in
            ls i strlist_get trim let a n in
                a n "l2 " starts_with? if
                    sb a 3 + n 3 - 2dup 32 index_of_byte dup 0 >= if nip else drop end strbuf_append " " strbuf_append drop
                end
            end
        end
        ls strlist_free
        sb strbuf_detach
    end
end

#check-args [*, args, cmd | cmd_len] -> [* | code]
# Before a command runs: --help or -h among the options before its other
# arguments (what follows a FILE is the program's) is asked for its help, and
# an option it has not ends it (l2 stack FILE WORD: a word may begin with a
# dash).  -1: it runs.
word check-args
    let args ca cn in
        ca cn simple-options
        let ka kn simple in
            args strlist_len for i in
                args i strlist_get
                let a n in
                    a n "--" streq if break end
                    a n help? if args ca cn say-help ret end
                    a n "-" starts_with? n 1 > and if
                        simple ka kn a n one-of? not and if
                            "l2 " ca cn str_cat ": unknown option " str_cat a n str_cat
                            a n ka kn did_you_mean dup 0 == if 2drop " (l2 " ca cn str_cat " --help)" str_cat end str_cat eputs 2 ret
                        end
                    elif simple not ca cn "stack" streq or if break end
                end
            end
        end
        -1
    end
end

#dispatch [*, args, cmd | cmd_len] -> [* | code]
word dispatch
    let args ca cn in
        cn g_namen! ca g_name!
        ca cn command-find if
            args ca cn check-args
            let fn code in code 0 >= if code ret end args fn call ret end
        end
        drop
        "l2: unknown command '" ca cn str_cat "'" str_cat
        ca cn command-names did_you_mean dup 0 == if 2drop " (l2 help lists them)" end str_cat eputs 2
    end
end

word main
    set-root
    argc 2 < if usage puts 0 ret end
    1 arg
    let ca cn in
        ca cn help? ca cn "help" streq or if
            argc 2 > if 2 arg help? else 1 end if usage puts 0 ret end
            strlist_new
            let args in
                argc 3 - for i in args i 3 + arg strlist_push args! end
                args 2 arg say-help ret
            end
        end
        # (what every other program calls it)
        ca cn "--version" streq if strlist_new "version" dispatch ret end
        strlist_new 2
        with args i in
            while i @ argc < do
                args @ i @ arg strlist_push args swap !
                i i @ 1 + !
            end
            args @ ca cn dispatch
        end
    end
end
