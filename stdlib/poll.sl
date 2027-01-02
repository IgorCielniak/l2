# poll - waiting on many descriptors (epoll), timers and event counters
#
#   poller_new ?ret                             # the poller
#   dup sock EPOLLIN sock poller_add ?ret       # watch sock, data = sock
#   dup evbuf 16 1000 poller_wait ?ret          # n events, 1 s at most
#   for i in evbuf i poll_event ... end         # events data
#
# A poller is an epoll descriptor: close it with close.  Each watched
# descriptor carries a cell of data, given back with its events.  An event
# buffer holds POLL_EVENT_SIZE bytes per event.
#
# timerfd_new and eventfd_new make descriptors a poller can watch: a timer
# that becomes readable when it expires, and a counter that becomes
# readable when it is not 0.

import stdlib.sl
import blk.sl
import core/linux.sl

const POLL_EVENT_SIZE 12
const TFD_NONBLOCK 2048
const TFD_CLOEXEC 524288
const EFD_SEMAPHORE 1
const EFD_NONBLOCK 2048
const EFD_CLOEXEC 524288

# A new poller (close-on-exec).
[*] -> [*, ep:Fd | err:Err]
word poller_new EPOLL_CLOEXEC syscall.epoll_create1 checked end

[*, ep:Fd, op:int, fd:Fd, events:int | data:any] -> [* | err:Err]
word __poller_ctl
    let ep op fd ev data in
        16 blk_alloc
        dup ev u32! dup 4 + data !
        ep op fd 3 pick syscall.epoll_ctl
        swap 16 blk_free
    end
end

# Watches fd for events (EPOLLIN, EPOLLOUT, ... from linux.sl, or'd;
# EPOLLERR and EPOLLHUP always count), with a cell of data given back with
# them.
[*, ep:Fd, fd:Fd, events:int | data:any] -> [* | err:Err]
word poller_add
    let ep fd ev data in ep EPOLL_CTL_ADD fd ev data __poller_ctl end
end

# Changes the events and data of a watched fd.
[*, ep:Fd, fd:Fd, events:int | data:any] -> [* | err:Err]
word poller_mod
    let ep fd ev data in ep EPOLL_CTL_MOD fd ev data __poller_ctl end
end

# Stops watching fd.
[*, ep:Fd | fd:Fd] -> [* | err:Err]
word poller_remove
    let ep fd in ep EPOLL_CTL_DEL fd 0 0 __poller_ctl end
end

# When a wait of ms milliseconds that begins now is over, on the monotonic clock in
# nanoseconds (0 for a wait that does not end by time, or that does not wait).
[* | ms:int] -> [* | end_ns:int]
word __wait_end dup 0 > if 1 clock_read swap 1000000000 * + swap 1000000 * + else drop 0 end end

# What is left of a wait of ms until end_ns, after a signal broke it off.
[*, ms:int | end_ns:int] -> [* | ms:int]
word __wait_left
    dup 0 == if drop ret end
    nip 1 clock_read swap 1000000000 * + - 999999 + 1000000 / 0 max
end

# Waits until a watched descriptor has events, or timeout_ms passes (-1:
# no limit, 0: do not wait): how many events were written to buf (max of
# them at most; read them with poll_event), 0 when the time ran out.  A wait
# a signal breaks off goes on for the rest of its time.
[*, ep:Fd, buf:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word poller_wait
    dup __wait_end let ep buf max ms until in
        begin
            ep buf max ms syscall.epoll_wait
            dup -4 != if checked ret end
            drop
            ms until __wait_left ms!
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
# or POLLNVAL, 32, too), 0 when the time ran out (a signal changes nothing about it).
[*, fd:Fd, events:int | timeout_ms:int] -> [*, revents:int | err:Err]
word wait_fd
    dup __wait_end 0 let fd ev ms until pfd in
        # (the struct pollfd, 8 bytes, in a local)
        &pfd fd u32! &pfd 4 + ev u16! &pfd 6 + 0 u16!
        begin
            &pfd 1 ms syscall.poll
            dup -4 != if break end
            drop
            ms until __wait_left ms!
        again
        checked ?ret
        if &pfd 6 + u16@ else 0 end 0
    end
end

# A timer on the monotonic clock (nonblocking, close-on-exec), stopped; a
# poller can watch it for EPOLLIN.
[*] -> [*, fd:Fd | err:Err]
word timerfd_new
    CLOCK_MONOTONIC TFD_NONBLOCK TFD_CLOEXEC bor syscall.timerfd_create checked
end

# Starts the timer: it expires first_ns from now and then every
# interval_ns (0: once); a first_ns of 0 stops it.
[*, fd:Fd, first_ns:int | interval_ns:int] -> [* | err:Err]
word timerfd_set
    let fd first every in
        32 blk_alloc
        dup every 1000000000 / ! dup 8 + every 1000000000 % !
        dup 16 + first 1000000000 / ! dup 24 + first 1000000000 % !
        fd 0 2 pick 0 syscall.timerfd_settime
        swap 32 blk_free
    end
end

# How many times the timer expired since the last read (0 when none, as
# the timer is nonblocking).
[* | fd:Fd] -> [*, n:int | err:Err]
word timerfd_read
    0 let fd buf in
        fd &buf 8 syscall.read
        dup 8 == if drop buf 0 ret end
        dup -11 == if drop 0 end
        0 swap as Err
    end
end

# An event counter starting at initial (nonblocking, close-on-exec).
[* | initial:int] -> [*, fd:Fd | err:Err]
word eventfd_new
    EFD_NONBLOCK EFD_CLOEXEC bor syscall.eventfd2 checked
end

# Adds n to the counter.
[*, fd:Fd | n:int] -> [* | err:Err]
word eventfd_signal
    let fd n in
        fd &n 8 syscall.write
        dup 8 == if drop 0 end
    end
end

# The counter's value, which it is reset to 0 by (0 when it was 0
# already).
[* | fd:Fd] -> [*, n:int | err:Err]
word eventfd_read timerfd_read end
