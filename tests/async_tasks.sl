import ../stdlib/stdlib.sl
import ../stdlib/async.sl
import ../stdlib/gvars.sl

# Tasks yield from nested words and from inside `for` loops (each task has
# its own stacks), spawn more tasks while the scheduler runs, and wait for
# a pipe that another task fills.

word show  puti cr end

#deep [* | n] -> [*]
# Yields at the bottom of n nested calls, printing on the way back.
word deep
    dup 0 > if
        dup 1 - deep
        100 + show
    else
        drop yield
    end
end

word looper
    3 for 10 show yield end
end

word recursor
    2 deep
end

word counter
    0 4 for 1 + yield end show          # 4, kept on the task's own stack
end

word child  dup 1000 + show yield 2000 + show end

# Spawns after looper and recursor have finished, so the children take
# their slots; 77 stays on the spawner's stack throughout.
word spawner
    77
    yield yield yield yield
    sched_current &child 1 sched_spawn_arg drop
    sched_current &child 2 sched_spawn_arg drop
    sched_current &child 3 sched_spawn_arg drop
    show
end

# `with` locals across yields: both tasks run this word at once, and each
# keeps its own values.
word keeper
    with id in
        id @ 10 * with base in
            yield
            base @ id @ + show
        end
    end
end

# A pipe: the reader waits until the writer, two yields later, sends data.
global pipe_fds

word reader
    pipe_fds @ @ 4294967295 band
    dup set_nonblocking drop
    16 alloc
    2dup 16 async_read
    "read " write_buf over swap write_buf cr
    16 free drop
end

word writer
    yield yield
    "sent" puts
    pipe_fds @ 4 + @ 4294967295 band "hello" write_all drop
end

word main
    2 sched_new
    &looper sched_spawn
    &recursor sched_spawn
    &counter sched_spawn
    &spawner sched_spawn
    sched_run
    dup sched_task_count puti cr       # 4, not 7: finished slots were reused
    sched_free

    4 sched_new
    &keeper 1 sched_spawn_arg
    &keeper 2 sched_spawn_arg
    sched_run
    sched_free

    16 alloc pipe_fds swap !
    pipe_fds @ syscall.pipe drop
    4 sched_new
    &reader sched_spawn
    &writer sched_spawn
    sched_run
    sched_free
    pipe_fds @ @ 4294967295 band syscall.close drop
    pipe_fds @ 4 + @ 4294967295 band syscall.close drop
    pipe_fds @ 16 free
    "end" puts
    0
end
