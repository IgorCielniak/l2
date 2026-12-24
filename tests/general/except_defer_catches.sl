# A throw keeps its error while the defers of the scopes it leaves run: a
# defer that catches an error of its own, or lets other code run that
# throws (a generator's or a task's defer that yields), does not change it.
# A defer that throws sends its own error to the same try instead.
import stdlib.sl
import except.sl
import gen.sl
import async.sl

#catches [*] -> [*]
word catches
    defer try 1 throw catch drop end end
    2 throw
end

#throws [*] -> [*]
word throws
    defer 8 throw end
    2 throw
end

#yielding [*] -> [*]
word yielding
    defer 50 gen_yield end
    1 gen_yield
    3 throw
end

#leaving [* | n] -> [*]
word leaving
    let n in
        defer yield end
        yield
        n throw
    end
end

#task [* | n] -> [*]
word task
    let n in try n leaving catch puti cr end end
end

word main
    try catches catch puti cr end
    try try catches finally "finally" puts end catch puti cr end
    # (more than there are records for tries)
    300 for
        try try throws catch 8 == not if "wrong" puts end end catch "outer " write_buf puti cr end
    end
    exc_depth puti cr
    try try throws catch "inner " write_buf puti cr end catch "outer " write_buf puti cr end
    &yielding gen_new
    try
        begin
            dup gen_next not if drop break end
            puti cr
            try 9 throw catch drop end
        again
    catch "caught " write_buf puti cr end
    gen_free
    4 sched_new &task 21 sched_spawn_arg &task 22 sched_spawn_arg sched_run sched_free
    0
end
