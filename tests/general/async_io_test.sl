import stdlib.sl
import async.sl
import lang/gvars.sl

# The async words no other test uses: current_task (the running task),
# await_readable / await_writable (waiting for a descriptor while other
# tasks run) and async_write_all (writes everything, waiting while the pipe
# is full). The writer sends more than a pipe holds; the reader drains it.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global pipe_fds
global received

const TOTAL 200000

word read_end pipe_fds @ @ 4294967295 band end
word write_end pipe_fds @ 4 + @ 4294967295 band end

word reader
    current_task task_status puti cr          # 1: running
    4096 alloc
    begin
        read_end await_readable
        dup read_end swap 4096 async_read either
        dup 0 <= if drop 4096 free ret end
        received+!
    again
end

word writer
    write_end await_writable
    TOTAL alloc
    dup TOTAL 120 memset_bytes
    write_end over TOTAL async_write_all as int puti cr
    TOTAL free
    write_end close ignore
end

word main
    16 alloc pipe_fds!
    pipe_fds @ syscall.pipe drop
    read_end set_nonblocking ignore
    write_end set_nonblocking ignore
    4 sched_new
    &reader sched_spawn
    &writer sched_spawn
    sched_run
    sched_free
    received @ puti cr
    read_end close ignore
    pipe_fds @ 16 free
    0
end
