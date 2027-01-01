# test_l2db_order - `record order SEED` of l2db (tools/db/record_threads.sl): a
# random number says which thread goes on, at system calls and at locks and
# atomic words.  A lost wakeup, locks taken in two orders and a program that ends before its threads are found, and can be gone
# back in; the same seed gives the same order; what is a deadlock and what is not.

import ./tools_support.sl
import ./record_support.sl

const HEAD "import stdlib.sl
import lang/gvars.sl
import core/linux.sl
import threads.sl
import time.sl
import fault.sl
global ready
global fut
"

# The flag is looked at, then the thread waits, whatever happened between.
const WAKEUP "word waiter
    drop
    ready @ 0 == if fut 0 0 0 0 0 syscall.futex drop end
    0
end
word main
    &waiter 0 thread_spawn ignore
    let t in
        1 ready!
        fut 1 1 0 0 0 syscall.futex drop
        t thread_join drop
    end
    0
end
"

const TWO_LOCKS "global a
global b
word one drop a @ mutex_lock thread_yield b @ mutex_lock b @ mutex_unlock a @ mutex_unlock 0 end
word two drop b @ mutex_lock thread_yield a @ mutex_lock a @ mutex_unlock b @ mutex_unlock 0 end
word main
    mutex_new a! mutex_new b!
    &one 0 thread_spawn ignore &two 0 thread_spawn ignore
    let t u in t thread_join drop u thread_join drop end
    0
end
"

# The same without a system call between the locks (nothing but the places of
# rt-places can tell them apart).
const FREE_LOCKS "global A
global B
word one drop A@ mutex_lock B@ mutex_lock \"one\" puts cr B@ mutex_unlock A@ mutex_unlock 0 end
word two drop B@ mutex_lock A@ mutex_lock \"two\" puts cr A@ mutex_unlock B@ mutex_unlock 0 end
word main
    mutex_new A! mutex_new B!
    &one 0 thread_spawn ignore &two 0 thread_spawn ignore
    let t u in t thread_join drop u thread_join drop end
    0
end
"

# No system calls in the loop, so all turns are at the words of threads.sl.
const BUMPS "global m
global n
global k
word bump n@ 1 + n! end
word finish k@ drop end
word w drop 10 for m@ mutex_lock bump m@ mutex_unlock k 1 atomic_add drop end 0 end
word main
    mutex_new m!
    &w 0 thread_spawn ignore &w 0 thread_spawn ignore
    let t u in t thread_join drop u thread_join drop end
    finish 0
end
"

const LETTERS "word w let c in 6 for c putc end 0 end end
word main
    32 alloc
    let ts in
        4 for i in ts i 8 * + &w 'a' i + thread_spawn ignore ! end
        4 for i in ts i 8 * + @ thread_join drop end
    end
    cr 0
end
"

# Two threads that change a variable with nothing between them.
const LOST "global n
word add drop
    n @ 1 +
    n!
    0
end
word main
    &add 0 thread_spawn ignore &add 0 thread_spawn ignore
    thread_join drop thread_join drop
    n @ 2 !=
end
"

# A right program with all that orders threads: it ends with 0 in any order.
const RIGHT "global m
global m2
global bell
global rw
global s
global q
global n
global total
global flag_
global once_cell
global made
global lock_
global in_lock
word make 1 made+! end
word locked m@ mutex_lock m2@ mutex_lock n @ 1 + n! m2@ mutex_unlock m@ mutex_unlock end
word spin_locked
    begin lock_ 1 atomic_xchg 0 == if break end thread_yield again
    in_lock @ 1 + in_lock!
    lock_ 0 atomic_store
end
word worker
    let k in
        once_cell &make quot once
        3 for locked spin_locked end
        rw@ rw_read_lock total @ drop rw@ rw_read_unlock
        rw@ rw_write_lock total @ k + total! rw@ rw_write_unlock
        s@ sem_wait n @ drop s@ sem_post
        # (a flag that another thread sets, asked for again and again)
        k 1 == if flag_ 1 atomic_store else begin flag_ atomic_load if break end thread_yield again end
        m@ mutex_lock begin ready @ if break end bell@ m@ cond_wait again m@ mutex_unlock
        q@ k chan_put drop
    end
    0
