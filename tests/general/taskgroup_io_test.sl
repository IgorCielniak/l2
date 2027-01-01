# taskgroup.sl: tasks cancelled while they accept, read, write and sleep
# (every descriptor closed again), groups in the tasks of a scheduler and of
# an event loop, tasks freed from outside with a group open, generators, and
# thousands of tasks with failures at random moments.
import stdlib.sl
import lang/gvars.sl
import net.sl
import gen.sl
import evloop.sl
import taskgroup.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global started
global ended
global g_loop
global echoes

[*, addr:ptr, len:int | n:int] -> [*]
word say
    let a:str n in a write_buf " " write_buf n puti cr end
end

[* | n:int] -> [*]
word nap for yield end end

[* | n:int] -> [*]
word thr throw end

[* | err:ptr] -> [*]
word code dup err_code "caught" rot say err_free end

# The lowest free descriptor: the same before and after when none leaks.
[*] -> [* | fd:any]
word lowest 0 syscall.dup dup as Fd close ignore end

# ---- Descriptors ----

# Accepts until it is cancelled, each connection in a task that reads.
[* | fd:Fd] -> [*]
word server
    let fd:Fd in
        defer fd close ignore "listener closed" puts end
        task-group
            begin
                fd async_accept ignore
                let c:Fd in q( c | c as Fd connection ) task_start end
            again
        end
    end
end

[* | fd:Fd] -> [*]
word connection
    64 alloc
    let fd:Fd buf in
        started 1 +!
        defer ended 1 +! buf 64 free fd close ignore end
        while fd buf 64 async_read either dup 0 > do fd buf rot async_write_all ignore end
        drop
    end
end

# Sends a word, reads it back, and then waits for what never comes.
[* | port:int] -> [*]
word client
    INADDR_LOOPBACK swap tcp_connect ignore as Fd
    64 alloc
    let fd:Fd buf in
        defer buf 64 free fd close ignore end
        fd set_nonblocking ignore
        fd "echo" async_write_all ignore
        fd buf 64 async_read ignore "echoed" rot say
        echoes 1 +!
        fd buf 64 async_read ignore "not here" rot say
    end
end

word sockets
    "-- sockets" puts
    lowest
    INADDR_LOOPBACK 0 16 tcp_listen ignore as Fd
    64 alloc
    let low fd:Fd sa in
        fd set_nonblocking ignore
        fd sa sock_name ignore
        sa 2 + u8@ 256 * sa 3 + u8@ +
        sa 64 free
        let port in
            try
                task-group
                    q( fd | fd as Fd server ) task_start
                    3 for q( port | port client ) task_start end
                    while echoes @ 3 < do yield end
                    42 thr
                end
            catch code end
        end
        "connections" started @ ended @ == say
        "none leaked" lowest low == say
    end
end

# Writes more than a socket takes.
[* | fd:Fd] -> [*]
word fill
    10000000 alloc
    let fd:Fd buf in
        defer buf 10000000 free "writer over" puts end
        fd buf 10000000 async_write_all ignore
        "not here" 1 say
    end
end

word blocked-write
    "-- write" puts
    lowest
    SOCK_STREAM socketpair ignore
    let low a:Fd b:Fd in
        a set_nonblocking ignore
        try 20 task-group-ms q( a | a fill ) task_start end catch err_msg puts end
        a close ignore b close ignore
        "none leaked" lowest low == say
    end
end

# ---- In a scheduler's tasks ----

[* | n:int] -> [*]
word two-in-one
    let n in
        try
            task-group
                q( n | n 1 + nap n 100 + thr ) task_start
                q( 50 nap ) task_start
                n 1 == if 50 nap end
            end
        catch code end
    end
end

word in-a-scheduler
    "-- in a scheduler" puts
    4 sched_new
    &two-in-one 1 sched_spawn_arg &two-in-one 2 sched_spawn_arg &two-in-one 0 sched_spawn_arg
    sched_run
    # (the finished tasks' slots are used again)
    dup sched_task_count
    over &two-in-one 1 sched_spawn_arg drop
    over sched_run drop
    over sched_task_count == "slots kept" rot say
    sched_free
    "none left" sched_current 0 == say
end

# ---- On an event loop ----

