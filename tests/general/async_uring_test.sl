# async_uring.sl: tasks read, write and wait by the kernel's io_uring.  What this
# prints is the same where the kernel gives no ring.

import stdlib.sl
import core/linux.sl
import errno.sl
import str.sl
import hma.sl
import lang/quot.sl
import except.sl
import net.sl
import process.sl
import threads.sl
import evloop.sl
import signalfd.sl
import fs.sl
import taskgroup.sl
import async_uring.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global got              # bytes that arrived
global wrong            # those that were not the next ones
global done
global failed                   # the error of the long write

[*, ok:bool, name:ptr | name_len:int] -> [*]
word say 2 pick if "ok    " else "WRONG " end write_buf puts drop end

# Two connected non-blocking sockets.
[*] -> [*, a:Fd | b:Fd]
word pair 1 socketpair ignore dup set_nonblocking ignore over set_nonblocking ignore end

# Bytes of the stream: they count up.
[*, b:ptr | n:int] -> [*]
word take
    let b n in
        n for i in b i + u8@ got @ 251 % != if 1 wrong+! end 1 got+! end
    end
end

# n bytes that count up, a few at a time, and the end.
[*, fd:Fd | n:int] -> [*]
word send_stream
    64 halloc 0
    let fd n b at in
        defer b hfree end
        while at n < do
            n at - at 7 * 13 % 1 + min
            let k in
                k for i in b i + at i + 251 % u8! end
                fd b k async_write_all ignore
                k at+!
            end
            at 5 % 0 == if yield end
            at 97 % 0 == if 1 async_sleep_ms end
        end
        fd close ignore
    end
end

# A read that is given up again and again: no byte may be lost.
word test_time_limits
    pair 64 halloc
    let x y b in
        0 got! 0 wrong!
        task-group
            q( y | y 20000 send_stream ) task_start
            1
            while dup do
                drop 1
                try
                    1 task-group-ms
                        x b 64 async_read either dup 0 > if b over take end
                        nip
                    end
                catch drop drop 1 end
            end
            drop
        end
        x close ignore b hfree
    end
    got @ 20000 == wrong @ 0 == and "reads that were given up lost nothing" say
end

# More reads at once than the queue has places, answered in another order.
word test_many
    600 16 * halloc
    let fds in
        0 done!
        task-group
            600 for i in
                pair fds i 16 * + swap ! as int fds i 16 * + 8 + swap !
                q( fds i | 8 halloc let b in
                    fds i 16 * + @ as Fd b 8 async_read ignore 1 == b u8@ i 255 band == and if 1 done+! end
                    b hfree
                end ) task_start
            end
            q( fds | 8 halloc let b in
                600 for i in
                    b i 7 * 600 % 255 band u8!
                    fds i 7 * 600 % 16 * + 8 + @ as Fd b 1 async_write_all ignore
                end
                b hfree
            end ) task_start
        end
        done @ 600 == "600 reads at once" say
        1200 for i in fds i 8 * + @ as Fd close ignore end
        fds hfree
    end
end

# More than the socket takes at once, to a slow reader.
word test_large
    pair 1000000 halloc 40000 halloc
    let x y from to in
        1000000 for i in from i + i 251 % u8! end
        0 got! 0 wrong! 1 failed!
        task-group
            q( y from | y from 1000000 async_write_all failed! y close ignore ) task_start
            begin
                x to 40000 async_read either dup 0 <= if drop break end
                to swap take
                got @ 200000 < if 1 async_sleep_ms end
            again
        end
        failed @ 0 == got @ 1000000 == and wrong @ 0 == and "a million bytes, in parts" say
        x close ignore from hfree to hfree
    end
end

word test_pipe
    8 halloc
    let p in
        p O_NONBLOCK syscall.pipe2 drop
        p u32@ as Fd p 4 + u32@ as Fd 16 halloc
        let r w b in
            task-group
                q( r b | r b 16 async_read ignore 3 == b 3 "abc" streq and "a pipe" say
                         r b 16 async_read either 0 == "its end" say ) task_start
                q( w | yield w "abc" async_write_all ignore 2 async_sleep_ms w close ignore ) task_start
            end
            r close ignore b hfree
        end
        p hfree
    end
end

# A closed peer: the error, and the signal that write gives.
word test_broken
    pair
    let x y in
        x close ignore
        SIGPIPE signalfd_new ignore
        let signals in
            task-group y "abc" async_write_all EPIPE neg == "write to a closed peer" say end
            signals signalfd_read ignore SIGPIPE == "and its signal" say
            signals close ignore
        end
        SIGPIPE sig_unblock ignore
        y close ignore
    end
end

word test_close
    pair 16 halloc
    let x y b in
        task-group
            q( x b | x b 16 async_read either EBADF neg == "a read whose descriptor is closed" say ) task_start
            q( x y | 2 async_sleep_ms x close ignore yield yield yield
                     # (the file is really closed: the peer sees its end)
                     16 halloc let c in y c 16 async_read either 0 == "and the peer sees the end" say c hfree end ) task_start
        end
        # the number is a file's now
        "/dev/zero" O_RDONLY 0 open_file ignore
        let f in
            f x == "the same number" say
            task-group f b 16 async_read ignore 16 == b @ 0 == and "a file in the place of a socket" say end
            f close ignore
        end
        y close ignore b hfree
    end
