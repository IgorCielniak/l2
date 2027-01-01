# The system monitor (`l2 top`, tools/top/main.sl) and what it is made of: the
# parsers of /proc's texts (stdlib/proc.sl) with texts recorded here, the
# model (tools/top/model.sl) on a directory with such files that change between
# two reads (rates, processes that start and end, a container's limits, the
# tree), charts on a screen (stdlib/tui/charts.sl), and the program itself:
# printed once, as JSON, its screens without a terminal (--root, --screen,
# --keys), and on a pseudo-terminal (another size, stopped, killed, a signal
# to a process of the test's own).
#
#   selfhost/l2s tools/l2tests/test_l2top.sl -o build/l2tests/test_l2top
#   build/l2tests/test_l2top

import ./tools_support.sl
import fmt.sl
import pty.sl
import json.sl
import process.sl
import tui/vt.sl
import ../top/model.sl
import ../top/network.sl
import tui/charts.sl

global __top_tool           # the program this test built (a path), or 0

const TICK 1000000000

# ---- A machine made of files ------------------------------------------------

# Writes a file of the machine in the scratch directory's `m`.
[*, name:str | text:str] -> [*]
word put-file
    let name:str text:str in
        "m/" name str_cat scratch-path let path:str in
            path path_dir mkdir_p 0 assert=
            path text file_write 0 assert=
            path str_free
        end
    end
end

# A process: its stat, status and command line (`NAME --run`).
[*, pid:Pid, name:str, state:int, parent:int, ticks:int, start:int, pages:int | uid:int] -> [*]
word put-proc
    let pid name:str state parent ticks start pages uid in
        pid name state parent ticks start pages
        "%d (%s) %c %d 1 1 0 -1 4194560 10 0 0 0 %d 0 0 0 20 0 2 0 %d 1000000 %d 0 0 0\n" sprintf let text:str in
            pid "proc/%d/stat" sprintf text put-file
        end
        name uid uid uid uid "Name:\t%s\nState:\tS (sleeping)\nUid:\t%d\t%d\t%d\t%d\nVmRSS:\t    1234 kB\nThreads:\t2\n" sprintf let text:str in
            pid "proc/%d/status" sprintf text put-file
        end
        pid "proc/%d/cmdline" sprintf name "\0--run\0" str_cat put-file
    end
end

# A machine with two cores, 8 GiB, a disk, two interfaces and four
# processes: its directory.
[*] -> [*, root:ptr | root_len:int]
word machine
    "proc/sys/kernel/hostname" "box\n" put-file
    "etc/passwd" "root:x:0:0::/:/bin/sh\nada:x:1000:1000::/home/ada:/bin/sh\n" put-file
    "proc/loadavg" "0.50 1.25 2.00 2/345 999\n" put-file
    "proc/uptime" "93784.51 1000.00\n" put-file
    "proc/stat" "cpu  100 0 100 800 0 0 0 0 0 0\ncpu0 50 0 50 400 0 0 0 0 0 0\ncpu1 50 0 50 400 0 0 0 0 0 0\nintr 5\n" put-file
    "proc/meminfo" "MemTotal:        8388608 kB\nMemFree:         1048576 kB\nMemAvailable:    6291456 kB\nBuffers:          1024 kB\nCached:          4194304 kB\nSwapTotal:       2097152 kB\nSwapFree:        1048576 kB\n" put-file
    "proc/diskstats" "   8       0 sda 10 0 2000 0 10 0 4000 0 0 0 0\n   8       1 sda1 10 0 2000 0 10 0 4000 0 0 0 0\n" put-file
    "sys/block/sda/device/model" "x" put-file
    "proc/self/mountinfo" "22 1 8:1 / / rw,relatime - ext4 /dev/sda1 rw\n23 22 0:5 / /proc rw - proc proc rw\n24 22 8:1 /x /again\\040here rw - ext4 /dev/sda1 rw\n" put-file
    "sizes" "/ 100000000000 40000000000 30000000000\n" put-file
    "proc/net/dev" "Inter-|   Receive                                                |  Transmit\n face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed\n    lo: 500 1 0 0 0 0 0 0 500 1 0 0 0 0 0 0\n  eth0: 1000 1 1 0 0 0 0 0 2000 1 0 0 0 0 0 0\n" put-file
    "proc/net/route" "Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\neth0\t00000000\t0101A8C0\t0003\t0\t0\t0\t00000000\n" put-file
    1 "init" 'S' 0 500 10 100 0 put-proc
    20 "shell" 'S' 1 100 200 200 1000 put-proc
    30 "worker" 'R' 20 1000 300 5000 1000 put-proc
    31 "odd) (name" 'Z' 20 0 310 0 1000 put-proc
    "m" scratch-path
