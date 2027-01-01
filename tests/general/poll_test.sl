# poll.sl: an epoll set with an eventfd and a timerfd (armed only once the
# eventfd's event is read, so the events come in one order), poll_event,
# wait_fd.
import stdlib.sl
import arr.sl
import poll.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end
word main
    poller_new ignore let ep in
        ep 0 > puti
        timerfd_new either 0 eventfd_new either 0 0
        let t e buf_ n in
            ep t EPOLLIN 111 poller_add as int puti ep e EPOLLIN 222 poller_add as int puti cr
            POLL_EVENT_SIZE 8 * alloc buf_!
            ep buf_ 8 0 poller_wait either puti cr
            e 5 eventfd_signal as int puti e 2 eventfd_signal as int puti
            ep buf_ 8 -1 poller_wait either dup puti n! cr
            n for j in j buf_ swap poll_event puti 32 putc puti cr end
            e eventfd_read either puti e eventfd_read either puti cr
            t 1000000 0 timerfd_set as int puti
            ep buf_ 8 5000 poller_wait ignore n!
            n for j in j buf_ swap poll_event puti 32 putc puti cr end
            t timerfd_read either puti cr
            ep e poller_remove as int puti ep e poller_remove as int puti cr
            e 1 eventfd_signal ignore
            e POLLIN 0 wait_fd either puti t POLLIN 0 wait_fd either puti 99 POLLIN 0 wait_fd either puti cr
            buf_ POLL_EVENT_SIZE 8 * free
            t close ignore e close ignore
        end
        ep close ignore
    end
    0
end
