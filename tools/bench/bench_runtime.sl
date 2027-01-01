# Runtime benchmarks: builds each tools/bench/runtime/*.sl with l2s and
# times its run (best of N).
#
#   build/bench_runtime                     # selfhost/l2s, best of 3
#   build/bench_runtime -n 5                # best of 5
#   build/bench_runtime --flags=-O2         # extra compiler flags
#   build/bench_runtime --json out.json     # also write the results
#   build/bench_runtime --ab ../l2-base --max-regression 10
#       # this checkout against another one (the programs of this one,
#       # built by each checkout's selfhost/l2s, runs interleaved); exits 1
#       # when a program is more than 10% slower here; one the other
#       # checkout's l2s cannot build (it uses something newer) is only timed
#   build/bench_runtime --flags=-O3 --vs-flags=-O1 --max-regression 10
#       # the same compiler with other flags as the base: -O3 against -O1
#   build/bench_runtime --vs-c --flags=-O3
#       # against the same program in C (tools/bench/c/NAME.c: the same
#       # algorithm, data layout and output), built with gcc -O2, or the
#       # compiler that CC names; the CPU time of each (user and system)
#       # and how many times C's it is.  Nothing without a C compiler
#   build/bench_runtime --compiler build/session/l2s ...
#       # another compiler (with --ab, the other checkout's own is the base's)
#
# A program that runs less than 5 ms (--min-ms) with both is too short to be
# judged: its start and the machine's noise are most of its time.  It says so
# and never fails the run: give such a program more work.
#
# Each program prints one line; it must be the same with every compiler,
# checkout and flag set.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import argparse.sl
import json.sl
import float.sl
import time.sl
import lang/short_circuit.sl
import ../shared/leftovers.sl

global br_root
global br_root_n
global br_tmp      # the directory the programs are built in
global br_tmp_n
global br_cpu      # 1: a run's time is its CPU time (--vs-c), else the clock's

# The repository: the directory above build/, where the executable is.
[*] -> [*]
word set-root
    "/proc/self/exe" realpath
    if
        2drop "."
    else
        path_dir path_dir
    end
    br_root_n! br_root!
end

# The message on stderr, and exit status 1.
[*, addr:ptr | len:int] -> [*]
word fail-run eputs 1 exit end

# Builds the program in ROOT with the compiler (ROOT/selfhost/l2s for "") and
# the flags (a string of words): what the compiler said, and whether it did.
[*, root:ptr, root_len:int, compiler:ptr, compiler_len:int, source:ptr, source_len:int, out:ptr, out_len:int | flags:ptr] -> [*, addr:ptr, len:int | ok:bool]
word try-build
    let ra rn ca cn sa sn oa on fl in
        cn if ca cn else ra rn "selfhost/l2s" path_join end
        cmd_new sa sn cmd_arg "-o" cmd_arg oa on cmd_arg "--no-cache" cmd_arg
        fl strlist_len for j in j fl swap strlist_get cmd_arg end
        ra rn cmd_cwd
        dup cmd_capture
        let cmd xa xn ea en code in
            xa xn ea en str_cat code 0 ==
            xa xn str_free ea en str_free cmd cmd_free
        end
    end
end

# try-build; a failure ends the run.
[*, root:ptr, root_len:int, compiler:ptr, compiler_len:int, source:ptr, source_len:int, out:ptr, out_len:int | flags:ptr] -> [*]
word build
    let ra rn ca cn sa sn oa on fl in
        ra rn ca cn sa sn oa on fl try-build not if
            "bench_runtime: building " sa sn str_cat " failed:\n" str_cat 2swap str_cat fail-run
        end
        str_free
    end
end

# The C compiler as a string list: CC, else gcc.  When there is none, a message
# and exit status 0.
[*] -> [* | words:ptr]
word c-compiler
    "CC" getenv and-if dup 0 > end not if 2drop "gcc" end
    split_ws let cc in
        cc 0 strlist_get which not if
            "bench_runtime: no C compiler (" cc 0 strlist_get str_cat ", CC names another): --vs-c skipped" str_cat puts
            0 exit
        end
        str_free cc
    end
end

# Builds the program's C version (0: there is none); a failure ends the run.
[*, cc:ptr, stem:ptr, stem_len:int, out:ptr | out_len:int] -> [* | built:bool]
word build-c
    let cc sn sl on ol in
        br_root @ br_root_n @ "tools/bench/c" path_join sn sl ".c" str_cat path_join
        let src srcn in
            src srcn is_file? not if 0 ret end
            cc 0 strlist_get cmd_new
            cc strlist_len 1 - for i in cc i 1 + strlist_get cmd_arg end
            "-O2" cmd_arg "-ffp-contract=off" cmd_arg "-o" cmd_arg on ol cmd_arg src srcn cmd_arg "-lm" cmd_arg
            dup cmd_capture let cmd xa xn ea en code in
                code 0 != if
                    "bench_runtime: building " src srcn str_cat " failed:\n" str_cat ea en str_cat fail-run
                end
                xa xn str_free ea en str_free cmd cmd_free
            end
            1
        end
    end
