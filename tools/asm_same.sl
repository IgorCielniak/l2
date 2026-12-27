# asm_same - whether two sides build the same assembly: a check that a
# mechanical rewrite of the sources (a migration to new syntax across the
# repository, a formatter) or a change to the compiler leaves the code it
# generates byte for byte as it was.
#
#   build/asm_same --old SIDE --new SIDE [--old-cc CC] [--new-cc CC]
#                  [--tree DIR] [-j N] [--flags "ARGS"] [--dce]
#                  [--in-place] [--messages] [--code] [--labels] [--timeout S] [-v] [--list]
#                  [PROGRAM...]
#
#   build/asm_same --old . --new /tmp/migrated          # rewritten sources
#   build/asm_same --old /tmp/old_l2s --new selfhost/l2s # two compilers
#   build/asm_same --old . --new . -v                    # determinism
#
# A side is a tree (a directory: a checkout of the repository, built by
# its own DIR/selfhost/l2s, or by the compiler --old-cc / --new-cc names)
# or a compiler (an executable, on the sources of --tree DIR, else of the
# working directory).  Every build runs in the root of a copy of its tree
# (see "The copies of the trees" below; in the tree itself when both sides
# have one tree, or with --in-place), with the program's path relative to
# it and L2_ROOT the copy (so a compiler that is not in the tree takes the
# tree's stdlib), so that both sides' messages name the same files.
#
# The programs (PROGRAM: paths relative to the trees, files or directories
# searched for .sl files at every depth) are by default those of either
# tree that the test corpus builds (tests/ but its import_helpers,
# examples/ and extra_tests/, at every depth, with the "compile_args" and
# "env" of NAME.meta.json beside NAME.sl, read from each side's own tree),
# and tools/*.sl, tools/l2tests/*.sl, libs/*.sl, stdlib/*.sl and
# selfhost/l2s.sl.  Each is built on each side as
#
#   CC PROGRAM --emit-asm -o TMP/SIDE/PROGRAM/out.asm --no-cache
#      --temp-dir TMP/SIDE/PROGRAM/tmp --no-dce META_ARGS FLAGS
#
# (TMP a directory of the run's own; the output a file there and not
# stdout, so that what a build writes beside it, --coverage's covmap or
# --c-abi's header, stays out of the trees; --no-cache as --emit-asm too
# writes the assembly the build cache holds, when it has it).  The
# compiler writes no path of the tree, the temp directory or the output,
# and no time, into the assembly, but with --debug (below); a program's
# compile-time code may (stdlib/test.sl's checks hold their file's path:
# see "The copies of the trees").  --no-dce writes every word,
# not only the words main reaches, so every word's code is compared (--dce
# compares the default builds instead).  A program without main (a
# library: most of stdlib/, libs/, tools/l2tests/) fails with
# emission-main-missing and is built again with --artifact obj, which
# writes every word; one whose --no-dce build fails otherwise (it has a
# word only compile-time code runs that calls a compile-only word, as
# static-assert: --no-dce emits it too, and that is an error) is built
# again without --no-dce, and counted.  The corpus's options that would
# run the program or write no assembly (--check, --no-artifact, --script,
# --ct-run-main, --run, --leak-check, -o, --events-stream, ...) are left
# out; its "libs" are not passed (they only go to the linker).
#
# A program is the same when both sides build it in the same way and
# their assembly is the same (and with --messages the compiler's output
# is, normalized as below), or when both fail in the same way: the same
# exit code and the same output, each tree's path written <root>, its
# compiler's <cc> and the run's directory <tmp> (as they are in the
# assembly too when that alone made it differ: --debug's %line lines name
# the files by their absolute paths, and its .debug_line holds them as db
# bytes, which are compared as the text they are).  With --code the
# comments and the spacing of the assembly are no difference: an :asm
# body's are copied into it as they are written, so a rewrite of :asm words
# that keeps their instructions is checked with it.  With --labels a
# block's label (L_NAME_N) is known by its place, not its name: for a
# rewrite of `if` as a word that makes its own labels (and-if).  A program in one tree
# only, one that fails on one side only, one built in different ways and
# one that ran past --timeout (120 s) differ.  Each one that differs is
# printed as "DIFF PATH" and where its texts first differ, then the
# counts; the assembly and the output of those are kept in TMP (which is
# removed when nothing differs).  The exit status is 0 when nothing
# differs, 1 when something does, 2 for a wrong command line.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import argparse.sl
import json.sl
import diff.sl
import threads.sl
import time.sl
import smap.sl
import short_circuit.sl
import enum.sl
import ../libs/l2leftovers.sl

# How a side builds a program.
enum Mode
    nodce       # with --no-dce: every word
    lib         # --artifact obj, for a program without main: every word
    dce         # the default build: the words main reaches
end

# A program's result.
enum Result same 1 diff skip end

# The lines of a difference printed for a program, and of a failed
# build's output.
const DIFF_LINES 20
const LOG_LINES 8

global g_jobs          # the builds run at once
global g_timeout       # a build's time limit, in seconds
global g_verbose
global g_dce           # 1 for --dce
global g_flags         # --flags' words (a string list)
global g_tmp           # the run's directory (a string), and its length
global g_tmpn
global g_root0         # the old side's tree, its compiler; then the new side's
global g_root0n
global g_cc0
global g_cc0n
global g_root1
global g_root1n
global g_cc1
global g_cc1n
global g_build0        # where each side's builds run: its tree, or a copy of it
global g_build0n       # (--old's and --new's trees are copied unless they are one)
global g_build1
global g_build1n
global g_in_place      # 1 for --in-place: no copies
global g_code          # 1 for --code: comments and spacing are no difference
global g_labels        # 1 for --labels: how a block's label is called is no difference
global g_messages      # 1 for --messages: a build's output compared too
global g_progs         # the programs (Prog records), how many
global g_n
global g_builds        # each program's two builds (Build records: old, new)
global g_order         # the builds to start, in order (2 * program + side)
global g_live          # the builds running (2 * program + side)
global g_running
global g_next          # the first program whose result is not printed yet
global g_null          # /dev/null, the builds' stdin
global g_stop          # set by SIGINT and SIGTERM

struct Prog
    field path 8       # relative to the trees
    field path_len 8
    field result 8     # 0 while it is built, else Result.same, Result.diff or Result.skip
    field text 8       # what the report prints for it, a string
    field text_len 8
end

struct Build
    field found 8      # 1 when the program is in the side's tree
    field cargs 8      # the compiler's options from its .meta.json (a string list)
    field env 8        # its "env": NAME, value, ... (a string list)
    field skip 8       # 1 when it says "skip": true
    field state 8      # 0 waiting, 1 running, 2 done
    field mode 8       # Mode.nodce, Mode.lib or Mode.dce
    field pid Pid
    field start 8      # monotonic_ns when it started
    field code 8       # its exit code (a negative errno when it could not start)
    field late 8       # 1 when it ran past the time limit and was killed
end

# ---------------------------------------------------------------------------
#  The sides
# ---------------------------------------------------------------------------

