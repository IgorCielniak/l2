# taskgroup.sl: a group is left only when its tasks have ended; the error of
# a task or of the body cancels the others and is thrown at the end; results;
# time limits; cancelling from inside and outside; groups in groups.
import stdlib.sl
import taskgroup.sl

#say [*, addr:ptr, len:int | n:int] -> [*]
word say
    let a:str n in a write_buf " " write_buf n puti cr end
end

#nap [* | n] -> [*]
# n yields.
word nap for yield end end

#thr [* | n] -> [*]
word thr throw end

#code [* | err] -> [*]
word code dup err_code "caught" rot say err_free end

#job [* | n] -> [*]
# n yields between a start and an end, and a defer.
word job
    let n in
        "start" n say
        defer "defer" n say end
        n nap
        "end" n say
    end
end

#job-fails [* | n] -> [*]
word job-fails
    let n in
        defer "defer of the one that fails" n say end
        n nap
        n 100 + thr
    end
end

# ---- The end waits ----

word waits
    "-- waits" puts
    task-group
        q( 2 job ) task_start
        q( 1 job ) task_start
        "body" 0 say
    end
    "after" 0 say
    # an empty one, and one whose tasks start others
    task-group end
    task-group
        q( 1 nap q( 3 job ) task_start "started" 3 say ) task_start
    end
    "after" 1 say
end

#sum [*] -> [*, base, before, total | after]
# The body's values are the block's.
word sum
    1000
    task-group
        q( 3 nap 7 ) task_call
        q( 1 nap 8 ) task_call
        q( ) task_call
        let a b c in
            a task_done?
            a task_result b task_result + c task_result +
            a task_result +
            a task_done?
        end
    end
end

word results
    "-- results" puts
    sum
    let base before total after in
        "base" base say "before" before say "total" total say "after" after say
    end
    # two tasks and the body wait for one call
    task-group
        q( 4 nap 5 ) task_call
        let c in
            q( c | "one has" c @ task_result say ) task_start
            q( c | "two has" c @ task_result say ) task_start
            "body has" c task_result say
        end
    end
end

# ---- Errors ----

word one-fails
    "-- one fails" puts
    try
        task-group
            q( 9 job ) task_start
            q( 2 job-fails ) task_start
            q( 8 job ) task_start
            defer "the body's defer" 0 say end
            7 nap
            "not here" 0 say
        end
        "not here" 1 say
    catch code end
    # before the first wait, with the body over
    try task-group q( 9 job ) task_start q( 0 job-fails ) task_start end catch code end
    # one that threw a record
    try
        task-group q( 1 nap "a message" throw_msg ) task_start end
    catch dup err_msg puts err_free end
    # two: the first counts
    try
        task-group
            q( 2 job-fails ) task_start
            q( defer 7 thr end 9 nap ) task_start
        end
    catch code end
    try
        task-group
            q( 3 nap "one" throw_msg ) task_start
            q( defer "another" throw_msg end 9 nap ) task_start
        end
    catch dup err_msg puts err_free end
end

word body-fails
    "-- the body fails" puts
    try task-group q( 5 job ) task_start 1 nap 55 thr end catch code end
    try task-group q( 5 job ) task_start 56 thr end catch code end
    # its own catch takes its own errors, not the cancelling
    try
        task-group
            q( 2 job-fails ) task_start
            try 57 thr catch code end
            try 9 nap catch "not here" rot say end
        end
    catch code end
end

#stubborn [*] -> [*]
# Catches every error, for ever.
word stubborn
    begin
        try yield 1 thr catch drop end
        try yield finally "stubborn's finally" 0 say end
    again
end

word cancel-is-no-error
    "-- a catch part does not stop it" puts
    try task-group q( stubborn ) task_start q( 1 job-fails ) task_start end catch code end
end

# ---- Cancelling ----

word cancelling
    "-- cancelling" puts
    # from the body that then ends: the code goes on
    task-group
        q( 9 job ) task_start
        2 nap
        task_group_current task_group_cancel
        "still here" 0 say
    end
    "quiet" 0 say
    # the body that waits after it was cut off
    try
        task-group
            task_group_current task_group_cancel
            "still here" 1 say
            yield
            "not here" 1 say
        end
    catch code end
    # by a task, itself too; the body has ended
    task-group
        q( 9 job ) task_start
        q( 1 nap task_group_current task_group_cancel "goes on" 0 say yield "not here" 2 say ) task_start
    end
    # by a task, the body waits
    try
        task-group
            q( 1 nap task_group_current task_group_cancel ) task_start
            9 nap
        end
    catch code end
    # one that has not run yet runs to its first wait
    task-group
        q( 6 job ) task_start
        task_group_current task_group_cancel
        # (and so does one that comes too late)
        q( 7 job ) task_start
    end
    # one that never waits ends by itself
    task-group
        q( 0 100000 for i in i + end "computed" rot say ) task_start
        task_group_current task_group_cancel
    end
    # one call alone
    task-group
        q( 9 job ) task_call
        q( 3 nap 33 ) task_call
        let a b in
            2 nap
            a task_cancel
            try a task_result "not here" rot say catch code end
            b task_result "b" rot say
            a task_cancel b task_cancel
        end
    end