end

# Runs the monitor (built the first time) on the machine, with the
# arguments (split at spaces).
[*, args:ptr | args_len:int] -> [*]
word l2top
    let a an in
        __top_tool "l2top" _sup_tool dup strlen cmd_new "--root" cmd_arg "m" scratch-path cmd_arg a an args
        scratch cmd_cwd "NO_COLOR" "1" cmd_env run
    end
end

# The same with keys typed on a screen (`--screen 30x100`).
[*, args:ptr, args_len:int, keys:ptr | keys_len:int] -> [*]
word l2top-keys
    let a an k kn in
        __top_tool "l2top" _sup_tool dup strlen cmd_new "--root" cmd_arg "m" scratch-path cmd_arg a an args
        "--keys" cmd_arg k kn cmd_arg scratch cmd_cwd run
    end
end

# The first line that holds it, "" for none.
[*, text:str | what:str] -> [* | line:str]
word line-with
    let text:str what:str in
        while text.len do
            text '\n' str_cut drop text! let line:str in line what contains? if line ret end end
        end
        ""
    end
end

# ---- The parsers --------------------------------------------------------------

test "words and numbers of a line"
    "  12 abc" proc_num let n rest:str in n 12 assert= rest " abc" assert-str= end
    "12.75 x" proc_num drop drop 12 assert=
    "abc 7" proc_num let n rest:str in n 0 assert= rest " 7" assert-str= end
    " one two" scan_word let a:str b:str in a "one" assert-str= b scan_word 2drop "two" assert-str= end
    "a\nb" scan_line let a:str b:str in a "a" assert-str= b "b" assert-str= end
    "" scan_word let a:str b:str in a "" assert-str= b "" assert-str= end
end

test "a process's stat line, with any name"
    ProcStat.size halloc as ProcStat let p:ProcStat in
        p "42 (a) (b\nc) R 7 1 1 0 -1 4194560 10 0 0 0 30 12 0 0 20 -5 3 0 777 1000000 25 0 0\n" ProcStat.parse assert-true
        p.pid@ 42 assert= p.name@ p.name_len@ "a) (b\nc" assert-str= p.state@ 'R' assert=
        p.parent@ 7 assert= p.ticks@ 42 assert= p.nice@ -5 assert= p.threads@ 3 assert=
        p.start@ 777 assert= p.memory@ 102400 assert=
        p "" ProcStat.parse 0 assert=
        p "42 (cut" ProcStat.parse 0 assert=
        p hfree
    end
end

test "command lines and status values"
    "ls\0-l\0a b\0\0" str_copy let c:str in c proc_command "ls -l a b" assert-str= c str_free end
    "x\ny\e[2J\0" str_copy let c:str in c proc_command "x?y?[2J" assert-str= c str_free end
    "Name:\tx\nVmRSS:\t   12 kB\nThreads:\t3\n" let s:str in
        s "VmRSS" proc_status "12 kB" assert-str= s "Threads" proc_status "3" assert-str=
        s "Vm" proc_status "" assert-str= "" "Vm" proc_status "" assert-str=
    end
    "root:x:0:0::/:/bin/sh\nada:x:1000:1000::/:\n" let s:str in
        s 1000 id_name 1 assert= "ada" assert-str= s 5 id_name 0 assert= "" assert-str=
    end
