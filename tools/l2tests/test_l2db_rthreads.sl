# test_l2db_rthreads - recording programs with several threads
# (tools/db/record_threads.sl): a queue, a lock, threads that wait and sleep,
# signals; the history of a value that several threads write; every state the
# same again, backwards and forward; a thread's own steps back over what others
# did; what the kernel writes while others run; Ctrl-C while all wait; the
# recording given up; where it ends; and that nothing is left.
#
#   L2_TEST_SEED=N, L2_TEST_WALKS=N    other random walks, more of them

import ./tools_support.sl
import ./record_support.sl
import rand.sl
import regex.sl
import time.sl
import net.sl

global g_rng

const QUEUE "import stdlib.sl
import lang/gvars.sl
import threads.sl
global line
global sum
word producer
    drop
    100 for i in line @ i 1 + chan_put drop end
    line @ chan_close
    7
end
word main
    4 chan_new line!
    &producer 0 thread_spawn ignore
    let t in
        begin
            line @ chan_get not if drop break end
            sum @ + sum!
        again
        t thread_join puti cr
    end
    sum @ puti cr
    0
end
"

const LOCKS "import stdlib.sl
import lang/gvars.sl
import threads.sl
global safe
global lock
global who
word adder
    let n in
        25 for
            lock @ mutex_lock
            safe @ 1 + safe!
            n who!
            lock @ mutex_unlock
            thread_yield
        end
        n 10 *
    end
end
word main
    mutex_new lock!
    64 alloc
    let ts in
        8 for i in ts i 8 * + &adder i 1 + thread_spawn ignore ! end
        0 8 for i in ts i 8 * + @ thread_join + end puti cr
    end
    safe @ puti cr
    0
end
"

const MIX "import stdlib.sl
import lang/gvars.sl
import threads.sl
import time.sl
import rand.sl
global line
global sum
global lock
global sem
global turns
word work
    let k in
        64 alloc k 7919 * xs64_init
        let g in
            30 for i in
                g 5 rng_below
                match
                    [0] => lock @ mutex_lock sum @ 3 * k + 1000003 % sum! lock @ mutex_unlock
                    [1] => sem @ sem_wait turns @ 1 + turns! sem @ sem_post
                    [2] => line @ k i * chan_put drop
                    [3] => 200 sleep_us
                    [_] => thread_yield monotonic_ns drop
                end
            end
        end
        k
    end
end
word eater
    drop
    0
    let t in
        begin line @ chan_get not if drop break end t+! again
        t
    end
end
word main
    3 chan_new line! mutex_new lock! 2 sem_new sem!
    &eater 0 thread_spawn ignore
    64 alloc
    let e ts in
        6 for i in ts i 8 * + &work i 1 + thread_spawn ignore ! end
        0 6 for i in ts i 8 * + @ thread_join + end puti cr
        line @ chan_close e thread_join puti cr
    end
    turns @ puti cr
    0
end
"

# threads' answer without the ids, which are others in each run.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word without-tids
    let a n in
        "(\n[* ] [0-9]+  )[0-9]+  " 0 regex_compile
        let re in
            re "\n" a n str_cat "\\1ID  " regex_replace 1 - swap 1 + swap
            re regex_free
        end
    end
end

test "a queue between two threads: each value got, backwards, and who waits meanwhile"
    QUEUE "--debug" build
    256 strbuf_new "record\nrun\nthreads\n" strbuf_append
    let sb in
        sb 100 for "last-write sum\nprint sum\n" strbuf_append end "last-write sum\ngoto end\nthreads\n" strbuf_append
        strbuf_str l2db
        1 answer "7\n5050\nThe program is about to end with exit code 0" assert-contains
        # (print is before the write's instruction ends the line: the sum before)
        100 for i in
            3 i 2 * + answer "sum is written here" assert-contains
            99 i -
            let k in 4 i 2 * + answer trim parse_int 1 assert= k k 1 + * 2 / assert= end
        end
        203 answer "not written since the recording started\n" assert-str=
        sb strbuf_free
    end
end

