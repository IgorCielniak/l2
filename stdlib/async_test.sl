# async_test - tests of programs with tasks: a clock of their own, and the
# tasks in many orders
#
#   import async_test.sl
#
#   test-async "a slow answer is given up"
#       task-group
#           q( 3600000 async_sleep_ms ) task_start      # an hour: no time at all
#           ...
#       end
#   end
#
# `test-async "NAME" BODY end` is a test of test.sl's whose body runs many
# times (100, or `@runs N`), each time in a process of its own and with the
# tasks of async.sl, evloop.sl and taskgroup.sl in another order:
#
#   the clock   stands still while a task can run.  When none can, it goes
#               to the next timer at once.  All of async_sleep_ms,
#               task-group-ms, ev_timer, poll.sl's timers and time limits,
#               and time.sl's and core.sl's words (monotonic_ns, realtime_ns,
#               time, elapsed_ms, ...) go by it.  sleep_ms and the like move
#               it on, and no other task runs meanwhile, as always.  It starts
#               at the 1st of January 2026, 00:00:00 UTC; the clocks of
#               processor time (2 and 3 of clock_read) stay the real ones.
#   the order   which of the tasks that can run goes next is drawn from the
#               run's seed.  Each still runs once before one that yielded
#               runs again, as async.sl promises.  A descriptor may be found
#               ready later than it is, while other tasks run; async_read,
#               async_write_all and async_accept may have to wait first, and on
#               a stream socket take a part of the bytes at a time, as a network
#               does.  The first run has async.sl's own order and none of that.
#   rand        rand and rng_entropy give numbers drawn from the seed.
#
# A test fails when one of its runs does: a check of test.sl's, an error
# nothing catches, a crash, or
#   - a deadlock: no task can run, and no timer or descriptor will change
#     that.  The message says what each task waits for;
#   - 200000 steps with no end (`N async_max_steps` in BODY for more): a loop
#     that yields until a time has come waits for ever where time stands
#     still.  It should sleep;
#   - 10 seconds of real waiting (see below).
# Shown is the shortest failing run found, with its seed and the steps of its
# tasks.  The seed gives the same run again, alone:
#
#   L2_ASYNC_SEED=41/3 ./tests 'the test'       # 41: the seed; 3: only the first
#                                               # 3 choices are drawn, the rest
#                                               # are async.sl's own
#
# Real descriptors.  Only what the process does itself takes no time: a pipe,
# an event counter or a Unix socket whose other end it has, while it has no
# child process and no other thread.  Nothing can jump over the time another
# program, a child, the network or the kernel takes (TCP and UDP also to this
# process: the bytes come when the kernel brings them).  While a task waits for
# such a descriptor the clock runs as a real one, up to the next timer, and
# the run is not the same each time; the message of a failing test says so.
# Use these in place of sockets of the network:
#
#   mem_pair      [*] -> [*, a:Fd | b:Fd]     two connected ends
#   mem_listener  [*] -> [* | fd:Fd]          what async_accept, ev_on_fd, ... take
#   mem_connect   [* | listener:Fd] -> [* | fd:Fd]   a client of it
#
# All three are non-blocking, for the words of async.sl.
#
# Outside a test-async, `SEED async_fake` starts such a clock and order in
# this process and `async_fake_off` ends it (a failure then ends the program
# with status 1, its message on stderr).
#
# How: a program that imports this file has words of its own in place of some
# of async.sl's, poll.sl's, time.sl's and core.sl's (the list is at the first
# word below), which do what the real ones do while no such test runs.  Other
# programs have nothing of it.  System calls made directly (syscall.poll,
# syscall.timerfd_create, ...) stay real.  Not for programs with threads.

import stdlib.sl
import linux.sl
import async.sl
import taskgroup.sl
import poll.sl
import time.sl
import rand.sl
import strbuf.sl
import str.sl
import test.sl
import ct_store.sl

#__replace [*] -> [*]
# Gives the words this file has its own of another name, _at_real_NAME.
word __replace
    list-new
    "clock_read" list-append "sleep_ns" list-append "sleep_seconds" list-append
    "nanosleep" list-append "rng_entropy" list-append "close" list-append
    "timerfd_new" list-append "timerfd_set" list-append "poller_wait" list-append
    "wait_fd" list-append "_async_timer" list-append "_task_init" list-append
    "_sched_poll" list-append "_sched_round" list-append "async_read" list-append
    "async_write_all" list-append "async_accept" list-append
    "_async_faked?" list-append
    let names in
        names list-length for i in
            names i list-get dup "_at_real_" swap string-append ct-definition-rename-by-name drop
        end
    end
end
compile-only
compile-time __replace

const __REAL_LIMIT 10000        # ms of real waiting for one descriptor
const __SPIN_LIMIT 3000000      # the clock read so often in one step
const __MONOTONIC_0 1000        # the clocks at the start, in seconds
const __REALTIME_0 1767225600

global __on                     # the clock and the order are this file's
global __now                    # ns since the start
global __spins
global __max_steps
global __rng
global __limit                  # how many choices are drawn (-1: all)
global __task_n                 # the tasks numbered
global __round_n
global __timers_n
global __seed
global __shown                  # the steps are written down
global __in_test
global __shared                 # what the test's process reads after the run
global __timers                 # 3 cells each: descriptor, when due (0: stopped), every
global __tasks                  # by address, 4 cells: task, number, last round, its name
global __fds                    # pollfds, for what a wait is for
global __text
sized_global __pfd 8

const __TIMERS_SIZE 1048576
const __TASKS_SIZE 33554432
const __FDS_SIZE 65536
const __TASKS_MASK 1048575

# The shared memory: these cells, then lines of the steps, the last ones kept.
const __STEPS 0
const __DRAWS 8
const __WAITED 16               # it waited for real
const __ENDLESS 24              # it was ended for its number of steps
const __LINES 32
const __LINES_AT 4096
const __LINE_SIZE 200           # its length, then the text
const __LINES_KEPT 1024
const __SHARED_SIZE 208896

