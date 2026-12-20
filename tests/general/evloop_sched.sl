# async.sl's tasks on an evloop.sl loop (ev_sched_run): a task reading a
# regular file does not wait, a task a watcher spawns runs, a task waiting
# on a pipe wakes when a timer of the loop writes to it, a sleeping one when
# its time comes, and the loop's timer ticks meanwhile.
#
# Each step sets off the next (the file task arms the timer that spawns a
# task, that task arms the timer that writes, the reader spawns the
# sleeper), so the order of the lines does not hang on how fast the machine
# is.

import stdlib.sl
import evloop.sl
import async.sl
import fs.sl

global g_r
global g_w
global g_loop
global g_sched

word sleeper
    40 async_sleep_ms
    "task slept" puts
end

word reader
    64 alloc
    with buf in
        g_r @ buf @ 64 async_read
        "task read " write_buf buf @ swap write_buf cr
        buf @ 64 free
    end
    g_sched @ &sleeper sched_spawn drop
end

word spawned
    "spawned task ran" puts
    g_loop @ 15 0 q( drop g_w @ "hi" syscall.write drop "timer wrote" puts ) ev_timer drop
end

word filer
    "/proc/self/stat" O_RDONLY 0 open_file
    dup 0 >= if
        dup await_readable
        "file ready" puts
        close drop
    else
        drop
    end
    g_loop @ 5 0 q( drop g_sched @ &spawned sched_spawn drop ) ev_timer drop
end

word main
    open_pipe g_w swap ! g_r swap !
    g_r @ set_nonblocking drop
    ev_new 8 sched_new
    with loop sched in
        g_loop loop @ !
        g_sched sched @ !
        0 box_new
        with ticks in
            loop @ 10 10 q( ticks | drop ticks @ dup box@ 1 + box! ) ev_timer
            with tw in
                sched @ &reader sched_spawn &filer sched_spawn
                loop @ swap ev_sched_run sched_free
                ticks @ box@ 2 >= if "ticked meanwhile" puts end
                tw @ ev_cancel
            end
            ticks @ box_free
        end
        loop @ ev_free
    end
    g_r @ close drop g_w @ close drop
    0
end
