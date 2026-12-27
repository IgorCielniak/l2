# The history of the system monitor (libs/l2top_history.sl, `l2 top
# --record`, `l2 top --at`): what is written and read back, rows that are
# joined as they get older, the size limit, a writer that is killed or finds
# the file in use, times as people write them; and the program, recording and
# going back in time.
#
#   selfhost/l2s tools/l2tests/test_l2top_history.sl -o build/l2tests/test_l2top_history
#   build/l2tests/test_l2top_history
#
# No test waits for time to pass: the time of a sample is given.

import ./tools_support.sl
import fmt.sl
import fs.sl
import json.sl
import process.sl
import time.sl
import errno.sl
import except.sl
import ../../libs/l2top_history.sl

global __top_tool           # the program this test built (a path), or 0

const T0 1790000400         # a time that begins an hour's sixth minute: 2026-09-21 14:20:00 UTC

#file-here [*] -> [*, path | path_len]
word file-here "h.db" scratch-path end

#a-machine [*] -> [* | t:Top]
# A Top that was not read: three programs of ada, one of root.
word a-machine
    "" top_new let t:Top in
        "box" str_copy t.host_len! t.host!
        2 t.core_count! 8000000000 t.memory! 1000000000 t.swap! 100000 t.uptime!
        400 t.cpu! 0 150 t.loads![] 3000000000 t.memory_used! 5000 t.swap_used!
        1000 t.disk_read! 2000 t.disk_write! 300 t.net_in! 400 t.net_out!
        4 t.count! 2 t.running! 9 t.threads!
        t 1 "root" "init" "init --secret=hunter2" top_add let p:TopProc in 100 p.start! 1000 p.memory! end
        t 20 "ada" "shell" "shell" top_add let p:TopProc in 200 p.start! 50 p.cpu! 2000000 p.memory! 0 p.read_rate! 0 p.write_rate! end
        t 30 "ada" "worker" "worker --run" top_add let p:TopProc in 300 p.start! 700 p.cpu! 5000000 p.memory! 0 p.read_rate! 90000 p.write_rate! end
        t 31 "ada" "copy" "copy a b" top_add let p:TopProc in 400 p.start! 1 p.cpu! 3000 p.memory! 80000 p.read_rate! 70000 p.write_rate! end
        t "/" top_add_mount let m:TopMount in 100000 m.size! 40000 m.used! 50000 m.available! end
        t
    end
end

#recorded [*, t:Top, from:int, n:int | every:int] -> [*]
# Writes n samples of the machine from that time on, a minute's together.
word recorded
    let t:Top begins n every in
        file-here 1 hist_open let h:Hist in
            begins T0 - 100000 + t.uptime!
            h t begins hist_begin
            n for i in
                h begins i every * + every hist_sample
                i 12 % 11 == if h begins i 1 + every * + hist_write 0 assert= end
            end
            h begins n every * + hist_write 0 assert=
            h hist_close
        end
    end
end

#count-of [*, h:Hist | table:str] -> [* | n:int]
word count-of
    let h:Hist table:str in h.db@ table sq_rows let c:SqRows in c sq_count c sq_rows_free end end
end

#next-time [* | h:Hist] -> [* | time:int]
# Where its last sample ends; T0 when it has none.
word next-time
    let h:Hist in h.db@ "samples" sq_rows sq_reverse sq-each time:int span:int in time span + ret end T0 end
end

#first-minute [* | h:Hist] -> [* | time:int]
# The first of its samples that stands for a minute.
word first-minute
    let h:Hist in h.db@ "samples" sq_rows sq-each time:int span:int in span 60 == if time ret end end 0 end
end

#with-past [*, time:int, span:int, window:int | q:Quot] -> [*]
# q [* | t:Top] -> [*] gets the machine of that time.
word with-past
    let time span window q in
        file-here 0 hist_open "" top_new let h:Hist t:Top in
            h t time time span + window hist_show
            t q qcall q qfree
            t top_free h hist_close
        end
    end
end

# ---- What is written and read back ---------------------------------------------

