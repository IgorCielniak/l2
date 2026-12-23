# Compiles every test program with build/asan/l2c (make asan: AddressSanitizer
# and UBSan) and reports each sanitizer finding with the program that caused
# it.
#
#   build/sanitize_sweep [--leaks] [FILE...]
#
# The programs are tests/**/*.sl (each with the compile_args of its
# .meta.json) and tools/diagnostic_cases/*.sl, or the files given; they
# compile CPU count at a time.  Without --leaks, leak reports are off
# (ASAN_OPTIONS=detect_leaks=0): the compiler frees little before it exits,
# on purpose.  Exits 1 on findings, 2 without build/asan/l2c.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import json.sl
import threads.sl

global sw_root     # the repository, the directory above build/
global sw_root_n
global sw_files    # the programs (absolute paths, a string list)
global sw_args     # their compile arguments (a string list each)
global sw_found    # tests/'s .sl files, as walk finds them

#set-root [*] -> [*]
# The repository: the directory above build/, where the executable is.
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    sw_root_n swap ! sw_root swap !
end

#root-path [*, rel | rel_len] -> [*, addr | len]
# A path in the repository (a new string).
word root-path sw_root @ sw_root_n @ 2swap path_join end

#visit [*, path, path_len | type] -> [*]
# walk's callback: keeps a .sl file (a copy of its path).
word visit
    DT_REG != if 2drop ret end
    2dup ".sl" ends_with? if
        str_copy sw_found @ -rot strlist_push sw_found swap !
    else
        2drop
    end
end

#compile-args [*, path | path_len] -> [* | sl]
# The compile_args of the program's .meta.json (none without one).
word compile-args
    strlist_new
    with pa pn sl in
        pa @ pn @ 3 - ".meta.json" str_cat
        2dup file_read
        with ma mn ok in
            str_free
            ok @ not if sl @ ret end
            ma @ mn @ json_parse
            dup 0 == if drop sl @ ret end
            dup "compile_args" json_get
            with meta ca in
                ca @ if
                    ca @ json_len upto
                        ca @ swap json_at json_str str_copy sl @ -rot strlist_push sl swap !
                    end
                end
            end
        end
        sl @
    end
end

#add-program [*, path, path_len | args] -> [*]
word add-program
    with pa pn args in
        sw_files @ pa @ pn @ strlist_push sw_files swap !
        sw_args @ args @ da_push sw_args swap !
    end
end

#programs [*] -> [*]
# tests/**/*.sl, then tools/diagnostic_cases/*.sl, each sorted.
word programs
    strlist_new sw_found swap !
    "tests" root-path q( visit ) walk drop
    sw_found @ strlist_sort
    with sl in
        sl @ strlist_len upto
            sl @ swap strlist_get 2dup compile-args add-program
        end
    end
    "tools/diagnostic_cases" root-path
    with da dn in
        da @ dn @ listdir
        dup 0 < if drop ret end
        strlist_new
        with dl sl in
            dl @ dl_len upto
                dl @ swap dl_name
                2dup ".sl" ends_with? if
                    da @ dn @ 2swap path_join sl @ -rot strlist_push sl swap !
                else
                    2drop
                end
            end
            sl @ strlist_sort
            dup strlist_len upto
                over swap strlist_get strlist_new add-program
            end
            drop
        end
    end
end