end

#first [*] -> [* | n]
# The first of two answers.
word first
    0
    let winner in
        task-group
            task_group_current
            let g in
                q( 9 nap 9 ) task_call
                q( 2 nap 2 ) task_call
                begin
                    dup task_done? if dup task_result winner! break end
                    over task_done? if over task_result winner! break end
                    yield
                again
                2drop
                g task_group_cancel
            end
        end
        winner
    end
end

# ---- Groups in groups ----

#inner-group [* | n] -> [*]
word inner-group
    let n in
        defer "left the word" n say end
        task-group
            q( n | n @ 10 * job ) task_start
            q( n | n @ 10 * 1 + job ) task_start
            n 5 == if 9 nap end
        end
        "not here" n say
    end
end

word nested
    "-- nested" puts
    # the opener waits at the inner end, or in the inner body
    try
        task-group
            q( 4 inner-group ) task_start
            q( 5 inner-group ) task_start
            q( 2 job-fails ) task_start
        end
    catch code end
    # the inner error caught between them: the outer group goes on
    task-group
        q( 2 job ) task_start
        try task-group q( 1 job-fails ) task_start end catch code end
        "goes on" 1 say
    end
    # the outer one cancelled while the body is in the inner one
    try
        task-group
            q( 2 job-fails ) task_start
            try
                try
                    task-group q( 9 job ) task_start 9 nap end
                catch "not here" rot say end
            finally "between" 0 say
            end
        end
    catch code end
    # an outer handle: a task started in the outer group, the outer ended from
    # the inner one
    task-group
        task_group_current
        let g in
            q( g |
                task-group
                    g @ q( 9 job ) task_group_start
                    1 nap
                    g @ task_group_count "tasks" rot say
                end
                g @ task_group_cancel
            ) task_start
        end
    end
end

# ---- Cleaning up may wait ----

#goodbye [* | n] -> [*]
word goodbye
    let n in
        defer
            "says goodbye" n say
            2 nap
            task-group q( 1 nap "helper" 1 say ) task_start end
            "said" n say
        end
        9 nap
    end
end

#goodbye-limit [*] -> [*]
# A clean-up that waits too long ends at its own limit.
word goodbye-limit
    try 9 nap finally
        try 5 task-group-ms 60000 async_sleep_ms end catch err_msg puts end
    end
end

word cleaning
    "-- cleaning up" puts
    try task-group q( 1 goodbye ) task_start q( 1 job-fails ) task_start end catch code end
    try task-group q( goodbye-limit ) task_start q( 2 job-fails ) task_start end catch code end
    # a body that cleans up while an outer group is cancelled too
    try
        task-group
            q( 4 nap 77 thr ) task_start
            try
                task-group
                    q( 1 job-fails ) task_start
                    2 goodbye
                end
            catch code end
            9 nap
        end
    catch code end
end

# ---- Time limits ----

#limited [* | ms] -> [* | n]
word limited
    task-group-ms
        q( 1 async_sleep_ms 1 ) task_call task_result
    end
end

word limits
    "-- limits" puts
    60000 limited "in time" rot say
    try 5 task-group-ms q( defer "cut" 1 say end 60000 async_sleep_ms ) task_start end catch err_msg puts end
    try 5 task-group-ms defer "cut" 2 say end 60000 async_sleep_ms end catch err_msg puts end
    try 0 task-group-ms q( defer "cut" 3 say end yield ) task_start end catch err_msg puts end
    # the inner one's time is up, then the outer one's (300: a busy machine can take long for the 5)
    try
        300 task-group-ms
            try 5 task-group-ms q( 60000 async_sleep_ms ) task_start end catch "inner: " write_buf err_msg puts end
            60000 async_sleep_ms
        end
    catch "outer: " write_buf err_msg puts end
    try
        5 task-group-ms
            60000 task-group-ms q( 60000 async_sleep_ms ) task_start end
        end
    catch "outer: " write_buf err_msg puts end
end

# ---- Other ways out ----

#by-ret [* | n] -> [* | n]
word by-ret
    let n in
        task-group
            q( n | n @ job ) task_start
            n 1 == if 11 ret end
        end
        22
    end
end

word by-break
    3 for i in
        task-group
            q( i | i @ job ) task_start
            i 1 == if break end
        end
    end
end

word ways-out
    "-- ways out" puts
    1 by-ret "ret" rot say
    2 by-ret "ret" rot say
    by-break
    "break" 0 say
end

word main
    waits
    results
    one-fails
    body-fails
    cancel-is-no-error
    cancelling
    "-- first" puts
    first "first" rot say
    nested
    cleaning
    limits
    ways-out
    "tries open" exc_depth say
    "no scheduler left" sched_current 0 == say
    0
end