# ---------------------------------------------------------------------------
#  The names of the program's words
# ---------------------------------------------------------------------------

global __elf                    # the program's file, mapped; 0 not yet, 1 none
global __syms
global __syms_n
global __names
global __code
global __code_end

#__elf_load [*] -> [*]
# Finds the symbols of the program (l2s writes them; `strip` takes them away).
word __elf_load
    __elf @ if ret end
    1 __elf!
    "/proc/self/exe" drop O_RDONLY O_CLOEXEC bor 0 syscall.open
    dup 0 < if drop ret end
    let fd in
        fd 0 SEEK_END syscall.lseek
        let size in
            0 size 1 2 fd 0 mmap
            fd syscall.close drop
            size 64 < if drop ret end
            dup 0 < if drop ret end
            let f in
                f u32@ 0x464c457f != if ret end
                # (one that is loaded anywhere has other addresses)
                f 16 + u16@ 2 != if ret end
                f f 32 + @ + f 56 + u16@ for i in
                    dup i 56 * +
                    let p in
                        p u32@ 1 == p 4 + u32@ 1 band and if
                            p 16 + @ __code! p 16 + @ p 40 + @ + __code_end!
                        end
                    end
                end
                drop
                f f 40 + @ + f 60 + u16@ for i in
                    dup i 64 * +
                    let s in
                        s 4 + u32@ 2 == if
                            f s 24 + @ + __syms! s 32 + @ 24 / __syms_n!
                            dup s 40 + u32@ 64 * + 24 + @ f + __names!
                            f __elf!
                        end
                    end
                end
                drop
            end
        end
    end
end

#__sym [* | addr] -> [* | name:ptr]
# The name of the word an address is in, as the assembly has it (after "w_"),
# or 0.
word __sym
    0 0
    let at best name in
        __elf @ 1 > at __code @ >= and at __code_end @ < and not if 0 ret end
        __syms_n @ for i in
            i 24 * __syms @ + dup 8 + @
            let s v in
                v at <= v best > and if
                    s u32@ __names @ + dup u16@ 0x5f77 == if 2 + name! v best! else drop end
                end
            end
        end
        name
    end
end

#_at_quotations [*] -> [*, addr:ptr | len:int]
# Where each quotation of the program was written: "quot_1 FILE:LINE;..."
# (its text is given at the end of the program's compilation).
word _at_quotations "" end

#__quotations [* | event] -> [*]
# Compile time: the text of _at_quotations.
word __quotations
    drop
    "" ct-program-defs
    let text defs in
        defs list-length for i in
            defs i list-get dup ct-def-name dup "quot_" string-starts-with? if
                let h name in
                    h ct-def-place dup nil? if drop else
                        dup source-origin-path "/" string-split list-last ":" string-append
                        swap source-origin-start-line int>string string-append
                        name " " string-append swap string-append ";" string-append
                        text swap string-append text!
                    end
                end
            else drop drop end
        end
        # (again only when there are more: a new body is another round)
        text "at.quotations" "" ct-store-get-or string-equal? not if
            "at.quotations" text ct-store-set
            "_at_quotations" ct-definition-get-by-name drop "handle" map-get drop
            "\"" text string-append "\"" string-append ct-def-replace
        end
    end
end
compile-only

#__at_end [*] -> [*]
word __at_end
    ct-program-events? if "program.parsed" "async_test.sl:__quotations" nil ct-event-subscribe drop end
end
compile-only
compile-time __at_end

#__quotation [*, name:ptr | len:int] -> [*, place:ptr | len:int]
# Where a quotation was written; "" for another word.
word __quotation
    let name:str in
        _at_quotations
        while dup do
            ';' str_cut drop 2swap ' ' str_cut drop
            2swap name streq if 2swap 2drop ret end
            2drop
        end
    end
end

#__sym_append [*, sb:ptr | name:ptr] -> [* | sb:ptr]
# Adds a word's name, without the file a private one has before it; of a
# quotation where it was written.
word __sym_append
    dup dup strlen __quotation
    dup if rot drop strbuf_append ret end
    2drop
    over strbuf_len
    let name at in
        while name u8@ dup do
            '_' == name 1 + u8@ hex_digit_value 0 >= and if
                name 1 + u8@ hex_digit_value 16 * name 2 + u8@ hex_digit_value 0 max +
            else 0 end
            # (_XX is a character no label may have)
            dup 32 > over 127 < and over is_alnum? not and over '_' != and if
                name 3 + name!
            else
                drop name u8@ name 1 + name!
            end
            dup ':' == if drop at strbuf_truncate else strbuf_append_char end
        end
        drop
    end
end

#__inner? [* | name:ptr] -> [* | flag:flag]
# A word of the library's insides, which a message leaves out.
word __inner?
    dup strlen
    let s:str in
        s "_" starts_with? if 1 ret end
        s "yield" streq s "await_fd" streq or s "current_task" streq or s "qcall" streq or if 1 ret end
        s "_3a__" index_of 0 >= if s "test_2esl" starts_with? not ret end
        0
    end
end

#__return? [* | v] -> [* | flag:flag]
# v is the address after a call.
word __return?
    let v in
        v __code @ 8 + < v __code_end @ >= or if 0 ret end
        v 5 - u8@ 232 ==
        v 2 - u8@ 255 == v 1 - u8@ 56 band 16 == and or
        v 3 - u8@ 255 == v 2 - u8@ 56 band 16 == and or
    end
end

