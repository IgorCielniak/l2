# test - the whole test suite: every suite of the matrix, with l2c and
# with l2s (bin/test, built by ./build.sh).
#
#   ./build.sh && ./bin/test                  # everything, both compilers
#   ./bin/test --target l2s -j 4              # l2s's matrix alone
#   ./bin/test --only selfhost --only lints   # some suites (the builds run)
#   ./bin/test --list                         # the planned commands
#
# It keeps itself current: when tools/testsuite.sl, a stdlib file or
# build/l2c is newer than the program, it compiles itself again (with
# build/l2c, into its own path) and runs the new program with the same arguments.  Then
# ./build.sh brings l2c, l2s (to its fixed point), the libraries, the tools
# and build/l2matrix up to date (--no-build skips it), and the matrix runs
# for each compiler: build/l2matrix, then build/l2matrix --target l2s.
# The other options (-j N, --only TEXT, --timeout S, --list, -v) are the
# matrix's, passed to each run.  The exit status is 0 when every suite of
# every run passed, 1 when one did not, 2 for a wrong option.

import stdlib.sl
import str.sl
import fs.sl
import process.sl
import time.sl

global t_root      # the repository (the directory above bin/), a string
global t_root_n
global t_exe       # this program's file, a string
global t_exe_n
global t_targets   # the compilers whose matrix runs (a string list)
global t_pass      # the options passed to the matrix (a string list)
global t_build     # 0 for --no-build

#root-path [*, addr | len] -> [*, addr | len]
# A path in the repository (a new string).
word root-path t_root @ t_root_n @ 2swap path_join end

#set-paths [*] -> [*]
# This program's file and the repository: the directory above its own
# (bin/test), or the current one when that has no tools/testsuite.sl.
word set-paths
    "/proc/self/exe" realpath
    if
        2drop "bin/test" str_copy
    end
    2dup t_exe_n swap ! t_exe swap !
    path_dir path_dir
    2dup "tools/testsuite.sl" path_join is_file? not if 2drop "." end
    t_root_n swap ! t_root swap !
end

#newest-stdlib [*] -> [* | ns]
# The modification time of the newest stdlib/*.sl, in nanoseconds (0
# without any).
word newest-stdlib
    "stdlib" root-path listdir
    dup 0 < if drop 0 ret end
    0
    with dl newest in
        dl @ dl_len upto
            dl @ swap dl_name
            2dup ".sl" ends_with? if
                "stdlib" root-path 2swap path_join file_mtime_ns
                newest @ max newest swap !
            else
                2drop
            end
        end
        dl @ dl_free
        newest @
    end
end

#stale? [*] -> [* | flag]
# Whether tools/testsuite.sl, a stdlib file or build/l2c is newer than
# this program.
word stale?
    t_exe @ t_exe_n @ file_mtime_ns
    with built in
        "tools/testsuite.sl" root-path file_mtime_ns built @ >
        newest-stdlib built @ > or
        "build/l2c" root-path file_mtime_ns built @ > or
    end
end

#generation [*] -> [* | n]
# How many times this run has compiled itself already (L2_TEST_REBUILT).
word generation
    "L2_TEST_REBUILT" getenv not if 2drop 0 ret end
    parse_int not if drop 0 end
end

#rerun [* | n] -> [*]
# Runs this program again (its new build), with the same arguments and
# L2_TEST_REBUILT set to N; returns only when it cannot, exiting 1.
word rerun
    with n in
        t_exe @ t_exe_n @ cmd_new
        argc 1 > if
            argc 1 - upto 1 + arg cmd_arg end
        end
        "L2_TEST_REBUILT" n @ int>str cmd_env
        cmd_exec
        "test: cannot run the new build of bin/test (" swap int>str str_cat ")" str_cat eputs
        1 exit
    end
end

