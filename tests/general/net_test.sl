import stdlib.sl
import net.sl

# Socket addresses and sockets of either family (stdlib/net.sl): dotted
# quads and IPv6 text parsed and printed (RFC 5952 forms), socket
# addresses built from text, then UDP datagrams both ways between two
# sockets on 127.0.0.1 and on ::1, sock_wait timeouts, and a TCP round
# trip over ::1.  The ports are the kernel's picks (port 0).

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# Parses a dotted quad and prints it back (or "invalid").
[*, addr:ptr | len:int] -> [*]
word show_v4
    2dup write_buf " -> " write_buf
    ipv4_parse if
        16 alloc
        let ip buf in
            ip buf ipv4_format puts
            buf 16 free
        end
    else
        drop "invalid" puts
    end
end

# Parses an IPv6 address and prints it back in its RFC 5952 form.
[*, addr:ptr | len:int] -> [*]
word show_v6
    2dup write_buf " -> " write_buf
    64 alloc
    let s n buf in
        s n buf ipv6_parse if
            buf buf 16 + ipv6_format
        else
            "invalid"
        end
        puts
        buf 64 free
    end
end

# A socket address from text: its family, length and text.
[*, addr:ptr, len:int | port:int] -> [*]
word show_sa
    SOCKADDR_SIZE alloc SOCKADDR_TEXT_SIZE alloc
    let ta tl port sa buf in
        sa ta tl port sockaddr_ip! if
            sa sockaddr_family puti " " write_buf
            sa sockaddr_len puti " " write_buf
            sa buf sockaddr_format puts
        else
            "invalid" puts
        end
        sa SOCKADDR_SIZE free
        buf SOCKADDR_TEXT_SIZE free
    end
end

# Two UDP sockets on the address: a datagram each way, the sender's
# address as recvfrom reports it, and readiness before and after.
[*, text_addr:ptr | text_len:int] -> [*]
word udp_pair
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc 64 alloc
    let ta tl sa sb from buf in
        sa ta tl 0 sockaddr_ip! drop
        sb ta tl 0 sockaddr_ip! drop
        sa udp_bind_sa ignore sb udp_bind_sa ignore
        let fa fb in
            fa 0 > fb 0 > and puti cr
            # the ports the kernel picked
            fa sa sock_name as int puti cr
            sb fb sock_local_port ignore sockaddr_set_port
            sa sockaddr_port fa sock_local_port ignore == puti cr
            sa sockaddr_port 0 > sb sockaddr_port 0 > and puti cr
            fb 0 sock_readable? puti cr
            fa "ping" sb sock_sendto either puti cr
            fb 1000 sock_readable? puti cr
            fb buf 64 from sock_recvfrom ignore buf swap puts
            from sa sockaddr_equal? puti cr
            from sockaddr_family puti cr
            fb "pong!" from sock_sendto either puti cr
            fa buf 64 0 sock_recvfrom ignore buf swap puts
            # connected: sock_send and sock_recv
            fa sb sock_connect as int puti cr
            fa "hello" sock_send either puti cr
            fb buf 64 sock_recv ignore buf swap puts
            fb 0 sock_readable? puti cr
            fa sock_close fb sock_close
        end
        sa SOCKADDR_SIZE free sb SOCKADDR_SIZE free
        from SOCKADDR_SIZE free buf 64 free
    end
end

# Listens on ::1 (a port the kernel picks), connects, and sends bytes both
# ways.
[*] -> [*]
word tcp6_round_trip
    16 alloc 64 alloc SOCKADDR_SIZE alloc SOCKADDR_TEXT_SIZE alloc
    let ip6 buf peer text in
        "::1" ip6 ipv6_parse drop
        ip6 0 8 tcp6_listen ignore
        let server in
            server 0 > puti cr
            ip6 server sock_local_port ignore tcp6_connect ignore
            server tcp_accept ignore
            let client conn in
                client 0 > conn 0 > and puti cr
                conn peer sock_peer as int puti cr
                peer text sockaddr_format
                # "[::1]:" and the client's port
                drop 6 puts
                client "over six" write_all as int puti cr
                conn buf 64 syscall.read buf swap puts
                conn "and back" write_all ignore
                client buf 64 syscall.read buf swap puts
                client sock_close conn sock_close
            end
            server sock_close
        end
        ip6 16 free buf 64 free
        peer SOCKADDR_SIZE free text SOCKADDR_TEXT_SIZE free
    end
end

word main
    "127.0.0.1" show_v4
    "0.0.0.0" show_v4
    "255.255.255.255" show_v4
    "192.168.001.1" show_v4
    "256.1.1.1" show_v4
    "1.2.3" show_v4
    "1.2.3.4." show_v4
    "1..2.3" show_v4
    "a.b.c.d" show_v4

    "::" show_v6
    "::1" show_v6
    "1::" show_v6
    "2001:DB8::8a2e:370:7334" show_v6
    "2001:0db8:0000:0000:0000:ff00:0042:8329" show_v6
    "2001:db8:0:0:1:0:0:1" show_v6
    "2001:db8::1:0:0:1" show_v6
    "1:0:0:2:0:0:0:3" show_v6
    "fe80::1:2:3:4:5:6" show_v6
    "1:2:3:4:5:6:7:8" show_v6
    "1:2:3:4:5:6:7::" show_v6
    "::ffff:192.0.2.128" show_v6
    "::1.2.3.4" show_v6
    "64:ff9b::192.0.2.33" show_v6
    "1:2:3:4:5:6:1.2.3.4" show_v6
    "" show_v6
    ":" show_v6
    ":::" show_v6
    "1:2" show_v6
    "1::2::3" show_v6
    "12345::" show_v6
    "1:2:3:4:5:6:7:8:9" show_v6
    "1:2:3:4:5:6:7:8::" show_v6
    ":1::" show_v6
    "1:" show_v6
    "g::" show_v6
    "::1.2.3" show_v6
    "1:2:3:4:5:6:7:1.2.3.4" show_v6
    "fe80::1%eth0" show_v6

    "127.0.0.1" 53 show_sa
    "::1" 8080 show_sa
    "2001:db8::1" 443 show_sa
    "example.com" 80 show_sa

    "127.0.0.1" udp_pair
    "::1" udp_pair
    tcp6_round_trip
    0
end
