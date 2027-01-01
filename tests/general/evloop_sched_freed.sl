# ev_sched_run: a task that waits is freed by another one, which gives its
# place at once to a task that waits for something else: that one wakes, and
# nothing wakes the freed one's descriptor.  Then a throw out of the loop,
# the tasks still waiting.
import stdlib.sl
import except.sl
import evloop.sl
import async.sl

[* | fd:Fd] -> [*]
word waits
    let fd:Fd in
        defer "freed" puts end
        fd await_readable
        "not here" puts
    end
end

word sleeps 5 async_sleep_ms "slept" puts end

word replaces
    yield
    sched_current 0 sched_task task_free
    sched_current &sleeps sched_spawn drop
end

word main
    open_pipe ignore
    let r w in
        ev_new ignore
        let loop in
            4 sched_new &waits r sched_spawn_arg &replaces sched_spawn
            loop swap ev_sched_run sched_free
            "watchers" write_buf " " write_buf loop ev_count puti cr
            4 sched_new &waits r sched_spawn_arg
            let sched in
                loop 30 0 q( drop 7 throw ) ev_timer ignore drop
                try loop sched ev_sched_run drop catch puti cr end
                loop ev_free
                0 _async_set_sched_ptr
                sched sched_free
            end
        end
        r close ignore w close ignore
    end
    0
end