end

test "texts that are cut anywhere, or are no such text"
    "cpu  1 2 3\ncpu0 1\n\n8 0 sda 1 0 2 3\n eth0: 5 6\n22 1 8:1 / /mnt rw - ext4\n42 (x) R 1\nMemTotal: \n" let all:str in
        ProcMem.size halloc as ProcMem ProcStat.size halloc as ProcStat let m:ProcMem p:ProcStat in
            all.len 1 + for i in
                all.ptr i str_copy let s:str in
                    q( drop ) let q in
                        s q proc_cpus s q proc_disks s q proc_nets s q proc_mounts
                        q qfree
                    end
                    m s ProcMem.parse drop p s ProcStat.parse drop
                    s proc_load 2drop 2drop drop
                    s "eth0" proc_default_route? drop s 0 id_name drop 2drop s "x" proc_status 2drop s proc_command 2drop
                    s str_free
                end
            end
            m hfree p hfree
        end
    end
end

# The machine that top_open read.
[*, t:Top|0 | err:Err] -> [* | t:Top]
word opened
    0 assert=
    let t:Top in t 0 == if "nothing was read" fail-test end t end
end

# ---- The model ------------------------------------------------------------------

test "two reads of a machine: rates, shares, users"
    machine 1 TICK * top_open opened let t:Top in
        t.host@ t.host_len@ "box" assert-str= t.container_len@ 0 assert= t.uptime@ 93784 assert=
        t 0 Top.loads@[] 50 assert= t 2 Top.loads@[] 200 assert=
        t.cpu@ 0 assert= t.net_in@ 0 assert= t.disk_read@ 0 assert=
        t.memory@ 8589934592 assert= t.memory_used@ 2147483648 assert= t.swap_used@ 1073741824 assert=
        t.mounts@ TopMounts.len 1 assert=
        t.mounts@ 0 TopMounts.get let m:TopMount in m.used@ 60000000000 assert= m.available@ 30000000000 assert= end
        t.procs@ ProcList.len 4 assert= t.running@ 1 assert= t.threads@ 8 assert=
        # two seconds later
        "proc/stat" "cpu  200 0 100 900 0 0 0 0 0 0\ncpu0 150 0 50 400 0 0 0 0 0 0\ncpu1 50 0 50 500 0 0 0 0 0 0\n" put-file
        "proc/diskstats" "   8       0 sda 10 0 6000 0 10 0 4100 0 0 0 0\n   8       1 sda1 10 0 6000 0 10 0 4100 0 0 0 0\n" put-file
        "proc/net/dev" "x\ny\n    lo: 9500 1 0 0 0 0 0 0 9500 1 0 0 0 0 0 0\n  eth0: 5000 1 1 0 0 0 0 0 2400 1 0 0 0 0 0 0\n" put-file
        30 "worker" 'R' 20 1150 300 5000 1000 put-proc
        t 3 TICK * top_read
        t.cpu@ 500 assert=
        t.cores@ 1 TopCores.get TopCore.use@ 1000 assert= t.cores@ 2 TopCores.get TopCore.use@ 0 assert=
        # (sectors of 512 bytes; the part is not counted again, nor is lo)
        t.disk_read@ 1024000 assert= t.disk_write@ 25600 assert= t.net_in@ 2000 assert= t.net_out@ 200 assert=
        t t.mounts@ 0 TopMounts.get top_mount_dev TopDev.read_rate@ 1024000 assert=
        t 30 top_find let p:TopProc in
            p.cpu@ 750 assert= p.memory@ 20480000 assert= p.user@ TopUser.name@ p.user@ TopUser.name_len@ "ada" assert-str=
            p.command@ p.command_len@ "worker --run" assert-str=
        end
        # (counters that went back, as an interface that was made anew has)
        "proc/net/dev" "  eth0: 10 1 1 0 0 0 0 0 20 1 0 0 0 0 0 0\n" put-file
        t 4 TICK * top_read
        t.net_in@ 0 assert= t.nets@ TopNets.len 1 assert=
        t.past_cpu@ ring_len 3 assert=
        t top_free
    end
