# async.sl's words no other test calls: task_push_arg (arguments in
# order) and a hand-made argument through task_data_sp and
# task_set_data_sp; task_set_ret_sp (0: the task has not run);
# task_set_status (a task marked done never runs, and sched_add takes its
# slot); sched_add, sched_max_tasks (doubled when full) and sched_task@;
# sched_current_idx, sched_set_current_idx (current_task follows it),
# sched_main_sp and sched_main_ret seen from a running task; await_fd
# for reading and for writing on a pipe while another task runs; and
# async_accept on a non-blocking loopback listener (the accepted socket
# non-blocking too; a descriptor that is not open refused).
import stdlib.sl
import linux.sl
import net.sl
import async.sl
import gvars.sl

global pipe_r
global pipe_w
global listener

#adder [*, a | b] -> [*]
# Prints its two arguments and their difference.
word adder
    with a b in a @ puti 32 putc b @ puti 32 putc a @ b @ - puti cr end
end

#never [*] -> [*]
# Must not run.
word never "never ran: wrong" puts end

#where [*] -> [*]
# Prints the index the scheduler runs this task at, whether current_task
# is that slot's task, and whether the scheduler's saved stack pointers
# are set.
word where
    sched_current
    with s in
        s @ sched_current_idx puti 32 putc
        current_task s @ s @ sched_current_idx sched_task@ == puti 32 putc
        s @ sched_main_sp 0 != puti 32 putc
        s @ sched_main_ret 0 != puti cr
    end
end

word tasks
    2 sched_new
    with s in
        s @ sched_max_tasks puti 32 putc s @ sched_task_count puti cr
        &adder task_new
        with t in
            t @ task_status TASK_READY == puti 32 putc
            t @ task_ret_sp puti 32 putc
            t @ task_data_sp
            t @ 50 task_push_arg t @ 8 task_push_arg
            t @ task_data_sp - puti cr
            # set and read back the native stack pointer; 0 again before it runs
            t @ 4096 task_set_ret_sp t @ task_ret_sp puti 32 putc
            t @ 0 task_set_ret_sp t @ task_ret_sp puti cr
            s @ t @ sched_add drop
            s @ 0 sched_task@ t @ == puti cr
        end
        # an argument pushed by hand: the cell under the data stack pointer
        &adder task_new
        with t in
            t @ 7 task_push_arg
            t @ task_data_sp 8 - dup 3 !
            t @ swap task_set_data_sp
            s @ t @ sched_add drop
        end
        s @ &where sched_spawn drop
        s @ sched_max_tasks puti 32 putc s @ sched_task_count puti cr
        s @ sched_run drop
        # every task done; their slots stay counted
        s @ 0 sched_task@ task_status TASK_DONE == puti 32 putc
        s @ 0 sched_task@ task_ret_sp 0 == puti 32 putc
        s @ sched_task_count puti cr
        # current_task follows the index (the scheduler is still the one run last)
        s @ 1 sched_set_current_idx
        s @ sched_current_idx puti 32 putc
        current_task s @ 1 sched_task@ == puti cr
        s @ sched_free
    end
    # a task marked done before it runs: skipped, and its slot taken
    2 sched_new
    with s in
        s @ &never sched_spawn drop
        s @ 0 sched_task@ TASK_DONE task_set_status
        s @ 0 sched_task@ task_status puti 32 putc
        s @ sched_run drop
        s @ &where sched_spawn drop
        s @ sched_task_count puti cr
        s @ sched_run drop
        s @ sched_free
    end
end

#reader [*] -> [*]
# Waits for the pipe to be readable, then reads it.
word reader
    "reader waits" puts
    pipe_r @ POLLIN await_fd
    current_task task_status TASK_RUNNING == puti 32 putc
    16 alloc
    with buf in
        pipe_r @ buf @ 16 syscall.read buf @ swap write_buf cr
        buf @ 16 free
    end
end

#writer [*] -> [*]
# Waits for the pipe to be writable, then writes to it.
word writer
    "writer waits" puts
    pipe_w @ POLLOUT await_fd
    "writer writes" puts
    pipe_w @ "data" syscall.write drop
end

word waiting
    16 alloc
    with fds in
        fds @ syscall.pipe drop
        pipe_r fds @ u32@ ! pipe_w fds @ 4 + u32@ !
        4 sched_new
        dup &reader sched_spawn drop
        dup &writer sched_spawn drop
        sched_run sched_free
        pipe_r @ syscall.close drop pipe_w @ syscall.close drop
        fds @ 16 free
    end
end

#server [*] -> [*]
# Accepts one connection (waiting while there is none), checks that the
# new socket is non-blocking, and reads from it.
word server
    "server waits" puts
    listener @ async_accept
    with c in
        c @ 0 >= puti 32 putc
        c @ F_GETFL 0 syscall.fcntl O_NONBLOCK band 0 != puti cr
        16 alloc
        with buf in
            c @ buf @ 16 async_read buf @ swap write_buf cr
            buf @ 16 free
        end
        c @ sock_close
    end
end

#client [*] -> [*]
# Connects to the listener and sends a line.
word client
    "client connects" puts
    INADDR_LOOPBACK listener @ sock_local_port tcp_connect
    with c in
        c @ "hello" sock_send drop
        c @ sock_close
    end
end

word accepting
    INADDR_LOOPBACK 0 4 tcp_listen
    with l in
        l @ set_nonblocking drop
        listener l @ !
        4 sched_new
        dup &server sched_spawn drop
        dup &client sched_spawn drop
        sched_run sched_free
        l @ sock_close
    end
    # not an open descriptor: EBADF
    -1 async_accept puti cr
end

word main tasks waiting accepting 0 end