test "a sample, and the machine it was"
    a-machine let t:Top in t T0 1 5 recorded t top_free end
    T0 5 600 q( let t:Top in
        t.at@ T0 assert= t.span@ 5 assert= t.host@ t.host_len@ "box" assert-str=
        t.cpu@ 400 assert= t.memory@ 8000000000 assert= t.memory_used@ 3000000000 assert= t.swap@ 1000000000 assert=
        0 t.loads@[] 150 assert= 1 t.loads@[] -1 assert= t.disk_write@ 2000 assert= t.net_in@ 300 assert=
        t.count@ 4 assert= t.threads@ 9 assert= t.core_count@ 2 assert= t.uptime@ 100004 assert=
        t.procs@ ProcList.len 4 assert=
        t 30 top_find let p:TopProc in
            p.name@ p.name_len@ "worker" assert-str= p.cpu@ 700 assert= p.write_rate@ 90000 assert=
            p.user@ TopUser.name@ p.user@ TopUser.name_len@ "ada" assert-str=
            p.start@ T0 100000 - 3 + assert=
            # the arguments are not kept
            p.command@ p.command_len@ "worker" assert-str=
        end
        # what was not known is not 0
        t 1 top_find let p:TopProc in p.read_rate@ -1 assert= p.write_rate@ -1 assert= end
        t.mounts@ TopMounts.len 1 assert=
        t.mounts@ 0 TopMounts.get let m:TopMount in m.used@ 40000 assert= m.available@ 50000 assert= end
        # the charts end with it; before it nothing is known
        t.past_cpu@ ring_len 120 assert= t.past_cpu@ ring_newest 400 assert= t.past_cpu@ 118 ring_get TOP_UNKNOWN assert=
    end ) with-past
    file-here file_mode 0x1ff band 0x180 assert=
end

test "of many programs those that matter"
    a-machine let t:Top in
        60 for i in
            t 100 i + as Pid "ada" i "p%d" sprintf 2dup top_add let p:TopProc in
                i 3 * p.cpu! 1000 i - 1000 * p.memory! 0 p.read_rate! i 59 == if 5000 else 10 end p.write_rate!
            end
        end
        t T0 1 5 recorded t top_free
    end
    file-here 0 hist_open let h:Hist in
        # 8 by processor (worker, p59 to p53), 5 by memory (worker, shell,
        # p0 to p2), by disk copy and p59, which is there
        h "used" count-of 13 assert=
        h "programs" count-of 13 assert=
        h hist_close
    end
end

test "arguments only when they are asked for"
    a-machine let t:Top in t T0 1 5 recorded t top_free end
    file-here file_read assert-true let text:str in text "hunter2" assert-not-contains text str_free end
    a-machine let t:Top in
        file-here 1 hist_open let h:Hist in
            1 h.commands! 100100 t.uptime! h t T0 100 + hist_begin h T0 100 + 5 hist_sample h T0 105 + hist_write 0 assert= h hist_close
        end
        t top_free
    end
    T0 100 + 5 600 q( let t:Top in
        t 1 top_find let p:TopProc in p.command@ p.command_len@ "init --secret=hunter2" assert-str= end
    end ) with-past
end

test "a process keeps its number, another one with its pid gets a new one"
    a-machine let t:Top in
        t T0 1 5 recorded
        # (the recorder was started again)
        t T0 5 + 1 5 recorded
        file-here 0 hist_open let h:Hist in h "programs" count-of 4 assert= h "used" count-of 8 assert= h "machine" count-of 1 assert= h hist_close end
        t 30 top_find let p:TopProc in 999000 p.start! end
        t T0 10 + 1 5 recorded
        # the same time once more (the clock was set back): it stays as it is
        t T0 10 + 1 5 recorded
        3 t.core_count!
        t T0 15 + 1 5 recorded
        t top_free
    end
    file-here 0 hist_open let h:Hist in
        h "programs" count-of 5 assert= h "samples" count-of 4 assert= h "machine" count-of 2 assert=
        h hist_close
    end
end

# ---- What gets older -------------------------------------------------------------