#__path [*, sb:ptr, task:ptr | most:int] -> [* | sb:ptr]
# Adds the words a task that does not run is in, the innermost first, `most`
# of them.
word __path
    0 0
    let task most n last in
        task task_ret_sp dup 0 == if drop ret end
        task task_stack_base if task 72 + @ else dup 8192 + end
        let p top in
            while p top < do
                p @ __return? if
                    p @ 1 - __sym
                    let s in
                        s 0 != s last != and if
                            s last!
                            s __inner? not if
                                s strlen
                                let sn in
                                    s sn "test_2esl" starts_with? s sn "main" streq or if break end
                                    n most < if
                                        n if " < " strbuf_append else ", in " strbuf_append end
                                        s sn "__l2t_body" starts_with? if "the test's body" strbuf_append else s __sym_append end
                                    end
                                    n 1 + n!
                                    s sn "__l2t_body" starts_with? if break end
                                end
                            end
                        end
                    end
                end
                p 8 + p!
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Choices
# ---------------------------------------------------------------------------

#__draw [* | n:int] -> [* | k:int]
# A choice of 0 .. n-1; 0, which is what async.sl does, for the ones after the
# last that is drawn.
word __draw
    dup 2 < if drop 0 ret end
    __limit @ 0 >= if __shared @ __DRAWS + @ __limit @ >= if drop 0 ret end end
    __shared @ __DRAWS + 1 +!
    __rng @ swap rng_below
end

#__chance [* | n:int] -> [* | flag:flag]
# 1 once in n times.
word __chance dup __draw 1 + == end

# ---------------------------------------------------------------------------
#  The steps, written down
# ---------------------------------------------------------------------------

#__ms_append [*, sb:ptr | ns:int] -> [* | sb:ptr]
# Adds a time in ms, with its decimals when it has some.
word __ms_append
    dup 1000000 % if 6 strbuf_append_fixed else 1000000 / strbuf_append_int end
    " ms" strbuf_append
end

#__line [*] -> [* | sb:ptr]
# Starts a line with the time.
word __line
    __text @ strbuf_reset __now @ __ms_append
    # (right-aligned)
    dup strbuf_len 14 swap - 0 max
    let sb room in
        __text @ strbuf_reset room for 32 strbuf_append_char end
        __now @ __ms_append "  " strbuf_append
    end
end

#__line_over [* | sb:ptr] -> [*]
# Keeps the line.
word __line_over
    strbuf_str __LINE_SIZE 8 - min
    __shared @ __LINES + dup @ dup 1 + rot swap ! __LINES_KEPT % __LINE_SIZE * __shared @ + __LINES_AT +
    let a n at in
        at n !
        at 8 + a n memcpy 2drop
    end
end

#__entry [* | task:ptr] -> [* | entry:ptr]
# A task's place in the table (its first cell is 0 when it is not there).
word __entry
    dup 4 shr 0x9E3779B97F4A7C15 * 44 shr
    let task i in
        begin
            i __TASKS_MASK band 32 * __tasks @ +
            dup @ dup 0 == swap task == or if ret end
            drop i 1 + i!
        again
    end
end
wrapping

#__number [* | task:ptr] -> [* | entry:ptr]
# The task's entry, with a number when it has none.
word __number
    dup __entry
    let task e in
        e @ 0 == if
            e task !
            # (code that is no task, main say, has no stacks of async.sl's)
            task task_stack_base if __task_n 1 +! e 8 + __task_n @ ! else e 8 + 0 ! end
        end
        e
    end
end

#__task_append [*, sb:ptr | task:ptr] -> [* | sb:ptr]
# Adds "task N (NAME)".
word __task_append
    __number
    let e in
        e 8 + @ 0 == if __in_test @ if "the test's body" else "the main code" end strbuf_append ret end
        "task " strbuf_append e 8 + @ strbuf_append_int
        e 24 + @ dup if dup strlen "__group_timer" ends_with? end if " (a time limit)" strbuf_append ret end
        e 24 + @ if " (" strbuf_append e 24 + @ __sym_append ")" strbuf_append end
    end
end

#__timer [* | fd:Fd] -> [* | timer:ptr]
# The timer of a descriptor, or 0.
word __timer
    let fd in
        __timers_n @ for i in
            i 24 * __timers @ + dup @ fd == if ret end
            drop
        end
        0
    end
end

#__link_of [* | fd:Fd] -> [*, addr:ptr | len:int]
# What /proc says a descriptor is ("pipe:[123]", "/dev/null"), for a moment.
word __link_of
    32 strbuf_new "/proc/self/fd/" strbuf_append swap as int strbuf_append_int 0 strbuf_append_char
    let sb in
        sb strbuf_data __fds @ __FDS_SIZE + 256 - 200 syscall.readlink
        __fds @ __FDS_SIZE + 256 - swap 0 max
        sb strbuf_free
    end
end

#__fd_append [*, sb:ptr | fd:Fd] -> [* | sb:ptr]
# Adds "descriptor N (what it is)".
word __fd_append
    let fd in
        "descriptor " strbuf_append fd as int strbuf_append_int
        fd __link_of dup 0 == if 2drop ret end
        2dup "socket:" starts_with? if 2drop "a socket"
        elif 2dup "pipe:" starts_with? if 2drop "a pipe"
        elif 2dup "anon_inode:" starts_with? if 11 - swap 11 + swap end
        rot " (" strbuf_append -rot strbuf_append ")" strbuf_append
    end
end

#__waits_append [*, sb:ptr | task:ptr] -> [* | sb:ptr]
# Adds what a task that does not run waits for.
word __waits_append
    let t in
        t task_status TASK_DONE == if "ends" strbuf_append ret end
        t task_status TASK_READY == if "yields" strbuf_append ret end
        t task_status TASK_PARKED == if "waits to be woken" strbuf_append ret end
        t 56 + @ __timer
        let timer in
            timer if "sleeps until " strbuf_append timer 8 + @ __ms_append ret end
        end
        "waits for " strbuf_append t 56 + @ __fd_append
        t 64 + @ POLLIN band if " to be readable" else " to be writable" end strbuf_append
    end