end

test "what each process has the disks do"
    machine 1 TICK * top_open opened let t:Top in
        # (nobody asked for it yet)
        t 30 top_find TopProc.read_rate@ -1 assert=
        1 t.io!
        "proc/30/io" "rchar: 9\nwchar: 9\nsyscr: 1\nsyscw: 1\nread_bytes: 5000\nwrite_bytes: 7000\ncancelled_write_bytes: 1\n" put-file
        t 2 TICK * top_read
        # (what it did before is not known to be of now)
        t 30 top_find TopProc.read_rate@ -1 assert=
        "proc/30/io" "read_bytes: 9000\nwrite_bytes: 7600\ncancelled_write_bytes: 1\n" put-file
        # one that has just begun: all it did
        40 "fresh" 'R' 20 0 9378390 5000 1000 put-proc
        "proc/40/io" "read_bytes: 400\nwrite_bytes: 0\n" put-file
        t 4 TICK * top_read
        t 30 top_find let p:TopProc in p.read_rate@ 2000 assert= p.write_rate@ 300 assert= end
        t 40 top_find let p:TopProc in p.read_rate@ 200 assert= p.write_rate@ 0 assert= end
        # another user's: Linux does not tell
        t 1 top_find let p:TopProc in p.read_rate@ -1 assert= p.write_rate@ -1 assert= end
        t TopBy.read -1 top_sort t.procs@ 0 ProcList.get TopProc.pid@ 30 assert=
        t top_free
    end
end

test "processes that end, and numbers used again"
    machine 1 TICK * top_open opened let t:Top in
        "m/proc/30" scratch-path rm_tree 0 assert=
        # (one that is there still, but not to be read any more)
        "m/proc/31/stat" scratch-path unlink 0 assert=
        20 "other" 'R' 1 7 900 200 0 put-proc
        t 2 TICK * top_read
        t 30 top_find 0 assert= t 31 top_find 0 assert= t.procs@ ProcList.len 2 assert=
        t 20 top_find let p:TopProc in
            p.name@ p.name_len@ "other" assert-str= p.cpu@ 70 assert= p.user@ TopUser.uid@ 0 assert=
        end
        t top_free
    end
end

test "nothing leaks over many reads"
    machine 1 TICK * top_open opened let t:Top in
        t 2 TICK * top_read
        0 let blocks in
            30 for i in
                # (three numbers, each time of other processes)
                40 i 3 % + as Pid "one" 'S' 1 i i 1 0 put-proc
                halloc_count t i 3 + TICK * top_read halloc_count swap - blocks+!
            end
            blocks 20 assert<
        end
        t top_free
    end
end

test "a container: its limit, and what is the host's"
    machine 2drop
    "run/systemd/container" "docker\n" put-file
    "sys/fs/cgroup/memory.max" "1073741824\n" put-file
    "sys/fs/cgroup/memory.current" "536870912\n" put-file
    "sys/fs/cgroup/memory.stat" "anon 5\ninactive_file 134217728\n" put-file
    "m" scratch-path TICK top_open opened let t:Top in
        t.memory@ 1073741824 assert= t.memory_used@ 402653184 assert= t.host_memory@ 0 assert= t.host_cpu@ 1 assert=
        64 strbuf_new t top_title let sb in sb strbuf_str "box (docker, processor of the host)" assert-str= sb strbuf_free end
        t top_free
    end
    "sys/fs/cgroup/memory.max" "max\n" put-file
    "m" scratch-path TICK top_open opened let t:Top in
        t.memory@ 8589934592 assert= t.host_memory@ 1 assert=
        t top_free
    end
end

