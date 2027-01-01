# The speed history: one line of JSON a run (commit, date, CPU model, the
# cost of each compile and each benchmark), and the trend over the runs, to
# see a slow drift that each change's own gate (tools/bench/perf_gate.sh,
# build/bench_compile --ab) lets through.
#
#   build/bench_history record              # measure, append to the history
#   build/bench_history record --runs 9 --file F
#   build/bench_history trend               # exit 1 on a drift
#   build/bench_history trend --window 30 --last 3 --max 5 --file F
#
# The history is tools/bench/speed_history.jsonl, committed with the code
# it measures (the nightly CI job keeps its own, see
# .forgejo/workflows/nightly.yml).  A line holds no host, user or path.
#
# What is measured: l2s compiling the files of build/bench_compile
# (--emit-asm --no-cache) and the programs of tools/bench/runtime built by
# l2s, running.  The cost is the CPU time (user and system) of the process,
# the least of --runs runs, which other load disturbs far less than the
# time on the clock; it is kept with the CPU time of a fixed assembly loop
# measured between the runs ("ref_us"), and the trend compares the ratio of
# the two, so a slower clock cancels out.  Where perf counts instructions
# (`perf stat -e instructions:u`), they are recorded too, and the trend
# uses them instead when every run it compares has them.
#
# The trend takes the runs of one CPU model: per item, the median of the
# last --last runs against the median of the first --last of the latest
# --window runs; more than --max percent above is a drift (for the
# geometric mean of the items too).  Beside each change stand the item's
# costs over the window as a line of small bars.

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
import chart.sl
import ../shared/leftovers.sl

global bh_tmp
global bh_tmp_n
global bh_perf     # 1 when perf counts instructions

# The message on stderr, and exit status 2.
[*, addr:ptr | len:int] -> [*]
word fail-run eputs 2 exit end

# n rounds of four dependent instructions: the reference for the clock.
[* | n:int:rax] -> [*]
:asm spin {
    xor rcx, rcx
.again:
    add rcx, rax
    xor rcx, 5
    dec rax
    jnz .again
};

# The user and system CPU time getrusage gives (0: this process, -1: its
# children that ended).
[* | who:int] -> [* | us:any]
word cpu-us
    144 alloc
    let who ru in
        who ru syscall.getrusage drop
        ru @ 1000000 * ru 8 + @ +
        ru 16 + @ 1000000 * + ru 24 + @ +
        ru 144 free
    end
end

[*] -> [* | us:any]
word ref-run
    0 cpu-us 100000000 spin 0 cpu-us swap -
end

# The command's stdout (a new string); a failure ends the run.
[* | cmd:ptr] -> [*, addr:ptr | len:int]
word capture-ok
    dup cmd_capture
    let cmd oa on ea en code in
        code 0 != if
            "bench_history: a command failed:\n" oa on str_cat ea en str_cat fail-run
        end
        ea en str_free cmd cmd_free
        oa on
    end
end

# Runs the command: the CPU time it took.
[* | cmd:ptr] -> [* | us:any]
word child-us
    -1 cpu-us
    let cmd t0 in
        cmd capture-ok str_free
        -1 cpu-us t0 -
    end
end

# The user-space instructions of the command (a string list), 0 when not
# counted.
[* | cmd-words:ptr] -> [* | n:int]
word insns
    let args in
        bh_tmp @ bh_tmp_n @ "perf.out" path_join
        let oa on in
            "perf" cmd_new "stat" cmd_arg "-x," cmd_arg "-e" cmd_arg "instructions:u" cmd_arg
            "-o" cmd_arg oa on cmd_arg "--" cmd_arg
            args strlist_len for j in j args swap strlist_get cmd_arg end
            capture-ok str_free
            oa on file_read not if 2drop 0 ret end
            let ta tn in
                ta tn "instructions" index_of
                dup 0 < if drop 0 ret end
                drop
                # the line: COUNT,,instructions:u,...
                ta tn lines
                0
                let lines n in
                    lines strlist_len for j in
                        j lines swap strlist_get
                        2dup "instructions" index_of 0 >= if
                            2dup "," index_of
                            let a l c in
                                c 0 > if a c parse_int if n! else drop end end
                            end
                        else
                            2drop
                        end
                    end
                    n
                end
            end
        end
    end