end

word test_connect
    SOCKADDR_SIZE halloc
    let sa in
        INADDR_LOOPBACK 0 4 tcp_listen either dup set_nonblocking ignore
        let ls in
            sa "127.0.0.1" ls sock_local_port ignore sockaddr_ip! drop
            task-group
                q( ls | ls async_accept ignore let c in
                    c 0 > "accepted" say
                    8 halloc let b in c b 8 async_read ignore c b rot async_write_all ignore b hfree end
                    c close ignore
                end ) task_start
                AF_INET 1 sock_open either dup set_nonblocking ignore
                let c in
                    c sa sa sockaddr_len async_connect 0 == "connected" say
                    c "ping" async_write_all ignore
                    8 halloc let b in c b 8 async_read ignore b swap "ping" streq "answered" say b hfree end
                    c close ignore
                end
            end
            ls close ignore
            task-group
                AF_INET 1 sock_open either dup set_nonblocking ignore
                let c in c sa sa sockaddr_len async_connect ECONNREFUSED neg == "refused" say c close ignore end
            end
        end
        sa hfree
    end
end

# Tasks freed while the kernel has their reads: their buffers too.
word waits_for_ever
    let fd in
        64 halloc let b in
            defer b 64 'x' memset b hfree 1 done+! end
            fd b 64 async_read ignore drop
        end
    end
end

word short_task 3 async_sleep_ms end

word test_freed
    pair
    let x y in
        0 done!
        8 sched_new
        let sched in
            5 for sched &waits_for_ever x sched_spawn_arg drop end
            sched &short_task sched_spawn drop
            sched _async_set_sched_ptr
            # (until the short one is over)
            while sched 5 sched_task task_status TASK_DONE != do sched _sched_poll sched _sched_round end
            sched sched_free
        end
        done @ 5 == "tasks freed while they read" say
        y "abc" syscall.write drop
        8 halloc let b in x b 8 syscall.read 3 == "nothing reads for them any more" say b hfree end
        x close ignore y close ignore
    end
end

# A child goes on with its tasks, and so does the parent.
word test_fork
    pair 8 halloc
    let x y b in
        task-group
            q( x b | x b 8 async_read ignore done! ) task_start
            2 async_sleep_ms
            fork if "no fork" die end
            let pid in
                pid 0 == if
                    # (one of the two gets the byte: here its own socket's)
                    pair let u v in
                        task-group
                            q( u b | u b 8 async_read ignore drop ) task_start
                            v "c" async_write_all ignore
                        end
                    end
                    2 async_sleep_ms
                    b u8@ 'c' == if 7 else 1 end exit
                end
                pid wait_code 7 == "a child's tasks" say
            end
            y "pp" async_write_all ignore
        end
        done @ 2 == "the parent's" say
        x close ignore y close ignore b hfree
    end
end

word test_loop
    ev_new either 0 done!
    pair
    let loop x y in
        loop 3 3 q( drop 1 done+! ) ev_timer ignore
        let timer in
            8 sched_new
            let sched in
                sched
                &loop_reader x sched_spawn_arg
                &loop_writer y sched_spawn_arg
                loop swap ev_sched_run drop
                got @ 30 == "tasks on an event loop" say
                done @ 3 >= "and its timer meanwhile" say
                sched sched_free
            end
            timer ev_cancel
        end
        loop ev_free
        x close ignore
    end
end
word loop_writer let fd in 10 for 2 async_sleep_ms fd "abc" async_write_all ignore end fd close ignore end end
word loop_reader
    8 halloc let fd b in
        0 got!
        begin fd b 8 async_read either dup 0 <= if drop break end got+! again
        b hfree
    end
end

# Each thread has tasks of its own.
word thread_tasks
    let n in
        pair let x y in
            0 let sum in
                task-group
                    q( y n | n for i in y "12345678" async_write_all ignore yield end y close ignore ) task_start
                    64 halloc let b in
                        begin x b 64 async_read either dup 0 <= if drop break end sum+! again
                        b hfree
                    end
                end
                x close ignore
                sum
            end
        end
    end
end

word test_threads
    &thread_tasks 500 thread_spawn ignore &thread_tasks 700 thread_spawn ignore 300 thread_tasks
    let a b mine in
        mine 2400 == a thread_join 4000 == and b thread_join 5600 == and "three threads" say
        a thread_free b thread_free
    end
end

# The heap's last block is freed by a thread: the ring the main thread keeps
# stays its own.
word last_block hfree 0 end
word test_last_block
    2 for
        8 halloc
        let b in
            2 thread_tasks 16 == "the main thread's, and a thread empties the heap" say
            &last_block b thread_spawn ignore
            let t in t thread_join drop t thread_free end
        end
    end
end

word main
    raise_open_files drop
    test_time_limits
    test_many
    test_large
    test_pipe
    test_broken
    test_close
    test_connect
    test_freed
    test_fork
    test_loop
    test_threads
    test_last_block
    hshutdown
    0
end