test "files that are missing"
    "nowhere" scratch-path TICK top_open ENOENT neg assert= drop
    halloc_count let before in
        "nowhere" scratch-path let p:str in p TICK top_open ignore drop p str_free end
        halloc_count before assert=
    end
    # (only that one)
    "proc/stat" "cpu  1 0 1 8 0 0 0 0 0 0\n" put-file
    "m" scratch-path TICK top_open opened let t:Top in
        t 2 TICK * top_read
        t.procs@ ProcList.len 0 assert= t.memory@ 0 assert= t.mounts@ TopMounts.len 0 assert=
        t top_tree
        256 strbuf_new t t.procs@ 10 top_text let sb in sb strbuf_str "0 processes" assert-contains sb strbuf_free end
        t t.procs@ 10 top_json json_free
        t top_free
    end
end

test "a process of the running machine that ends"
    "" monotonic_ns top_open opened let t:Top in
        t getpid top_find let me:TopProc in me.threads@ 1 assert= me.memory@ 0 assert> end
        "sleep" cmd_new "987.5" cmd_arg let cmd in
            cmd cmd_spawn 0 assert= let child in
                t monotonic_ns top_read
                t child top_find let p:TopProc in p assert-true p.parent@ getpid assert= end
                child SIGKILL kill 0 assert= child wait_code 137 assert=
                t monotonic_ns top_read
                t child top_find 0 assert=
            end
            cmd cmd_free
        end
        t top_free
    end
end

# The processes' numbers in their order, those under a folded one left out.
[* | t:Top] -> [* | text:str]
word order
    let t:Top in
        64 strbuf_new t.procs@ foreach let p:TopProc in
            p top_hidden? not if p.pid@ as int strbuf_append_int " " strbuf_append end
        end end
        strbuf_detach
    end
end

test "sorting, and the tree"
    machine TICK top_open opened let t:Top in
        t TopBy.memory -1 top_sort t order "30 20 1 31 " assert-str=
        t TopBy.command 1 top_sort t order "1 31 20 30 " assert-str=
        t TopBy.user 1 top_sort t order "20 30 31 1 " assert-str=
        t TopBy.time -1 top_sort t top_tree t order "1 20 30 31 " assert-str=
        t 30 top_find TopProc.depth@ 2 assert=
        32 strbuf_new t 30 top_find strbuf_append_branch let sb in sb strbuf_str "  ├─ " assert-str= sb strbuf_free end
        32 strbuf_new t 31 top_find strbuf_append_branch let sb in sb strbuf_str "  └─ " assert-str= sb strbuf_free end
        t 20 top_find 1 TopProc.folded! t order "1 20 " assert-str=
        # two that are each other's parent, and one that is its own
        1 "init" 'S' 20 500 10 100 0 put-proc
        31 "self" 'S' 31 0 310 0 0 put-proc
        t 2 TICK * top_read
        t TopBy.pid 1 top_sort t top_tree t.procs@ ProcList.len 4 assert=
        t top_free
    end
end

test-each "numbers as text" (
    0 "0B" "0:00" "0.0"
) ( 999 "999B" "16:39" "99.9"
) ( 1000 "1.0K" "16:40" "100"
) ( 10240 "10K" "2:50:40" "1024"
) ( 1023995 "1.0M" "11d 20:26" "102400"
) ( 90061 "88K" "1d 01:01" "9006" )
    let n short:str clock:str share:str in
        32 strbuf_new n strbuf_append_short dup strbuf_str short assert-str=
        strbuf_reset n strbuf_append_clock dup strbuf_str clock assert-str=
        strbuf_reset n strbuf_append_share dup strbuf_str share assert-str=
        strbuf_free
    end
end

# ---- Charts on a screen -----------------------------------------------------------

