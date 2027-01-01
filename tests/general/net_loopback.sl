import stdlib.sl
import net.sl

# Byte order helpers, then a TCP round trip over the loopback interface:
# the program listens, connects to itself and sends bytes both ways.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

word main
    4660 htons puti cr                  # 0x1234 -> 0x3412
    16909060 htonl puti cr              # 0x01020304 -> 0x04030201
    127 0 0 1 ipv4 INADDR_LOOPBACK == puti cr
    16 alloc
    dup INADDR_LOOPBACK 8080 sockaddr_in!
    dup @ puti cr                       # family 2, port 0x1f90 big-endian, 127.0.0.1
    16 free

    INADDR_LOOPBACK 0 4 tcp_listen either      # (port 0: the kernel takes a free one)
    dup 0 < if "listen failed" puts 1 exit end
    let server in
        INADDR_LOOPBACK server sock_local_port ignore tcp_connect either
        dup 0 < if "connect failed" puts 1 exit end
        server tcp_accept either
        dup 0 < if "accept failed" puts 1 exit end
        let client conn in
            client "ping" write_all as int puti cr
            16 alloc
            let buf in
                conn buf 16 syscall.read
                buf swap puts
                conn "pong" write_all ignore
                client buf 16 syscall.read
                buf swap puts
                buf 16 free
            end
            # writing to a peer that closed: -EPIPE, not SIGPIPE
            conn sock_close
            client "x" sock_send ignore drop
            client "x" sock_send either puti cr
            client sock_close
        end
        server sock_close
    end
    0
end
