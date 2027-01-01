# net.sl's words no other test calls, over the loopback interfaces (127.0.0.1
# and ::1, ports the kernel picks): sockaddr_in6! and sockaddr_ip6 (the
# bytes of a struct sockaddr_in6), sockaddr_ip4, sock_bind (a port in use:
# -98 EADDRINUSE), sock_listen (a UDP socket: -95 EOPNOTSUPP),
# sock_setopt (read back with getsockopt), tcp_connect_sa (both families,
# and -111 ECONNREFUSED on a closed port), udp_bind and udp6_bind (a
# datagram each way, a port taken twice) and tcp_nodelay.
import stdlib.sl
import core/mem.sl
import net.sl
import str.sl

#puts [*, addr:ptr | len:int] -> [*]
# Prints the string and a newline.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# getsockopt for an int option: its value, or the negative errno.
[*, fd:Fd, level:int | option:int] -> [* | value:any]
word getopt
    16 alloc
    let fd level option buf in
        buf 0 ! buf 8 + 4 !
        fd level option buf buf 8 + syscall.getsockopt
        dup 0 < if else drop buf u32@ end
        buf 16 free
    end
end

# Prints the hex digit of x (0 to 15).
[* | x:int] -> [*]
word nibble dup 10 < if 48 + else 87 + end putc end

# Prints the 28 bytes of the socket address in hexadecimal.
[* | sa:ptr] -> [*]
word sa_bytes
    let sa in
        0 28 for
            sa over + u8@ dup 4 shr nibble 15 band nibble
            1 +
        end
        drop cr
    end
end

word addresses
    SOCKADDR_SIZE alloc 16 alloc SOCKADDR_TEXT_SIZE alloc
    let sa ip6 text in
        # [::1]:5353: family 10, the port big-endian, flow 0, the address, scope 0
        "::1" ip6 ipv6_parse puti cr
        sa SOCKADDR_SIZE 255 memset_bytes
        sa ip6 5353 sockaddr_in6!
        sa sa_bytes
        sa sockaddr_family puti 32 putc sa sockaddr_len puti 32 putc
        sa sockaddr_port puti cr
        sa sockaddr_ip6 sa 8 + == puti 32 putc
        sa sockaddr_ip6 ip6 16 memeq puti cr
        sa text sockaddr_format puts
        "2001:db8::42" ip6 ipv6_parse drop
        sa ip6 80 sockaddr_in6!
        sa text sockaddr_format puts
        # sockaddr_ip4 of 10.1.2.3:7 and of a parsed address
        sa 10 1 2 3 ipv4 7 sockaddr_in!
        sa sockaddr_ip4 10 1 2 3 ipv4 == puti 32 putc
        sa sockaddr_ip4 167838211 == puti cr
        sa "192.168.1.204" 9 sockaddr_ip! drop
        sa sockaddr_ip4 192 168 1 204 ipv4 == puti 32 putc
        sa sockaddr_ip6 sa 8 + == puti cr
        sa SOCKADDR_SIZE free ip6 16 free text SOCKADDR_TEXT_SIZE free
    end
end

# Accepts the client on the listening server socket and sends "hi" from the
# client to the accepted socket, printing what arrives; closes the
# client and the accepted socket.
[*, client:Fd | server:Fd] -> [*]
word tcp_check
    let client server in
        server tcp_accept either
        dup 0 >= puti 32 putc
        8 alloc
        let conn buf in
            client "hi" sock_send either puti 32 putc
            conn buf 2 -1 sock_recv_exact either puti 32 putc
            buf 2 puts
            conn sock_close client sock_close
            buf 8 free
        end
    end
end

word binding
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc
    let sa sb in
        sa INADDR_LOOPBACK 0 sockaddr_in!
        AF_INET SOCK_STREAM sock_open ignore
        let fd in
            # port 0: the kernel picks one
            fd sa sock_bind as int puti 32 putc
            fd sock_local_port either dup 0 > puti cr
            sa swap sockaddr_set_port
            # the same port again, for a second socket: EADDRINUSE
            AF_INET SOCK_STREAM sock_open either
            dup sa sock_bind as int puti cr sock_close
            # a socket bound already
            fd sb sock_bind as int puti cr
            fd 4 sock_listen as int puti cr
            sa tcp_connect_sa either dup 0 >= puti cr
            fd tcp_check
            fd sock_close
            # nobody listens on the port any more
            sa tcp_connect_sa nip as int puti cr
        end
        # listen on a UDP socket: EOPNOTSUPP
        AF_INET SOCK_DGRAM sock_open either
        dup sa sock_bind ignore
        dup 4 sock_listen as int puti cr sock_close
        # -9 EBADF for a descriptor that is not open
        -1 sa sock_bind as int puti 32 putc -1 4 sock_listen as int puti cr
        sa SOCKADDR_SIZE free sb SOCKADDR_SIZE free
    end
end