end
word main
    mutex_new m! mutex_new m2! cond_new bell! rw_new rw! 1 sem_new s! 1 chan_new q!
    &worker 1 thread_spawn ignore &worker 2 thread_spawn ignore &worker 3 thread_spawn ignore
    m@ mutex_lock 1 ready! bell@ cond_broadcast m@ mutex_unlock
    0 3 for q@ chan_get drop + end
    let a b d sum in
        a thread_join drop b thread_join drop d thread_join drop
        sum 6 != n @ 9 != or in_lock @ 9 != or total @ 6 != or made @ 1 != or
    end
end
"

[*, program:ptr | len:int] -> [*]
word made let p n in HEAD p n str_cat "--debug" build end end

[*, text:ptr | len:int] -> [* | l:ptr]
word lines-of "\n" split end

test "a lost wakeup: the first order that has it, back to the write it missed, and once more"
    WAKEUP made
    "record order 1:400\nrun\nthreads\nlast-write ready\nthreads\ngoto end\ncontinue\nrun\nquit\n" l2db
    1 answer "Deadlock: every thread waits for another one\n  thread 1 waits at p.sl:" starts_with? 1 assert=
    1 answer " of 400: deadlock: thread 2 waits for a futex (run takes it again)\n" assert-contains
    2 answer lines-of strlist_len 3 assert=
    3 answer "ready is written here\n" assert-contains
    # (the write came while the waiter was between its look and its wait)
    3 answer "main at p.sl:17\n" assert-contains
    4 answer "* 1  " starts_with? 1 assert=
    6 answer "Deadlock: " starts_with? 1 assert=
    7 answer "Deadlock: " starts_with? 1 assert=
    7 answer "seed " contains? 0 assert=
end

test "two locks taken in two orders"
    TWO_LOCKS made
    "record order 1:200\nrun\nthreads\nquit\n" l2db
    1 answer "Deadlock: " starts_with? 1 assert=
    2 answer "__mutex_lock, called at p.sl:" split strlist_len 3 assert=
end

test "two free locks taken in two orders, optimized or not: found within a few seeds, and gone back in"
    HEAD FREE_LOCKS str_cat
    let p n in
        p n "--debug" build
        "record order 1:50\nrun\nthreads\nrcontinue\ncontinue\nrun\nquit\n" l2db
        1 answer "Deadlock: every thread waits for another one
  thread 1 waits at p.sl:16 (main) for the end of thread 2
  thread 2 waits at p.sl:11 (one) for the mutex B, which thread 3 holds since p.sl:12 (two)
  thread 3 waits at p.sl:12 (two) for the mutex A, which thread 2 holds since p.sl:11 (one)
" assert-contains
        1 answer " of 50: deadlock: thread 2 waits for a lock that thread 3 holds, thread 3 for one that thread 2 holds (run takes it again)\n" ends_with? 1 assert=
        2 answer "__mutex_lock" split strlist_len 3 assert=
        3 answer "The start of the recording\n" assert-contains
        4 answer "The present: " assert-contains
        5 answer "Deadlock: " assert-contains
        p n "-O0" build "record order 1:50\nrun\nquit\n" l2db 1 answer "Deadlock: " assert-contains
        p n "-O2" build "record order 1:50\nrun\nquit\n" l2db 1 answer "Deadlock: " assert-contains
        p n "-O3" build "record order 1:50\nrun\nquit\n" l2db 1 answer "Deadlock: " assert-contains
    end
end

test "what each thread waits for: a semaphore, a condition, a read-write lock, a queue, its own lock, one of a thread that ended"
    "global S
global A
global V
global R
global Q
word reader drop
    R@ rw_read_lock
    S@ sem_wait 0 end
word writer drop
    R@ rw_write_lock 0 end
word waits drop
    A@ mutex_lock
    V@ A@ cond_wait 0 end
word gets drop
    Q@ chan_get 2drop 0 end
word ends drop
    A@ 8 + mutex_trylock drop 0 end
word twice drop
    A@ 16 + mutex_lock
    A@ 16 + mutex_lock 0 end
word later 9 for thread_yield end end
word main
    0 sem_new S! 64 map_alloc A! cond_new V! rw_new R! 2 chan_new Q!
    &reader 0 thread_spawn ignore drop &reader 0 thread_spawn ignore drop later
    &writer 0 thread_spawn ignore drop &waits 0 thread_spawn ignore drop &gets 0 thread_spawn ignore drop
    &twice 0 thread_spawn ignore drop &ends 0 thread_spawn ignore thread_join drop
    A@ 8 + mutex_lock
    0
