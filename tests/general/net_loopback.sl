import stdlib.sl
import net.sl

# Byte order helpers, then a TCP round trip over the loopback interface:
# the program listens, connects to itself and sends bytes both ways.

#try_listen [* | port] -> [*, port | fd]
# Listens on the first free port from `port` on (up to 50 tries).
word try_listen
    50 for
        dup INADDR_LOOPBACK swap 4 tcp_listen
        dup 0 >= if rdrop ret end
        drop 1 +
    end
    -1
end

word main
    4660 htons puti cr                  # 0x1234 -> 0x3412
    16909060 htonl puti cr              # 0x01020304 -> 0x04030201
    127 0 0 1 ipv4 INADDR_LOOPBACK == puti cr
    16 alloc
    dup INADDR_LOOPBACK 8080 sockaddr_in!
    dup @ puti cr                       # family 2, port 0x1f90 big-endian, 127.0.0.1
    16 free

    syscall.getpid 20000 % 30000 + try_listen
    dup 0 < if "listen failed" puts 1 exit end
    with port server in
        INADDR_LOOPBACK port @ tcp_connect
        dup 0 < if "connect failed" puts 1 exit end
        server @ tcp_accept
        dup 0 < if "accept failed" puts 1 exit end
        with client conn in
            client @ "ping" write_all puti cr
            16 alloc
            with buf in
                conn @ buf @ 16 syscall.read
                buf @ swap write_buf cr
                conn @ "pong" write_all drop
                client @ buf @ 16 syscall.read
                buf @ swap write_buf cr
                buf @ 16 free
            end
            # writing to a peer that closed: -EPIPE, not SIGPIPE
            conn @ sock_close
            client @ "x" sock_send drop
            client @ "x" sock_send puti cr
            client @ sock_close
        end
        server @ sock_close
    end
    0
end