end

[*] -> [* | bool]
word perf-works
    "perf stat -x, -e instructions:u true >/dev/null 2>&1" run_shell 0 ==
end

# A command of the string list's words.
[* | args:ptr] -> [* | cmd:ptr]
word command-of
    let args in
        args 0 strlist_get cmd_new
        args strlist_len 1 - for j in j args swap 1 + strlist_get cmd_arg end
    end
end

# {"us": the least CPU time of the runs, "insns": where counted}; each
# run is followed by a reference run into REFS, a cell holding a dynamic
# array.
[*, args:ptr, refs:ptr | runs:int] -> [* | node:ptr]
word measure
    -1 0
    let args refs runs best n in
        runs for
            args command-of child-us
            best 0 < over best < or if best! else drop end
            refs dup @ ref-run da_push !
        end
        bh_perf @ if
            args insns n!
        end
        json_new_object "us" best json_new_int json_set
        n 0 > if "insns" n json_new_int json_set end
    end
end

# The short commit, "-dirty" after it when measured sources differ from it.
[*] -> [*, addr:ptr | len:int]
word head-commit
    "git rev-parse --short HEAD" shell_output
    0 != if str_free "unknown" ret end
    trim
    "git status --porcelain --untracked-files=no -- selfhost stdlib tools/bench examples tests extra_tests" shell_output
    drop
    let ca cn sa sn in
        ca cn sn 0 > if "-dirty" str_cat end
        sa sn str_free
    end
end

[*] -> [*, addr:ptr | len:int]
word cpu-model
    "grep -m1 'model name' /proc/cpuinfo" shell_output
    0 != if str_free "unknown" ret end
    let a n in
        a n ":" index_of
        dup 0 < if drop "unknown" ret end
        1 +
        let c in a c + n c - trim end
    end
end

[*, items:ptr, refs:ptr, key:ptr, key_len:int, args:ptr | runs:int] -> [*]
word item
    let items refs k kn args runs in
        k kn puts
        items k kn args refs runs measure json_set drop
    end
end

# build/bench_compile's set.
[*] -> [*, addr:ptr | len:int]
word compile-files
    "tools/bench/compile/eval_runtime.sl tools/bench/compile/game_of_life.sl tools/bench/compile/hma_test.sl tools/bench/compile/snake.sl tools/bench/compile/time_accuracy.sl extra_tests/fn_dsl_test.sl tests/integration_core.sl tools/bench/large_generated.sl"
end

[*, file:ptr, file_len:int | runs:int] -> [*]
word record
    let fa fn runs in
        "l2-speed-" scratch_dir ignore bh_tmp_n! bh_tmp!
        perf-works bh_perf!
        json_new_object 8 alloc dup 16 da_new !
        let items refs in
            compile-files split_ws bh_tmp @ bh_tmp_n @ "a.asm" path_join
            let files asm asm_n in
                files strlist_len for j in
                    j files swap strlist_get
                    let pa pn in
                        strlist_new "selfhost/l2s" strlist_push pa pn strlist_push
                        "--emit-asm" strlist_push "--no-cache" strlist_push "-o" strlist_push
                        asm asm_n strlist_push
                        let args in items refs "compile " pa pn str_cat args runs item args strlist_free end
                    end
                end
                asm asm_n str_free files strlist_free
            end
            "tools/bench/runtime" listdir
            dup 0 < if "bench_history: no tools/bench/runtime (run from the repository)" fail-run end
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
                    bh_tmp @ bh_tmp_n @ 2over path_join
                    let na nn sa sn ea en in
                        "tools/bench/runtime" na nn path_join let src:str in "selfhost/l2s" cmd_new src cmd_arg src str_free end
                        "-o" cmd_arg ea en cmd_arg "--no-cache" cmd_arg
                        capture-ok str_free
                        strlist_new ea en strlist_push let args in items refs "run " sa sn str_cat args runs item args strlist_free end
                        ea en str_free sa sn str_free
                    end
                end
                drop
            end
            json_new_object
            "commit" head-commit json_new_str json_set
            "date" realtime_ns 1000000000 / 0 rfc3339 json_new_str json_set
            "cpu" cpu-model json_new_str json_set
            "runs" runs json_new_int json_set
            "ref_us" refs @ da_sorted dup da_len 2 / da_get json_new_int json_set
            "items" items json_set
            let run in
                1024 strbuf_new run json_emit 10 strbuf_append_char
                dup strbuf_str fa fn 2swap file_append
                0 < if "bench_history: cannot write the history" fail-run end
                strbuf_free
            end
        end
        bh_tmp @ bh_tmp_n @ rm_tree ignore
        "appended to " fa fn str_cat puts
    end
