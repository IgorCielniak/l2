# evloop.sl's timers on time (with room for a loaded machine), and async.sl
# tasks sleeping on timers at once.

import stdlib.sl
import evloop.sl
import async.sl
import time.sl

global t0

#ms-since [*] -> [* | ms]
word ms-since monotonic_ns t0 @ - 1000000 / end

#within [*, ms, lo | hi] -> [* | flag]
word within with x lo hi in x @ lo @ >= x @ hi @ < and end end

word sleeper
    with ms in
        ms @ async_sleep_ms
        "task slept " write_buf ms @ puti cr
    end
end

word main
    # a timer's accuracy: 50 ms, not early
    monotonic_ns t0 swap !
    ev_new
    with loop in
        loop @ 50 0 q( drop ms-since 50 500 within "on time " write_buf puti cr ) ev_timer drop
        # a repeating timer: 4 runs, 20 ms apart
        0 box_new
        with n in
            loop @ 20 20 q( loop n |
                drop n @ dup box@ 1 + box!
                n @ box@ 4 == if
                    ms-since 80 600 within "four ticks " write_buf puti cr
                    loop @ ev_stop
                end ) ev_timer drop
            loop @ ev_run
            n @ box_free
        end
        loop @ ev_free
    end
    # async tasks that sleep at once: they finish in the order of their
    # times, all within twice the longest
    monotonic_ns t0 swap !
    8 sched_new
    &sleeper 60 sched_spawn_arg
    &sleeper 20 sched_spawn_arg
    &sleeper 40 sched_spawn_arg
    sched_run sched_free
    ms-since 60 119 within "together " write_buf puti cr
    0
end