test "coloured text on a screen"
    2 30 tui_screen_new let scr in
        scr 0 1 "a\e[1;31mb\e[0mc\e[38;5;200md\e[2Ke\e[" 0 20 tui_put_sgr 6 assert=
        scr 0 1 tui_cell scr 0 3 tui_cell let c1 a1 c3 a3 in c1 'a' assert= a1 0 assert= c3 'c' assert= a3 0 assert= end
        scr 0 2 tui_cell let c a in c 'b' assert= a TUI_BOLD TUI_RED tui_fg assert= end
        scr 0 4 tui_cell nip 0 200 tui_fg assert=
        scr 1 0 "long text" 0 4 tui_put_sgr 4 assert=
        scr tui_screen_free
    end
end

test "a chart in a rectangle"
    12 40 tui_screen_new chart_new let scr c:Chart in
        c "load" chart_title 0 c.color! 1 c.ascii!
        3 cells halloc let v in
            v 0 1 cell! v 1 5 cell! v 2 9 cell!
            c "x" v 3 chart_series
            scr 1 2 8 30 c q( chart_lines ) tui_chart
            v hfree
        end
        scr tui_text let s:str in
            s "\n  load\n" assert-starts-with
            s '\n' split_char let lines in
                lines 9 strlist_get rtrim nip 0 assert=
                lines strlist_len for i in lines i strlist_get tui_width 32 assert<= end
                lines strlist_free
            end
        end
        c chart_free scr tui_screen_free
    end
end

# ---- The program --------------------------------------------------------------------

test "printed once"
    machine 2drop
    "--once" l2top 0 code assert= err "" assert-str=
    out "box  up 1d 02:03  load 0.50 1.25 2.00\n" assert-starts-with
    out "memory  2.0G of 8.0G, swap 1.0G of 2.0G\n" assert-contains
    out "/  56G of 93G, 28G left\n" assert-contains
    out "4 processes, 8 threads, 1 running\n" assert-contains
    out "worker" line-with "     30 ada       R    0.0    0.2   20M      0:10 worker --run" assert-str=
    "--once --sort memory --count 1" l2top 0 code assert=
    out "worker" assert-contains out "shell" assert-not-contains
    "--once --filter ADA --tree" l2top 0 code assert=
    out "init --run" assert-not-contains out "└─ shell --run\n" assert-contains
    out "  ├─ worker --run\n" assert-contains
end

test "as JSON"
    machine 2drop
    "--json --sort pid" l2top 0 code assert=
    out json_parse let j in
        j assert-true
        j "host" json_get json_str "box" assert-str=
        j "processes" json_get let list in
            list json_len 4 assert=
            list 0 json_at "read" json_get json_type JSON_NULL assert=
            list 0 json_at "sent" json_get json_type JSON_NULL assert=
            list 3 json_at "name" json_get json_str "odd) (name" assert-str=
            list 2 json_at "memory" json_get json_int 20480000 assert=
        end
        # (not asked of a copy's files)
        j "network_by_process" json_get json_type JSON_NULL assert=
        j json_free
    end
end

test-each "arguments that are wrong" (
    "--sort size" "--sort takes pid, user"
) ( "--interval 0" "--interval takes seconds"
) ( "--interval x" "--interval takes seconds"
) ( "--once --count x" "--count takes a number"
) ( "--screen 10" "--screen takes ROWSxCOLS"
) ( "--nothing" "nothing"
) ( "" "needs a terminal" )
    let a an m mn in machine 2drop a an l2top code 2 assert= err m mn assert-contains end
end