word ipv6
    16 alloc SOCKADDR_SIZE alloc
    let ip6 sa in
        "::1" ip6 ipv6_parse drop
        sa ip6 0 sockaddr_in6!
        sa 4 tcp_listen_sa ignore
        let server in
            sa server sock_local_port ignore sockaddr_set_port
            sa tcp_connect_sa either dup 0 >= puti 32 putc
            dup sa sock_peer as int puti 32 putc
            sa sockaddr_family puti 32 putc
            sa sockaddr_ip6 ip6 16 memeq puti cr
            server tcp_check
            server sock_close
        end
        ip6 16 free
        sa SOCKADDR_SIZE free
    end
end

word options
    AF_INET SOCK_STREAM sock_open ignore
    let fd in
        fd SOL_SOCKET SO_REUSEADDR getopt puti 32 putc
        fd SOL_SOCKET SO_REUSEADDR 1 sock_setopt as int puti 32 putc
        fd SOL_SOCKET SO_REUSEADDR getopt puti 32 putc
        fd SOL_SOCKET SO_REUSEADDR 0 sock_setopt as int puti 32 putc
        fd SOL_SOCKET SO_REUSEADDR getopt puti cr
        # an option at a level that does not exist: ENOPROTOOPT
        fd 9999 1 1 sock_setopt as int puti 32 putc
        -1 SOL_SOCKET SO_REUSEADDR 1 sock_setopt as int puti cr
        # TCP_NODELAY (level 6, option 1)
        fd 6 1 getopt puti 32 putc
        fd 1 tcp_nodelay as int puti 32 putc
        fd 6 1 getopt 0 != puti 32 putc
        fd 0 tcp_nodelay as int puti 32 putc
        fd 6 1 getopt puti 32 putc
        # any flag that is not 0 turns it off
        fd 7 tcp_nodelay as int puti 32 putc
        fd 6 1 getopt 0 != puti cr
        fd sock_close
    end
    -1 1 tcp_nodelay as int puti cr
end

# Sends "ping" from the bound UDP socket a to the bound UDP socket b, and
# "pong" back, printing what arrives; closes both.
[*, a:Fd | b:Fd] -> [*]
word udp_pair
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc 8 alloc
    let a b sa sb buf in
        a 0 >= b 0 >= and puti 32 putc
        a sa sock_name ignore b sb sock_name ignore
        sa sockaddr_port 0 > puti 32 putc
        sa sockaddr_port sb sockaddr_port != puti 32 putc
        a "ping" sb sock_sendto either puti 32 putc
        b buf 8 sa sock_recvfrom ignore buf swap write_buf 32 putc
        b "pong" sa sock_sendto ignore drop
        a buf 8 0 sock_recvfrom ignore buf swap puts
        a sock_close b sock_close
        sa SOCKADDR_SIZE free sb SOCKADDR_SIZE free buf 8 free
    end
end

word udp
    INADDR_LOOPBACK 0 udp_bind ignore INADDR_LOOPBACK 0 udp_bind ignore udp_pair
    # a port bound twice
    INADDR_LOOPBACK 0 udp_bind ignore
    let fd in
        INADDR_LOOPBACK fd sock_local_port ignore udp_bind nip as int puti cr
        fd sock_close
    end
    16 alloc
    let ip6 in
        "::1" ip6 ipv6_parse drop
        ip6 0 udp6_bind ignore ip6 0 udp6_bind ignore udp_pair
        ip6 0 udp6_bind ignore
        let fd in
            ip6 fd sock_local_port ignore udp6_bind nip as int puti cr
            fd sock_close
        end
        ip6 16 free
    end
end

# Addresses that the whole net can have, and the ones of a network of one's own.
word public
    SOCKADDR_SIZE alloc let sa in
        # the texts, each with a 1 or a 0 behind it
        "8.8.8.8 100.63.255.255 100.128.0.1 172.15.0.1 172.32.0.1 192.167.1.1 169.253.1.1 198.17.0.1 198.20.0.1 223.255.255.255 2606:4700::1111 2002:808:808::1 ::ffff:8.8.8.8 64:ff9b::808:808 "
        "0.0.0.0 10.1.2.3 127.0.0.1 127.255.0.1 100.64.0.1 100.127.255.255 169.254.169.254 172.16.0.1 172.31.255.255 192.168.1.206 192.0.0.1 192.0.2.1 198.18.0.1 198.19.255.255 198.51.100.1 203.0.113.9 224.0.0.1 255.255.255.255 :: ::1 ::ffff:10.0.0.1 ::ffff:127.0.0.1 ::192.168.1.1 64:ff9b::a00:1 fe80::1 fc00::1 fd12::1 ff02::1 2001:db8::1 2002:a00:1::1 2002:c0a8:101::1 "
        2 for
            while dup do
                ' ' cut_char 2swap let text:str in
                    sa text 80 sockaddr_ip! if sa sockaddr_public? as int puti else "?" write_buf text write_buf end
                end
            end
            2drop cr
        end
        sa SOCKADDR_SIZE free
    end
end

word main addresses binding ipv6 options udp public 0 end
