# poll.sl's poller_mod, which no other test calls: the data given back with
# a watched descriptor's events changed, its events changed (readable to
# writable on the two ends of a pipe, then to nothing it has), and a
# descriptor that is not watched (-2, ENOENT) or not open (-9, EBADF).
import stdlib.sl
import linux.sl
import poll.sl

#events [*, ep | buf] -> [*]
# Polls without waiting and prints how many events there were and the
# first one's events and data.
word events
    with ep buf in
        ep @ buf @ 4 0 poller_wait
        dup puti
        0 > if
            32 putc buf @ 0 poll_event swap puti 32 putc puti
        end
        cr
    end
end

word main
    poller_new 16 alloc POLL_EVENT_SIZE 4 * alloc
    with ep fds buf in
        fds @ syscall.pipe drop
        fds @ u32@ fds @ 4 + u32@
        with r w in
            ep @ r @ EPOLLIN 11 poller_add puti cr
            ep @ buf @ events
            w @ "x" syscall.write drop
            ep @ buf @ events
            # the same events, other data
            ep @ r @ EPOLLIN 22 poller_mod puti cr
            ep @ buf @ events
            # the read end is never writable: nothing
            ep @ r @ EPOLLOUT 33 poller_mod puti cr
            ep @ buf @ events
            # back to readable
            ep @ r @ EPOLLIN 44 poller_mod puti cr
            ep @ buf @ events
            # the write end: not watched yet, then watched for writing
            ep @ w @ EPOLLOUT 55 poller_mod puti cr
            ep @ r @ poller_remove puti cr
            ep @ w @ EPOLLOUT 55 poller_add drop
            ep @ buf @ events
            ep @ w @ EPOLLOUT 66 poller_mod drop
            ep @ buf @ events
            ep @ -1 EPOLLIN 0 poller_mod puti cr
            r @ syscall.close drop w @ syscall.close drop
        end
        ep @ syscall.close drop
        fds @ 16 free buf @ POLL_EVENT_SIZE 4 * free
    end
    0
end