end

#__name_set [*, entry:ptr | task:ptr] -> [*]
# The task's name: the quotation or the word it began with.
word __name_set
    dup _task_work dup if nip else drop task_entry_fn end
    dup if __sym end
    swap 24 + swap !
end

#__step_line [* | task:ptr] -> [*]
# Writes down what a task did: where it stopped, or that it ended.
word __step_line
    let t in
        t __number
        let e in
            e 24 + @ 0 == if e t __name_set end
            __line t __task_append ": " strbuf_append t __waits_append
            t task_status TASK_DONE != if t 4 __path end
            __line_over
        end
    end
end

# ---------------------------------------------------------------------------
#  Failures that are not a check's
# ---------------------------------------------------------------------------

#__fail_begin [*] -> [*]
# Starts the message of a failure.
word __fail_begin
    __in_test @ if _l2t_say_failed else "error: async_test.sl: " ewrite_buf end
end

#__say [*, addr:ptr | len:int] -> [*]
word __say __in_test @ if _l2t_say else ewrite_buf end end

#__fail_end [*] -> (does not return)
word __fail_end __in_test @ if _l2t_child_leave else 1 exit end end

#__say_tasks [*] -> [*]
# Says what each task that has not ended waits for.
word __say_tasks
    sched_current dup 0 == if drop ret end
    let sched in
        sched sched_task_count for i in
            sched i sched_task
            let t in
                t task_status TASK_DONE != t task_status TASK_RUNNING != and if
                    t __number t __name_set
                    __text @ strbuf_reset "    " strbuf_append t __task_append ": " strbuf_append
                    t __waits_append t 6 __path "\n" strbuf_append strbuf_str __say
                end
            end
        end
    end
end

#__say_now [*] -> [*]
word __say_now __text @ strbuf_reset __now @ __ms_append strbuf_str __say end

# ---------------------------------------------------------------------------
#  The clock
# ---------------------------------------------------------------------------

#clock_read [* | clock:int] -> [*, seconds:int | nanoseconds:int]
# core.sl's, or this file's clock.
word clock_read
    __on @ not if _at_real_clock_read ret end
    dup 2 == over 3 == or if _at_real_clock_read ret end
    __spins 1 +!
    __spins @ __SPIN_LIMIT > if
        __fail_begin "a task reads the clock again and again and does not wait: time stands still while a task runs, so a loop that runs until a time has come never ends (sleep in it)\n" __say
        __fail_end
    end
    dup 0 == over 5 == or swap 11 == or if __REALTIME_0 else __MONOTONIC_0 end
    __now @ 1000000000 / +
    __now @ 1000000000 %
end

#__real_ns [*] -> [* | ns:int]
word __real_ns 1 _at_real_clock_read swap 1000000000 * + end

#sleep_ns [* | nanoseconds:int] -> [*]
# time.sl's; it moves this file's clock on.
word sleep_ns
    __on @ if 0 max __now swap +! 0 __spins! else _at_real_sleep_ns end
end

#sleep_seconds [* | seconds:int] -> [*]
word sleep_seconds
    __on @ if 1000000000 * sleep_ns else _at_real_sleep_seconds end
end

#nanosleep [* | ts_ptr:ptr] -> [*]
word nanosleep
    __on @ if dup @ 1000000000 * swap 8 + @ + sleep_ns else _at_real_nanosleep end
end

#rng_entropy [*] -> [* | seed:int]
# rand.sl's, or a number drawn from the seed.
word rng_entropy
    __on @ if __rng @ rng_next else _at_real_rng_entropy end
end

# A timer of this clock is an event counter (eventfd), which reads and polls as
# a timerfd does; the clock adds to it when the timer is due.

#timerfd_new [*] -> [* | fd:Fd]
# poll.sl's, or a timer of this file's clock.
word timerfd_new
    __on @ not if _at_real_timerfd_new ret end
    0 eventfd_new
    dup 0 < if ret end
    __timers_n @ 24 * __timers @ +
    let fd t in
        __timers_n @ 24 * 24 + __TIMERS_SIZE > if "async_test.sl: too many timers" die end
        t fd ! t 8 + 0 ! t 16 + 0 !
        __timers_n 1 +!
        fd
    end
end
must-use

#timerfd_set [*, fd:Fd, first_ns:int | interval_ns:int] -> [* | res:int]
# poll.sl's, for a timer of either kind.
word timerfd_set
    2 pick __on @ if __timer else drop 0 end
    let t in
        t not if _at_real_timerfd_set ret end
        t 16 + swap !
        dup if __now @ + end t 8 + swap !
        timerfd_read drop
        0
    end
end

#_async_timer [* | ms:int] -> [* | fd:Fd] || [* | neg_errno:int]
# async.sl's, or a timer of this file's clock.
word _async_timer
    __on @ not if _at_real__async_timer ret end
    timerfd_new dup 0 < if nip ret end
    let ms fd in fd ms 1000000 * 0 timerfd_set drop fd end
end

#close [* | fd:Fd] -> [* | res:int]
# io.sl's; a timer of this file's clock is gone with it.
word close
    __on @ if
        dup __timer
        dup if
            # (the last one in its place)
            __timers_n -1 +!
            __timers_n @ 24 * __timers @ +
            let t last in
                t last @ ! t 8 + last 8 + @ ! t 16 + last 16 + @ !
            end
        else drop end
    end
    _at_real_close
end
must-use

#__next_due [*] -> [* | ns:int]
# When the next timer is due, or -1.
word __next_due
    -1
    __timers_n @ for i in
        i 24 * __timers @ + 8 + @
        let next due in
            due 0 != next 0 < due next < or and if due else next end
        end
    end
end