test "older samples are joined to minutes, then hours"
    a-machine let t:Top in
        file-here 1 hist_open let h:Hist in
            h.db@ sq_no_sync
            600 h.fine! 7200 h.minutes!
            h t T0 hist_begin
            t 31 top_find let copy:TopProc in
                # six hours, 5 seconds each; the processor goes up and down in
                # a minute, copy works only in its first half
                360 for m in
                    12 for i in
                        i 100 * t.cpu! i 6 < if 600 else 0 end copy.cpu!
                        i 6 < if 80000 else 0 end copy.read_rate!
                        h T0 m 60 * + i 5 * + 5 hist_sample
                    end
                    h T0 m 1 + 60 * + hist_write 0 assert=
                end
            end
            h hist_close
        end
        t top_free
    end
    file-here 0 hist_open let h:Hist in
        T0 0 0 0 let next fine minutes hours in
            h.db@ "samples" sq_rows sq-each c time:int span:int seconds:int cpu:int cpu_most:int in
                # nothing is missing and nothing is there twice (an hour's
                # row begins with the hour)
                span 3600 == if time next <= else time next == end assert-true
                time span + next!
                time span % 0 assert= cpu_most 1100 == span 5 == or assert-true
                span match
                    [5] => fine 1 + fine!
                    [60] => minutes 1 + minutes! seconds 60 assert= cpu 550 assert=
                    [3600] => hours 1 + hours! cpu 550 assert=
                    [_] => span 5 assert=
                end
            end
            next T0 21600 + assert=
            fine 120 >= minutes 100 > and hours 3 >= and assert-true
        end
        # what copy used: half of it
        h h first-minute dup 60 + hist_sum let row:HistRow uses in
            row.seconds@ 60 assert=
            0 let seen in
                uses HistUses.foreach let u:HistUse in
                    u.cpu@ 300 == if 1 seen! u.read@ 40000 assert= u.write@ 70000 assert= u.memory@ 3000 assert= end
                end end
                seen 1 assert=
            end
            row hfree uses hist_uses_free
        end
        h "programs" count-of 4 assert=
        h hist_close
    end
end

test "the file stays below its limit"
    a-machine let t:Top in
        file-here 1 hist_open let h:Hist in
            h.db@ sq_no_sync
            HIST_LEAST h.limit!
            h t T0 hist_begin
            # (each minute other programs: what is kept of them goes too)
            300 for m in
                12 for i in
                    m 30 % 0 == i 0 == and if t top_forget end
                    m 10 % 0 == i 0 == and if
                        12 for k in t m 100 * k + 40 + as Pid "ada" m k "a-program-%d-%d" sprintf 2dup top_add let p:TopProc in 700 k + p.cpu! k 1 + 1000 * p.memory! end end
                    end
                    h T0 m 600 * + i 5 * + 5 hist_sample
                end
                h T0 m 600 * + 60 + hist_write 0 assert=
            end
            h hist_close
        end
        t top_free
    end
    file-here file_size HIST_LEAST <= assert-true
    file-here 0 hist_open let h:Hist in
        # the newest is there, the oldest is not
        h hist_ends 1 assert= T0 299 600 * + 55 + assert= T0 >= assert-true
        # and no row names a program that is gone
        h.db@ "programs" sq_rows let c:SqRows in
            h.db@ "used" sq_rows sq-each program:int in c program sq_find assert-true end
            c sq_rows_free
        end
        h hist_close
    end
end

test "every hour how full the disks are"
    a-machine let t:Top in
        t.mounts@ 0 TopMounts.get let m:TopMount in
            t T0 1 5 recorded
            60000 m.used! t T0 60 + 1 5 recorded         # (the same hour)
            70000 m.used! t T0 3600 + 1 5 recorded
        end
        t top_free
    end
    T0 60 + 5 600 q( let t:Top in t.mounts@ 0 TopMounts.get TopMount.used@ 40000 assert= end ) with-past
    T0 3600 + 5 600 q( let t:Top in t.mounts@ 0 TopMounts.get TopMount.used@ 70000 assert= end ) with-past
end

# ---- A file in use, a writer that is killed ----------------------------------------

test "a file that is read just now: the samples wait"
    a-machine let t:Top in
        t T0 1 5 recorded
        file-here 1 hist_open file-here 0 hist_open let h:Hist reader:Hist in
            h.db@ 0 Sqlite.wait!
            100005 t.uptime! h t T0 5 + hist_begin
            h T0 5 + 5 hist_sample
            reader.db@ sq_hold
            h T0 10 + hist_write SQ_LOCKED assert=
            h T0 10 + 5 hist_sample
            reader.db@ sq_release
            h T0 15 + hist_write 0 assert=
            reader "samples" count-of 3 assert= reader "used" count-of 12 assert= reader "programs" count-of 4 assert=
            reader hist_close h hist_close
        end
        t top_free
    end
end