end
" made
    "record order 3\nrun\nthread 2\nwhere\nthread 9\nquit\n" l2db
    1 answer
    let a n in
        a n "  thread 1 waits at p.sl:35 (main) for the mutex at 0x" assert-contains
        a n " (A@ + 8), which thread 8 (it has ended) holds since p.sl:25 (ends)\n" assert-contains
        a n "  thread 2 waits at p.sl:16 (reader) for the semaphore S\n" assert-contains
        a n "  thread 4 waits at p.sl:18 (writer) for the read-write lock R, which thread 2 holds since p.sl:15 (reader) and thread 3 holds since p.sl:15 (reader)\n" assert-contains
        a n "  thread 5 waits at p.sl:21 (waits) for the condition V\n" assert-contains
        a n "  thread 6 waits at p.sl:23 (gets) in chan_get for the condition at 0x" assert-contains
        a n "  thread 7 waits at p.sl:28 (twice) for the mutex at 0x" assert-contains
        a n " (A@ + 16), which it holds itself since p.sl:27 (twice)\n" assert-contains
    end
    2 answer "thread 2, where it stands (thread " starts_with? 1 assert=
    3 answer "reader at p.sl:16\n" assert-contains
    4 answer "no thread 9 (threads lists them)\n" assert-str=
end

test "a lock taken before the first thread, and who holds one when no order is asked for"
    "global A
word w drop A@ mutex_lock 0 end
word main
    mutex_new A! A@ mutex_lock
    &w 0 thread_spawn ignore thread_join drop 0
end
" made
    "record order 1\nrun\nquit\n" l2db
    1 answer "  thread 2 waits at p.sl:10 (w) for the mutex A, taken before the first thread started, or by code that is not known\n" assert-contains
    "record\nrun\nquit\n" l2db
    1 answer "  thread 2 waits at p.sl:10 (w) for the mutex A\n  (with record order SEED it is known who holds a lock)\n" assert-contains
end

test "another thread looked at: its stack and locals, now and in the past, and the one that runs goes on"
    "global m
global told
word deep let n in n 1 + m@ mutex_lock m@ mutex_unlock drop end end
word w let k in k 10 * deep 0 end end
word look told@ drop end
word main
    mutex_new m! m@ mutex_lock
    &w 4 thread_spawn ignore &w 5 thread_spawn ignore
    let t u in
        20 for thread_yield end
        7 told!
        look
        m@ mutex_unlock t thread_join drop u thread_join drop
    end
    0
end
" made
    "record\nbreak look\nrun\nlocals\nthreads\nthread 2\nwhere\nframe 1\np n\nthread 3\nthreads\nframe 1\np n\nstep\nrstep\nlast-write told\nthread 2\nthread\np told\ncontinue\nquit\n" l2db
    4 answer "3  " assert-contains
    4 answer ", called at p.sl:11 (deep)\n" assert-contains
    5 answer "thread 2, where it stands (thread 1 is the one that goes on):\n" starts_with? 1 assert=
    6 answer "deep at p.sl:11\n" assert-contains
    6 answer "w at p.sl:12\n" assert-contains
    8 answer "40\n" assert-str=
    10 answer "* 1  " starts_with? 1 assert=
    12 answer "50\n" assert-str=
    13 answer "main at p.sl:21\n" assert-contains
    15 answer "main at p.sl:19\n" assert-contains
    16 answer "thread 2, where it stands" assert-contains
    18 answer "0\n" assert-str=
end

test "turns at locks and atomic words: each place gone back to as it was"
    BUMPS made
    "break bump\nbreak finish\ndelete 7\nrecord order 5\nrun\n"
    "print n\nregs\nthreads\ncontinue\n" 20 str_repeat str_cat
    "rcontinue\nprint n\nregs\nthreads\n" 20 str_repeat str_cat
    "info\ndelete\ninfo\ncontinue\nquit\n" str_cat l2db
    84 answer "finish at p.sl:13" assert-contains
    0
    let turns in
        20 for i in
            i 4 * 5 +
            let f in
                i 0 > if f 2 + answer "\n* 2 " contains? f 2 - answer "\n* 2 " contains? != if 1 turns+! end end
                f 85 19 i - 4 * + 1 + 3 i same-answers
            end
        end
        turns 4 > 1 assert=
    end
    165 answer "threads.sl:" contains? 0 assert=
    167 answer "no breakpoints\n" assert-contains
    168 answer "The present: " assert-contains