end

# ---------------------------------------------------------------------------
#  The trend
# ---------------------------------------------------------------------------

[*, node:ptr, key:ptr | key_len:int] -> [* | n:int]
word field-int
    json_get dup 0 == if ret end json_int
end

[*, node:ptr, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word field-str
    json_get dup 0 == if drop "" ret end json_str
end

# The history's lines as JSON nodes (a dynamic array).
[*, file:ptr | file_len:int] -> [* | runs:ptr]
word load
    let fa fn in
        fa fn file_read not if "bench_history: cannot read " fa fn str_cat fail-run end
        lines
        16 da_new
        let lines runs_ in
            lines strlist_len for j in
                j lines swap strlist_get trim
                dup if
                    json_parse
                    dup 0 == if "bench_history: a line of the history is not JSON" fail-run end
                    runs_ swap da_push runs_!
                else
                    2drop
                end
            end
            runs_
        end
    end
end

# The item's cost in the run, 0 when it has none: the instructions, or the
# CPU time per 1000000 of the reference's.
[*, run:ptr, key:ptr, key_len:int | use-insns:int] -> [* | v:int]
word value
    let run k kn ui in
        run "items" json_get k kn json_get
        dup 0 == if ret end
        ui if
            "insns" field-int
        else
            "us" field-int 1000000 * run "ref_us" field-int 1 max /
        end
    end
end

# The median of the item's costs over the runs from..to-1 that have it.
[*, runs:ptr, from:int, to:int, key:ptr, key_len:int | use-insns:int] -> [* | m:any]
word median-of
    16 da_new
    let runs from to k kn ui vals_ in
        to from - for j in
            j runs swap from + da_get k kn ui value
            dup 0 > if vals_ swap da_push vals_! else drop end
        end
        vals_ da_len 0 == if 0 ret end
        vals_ da_sorted
        let s in
            s da_len 2 % if
                s s da_len 2 / da_get
            else
                s s da_len 2 / da_get s s da_len 2 / 1 - da_get + 2 /
            end
        end
    end
end

[*, runs:ptr, key:ptr | key_len:int] -> [* | bool]
word all-have-insns
    1
    let runs k kn all_ in
        runs da_len for j in
            j runs swap da_get k kn 1 value 0 == if 0 all_! end
        end
        all_
    end
end

[*, sb:ptr | tenths:int] -> [* | sb:ptr]
word signed-pct
    let sb t in
        sb t 0 >= if "+" strbuf_append end t 1 strbuf_append_fixed "%" strbuf_append
    end
end

# The item's costs over the runs as a line of small bars.
[*, sb:ptr, runs:ptr, key:ptr, key_len:int | use-insns:int] -> [* | sb:ptr]
word append-costs
    chart_new
    let sb runs k kn ui c:Chart in
        runs da_len 8 * halloc
        let vals in
            runs da_len for i in
                vals i runs i da_get k kn ui value
                # (a run without it: a gap)
                dup if int>float else drop 0.0 0.0 f/ end cell!
            end
            30 c.width!
            sb c vals runs da_len chart_spark_f
            vals hfree
        end
        c chart_free
    end
end

# The trend of one CPU model's runs (the window): 1 when something drifted.
[*, runs:ptr, last:int | max-tenths:int] -> [* | drift:int]
word trend-cpu
    0 0 0
    let runs last mx drift logs n in
        runs da_len
        let size in
            256 strbuf_new "CPU: " strbuf_append runs 0 da_get "cpu" field-str strbuf_append
            "\n" strbuf_append size strbuf_append_int " runs, " strbuf_append
            runs 0 da_get "commit" field-str strbuf_append " (" strbuf_append
            runs 0 da_get "date" field-str strbuf_append ") to " strbuf_append
            runs size 1 - da_get "commit" field-str strbuf_append " (" strbuf_append
            runs size 1 - da_get "date" field-str strbuf_append ")" strbuf_append
            dup strbuf_str puts strbuf_free
            size last 2 * < if
                "  too few runs to judge a drift (need " last 2 * int>str str_cat ")" str_cat puts
                0 ret
            end
            runs size 1 - da_get "items" json_get
            let items in
                items json_len for j in
                    j items swap json_key_at
                    let k kn in
                        runs k kn all-have-insns
                        let ui in
                            runs 0 last k kn ui median-of
                            runs size last - size k kn ui median-of
                            let old now in
                                256 strbuf_new "  " strbuf_append k kn strbuf_append
                                52 32 strbuf_pad_to
                                old 0 == now 0 == or if
                                    "new" strbuf_append
                                else
                                    ui if "insns " else "cpu   " end strbuf_append
                                    now old - 1000 * old / dup
                                    let d t in
                                        d signed-pct
                                        68 32 strbuf_pad_to
                                        runs k kn ui append-costs
                                        t mx > if "  DRIFT" strbuf_append 1 drift! end
                                        logs now int>float old int>float f/ flog f+ logs!
                                        1 n+!
                                    end
                                end
                                dup strbuf_str puts strbuf_free
                            end
                        end
                    end
                end
            end
            n if
                logs n int>float f/ fexp 1 int>float f- 1000 int>float f* fround float>int
                let g in
                    256 strbuf_new "  geometric mean" strbuf_append 58 32 strbuf_pad_to g signed-pct
                    g mx > if "  DRIFT" strbuf_append 1 drift! end
                    dup strbuf_str puts strbuf_free
                end
            end
        end
        drift
    end
end

# Every CPU model's trend over its latest WINDOW runs.
[*, file:ptr, file_len:int, window:int, last:int | max-tenths:int] -> [* | drift:int]
word trend
    0
    let fa fn win last mx drift in
        fa fn load
        let runs in
            runs da_len for i in
                runs i da_get "cpu" field-str
                let ca cn in
                    # once a model: at its first run
                    1
                    let fresh in
                        i for j in
                            j runs swap da_get "cpu" field-str ca cn streq if 0 fresh! end
                        end
                        fresh if
                            16 da_new
                            let same in
                                runs da_len for j in
                                    j runs swap da_get
                                    dup "cpu" field-str ca cn streq if
                                        same swap da_push same!
                                    else
                                        drop
                                    end
                                end
                                16 da_new
                                let kept in
                                    same da_len win - 0 max
                                    let from in
                                        same da_len from - for j in
                                            j same swap from + da_get kept swap da_push kept!
                                        end
                                    end
                                    kept last mx trend-cpu if 1 drift! end
                                    kept da_free
                                end
                                same da_free
                            end
                        end
                    end
                end
            end
        end
        drift
    end
end

[*, ap:ptr, name:ptr, name_len:int, default:ptr | default_len:int] -> [* | n:int]
word number
    ap_get_or parse_int not if "bench_history: a numeric option takes a number" fail-run end
end

word main
    "bench_history" "Records compile and run costs and prints their trend." ap_new
    "command" "record or trend" ap_positional
    "file" 0 "the history (default tools/bench/speed_history.jsonl)" ap_option
    "runs" 0 "record: runs of each item, the least counts (default 5)" ap_option
    "window" 0 "trend: the latest runs looked at (default 30)" ap_option
    "last" 0 "trend: runs in each median (default 3)" ap_option
    "max" 0 "trend: percent above which it is a drift (default 5)" ap_option
    dup ap_parse
    dup AP_HELP == if drop ap_free 0 ret end
    AP_OK != if ap_free 2 ret end
    let ap in
        ap "command" ap_get not if 2drop "" end
        ap "file" "tools/bench/speed_history.jsonl" ap_get_or
        let ca cn fa fn in
            ca cn "record" streq if
                fa fn ap "runs" "5" number 1 max record 0 ret
            end
            ca cn "trend" streq if
                fa fn ap "window" "30" number ap "last" "3" number 1 max
                ap "max" "5" number 10 * trend ret
            end
            "bench_history: the command is record or trend" fail-run
            2
        end
    end
end
