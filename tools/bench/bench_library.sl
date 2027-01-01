# What the library's words cost, next to the same in C.
#
#   build/bench_library                    # all cases, about 15 seconds
#   build/bench_library str_ arena         # the cases with one of these in their names
#   build/bench_library -n 5               # best of 5 runs of both programs (default 3)
#   build/bench_library --flags=-O2        # the L2 cases built so (default -O3)
#   build/bench_library --than ../l2-base  # next to another checkout's library and compiler too
#   build/bench_library --max-regression 20
#       # ... and exit 1 when a case is more than 20% slower than there
#
# The cases are words in tools/bench/library/words.sl and functions in
# tools/bench/library/words.c, each repeated until it takes a millisecond.
# The table: the nanoseconds of one round, C's (gcc -O2, or the compiler CC
# names) and how many times C's it is; the last line the geometric mean of
# those.  A case C has no usual way for (a map, JSON) has no C time.  The two
# have to come to the same results, or the run fails.

import stdlib.sl
import str.sl
import strbuf.sl
import fmt.sl
import dyn_arr.sl
import fs.sl
import process.sl
import argparse.sl
import smap.sl
import float.sl
import lang/gvars.sl
import lang/short_circuit.sl
import ../shared/leftovers.sl

global ROOT        # the repository, and the directory the programs are in
global ROOT_LEN
global WORK
global WORK_LEN

# The message on stderr, and exit status 1.
[*, addr:ptr | len:int] -> [*]
word fail-run "bench_library: " 2swap str_cat eputs 1 exit end

# Runs the command; a failure ends the run.
[* | own cmd:ptr] -> [*, own addr:ptr | len:int]
word output-of
    dup cmd_capture
    let cmd xa xn ea en code in
        code 0 != if
            ea en xn if "\n" str_cat xa xn str_cat end fail-run
        end
        ea en str_free cmd cmd_free
        xa xn
    end
end

# The cases in L2, built by the checkout's compiler with its library.
[*, root:str, flags:List(str) | out:str] -> [*]
word build-l2
    let root:str flags out:str in
        root "selfhost/l2s" path_join cmd_new
        ROOT @ ROOT_LEN @ "tools/bench/library/words.sl" path_join cmd_arg
        "-o" cmd_arg out cmd_arg "--no-cache" cmd_arg
        flags strlist_len for i in flags i strlist_get cmd_arg end
        root cmd_cwd
        output-of str_free
    end
end

# The cases in C; 0 without a C compiler.
[* | out:str] -> [* | built:bool]
word build-c
    "CC" getenv and-if dup 0 > end not if 2drop "gcc" end split_ws
    let out:str cc in
        cc 0 strlist_get which not if
            2drop cc 0 strlist_get write_buf ": no such C compiler (CC names another)" puts cc strlist_free 0 ret
        end
        str_free
        cc 0 strlist_get cmd_new
        cc strlist_len 1 - for i in cc i 1 + strlist_get cmd_arg end
        "-O2" cmd_arg "-o" cmd_arg out cmd_arg
        ROOT @ ROOT_LEN @ "tools/bench/library/words.c" path_join cmd_arg "-lm" cmd_arg
        output-of str_free
        cc strlist_free
        1
    end
end

# One run's lines put into the map NAME -> [time check], the shorter time kept.
[*, program:str, parts:List(str) | times:Map(str ptr)] -> [*]
word run-into
    let program:str parts times in
        program cmd_new
        parts strlist_len for i in parts i strlist_get cmd_arg end
        output-of
        2dup lines let rows in
            rows strlist_len for i in
                rows i strlist_get '\t' split_char let cells in
                    cells strlist_len 3 == if
                        cells 1 strlist_get parse_int drop cells 2 strlist_get parse_int drop
                        let t check in
                            times cells 0 strlist_get smap_find if
                                let seen in
                                    seen 8 + @ check != if "a case gives another result than before: " cells 0 strlist_get str_cat fail-run end
                                    seen @ t min seen swap !
                                end
                            else
                                drop
                                times cells 0 strlist_get 16 halloc dup t ! dup 8 + check ! smap_set drop
                            end
                        end
                    end
                    cells strlist_free
                end
            end
            rows strlist_free
        end
        str_free
    end