end

test "a process made while an order is looked for has none of l2db's int3s"
    "global m
word w drop m@ mutex_lock m@ mutex_unlock 0 end
word main
    mutex_new m!
    &w 0 thread_spawn ignore
    fork ignore let kid in
        kid 0 == if m@ mutex_trylock if m@ mutex_unlock end 7 exit end
        kid 0 waitpid ignore let id s in s 8 shr puti cr end
    end
    thread_join drop 0
end
" made
    "record order 2\nrun\nquit\n" l2db
    1 answer "7\nThe program is about to end with exit code 0" assert-contains
end

test "C's mutexes: found in a program that has them from the shared library"
    "p.c" "#include <pthread.h>
pthread_mutex_t a = PTHREAD_MUTEX_INITIALIZER, b = PTHREAD_MUTEX_INITIALIZER;
void *one(void *x) { pthread_mutex_lock(&a); pthread_mutex_lock(&b); pthread_mutex_unlock(&b); pthread_mutex_unlock(&a); return 0; }
void *two(void *x) { pthread_mutex_lock(&b); pthread_mutex_lock(&a); pthread_mutex_unlock(&a); pthread_mutex_unlock(&b); return 0; }
int main(void) {
    pthread_t t, u;
    pthread_create(&t, 0, one, 0); pthread_create(&u, 0, two, 0);
    pthread_join(t, 0); pthread_join(u, 0);
    return 0;
}
" write-scratch 2drop
    "cc -O2 -pthread p.c -o p" sh-ok
    "record order 1:100\nrun\nquit\n" l2db
    1 answer "Deadlock: " assert-contains
end

test "the same seed gives the same order, another one another"
    LETTERS made
    "record order 1:60 show\nrun\nrun\nquit\n" l2db
    1 answer 2 answer assert-str=
    1 answer "60 orders tried, 1 to 60: each ended with exit code 0\n" assert-contains
    1 answer lines-of
    let l in
        0
        let other in
            59 for i in l i strlist_get l i 1 + strlist_get streq not if 1 other+! end end
            other 40 > 1 assert=
        end
    end
    "record order 7\nrun\ngoto start\ncontinue\nquit\nrecord\n" l2db
    1 answer lines-of 0 strlist_get
    str_copy
    let a n in
        "record order 7:1 show\nrun\nquit\n" l2db
        1 answer lines-of 0 strlist_get a n assert-str=
    end
end

test "a program that ends before its thread did: the exit code says so"
    "word w drop thread_yield 1 ready! 0 end
word main &w 0 thread_spawn ignore drop thread_yield ready @ if 0 else 3 end end
" made
    "record order 1:200\nrun\ninfo\nquit\n" l2db
    1 answer "The program is about to end with exit code 3" assert-contains
    1 answer " of 200: exit code 3 (run takes it again)\n" ends_with? 1 assert=
    2 answer ", order " assert-contains
end

test "a breakpoint ends the search; nothing to try with one thread; what is no seed"
    "word w drop thread_yield 1 ready! 0 end
word bad drop end
word main &w 0 thread_spawn ignore thread_yield ready @ if 0 bad end thread_join drop 0 end
" made
    "break bad\nrecord order 1:200\nrun\nquit\n" l2db
    2 answer "Breakpoint 1, bad at p.sl:10\n" starts_with? 1 assert=
    2 answer " of 200: breakpoint 1 (run takes it again)\n" assert-contains
    "word main 0 end\n" made
    "record order x\nrecord order 1:0\nrecord order 1:5\nrun\nquit\n" l2db
    0 answer "record order SEED[:HOW-MANY [show]]" assert-contains
    1 answer "record order SEED[:HOW-MANY [show]]" assert-contains
    3 answer "the program ended with exit code 0 and had one thread only: there is no order to try\n" assert-str=
end

test "a deadlock without a seed too, and of the last thread; a wait with a time or a timer is none"
    "word w drop 0 end