test "the processes on a screen"
    machine 2drop
    "--screen 30x100" "" l2top-keys 0 code assert=
    out " 1 processes   2 charts   3 disks   4 network" assert-contains
    out " 0  ···" assert-contains out "4 processes, 8 threads, 1 running" assert-contains
    # wide enough: what they read and write, where it is known
    out "READ/s" assert-not-contains
    "--screen 30x120" "" l2top-keys out "READ/s WRITE/s" assert-contains out "worker" line-with " ?       ? " assert-contains
    # sorted by the memory, the greatest first
    "--screen 30x100" "M" l2top-keys
    out "MEM▼" assert-contains
    out "worker --run" index_of out "shell --run" index_of assert<
    "--screen 30x100" "Mr" l2top-keys out "shell --run" index_of out "worker --run" index_of assert<
    "--screen 30x100" "t" l2top-keys out "└─ shell --run" assert-contains out "  ├─ worker --run" assert-contains
    # a filter; Esc takes it away
    "--screen 30x100" "/work\r" l2top-keys out "worker --run" assert-contains out "init --run" assert-not-contains out "filter: work" assert-contains
    "--screen 30x100" "/work\n\e" l2top-keys out "init --run" assert-contains
end

test "the windows"
    machine 2drop
    "--screen 30x100" "/worker\r\r" l2top-keys
    out "─ 30 worker ─" assert-contains out "command    worker --run" assert-contains out "parent     20 shell" assert-contains
    out "memory     1234 kB" assert-contains
    "--screen 30x100" "?" l2top-keys out "everything about the process" assert-contains
    # a signal is asked for twice; one of recorded processes cannot be sent
    "--screen 30x100" "/worker\rk" l2top-keys out "signal for 30 worker" assert-contains out "│ TERM " assert-contains
    "--screen 30x100" "/worker\rk\r" l2top-keys out "Send SIGTERM to 30 (worker)?" assert-contains
    "--screen 30x100" "/worker\rk\rn" l2top-keys out "nothing sent" assert-contains
    "--screen 30x100" "/worker\rk\ry" l2top-keys out "30 has ended" assert-contains
end

test "the other views"
    machine 2drop
    "--screen 30x100" "2" l2top-keys out "processor" assert-contains out "network, a second" assert-contains
    "--screen 30x100" "3" l2top-keys out "/dev/sda1" line-with "ext4" assert-contains out "66.7" assert-contains
    "--screen 30x100" "4" l2top-keys out "eth0" line-with "1000B" assert-not-contains out "eth0" assert-contains
    "--screen 30x100" "\t\t\t\t" l2top-keys out "COMMAND" assert-contains
end

test "what each program sends and receives: the numbers"
    # (counting itself needs a kernel that lets us: test_bpf.sl tries it in one)
    machine TICK top_open opened let t:Top in
        t.net_known@ 0 assert= t 20 top_find TopProc.send_rate@ -1 assert=
        # a copy of files: nothing is asked of this machine
        t top_net_open t.net_known@ 0 assert= t.net_why_len@ 0 assert=
        t 20 top_find let p:TopProc in 3000 p.send_rate! 0 p.receive_rate! end
        t 31 top_find let p:TopProc in 1000 p.send_rate! 5000 p.receive_rate! end
        t 30 top_find let p:TopProc in 0 p.send_rate! 1 p.receive_rate! end
        t 10 top_talkers let ps in
            ps ProcList.len 3 assert= ps 0 ProcList.get TopProc.pid@ 31 assert= ps 2 ProcList.get TopProc.pid@ 30 assert= ps ProcList.free
        end
        t 1 top_talkers let ps in ps ProcList.len 1 assert= ps 0 ProcList.get TopProc.pid@ 31 assert= ps ProcList.free end
        t TopBy.send -1 top_sort t.procs@ 0 ProcList.get TopProc.pid@ 20 assert=
        t TopBy.receive -1 top_sort t.procs@ 0 ProcList.get TopProc.pid@ 31 assert=
        t top_free
    end
end

test "what each program sends and receives: why it is not known"
    EPERM neg net_why "needs root" assert-str=
    EXDEV neg net_why "not in a container" assert-str=
    machine 2drop
    "--screen 30x100 --sort send" "4" l2top-keys 0 code assert= out "by program" assert-not-contains
    # on this machine: the numbers, or a line that says why not
    __top_tool "l2top" _sup_tool dup strlen cmd_new "--screen 30x140 --keys 4" args run
    0 code assert= err "" assert-str= out "by program: " contains? out "SEND/s  RECV/s" contains? or assert-true
    __top_tool "l2top" _sup_tool dup strlen cmd_new "--screen 30x140 --no-bpf --keys 4" args run
    0 code assert= out "by program" assert-not-contains out "RECV/s" assert-not-contains