end

# The clock, or with --vs-c the CPU time of the programs that ended.
[*] -> [* | ns:int]
word now
    br_cpu @ not if monotonic_ns ret end
    144 alloc let ru in
        -1 ru syscall.getrusage drop
        ru @ ru 16 + @ + 1000000 * ru 8 + @ + ru 24 + @ + 1000 *
        ru 144 free
    end
end

# One run of the program: how long it took, and its output stripped (a
# new string); a failure ends the run.
[*, exe:ptr | exe_len:int] -> [*, ns:int, out:ptr | out_len:int]
word run-once
    let ea en in
        ea en cmd_new
        now
        let cmd t0 in
            cmd cmd_output
            now t0 -
            let oa on code ns in
                code 0 != if "bench_runtime: " ea en str_cat " failed" str_cat fail-run end
                cmd cmd_free
                ns oa on trim str_copy oa on str_free
            end
        end
    end
end

# n tenths as a number with one decimal, right-aligned in WIDTH.
[*, sb:ptr, n:int | width:int] -> [* | sb:ptr]
word tenths
    let sb n w in
        16 strbuf_new n 1 strbuf_append_fixed
        let t in
            sb dup strbuf_len w + t strbuf_len - 32 strbuf_pad_to t strbuf_str strbuf_append
            t strbuf_free
        end
    end
end

# Nanoseconds as tenths of a millisecond, rounded.
[* | ns:int] -> [* | tenths:int]
word ms-tenths 50000 + 100000 / end

# (ns / base_ns - 1) * 100 in tenths of a percent, rounded.
[*, ns:int | base_ns:int] -> [* | tenths:int]
word change-tenths
    let a b in
        a b - 2000 *
        dup 0 < if b - else b + end
        b 2 * /
    end
end

# How many times the base's time it is, with two decimals.
[*, sb:ptr, ns:int | base_ns:int] -> [* | sb:ptr]
word ratio
    1 max let b in 100 * b 2 / + b / 2 strbuf_append_fixed end
end

# The nanoseconds as seconds rounded to four decimals (a JSON number).
[* | ns:int] -> [* | node:ptr]
word seconds
    50000 + 100000 / int>float 10000 int>float f/ json_new_float
end

