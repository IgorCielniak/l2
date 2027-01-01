# async_uring.sl: a read that is given up just when its bytes have come.  What
# was sent is what the reader took and what is still in the socket, in each order
# of the two.  What this prints is the same where the kernel gives no ring.

import stdlib.sl
import time.sl
import core/linux.sl
import net.sl
import except.sl
import lang/quot.sl
import taskgroup.sl
import async_uring.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global got              # bytes the reader took
global sent             # bytes given to y (a writer may be given up first)

# Two connected non-blocking sockets.
[*] -> [*, a:Fd | b:Fd]
word pair 1 socketpair ignore dup set_nonblocking ignore over set_nonblocking ignore end

# n bytes at once, by no task's operation.
[*, fd:Fd | n:int] -> [*]
word send
    let fd n in fd "0123456789abcdef" drop n syscall.write sent+! end
end

[*, Fd | b:ptr] -> [*]
word read_some 32 async_read either dup 0 > if got+! else drop end end

# How many bytes are still in the socket.
[*, Fd | b:ptr] -> [* | n:int]
word left 32 syscall.read 0 max end

# Holds the thread up.
[* | ms:int] -> [*]
word busy_ms
    1000000 * monotonic_ns + let end_at in
        begin monotonic_ns end_at >= if break end again
    end
end

# Runs `body` [*, Fd, y:Fd | b:ptr] -> [*], which sends bytes to y and gives up
# reading x, 50 times.
[*, body:Quot, name:ptr | name_len:int] -> [*]
word given_up
    64 halloc 0
    let body name:str b wrong in
        50 for
            pair let x y in
                0 got! 0 sent!
                try x y b body qcall catch drop end
                got @ x b left + sent @ != if 1 wrong+! end
                x close ignore y close ignore
            end
        end
        b hfree
        wrong if "WRONG " else "ok    " end write_buf name puts
    end
end

word main
    # the bytes are there and seen, and another task that is told first gives up
    q( let x y b in
        pair let p r in
            task-group
                q( p b | p b 32 + 1 async_read ignore drop task_group_current task_group_cancel ) task_start
                q( r y | 3 for yield end r 1 send y 10 send -1 sent+! ) task_start
                x b read_some
            end
            p close ignore r close ignore
        end
    end ) "the read is done, the task has not run yet" given_up

    # the bytes come, and nobody has looked when it is given up
    q( let x y b in
        task-group
            q( y | 3 for yield end y 10 send task_group_current task_group_cancel ) task_start
            x b read_some
        end
    end ) "the read is done, nobody has seen it" given_up

    # given up first
    q( let x y b in
        task-group
            q( y | 3 for yield end task_group_current task_group_cancel y 10 send ) task_start
            x b read_some
        end
    end ) "given up, then the bytes come" given_up

    # the limit is over before the read begins
    q( let x y b in
        y 10 send
        1 task-group-ms 2 busy_ms x b read_some end
    end ) "the limit was over before the read" given_up
    q( let x y b in
        y 10 send
        0 task-group-ms x b read_some end
    end ) "no time at all" given_up

    # the limit is over while the bytes come
    q( let x y b in
        1 task-group-ms
            q( y | yield 2 busy_ms y 10 send ) task_start
            x b read_some
        end
    end ) "the limit ends as the bytes come" given_up
    0
end
