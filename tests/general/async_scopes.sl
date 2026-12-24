# Async tasks with tries, defers, finally parts and generators open across
# yield: each task keeps its own.
import stdlib.sl
import except.sl
import async.sl
import gen.sl

#thr [* | n] -> [*]
word thr throw end

# A throw to a try in a scope with a defer (linked, as a call in it may
# throw), out of a scope inside it with one too.
word inner
    defer "  inner left" puts end
    yield 1 thr
end
word task-throws
    defer "  task-throws left" puts end
    try yield inner catch "task-throws caught " write_buf puti cr end
    yield
    try 5 let n in defer "  let left" puts end yield n thr end catch "task-throws caught " write_buf puti cr end
end

word task-waits
    defer "  task-waits left" puts end
    yield yield
    try yield 2 thr catch "task-waits caught " write_buf puti cr end
    yield
end

#pending [* | n] -> [*]
# Yields in a finally part with its error n pending.
word pending
    let n in
        try try n thr finally yield yield end catch "pending " write_buf puti cr end
    end
end

#counting [* | base] -> [*]
# A generator that yields to the scheduler too.
word counting
    let base in
        3 for i in yield base i + gen_yield yield end
    end
end
#count-task [* | base] -> [*]
word count-task
    &counting swap gen_new_arg
    dup foreach_gen puti cr yield end
    gen_free
end

word main
    try
        defer "main left" puts end
        8 sched_new
        &task-throws sched_spawn &task-waits sched_spawn
        sched_run sched_free
        8 sched_new
        &pending 11 sched_spawn_arg &pending 12 sched_spawn_arg &pending 13 sched_spawn_arg
        sched_run sched_free
        8 sched_new
        &count-task 100 sched_spawn_arg &count-task 200 sched_spawn_arg
        sched_run sched_free
        exc_depth puti cr
        3 thr
    catch "main caught " write_buf puti cr end
    exc_depth puti cr
    0
end
