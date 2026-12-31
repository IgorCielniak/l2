import stdlib.sl
import lang/gvars.sl
import async.sl
import except.sl

# Tasks spawned after others have finished run on the finished ones' stacks:
# they start as new ones do, and the slots stay few.

global total

word job
    let n in
        n 3 for i in yield i + end
        total swap +!
    end
end

word thrower
    let n in
        try n yield throw catch total swap +! end
    end
end

word idle 40 for yield end end

word spawner
    300 for i in
        sched_current
        i 3 % 0 == if &thrower i 1 + sched_spawn_arg else &job i sched_spawn_arg end
        drop
        i 4 % 3 == if yield yield yield yield end
    end
end

word deep dup 0 == if ret end dup 1 - deep + end
word deep-job 200 deep total swap +! end

word main
    2 sched_new
    &idle sched_spawn &spawner sched_spawn
    sched_run
    total @ puti cr
    dup sched_task_count 40 < puti cr
    # all are finished: the next ones take the slots from the first on
    dup sched_task_count
    over &deep-job sched_spawn &deep-job sched_spawn sched_run drop
    over sched_task_count == puti cr
    total @ puti cr
    # one marked as finished gives up its slot, one freed too
    dup sched_task_count
    let s n in
        n for s &idle sched_spawn drop end
        s 1 sched_task TASK_DONE task_set_status
        s 0 sched_task task_free
        s &deep-job sched_spawn drop
        s 0 sched_task task_status TASK_READY == puti cr
        s 1 sched_task task_status TASK_DONE == puti cr
        s &job 1000 sched_spawn_arg drop
        s 1 sched_task task_status TASK_READY == puti cr
        s sched_task_count n == puti cr
        s sched_run sched_free
    end
    total @ puti cr
    0
end
