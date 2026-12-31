# poll - waiting on many descriptors (epoll), timers and event counters
#
#   poller_new                                  # ep (or a negative errno)
#   dup sock EPOLLIN sock poller_add drop       # watch sock, data = sock
#   dup evbuf 16 1000 poller_wait               # n events, 1 s at most
#   for i in evbuf i poll_event ... end         # events data
#
# A poller is an epoll descriptor: close it with close.  Each watched
# descriptor carries a cell of data, given back with its events.  An event
# buffer holds POLL_EVENT_SIZE bytes per event.
#
# timerfd_new and eventfd_new make descriptors a poller can watch: a timer
# that becomes readable when it expires, and a counter that becomes
# readable when it is not 0.  Errors are negative errnos.

import stdlib.sl
import core/linux.sl

const POLL_EVENT_SIZE 12
const TFD_NONBLOCK 2048
const TFD_CLOEXEC 524288
const EFD_SEMAPHORE 1
const EFD_NONBLOCK 2048
const EFD_CLOEXEC 524288

# A new poller (close-on-exec), or a negative errno.
[*] -> [* | ep:Fd]
word poller_new EPOLL_CLOEXEC syscall.epoll_create1 end
must-use

[*, ep:Fd, op:int, fd:Fd, events:int | data:any] -> [* | res:int]
word __poller_ctl
    let ep op fd ev data in
        16 alloc
        dup ev u32! dup 4 + data !
        ep op fd 3 pick syscall.epoll_ctl
        swap 16 free
    end
end

# Watches fd for events (EPOLLIN, EPOLLOUT, ... from linux.sl, or'd;
# EPOLLERR and EPOLLHUP always count), with a cell of data given back with
# them: 0 or a negative errno.
[*, ep:Fd, fd:Fd, events:int | data:any] -> [* | res:int]
word poller_add
    let ep fd ev data in ep EPOLL_CTL_ADD fd ev data __poller_ctl end
end
must-use

# Changes the events and data of a watched fd.
[*, ep:Fd, fd:Fd, events:int | data:any] -> [* | res:int]
word poller_mod
    let ep fd ev data in ep EPOLL_CTL_MOD fd ev data __poller_ctl end
end

# Stops watching fd.
[*, ep:Fd | fd:Fd] -> [* | res:int]
word poller_remove
    let ep fd in ep EPOLL_CTL_DEL fd 0 0 __poller_ctl end
end

# Waits until a watched descriptor has events, or timeout_ms passes (-1:
# no limit, 0: do not wait): how many events were written to buf (max of
# them at most; read them with poll_event), 0 when the time ran out, or a
# negative errno.  A wait a signal breaks off is begun again.
[*, ep:Fd, buf:ptr, max:int | timeout_ms:int] -> [* | n:int]
word poller_wait
    let ep buf max ms in
        begin
            ep buf max ms syscall.epoll_wait
            dup -4 != if ret end
            drop
        again
    end
end

# Event i of the buffer poller_wait filled: its events and its data.
[*, buf:ptr | i:int] -> [*, events:int | data:any]
word poll_event
    POLL_EVENT_SIZE * + dup u32@ swap 4 + @
end

# Waits until fd has one of the events (POLLIN, POLLOUT from linux.sl) or
# timeout_ms passes (-1: no limit): the events it has (POLLERR, POLLHUP
# or POLLNVAL, 32, too), 0 when the time ran out, or a negative errno.
[*, fd:Fd, events:int | timeout_ms:int] -> [* | revents:int]
word wait_fd
    0 let fd ev ms pfd in
        # (the struct pollfd, 8 bytes, in a local)
        &pfd fd u32! &pfd 4 + ev u16! &pfd 6 + 0 u16!
        begin
            &pfd 1 ms syscall.poll
            dup -4 != if break end
            drop
        again
        dup 0 > if drop &pfd 6 + u16@ end
    end
end

# A timer on the monotonic clock (nonblocking, close-on-exec), stopped; a
# poller can watch it for EPOLLIN.
[*] -> [* | fd:Fd]
word timerfd_new
    CLOCK_MONOTONIC TFD_NONBLOCK TFD_CLOEXEC bor syscall.timerfd_create
end
must-use

# Starts the timer: it expires first_ns from now and then every
# interval_ns (0: once); a first_ns of 0 stops it.
[*, fd:Fd, first_ns:int | interval_ns:int] -> [* | res:int]
word timerfd_set
    let fd first every in
        32 alloc
        dup every 1000000000 / ! dup 8 + every 1000000000 % !
        dup 16 + first 1000000000 / ! dup 24 + first 1000000000 % !
        fd 0 2 pick 0 syscall.timerfd_settime
        swap 32 free
    end
end

# How many times the timer expired since the last read (0 when none, as
# the timer is nonblocking), or a negative errno.
[* | fd:Fd] -> [* | n:int]
word timerfd_read
    0 let fd buf in
        fd &buf 8 syscall.read
        dup 8 == if drop buf elif dup -11 == if drop 0 end
    end
end

# An event counter starting at initial (nonblocking, close-on-exec).
[* | initial:int] -> [* | fd:Fd]
word eventfd_new
    EFD_NONBLOCK EFD_CLOEXEC bor syscall.eventfd2
end
must-use

# Adds n to the counter: 0 or a negative errno.
[*, fd:Fd | n:int] -> [* | res:int]
word eventfd_signal
    let fd n in
        fd &n 8 syscall.write
        dup 8 == if drop 0 end
    end
end

# The counter's value, which it is reset to 0 by (0 when it was 0
# already), or a negative errno.
[* | fd:Fd] -> [* | n:int]
word eventfd_read timerfd_read end