#rebuild-self [*] -> [*]
# When the program is older than its sources: compiles itself again with
# build/l2c into its own path and runs the new program.  Exits 1 when the
# compile fails; does nothing more after two rebuilds in a row.
word rebuild-self
    "build/l2c" root-path is_file? not if ret end
    stale? not if ret end
    generation
    with gen in
        gen @ 2 >= if
            "test: tools/testsuite.sl is still newer than bin/test after two builds; going on" eputs
            ret
        end
        "[test] tools/testsuite.sl or what it is built with changed: building bin/test again" puts
        t_exe @ t_exe_n @ ".new" str_cat
        with na nn in
            "build/l2c" root-path cmd_new "tools/testsuite.sl" cmd_arg "--no-cache" cmd_arg
            "--temp-dir" cmd_arg "build/tools" cmd_arg "-o" cmd_arg na @ nn @ cmd_arg
            t_root @ t_root_n @ cmd_cwd
            cmd_run 0 != if "test: building bin/test failed" eputs 1 exit end
            na @ nn @ t_exe @ t_exe_n @ rename 0 < if
                "test: cannot replace " t_exe @ t_exe_n @ str_cat eputs 1 exit
            end
        end
        gen @ 1 + rerun
    end
end

#usage [*] -> [*]
word usage
    "usage: bin/test [--target l2c|l2s|both] [--no-build] [MATRIX OPTIONS]" puts
    "  --target T   whose matrix runs: l2c, l2s or both (default: both)" puts
    "  --no-build   do not run ./build.sh first" puts
    "  -j N, --only TEXT, --timeout S, --list, -v: the matrix's (build/l2matrix --help)" puts
end

#set-target [*, addr | len] -> [*]
# --target's value: l2c, l2s or both.  Exits 2 for another.
word set-target
    with ta tn in
        strlist_new
        ta @ tn @ "both" streq if "l2c" strlist_push "l2s" strlist_push t_targets swap ! ret end
        ta @ tn @ "l2c" streq ta @ tn @ "l2s" streq or not if
            "test: --target is l2c, l2s or both" eputs 2 exit
        end
        ta @ tn @ str_copy strlist_push t_targets swap !
    end
end

#parse-args [*] -> [*]
# This program's options taken out; the others kept for the matrix.
word parse-args
    t_build 1 !
    strlist_new t_pass swap !
    "both" set-target
    1
    with i in
        while i @ argc < do
            i @ arg
            with aa an in
                aa @ an @ "-h" streq aa @ an @ "--help" streq or if usage 0 exit end
                aa @ an @ "--no-build" streq if
                    t_build 0 !
                else aa @ an @ "--target" streq if
                    i @ 1 + argc >= if "test: --target takes a value" eputs 2 exit end
                    i i @ 1 + ! i @ arg set-target
                else aa @ an @ "--target=" starts_with? if
                    aa @ 9 + an @ 9 - set-target
                else
                    t_pass @ aa @ an @ strlist_push t_pass swap !
                end
            end
            i i @ 1 + !
        end
    end
end

#build [*] -> [*]
# ./build.sh, with its output; exits 1 when it fails.
word build
    "bash" cmd_new "build.sh" root-path cmd_arg t_root @ t_root_n @ cmd_cwd
    cmd_run 0 != if "test: ./build.sh failed" eputs 1 exit end
end

#run-matrix [*, target | target_len] -> [* | code]
# The matrix for the compiler, with the passed options: its exit status.
word run-matrix
    with ta tn in
        cr
        "[test] the matrix with " write_buf ta @ tn @ puts
        "build/l2matrix" root-path cmd_new "--target" cmd_arg ta @ tn @ cmd_arg
        t_pass @ strlist_len upto t_pass @ swap strlist_get cmd_arg end
        t_root @ t_root_n @ cmd_cwd
        cmd_run
    end
end

word main
    set-paths
    parse-args
    rebuild-self
    t_build @ if
        build
        # (build.sh may have built l2c again, and with it bin/test)
        rebuild-self
    end
    monotonic_ns
    strlist_new
    with start results in
        t_targets @ strlist_len upto
            t_targets @ swap strlist_get
            2dup run-matrix
            with ta tn code in
                results @ ta @ tn @
                code @ 0 == if " passed" else " FAILED (exit " code @ int>str str_cat ")" str_cat end
                str_cat strlist_push results swap !
            end
        end
        cr
        "[test] summary" puts
        results @ strlist_len upto
            "  " write_buf results @ swap strlist_get puts
        end
        "  in " write_buf monotonic_ns start @ - 1000000000 / puti "s" puts
        0 results @ strlist_len upto
            results @ swap strlist_get " passed" ends_with? not or
        end
    end
end
