# task_free of a task that waits or has yielded, and sched_free with such
# tasks: its open defers, finally parts and arena-scopes run, the innermost
# first, also in a generator the task was running; what a defer throws, and
# the tries of the task around it; the record stays in the scheduler.
import stdlib.sl
import except.sl
import arena.sl
import gen.sl
import async.sl

[*, addr:ptr | n:int] -> [*]
word say "  " write_buf puts end

[* | n:int] -> [*]
word thr throw end

# A yield two calls down: a scope around it is one a throw may leave.
[*] -> [*]
word nap yield end

# ---- Only defers (no try, no throw) ----

[* | n:int] -> [*]
word inner
    let n in
        defer "inner's defer " write_buf n puti cr end
        nap
        "not here" say
    end
end

[*] -> [*]
word defers
    defer "first" say end
    defer "second" say end
    7 inner
    defer "not reached" say end
end

[*] -> [*]
word nothing yield "not here" say end

# Waits for a pipe nobody writes to.
[* | fd:Fd] -> [*]
word waits
    let fd in
        defer "waited" say fd close ignore end
        fd await_readable
        "not here" say
    end
end

# ---- Tries, finally parts and arena-scopes between them ----

[*] -> [*]
word mixed
    defer "outermost" say end
    try
        try
            defer "in the try" say end
            arena-scope
                defer "in the arena-scope " write_buf arena_current 0 != puti cr end
                try
                    1 arena_redirect 64 alloc ignore
                    nap
                finally
                    "inner finally" say
                end
            end
        catch drop "not caught" say end
    finally
        "outer finally" say
    end
end

# ---- In a generator, in one of its own ----

[*] -> [*]
word leaf
    defer "leaf's" say end
    1 gen_yield
    nap
    2 gen_yield
end

[*] -> [*]
word branch
    &leaf gen_new
    let g in
        defer g gen_free "branch's" say end
        while g gen_pull do gen_yield end
    end
end

[*] -> [*]
word in-gen
    &branch gen_new
    let g in
        defer g gen_free "the task's" say end
        while g gen_pull do puti cr end
    end
end

[*] -> [*]
word in-gen-try
    try in-gen finally "after the generators" say end
end

[*] -> [*]
word leaf-try
    try leaf finally "leaf's finally" say end
end

# A try of the inner generator's, and one of the task's around it.
[*] -> [*]
word two-tries
    try
        &leaf-try gen_new
        let g in
            defer g gen_free "freed" say end
            while g gen_pull do puti cr end
        end
    catch drop "not caught" say end
end

[*] -> [*]
word only-try
    try nap finally "finally" say end
end

# ---- A defer that throws ----

[* | n:int] -> [*]
word throws let n in defer n thr end nap end end

# The first error is caught and the task goes on, to its end.
[*] -> [*]
word bad-defer
    defer "still runs" say end
    try 5 throws
    catch "caught inside " write_buf err_code puti cr end
    defer 6 thr end
    "goes on" say
end

# The same, and its word returns.
[*] -> [*]
word to-its-end
    try 5 throws
    catch "caught inside " write_buf err_code puti cr end
    "goes on to its end" say
end

# ---- Another task ends them ----

# Ends task 0 twice (a task that is done is only marked) and goes on.
[*] -> [*]
word killer
    sched_current 0 sched_task
    let t in
        try t task_free catch "from task_free " write_buf err_code puti cr end
        t task_status TASK_DONE == puti cr
        t task_free
    end
    current_task sched_current 1 sched_task == puti cr
    yield
    "the killer goes on" say
end

# The task run to its first yield, then ended by another.
[*, name:ptr, n:int | fn:ptr] -> [*]
word ended
    let name:str fn in
        name puts
        4 sched_new fn sched_spawn &killer sched_spawn sched_run sched_free
    end
end

# The same outside sched_run: the scheduler freed with the task waiting
# (one round run).
[*, name:ptr, n:int | fn:ptr] -> [*]
word stopped
    let name:str fn in
        name puts
        4 sched_new fn sched_spawn &defers sched_spawn
        let s in
            s _async_set_sched_ptr s _sched_round 0 _async_set_sched_ptr
            try s sched_free catch "from sched_free " write_buf err_code puti cr end
        end
    end
end

word main
    "nothing" &nothing ended
    "defers" &defers ended
    "mixed" &mixed ended
    "generators" &in-gen ended
    "generators in a try" &in-gen-try ended
    "tries in both" &two-tries ended
    "only a try" &only-try ended
    "a defer throws" &bad-defer ended
    "a defer throws, the task returns" &to-its-end ended
    "sched_free" &mixed stopped
    "sched_free, a defer throws" &bad-defer stopped
    "sched_free, the task returns" &to-its-end stopped
    "one that never ran" puts
    &defers task_new task_free
    "one that waits" puts
    open_pipe ignore
    let r w in
        4 sched_new &waits r sched_spawn_arg &killer sched_spawn sched_run sched_free
        w close ignore
    end
    0
end
