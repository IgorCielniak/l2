# test - the whole test suite: every suite of the matrix, with l2s
# (bin/test, built by ./build.sh).
#
#   ./build.sh && ./bin/test                  # everything
#   ./bin/test -j 4                           # 4 suites at once
#   ./bin/test --only selfhost --only lints   # some suites (the builds run)
#   ./bin/test --changed                      # what a change since the last pass can make fail
#   ./bin/test --list                         # the planned commands
#
# It keeps itself current: when tools/matrix/testsuite.sl, a stdlib file or
# selfhost/l2s is newer than the program, it compiles itself again (with
# selfhost/l2s, into its own path) and runs the new program with the same
# arguments.  Then ./build.sh brings l2s (to its fixed point, from the
# seed), the libraries, the tools and build/l2matrix up to date (--no-build
# skips it), and the matrix runs: build/l2matrix.  The other options (-j
# N, --only TEXT, --changed, --no-cache, --timeout S, --list, -v) are the matrix's, passed to it;
# --target l2s is taken and changes nothing.
# The exit status is 0 when every suite passed, 1 when one did not, 2 for
# a wrong option.

import stdlib.sl
import fmt.sl
import str.sl
import fs.sl
import process.sl
import time.sl
import lang/is.sl

global t_root               # the repository (the directory above bin/), a string
global t_root_n
global t_exe                # this program's file, a string
global t_exe_n
global t_targets:List(str)  # the compilers whose matrix runs (l2s)
global t_pass:List(str)     # the options passed to the matrix
global t_build              # 0 for --no-build

# A path in the repository (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word root-path t_root @ t_root_n @ 2swap path_join end

# This program's file and the repository: the directory above its own
# (bin/test), or the current one when that has no tools/matrix/testsuite.sl.
[*] -> [*]
word set-paths
    "/proc/self/exe" realpath
    if
        2drop "bin/test" str_copy
    end
    2dup t_exe_n! t_exe!
    path_dir path_dir
    2dup "tools/matrix/testsuite.sl" path_join is_file? not if 2drop "." end
    t_root_n! t_root!
end

# The modification time of the newest stdlib/*.sl, in nanoseconds (0
# without any).
[*] -> [* | ns:int]
word newest-stdlib
    "stdlib" root-path listdir ignore
    0
    let dl newest in
        dl dl_len for j in
            j dl swap dl_name
            2dup ".sl" ends_with? if
                "stdlib/" 2swap str_cat let name:str in
                    name root-path let file:str in file file_mtime_ns ignore newest max newest! file str_free end
                    name str_free
                end
            else
                2drop
            end
        end
        dl dl_free
        newest
    end
end

# Whether tools/matrix/testsuite.sl, a stdlib file or selfhost/l2s is newer than
# this program.
[*] -> [* | bool]
word stale?
    t_exe @ t_exe_n @ file_mtime_ns ignore
    let built in
        "tools/matrix/testsuite.sl" root-path file_mtime_ns ignore built >
        newest-stdlib built > or
        "selfhost/l2s" root-path file_mtime_ns ignore built > or
    end
end

# How many times this run has compiled itself already (L2_TEST_REBUILT).
[*] -> [* | n:int]
word generation
    "L2_TEST_REBUILT" getenv not if 2drop 0 ret end
    parse_int not if drop 0 end
end

# Runs this program again (its new build), with the same arguments and
# L2_TEST_REBUILT set to N; returns only when it cannot, exiting 1.
[* | n:int] -> [*]
word rerun
    let n in
        t_exe @ t_exe_n @ cmd_new
        argc 1 > if
            argc 1 - for j in j 1 + arg cmd_arg end
        end
        "L2_TEST_REBUILT" n int>str cmd_env
        cmd_exec
        "test: cannot run the new build of bin/test (" rot as int int>str str_cat ")" str_cat eputs
        1 exit
    end
end