test "eight threads and a lock: the count goes down by one each time, whoever wrote"
    LOCKS "--debug" build
    512 strbuf_new "record\nrun\n" strbuf_append
    let sb in
        sb 60 for "last-write safe\nprint safe\nprint who\n" strbuf_append end strbuf_str l2db
        1 answer "360\n200\n" assert-contains
        0
        let threads in
            60 for i in
                2 i 3 * + answer 2dup "safe is written here" assert-contains
                "[thread " contains? if 1 threads+! end
                3 i 3 * + answer trim parse_int 1 assert= 199 i - assert=
            end
            threads 5 > 1 assert=
        end
        sb strbuf_free
    end
end

const LOOK "regs\nstack\nrstack\nlocals\nwhere\nthreads\n"
const LOOKS 6

# The answers to LOOK from the i-th on, in one.
[* | i:int] -> [*, addr:ptr | len:int]
word state
    let i in
        256 strbuf_new LOOKS for k in i k + answer without-tids strbuf_append end strbuf_detach
    end
end

# Forward by random moves, from thread to thread; then to every place shown:
# it is one of those, as it was, and no two are the same one.
[* | moves:int] -> [*]
word wander
    let moves in
        512 strbuf_new "break work\nbreak eater\nbreak mutex_lock\nbreak chan_put\nbreak sem_post\nrecord\nrun\n" strbuf_append
        LOOK strbuf_append
        let sb in
            moves for
                sb 6 rng_ match [0] => "step\n" [1] => "next\n" [2] => "stepi\n" [_] => "continue\n" end strbuf_append
                LOOK strbuf_append sb!
            end
            sb moves for i in "goto " strbuf_append i 1 + strbuf_append_int 10 strbuf_append_char LOOK strbuf_append end
            strbuf_str l2db
            0
            let found in
                moves for i in
                    7 moves LOOKS 1 + * + i LOOKS 1 + * + LOOKS +
                    let at in
                        at answer "no place" contains? if break end
                        at 1 + state
                        let a n in
                            0 moves 1 + for k in 7 k LOOKS 1 + * + state a n streq if drop 1 break end end
                            not if "goto " write_buf i 1 + puti cr at answer write_buf a n "none of the states before" assert-str= end
                        end
                        1 found+!
                    end
                end
                found moves 2 / > 1 assert=
            end
            sb strbuf_free
        end
    end
end

[* | int] -> [* | int]
word rng_ g_rng @ swap rng_below end

test "random walks from thread to thread: every state again"
    MIX "--debug" build
    "L2_TEST_SEED" getenv if parse_int drop else 2drop 1 end
    "L2_TEST_WALKS" getenv if parse_int drop else 2drop 4 end
    let seed walks in
        walks for i in
            32 alloc seed i + 54 pcg32_init g_rng!
            "seed " write_buf seed i + puti cr
            15 wander
        end
    end
end

test "back by instructions and lines: a thread's own, over what the others did"
    QUEUE "--debug" build
    "break p.sl:17\nrecord\nrun\ncontinue\ncontinue\ndelete\nrstep\nrstep\nthreads\nnext\nnext\nregs\nstepi\nstepi\nstepi\nrstepi\nrstepi\nrstepi\nregs\nrfinish\n" l2db
    2 answer "main at p.sl:17\n" assert-contains
    # (the line before is the loop's end, before that the word it called)
    6 answer "main at p.sl:18\n" assert-contains
    7 answer "chan_get at" assert-contains
    8 answer without-tids "* 1  ID  chan_get at" assert-contains
    8 answer without-tids "\n  2  ID  " assert-contains
    10 answer "main at p.sl:17\n" assert-contains
    18 answer 11 answer assert-str=
end

test "a pipe one thread reads while another looks at the buffer: the kernel writes when it is the reader's turn"
    "import stdlib.sl
import lang/gvars.sl
import threads.sl
import time.sl
global ends
global buf
global got
global seen
word reader
    drop
    begin
        ends @ i32@ buf @ 8 syscall.read 8 != if break end
        buf @ @ got @ + got!
    again
    got @