word main &w 0 thread_spawn ignore thread_join drop fut 0 0 0 0 0 syscall.futex drop 0 end
" made
    "record\nrun\nthreads\nquit\n" l2db
    1 answer "Deadlock: " starts_with? 1 assert=
    2 answer lines-of strlist_len 2 assert=
    "word on-alarm drop 1 fut! fut 1 9 0 0 0 syscall.futex drop end
callback void on-alarm(int sig)
word main
    SIGALRM on-alarm.cb signal_handle ignore
    64 alloc
    let b in
        b 0 ! b 8 + 0 ! b 16 + 0 ! b 24 + 60000 ! 0 b 0 syscall.setitimer drop
        &waits 0 thread_spawn ignore thread_join drop
    end
    \"woken\" puts
    # (the time is over: ETIMEDOUT)
    16 alloc let t in t 0 ! t 8 + 60000000 ! &timed t thread_spawn ignore thread_join puti cr end
    0
end
word waits drop begin fut @ if break end fut 0 0 0 0 0 syscall.futex drop again 0 end
word timed let t in fut 128 fut i32@ t 0 0 syscall.futex end end
" made
    "record\nrun\nrecord order 3\nquit\n" l2db
    1 answer "woken\n-110\nThe program is about to end with exit code 0" assert-contains
end

test-each "a lost update is found in a build with --check-threads=order, gone back in, and the same 100 times" ( "--debug" ) ( "" ) ( "-O3" )
    let f fn in
        HEAD LOST str_cat "--check-threads=order " f fn str_cat build
        # (without the debugger it runs as ever)
        "p" scratch-path cmd_new run code 0 assert=
        1024 strbuf_new let script in
            script "record order 1:60\nrun\nprint n\nlast-write n\nprint n\nrstepi\nrstepi\nprint n\n" strbuf_append
            100 for "goto end\nprint n\nlast-write n\nprint n\n" strbuf_append end
            "quit\n" strbuf_append script!
            script strbuf_str l2db
        end
    end
    1 answer "The program is about to end with exit code 1" assert-contains
    2 answer "1\n" assert-str=
    3 answer "n is written here\n" starts_with? 1 assert=
    100 for i in
        i 4 * 9 + answer "1\n" assert-str=
        i 4 * 10 + answer 3 answer assert-str=
        i 4 * 11 + answer 4 answer assert-str=
    end
end

test-each "atomic_load, then atomic_store: another thread between them" ( "--debug" ) ( "-O3" )
    let f fn in
        HEAD "global count
word add drop
    count atomic_load 1 +
    count swap atomic_store 0
end
word main
    &add 0 thread_spawn ignore &add 0 thread_spawn ignore
    thread_join drop thread_join drop
    count atomic_load 2 !=
end
" str_cat "--check-threads=order " f fn str_cat build
    end
    "record order 1:60\nrun\nquit\n" l2db
    1 answer "The program is about to end with exit code 1" assert-contains
end

test-each "a right program ends well in every order, whatever it was built with" ( "--debug" ) ( "-O2 --check-threads=order" )
    let f fn in
    HEAD RIGHT str_cat f fn build
    "record order 1:25\nrun\nquit\n" l2db
    1 answer "25 orders tried, 1 to 25: each ended with exit code 0\n" starts_with? 1 assert=
    # (the build that finds more is told of, to those who have another one)
    1 answer "(built with --check-threads=order, " contains? f fn "order" contains? not assert=
    end
end

# Five that each want the lock on their left, then the one on their right.
const DINERS "global forks
word fork-of 5 % 8 * forks@ + end
word phil
    let i in
        i fork-of mutex_lock
        i 1 + fork-of mutex_lock
        i 1 + fork-of mutex_unlock
        i fork-of mutex_unlock
    end
    0
end
word main
    64 map_alloc forks!
    40 alloc
    let ts in
        5 for i in ts i 8 * + &phil i thread_spawn ignore ! end
        5 for i in ts i 8 * + @ thread_join drop end
    end
    0
end
"

# A count that two threads raise 50 times each, with a lock around it or not.
const ROUNDS "global N
global M
word add drop
    50 for
        LOCK
        N@ 1 + N!
        UNLOCK
    end
    0
end
word main
    mutex_new M!
    &add 0 thread_spawn ignore &add 0 thread_spawn ignore
    thread_join drop thread_join drop
    \"the count is \" puts N@ puti cr
    N@ 100 !=