#__timers_fire [*] -> [*]
# Makes the timers that are due readable.
word __timers_fire
    __timers_n @ for i in
        i 24 * __timers @ +
        let t in
            t 8 + @
            let due in
                due 0 != due __now @ <= and if
                    t 16 + @ dup if
                        __now @ due - over / 1 +
                        t @ over eventfd_signal drop
                        * due + t 8 + swap !
                    else
                        drop t @ 1 eventfd_signal drop
                        t 8 + 0 !
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Waiting
# ---------------------------------------------------------------------------

#__alone? [*] -> [* | flag:flag]
# The process has no child and no other thread.
word __alone?
    __fds @ __FDS_SIZE + 512 -
    let buf in
        "/proc/self/task" drop buf syscall.stat 0 == if buf 16 + @ 3 > if 0 ret end end
        # (waitid with WEXITED, WNOHANG and WNOWAIT: no child is reaped)
        0 0 buf 0x1000005 0 syscall.waitid 0 <
    end
end

#__inode [* | fd:Fd] -> [*, mode:int, inode:int]
# What kind of file a descriptor is of (0: none), and which.
word __inode
    __fds @ __FDS_SIZE + 512 -
    let buf in
        buf syscall.fstat 0 < if 0 0 ret end
        buf 24 + u32@ 61440 band buf 8 + @
    end
end

#__own_socket? [* | fd:Fd] -> [* | flag:flag]
# A Unix socket whose other end this process made (or that listens).
word __own_socket?
    0 0
    with fd val len in
        len 8 !
        fd @ 1 39 val len syscall.getsockopt 0 <            # SO_DOMAIN
        val u32@ 1 != or if 0 ret end
        len 4 !
        fd @ 1 30 val len syscall.getsockopt drop           # SO_ACCEPTCONN
        val u32@ if 1 ret end
        # (a struct ucred, 12 bytes: the process first)
        len 12 !
        fd @ 1 17 __fds @ __FDS_SIZE + 512 - len syscall.getsockopt drop    # SO_PEERCRED
        __fds @ __FDS_SIZE + 512 - u32@
        dup 0 == swap syscall.getpid == or
    end
end

#__outside? [*, fd:Fd | alone:flag] -> [* | flag:flag]
# What makes the descriptor ready may come from outside this process.
word __outside?
    let fd alone in
        fd __timer if 0 ret end
        alone not if 1 ret end
        fd __inode
        let mode inode in
            mode 4096 == if
                # (a pipe: not one the process was started with)
                3 for i in i as Fd __inode nip inode == if 1 ret end end
                0 ret
            end
            mode 49152 == if fd __own_socket? not ret end
        end
        fd __link_of "anon_inode:[eventfd]" streq not
    end
end

#__idle [*, look:ptr, n:int, wait:ptr, wait_n:int | deadline:int] -> [* | again:flag]
# Nothing can go on: the clock goes to what comes next.  look: pollfds of what
# is waited for; wait: those to poll for it; deadline: when the wait itself is
# over (-1: never).  1: look again; 0: the deadline has come.
word __idle
    __next_due 0 0
    let look n wait wait_n deadline next last outside in
        deadline 0 >= next 0 < deadline next <= or and if deadline next! 1 last! end
        __alone?
        let alone in
            n for i in
                look i 8 * + u32@ alone __outside? if look i 8 * + u32@ 1 + outside! break end
            end
        end
        outside if
            __shared @ __WAITED + 1 !
            __real_ns
            let t0 in
                wait wait_n
                next 0 < if __REAL_LIMIT else next __now @ - 999999 + 1000000 / 0 max __REAL_LIMIT min end
                syscall.poll
                let got in
                    # (the time it took)
                    __now @ __real_ns t0 - +
                    next 0 >= if got 0 == if next max else next min end end
                    __now @ max
                    let now in
                        got 0 == next 0 < next __now @ - __REAL_LIMIT 1000000 * > or and if
                            __fail_begin "waited 10 s for " __say
                            __text @ strbuf_reset outside 1 - __fd_append strbuf_str __say
                            ": what is outside the process takes real time, which nothing can jump over (see async_test.sl for descriptors that take none)\n" __say
                            __say_tasks __fail_end
                        end
                        now __now!
                    end
                    got 0 != if 1 ret end
                end
            end
        elif next 0 >= if
            next __now @ max __now!
        else
            __fail_begin "a deadlock at " __say __say_now
            ": no task can run, and no timer or descriptor will change that\n" __say
            # (_sched_poll waits for its tasks' descriptors only)
            look wait != n 0 != and if
                __text @ strbuf_reset "    waited for:" strbuf_append
                n for i in i if "," strbuf_append end " " strbuf_append look i 8 * + u32@ __fd_append end
                "\n" strbuf_append strbuf_str __say
            end
            __say_tasks __fail_end
        end
        __timers_fire
        last not
    end
end

#__task_ready [* | task:ptr] -> [*]
word __task_ready TASK_READY ! end

#_async_faked? [*] -> [* | flag:flag]
word _async_faked? __on @ end

