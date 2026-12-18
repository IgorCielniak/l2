# net.sl's words no other test calls, over the loopback interfaces (127.0.0.1
# and ::1, ports the kernel picks): sockaddr_in6! and sockaddr_ip6 (the
# bytes of a struct sockaddr_in6), sockaddr_ip4, sock_bind (a port in use:
# -98 EADDRINUSE), sock_listen (a UDP socket: -95 EOPNOTSUPP),
# sock_setopt (read back with getsockopt), tcp_connect_sa (both families,
# and -111 ECONNREFUSED on a closed port), udp_bind and udp6_bind (a
# datagram each way, a port taken twice) and tcp_nodelay.
import stdlib.sl
import mem.sl
import net.sl

#show [*, addr | len] -> [*]
# Prints the string and a newline.
word show write_buf cr end

#getopt [*, fd, level | option] -> [* | value]
# getsockopt for an int option: its value, or the negative errno.
word getopt
    16 alloc
    with fd level option buf in
        buf @ 0 ! buf @ 8 + 4 !
        fd @ level @ option @ buf @ buf @ 8 + syscall.getsockopt
        dup 0 < if else drop buf @ u32@ end
        buf @ 16 free
    end
end

#nibble [* | x] -> [*]
# Prints the hex digit of x (0 to 15).
word nibble dup 10 < if 48 + else 87 + end putc end

#sa_bytes [* | sa] -> [*]
# Prints the 28 bytes of the socket address in hexadecimal.
word sa_bytes
    with sa in
        0 28 for
            sa @ over + c@ dup 4 shr nibble 15 band nibble
            1 +
        end
        drop cr
    end
end

word addresses
    SOCKADDR_SIZE alloc 16 alloc SOCKADDR_TEXT_SIZE alloc
    with sa ip6 text in
        # [::1]:5353: family 10, the port big-endian, flow 0, the address, scope 0
        "::1" ip6 @ ipv6_parse puti cr
        sa @ SOCKADDR_SIZE 255 memset_bytes
        sa @ ip6 @ 5353 sockaddr_in6!
        sa @ sa_bytes
        sa @ sockaddr_family puti 32 putc sa @ sockaddr_len puti 32 putc
        sa @ sockaddr_port puti cr
        sa @ sockaddr_ip6 sa @ 8 + == puti 32 putc
        sa @ sockaddr_ip6 ip6 @ 16 memeq puti cr
        sa @ text @ sockaddr_format show
        "2001:db8::42" ip6 @ ipv6_parse drop
        sa @ ip6 @ 80 sockaddr_in6!
        sa @ text @ sockaddr_format show
        # sockaddr_ip4 of 10.1.2.3:7 and of a parsed address
        sa @ 10 1 2 3 ipv4 7 sockaddr_in!
        sa @ sockaddr_ip4 10 1 2 3 ipv4 == puti 32 putc
        sa @ sockaddr_ip4 167838211 == puti cr
        sa @ "192.168.1.204" 9 sockaddr_ip! drop
        sa @ sockaddr_ip4 192 168 1 204 ipv4 == puti 32 putc
        sa @ sockaddr_ip6 sa @ 8 + == puti cr
        sa @ SOCKADDR_SIZE free ip6 @ 16 free text @ SOCKADDR_TEXT_SIZE free
    end
end

#tcp_check [*, client | server] -> [*]
# Accepts the client on the listening server socket and sends "hi" from the
# client to the accepted socket, printing what arrives; closes the
# client and the accepted socket.
word tcp_check
    with client server in
        server @ tcp_accept
        dup 0 >= puti 32 putc
        8 alloc
        with conn buf in
            client @ "hi" sock_send puti 32 putc
            conn @ buf @ 2 -1 sock_recv_exact puti 32 putc
            buf @ 2 show
            conn @ sock_close client @ sock_close
            buf @ 8 free
        end
    end
end