#refused [*, path:str, writes:flag | why:str] -> [*]
# Opening it throws, with that in the message.
word refused
    let path:str writes why:str in
        0 let err in
            try path writes hist_open hist_close catch err! end
            err err_msg why assert-contains
        end
    end
end

test "files that are none, and a second recorder"
    "no.db" scratch-path 0 "no.db" refused
    "x.txt" "not a database at all, but longer than a hundred bytes: ...................................................." write-scratch 1 "x.txt" refused
    "other.db" scratch-path 2dup sq_create let db:Sqlite in db "CREATE TABLE t(a)" sq_define drop db sq_close end
    2dup 1 "is not a history of l2 top" refused 0 "is not a history of l2 top" refused
    file-here 1 hist_open let h:Hist in file-here 1 "another l2 top records to" refused h hist_close end
    file-here 1 hist_open hist_close
end

#record-until-killed [* | path:str] -> [*]
# (a process of its own) Writes a minute after the other, with hardly a pause
# for who wants to read.  It ends with the test, however that ends.
word record-until-killed
    1 SIGKILL 0 0 0 syscall.prctl drop             # PR_SET_PDEATHSIG
    a-machine let path:str t:Top in
        path 1 hist_open let h:Hist in
            h.db@ sq_no_sync
            600 h.fine! 7200 h.minutes!
            h t T0 hist_begin
            h next-time let begins in
                20000 for m in
                    12 for i in i 60 * t.cpu! h begins m 60 * + i 5 * + 5 hist_sample end
                    h begins m 1 + 60 * + hist_write drop
                    3 sleep_ms
                end
            end
        end
    end
end

test "a recorder that is killed at any moment"
    # (each goes on where the one before was stopped)
    # (the scratch directory is the process's own: the path is made here)
    file-here T0 let path:str before in
        path 1 hist_open hist_close
        12 for round in
            fork let child in
                child 0 == if path record-until-killed 0 exit end
                # (once it has written something, and a moment)
                400 for
                    path 0 hist_open let h:Hist in h next-time h hist_close end before > if break end
                    50 sleep_ms
                end
                round 7 * sleep_ms
                child SIGKILL kill 0 assert=
                child wait_code 137 assert=
            end
            # opening it to read undoes a half
            path 0 hist_open let h:Hist in
                0 0 let rows next in
                    h.db@ "samples" sq_rows sq-each time:int span:int in
                        next if span 3600 == time next == or assert-true end
                        time span + next! rows 1 + rows!
                    end
                    rows if
                        # whole minutes only, with all their programs
                        next T0 - 60 % 0 assert=
                        next before > assert-true next before!
                        h.db@ "used" sq_rows let c:SqRows in c sq_count rows 4 * assert= c sq_rows_free end
                    end
                end
                h hist_close
            end
        end
    end
end

# ---- Times as people write them ------------------------------------------------------

test-each "a time as text" (
    "14:20" 1790000400        # T0 itself
) ( "14:21" 1789914060        # not yet today: yesterday's
) ( "3:00" 1789959600
) ( "03:00:05" 1789959605
) ( "yesterday 3:00" 1789873200
) ( "today 0:00" 1789948800
) ( "2026-09-20" 1789862400
) ( " 2026-09-20  23:59 " 1789948740
) ( "-90s" 1790000310
) ( "-2h" 1789993200
) ( "-1d" 1789914000 )
    # (in UTC: the first of this process's variables gives way to TZ)
    envp "TZ=UTC0\0" drop !
    let s:str want in s T0 hist_time 1 assert= want assert= end
end

test-each "what is no time" ( "" ) ( "3" ) ( "24:00" ) ( "3:60" ) ( "3:00 x" ) ( "2026-02-30" ) ( "2026-13-01 3:00" ) ( "-2" ) ( "-h" ) ( "tomorrow 3:00" ) ( "3:00:00:00" )
    T0 hist_time 0 assert= 0 assert=
end

# ---- The program ----------------------------------------------------------------------

#no-machine [*] -> [*]
# The directory of a machine that has nothing but a processor.
word no-machine
    "m/proc" scratch-path mkdir_p drop
    "m/proc/stat" "cpu  1 0 1 8 0 0 0 0 0 0\ncpu0 1 0 1 8 0 0 0 0 0 0\n" write-scratch 2drop
end