#_sched_poll [* | sched:ptr] -> [*]
# async.sl's: the tasks whose descriptor is ready can run (some a little
# later, while others can); when none can, the clock goes on.
word _sched_poll
    __on @ not if _at_real__sched_poll ret end
    __timers_fire
    let sched in
        begin
            0
            sched sched_task_count for i in
                sched i sched_task
                let t in
                    t task_status TASK_WAITING == if
                        dup 8 * sched 56 + @ + t 56 + @ t 64 + @ 32 shl bor !
                        dup 8 * sched 64 + @ + i !
                        1 +
                    end
                end
            end
            # (an event loop's after them: ev_sched_run)
            sched 160 + @ if
                dup 8 * sched 56 + @ + sched 120 + @ 1 - POLLIN 32 shl bor !
                1 +
            end
            sched 56 + @ sched TASK_READY _sched_any 0
            let n fds busy woken in
                n if
                    fds n 0 syscall.poll dup 0 > if
                        let ready in
                            n for i in
                                fds i 8 * + 6 + u16@ if
                                    ready 1 - ready!
                                    ready 0 == busy woken or not and if 0 else 4 __chance end not if
                                        1 woken!
                                        i 1 + n == sched 160 + @ 0 != and if sched 152 + 1 !
                                        else sched sched 64 + @ i 8 * + @ sched_task __task_ready end
                                    end
                                end
                            end
                        end
                    else drop end
                end
                busy woken or if ret end
                sched 160 + @ if
                    # (what the loop watches, and the tasks' descriptors)
                    sched 120 + @ 1 - as Fd __watched
                    let k in
                        n 1 - __FDS_SIZE 1024 - 8 / k - min 0 max
                        let m in
                            __fds @ k 8 * + fds m 8 * memcpy 2drop
                            __fds @ k m + fds n -1 __idle drop
                        end
                    end
                else
                    fds n fds n -1 __idle drop
                end
            end
        again
    end
end

#__watched [* | ep:Fd] -> [* | n:int]
# The descriptors a poller watches, as pollfds in __fds.
word __watched
    32 strbuf_new "/proc/self/fdinfo/" strbuf_append swap as int strbuf_append_int 0 strbuf_append_char
    let sb in
        sb strbuf_data O_RDONLY 0 syscall.open
        sb strbuf_free
        dup 0 < if drop 0 ret end
        dup fd_read_all drop
        rot syscall.close drop
        0 0
        let text:str at n in
            while text "tfd:" at index_of_from dup 0 >= do
                4 + at!
                while text drop at + u8@ 32 == do at 1 + at! end
                0 while text drop at + u8@ is_digit? do 10 * text drop at + u8@ '0' - + at 1 + at! end
                n 8 * __fds @ + swap !
                n 1 + __FDS_SIZE 1024 - 8 / min n!
            end
            drop
            text str_free
            n
        end
    end
end

#poller_wait [*, ep:Fd, buf:ptr, max:int | timeout_ms:int] -> [* | n:int]
# poll.sl's, by this file's clock: the events in a drawn order, some of them
# a little later.
word poller_wait
    __on @ not if _at_real_poller_wait ret end
    __timers_fire
    dup 0 > if dup 1000000 * __now @ + else -1 end
    let ep buf max ms deadline in
        ms 0 == if 4 __chance if 0 ret end end
        begin
            ep buf 3 __chance if 1 else max end 0 _at_real_poller_wait
            dup 0 < if ret end
            dup 0 > if
                let n in
                    n 1 - for i in
                        n i - __draw i +
                        dup i != if
                            POLL_EVENT_SIZE * buf + i POLL_EVENT_SIZE * buf +
                            let a b in
                                a @ a 8 + u32@ b @ a swap ! b 8 + u32@ a 8 + swap u32!
                                b 8 + swap u32! b swap !
                            end
                        else drop end
                    end
                    __shown @ if __line "the event loop has " strbuf_append n strbuf_append_int
                        n 1 == if " event" else " events" end strbuf_append __line_over end
                    n ret
                end
            end
            drop
            ms 0 == if 0 ret end
            __pfd ep u32! __pfd 4 + POLLIN u32!
            ep __watched
            let n in __fds @ n __pfd 1 deadline __idle not if 0 ret end end
        again
    end
end

#wait_fd [*, fd:Fd, events:int | timeout_ms:int] -> [* | revents:int]
# poll.sl's, by this file's clock.  No other task runs meanwhile.
word wait_fd
    __on @ not if _at_real_wait_fd ret end
    __timers_fire
    dup 0 > if dup 1000000 * __now @ + else -1 end
    let fd ev ms deadline in
        begin
            fd ev 0 _at_real_wait_fd
            dup 0 != ms 0 == or if ret end
            drop
            __fds @ dup fd u32! 4 + ev u32!
            __fds @ 1 __fds @ 1 deadline __idle not if 0 ret end
        again
    end
end

# ---------------------------------------------------------------------------
#  The order
# ---------------------------------------------------------------------------

#_task_init [*, task:ptr, fn:WordAddr | base:ptr] -> [*]
# async.sl's; the task has a new number.
word _task_init
    __on @ if
        2 pick __entry
        let e in e 0 ! e 16 + 0 ! e 24 + 0 ! end
        2 pick let t in _at_real__task_init t __number drop end
    else _at_real__task_init end
end

#__due? [* | task:ptr] -> [* | flag:flag]
# The task can run, and has not in this round.
word __due?
    dup task_status TASK_READY == if __number 16 + @ __round_n @ != else drop 0 end
end

#__nth [*, sched:ptr | k:int] -> [* | i:int]
# The slot of the k-th task (from 0) that is __due?.
word __nth
    let sched k in
        sched sched_task_count for i in
            sched i sched_task __due? if k 0 == if i ret end k 1 - k! end
        end
        "async_test.sl: no task to run" die 0
    end
end

#_sched_round [* | sched:ptr] -> [*]
# async.sl's: resumes each ready task once, in a drawn order.
word _sched_round
    __on @ not if _at_real__sched_round ret end
    # (async.sl's own looks at all of them when it goes on)
    dup 128 + 1 !
    __round_n 1 +!
    let sched in
        begin
            # how many can run that have not in this round, then one of them
            0
            sched sched_task_count for i in
                sched i sched_task __due? if 1 + end
            end
            dup 0 == if drop break end
            __draw sched swap __nth
            let i in
                sched i sched_task
                let t in
                    t __number 16 + __round_n @ !
                    __shared @ __STEPS + 1 +!
                    0 __spins!
                    sched i sched_set_current_idx t _async_resume
                    __shown @ if t __step_line end
                end
            end
            __shared @ __STEPS + @ __max_steps @ >= if
                __shared @ __ENDLESS + 1 !
                __fail_begin __text @ strbuf_reset __max_steps @ strbuf_append_int strbuf_str __say
                " steps and no end at " __say __say_now
                ": time stands still while a task can run, so a loop that yields until a time has come never ends (async_sleep_ms in it)\n" __say
                __say_tasks __fail_end
            end
        again
        sched 88 + @ if sched _round_over end
    end