#job [*, i, tmp, tmp_len | leaks] -> [* | pid]
# Starts program i's compile: its stderr to TMP/I/err, its build in
# TMP/I/.
word job
    with i ta tn leaks in
        ta @ tn @ i @ int>str path_join
        with da dn in
            da @ dn @ mkdir_p drop
            sw_files @ i @ strlist_get
            with pa pn in
                "build/asan/l2c" root-path cmd_new pa @ pn @ cmd_arg "--no-cache" cmd_arg
                "--temp-dir" cmd_arg da @ dn @ "t" path_join cmd_arg
                "-o" cmd_arg da @ dn @ pa @ pn @ path_stem path_join cmd_arg
                sw_args @ i @ da_get
                with args in
                    args @ strlist_len upto args @ swap strlist_get cmd_arg end
                end
                pa @ pn @ path_dir cmd_cwd
                "NO_COLOR" "1" cmd_env
                "ASAN_OPTIONS" leaks @ if "detect_leaks=1:halt_on_error=0" else "detect_leaks=0:halt_on_error=0" end
                cmd_env
                "UBSAN_OPTIONS" "print_stacktrace=1:halt_on_error=0" cmd_env
                da @ dn @ "err" path_join O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 420 open_file
                "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file
                with cmd efd nfd in
                    cmd @ nfd @ nfd @ efd @ cmd_spawn_fds
                    efd @ close drop nfd @ close drop
                    cmd @ cmd_free
                end
            end
        end
    end
end

#run-all [*, tmp, tmp_len | leaks] -> [*]
# Every program's compile, CPU count at a time.
word run-all
    with ta tn leaks in
        cpu_count 0 0
        with jobs next running in
            while next @ sw_files @ strlist_len < running @ 0 > or do
                next @ sw_files @ strlist_len < running @ jobs @ < and if
                    next @ ta @ tn @ leaks @ job
                    0 > if running running @ 1 + ! end
                    next next @ 1 + !
                else
                    -1 0 waitpid 2drop
                    running running @ 1 - !
                end
            end
        end
    end
end

#marker? [*, addr | len] -> [* | flag]
# A line of a sanitizer's report.
word marker?
    with a n in
        a @ n @ "ERROR: AddressSanitizer" contains?
        a @ n @ "runtime error:" contains? or
        a @ n @ "ERROR: LeakSanitizer" contains? or
    end
end

#findings [*, tmp | tmp_len] -> [* | sl]
# The report lines of every compile, "PROGRAM: LINE" (PROGRAM from the
# repository), sorted, each once.
word findings
    strlist_new
    with ta tn found in
        sw_files @ strlist_len upto
            with i in
                ta @ tn @ i @ int>str path_join "err" path_join file_read
                if
                    with ea en in
                        ea @ en @ lines
                        with ls in
                            ls @ strlist_len upto
                                ls @ swap strlist_get
                                2dup marker? if
                                    trim
                                    sw_files @ i @ strlist_get
                                    sw_root_n @ 1 + tuck - -rot + swap
                                    ": " str_cat 2swap str_cat
                                    found @ -rot strlist_push found swap !
                                else
                                    2drop
                                end
                            end
                        end
                    end
                else
                    2drop
                end
            end
        end
        found @ strlist_sort
        strlist_new
        with sl out in
            sl @ strlist_len upto
                with i in
                    i @ 0 == if
                        1
                    else
                        sl @ i @ strlist_get sl @ i @ 1 - strlist_get streq not
                    end
                    if out @ sl @ i @ strlist_get strlist_push out swap ! end
                end
            end
            out @
        end
    end
end

word main
    set-root
    "build/asan/l2c" root-path exists? not if "build/asan/l2c is missing: run make asan" puts 2 ret end
    strlist_new sw_files swap ! 16 da_new sw_args swap !
    0 0
    with leaks given in
        1
        while dup argc < do
            dup arg
            2dup "--leaks" streq if
                2drop leaks 1 !
            else
                2dup "--" starts_with? if
                    2drop
                else
                    realpath drop strlist_new add-program given 1 !
                end
            end
            1 +
        end
        drop
        given @ not if programs end
        "l2-asan-" mkdtemp
        with ta tn res in
            res @ 0 < if "cannot make a temporary directory" puts 2 ret end
            ta @ tn @ leaks @ run-all
            ta @ tn @ findings
            ta @ tn @ rm_tree drop
            with found in
                found @ strlist_len upto found @ swap strlist_get puts end
                sw_files @ strlist_len puti " programs, " write_buf found @ strlist_len puti " findings" puts
                found @ strlist_len 0 > if 1 else 0 end
            end
        end
    end
end