#side-root [* | s] -> [*, addr | len]
# Side s's tree (0 old, 1 new).
word side-root if g_root1 @ g_root1n @ else g_root0 @ g_root0n @ end end

#side-build [* | s] -> [*, addr | len]
# Where side s's builds run: its tree, or the copy of it.
word side-build if g_build1 @ g_build1n @ else g_build0 @ g_build0n @ end end

#side-cc [* | s] -> [*, addr | len]
# Side s's compiler.
word side-cc if g_cc1 @ g_cc1n @ else g_cc0 @ g_cc0n @ end end

#side-name [* | s] -> [*, addr | len]
word side-name if "new" else "old" end end

#side-dir [* | s] -> [*, addr | len]
# Where side s's builds write: TMP/old or TMP/new (a new string).
word side-dir g_tmp @ g_tmpn @ rot side-name path_join end

#usage-error [*, addr | len] -> [*]
# Ends the program with the message and status 2.
word usage-error
    "asm_same: " 2swap str_cat eputs 2 exit
end

#abs-dir [*, addr | len] -> [*, addr | len]
# The directory's real path (a new string); a usage error when it is
# none.
word abs-dir
    2dup is_dir? not if " is not a directory" str_cat usage-error end
    realpath if " is not a directory" str_cat usage-error end
end

#abs-exe [*, addr | len] -> [*, addr | len]
# The compiler's real path (a new string); a usage error when it is no
# file.
word abs-exe
    2dup is_file? not if "no compiler at " 2swap str_cat usage-error end
    realpath if "no compiler at " 2swap str_cat usage-error end
end

#tree-option [* | ap] -> [*, addr | len]
# The tree of a side named by its compiler: --tree, else the working
# directory (a new string).
word tree-option
    "tree" ap_get if abs-dir ret end
    2drop "." abs-dir
end

#side-of [*, ap, side, side_len, cc | cc_len] -> [*, root, root_len, cc | cc_len]
# A side's tree and compiler from its options (--old and --old-cc, or
# --new and --new-cc).
word side-of
    let ap sa sn ca cn in
        ap sa sn ap_get
        let va vn have in
            ap ca cn ap_get
            let xa xn xcc in
                have not if
                    xcc not if "--" sa sn str_cat " is required (a tree or a compiler)" str_cat usage-error end
                    ap tree-option xa xn abs-exe ret
                end
                va vn is_dir? if
                    va vn abs-dir
                    xcc if
                        xa xn abs-exe
                    else
                        2dup "selfhost/l2s" path_join
                        2dup is_file? not if
                            "no compiler at " 2swap str_cat " (build it, or name one with --" str_cat
                            ca cn str_cat ")" str_cat usage-error
                        end
                        abs-exe
                    end
                    ret
                end
                xcc if
                    "--" sa sn str_cat " names a compiler: --" str_cat ca cn str_cat
                    " pairs one with a tree" str_cat usage-error
                end
                ap tree-option va vn abs-exe
            end
        end
    end
end

#set-sides [* | ap] -> [*]
word set-sides
    let ap in
        ap "old" "old-cc" side-of g_cc0n! g_cc0! g_root0n! g_root0!
        ap "new" "new-cc" side-of g_cc1n! g_cc1! g_root1n! g_root1!
    end
end

# ---------------------------------------------------------------------------
#  The programs
# ---------------------------------------------------------------------------

#prog [* | i] -> [* | p]
word prog Prog.size * g_progs @ + end

#prog-path [* | i] -> [*, addr | len]
word prog-path prog dup Prog.path@ swap Prog.path_len@ end

#build [*, i | s] -> [* | b]
# Program i's build on side s.
word build swap 2 * + Build.size * g_builds @ + end

#k-build [* | k] -> [* | b]
# Build k (2 * program + side).
word k-build Build.size * g_builds @ + end

#skip-dir? [*, name | name_len] -> [* | flag]
# A directory that holds no programs: the corpus's import helpers,
# Python's caches, hidden ones.
word skip-dir?
    let a n in
        a n "import_helpers" streq a n "__pycache__" streq or a n "." starts_with? or
    end
end

#dir-entry? [*, root, root_len, path | path_len] -> [* | flag]
# Whether ROOT/PATH is a directory.
word dir-entry?
    path_join 2dup is_dir? -rot str_free
end

#find-sl [*, sl, root, root_len, dir, dir_len | nested] -> [* | sl]
# Adds the .sl files in ROOT/DIR (nested: in its directories too, but
# skip-dir?'s) to sl as DIR/NAME paths (new strings), in name order.
word find-sl
    with sl r rn d dn nested in
        r @ rn @ d @ dn @ path_join
        with fa fn in fa @ fn @ listdir fa @ fn @ str_free end
        dup 0 < if drop sl @ ret end
        let dl in
            dl dl_len upto
                dl swap dl_name
                let na nn in
                    d @ dn @ na nn path_join
                    let p pn in
                        r @ rn @ p pn dir-entry? if
                            nested @ na nn skip-dir? not and if
                                sl @ r @ rn @ p pn 1 find-sl sl swap !
                            end
                            p pn str_free
                        else
                            na nn ".sl" ends_with? if
                                sl @ p pn strlist_push sl swap !
                            else
                                p pn str_free
                            end
                        end
                    end
                end
            end
            dl dl_free
            sl @
        end
    end
end

#default-set [*, sl, root | root_len] -> [* | sl]
# Adds the programs of the default set in the tree.
word default-set
    with sl r rn in
        sl @ r @ rn @ "tests" 1 find-sl
        r @ rn @ "examples" 1 find-sl
        r @ rn @ "extra_tests" 1 find-sl
        r @ rn @ "tools" 0 find-sl
        r @ rn @ "tools/l2tests" 0 find-sl
        r @ rn @ "libs" 0 find-sl
        r @ rn @ "stdlib" 0 find-sl
        r @ rn @ "selfhost/l2s.sl" path_join
        with fa fn in
            fa @ fn @ is_file? if "selfhost/l2s.sl" strlist_push end
            fa @ fn @ str_free
        end
    end
end

#strip-root [*, path, path_len, root | root_len] -> [*, addr, len | flag]
# PATH relative to ROOT when it is in it (1), else PATH (0).
word strip-root
    let p pn r rn in
        p pn r rn starts_with? pn rn > and if
            p rn + u8@ '/' == if p rn + 1 + pn rn - 1 - 1 ret end
        end
        p pn 0
    end
end

#tidy-path [*, addr | len] -> [*, addr | len]
# A program named on the command line relative to the trees: without a
# leading ./ and trailing /, an absolute path in a tree made relative to
# it (a usage error when it is in neither).
word tidy-path
    while 2dup "./" starts_with? do 2 - swap 2 + swap end
    while dup 1 > if 2dup + 1 - u8@ '/' == else 0 end do 1 - end
    2dup "/" starts_with? if
        2dup g_root0 @ g_root0n @ strip-root if 2swap 2drop ret end 2drop
        2dup g_root1 @ g_root1n @ strip-root if 2swap 2drop ret end 2drop
        " is in neither tree" str_cat usage-error
    end
end

