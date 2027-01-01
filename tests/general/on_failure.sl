# defer on-failure: run by a throw, ?fail and an error ?ret hands on,
# not at a scope's normal ways out; in one order with the other defers.
import stdlib.sl
import errno.sl
import except.sl
import lang/on_failure.sl
import gen.sl
import async.sl

word say write_buf " " write_buf end

[* | n:int] -> [* | err:Err]
word ways
    defer "word" say on-failure "word-failed" say end
    let n in
        defer on-failure "1st" say end
        defer "always" say end
        n 9 == if defer on-failure "in-if" say end end
        defer on-failure "2nd" say end
        n 1 == if ENOENT fail-ret end
        n 2 == if EIO throw end
        n 3 == if -7 as Err ?fail "seven" end
        n 4 == if -1 as Err ret end
        n 5 == if 0 as Err ?ret end
        n 6 == if try 1 throw catch drop end end
        n 7 == if 0 as Err ?fail "no" end
        n 9 == if 9 throw end
        0
    end
end

# Each run of a loop's body is a scope: only the one that is left fails.
[* | n:int] -> [* | err:Err]
word loops
    let n in
        4 for i in
            defer on-failure "undo" say i puti " " say end
            i 0 == if continue end
            i n == if 1 2 EPERM neg as Err ?ret 2drop end
            i 2 == n 7 == and if break end
        end
        n 8 == if 8 throw end
        0
    end
end

# Three scopes left at once: each one's.
[* | how:int] -> [*, n:int | err:Err]
word deep
    defer on-failure "a" say end
    let how in
        defer on-failure "b" say end
        1 for i in
            defer on-failure "c" say end
            how if "x" -3 as Err ?ret 2drop else 3 throw end
        end
    end
    7 0
end

# An inline word's scopes are its own.
inline word half
    let n in
        defer on-failure "odd" say end
        n 2 % if -22 fail-ret end
        n 2 /
    end
end

word inner
    defer on-failure "inner" say end
    try 4 throw catch "caught" say drop end
    try defer on-failure "outer-scope" say end 5 throw finally "finally" say end
end

# A scope that ends well in a defer run by a throw does not fail.
word fine defer on-failure "wrong" say end "fine" say end
word failing defer on-failure fine end 6 throw end
# A defer that throws: those left still run.
word twice
    defer on-failure "last" say end
    defer 11 throw end
    10 throw
end

word numbers
    defer on-failure "stopped" say end
    1 gen_yield 2 gen_yield
end

[* | n:int] -> [*]
word job
    let n in
        defer on-failure "job" say n puti " " say end
        yield
        n 1 == if 12 throw end
    end
end
[* | n:int] -> [*]
word guarded let n in try n job catch drop end end end

[* | res:any] -> [*]
word show as int puti cr end

word main
    10 for n in try n ways catch "err" say err_code end show end
    1 loops show 7 loops show
    try 8 loops catch end show
    1 deep show puti cr try 0 deep ignore catch end show
    8 half show 7 half show
    try inner catch show end
    try failing catch show end
    try twice catch show end
    # (a generator run to its end, one freed before)
    &numbers gen_new dup gen_next 2drop dup gen_next 2drop dup gen_next 2drop "done" say gen_free cr
    &numbers gen_new dup gen_next 2drop gen_free cr
    4 sched_new &guarded 0 sched_spawn_arg &guarded 1 sched_spawn_arg sched_run sched_free cr
    0
end
