# uring.sl and async_uring.sl: the programs with tasks do the same on the
# kernel's io_uring, without it, and where it is refused; and a long run of reads
# and writes that are cancelled at any time loses nothing.  Where the kernel
# gives this process no ring (an old one, a container that forbids it), the tests
# that need one are skipped with the reason.
#
#   tools/l2tests/run.sh tools/l2tests/test_async_uring.sl

import ./tools_support.sl
import uring.sl
import async_uring.sl
import errno.sl
import except.sl
import net.sl
import lang/quot.sl
import rand.sl
import taskgroup.sl
import time.sl

# Skips the test where there is no ring.
[*] -> [*]
word need-ring
    8 uring_new let r err in
        err if "the kernel gives no io_uring here: " err errno_name str_cat skip-test end
        r uring_free
    end
end

# What a program's source begins with to have no ring: a filter of its own for
# its system calls refuses io_uring_setup with that errno, as a container does.
const REFUSE "
import core/linux.sl
word refuse_ring
    let error in
        48 map_alloc
        let f in
            # (load the number; is it 425; the errno; all else goes on)
            f 0x20 ! f 8 + 0x1a901000015 !
            f 16 + error 0x50000 bor 32 shl 6 bor ! f 24 + 0x7fff000000000006 !
            f 32 + 4 ! f 40 + f !
            38 1 0 0 0 syscall.prctl drop
            22 2 f 32 + 0 0 syscall.prctl if \"no filter\" puts end
        end
    end
end
"

# The program with async_uring.sl imported and `start` run first in main prints
# what it is to print.
[*, name:ptr, name_len:int, start:ptr | start_len:int] -> [*]
word on-ring
    let name:str start:str in
        "tests/general/" name str_cat ".sl" str_cat root-path file_read 0 assert=
        let text:str in
            text "\nword main\n" "\nword main " start str_cat "\n" str_cat replace
            let source:str in
                "p.sl" "import async_uring.sl\n" REFUSE str_cat "\n" str_cat source str_cat write-scratch
                let path:str in
                    "--no-cache" comp-cmd path cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg root "tests/general" path_join cmd_cwd run
                    ok
                    "p" scratch-path prog run
                    out "tests/general/" name str_cat ".expected" str_cat root-path file_read 0 assert= assert-str=
                    err "" assert-str=
                end
            end
        end
    end
end

test-each "a program with tasks, on a ring"
    ( "async_uring_test" ) ( "async_io_test" ) ( "async_more_test" ) ( "evloop_sched_freed" )
    ( "http_more_test" ) ( "task_free_closes" ) ( "taskgroup_io_test" ) ( "taskgroup_test" )
    ( "evloop_timers_signal" ) ( "evloop_watch_child_fd" )
    let name:str in
        need-ring
        name "" on-ring
    end
end

test-each "a program with tasks, where the ring is refused"
    ( "async_uring_test" ) ( "async_io_test" ) ( "async_more_test" ) ( "evloop_sched_freed" )
    ( "http_more_test" ) ( "task_free_closes" ) ( "taskgroup_io_test" ) ( "taskgroup_test" )
    ( "evloop_timers_signal" ) ( "evloop_watch_child_fd" )
    let name:str in name "1 refuse_ring" on-ring end
end

# (async.sl's words are replaced by the ring's in the builds that are written in
# one go too, which copy an inline word where it is read)
test-each "a read given up as its bytes come loses nothing" ( "" ) ( "-O3" ) ( "--debug" ) ( "-O1 --check-rstack" )
    let flags:str in
        need-ring
        flags comp-cmd "--no-cache" cmd_arg "tests/general/async_uring_cancel_test.sl" root-path cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg run
        ok
        "p" scratch-path prog run ok
        out "tests/general/async_uring_cancel_test.expected" root-path file_read 0 assert= assert-str=
    end
end

# (the ring kept for the next loop and what the tasks had are given back; how many
# descriptors it opens depends on the load, so test_c_leak_check has no recording)
test-each "nothing is left at the end: --leak-check" ( "async_uring_test" ) ( "async_uring_cancel_test" )
    let name:str in
    need-ring
    "--no-cache --leak-check --temp-dir" comp-cmd "leak" scratch-path cmd_arg
    root "tests/general/" name str_cat ".sl" str_cat path_join cmd_arg run
    err "cannot trace" contains? if "programs cannot be traced here" skip-test end
    ok
    out err str_cat let both:str in
        both "mmap leak check passed: leaked_regions=0" assert-contains
        both "fd leak check passed: leaked_fds=0" assert-contains
    end
    end