#add-named [*, sl, path | path_len] -> [* | sl]
# Adds a program named on the command line: the file, or the .sl files of
# the directory, as either tree has them (a usage error when neither
# has).
word add-named
    tidy-path
    0
    with sl p pn seen in
        2 upto
            with s in
                s @ side-root p @ pn @ dir-entry? if
                    sl @ s @ side-root p @ pn @ 1 find-sl sl swap ! seen 1 !
                else
                    s @ side-root p @ pn @ path_join
                    with fa fn in
                        fa @ fn @ is_file? if sl @ p @ pn @ strlist_push sl swap ! seen 1 ! end
                        fa @ fn @ str_free
                    end
                end
            end
        end
        seen @ not if p @ pn @ " is in neither tree" str_cat usage-error end
        sl @
    end
end

#uniq [* | sl] -> [* | sl]
# The list sorted, each string once (a new list).
word uniq
    strlist_sort strlist_new
    with sl out in
        sl @ strlist_len upto
            let i in
                sl @ i strlist_get
                let a n in
                    i 0 == if 1 else sl @ i 1 - strlist_get a n streq not end
                    if out @ a n strlist_push out swap ! end
                end
            end
        end
        out @
    end
end

#program-set [* | ap] -> [* | sl]
# The programs the command line names, else the default set of each
# tree; sorted.
word program-set
    let ap in
        strlist_new
        ap ap_pos_len 0 > if
            ap ap_pos_len upto ap swap ap_pos add-named end
        else
            g_root0 @ g_root0n @ default-set
            g_root0 @ g_root0n @ g_root1 @ g_root1n @ streq not if g_root1 @ g_root1n @ default-set end
        end
        uniq
    end
end

# ---------------------------------------------------------------------------
#  The corpus's options (NAME.meta.json)
# ---------------------------------------------------------------------------

#dropped-arg [*, addr | len] -> [* | n]
# 0 for a "compile_args" option passed on; 1 for one left out (it runs
# the program, stops before the assembly, or is given already), 2 for one
# left out with the value after it.
word dropped-arg
    let a n in
        a n "-o" streq a n "--temp-dir" streq or a n "--events-stream" streq or
        a n "--ct-argv" streq or if 2 ret end
        a n "--check" streq a n "--no-artifact" streq or a n "--script" streq or
        a n "--ct-run-main" streq or a n "--run" streq or a n "--leak-check" streq or
        a n "--emit-asm" streq or a n "--no-cache" streq or a n "--dbg" streq or
        a n "--watch" streq or a n "--repl" streq or
    end
end

#meta-args [* | node] -> [* | sl]
# The strings of a "compile_args" list that dropped-arg passes on, as a
# new list (empty when the node is no list).
word meta-args
    strlist_new 0
    with n sl skip in
        n @ 0 == if sl @ ret end
        n @ json_type JSON_ARRAY != if sl @ ret end
        n @ json_len upto
            n @ swap json_at
            dup json_type JSON_STRING == if
                json_str
                let a an in
                    skip @ if
                        skip 0 !
                    else
                        a an dropped-arg
                        dup 2 == if skip 1 ! end
                        0 == if sl @ a an str_copy strlist_push sl swap ! end
                    end
                end
            else
                drop
            end
        end
        sl @
    end
end

#env-value [* | node] -> [*, addr | len]
# An "env" value as l2test sets it (a number in decimal, a boolean as
# True or False), a new string.
word env-value
    dup json_type JSON_STRING == if json_str str_copy ret end
    dup json_type JSON_INT == if json_int 32 strbuf_new swap strbuf_append_int strbuf_detach ret end
    dup json_type JSON_BOOL == if json_bool if "True" else "False" end str_copy ret end
    drop "" str_copy
end

#meta-env [* | node] -> [* | sl]
# An "env" object's names and values (NAME, value, ...), a new list.
word meta-env
    strlist_new
    with e sl in
        e @ 0 == if sl @ ret end
        e @ json_type JSON_OBJECT != if sl @ ret end
        e @ json_len upto
            let k in
                sl @ e @ k json_key_at str_copy strlist_push
                e @ k json_at env-value strlist_push sl swap !
            end
        end
        sl @
    end
end

#meta-path [*, root, root_len, path | path_len] -> [*, addr | len]
# ROOT/PATH with .meta.json for its .sl (a new string).
word meta-path
    3 - path_join 2dup ".meta.json" str_cat 2swap str_free
end

#read-meta [*, i | s] -> [*]
# Build s of program i: whether the side's tree has the program, and the
# options and environment of its .meta.json there.
word read-meta
    with i s in
        i @ s @ build
        with b in
            b @ strlist_new Build.cargs!
            b @ strlist_new Build.env!
            s @ side-root i @ prog-path path_join
            with fa fn in
                b @ fa @ fn @ is_file? Build.found!
                fa @ fn @ str_free
            end
            b @ Build.found@ not if ret end
            i @ prog-path ".sl" ends_with? not if ret end
            s @ side-root i @ prog-path meta-path
            let ma mn in ma mn file_read ma mn str_free end
            not if 2drop ret end
            let ta tn in
                ta tn json_parse
                let m in
                    m if
                        m json_type JSON_OBJECT == if
                            b @ m "compile_args" json_get meta-args Build.cargs!
                            b @ m "env" json_get meta-env Build.env!
                            m "skip" json_get
                            dup if dup json_type JSON_BOOL == if json_bool else drop 0 end end
                            b @ swap Build.skip!
                        end
                        m json_free
                    end
                end
                ta tn str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Building
# ---------------------------------------------------------------------------

#build-dir [*, i | s] -> [*, addr | len]
# Where side s builds program i: TMP/SIDE/PATH (a new string).
word build-dir
    let i s in
        s side-dir 2dup i prog-path path_join 2swap str_free
    end
end

#in-build-dir [*, i, s, name | name_len] -> [*, addr | len]
# A file in the build's directory (a new string).
word in-build-dir
    2swap build-dir
    let na nn da dn in da dn na nn path_join da dn str_free end
end

#mode-log [* | mode] -> [*, addr | len]
# The name of the file a build in that mode writes its output to.
word mode-log
    dup Mode.nodce == if drop "no-dce.log" ret end
    Mode.lib == if "library.log" else "default.log" end
end

#log-path [*, i, s | mode] -> [*, addr | len]
word log-path mode-log in-build-dir end

#arg-free [*, cmd, addr | len] -> [* | cmd]
# Adds the argument and frees the string.
word arg-free
    let a n in a n cmd_arg a n str_free end
end

#args-push [*, cmd | sl] -> [* | cmd]
# Adds the list's strings as arguments.
word args-push
    let sl in
        sl strlist_len upto sl swap strlist_get cmd_arg end
    end
end

#opt-level? [*, addr | len] -> [* | flag]
# -O1, -O2, -O3 (not -O0).
word opt-level?
    let a n in a n "-O" starts_with? a n "-O0" streq not and end
end