end
word main
    16 alloc dup ends! syscall.pipe drop
    16 alloc buf!
    &reader 0 thread_spawn ignore 8 alloc
    let t c in
        20 for i in
            c i 1 + !
            ends @ 4 + i32@ c 8 syscall.write drop
            i 3 band 0 == if 1 sleep_ms end
            50 for buf @ @ seen @ + seen! end
        end
        ends @ 4 + i32@ syscall.close drop
        t thread_join puti cr
    end
    seen @ puti cr
    0
end
" "--debug" build
    "record\nrun\nlast-write got\nprint got\nprint buf @ @\nlast-write got\nprint got\nprint buf @ @\ngoto start\ncontinue\nlast-write seen\nprint buf @ @\n" l2db
    1 answer "210\n" assert-contains
    3 answer "190\n" assert-str= 4 answer "20\n" assert-str=
    6 answer "171\n" assert-str= 7 answer "19\n" assert-str=
    # (gone through as it was: to the end)
    9 answer "The present" assert-contains
    1 answer "does not do the same" contains? 0 assert=
    10 answer "seen is written here" assert-contains
end

test "the other calls that wait: what the kernel writes comes when it is the thread's turn, and is the same in the past"
    "p.c" "#define _GNU_SOURCE
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <sched.h>
#include <unistd.h>
#include <time.h>

/* what the waiting thread is given; the other one looks at all of it */
struct { char a[4], b[12], from[16], ctl[64]; struct mmsghdr h[2]; fd_set r; struct timeval tv; siginfo_t si; } g;
int ends[2], got, bad;
unsigned long seen;
pid_t kid;

void look(void) {
    for (int i = 0; i < 300; i++)
        for (unsigned k = 0; k < sizeof g; k++) seen += ((volatile unsigned char *)&g)[k] * (i + 1);
}