end

# The value with N decimals, right-aligned in WIDTH.
[*, x:float, decimals:int | width:int] -> [*]
word number
    let x:float d w in
        x d 1 == if "%.1f" else "%.2f" end sprintf
        dup w swap - for ' ' putc end
        2dup write_buf str_free
    end
end

# The case's time in the map, and its result; 0 when it has none there.
[*, times:Map(str ptr) | name:str] -> [*, ns:float, check:int | found:bool]
word time-of
    smap_find if dup @ int>float 10.0 f/ swap 8 + @ 1 else drop 0.0 0 0 end
end

word main
    "/proc/self/exe" realpath if 2drop "." else path_dir path_dir str_copy end ROOT_LEN! ROOT!
    "bench_library" "Times the library's words, next to the same in C." ap_new
    "n" 'n' "the runs of each program (the best counts; default 3)" ap_option
    "flags" 0 "the compiler's flags (default -O3)" ap_option
    "than" 0 "another checkout, whose library is timed too" ap_option
    "max-regression" 0 "exit 1 when a case is more than PCT% slower than with --than" ap_option
    dup ap_parse
    dup AP_HELP == if drop ap_free 0 ret end
    AP_OK != if ap_free 2 ret end
    let ap in
        ap "n" "3" ap_get_or parse_int not if "-n takes a number" fail-run end
        ap "max-regression" "0" ap_get_or parse_int not if "--max-regression takes a number" fail-run end
        ap "flags" "-O3" ap_get_or split_ws
        ap "than" ap_get if realpath ignore else 2drop 0 0 end
        "l2-bench-library-" scratch_dir ignore WORK_LEN! WORK!
        strlist_new ap ap_pos_len for i in ap i ap_pos strlist_push end
        WORK @ WORK_LEN @ "l2" path_join WORK @ WORK_LEN @ "c" path_join WORK @ WORK_LEN @ "base" path_join
        0 smap_new 0 smap_new 0 smap_new
        let runs most flags than:str parts l2:str c:str base:str mine cs theirs in
            ROOT @ ROOT_LEN @ flags l2 build-l2
            than nip if than flags base build-l2 end
            c build-c let has_c in
                runs for
                    l2 parts mine run-into
                    has_c if c parts cs run-into end
                    than nip if base parts theirs run-into end
                end
            end
            WORK @ WORK_LEN @ rm_tree ignore
            # (the names in the order of the file: a map keeps none)
            ROOT @ ROOT_LEN @ "tools/bench/library/words.sl" path_join file_read ignore lines
            0.0 0 0
            let rows logs count bad in
                "case                        ns         C  times C" write_buf
                than nip if "    before   change" write_buf end cr
                rows strlist_len for i in
                    rows i strlist_get trim
                    2dup "\"" starts_with? and-if 2dup "case" ends_with? end if
                        '"' split_char dup 1 strlist_get let list name:str in
                            mine name time-of if
                                let t:float check in
                                    name write_buf 20 name nip - for ' ' putc end
                                    t 1 10 number
                                    cs name time-of if
                                        let u:float check2 in
                                            check check2 != if "another result than in C: " name str_cat fail-run end
                                            u 1 10 number t u f/ 2 9 number
                                            logs t u f/ flog f+ logs! 1 count+!
                                        end
                                    else
                                        2drop "                   " write_buf
                                    end
                                    theirs name time-of if
                                        drop let u:float in
                                            u 1 10 number
                                            t u f/ 1.0 f- 100.0 f* let more:float in
                                                more 1 8 number '%' putc
                                                most 0 > and-if more most int>float f> end if "  SLOWER" write_buf 1 bad! end
                                            end
                                        end
                                    else
                                        2drop
                                    end
                                    cr
                                end
                            else
                                2drop
                            end
                            list strlist_free
                        end
                    else
                        2drop
                    end
                end
                count if
                    "all with a C time                 " write_buf
                    logs count int>float f/ fexp 2 15 number cr
                end
                bad
            end
        end
    end
end