#flags-push [*, cmd | cargs] -> [* | cmd]
# Adds --flags' words: without an -O1, -O2 or -O3 for a --fast-build
# program (the compiler refuses both; l2test leaves them out too).
word flags-push
    "--fast-build" strlist_has?
    let fast in
        g_flags @ strlist_len upto
            g_flags @ swap strlist_get
            let a n in
                fast a n opt-level? and not if a n cmd_arg end
            end
        end
    end
end

#env-push [*, cmd | sl] -> [* | cmd]
# Sets the environment variables of the list (NAME, value, ...).
word env-push
    let sl in
        sl strlist_len 2 / upto
            2 *
            let k in sl k strlist_get sl k 1 + strlist_get cmd_env end
        end
    end
end

#mode-args [*, cmd | mode] -> [* | cmd]
word mode-args
    dup Mode.nodce == if drop "--no-dce" cmd_arg ret end
    Mode.lib == if "--artifact" cmd_arg "obj" cmd_arg end
end

#build-cmd [*, i | s] -> [* | cmd]
# Side s's compiler on program i, in its mode (see the top of the file).
word build-cmd
    let i s in
        i s build
        let b:Build in
            s side-cc cmd_new
            i prog-path cmd_arg
            "--emit-asm" cmd_arg "-o" cmd_arg i s "out.asm" in-build-dir arg-free
            "--no-cache" cmd_arg "--temp-dir" cmd_arg i s "tmp" in-build-dir arg-free
            b.mode@ mode-args
            b.cargs@ args-push
            b.cargs@ flags-push
            s side-build cmd_cwd
            "L2_ROOT" s side-build cmd_env
            b.env@ env-push
        end
    end
end

#spawn [*, i, s | fd] -> [* | pid]
# Starts the build, its stdout and stderr the descriptor: its pid, or a
# negative errno.
word spawn
    let i s fd in
        i s build-cmd
        dup g_null @ fd fd cmd_spawn_fds
        swap cmd_free
    end
end

#start [*, i | s] -> [*]
# Starts side s's build of program i in its mode, its output (stdout and
# stderr) going to the mode's log.
word start
    let i s in
        i s build
        let b:Build in
            1 b.state!
            b monotonic_ns Build.start!
            i s build-dir 2dup mkdir_p drop str_free
            i s b.mode@ log-path
            let la ln in
                la ln O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
                la ln str_free
            end
            let fd in
                fd 0 < if fd else i s fd spawn fd close ignore end
                dup 0 < if b swap Build.code! i s ended ret end
                b swap Build.pid!
                g_live @ i 2 * s + da_push g_live!
                1 g_running+!
            end
        end
    end
end

#slurp [*, path | path_len] -> [*, addr | len]
# The file's contents (a new string; empty when it cannot be read), the
# path given (a string) freed.
word slurp
    let p pn in
        p pn file_read not if 2drop 0 strbuf_new strbuf_detach end
        p pn str_free
    end
end

#main-missing? [*, i | s] -> [* | flag]
# Whether the build failed for want of main (emission-main-missing).
word main-missing?
    2dup build Build.mode@ log-path slurp
    let a n in
        a n "emission-main-missing" contains?
        a n str_free
    end
end

#next-mode [*, i | s] -> [* | mode]
# The mode to build again in after a failed build, or -1 (none: the
# failure is the result): a library for a program without main, else the
# default build after --no-dce.
word next-mode
    2dup build Build.mode@
    let i s m in
        m Mode.lib != if i s main-missing? if Mode.lib ret end end
        m Mode.nodce == if Mode.dce ret end
        -1
    end
end

#ended [*, i | s] -> [*]
# Side s's build of program i ended (its code set): it starts again in
# another mode when this one failed and another may not (next-mode); else
# it is done, and the program compared once both sides are.
word ended
    let i s in
        i s build
        let b:Build in
            b.code@ 0 != b.late@ not and if
                i s next-mode
                dup 0 >= if b swap Build.mode! i s start ret end
                drop
            end
            2 b.state!
            i 0 build Build.state@ 2 == i 1 build Build.state@ 2 == and if i compare end
        end
    end
end

#live-index [* | pid] -> [* | j]
# Where the build of that pid is in g_live, or -1.
word live-index
    -1 swap
    let pid in
        g_live @ da_len upto
            let j in
                g_live @ j da_get k-build Build.pid@ pid == if drop j end
            end
        end
    end
end

#reap [*] -> [* | flag]
# Handles a build that ended (1), or 0 when none had.
word reap
    -1 WNOHANG waitpid
    let pid st in
        pid 0 <= if 0 ret end
        pid live-index
        let j in
            j 0 < if 1 ret end
            g_live @ j da_get
            g_live @ j da_swap_remove drop g_live!
            -1 g_running+!
            let k in
                k k-build st exit_code Build.code!
                k 2 / k 2 % ended
            end
        end
        1
    end
end

#check-time [*] -> [*]
# Kills the builds that ran past the time limit (they end as others do).
word check-time
    monotonic_ns
    let now in
        g_live @ da_len upto
            g_live @ swap da_get k-build
            let b:Build in
                b.late@ not now b.start@ - g_timeout @ 1000000000 * > and if
                    1 b.late!
                    b.pid@ SIGKILL kill ignore
                end
            end
        end
    end
end

#stop-all [*] -> [*]
# Interrupted: the builds killed, the run's directory removed, exit 130.
word stop-all
    g_live @ da_len upto g_live @ swap da_get k-build Build.pid@ SIGKILL kill ignore end
    begin -1 0 waitpid ignore 0 <= if break end again
    g_tmp @ g_tmpn @ rm_tree ignore
    "asm_same: interrupted" eputs 130 exit
end

#run-all [*] -> [*]
# Every build, g_jobs at once, in g_order's order.
word run-all
    0
    with next in
        while next @ g_order @ da_len < g_running @ 0 > or do
            g_stop @ if stop-all end
            0 while reap do drop 1 end
            check-time
            while next @ g_order @ da_len < g_running @ g_jobs @ < and do
                g_order @ next @ da_get dup 2 / swap 2 % start
                next next @ 1 + !
            end
            not if 2 sleep_ms end
        end
    end
end

# ---------------------------------------------------------------------------
#  Comparing
# ---------------------------------------------------------------------------

#set-result [*, i, result, addr | len] -> [*]
# Program i's result and the text the report prints for it.
word set-result
    let i r a n in
        i prog
        let p:Prog in r p.result! a p.text! n p.text_len! end
    end
end

#status-line [*, i, what | what_len] -> [* | sb]
# A new buffer holding "WHAT PATH".
word status-line
    let i a n in
        256 strbuf_new a n strbuf_append " " strbuf_append i prog-path strbuf_append
    end
end

#first-mode [*] -> [* | mode]
# The mode a build starts in: Mode.nodce, or Mode.dce with --dce.
word first-mode g_dce @ if Mode.dce else Mode.nodce end end

#mode-text [* | b] -> [*, addr | len]
# How the build was made.
word mode-text
    Build.mode@
    dup Mode.nodce == if drop "with --no-dce" ret end
    dup Mode.lib == if drop "as a library (--artifact obj: it has no main)" ret end
    drop g_dce @ if "the default build" else "without --no-dce (it failed with it)" end
end

