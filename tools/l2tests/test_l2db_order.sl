# test_l2db_order - `record order SEED` of l2db (tools/l2db_rthreads.sl): a
# random number says which thread goes on.  A lost wakeup, locks taken in two
# orders and a program that ends before its threads are found, and can be gone
# back in; the same seed gives the same order; what is a deadlock and what is not.

import ./tools_support.sl
import ./record_support.sl

const HEAD "import stdlib.sl
import gvars.sl
import linux.sl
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
    &waiter 0 thread_spawn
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
    &one 0 thread_spawn &two 0 thread_spawn
    let t u in t thread_join drop u thread_join drop end
    0
end
"

const LETTERS "word w let c in 6 for c putc end 0 end end
word main
    32 alloc
    let ts in
        4 for i in ts i 8 * + &w 'a' i + thread_spawn ! end
        4 for i in ts i 8 * + @ thread_join drop end
    end
    cr 0
end
"

#made [*, program | len] -> [*]
word made let p n in HEAD p n str_cat "--debug" build end end

#lines-of [*, text | len] -> [* | l]
word lines-of "\n" split end

test "a lost wakeup: the first order that has it, back to the write it missed, and once more"
    WAKEUP made
    "record order 1:400\nrun\nthreads\nlast-write ready\nthreads\ngoto end\ncontinue\nrun\nquit\n" l2db
    1 answer "Deadlock: every thread waits for another one (threads shows where)\nOrder " starts_with? 1 assert=
    1 answer " tried); run takes it again\n" assert-contains
    2 answer lines-of strlist_len 3 assert=
    3 answer "ready is written here\n" assert-contains
    # (the write came while the waiter was between its look and its wait)
    3 answer "main at p.sl:17\n" assert-contains
    4 answer "* 1  " starts_with? 1 assert=
    6 answer "Deadlock: " starts_with? 1 assert=
    7 answer "Deadlock: " starts_with? 1 assert=
    7 answer "Order" contains? 0 assert=
end

test "two locks taken in two orders"
    TWO_LOCKS made
    "record order 1:200\nrun\nthreads\nquit\n" l2db
    1 answer "Deadlock: " starts_with? 1 assert=
    2 answer "__mutex_lock\n" split strlist_len 3 assert=
end

test "the same seed gives the same order, another one another"
    LETTERS made
    "record order 1:60\nrun\nrun\nquit\n" l2db
    1 answer 2 answer assert-str=
    1 answer "60 orders tried, 1 to 60: each ended with exit code 0\n" assert-contains
    1 answer lines-of
    let l in
        0
        let other in
            59 for i in l i strlist_get l i 1 + strlist_get streq not if other 1 + other! end end
            other 40 > 1 assert=
        end
    end
    "record order 7\nrun\ngoto start\ncontinue\nquit\nrecord\n" l2db
    1 answer lines-of 0 strlist_get
    str_copy
    let a n in
        "record order 7:1\nrun\nquit\n" l2db
        1 answer lines-of 0 strlist_get a n assert-str=
    end
end

test "a program that ends before its thread did: the exit code says so"
    "word w drop thread_yield 1 ready! 0 end
word main &w 0 thread_spawn drop thread_yield ready @ if 0 else 3 end end
" made
    "record order 1:200\nrun\ninfo\nquit\n" l2db
    1 answer "The program is about to end with exit code 3" assert-contains
    1 answer "\nOrder " assert-contains
    2 answer ", order " assert-contains
end

test "a breakpoint ends the search; nothing to try with one thread; what is no seed"
    "word w drop thread_yield 1 ready! 0 end
word bad drop end
word main &w 0 thread_spawn thread_yield ready @ if 0 bad end thread_join drop 0 end
" made
    "break bad\nrecord order 1:200\nrun\nquit\n" l2db
    2 answer "Order " starts_with? 1 assert=
    2 answer "Breakpoint 1, bad at p.sl:10\n" assert-contains
    "word main 0 end\n" made
    "record order x\nrecord order 1:0\nrecord order 1:5\nrun\nquit\n" l2db
    0 answer "record order SEED[:HOW-MANY]" assert-contains
    1 answer "record order SEED[:HOW-MANY]" assert-contains
    3 answer "the program ended with exit code 0 and had one thread only: there is no order to try\n" assert-str=
end

test "a deadlock without a seed too, and of the last thread; a wait with a time or a timer is none"
    "word w drop 0 end
word main &w 0 thread_spawn thread_join drop fut 0 0 0 0 0 syscall.futex drop 0 end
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
        &waits 0 thread_spawn thread_join drop
    end
    \"woken\" puts
    # (the time is over: ETIMEDOUT)
    16 alloc let t in t 0 ! t 8 + 60000000 ! &timed t thread_spawn thread_join puti cr end
    0
end
word waits drop begin fut @ if break end fut 0 0 0 0 0 syscall.futex drop again 0 end
word timed let t in fut 128 fut i32@ t 0 0 syscall.futex end end
" made
    "record\nrun\nrecord order 3\nquit\n" l2db
    1 answer "woken\n-110\nThe program is about to end with exit code 0" assert-contains
end

