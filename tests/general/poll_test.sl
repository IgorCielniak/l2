# poll.sl: an epoll set with an eventfd and a timerfd (armed only once the
# eventfd's event is read, so the events come in one order), poll_event,
# wait_fd.
import stdlib.sl
import arr.sl
import poll.sl
word main
    poller_new with ep in
        ep @ 0 >= puti
        timerfd_new 0 eventfd_new 0 0
        with t e buf n in
            ep @ t @ EPOLLIN 111 poller_add puti ep @ e @ EPOLLIN 222 poller_add puti cr
            POLL_EVENT_SIZE 8 * alloc buf swap !
            ep @ buf @ 8 0 poller_wait puti cr
            e @ 5 eventfd_signal puti e @ 2 eventfd_signal puti
            ep @ buf @ 8 -1 poller_wait dup puti n swap ! cr
            n @ upto buf @ swap poll_event puti 32 putc puti cr end
            e @ eventfd_read puti e @ eventfd_read puti cr
            t @ 1000000 0 timerfd_set puti
            ep @ buf @ 8 5000 poller_wait n swap !
            n @ upto buf @ swap poll_event puti 32 putc puti cr end
            t @ timerfd_read puti cr
            ep @ e @ poller_remove puti ep @ e @ poller_remove puti cr
            e @ 1 eventfd_signal drop
            e @ POLLIN 0 wait_fd puti t @ POLLIN 0 wait_fd puti 99 POLLIN 0 wait_fd puti cr
            buf @ POLL_EVENT_SIZE 8 * free
            t @ close drop e @ close drop
        end
        ep @ close drop
    end
    0
end
