# core.sl's clock_read and the clock words on it: between two readings by
# the system call, for the clocks the kernel's vDSO has and those it has not;
# from threads that all look for it at once, tasks (their small stacks); after the environment has lost a variable; without a vDSO.
import stdlib.sl
import core/linux.sl
import time.sl
import async.sl
import threads.sl

# What the first reading found (the main thread's).
[*] -> [* | addr:ptr]
word cell tls 49456 + end

[* | clock:int] -> [* | ns:any]
word by_call
    16 alloc let clock ts in
        clock ts syscall.clock_gettime drop
        ts @ 1000000000 * ts 8 + @ +
        ts 16 free
    end
end

# clock_read's time lies between two of the system call's.
[* | clock:int] -> [* | bool]
word fits?
    let clock in
        clock by_call clock clock_read swap 1000000000 * + clock by_call
        let before now after in before now <= now after <= and end
    end
end

word all
    { 0 1 2 3 4 7 11 } let l in l @ for i in l i 1 + cell@ fits? puti end end
    ' ' putc
    99 clock_read swap puti puti ' ' putc
    monotonic_ns monotonic_ns <= puti
    time realtime drop - abs 1 <= puti
    realtime_ns 1000000000 / time - abs 1 <= puti cr
end

word reader drop 0 1000 for 1 fits? + end end

word task let n in 0 100 for 1 fits? + yield end puti ' ' putc end end

word main
    all
    # threads, the vDSO not found yet
    cell 0 !
    { 0 0 0 0 0 0 } let l in
        6 for i in l i 1 + &reader 0 thread_spawn ignore cell! end
        0 6 for i in l i 1 + cell@ dup thread_join swap thread_free + end puti cr
    end
    # (a variable gone from the environment, as C's unsetenv does it)
    envp @ if
        envp while dup @ do dup 8 + @ over swap ! 8 + end drop
    end
    cell 0 ! all
    # without one
    cell 1 ! all
    cell 0 !
    4 sched_new 3 for &task 0 sched_spawn_arg end sched_run sched_free cr
    0
end
