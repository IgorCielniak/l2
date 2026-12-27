# l2stress - finds tests that pass only sometimes (`l2 test --stress`).
#
#   l2stress [--runs N] PROGRAM TEST.sl [PROGRAM TEST.sl]...
#
# Each PROGRAM, the built TEST.sl, runs N times (100), one run after the other:
# two that run at once could be in each other's way, over a file or a port, and
# that is no fault of the test.  What a test must not depend on is how fast it
# runs and which of its threads and processes comes first, so the runs differ in
# that, in turn:
#
#   - on all CPUs, nothing else running;
#   - on all CPUs, with two threads a CPU that only count (the load);
#   - on one CPU, another one each time;
#   - on one CPU, under load.
#
# A run fails as in `l2 test`: another output than TEST.expected, or without that
# file an exit code other than 0; and when it takes 50 times as long as the first
# one, and 10 seconds.  Exit status: 0 when every run of every test passed, else 1.

import stdlib.sl
import str.sl
import fs.sl
import process.sl
import threads.sl
import time.sl
import is.sl

const RUNS 100
const LOAD_PER_CPU 2
const MASK_BYTES 128        # a set of CPUs (1024 of them)
const TAIL_LINES 20         # of a failed run's output

global g_runs
global g_load               # 1: the counting threads count
sized_global g_all 128      # MASK_BYTES: the CPUs this process may run on
global g_all_len
sized_global g_one 128      # one of them

# How a run stands: a run's number modulo 4.
[* | run:int] -> [* | loaded:bool]
word loaded? 1 band end
[* | run:int] -> [* | bool]
word one-cpu? 2 band 0 != end

[* | run:int] -> [* | text:str]
word how
    dup one-cpu? if "on one CPU" else "on all CPUs" end
    rot loaded? if ", under load" str_cat end
end

# Counts while there is to be load, else sleeps.
[* | any] -> [*]
word load-thread
    drop
    begin
        while g_load atomic_load do 100000 for end end
        g_load 0 futex_wait drop
    again
end

[* | on:bool] -> [*]
word load! as int g_load swap atomic_store g_load 1000000 futex_wake drop end

[*] -> [*]
word load-start
    0 g_load!
    cpu_count LOAD_PER_CPU * for &load-thread 0 thread_spawn ignore end
end

# The n-th CPU of g_all, round and round.
[* | n:int] -> [* | cpu:int]
word nth-cpu
    cpu_count % let n in
        MASK_BYTES 8 * for cpu in
            g_all cpu 8 / + u8@ cpu 7 band shr 1 band if
                n 0 == if cpu ret end
                -1 n+!
            end
        end
    end
    0
end

# The programs started from here on run on one CPU, or on all.
[* | run:int] -> [*]
word place
    let run in
        run one-cpu? if
            g_one MASK_BYTES 0 memset
            # (counted before the first change: cpu_count is of the set in force)
            run 4 / nth-cpu let cpu in 1 cpu 7 band shl g_one cpu 8 / + swap u8! end
            0 g_all_len @ g_one syscall.sched_setaffinity drop
        end
    end
end

[*] -> [*]
word unplace 0 g_all_len @ g_all syscall.sched_setaffinity drop end

# Why a run failed, a new text; "" when it did not.
[*, code:int, out:str, want:str | wanted:bool] -> [* | why:str]
word why-failed
    let code out:str want:str wanted in
        code -110 == if "it did not end" str_copy ret end
        wanted if
            out want streq if "" str_copy else "its output differs" str_copy end ret
        end
        code 0 == if "" str_copy ret end
        code 128 > if code 128 - signal_name let s:str in s.len if "ended by " s str_cat ret end end end
        "exit code " code int>str str_cat
    end
end

# The last lines of the text, each behind two spaces.
[*, name:str | text:str] -> [*]
word show-tail
    let name:str text:str in
        text trim let t:str in
            t.len 0 == if ret end
            "  " write_buf name puts
            t lines let l in
                l strlist_len TAIL_LINES - 0 max let from in
                    from if "    (the last " write_buf TAIL_LINES puti " lines)" puts end
                    l strlist_len from - for i in "    " write_buf l from i + strlist_get puts end
                end
                l strlist_free
            end
        end
    end
end

# The first line that differs: what was wanted and what came.
[*, want:str | out:str] -> [*]
word show-difference
    lines let out in
        lines let want in
            want strlist_len out strlist_len max for i in
                i want strlist_len < if want i strlist_get else "(no more lines)" end
                i out strlist_len < if out i strlist_get else "(no more lines)" end
                let w:str o:str in
                    w o streq not if
                        "  line " write_buf i 1 + puti ": expected " write_buf w write_buf ", got " write_buf o puts
                        break
                    end
                end
            end
            want strlist_free
        end
        out strlist_free
    end
end

# The test, run g_runs times: whether a run failed.
[*, program:str | test:str] -> [* | failed:bool]
word stress
    let program:str test:str in
        test 3 - ".expected" str_cat file_read let want:str wanted in
            0 0 0 60000 let bad first one_ns limit in
                "" "" "" let why:str out:str err:str in
                    g_runs @ for run in
                        run loaded? load! run place
                        program cmd_new limit cmd_timeout cmd_group monotonic_ns let cmd began in
                            cmd cmd_capture let o:str e:str code in
                                monotonic_ns began - let took in
                                    unplace 0 load!
                                    run 0 == if took one_ns! took 20000 / 10000 max limit! end
                                end
                                cmd cmd_free
                                code o want wanted why-failed let w:str in
                                    w.len and-if bad 0 == end if
                                        w why! o out! e err! run first!
                                    else
                                        o str_free e str_free w str_free
                                    end
                                    w.len if 1 bad+! end
                                end
                            end
                        end
                    end
                    bad 0 == if
                        "PASS " write_buf test write_buf " (" write_buf g_runs @ puti " runs)" puts
                    else
                        bad g_runs @ == if "FAIL " else "SOMETIMES " end write_buf test write_buf ": " write_buf
                        bad g_runs @ == if "every run failed" write_buf
                        else bad puti " of " write_buf g_runs @ puti " runs failed" write_buf end
                        "; run " write_buf first 1 + puti ", " write_buf first how write_buf ": " write_buf why puts
                        why "its output differs" streq if want out show-difference else "its output:" out show-tail end
                        "its stderr:" err show-tail
                    end
                    bad 0 !=
                end
            end
        end
    end
end

[*] -> [*, addr:ptr | len:int]
word usage "usage: l2 test --stress [--runs N] [PATH...]\n" end

[*] -> [*]
word wrong usage eputs 2 exit_process end

[*] -> [*]
word main
    RUNS g_runs!
    1 let at in
        argc 3 >= and-if 1 arg "--runs" streq end if
            2 arg parse_int not if drop 0 end
            dup 1 < if wrong end
            g_runs! 3 at!
        end
        argc at - 1 band if wrong end
        0 MASK_BYTES g_all syscall.sched_getaffinity g_all_len!
        load-start
        0 argc at - 2 / let failed all in
            all for i in
                at i 2 * + let k in k arg k 1 + arg stress if 1 failed+! end end
            end
            all failed - puti " passed every run, " write_buf failed puti " did not" puts
            # (the counting threads too)
            failed 0 != as int exit_process
        end
    end
end