[*] -> [*]
word looped
    lowest
    let low in
        try 15 task-group-ms q( 60000 async_sleep_ms ) task_start 60000 async_sleep_ms end
        catch err_msg puts end
        task-group
            task_group_current
            let g in
                # a watcher of the loop, no task, cancels the group
                g_loop @ 5 0 q( g | drop "watcher" puts g task_group_cancel ) ev_timer ignore drop
                q( 60000 async_sleep_ms ) task_start
                q( 60000 async_sleep_ms ) task_start
            end
        end
        # the descriptor of the one cancelled is the next one's at once
        task-group
            q( 60000 async_sleep_ms ) task_call
            let c in
                yield
                c task_cancel
                q( yield 5 async_sleep_ms "slept" puts ) task_start
            end
        end
        "none leaked" lowest low == say
    end
end

word on-a-loop
    "-- on a loop" puts
    ev_new ignore 4 sched_new
    let loop sched in
        loop g_loop!
        sched &looped sched_spawn drop
        loop sched ev_sched_run sched_free
        loop ev_free
    end
end

# ---- Freed from outside ----

# A group whose opener waits in it (1), or at its end (0).
[* | n:int] -> [*]
word open-ended
    let n in
        defer "opener" n say end
        try
            task-group
                q( defer "member 1" puts end 50 nap ) task_start
                q( defer "member 2" puts end 50 nap ) task_start
                n if 50 nap end
            end
        catch "not here" rot say
        end
    end
end

# A group whose task has not run yet, its quotation on the heap.
[*] -> [*]
word fresh
    8 let x in
        task-group q( x | "not here" x say ) task_start end
    end
end

[*] -> [*]
word nothing end

[* | n:int] -> [*]
word killer
    nap
    sched_current 0 sched_task task_free
    "freed" puts
end

word freed
    "-- freed" puts
    2 for i in
        4 sched_new
        &open-ended i sched_spawn_arg &killer 2 sched_spawn_arg
        sched_run sched_free
        # the scheduler, in the middle of it
        4 sched_new
        &open-ended i sched_spawn_arg
        let s in
            s _async_set_sched_ptr s _sched_round s _sched_round 0 _async_set_sched_ptr
            s sched_free
        end
    end
    # (the task takes the slot of one that is over, before its opener's)
    4 sched_new &nothing sched_spawn &fresh sched_spawn
    let s in
        s _async_set_sched_ptr
        s _sched_round 0 _async_set_sched_ptr
        s sched_free
    end
    "tries open" exc_depth say
end

# ---- Generators ----

# A generator with a group around each value it finds.
[*] -> [*]
word numbers
    3 for i in
        task-group q( i | 2 nap i 10 * ) task_call task_result end
        gen_yield
    end
end

word in-generators
    "-- generators" puts
    task-group
        q( &numbers gen_new dup dup foreach "got" rot say end gen_free ) task_start
    end
    # cancelled while a generator waits
    try
        task-group
            q(
                &numbers gen_new
                let g in
                    defer g gen_free "generator freed" puts end
                    g dup foreach "got" rot say end drop
                end
            ) task_start
            4 nap
            5 thr
        end
    catch code end
end

# ---- Many ----

global seed

[* | n:int] -> [* | r:int]
word random
    seed @ 1103515245 * 12345 + 2147483647 band dup seed!
    8 shr swap %
end

# Naps, fails now and then, opens a group of its own now and then.
[* | depth:int] -> [*]
word busy
    let depth in
        started 1 +!
        defer ended 1 +! end
        8 random nap
        150 random 0 == if 9 thr end
        depth 0 > 3 random 0 == and if
            try
                task-group
                    4 random for q( depth | depth 1 - busy ) task_start end
                    3 random nap
                    20 random 0 == if 8 thr end
                end
            catch 2 random if drop else thr end
            end
        end
        defer 2 random nap ended 0 +! end
        8 random nap
    end
end

word many
    "-- many" puts
    0 started! 0 ended!
    7 seed!
    halloc_count
    0 0
    let blocks whole failed in
        400 for
            try
                task-group
                    40 random for q( 3 busy ) task_start end
                    10 random 0 == if task_group_current task_group_cancel end
                    5 random nap
                end
                1 whole+!
            catch drop 1 failed+! end
            started @ ended @ != if "one outlived its group" puts end
        end
        "groups" whole failed + say
        "both kinds" whole 50 > failed 50 > and say
        "more than 5000 tasks" started @ 5000 > say
        "blocks left" halloc_count blocks - say
    end
    # more at once than there are tries in except.sl
    task-group
        2000 for i in q( i | 3 nap i 1999 == if "the last one" puts end ) task_start end
    end
    try
        task-group
            2000 for i in q( i | i 1500 == if 3 nap 15 thr else 50 nap end ) task_start end
        end
    catch code end
end

word main
    sockets
    blocked-write
    in-a-scheduler
    on-a-loop
    freed
    in-generators
    many
    0
end