word main
    set-root
    "bench_runtime" "Times the runtime benchmarks." ap_new
    "n" 'n' "the runs of each program (best of them; default 3)" ap_option
    "flags" 0 "the compiler's flags" ap_option
    "json" 0 "write the results as JSON" ap_option
    "ab" 0 "compare with the compiler of another checkout" ap_option
    "vs-flags" 0 "compare with the same compiler given these flags instead of --flags" ap_option
    "vs-c" 0 "compare with the same programs in C (gcc -O2, or the compiler CC names)" ap_flag
    "compiler" 0 "the compiler to build with (default: selfhost/l2s)" ap_option
    "min-ms" 0 "a program shorter than this with both is not judged (default 5)" ap_option
    "max-regression" 0 "exit 1 when a program is more than PCT% slower than the base" ap_option
    dup ap_parse
    dup AP_HELP == if drop ap_free 0 ret end
    AP_OK != if ap_free 2 ret end
    let ap in
        ap "n" "3" ap_get_or parse_int not if "bench_runtime: -n takes a number" fail-run end
        ap "flags" "" ap_get_or split_ws
        ap "ab" ap_get not if 2drop 0 0 end
        ap "vs-flags" ap_get
        ap "compiler" ap_get if realpath ignore else 2drop 0 0 end
        ap "max-regression" ap_get if parse_int drop else 2drop -1 end
        ap "min-ms" "5" ap_get_or parse_int not if "bench_runtime: --min-ms takes a number" fail-run end 1000000 *
        ap "vs-c" ap_flag?
        let runs flags aba abn va vn vs ca cn maxr short vc in
            abn vs and if "bench_runtime: --ab and --vs-flags both name the base" fail-run end
            vc abn vs or and if "bench_runtime: --vs-c names the base, as --ab and --vs-flags do" fail-run end
            vc dup br_cpu! if c-compiler vc! end
            vs if va vn split_ws else 0 end
            json_new_object 0 abn if aba abn realpath ignore else 0 0 end
            let vflags results failed bra brn in
                "l2-bench-run-" scratch_dir ignore br_tmp_n! br_tmp!
                "tools/bench/runtime" br_root @ br_root_n @ 2swap path_join
                let da dn in
                    da dn listdir
                    dup 0 < if "bench_runtime: no tools/bench/runtime" fail-run end
                    strlist_new
                    let dl names_ in
                        dl dl_len for j in
                            j dl swap dl_name
                            2dup ".sl" ends_with? if
                                names_ -rot str_copy strlist_push names_!
                            else
                                2drop
                            end
                        end
                        names_ strlist_sort
                        dup strlist_len for j in
                            j over swap strlist_get
                            2dup path_stem str_copy
                            3 pick 3 pick da dn 2swap path_join
                            let na nn stem stn src srcn in
                                br_tmp @ br_tmp_n @ stem stn path_join
                                2dup ".base" str_cat
                                let exe exen base basen in
                                    br_root @ br_root_n @ ca cn src srcn exe exen flags build
                                    # (whether there is a base to time)
                                    abn vs or
                                    abn if
                                        # (the same program for both; its own copy when it does not know a word of this one)
                                        bra brn "" src srcn base basen flags try-build -rot str_free
                                        dup not if
                                            bra brn "tools/bench/runtime" path_join let da dn in da dn na nn path_join da dn str_free end
                                            let own own_n in
                                                own own_n is_file? if
                                                    drop bra brn "" own own_n base basen flags try-build -rot str_free
                                                end
                                                own own_n str_free
                                            end
                                        end
                                        not if drop 0 end
                                    end
                                    vs if
                                        br_root @ br_root_n @ ca cn src srcn base basen vflags build
                                    end
                                    vc if drop vc stem stn base basen build-c end
                                    -1 -1 0 0
                                    let two best bbest oa on_ in
                                        runs for
                                            oa if oa on_ str_free end
                                            exe exen run-once on_! oa!
                                            best 0 < over best < or if best! else drop end
                                            two if
                                                base basen run-once
                                                let ns2 ba bn in
                                                    ba bn oa on_ streq not if
                                                        stem stn write_buf ": output differs from the base: " write_buf
                                                        oa on_ write_buf " vs " write_buf ba bn puts
                                                        1 failed!
                                                    end
                                                    ba bn str_free
                                                    bbest 0 < ns2 bbest < or if ns2 bbest! end
                                                end
                                            end
                                        end
                                        json_new_object "seconds" best seconds json_set
                                        "output" oa on_ json_new_str json_set
                                        256 strbuf_new stem stn strbuf_append 12 32 strbuf_pad_to
                                        " " strbuf_append best ms-tenths 9 tenths " ms" strbuf_append
                                        let entry sb in
                                            two if
                                                entry vc if "c_seconds" else "base_seconds" end bbest seconds json_set drop
                                                best bbest change-tenths
                                                let ch in
                                                    sb vc if "   C " else "   base " end strbuf_append bbest ms-tenths 9 tenths
                                                    " ms   " strbuf_append
                                                    vc if best bbest ratio "   " strbuf_append end
                                                    ch 0 >= if "+" else "" end
                                                    16 strbuf_new -rot strbuf_append ch 1 strbuf_append_fixed
                                                    let cs in
                                                        dup strbuf_len 6 + cs strbuf_len - 32 strbuf_pad_to
                                                        cs strbuf_str strbuf_append "%" strbuf_append
                                                        cs strbuf_free
                                                    end
                                                    drop
                                                    best bbest max short < if
                                                        sb "   too short to be judged" strbuf_append drop
                                                    elif maxr 0 >= ch maxr 10 * > and if
                                                        sb "   REGRESSION" strbuf_append drop
                                                        1 failed!
                                                    end
                                                end
                                            end
                                            two 0 == abn vc or 0 != and if
                                                sb "   " strbuf_append vc if "no C version" else "the base cannot build it" end strbuf_append
                                                ": not compared" strbuf_append drop
                                            end
                                            sb "   " strbuf_append oa on_ strbuf_append strbuf_str puts
                                            sb strbuf_free
                                            results stem stn entry json_set drop
                                        end
                                    end
                                    exe exen str_free base basen str_free
                                end
                                src srcn str_free
                            end
                        end
                        drop
                    end
                end
                br_tmp @ br_tmp_n @ rm_tree ignore
                ap "json" ap_get if
                    let ja jn in
                        256 strbuf_new results 2 json_emit_pretty 10 strbuf_append_char strbuf_str
                        ja jn 2swap file_write ignore
                    end
                else
                    2drop
                end
                failed
            end
        end
    end
end