#code-text [*, sb | b] -> [* | sb]
# Appends how the build ended: "exit N", the signal's name after a
# code past 128, why it could not start, or the time limit it ran past.
word code-text
    let sb b:Build in
        b.late@ if
            sb "timed out after " strbuf_append g_timeout @ strbuf_append_int "s" strbuf_append ret
        end
        b.code@
        let c in
            c 0 < if sb "could not start: " strbuf_append c strerror strbuf_append ret end
            sb "exit " strbuf_append c strbuf_append_int
            c 128 > c 160 < and if ", " strbuf_append c 128 - signal_name strbuf_append end
        end
    end
end

#cut-line [*, sb, addr | len] -> [* | sb]
# Appends the line, its end cut when it is long.
word cut-line
    dup 200 > if drop 200 strbuf_append "..." strbuf_append else strbuf_append end
end

#indent-lines [*, sb, addr, len, prefix, prefix_len | max] -> [* | sb]
# Appends the text's first MAX lines, each on a line of its own after four
# spaces and the prefix, and "..." when there are more.
word indent-lines
    let sb a n pa pn mx in
        a n rtrim lines
        let ls in
            ls strlist_len mx min upto
                sb "\n    " strbuf_append pa pn strbuf_append ls rot strlist_get cut-line drop
            end
            ls strlist_len mx > if sb "\n    " strbuf_append pa pn strbuf_append "..." strbuf_append drop end
            ls strlist_free
        end
        sb
    end
end

#first-diff [*, a, a_len, b | b_len] -> [* | k]
# The offset of the first byte where the texts differ (the shorter one's
# length when it starts the other).
word first-diff
    let a an b bn in
        an bn min
        let n in
            0
            while dup 4096 + n <= if a over + b 2 pick + 4096 memeq else 0 end do 4096 + end
            while dup n < if a over + u8@ b 2 pick + u8@ == else 0 end do 1 + end
        end
    end
end

#line-start [*, a | k] -> [* | k]
# The offset of the start of the line offset k is in.
word line-start
    let a k in
        k
        while dup 0 > if a over + 1 - u8@ 10 != else 0 end do 1 - end
    end
end

#back-lines [*, a, k | n] -> [* | k]
# The start of the line N lines before the one starting at k (or of the
# text).
word back-lines
    let a k n in
        k
        n upto drop dup 0 > if 1 - a swap line-start end end
    end
end

#lines-end [*, a, a_len, k:ptr | count] -> [* | e]
# The offset after COUNT lines from offset k (or the text's end).
word lines-end
    let a an k c in
        k c
        while dup 0 > 2 pick an < and do
            swap a over + an 2 pick - 10 index_of_byte
            dup 0 < if 2drop drop an 0 else + 1 + swap 1 - end
        end
        drop
    end
end

#diff-lines [*, sb, a, a_len, b | b_len] -> [* | sb]
# Appends where the texts first differ: "@@ line N @@" and a line diff of
# the 40 lines from 3 before that (at most DIFF_LINES of it).
word diff-lines
    let sb a an b bn in
        a a an b bn first-diff line-start
        let k in
            a k 3 back-lines
            let st in
                sb "\n    @@ line " strbuf_append a st 10 count_byte 1 + strbuf_append_int " @@" strbuf_append
                a st + a an st 40 lines-end st -
                b st + b bn st 40 lines-end st -
                3 diff_text
                let da dn in
                    dn 0 == if
                        " (the texts differ at byte " strbuf_append k strbuf_append_int
                        ", in white space at the end of a line or of the text)" strbuf_append
                    else
                        da dn "" DIFF_LINES indent-lines
                    end
                    da dn str_free
                end
            end
        end
    end
end

#db-label? [*, addr | len] -> [* | flag]
# What comes before a line's "db ": its indentation, or a label (with a
# colon and spaces after it).
word db-label?
    trim
    let a n in
        n 0 == if 1 ret end
        a n + 1 - u8@ ':' != if 0 ret end
        a n 32 index_of_byte 0 <
    end
end

#db-line? [*, addr | len] -> [* | flag]
# A line of decimal bytes: "db N, N, ..." after its indentation or a
# label ("S12: db ...", a string's).
word db-line?
    let a n in
        a n "db " index_of
        let k in
            k 0 < if 0 ret end
            a k db-label? not if 0 ret end
            n k - 3 > not if 0 ret end
            1
            n k - 3 - upto
                a k + 3 + + u8@
                dup is_digit? over 44 == or swap 32 == or and
            end
        end
    end
end

#db-char [*, sb | byte] -> [* | sb]
# Appends the byte as db-decode writes it: itself, or \NNN (three decimal
# digits) for one that is not printable, ` and \.
word db-char
    let sb c in
        c 32 < c 126 > or c '`' == or c '\\' == or if
            sb "\\" strbuf_append
            c 100 < if "0" strbuf_append end c 10 < if "0" strbuf_append end
            c strbuf_append_int
        else
            sb c strbuf_append_char
        end
    end
end

#db-decode [*, sb, addr | len] -> [* | sb]
# Appends a db-line? as the text its bytes are: "    db `TEXT`".
word db-decode
    let sb a n in
        a n "db " index_of 3 + 0 0
        with k v any in
            sb a k @ strbuf_append "`" strbuf_append drop
            n k @ - upto
                a k @ + + u8@
                dup is_digit? if
                    '0' - v @ 10 * + v swap ! any 1 !
                else
                    44 == if sb v @ db-char drop v 0 ! any 0 ! end
                end
            end
            any @ if sb v @ db-char drop end
            sb "`" strbuf_append
        end
    end
end

#db-text [*, addr | len] -> [*, addr | len]
# The text with each db-line? written by db-decode (a new string): so
# that --debug's file names, which .debug_line's db bytes hold, are
# normalized as the rest of the text is.
word db-text
    let a n in
        n 16 + strbuf_new 0
        with sb pos in
            while pos @ n < do
                a pos @ + n pos @ - 10 index_of_byte
                dup 0 < if drop n pos @ - end
                let len in
                    a pos @ + len 2dup db-line? if sb @ -rot db-decode drop else sb @ -rot strbuf_append drop end
                    pos @ len + n < if sb @ 10 strbuf_append_char drop end
                    pos pos @ len + 1 + !
                end
            end
            sb @ strbuf_detach
        end
    end
end

#normalize [*, addr, len | s] -> [*, addr | len]
# The text with side s's compiler written <cc>, its tree (and the copy of
# it its builds ran in) <root> and its run directory <tmp>, the bytes of
# its db lines as text first (db-text): a new string, the text given
# freed.
word normalize
    let s in
        2dup db-text 2swap str_free
        s side-cc "<cc>" subst
        s side-build "<root>" subst
        s side-root dup 1 > if "<root>" subst else 2drop end
        s side-dir
        let d dn in d dn "<tmp>" subst d dn str_free end
    end
end

#subst [*, addr, len, old, old_len, new | new_len] -> [*, addr | len]
# replace, the text given freed.
word subst
    let a n o on w wn in
        a n o on w wn replace a n str_free
    end
end