end

test-each "any size" ( "1x1" ) ( "1x80" ) ( "2x10" ) ( "3x3" ) ( "5x20" ) ( "8x200" ) ( "12x40" ) ( "24x80" ) ( "60x20" ) ( "50x300" )
    let s sn in
        machine 2drop
        "" "2" "3" "4" "?" "k" "\r" "k\r" "/x" 9 for
            let k kn in "--screen " s sn str_cat k kn l2top-keys 0 code assert= end
        end
    end
end

# ---- On a terminal -----------------------------------------------------------------

# Reads what the program draws until the screen holds the text; 0 after
# twenty seconds, or when the program is gone.
[*, vt:VT, master:Fd | want:str] -> [* | found:int]
word wait-for
    let vt master:Fd want:str in
        1000 for
            master 20 pty_read_all let o:str in vt o vt_feed o str_free end
            vt vt_text drop let s:str in s want contains? s str_free end
            if 1 ret end
        end
        0
    end
end

# Runs the monitor on the running machine on a terminal of 30 rows and 100
# columns: q is to end it.
[*, filter:str | q:(vt:any master:Fd pid:any -> )] -> [*]
word on-terminal
    let filter:str q in
        __top_tool "l2top" _sup_tool dup strlen cmd_new "--filter" cmd_arg filter cmd_arg "TERM" "xterm" cmd_env let cmd in
            30 100 vt_new let vt in
                cmd 30 100 pty_spawn 0 assert= let pid master:Fd in
                    vt master filter wait-for assert-true
                    vt vt_alt? 1 assert=
                    vt master pid q qcall
                    # (killed, another process gives the terminal back)
                    1000 for
                        master 20 pty_read_all let o:str in vt o vt_feed o str_free end
                        vt vt_alt? not if break end
                    end
                    vt vt_alt? 0 assert=
                    master close ignore
                end
                vt vt_free
            end
            cmd cmd_free
        end
    end
end

# Waits for the text with the number in it.
[*, vt:VT, master:Fd, n:int | format:str] -> [*]
word sees
    let vt master:Fd n format:str in
        n format sprintf let want:str in vt master want wait-for assert-true want str_free end
    end
end

test "on a terminal: a signal to a process, another size, the end"
    # (a process of this test's own; what it sleeps is in the filter, so no
    # other can be selected)
    "sleep" cmd_new "987.654321" cmd_arg let sleeper in
        sleeper cmd_spawn 0 assert= let child in
            "sleep 987.654321" q( child | let vt master:Fd pid in
                # (the monitor has the filter among its arguments and is
                # listed too: the one with this number is taken)
                master "/ " write_all ignore
                master child as int int>str write_all ignore
                master "\r" write_all ignore
                vt master child as int "987.654321 %d" sees
                master "k" write_all ignore
                vt master child as int "signal for %d sleep" sees
                master "\r" write_all ignore
                vt master child as int "Send SIGTERM to %d (sleep)?" sees
                master "y" write_all ignore
                vt master child as int "sent SIGTERM to %d" sees
                child wait_code 143 assert=
                vt 12 50 vt_resize master 12 50 pty_resize ignore
                master "?" write_all ignore
                vt master "─ l2 top ─" wait-for assert-true
                master "q" write_all ignore
                master "q" write_all ignore
                pid wait_code 0 assert=
            end ) let q in q on-terminal q qfree end
        end
        sleeper cmd_free
    end
end

test "the terminal is given back when it is killed"
    q( let vt master:Fd pid in
        pid SIGKILL kill 0 assert=
        pid wait_code 137 assert=
    end ) let q in "l2top" q on-terminal q qfree end
end
