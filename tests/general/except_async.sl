import stdlib.sl
import except.sl
import async.sl

# Each async task has its own innermost try: a task that throws after
# yielding reaches its own catch part, not one a task that ran in between
# entered.

#task-a [*] -> [*]
word task-a
    try
        "a in" puts yield yield
        "a throws" puts 11 throw
    catch
        "a caught " write_buf puti cr
    end
end

#task-b [*] -> [*]
word task-b
    try
        "b in" puts yield yield yield
        "b out" puts
    catch
        "b caught (wrong) " write_buf puti cr
    end
    try 22 throw catch "b caught " write_buf puti cr end
end

word main
    try
        8 sched_new
        &task-a sched_spawn
        &task-b sched_spawn
        sched_run
        sched_free
        exc_depth puti cr
        33 throw
    catch
        "main caught " write_buf puti cr
    end
    0
end