struct iovec v[3];
void set(int i, struct msghdr *m) { v[0].iov_base = g.a; v[0].iov_len = 3; v[1].iov_base = g.b; v[1].iov_len = 5; m->msg_iov = v; m->msg_iovlen = 2; m->msg_name = g.from; m->msg_namelen = 16; m->msg_control = g.ctl; m->msg_controllen = 64; }
void *w(void *f) { got = ((int (*)(void))f)(); return 0; }
int w_readv(void) { return readv(ends[0], v, 2); }
int w_recvmsg(void) { return recvmsg(ends[0], &g.h[0].msg_hdr, 0); }
int w_recvmmsg(void) { return recvmmsg(ends[0], g.h, 2, 0, 0); }
int w_select(void) { return select(ends[0] + 1, &g.r, 0, 0, &g.tv); }
int w_pselect(void) { struct timespec t = {1000, 0}; return pselect(ends[0] + 1, &g.r, 0, 0, &t, 0); }
int w_waitid(void) { return waitid(P_PID, kid, &g.si, WEXITED); }
int w_sig(void) { sigset_t s; sigemptyset(&s); sigaddset(&s, SIGUSR1); struct timespec t = {1000, 0}; return sigtimedwait(&s, &g.si, &t); }
void send8(void) { write(ends[1], \"abcdefgh\", 8); }
void send_fd(void) {
    char c[64] = {0}; struct iovec o = {\"abcdefgh\", 8};
    struct msghdr m = {0}; m.msg_iov = &o; m.msg_iovlen = 1; m.msg_control = c; m.msg_controllen = CMSG_SPACE(4);
    struct cmsghdr *h = CMSG_FIRSTHDR(&m); h->cmsg_level = SOL_SOCKET; h->cmsg_type = SCM_RIGHTS; h->cmsg_len = CMSG_LEN(4); memcpy(CMSG_DATA(h), &ends[1], 4);
    sendmsg(ends[1], &m, 0);
}
void send2(void) { write(ends[1], \"abcd\", 4); write(ends[1], \"xyzuvw\", 6); }
void none(void) {}
void sig(void) { kill(getpid(), SIGUSR1); }

void stage(int (*f)(void), void (*go)(void)) {
    pthread_t t;
    pthread_create(&t, 0, w, f);
    for (int i = 0; i < 3; i++) sched_yield();
    look();
    go();
    look();
    /* (an argument of a system call: the past is to come to the same one) */
    lseek(-1, seen, SEEK_SET);
    pthread_join(t, 0);
}
void ok(const char *n, int is) { printf(\"%s %s\\n\", n, is ? \"ok\" : \"wrong\"); fflush(stdout); bad += !is; memset(&g, 0, sizeof g); close(ends[0]); close(ends[1]); }

int main(void) {
    sigset_t s; sigemptyset(&s); sigaddset(&s, SIGUSR1); sigprocmask(SIG_BLOCK, &s, 0);
    set(0, &g.h[0].msg_hdr); memset(&g, 0, sizeof g);
    pipe(ends); stage(w_readv, send8);
    ok(\"readv\", got == 8 && !memcmp(g.a, \"abc\", 4) && !strcmp(g.b, \"defgh\"));
    socketpair(AF_UNIX, SOCK_DGRAM, 0, ends); set(0, &g.h[0].msg_hdr); stage(w_recvmsg, send_fd);
    struct cmsghdr *h = CMSG_FIRSTHDR(&g.h[0].msg_hdr);
    ok(\"recvmsg\", got == 8 && !memcmp(g.a, \"abc\", 4) && !strcmp(g.b, \"defgh\") && g.h[0].msg_hdr.msg_namelen == 0
        && g.h[0].msg_hdr.msg_controllen >= CMSG_LEN(4) && h && h->cmsg_type == SCM_RIGHTS && g.h[0].msg_hdr.msg_iov == v && *(int *)CMSG_DATA(h) > 2);
    socketpair(AF_UNIX, SOCK_DGRAM, 0, ends); set(0, &g.h[0].msg_hdr);
    v[2].iov_base = g.b + 6; v[2].iov_len = 5; g.h[1].msg_hdr.msg_iov = v + 2; g.h[1].msg_hdr.msg_iovlen = 1;
    stage(w_recvmmsg, send2);
    ok(\"recvmmsg\", got == 2 && g.h[0].msg_len == 4 && g.h[1].msg_len == 5 && !memcmp(g.a, \"abc\", 4) && !strcmp(g.b, \"d\") && !strcmp(g.b + 6, \"xyzuv\")
        && g.h[0].msg_hdr.msg_flags == 0 && g.h[1].msg_hdr.msg_flags == MSG_TRUNC);
    pipe(ends); FD_SET(ends[0], &g.r); g.tv.tv_sec = 1000; stage(w_select, send8);
    ok(\"select\", got == 1 && FD_ISSET(ends[0], &g.r) && g.tv.tv_sec < 1000);
    pipe(ends); FD_SET(ends[0], &g.r); g.tv.tv_usec = 9000; ends[0]++; stage(w_select, none); ends[0]--;
    ok(\"select, nothing\", got == 0 && !FD_ISSET(ends[0], &g.r) && g.tv.tv_usec == 0);
    pipe(ends); FD_SET(ends[0], &g.r); stage(w_pselect, send8);
    ok(\"pselect\", got == 1 && FD_ISSET(ends[0], &g.r));
    pipe(ends);
    int go[2]; pipe(go);
    if (!(kid = fork())) { char c; close(go[1]); read(go[0], &c, 1); _exit(7); }
    int keep = ends[1]; ends[1] = go[1]; stage(w_waitid, send8); ends[1] = keep;
    ok(\"waitid\", got == 0 && g.si.si_pid == kid && g.si.si_status == 7);
    pipe(ends); stage(w_sig, sig);
    ok(\"sigtimedwait\", got == SIGUSR1 && g.si.si_signo == SIGUSR1 && g.si.si_pid == getpid());
    return bad;
}
" write-scratch 2drop
    "cc -O1 -pthread p.c -o p" sh-ok
    "readv ok\nrecvmsg ok\nrecvmmsg ok\nselect ok\nselect, nothing ok\npselect ok\nwaitid ok\nsigtimedwait ok\n"
    let all n in
        "record\nrun\ngoto start\ncontinue\nquit\n" l2db
        1 answer all n assert-contains
        1 answer "is about to end with exit code 0" assert-contains
        3 answer "The present: " assert-contains
        "record order 5\nrun\ngoto start\ncontinue\nquit\n" l2db
        1 answer all n assert-contains
        3 answer "The present: " assert-contains
        "record order 1:10 show\nrun\nquit\n" l2db
        1 answer all n split strlist_len 11 assert=
        1 answer "10 orders tried, 1 to 10: each ended with exit code 0\n" assert-contains
    end
end

test "threads of the C library that come and go, on another processor each time: the past knows of no other end"
    "p.c" "#include <pthread.h>
volatile long n;
void *w(void *x) { for (long i = 0; i < 3000000; i++) n += i; return 0; }
int main(void) {
    for (int k = 0; k < 12; k++) {
        pthread_t t, u;
        pthread_create(&t, 0, w, 0); pthread_create(&u, 0, w, 0);
        pthread_join(t, 0); w(0); pthread_join(u, 0);
    }
    return 0;
}
" write-scratch 2drop
    "cc -O1 -pthread p.c -o p" sh-ok
    # (Linux 7 kills a process whose rseq area is not as it left it, once it
    # changes the processor)
    "cmds" "record\nrun\ngoto start\ncontinue\nquit\n" write-scratch 2drop
    "for k in $(cat /proc/$db/task/$db/children 2>/dev/null); do
        taskset -cp 0 $k; taskset -cp 1 $k; done >/dev/null 2>&1" told
    out "is about to end with exit code 0" assert-contains
    out "The present: " assert-contains
    out "SIGSEGV" contains? 0 assert=
end

test "threads that sleep, and a timer's signal that any of them gets"
    "import stdlib.sl
import lang/gvars.sl
import threads.sl
import time.sl
import process.sl
global hits
global done
word on-alarm drop hits 1 +! end
callback void on-alarm(int sig)
word nap let n in 5 for n sleep_ms done 1 +! end n end end
word main
    SIGALRM on-alarm.cb signal_handle ignore
    64 alloc
    let b in
        b 0 ! b 8 + 3000 ! b 16 + 0 ! b 24 + 3000 ! 0 b 0 syscall.setitimer drop
        &nap 4 thread_spawn ignore &nap 7 thread_spawn ignore &nap 2 thread_spawn ignore
        let x y z in x thread_join y thread_join + z thread_join + puti cr end
        b 32 memzero 0 b 0 syscall.setitimer drop
    end
    done @ puti cr
    0
end
" "--debug" build
    "record\nrun\nlast-write done\nprint done\nlast-write done\nprint done\nlast-write hits\ngoto end\n" l2db
    1 answer "13\n15\nThe program is about to end" assert-contains
    3 answer "14\n" assert-str=
    5 answer "13\n" assert-str=
    6 answer "on-alarm at p.sl:8" assert-contains
end

test "a thread that waits for another's word in memory only: its turn ends"
    "import stdlib.sl
import lang/gvars.sl
import threads.sl
global flag
global n
word waiter drop while flag @ 0 == do end n @ end
word counter drop 3000000 for i in i n! end 1 flag! 5 end
word main
    &waiter 0 thread_spawn ignore &counter 0 thread_spawn ignore
    let a b in a thread_join puti cr b thread_join puti cr end
    0
end
" "--debug" build
    "record\nrun\nlast-write flag\nthreads\n" l2db
    1 answer "2999999\n5\nThe program is about to end" assert-contains
    2 answer "flag is written here" assert-contains
end

const LONG "import stdlib.sl
import threads.sl
import time.sl
word nap drop 100000 sleep_ms 0 end
word main &nap 0 thread_spawn ignore thread_join puti cr 0 end
"

test "the recording given up while a thread waits: the program goes on as it would"
    QUEUE "--debug" build
    "break chan_put\nrecord\nrun\ncontinue\ncontinue\nrecord off\nthreads\nrstep\ndelete\ncontinue\n" l2db
    5 answer "the recording is given up\n" assert-str=
    6 answer without-tids "* 2  ID  chan_put at" assert-contains
    7 answer "nothing is recorded" assert-contains
    9 answer "7\n5050\n[exited with code 0]" assert-contains
    QUEUE "--debug" build
    "record\nrun\ncontinue\n" l2db
    2 answer "[exited with code 0]\n" assert-contains
end

test "what cannot be recorded: io_uring"
    "import stdlib.sl\nword main\n    120 alloc let p in p 120 memzero 4 p syscall.io_uring_setup drop end\n    \"on\" puts\n    0\nend\n" "--debug" build
    "record\nrun\ncontinue\n" l2db
    1 answer "about to use io_uring" assert-contains
    2 answer "on\n[exited with code 0]" assert-contains
end

test "Ctrl-C while every thread waits; then the recording given up"
    LONG "--debug" build
    "cmds" "record\nrun\nthreads\ncontinue\nthreads\nrecord off\nthreads\ncontinue\nthreads\nquit\n" write-scratch 2drop
    "sleep 0.4; kill -INT $db" told
    out "ended 0\n" ends_with? 1 assert=
    out "Interrupted\n" split strlist_len 4 assert=
    out "received" contains? if out write_buf 0 1 assert= end
end

# The debugger says the text within that time (from one read to the next).
[*, fd:Fd, text:ptr, text_len:int | ms:int] -> [* | bool]
word said?
    let fd t tn ms in
        1024 strbuf_new 4096 alloc
        let sb b in
            defer sb strbuf_free end
            begin
                sb strbuf_str t tn index_of 0 >= if 1 ret end
                fd ms sock_readable? 0 <= if 0 ret end
                fd b 4096 syscall.read
                let n in n 0 <= if 0 ret end sb b n strbuf_append drop end
            again
        end
    end
end

test "Ctrl-C just as a thread goes into a call that waits"
    LONG "--debug" build
    db_tool "l2db" _sup_tool dup strlen cmd_new "p" cmd_arg scratch cmd_cwd
    let c in
        c cmd_spawn_pipes 0 assert=
        let pid to from in
            to "record\nrun\n" write_all ignore 300 sleep_ms
            pid SIGINT kill ignore
            from "Interrupted" 5000 said? 1 assert=
            0
            let heard in
                40 for i in
                    to "continue\n" write_all ignore
                    # (0 to 4 ms: somewhere in how the program gets going)
                    i 7 * 41 % 100 * sleep_us
                    pid SIGINT kill ignore
                    # (one that came before the command began is forgotten with it: another then)
                    from "Interrupted" 500 said? not if
                        pid SIGINT kill ignore
                        from "Interrupted" 5000 said? not if break end
                    end
                    1 heard+!
                end
                heard 40 assert=
            end
            to close ignore from close ignore
            c pid cmd_wait_status ignore
        end
    end
end

test "SIGCONT while every thread waits: told as with one thread, then the program goes on"
    LONG "--debug" build
    # (each time it runs it gets one: the second shows that it went on)
    "cmds" "record\nrun\nthreads\ncontinue\nquit\n" write-scratch 2drop
    "sleep 0.4; kill -CONT $KID" told
    out "ended 0\n" ends_with? 1 assert=
    out "Program received SIGCONT\n" split strlist_len 3 assert=
    # (which thread gets it is the kernel's choice)
    out "  threads.sl:__thread_wait, called at p.sl:5 (main)\n" assert-contains
    out "  sleep_ns, called at p.sl:4 (nap)\n" assert-contains
end

test "nothing is left of a program with threads when the debugger is killed"
    LONG "--debug" build
    db_tool "l2db" _sup_tool dup strlen cmd_new "p" cmd_arg scratch cmd_cwd
    let c in
        c cmd_spawn_pipes 0 assert=
        let pid to from in
            to "record\nrun\n" write_all ignore
            200 for copies 2 >= if break end 20 sleep_ms end
            copies 2 >= 1 assert=
            pid SIGKILL kill ignore
            c pid cmd_wait_status ignore
            200 for copies 0 == if break end 20 sleep_ms end
            copies 0 assert=
            to close ignore from close ignore
        end
    end
end