#past [*, args | args_len] -> [*]
# Runs the monitor (built the first time) with the history in the scratch
# directory, in UTC, its own machine an empty directory.
word past
    let a an in
        no-machine
        __top_tool "l2top" _sup_tool dup strlen cmd_new "--root" cmd_arg "m" scratch-path cmd_arg
        "--history" cmd_arg file-here cmd_arg a an args
        scratch cmd_cwd "NO_COLOR" "1" cmd_env "TZ" "UTC0" cmd_env run
    end
end

#past-keys [*, at, at_len, keys | keys_len] -> [*]
# The screen at that time after the keys.
word past-keys
    let at:str keys:str in
        no-machine
        __top_tool "l2top" _sup_tool dup strlen cmd_new "--root" cmd_arg "m" scratch-path cmd_arg
        "--history" cmd_arg file-here cmd_arg "--screen" cmd_arg "40x140" cmd_arg "--at" cmd_arg at cmd_arg "--keys" cmd_arg keys cmd_arg
        scratch cmd_cwd "NO_COLOR" "1" cmd_env "TZ" "UTC0" cmd_env run
        0 code assert=
    end
end

#line-with [*, text:str | what:str] -> [* | line:str]
# The first line that holds it, "" for none.
word line-with
    let text:str what:str in
        while text.len do
            text '\n' str_cut drop text! let line:str in line what contains? if line ret end end
        end
        ""
    end
end

#two-minutes [*] -> [*]
# A history of two minutes; in the second one worker is gone and big there.
word two-minutes
    a-machine let t:Top in
        t T0 12 5 recorded
        t 30 top_find let p:TopProc in 0 p.cpu! 0 p.memory! 0 p.write_rate! end
        t 77 "ada" "big" "big" top_add let p:TopProc in 900 p.cpu! 7000000000 p.memory! end
        900 t.cpu!
        t T0 60 + 12 5 recorded
        t top_free
    end
end

test "a time that is over, printed"
    two-minutes
    "--once --at 2026-09-21" past 0 code assert= err "the record begins here" assert-contains out "box  2026-09-21 14:20:00 (5 s)" assert-starts-with
    "--json --at -1s" past 0 code assert=
    out json_parse let j in
        j "time" json_get json_int T0 115 + assert= j "span" json_get json_int 5 assert=
        j "host" json_get json_str "box" assert-str=
        j "processes" json_get 0 json_at let p in
            p "name" json_get json_str "big" assert-str=
            p "read" json_get json_type JSON_NULL assert= p "threads" json_get json_type JSON_NULL assert=
        end
        j json_free
    end
end

test "going through time on the screen"
    two-minutes
    "2026-09-21 14:20:58" "" past-keys
    out " box  2026-09-21 14:20:55 (5 s)  up 1d 03:47  load 1.50" assert-starts-with
    out "  the past" assert-contains out "worker" assert-contains out "big" assert-not-contains out "4 processes, 9 threads, 2 running" assert-contains
    # (the machine of now is read on, and is another one)
    out "cpu" line-with "40.0" assert-contains
    # root's: not known what it read
    out "init" line-with "?" assert-contains
    out "READ/s" assert-contains out "THR" assert-not-contains out "14:21" assert-contains
    "2026-09-21 14:20:58" "]" past-keys out "14:21:00 (5 s)" assert-contains out "big" assert-contains out "worker" assert-not-contains
    "2026-09-21 14:20:58" "][" past-keys out "14:20:55 (5 s)" assert-contains
    "2026-09-21 14:20:58" "}" past-keys out "14:21:55 (5 s)" assert-contains out "the record ends here" assert-contains
    "2026-09-21 14:20:58" "{" past-keys out "14:20:00 (5 s)" assert-contains out "the record begins here" assert-contains
    "2026-09-21 14:20:58" "@2026-09-21 14:21:07\r" past-keys out "14:21:05 (5 s)" assert-contains
    "2026-09-21 14:20:58" "@noon\r" past-keys out "a time is 3:00" assert-contains out "14:20:55 (5 s)" assert-contains
    # the programs of the whole time: both
    "2026-09-21 14:21:58" "w" past-keys out "13:22:00 (1 h)" assert-contains out "worker" assert-contains out "big" assert-contains
    "2026-09-21 14:21:58" "2" past-keys out "13:22" assert-contains
    "2026-09-21 14:21:58" "2+" past-keys out "08:22" assert-contains
    "2026-09-21 14:21:58" "2-" past-keys out "14:12" assert-contains
    # no signal, and back to now
    "2026-09-21 14:20:58" "k" past-keys out "no signal goes there" assert-contains
    "2026-09-21 14:20:58" "\rk" past-keys out "started    2026-09-20 10:33:23" assert-contains out "signal for" assert-not-contains
    "2026-09-21 14:20:58" "3" past-keys out "44.4" assert-contains
    "2026-09-21 14:20:58" "4" past-keys out "all" line-with "300B" assert-contains
    "2026-09-21 14:20:58" "l" past-keys out "  the past" assert-not-contains out "worker" assert-not-contains
