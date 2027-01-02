# a wait with a time limit ends in time although signals come more often than that
import stdlib.sl
import poll.sl
import process.sl
import time.sl

[* | sig:int] -> [*]
word tick drop end
callback void tick(int sig)

[*, name:str | since:int] -> [*]
word in-time
    monotonic_ns swap - 1000000 / let ms in
        write_buf ms 50 >= ms 2000 < and if ": in time\n" else ": too early or too late\n" end write_buf
    end
end

[* | us:int] -> [*]
word ticks-every
    32 alloc let us it in
        it us 1000000 / ! it 8 + us ! it 16 + us 1000000 / ! it 24 + us !
        0 it 0 syscall.setitimer drop
        it 32 free
    end
end

[*] -> [* | int]
word main
    SIGALRM tick.cb signal_handle ignore
    poller_new ignore timerfd_new ignore 4096 alloc let ep:Fd fd:Fd buf in
        ep fd EPOLLIN 7 poller_add ignore
        10000 ticks-every
        "poller_wait" monotonic_ns ep buf 4 50 poller_wait ignore puti cr in-time
        "wait_fd" monotonic_ns fd POLLIN 50 wait_fd ignore puti cr in-time
        # one that has something to tell tells it
        fd 60000000 0 timerfd_set ignore
        "poller_wait, a timer" monotonic_ns ep buf 4 -1 poller_wait ignore puti cr in-time
        fd POLLIN 1000 wait_fd ignore puti cr
        fd POLLIN 0 wait_fd ignore puti cr
        0 ticks-every
        fd close ignore ep close ignore buf 4096 free
    end
    0
end