end

# ---------------------------------------------------------------------------
#  Reading and writing
# ---------------------------------------------------------------------------

#__part [*, fd:Fd | len:int] -> [* | len:int]
# How much of len a stream socket takes or gives at once.
word __part
    0 0
    with fd len val size in
        len @ 2 < if len @ ret end
        2 __chance not if len @ ret end
        size 4 !
        fd @ 1 3 val size syscall.getsockopt 0 < val u32@ 1 != or if len @ ret end   # SO_TYPE
        2 __chance if len @ 8 min else len @ end __draw 1 +
    end
end

#__late [*, fd:Fd | events:int] -> [*]
# One time in four waits for the descriptor before it is used.
word __late 4 __chance if await_fd else 2drop end end

#async_read [*, fd:Fd, buf:ptr | len:int] -> [* | n:int] || [* | neg_errno:int]
# async.sl's; a stream socket may give a part of what it has.
word async_read
    __on @ if 2 pick POLLIN __late 2 pick swap __part end
    _at_real_async_read
end

#async_write_all [*, fd:Fd, buf:ptr | len:int] -> [* | written:int] || [* | neg_errno:int]
# async.sl's; a stream socket may take a part of it and be full then.
word async_write_all
    __on @ not if _at_real_async_write_all ret end
    0
    let fd buf len done in
        fd POLLOUT __late
        while done len < do
            fd len done - __part
            let part in
                fd buf done + part _at_real_async_write_all
                dup 0 < if done if drop done end ret end
                dup done + done!
                part < if done ret end
            end
            done len < if fd await_writable end
        end
        done
    end
end
must-use

#async_accept [* | fd:Fd] -> [* | client_fd:Fd] || [* | neg_errno:int]
# async.sl's.
word async_accept
    __on @ if dup POLLIN __late end
    _at_real_async_accept
end
must-use

# ---------------------------------------------------------------------------
#  Descriptors that take no time
# ---------------------------------------------------------------------------

# (socket(2)'s: SOCK_STREAM, SOCK_NONBLOCK and SOCK_CLOEXEC)
const __STREAM 526337

#mem_pair [*] -> [*, a:Fd | b:Fd]
# Two connected ends, non-blocking: what is written to one is read from the
# other.  Waiting for them takes no time in a test-async.
word mem_pair
    0
    with fds in
        1 __STREAM 0 fds syscall.socketpair 0 < if "mem_pair: no descriptors left" die end
        fds u32@ as Fd fds 4 + u32@ as Fd
    end
end

#mem_listener [*] -> [* | fd:Fd]
# A listening socket for mem_connect, non-blocking: async_accept, ev_on_fd and
# others take it as they do one of net.sl's.
word mem_listener
    0
    with addr in
        1 __STREAM 0 syscall.socket
        addr 1 !
        # (an address of 2 bytes: the kernel gives it a name of its own)
        dup addr 2 syscall.bind 0 < over 128 syscall.listen 0 < or if "mem_listener: no socket can be made" die end
        as Fd
    end
end
must-use

#mem_connect [* | listener:Fd] -> [* | fd:Fd]
# A client connected to a mem_listener, non-blocking; it can write before it
# is accepted.
word mem_connect
    0 128 alloc
    with listener size buf in
        size 110 !
        listener @ buf @ size syscall.getsockname drop
        1 __STREAM 0 syscall.socket
        dup buf @ size @ syscall.connect
        buf @ 128 free
        0 < if "mem_connect: the listener is closed, or 128 clients wait already" die end
        as Fd
    end
end
must-use

#async_max_steps [* | n:int] -> [*]
# How many steps of its tasks a run may have (200000 at its start) before it
# is taken for one that never ends.
word async_max_steps __max_steps! end

# ---------------------------------------------------------------------------
#  Starting it
# ---------------------------------------------------------------------------

#__room [* | size:int] -> [* | addr:ptr]
# Zeroed memory that takes room only where it is used.
word __room 0 swap 3 0x4022 -1 0 mmap end

#__tables [*] -> [*]
# The memory this file needs, made before the processes of the runs, so that
# it is the same in all of them.
word __tables
    __timers @ if ret end
    __TIMERS_SIZE __room __timers!
    __TASKS_SIZE __room __tasks!
    __FDS_SIZE __room __fds!
    0 __SHARED_SIZE 3 33 -1 0 mmap __shared!
    RNG_SIZE alloc __rng!
    1024 strbuf_new __text!
    __elf_load
end

#__begin [*] -> [*]
# The clock and the order from here on, by __seed and __limit.
word __begin
    0 __now! 0 __spins! 200000 __max_steps! 0 __task_n! 0 __round_n! 0 __timers_n!
    __shared @ __LINES_AT memzero
    __rng @ __seed @ xs64_init drop
    __seed @ 1 bor srand
    1 __on!
end

#async_fake [* | seed:int] -> [*]
# From here on this process has the clock and the order of a test-async's run
# with that seed.
word async_fake
    __tables
    __on @ if async_fake_off end
    __seed! -1 __limit! 0 __shown! 0 __in_test!
    __begin
end

#async_fake_off [*] -> [*]
# The real clock and async.sl's own order again.  Timers made meanwhile never
# end: free the loops and tasks first.
word async_fake_off
    0 __on!
    __tasks @ __TASKS_SIZE munmap drop
    __TASKS_SIZE __room __tasks!
end

# ---------------------------------------------------------------------------
#  test-async
# ---------------------------------------------------------------------------

global __slot
global __body

