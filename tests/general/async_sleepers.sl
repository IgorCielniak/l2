# async_sleep_ms's tasks: many of them, also with no descriptor left, and cancelled, freed
# or made ready before they are due.
import stdlib.sl
import core/linux.sl
import lang/quot.sl
import time.sl
import async.sl
import taskgroup.sl
import process.sl

global seed
global woke
global early
global ends
[* | n:int] -> [* | r:int]
word rnd seed @ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr 0x7fffffff band swap % end
wrapping

# Sleeps so long; counted, and whether it was for less.
[* | ms:int] -> [*]
word sleeps
    monotonic_ns let ms from in
        ms async_sleep_ms
        monotonic_ns from - ms 1000000 * < if early 1 +! end
        woke 1 +!
    end
end

[*] -> [*]
word told
    woke @ puti " woke, " write_str early @ puti " of them early" puts
    0 woke! 0 early!
end
[* | s:str] -> [*]
word write_str 1 as Fd -rot write_all ignore end

# No descriptor can be made.
[*] -> [*]
word none-left
    16 halloc let lim in
        lim 64 ! lim 8 + 64 !
        7 lim syscall.setrlimit puti cr
        64 sched_new 3000 for &sleeps 40 rnd 1 + sched_spawn_arg end sched_run sched_free
        told
        lim hfree
    end
end

# Some that sleep for an hour, cancelled one by one or with their group while others wake.
[*] -> [*]
word cancelled
    task-group
        300 for
            30 rnd 1 + let ms in q( ms | ms sleeps ) task_start end
            q( defer ends 1 +! end 3600000 1000 rnd + async_sleep_ms woke 1000000 +! ) task_call let c in
                2 rnd if 10 rnd let ms in q( c ms | ms async_sleep_ms c task_cancel ) task_start end end
            end
        end
        300 async_sleep_ms
        task_group_current task_group_cancel
    end
    ends @ puti " ended, " write_str told
end

# One made ready by another, one freed while it sleeps, one marked as finished whose slot
# another gets.
[*] -> [*]
word woken 3600000 async_sleep_ms "woken by another" puts 5 sleeps end
[*] -> [*]
word freed defer "freed" puts end 3600000 async_sleep_ms "no" puts end
[*] -> [*]
word marked 3600000 async_sleep_ms "no" puts end
[*] -> [*]
word changer
    20 async_sleep_ms
    sched_current let s in
        s 0 sched_task TASK_READY task_set_status
        s 1 sched_task task_free
        s 2 sched_task TASK_DONE task_set_status
        3 for s &sleeps 10 sched_spawn_arg drop end
    end
    10 async_sleep_ms
end
[*] -> [*]
word changed
    4 sched_new &woken sched_spawn &freed sched_spawn &marked sched_spawn &changer sched_spawn
    sched_run sched_free
    told
end

# Beside tasks that wait for descriptors, few and many.
[* | pipes:int] -> [*]
word beside
    let pipes in
        task-group
            pipes for
                8 halloc let p in
                    p 0 syscall.pipe2 drop
                    p u32@ as Fd p 4 + u32@ as Fd p hfree let r w in
                        q( r | defer r close ignore end r await_readable ends 1 +! ) task_start
                        q( w | defer w close ignore end 30 rnd async_sleep_ms w "x" write_all ignore 5 sleeps ) task_start
                    end
                end
            end
        end
        ends @ puti " read, " write_str 0 ends! told
    end
end

[*] -> [*]
word by-epoll async_epoll 30 beside end

# poll() takes fewer descriptors than wait: each is asked alone, and none of it is a busy wait.
[*] -> [*]
word few-polled
    16 halloc 32 halloc let lim ps in
        4 for i in ps i 8 * + 0 syscall.pipe2 drop end
        lim 1 ! lim 8 + 64 !
        7 lim syscall.setrlimit puti cr
        2 clock_read drop let cpu in
            task-group
                4 for i in
                    ps i 8 * + dup u32@ as Fd swap 4 + u32@ as Fd let r w in
                        q( r | r await_readable ends 1 +! ) task_start
                        q( w | 300 async_sleep_ms w "x" write_all ignore ) task_start
                    end
                end
                q( 5 sleeps ) task_start
            end
            2 clock_read 100000000 < swap cpu == and puti cr
        end
        ends @ puti " read, " write_str 0 ends! told
        lim hfree ps hfree
    end
end

word main
    7 seed!
    cancelled
    changed
    0 ends! 3 beside 60 beside
    2 sched_new &by-epoll sched_spawn sched_run sched_free
    none-left
    fork if "no fork" die end let pid in
        pid 0 == if few-polled 0 exit end
        pid wait_code puti cr
    end
    0
end