#asm-joint? [* | byte] -> [* | flag]
# A byte that needs no space around it in assembly.
word asm-joint?
    "[]()+-*/,:" rot index_of_byte 0 >=
end

#code-only [*, addr | len] -> [*, addr | len]
# The assembly without its comments (from a ; outside quotes), its blank
# lines and the spaces that mean nothing (at a line's ends and around
# punctuation; other runs of them one space): a new string, the text given
# freed.
word code-only
    let a n in
        n 16 + strbuf_new
        # (at: the byte read; q: the quote it is in, or 0; sp: a space was
        # read since the last byte written; last: that byte, 10 at a line's
        # start)
        0 0 0 10
        with at q sp last in
            while at @ n < do
                a at @ + u8@
                let c in
                    c 10 == if
                        last @ 10 != if 10 strbuf_append_char end
                        q 0 ! sp 0 ! last 10 !
                    elif q @ 0 != if
                        c strbuf_append_char last c !
                        c '\\' == q @ '`' == and at @ 1 + n < and if
                            at @ 1 + at swap !
                            a at @ + u8@ strbuf_append_char
                        elif c q @ == if
                            q 0 !
                        end
                    elif c ';' == if
                        at a at @ + n at @ - 10 index_of_byte dup 0 < if drop n at @ - end at @ + 1 - !
                    elif c 32 <= if
                        sp 1 !
                    else
                        sp @ last @ 10 != and last @ asm-joint? not and c asm-joint? not and if 32 strbuf_append_char end
                        c strbuf_append_char last c ! sp 0 !
                        c '"' == c 39 == or c '`' == or if q c ! end
                    end
                end
                at at @ 1 + !
            end
        end
        a n str_free
        strbuf_detach
    end
end

#label-byte? [* | byte] -> [* | flag]
word label-byte? let c in c is_alnum? c '_' == or c '$' == or c '.' == or end end

#labels-renamed [*, addr | len] -> [*, addr | len]
# The assembly with its labels of blocks (L_NAME_N) named by the order they are
# met in: a new string, the text given freed.
word labels-renamed
    let a n in
        n 16 + strbuf_new 1024 smap_new 0 0 let sb names at seen in
            while at n < do
                a at + u8@ label-byte? if
                    at while dup n < and-if dup a + u8@ label-byte? end do 1 + end let to in
                        a at + to at - let w wn in
                            wn 2 > and-if w u8@ 'L' == end and-if w 1 + u8@ '_' == end if
                                names w wn smap_get rot drop not if
                                    drop seen 1 + seen!
                                    names w wn seen smap_set names!
                                    seen
                                end
                                sb "L_" strbuf_append swap strbuf_append_int drop
                            else sb w wn strbuf_append drop end
                        end
                        to at!
                    end
                else
                    sb a at + u8@ strbuf_append_char drop
                    at 1 + at!
                end
            end
            names smap_free
            a n str_free
            sb strbuf_detach
        end
    end
end

#texts-same? [*, a, a_len, b | b_len] -> [* | flag]
word texts-same?
    let a an b bn in an bn == if a b an memeq else 0 end end
end

#log-head [*, sb, i | s] -> [* | sb]
# Appends the first lines of the output of side s's build of program i
# (normalized), each after the side's name.
word log-head 2dup build Build.mode@ log-head-mode end

#log-head-mode [*, sb, i, s | mode] -> [* | sb]
# log-head, of the build in that mode.
word log-head-mode
    let sb i s m in
        i s m log-path slurp s normalize
        let a n in
            s side-name ": " str_cat
            let pa pn in
                n 0 == if
                    sb "\n    " strbuf_append pa pn strbuf_append "(no output)" strbuf_append drop
                else
                    sb a n pa pn LOG_LINES indent-lines drop
                end
                pa pn str_free
            end
            a n str_free
        end
        sb
    end
end

#same-text [*, i, what | what_len] -> [*, addr | len]
# "same PATH (WHAT)", a new string.
word same-text
    let i a n in
        i "same" status-line " (" strbuf_append a n strbuf_append ")" strbuf_append strbuf_detach
    end
end

#same-text-free [*, i, what | what_len] -> [*, addr | len]
# same-text, WHAT (a string) freed.
word same-text-free
    let i a n in i a n same-text a n str_free end
end

#timed-out [* | i] -> [*]
word timed-out
    let i in
        i Result.diff i "DIFF" status-line ": timed out (after " strbuf_append g_timeout @ strbuf_append_int
        "s) on " strbuf_append
        i 0 build Build.late@ i 1 build Build.late@ and if
            "both sides" strbuf_append
        else
            "the " strbuf_append i 0 build Build.late@ not side-name strbuf_append " side" strbuf_append
        end
        strbuf_detach set-result
    end
end

#modes-differ [* | i] -> [*]
# Both built, but not in the same way: the output of each first build
# that failed.
word modes-differ
    let i in
        i Result.diff i "DIFF" status-line
        ": the old side built it " strbuf_append i 0 build mode-text strbuf_append
        ", the new side " strbuf_append i 1 build mode-text strbuf_append
        2 upto
            let s in
                i s build Build.mode@ first-mode != if i s first-mode log-head-mode end
            end
        end
        strbuf_detach set-result
    end
end

#one-fails [* | i] -> [*]
word one-fails
    let i in
        i 0 build Build.code@ 0 == if 1 else 0 end
        let s in
            i Result.diff i "DIFF" status-line ": fails only on the " strbuf_append s side-name strbuf_append
            " side (" strbuf_append i s build code-text ")" strbuf_append
            i s log-head
            strbuf_detach set-result
        end
    end
end

#both-fail [* | i] -> [*]
# Both failed: the same when in the same mode, with the same exit code and
# the same output.
word both-fail
    let i in
        i 0 build i 1 build
        let bo:Build bw:Build in
            bo.mode@ bw.mode@ == bo.code@ bw.code@ == and not if
                i Result.diff i "DIFF" status-line ": fails on both sides, differently (old: " strbuf_append
                bo code-text ", " strbuf_append bo mode-text strbuf_append "; new: " strbuf_append
                bw code-text ", " strbuf_append bw mode-text strbuf_append ")" strbuf_append
                i 0 log-head i 1 log-head
                strbuf_detach set-result ret
            end
            i 0 bo.mode@ log-path slurp 0 normalize
            i 1 bw.mode@ log-path slurp 1 normalize
            let a an b bn in
                a an b bn texts-same? if
                    i Result.same
                    i 64 strbuf_new "fails on both sides alike: " strbuf_append bo code-text strbuf_detach
                    same-text-free set-result
                else
                    i Result.diff i "DIFF" status-line ": fails on both sides (" strbuf_append bo code-text
                    "), with different output" strbuf_append
                    a an b bn diff-lines strbuf_detach set-result
                end
                a an str_free b bn str_free
            end
        end
    end
end