end
"

[*, lock:ptr, lock_len:int, unlock:ptr | unlock_len:int] -> [*, program:ptr | len:int]
word rounds
    let l ln u un in
        HEAD ROUNDS "        UNLOCK" u un replace "        LOCK" l ln replace str_cat
    end
end

# `l2 db --order SEEDS p.sl` in the scratch directory.
[*, seeds:ptr | len:int] -> [*]
word db-order
    let a n in
        "l2" root-path cmd_new "db" cmd_arg "--order" cmd_arg a n cmd_arg "p.sl" cmd_arg "given" cmd_arg
        scratch cmd_cwd "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env "NO_COLOR" "1" cmd_env
        300000 cmd_timeout run
    end
end

test "five philosophers: each holds one fork and waits for the next"
    DINERS made
    "record order 1:300\nrun\nquit\n" l2db
    1 answer
    let a n in
        a n "Deadlock: every thread waits for another one\n" starts_with? 1 assert=
        a n "(forks@ + 32), which thread 6 holds since p.sl:" contains?
        a n "for the mutex forks, which thread 2 holds since p.sl:" contains? and 1 assert=
        a n ": deadlock: thread 2 waits for a lock that thread 3 holds, thread 3 for one that thread 4 holds, thread 4 for one that thread 5 holds, thread 5 for one that thread 6 holds, thread 6 for one that thread 2 holds (" assert-contains
    end
end

test "l2 db --order: a count with nothing around it, what is wrong in one line, who does it, and exit status 1"
    "p.sl" "" "" rounds write-scratch 2drop
    "1:100" db-order
    code 1 assert=
    # (what the run that went wrong wrote, and nothing of the others)
    out "the count is " starts_with? 1 assert=
    out "the count is " split strlist_len 2 assert=
    out "the count is 100\n" contains? 0 assert=
    out " of 100: exit code 1\n(to go back in it: l2 db --check-threads=order p.sl, then record order " assert-contains
    out "threadcheck: data race on the global 'N'\n" assert-contains
    out ") wrote it in add (p.sl:14), holding no lock\n" assert-contains
    out ") read it in add (p.sl:14), holding no lock\n" assert-contains
    # (that is how to go back in it)
    out "record order " split 1 strlist_get " " split 0 strlist_get
    let seed n in
        "p.sl --no-cache -o p --debug --check-threads=order" comp ok
        "record order " seed n str_cat "\nrun\nlast-write N\nquit\n" str_cat l2db
        1 answer "The program is about to end with exit code 1" assert-contains
        2 answer "add at p.sl:14\n" assert-contains
    end
end

test "l2 db --order: the same with a lock around it ends well in all orders, exit status 0"
    "p.sl" "        M@ mutex_lock" "        M@ mutex_unlock" rounds write-scratch 2drop
    "1:40" db-order
    code 0 assert=
    out "40 orders tried, 1 to 40: each ended with exit code 0\n" assert-str=
end

test "l2 db --order: a deadlock is exit status 1 and names who waits for whom; what cannot be tried is 2"
    "p.sl" HEAD FREE_LOCKS str_cat write-scratch 2drop
    "3:100" db-order
    code 1 assert=
    out "Deadlock: every thread waits for another one\n" starts_with? 1 assert=
    out " of 3 to 102: deadlock: thread 2 waits for a lock that thread 3 holds, thread 3 for one that thread 2 holds\n" assert-contains
    out "threadcheck" contains? 0 assert=
    "p.sl" "import stdlib.sl\nword main argc 1 - puti cr 0 end\n" write-scratch 2drop
    "1:5" db-order
    code 2 assert=
    out "1\nthe program ended with exit code 0 and had one thread only: there is no order to try\n" assert-str=
    "5" db-order
    code 2 assert=
    err "usage: l2db" assert-contains
end

test "l2 db --order: a signal, and an exit code nobody waited for"
    "p.sl" HEAD "word w drop thread_yield ready @ drop thread_yield 1 ready! 0 end
word main &w 0 thread_spawn ignore drop thread_yield thread_yield ready @ if 0 else 1 as ptr 0 ! 0 end end
" str_cat write-scratch 2drop
    "1:100" db-order
    code 1 assert=
    out " of 100: SIGSEGV" assert-contains
end