end

# ---- The thin layer ----

# The next completion, waited for ms at most: its cell and result; -1 -1: none.
[*, r:Uring | ms:int] -> [*, data:any | res:int]
word one
    let r ms in
        r 1 ms uring_wait ignore
        r uring_cqe dup if dup uring_data swap uring_res r uring_seen else drop -1 -1 end
    end
end

test "the queues: results, a time limit, more than there is room for"
    need-ring
    4 uring_new 0 assert= let r in
        "/dev/zero" O_RDONLY 0 open_file 0 assert= 16 halloc let f b in
            b 16 'x' memset
            r uring_sqe dup IORING_OP_READ f b 8 0 uring_op! 7 uring_data!
            r uring_pending 1 assert=
            r 1000 one 8 assert= 7 assert=
            b u8@ 0 assert= b 8 + u8@ 'x' assert=
            r uring_sqe dup IORING_OP_READ 9999 b 8 0 uring_op! 8 uring_data!
            r 1000 one EBADF neg assert= 8 assert=
        end
        r 1 10 uring_wait ETIME neg assert=
        # 4 entries, 16 completions: 300 at once, none lost
        0 let sum in
            300 for i in
                r uring_sqe
                let e in
                    e 0 != assert-true
                    e IORING_OP_NOP 0 0 0 0 uring_op! e i uring_data!
                end
            end
            300 for r 1000 one 0 assert= sum+! end
            sum 44850 assert=
        end
        r uring_cqe 0 assert=
        r IORING_OP_READ uring_supports? 1 assert=
        r 250 uring_supports? 0 assert= r 1000 uring_supports? 0 assert= r -1 uring_supports? 0 assert=
        r uring_free
    end
end

test "a child of fork has no ring, and the parent keeps its own"
    need-ring
    8 uring_new 0 assert= let r in
        r uring_live? 1 assert=
        fork 0 assert= let pid in
            pid 0 == if r uring_live? r uring_free 5 + syscall.exit_group drop end
            pid wait_code 5 assert=
        end
        r uring_sqe dup IORING_OP_NOP 0 0 0 0 uring_op! 3 uring_data!
        r 1000 one 0 assert= 3 assert=
        r uring_free
    end
end

# ---- Cancelled at any time ----

global got
global wrong
global sent
global limits

[*] -> [*, a:Fd | b:Fd]
word pair 1 socketpair 0 assert= dup set_nonblocking ignore over set_nonblocking ignore end

[*] -> [* | n:int]
word open-fds "/proc/self/fd" listdir ignore let dl in dl dl_len dl dl_free end end

# Writes a stream of n bytes that count up, in pieces of any size.
[*, Fd | int] -> [*]
word writer
    5000 halloc 0
    let fd n b at in
        defer b hfree end
        while at n < do
            rand 5000 % 1 + n at - min
            let k in
                k for i in b i + at i + 251 % u8! end
                fd b k async_write_all 0 assert=
                k at+!
            end
            rand 4 % 0 == if rand 3 % async_sleep_ms end
        end
        fd close ignore
    end
end

# Reads it, giving up after a moment, over and over.
[* | Fd] -> [*]
word reader
    3000 halloc 0
    let fd b at in
        defer b hfree end
        begin
            1
            try
                rand 3 % 1 + task-group-ms
                    rand 3 % 0 == if q( rand 2 % async_sleep_ms task_group_current task_group_cancel ) task_start end
                    begin
                        fd b rand 3000 % 1 + async_read 0 assert=
                        dup 0 == if break end
                        let n in
                            n for i in b i + u8@ at i + 251 % != if 1 wrong+! end end
                            n at+!
                        end
                    again
                end
                nip
            catch drop 1 limits+! end
            0 == if break end
        again
        at got+!
        fd close ignore
    end
end