end

test "when nothing is recorded"
    "--once --at 3:00" past code 2 assert= err "nothing is recorded: start `l2 top --record`" assert-contains
    "--once --at noon" past code 2 assert= err "--at takes a time" assert-contains
    "--limit 5" past code 2 assert= err "--limit and --arguments go with --record" assert-contains
    "--record --interval 0" past code 2 assert= err "--record takes an --interval" assert-contains
    "--record --limit x" past code 2 assert= err "--limit takes megabytes" assert-contains
end

#record-some [*, args | args_len] -> [*]
# Runs `l2 top --record` on this machine until it has a sample.  (How long
# that takes is the machine's affair: longer each time.)
word record-some
    let a an in
        8 for round in
            __top_tool "l2top" _sup_tool dup strlen cmd_new "--record" cmd_arg "--interval" cmd_arg "1" cmd_arg "--history" cmd_arg file-here cmd_arg a an args
            cmd_tied let cmd in
                "/dev/null" O_WRONLY O_CLOEXEC bor 0 open_file let nowhere:Fd in
                cmd 0 as Fd 1 as Fd nowhere cmd_spawn_fds let child in
                    round 1 + 1100 * 1000 + sleep_ms
                    child SIGTERM kill 0 assert=
                    child wait_code 0 assert=
                end nowhere close ignore end
                cmd cmd_free
            end
            file-here 0 hist_open let h:Hist in h "samples" count-of h hist_close end if ret end
        end
        0 assert-true
    end
end

test "recording this machine until SIGTERM"
    "" record-some
    # (this test itself runs: its command is not in the file, its name may be)
    file-here 0 hist_open let h:Hist in
        h.db@ "programs" sq_rows sq-each c name:str in name.len assert-true c 5 sq_null? assert-true end
        h.db@ "used" sq_rows let c:SqRows in c sq_count 0 assert> c sq_rows_free end
        h.db@ "samples" sq_rows sq-each memory:int processes:int in memory 0 assert> processes 0 assert> end
        h hist_close
    end
    "--arguments" record-some
    file-here 0 hist_open let h:Hist in
        0 let some in
            h.db@ "programs" sq_rows sq-each command:str in command.len if 1 some! end end
            some 1 assert=
        end
        h hist_close
    end
end

test "who stops `l2 top --record` stops the one that writes"
    "l2" root-path cmd_new "top" cmd_arg "--record" cmd_arg "--history" cmd_arg file-here cmd_arg cmd_tied let cmd in
        "/dev/null" O_WRONLY O_CLOEXEC bor 0 open_file let nowhere:Fd in
            cmd 0 as Fd nowhere nowhere cmd_spawn_fds let child in
                # (the file is made when the signals are waited for already)
                1000 for file-here file_size 0 > if break end 20 sleep_ms end
                child SIGTERM kill 0 assert=
                # l2 itself would have died of it: 143
                child wait_code 0 assert=
            end
            nowhere close ignore
        end
        cmd cmd_free
    end
    # nobody holds the file any more
    file-here 1 hist_open hist_close
end

test "other programs read it, while it is written too"
    two-minutes
    a-machine let t:Top in
        file-here 1 hist_open let h:Hist in
            100200 t.uptime! h t T0 200 + hist_begin
            "/usr/bin/sqlite3" file_mode 0 >= if
                h.path@ "sqlite3 -csv '%s' \"select name, sum(u.cpu * s.span) / 1000 from used u join samples s on s.time = u.time join programs p on p.id = u.program group by name order by 2 desc limit 2; pragma integrity_check\"" sprintf sh-ok
                out "big,54\nworker,42\nok\n" assert-str=
            end
            h T0 200 + 5 hist_sample h T0 205 + hist_write 0 assert=
            h hist_close
        end
        t top_free
    end
end
