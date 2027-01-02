# sockets while a timer's signal comes every 5 ms: nothing is broken off, and limits hold
import stdlib.sl
import net.sl
import process.sl
import threads.sl
import time.sl
import fmt.sl

[* | sig:int] -> [*]
word tick drop end
callback void tick(int sig)

[* | us:int] -> [*]
word ticks-every
    32 alloc let us it in
        it 0 ! it 8 + us ! it 16 + 0 ! it 24 + us !
        0 it 0 syscall.setitimer drop
        it 32 free
    end
end

[* | fd:any] -> [*]
word late 100 sleep_ms as Fd "hello" sock_send ignore drop end

[* | port:any] -> [*]
word late-connect 100 sleep_ms as int INADDR_LOOPBACK swap tcp_connect ignore drop end

const MUCH 2000000

[* | fd:any] -> [*]
word slow-read
    as Fd 60000 alloc 0 let fd:Fd b got in
        while got MUCH < do 2 sleep_ms fd b 60000 sock_recv ignore dup 0 <= if drop break end got+! end
        b 60000 free
        got "%d bytes came\n" printf
    end
end

[*, n:int | err:Err] -> [*]
word show let n err in n err "%d, error %d\n" printf end end

[*] -> [* | int]
word main
    SIGALRM tick.cb signal_handle ignore
    5000 ticks-every
    SOCK_STREAM socketpair ignore 64 alloc let a:Fd b:Fd buf in
        &late b thread_spawn ignore let t in
            a buf 5 5000 sock_recv_exact show
            t thread_join drop t thread_free
        end
        a 5000 sock_set_timeout ignore
        &late b thread_spawn ignore let t in
            a buf 64 sock_recv show
            t thread_join drop t thread_free
        end
        a 50 sock_set_timeout ignore
        monotonic_ns a buf 64 sock_recv show
        a buf 5 50 sock_recv_exact show
        a 1 50 sock_wait show
        monotonic_ns swap - 1000000 / dup 150 >= swap 3000 < and if "in time\n" else "too early or too late\n" end write_buf
        a 5000 sock_set_timeout ignore
        MUCH alloc let much in
            &slow-read b thread_spawn ignore let t in
                a much MUCH sock_send_all "sent, error %d\n" printf
                t thread_join drop t thread_free
            end
            much MUCH free
        end
        a close ignore b close ignore buf 64 free
    end
    INADDR_LOOPBACK 0 4 tcp_listen ignore let l:Fd in
        l 5000 sock_set_timeout ignore
        &late-connect l sock_local_port ignore thread_spawn ignore let t in
            l tcp_accept "a connection, error %d\n" printf close ignore
            t thread_join drop t thread_free
        end
        l 50 sock_set_timeout ignore
        l tcp_accept show
        l close ignore
    end
    0 ticks-every
    0
end