#__run [*, seed:int, limit:int | quiet:flag] -> [* | how:int]
# One run in a process of its own: _l2t_child_run's result.
word __run
    let quiet in
        __limit! __seed!
        quiet not __shown!
        __shared @ __LINES_AT memzero
        __body @ &__begin __slot @ quiet _l2t_child_run
    end
end

#__asked [*] -> [*, seed:int, limit:int | found:flag]
# The run L2_ASYNC_SEED asks for: SEED or SEED/CHOICES.
word __asked
    "L2_ASYNC_SEED" getenv not if 2drop 0 0 0 ret end
    let s:str in
        s nip 0 == if 0 0 0 ret end
        s '/' index_of_byte
        let at in
            s drop at 0 < if s nip else at end parse_int
            at 0 < if -1 1 else s drop at + 1 + s nip at - 1 - parse_int end
            let seed ok limit ok2 in
                ok ok2 and not if "async_test.sl: L2_ASYNC_SEED is SEED or SEED/CHOICES, two numbers" die end
                seed limit 1
            end
        end
    end
end

#__kept [* | i:int] -> [*, addr:ptr | len:int]
# The line of a step.
word __kept
    __LINES_KEPT % __LINE_SIZE * __shared @ + __LINES_AT + dup 8 + swap @
end

#__report [*, runs:int, failed:int, seed:int, limit:int | how:int] -> [*]
# The message of a failing test: the run that was just made again.
word __report
    let runs failed seed limit how in
        __shared @ __DRAWS + @
        let draws in
            _l2t_say_failed
            __text @ strbuf_reset
            failed if
                failed strbuf_append_int " of " strbuf_append runs strbuf_append_int
                runs 1 == if " run" else " runs" end strbuf_append
                failed 1 == if " fails" else " fail" end strbuf_append
                ", the shortest with " strbuf_append
            else "the run has " strbuf_append end
            __shared @ __STEPS + @ dup rot swap strbuf_append_int
            swap 1 == if " step" else " steps" end strbuf_append
            "\n    again, alone: L2_ASYNC_SEED=" strbuf_append seed strbuf_append_int
            limit 0 >= if "/" strbuf_append limit strbuf_append_int end
            draws 0 == if " (async.sl's own order)" strbuf_append end
            "\n" strbuf_append strbuf_str _l2t_say
            __shared @ __WAITED + @ if
                "    (it waited for a descriptor from outside the process, so it may not be the same each time)\n" _l2t_say
            end
            how 0 == if
                "    made again, it passed: something in it is not drawn from the seed\n" _l2t_say
            end
            __slot @ _l2t_slot_text _l2t_say
            __shared @ __LINES + @
            let lines in
                "    the steps of the tasks:\n" _l2t_say
                lines 60 - 0 max
                # (the lines that repeat the one before are counted)
                let first in
                    first if __text @ strbuf_reset "      (" strbuf_append first strbuf_append_int " before these)\n" strbuf_append strbuf_str _l2t_say end
                    1 let times in
                        lines first - for i in
                            i first + __kept
                            i first + 1 + dup lines < if __kept else drop "" end
                            2over streq if
                                2drop times 1 + times!
                            else
                                _l2t_say
                                times 1 > if __text @ strbuf_reset " (" strbuf_append times strbuf_append_int " times)" strbuf_append strbuf_str _l2t_say end
                                "\n" _l2t_say 1 times!
                            end
                        end
                    end
                end
            end
        end
    end
end

#__better? [*, how:int | steps:int] -> [* | flag:flag]
# The run just made failed too and is no longer.
word __better? __shared @ __STEPS + @ >= swap 1 == and end

#__fewest [*, seed:int, limit:int | steps:int] -> [* | limit:int]
# The fewest choices drawn with which the run still fails, in no more steps.
word __fewest
    0 0
    let seed limit steps low k in
        while k limit < do
            seed k 1 __run steps __better? if k limit! break end
            k low!
            k if k 2 * else 1 end k!
        end
        while limit low - 1 > do
            low limit + 2 / k!
            seed k 1 __run steps __better? if k limit! else k low! end
        end
        limit
    end
end

#_async_tested [* | body:WordAddr] -> [*]
# Runs a test-async's body, in the test's process.
word _async_tested
    __body!
    __tables
    1 __in_test!
    _l2t_slot_new __slot!
    __asked if
        let seed limit in
            seed limit 0 __run
            dup 2 == if drop __slot @ _l2t_slot_text skip-test end
            let how in how if 0 0 seed limit how __report end end
        end
        ret
    end
    2drop
    _l2t_runs _l2t_seed 0 0 0 0 0 __real_ns
    let runs seed0 done failed steps seed limit t0 in
        while done runs < do
            seed0 done + done if -1 else 0 end 1 __run
            done 1 + done!
            dup 2 == if drop __slot @ _l2t_slot_text skip-test end
            if
                __shared @ __STEPS + @
                let n in
                    failed 0 == n steps < or if
                        n steps! seed0 done + 1 - seed! __shared @ __DRAWS + @ limit!
                    end
                end
                failed 1 + failed!
                __shared @ __ENDLESS + @ if break end
            end
            # (time to find a shorter one, but not all of it)
            failed 0 != __real_ns t0 - 5000000000 > and if break end
        end
        failed 0 == if ret end
        __shared @ __ENDLESS + @ not if seed limit steps __fewest limit! end
        # (once more, its steps written down)
        done failed seed limit seed limit 0 __run __report
    end
end

#test-async [*] -> [*]
# Compile time: `test-async "NAME" BODY end`: a test whose BODY runs with tasks in
# many orders and a clock of its own (see the top of the file).
word test-async "_async_tested" _l2t-driven end
immediate compile-only

#__register [*] -> [*]
# Compile time: the block ends with an `end`, for the scans ahead for one.
word __register "test-async" ct-parser-register-block-opener end
immediate compile-only
__register