test-each "streams whose reads are given up at any time lose nothing" ( 1 ) ( 2 ) ( 3 )
    let seed in
        need-ring
        seed srand
        open-fds halloc_count let fds blocks in
            task-group
                20 for
                    pair let x y in
                        q( y | y 60000 writer ) task_start
                        q( x | x reader ) task_start
                    end
                end
                async_uring? assert-true
            end
            got @ 1200000 assert=
            wrong @ 0 assert=
            limits @ 20 > assert-true
            halloc_count blocks assert=
            # (the main thread keeps the ring for its next scheduler)
            open-fds fds - 1 assert=
        end
    end
end

test "an accept that is given up as the client comes leaves no descriptor"
    need-ring
    INADDR_LOOPBACK 0 64 tcp_listen 0 assert= dup set_nonblocking ignore
    SOCKADDR_SIZE halloc open-fds
    let ls sa fds in
        sa "127.0.0.1" ls sock_local_port 0 assert= sockaddr_ip! drop
        300 for i in
            0 let conn in
                task-group
                    q( ls | ls async_accept if drop else close ignore end ) task_start
                    AF_INET 1 sock_open 0 assert= dup set_nonblocking ignore conn!
                    q( conn sa | conn as Fd sa dup sockaddr_len async_connect ignore ) task_start
                    i 4 % for yield end
                    task_group_current task_group_cancel
                end
                conn as Fd close ignore
                # (what waits in the listener's queue is taken out)
                begin ls 0 0 O_NONBLOCK syscall.accept4 dup 0 < if drop break end as Fd close ignore again
            end
        end
        open-fds fds - 1 assert=
    end
end

test "files read by many tasks, some of them cancelled"
    need-ring
    50000 halloc let data in
        50000 for i in data i + i 253 % u8! end
        20 for i in "f" i int>str str_cat scratch-path data i 2500 * file_write 0 assert= end
        halloc_count let blocks in
            200 for
                task-group
                    20 for i in
                        q( i data | "f" i int>str str_cat scratch-path async_file_read 0 assert=
                            let a:str in a data i 2500 * assert-str= a str_free end ) task_start
                    end
                    rand 3 % 0 == if rand 6 % for yield end task_group_current task_group_cancel end
                end
            end
            # (scratch-path's strings are this test's own)
            blocks 0 > assert-true
        end
    end
end

# ---- With async_test.sl, and not asked for ----

test-each "a test-async runs on its clock, whichever file is imported first"
    ( "import async_test.sl\nimport async_uring.sl\n" ) ( "import async_uring.sl\nimport async_test.sl\n" )
    let imports:str in
        "t.sl" imports "import evloop.sl\nimport stdlib/web/client_async.sl\n
test-async \"an hour\"
    mem_pair let a b in
        task-group
            q( a | 3600000 async_sleep_ms a \"hello\" async_write_all 0 assert= ) task_start
            16 halloc let buf in
                0 let n in
                    while n 5 < do b buf n + 16 n - async_read 0 assert= n+! end
                    buf n \"hello\" assert-str=
                end
                buf hfree
            end
            async_uring? 0 assert=
        end
        a close ignore b close ignore
    end
end

test-async \"on a loop\"
    ev_new ignore let loop in
        8 sched_new q( ) drop let s in
            loop s &sleeper sched_spawn ev_sched_run sched_free
        end
        loop ev_free
    end
end
word sleeper 3600000 async_sleep_ms end

test \"and other tests on the ring\"
    task-group 1 async_sleep_ms async_uring? async_uring_error 0 == assert= end
end
" str_cat write-scratch
        let path:str in
            "--no-cache" comp-cmd path cmd_arg "-o" cmd_arg "t" cmd_arg run ok
            "t" prog 20000 cmd_timeout run ok
            out "3 passed" assert-contains
        end
    end
end

test "a program that does not import it has none of it"
    "q.sl" "import async.sl\nimport taskgroup.sl\nword main task-group 1 async_sleep_ms end 0 end\n" write-scratch
    let path:str in
        "--no-cache --emit-asm" comp-cmd path cmd_arg "-o" cmd_arg "q.asm" cmd_arg run
        "cat *.asm; true" sh
        out "async_sleep_ms" assert-contains
        out "uring" assert-not-contains
        out "_au_" assert-not-contains
    end
end