#messages-same? [* | i] -> [* | flag]
# Both built (--messages): whether the compiler's output is the same on
# both sides (normalized); when not, the result says how.
word messages-same?
    let i in
        i 0 i 0 build Build.mode@ log-path slurp 0 normalize
        i 1 i 1 build Build.mode@ log-path slurp 1 normalize
        let a an b bn in
            a an b bn texts-same?
            dup not if
                i Result.diff i "DIFF" status-line ": the same assembly, different messages" strbuf_append
                a an b bn diff-lines strbuf_detach set-result
            end
            a an str_free b bn str_free
        end
    end
end

#compare-asm [* | i] -> [*]
# Both built: the same when in the same mode and their assembly is.
word compare-asm
    let i in
        i 0 build Build.mode@ i 1 build Build.mode@ != if i modes-differ ret end
        i 0 "out.asm" in-build-dir slurp i 1 "out.asm" in-build-dir slurp
        2over 2over texts-same? not if
            2swap 0 normalize 2swap 1 normalize
            g_code @ if code-only 2swap code-only 2swap end
            g_labels @ if labels-renamed 2swap labels-renamed 2swap end
        end
        let a an b bn in
            a an b bn texts-same? if
                g_messages @ if i messages-same? not if a an str_free b bn str_free ret end end
                i Result.same i i 0 build mode-text same-text set-result
            else
                i Result.diff i "DIFF" status-line a an b bn diff-lines strbuf_detach set-result
            end
            a an str_free b bn str_free
        end
    end
end

#verdict [* | i] -> [*]
# Program i's result, once both sides are built.
word verdict
    let i in
        i 0 build Build.late@ i 1 build Build.late@ or if i timed-out ret end
        i 0 build Build.code@ 0 == i 1 build Build.code@ 0 == and if i compare-asm ret end
        i 0 build Build.code@ 0 == i 1 build Build.code@ 0 == or if i one-fails ret end
        i both-fail
    end
end

#tidy [* | i] -> [*]
# Removes the program's builds unless it differs.
word tidy
    let i in
        i prog Prog.result@ Result.diff == if ret end
        2 upto i swap build-dir 2dup rm_tree ignore str_free end
    end
end

#flush [*] -> [*]
# Prints the results decided, in the programs' order, up to the first
# one not decided yet: each that differs, and with -v every one.
word flush
    while g_next @ g_n @ < if g_next @ prog Prog.result@ 0 != else 0 end do
        g_next @ prog
        let p:Prog in
            p.result@ Result.diff == g_verbose @ or if p.text@ p.text_len@ puts end
        end
        1 g_next+!
    end
end

#compare [* | i] -> [*]
word compare dup verdict tidy flush end

# ---------------------------------------------------------------------------
#  The copies of the trees
# ---------------------------------------------------------------------------
#
# A program may hold its source's absolute path (stdlib/test.sl's checks
# name their place by it: a string, and its length an operand), so trees
# at other paths would build other code.  Each tree is copied, its build
# outputs and hidden entries at the top (build/, bin/, .git, ...) left
# out, to TMP/old-tree and TMP/new-tree, paths of the same length, where
# its builds run: the paths in the assembly then differ in their bytes
# only, which normalize writes <root>.

#skip-top? [*, name | name_len] -> [* | flag]
# An entry of a tree's top that its copy leaves out.
word skip-top?
    let a n in a n "." starts_with? a n "build" streq or a n "bin" streq or end
end

#copy-link [*, from, from_len, to | to_len] -> [*]
# Makes TO a symbolic link with FROM's target.
word copy-link
    4097 alloc
    with f fn t tn buf in
        f @ fn @ str_copy drop buf @ 4096 syscall.readlink
        dup 0 > if
            drop buf @ t @ tn @ str_copy drop syscall.symlink drop
        else
            drop
        end
        buf @ 4097 free
    end
end

#copy-entry [*, from, from_len, to, to_len | type] -> [*]
# Copies a directory (all of it), a file or a symbolic link.
word copy-entry
    with f fn t tn ty in
        ty @ DT_UNKNOWN == if
            f @ fn @ is_symlink? if DT_LNK elif f @ fn @ is_dir? if DT_DIR else DT_REG end
            ty swap !
        end
        ty @ DT_LNK == if f @ fn @ t @ tn @ copy-link ret end
        ty @ DT_DIR == if f @ fn @ t @ tn @ 0 copy-tree ret end
        ty @ DT_REG == if f @ fn @ t @ tn @ copy_file ignore end
    end
end

#copy-tree [*, from, from_len, to, to_len | top] -> [*]
# Copies the directory's entries into TO (made), at a tree's top (top 1)
# without skip-top?'s.
word copy-tree
    with f fn t tn top in
        t @ tn @ mkdir_p drop
        f @ fn @ listdir
        dup 0 < if drop ret end
        with dl in
            dl @ dl_len upto
                with i in
                    dl @ i @ dl_name
                    with na nn in
                        top @ na @ nn @ skip-top? and not if
                            f @ fn @ na @ nn @ path_join t @ tn @ na @ nn @ path_join
                            let sa sn da dn in
                                sa sn da dn dl @ i @ dl_type copy-entry
                                sa sn str_free da dn str_free
                            end
                        end
                    end
                end
            end
            dl @ dl_free
        end
    end
end

#stage [* | s] -> [*, addr | len]
# Copies side s's tree to TMP/SIDE-tree: its path (a new string).
word stage
    let s in
        g_tmp @ g_tmpn @ s side-name "-tree" str_cat path_join
        2dup s side-root 2swap 1 copy-tree
    end
end

#set-builds [*] -> [*]
# Where the builds run: copies of the trees, unless they are one tree or
# --in-place.
word set-builds
    g_root0 @ g_root0n @ g_build0n! g_build0!
    g_root1 @ g_root1n @ g_build1n! g_build1!
    g_in_place @ g_root0 @ g_root0n @ g_root1 @ g_root1n @ streq or if ret end
    0 stage g_build0n! g_build0!
    1 stage g_build1n! g_build1!
end

# ---------------------------------------------------------------------------
#  main
# ---------------------------------------------------------------------------

#on-stop [* | sig] -> [*]
word on-stop drop 1 g_stop! end
callback void on-stop(int sig)

#int-option [*, ap, name, name_len | default] -> [* | n]
# An option's number, or the default; a usage error for one that is no
# number.
word int-option
    let ap na nn d in
        ap na nn ap_get not if 2drop d ret end
        parse_int not if drop "--" na nn str_cat " takes a number" str_cat usage-error end
    end
end

#new-programs [* | sl] -> [*]
# The programs' records and their builds: each side's options read; a
# program in one tree only differs, one whose .meta.json skips it is
# skipped.
word new-programs
    let sl in
        sl strlist_len g_n!
        g_n @ Prog.size * 1 max alloc g_progs!
        g_n @ 2 * Build.size * 1 max alloc g_builds!
        g_n @ upto
            let i in
                i prog sl i strlist_get
                let p:Prog a n in a p.path! n p.path_len! end
                2 upto
                    let s in
                        i s read-meta
                        i s build first-mode Build.mode!
                    end
                end
                2 upto
                    let s in
                        i s build Build.found@ not i prog Prog.result@ 0 == and if
                            i Result.diff i "DIFF" status-line ": not in the " strbuf_append
                            s side-name strbuf_append " tree" strbuf_append strbuf_detach set-result
                        end
                    end
                end
                i 0 build Build.skip@ i 1 build Build.skip@ or i prog Prog.result@ 0 == and if
                    i Result.skip i "skip" status-line " (its .meta.json skips it)" strbuf_append
                    strbuf_detach set-result
                end
            end
        end
    end