word binding
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc
    with sa sb in
        sa @ INADDR_LOOPBACK 0 sockaddr_in!
        AF_INET SOCK_STREAM sock_open
        with fd in
            # port 0: the kernel picks one
            fd @ sa @ sock_bind puti 32 putc
            fd @ sock_local_port dup 0 > puti cr
            sa @ swap sockaddr_set_port
            # the same port again, for a second socket: EADDRINUSE
            AF_INET SOCK_STREAM sock_open
            dup sa @ sock_bind puti cr sock_close
            # a socket bound already
            fd @ sb @ sock_bind puti cr
            fd @ 4 sock_listen puti cr
            sa @ tcp_connect_sa dup 0 >= puti cr
            fd @ tcp_check
            fd @ sock_close
            # nobody listens on the port any more
            sa @ tcp_connect_sa puti cr
        end
        # listen on a UDP socket: EOPNOTSUPP
        AF_INET SOCK_DGRAM sock_open
        dup sa @ sock_bind drop
        dup 4 sock_listen puti cr sock_close
        # -9 EBADF for a descriptor that is not open
        -1 sa @ sock_bind puti 32 putc -1 4 sock_listen puti cr
        sa @ SOCKADDR_SIZE free sb @ SOCKADDR_SIZE free
    end
end

word ipv6
    16 alloc SOCKADDR_SIZE alloc
    with ip6 sa in
        "::1" ip6 @ ipv6_parse drop
        sa @ ip6 @ 0 sockaddr_in6!
        sa @ 4 tcp_listen_sa
        with server in
            sa @ server @ sock_local_port sockaddr_set_port
            sa @ tcp_connect_sa dup 0 >= puti 32 putc
            dup sa @ sock_peer puti 32 putc
            sa @ sockaddr_family puti 32 putc
            sa @ sockaddr_ip6 ip6 @ 16 memeq puti cr
            server @ tcp_check
            server @ sock_close
        end
        ip6 @ 16 free
        sa @ SOCKADDR_SIZE free
    end
end

word options
    AF_INET SOCK_STREAM sock_open
    with fd in
        fd @ SOL_SOCKET SO_REUSEADDR getopt puti 32 putc
        fd @ SOL_SOCKET SO_REUSEADDR 1 sock_setopt puti 32 putc
        fd @ SOL_SOCKET SO_REUSEADDR getopt puti 32 putc
        fd @ SOL_SOCKET SO_REUSEADDR 0 sock_setopt puti 32 putc
        fd @ SOL_SOCKET SO_REUSEADDR getopt puti cr
        # an option at a level that does not exist: ENOPROTOOPT
        fd @ 9999 1 1 sock_setopt puti 32 putc
        -1 SOL_SOCKET SO_REUSEADDR 1 sock_setopt puti cr
        # TCP_NODELAY (level 6, option 1)
        fd @ 6 1 getopt puti 32 putc
        fd @ 1 tcp_nodelay puti 32 putc
        fd @ 6 1 getopt 0 != puti 32 putc
        fd @ 0 tcp_nodelay puti 32 putc
        fd @ 6 1 getopt puti 32 putc
        # any flag that is not 0 turns it off
        fd @ 7 tcp_nodelay puti 32 putc
        fd @ 6 1 getopt 0 != puti cr
        fd @ sock_close
    end
    -1 1 tcp_nodelay puti cr
end

#udp_pair [*, a | b] -> [*]
# Sends "ping" from the bound UDP socket a to the bound UDP socket b, and
# "pong" back, printing what arrives; closes both.
word udp_pair
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc 8 alloc
    with a b sa sb buf in
        a @ 0 >= b @ 0 >= and puti 32 putc
        a @ sa @ sock_name drop b @ sb @ sock_name drop
        sa @ sockaddr_port 0 > puti 32 putc
        sa @ sockaddr_port sb @ sockaddr_port != puti 32 putc
        a @ "ping" sb @ sock_sendto puti 32 putc
        b @ buf @ 8 sa @ sock_recvfrom buf @ swap write_buf 32 putc
        b @ "pong" sa @ sock_sendto drop
        a @ buf @ 8 0 sock_recvfrom buf @ swap show
        a @ sock_close b @ sock_close
        sa @ SOCKADDR_SIZE free sb @ SOCKADDR_SIZE free buf @ 8 free
    end
end

word udp
    INADDR_LOOPBACK 0 udp_bind INADDR_LOOPBACK 0 udp_bind udp_pair
    # a port bound twice
    INADDR_LOOPBACK 0 udp_bind
    with fd in
        INADDR_LOOPBACK fd @ sock_local_port udp_bind puti cr
        fd @ sock_close
    end
    16 alloc
    with ip6 in
        "::1" ip6 @ ipv6_parse drop
        ip6 @ 0 udp6_bind ip6 @ 0 udp6_bind udp_pair
        ip6 @ 0 udp6_bind
        with fd in
            ip6 @ fd @ sock_local_port udp6_bind puti cr
            fd @ sock_close
        end
        ip6 @ 16 free
    end
end

word main addresses binding ipv6 options udp 0 end
