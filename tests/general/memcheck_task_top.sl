# --check-memory in the outermost word of a task that is freed while it waits and
# goes on to its end (a task-group's, whose record of a try takes what ends it):
# the walk through the callers of what is freed there ends at the top of the
# task's native stack, also when nothing readable is above.
import stdlib.sl
import core/linux.sl
import lang/quot.sl
import async.sl
import taskgroup.sl

word nothing end

word opens
    let ms in
        yield
        task-group
            # (a quotation with a value: its end frees it)
            q( ms | defer "ended" puts end ms async_sleep_ms ) task_start
            ms async_sleep_ms
        end
    end
end

word main
    # (stacks with a page above that cannot be read: the group's task gets them,
    # from one that has finished)
    ASYNC_BLOCK_SIZE 4096 + map_alloc TASK_SIZE map_alloc
    let base task in
        base ASYNC_BLOCK_SIZE + 4096 PROT_NONE syscall.mprotect puti cr
        task &nothing base _task_init
        2 sched_new &opens 60000 sched_spawn_arg task sched_add
        dup _async_set_sched_ptr
        2 for dup _sched_poll dup _sched_round end
        dup 1 sched_task task_stack_base base == puti cr
        dup 0 sched_task task_free
        "freed" puts
        sched_free
        base ASYNC_BLOCK_SIZE + 4096 map_free
    end
    0
end