end

#build-order [*] -> [*]
# g_order: both builds of each program still to compare, the programs of
# a large source (100 KB or more: selfhost/l2s.sl, tools/lev.sl, ...)
# first, as they take the longest.
word build-order
    g_n @ 2 * 1 max da_new g_order!
    2 upto
        let pass in
            g_n @ upto
                let i in
                    i prog Prog.result@ 0 == if
                        g_root0 @ g_root0n @ i prog-path path_join 2dup file_size -rot str_free
                        100000 >= pass 0 == == if
                            g_order @ i 2 * da_push i 2 * 1 + da_push g_order!
                        end
                    end
                end
            end
        end
    end
end

#list-programs [*] -> [*]
# --list: each program and its options (the old side's).
word list-programs
    g_n @ upto
        let i in
            256 strbuf_new i prog-path strbuf_append
            i 0 build Build.cargs@
            let sl in
                sl strlist_len upto swap 32 strbuf_append_char swap sl swap strlist_get strbuf_append_shell_quoted end
            end
            i prog Prog.result@ Result.diff == if "  (in one tree only)" strbuf_append end
            dup strbuf_str puts strbuf_free
        end
    end
end

#count [* | result] -> [* | n]
# The programs of that result.
word count
    0 swap
    let r in g_n @ upto prog Prog.result@ r == if 1 + end end end
end

#built? [* | i] -> [* | flag]
# Whether both sides built program i (each in its last mode).
word built?
    let i in
        i 0 build Build.state@ 2 == i 1 build Build.state@ 2 == and
        i 0 build Build.code@ 0 == and i 1 build Build.code@ 0 == and
    end
end

#both-in? [*, i | mode] -> [* | flag]
# Whether both sides built program i in that mode.
word both-in?
    let i m in
        i built? i 0 build Build.mode@ m == and i 1 build Build.mode@ m == and
    end
end

#library? [* | i] -> [* | flag]
word library? Mode.lib both-in? end

#fell-back? [* | i] -> [* | flag]
# Built without --no-dce as it failed with it.
word fell-back? Mode.dce both-in? g_dce @ not and end

#failed-alike? [* | i] -> [* | flag]
# The same as neither side built it.
word failed-alike?
    dup prog Prog.result@ Result.same == swap built? not and
end

#tally [* | fn] -> [* | n]
# The programs i for which fn [* | i] -> [* | flag] gives 1.
word tally
    0 swap
    with fn in g_n @ upto fn @ call if 1 + end end end
end

#summary [* | start] -> [*]
# The counts, and how long the run took.
word summary
    let t0 in
        256 strbuf_new Result.same count strbuf_append_int " same, " strbuf_append
        Result.diff count strbuf_append_int " differ, " strbuf_append
        Result.skip count strbuf_append_int " skipped in " strbuf_append
        monotonic_ns t0 - 50000000 + 100000000 / 1 strbuf_append_fixed "s" strbuf_append
        &library? tally &fell-back? tally &failed-alike? tally
        let nlib nfb nfail in
            nlib nfb or nfail or if
                "\n(" strbuf_append
                nlib if nlib strbuf_append_int " built as libraries, having no main" strbuf_append end
                nlib nfb nfail or and if "; " strbuf_append end
                nfb if nfb strbuf_append_int " without --no-dce, which fails for them" strbuf_append end
                nfb nfail and if "; " strbuf_append end
                nfail if nfail strbuf_append_int " failing on both sides alike" strbuf_append end
                ")" strbuf_append
            end
        end
        dup strbuf_str puts strbuf_free
    end
end

word main
    monotonic_ns
    let t0 in
        "asm_same" "Builds programs with --emit-asm on two sides (trees, compilers) and checks that the assembly is the same.\nPROGRAM...: files or directories relative to the trees (default: the corpus, the tools, libs/, stdlib/, selfhost/l2s.sl)." ap_new
        "old" 0 "the side compared with: a tree (built by DIR/selfhost/l2s) or a compiler (on --tree's sources)" ap_option
        "new" 0 "the side checked, as --old" ap_option
        "old-cc" 0 "the compiler of --old's tree (or of --tree's, without --old)" ap_option
        "new-cc" 0 "the compiler of --new's tree" ap_option
        "tree" 0 "the sources of a side named by its compiler (default: the working directory)" ap_option
        "jobs" 'j' "builds at once (default: the CPUs)" ap_option
        "flags" 0 "more compiler options for every build (split at spaces)" ap_option
        "dce" 0 "build without --no-dce: compare only the words main reaches" ap_flag
        "in-place" 0 "build in the trees, not in copies of them (a program holding its source's path then differs)" ap_flag
        "messages" 0 "compare the compiler's output of the builds that succeed too (its warnings and notes)" ap_flag
        "code" 0 "compare the instructions and the data alone: comments and spacing are no difference" ap_flag
        "labels" 0 "compare the labels of blocks (L_NAME_N) by the order they come in, not by their names" ap_flag
        "timeout" 0 "seconds a build may take (default: 120)" ap_option
        "verbose" 'v' "print every program and its result" ap_flag
        "list" 0 "print the programs and their options; build nothing" ap_flag
        dup ap_parse
        dup AP_HELP == if drop ap_free 0 ret end
        AP_OK != if ap_free 2 ret end
        let ap in
            ap set-sides
            ap "jobs" cpu_count int-option 1 max g_jobs!
            ap "timeout" 120 int-option 1 max g_timeout!
            ap "verbose" ap_flag? g_verbose!
            ap "dce" ap_flag? g_dce!
            ap "in-place" ap_flag? g_in_place!
            ap "messages" ap_flag? g_messages!
            ap "code" ap_flag? g_code!
            ap "labels" ap_flag? g_labels!
            ap "flags" "" ap_get_or split_ws g_flags!
            ap program-set new-programs
            ap "list" ap_flag? if list-programs 0 ret end
            "asm_same." scratch_dir if "cannot make a temporary directory" usage-error end
            2dup realpath if 2drop else 2swap str_free end
            g_tmpn! g_tmp!
            set-builds
            "/dev/null" O_RDONLY O_CLOEXEC bor 0 open_file g_null!
            16 da_new g_live!
            SIGINT on-stop.cb signal_handle ignore SIGTERM on-stop.cb signal_handle ignore
            build-order
            flush
            run-all
            flush
            t0 summary
            Result.diff count
            2 upto
                let s in
                    s side-build s side-root streq not if s side-build rm_tree ignore end
                end
            end
            dup if
                "the programs that differ are kept in " g_tmp @ g_tmpn @ str_cat
                ": old/PATH/ and new/PATH/ (out.asm, and the compiler's output in *.log)" str_cat puts
            else
                g_tmp @ g_tmpn @ rm_tree ignore
            end
            0 != if 1 else 0 end
        end
    end
end