# When the program is older than its sources: compiles itself again with
# selfhost/l2s into its own path and runs the new program.  Exits 1 when the
# compile fails; does nothing more after two rebuilds in a row.
[*] -> [*]
word rebuild-self
    "selfhost/l2s" root-path is_file? not if ret end
    stale? not if ret end
    generation
    let gen in
        gen 2 >= if
            "test: tools/matrix/testsuite.sl is still newer than bin/test after two builds; going on" eputs
            ret
        end
        "[test] tools/matrix/testsuite.sl or what it is built with changed: building bin/test again" puts
        t_exe @ t_exe_n @ ".new" str_cat
        let na nn in
            "selfhost/l2s" root-path cmd_new "tools/matrix/testsuite.sl" cmd_arg "--no-cache" cmd_arg
            "--temp-dir" cmd_arg "build/tools" cmd_arg "-o" cmd_arg na nn cmd_arg
            t_root @ t_root_n @ cmd_cwd
            cmd_run 0 != if "test: building bin/test failed" eputs 1 exit end
            na nn t_exe @ t_exe_n @ rename if
                "test: cannot replace " t_exe @ t_exe_n @ str_cat eputs 1 exit
            end
        end
        gen 1 + rerun
    end
end

[*] -> [*]
word usage
    "usage: bin/test [--target l2s] [--no-build] [MATRIX OPTIONS]" puts
    "  --target l2s the compiler whose matrix runs: l2s, the only one" puts
    "  --no-build   do not run ./build.sh first" puts
    "  -j N, --only TEXT, --changed, --no-cache, --timeout S, --list, -v: the matrix's (build/l2matrix --help)" puts
end

# --target's value: l2s.  Exits 2 for another.
[*, addr:ptr | len:int] -> [*]
word set-target
    let ta tn in
        ta tn "l2s" streq not if
            "test: --target is l2s, the only one" eputs 2 exit
        end
        strlist_new ta tn str_copy strlist_push t_targets!
    end
end

# This program's options taken out; the others kept for the matrix.
[*] -> [*]
word parse-args
    1 t_build!
    strlist_new t_pass!
    "l2s" set-target
    1
    let i in
        while i argc < do
            i arg
            let aa an in
                aa an is? ["-h" | "--help"] if usage 0 exit end
                aa an "--no-build" streq if
                    0 t_build!
                elif aa an "--target" streq if
                    i 1 + argc >= if "test: --target takes a value" eputs 2 exit end
                    1 i+! i arg set-target
                elif aa an "--target=" starts_with? if
                    aa 9 + an 9 - set-target
                else
                    t_pass@ aa an strlist_push t_pass!
                end
            end
            1 i+!
        end
    end
end

# ./build.sh, with its output; exits 1 when it fails.
[*] -> [*]
word build
    "build.sh" root-path cmd_new t_root @ t_root_n @ cmd_cwd
    cmd_run 0 != if "test: ./build.sh failed" eputs 1 exit end
end

# The matrix for the compiler, with the passed options: its exit status.
[*, target:ptr | target_len:int] -> [* | code:int]
word run-matrix
    let ta tn in
        cr
        "[test] the matrix with " write_buf ta tn puts
        "build/l2matrix" root-path cmd_new
        t_pass@ strlist_len for j in j t_pass@ swap strlist_get cmd_arg end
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
        # (build.sh may have built l2s again, and with it bin/test)
        rebuild-self
    end
    monotonic_ns
    strlist_new
    let start results in
        t_targets@ strlist_len for j in
            j t_targets@ swap strlist_get
            2dup run-matrix
            let ta tn code in
                code 0 == if ta tn " passed" str_cat else ta tn code "%s FAILED (exit %d)" sprintf end
                results -rot strlist_push results!
            end
        end
        cr
        "[test] summary" puts
        results strlist_len for j in
            j "  " write_buf results swap strlist_get puts
        end
        "  in " write_buf monotonic_ns start - 1000000000 / puti "s" puts
        0 results strlist_len for j in
            j results swap strlist_get " passed" ends_with? not or
        end
    end
end
