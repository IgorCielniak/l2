import stdlib.sl
import net.sl
import dns.sl
import process.sl
import errno.sl

# The DNS resolver (stdlib/dns.sl) without a network: queries built byte
# for byte, fixed responses parsed (compressed names, a CNAME before two A
# records, AAAA, error codes, malformed messages, pointer loops),
# resolv.conf lines, then a query answered over the loopback interface by
# a fake server in this process (127.0.0.1 and ::1), with spoofed
# datagrams ignored and a timeout when nothing answers; hosts-file text, a
# query over TCP, and a truncated UDP answer asked again over TCP of a
# server in a child process.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# Decodes pairs of hex digits (spaces skipped) into buf.
[*, addr:ptr, len:int | buf:ptr] -> [* | n:int]
word hex>bytes
    0 0
    let s n buf i k in
        while i n < do
            s i + u8@ 32 == if
                1 i+!
            else
                buf k +
                s n i _hex_at 4 shl s n i 1 + _hex_at bor u8!
                1 k+!
                2 i+!
            end
        end
        k
    end
end

# Prints the bytes as hex.
[*, addr:ptr | len:int] -> [*]
word put_hex
    for
        dup u8@ dup 4 shr hex_char putc 15 band hex_char putc
        1 +
    end
    drop cr
end

[*, id:int, name_addr:ptr, name_len:int | qtype:int] -> [*]
word show_query
    DNS_MSG_SIZE alloc
    let id na nl qt buf in
        buf id na nl qt dns_query_build either
        dup 0 > if buf swap put_hex else puti cr end
        buf DNS_MSG_SIZE free
    end
end

# n IPv4 addresses (4 bytes each), or the error n.
[*, out:ptr | n:int] -> [*]
word show_v4s
    dup 0 < if "error " write_buf puti cr drop else
        16 alloc
        let out n buf in
            n puti ":" write_buf
            0 while dup n < do
                " " write_buf
                out over 4 * + @ 4294967295 band ntohl buf ipv4_format write_buf
                1 +
            end
            drop cr
            buf 16 free
        end
    end
end

[*, out:ptr | n:int] -> [*]
word show_v6s
    dup 0 < if "error " write_buf puti cr drop else
        IPV6_TEXT_SIZE alloc
        let out n buf in
            n puti ":" write_buf
            0 while dup n < do
                " " write_buf
                out over 16 * + buf ipv6_format write_buf
                1 +
            end
            drop cr
            buf IPV6_TEXT_SIZE free
        end
    end
end

# dns_answers of a message given in hex, its addresses printed.
[*, hex_addr:ptr, hex_len:int, id:int | qtype:int] -> [* | n:int]
word answers
    DNS_MSG_SIZE alloc 256 alloc
    let ha hl id qt msg out in
        ha hl msg hex>bytes
        msg swap id qt out 4 dns_answers either
        dup out swap
        qt DNS_AAAA == if show_v6s else
        qt DNS_A == if show_v4s else nip puti cr end end
        msg DNS_MSG_SIZE free out 256 free
    end
end

# dns_name_read at off of a message given in hex: next, then the name.
[*, hex_addr:ptr, hex_len:int | off:int] -> [*]
word show_name
    DNS_MSG_SIZE alloc DNS_NAME_SIZE alloc
    let ha hl off msg out in
        ha hl msg hex>bytes
        msg swap off out dns_name_read
        dup if as int puti 2drop cr else
            drop swap puti " " write_buf out swap puts
        end
        msg DNS_MSG_SIZE free out DNS_NAME_SIZE free
    end
end

[*, text_addr:ptr | text_len:int] -> [*]
word show_server
    SOCKADDR_SIZE alloc SOCKADDR_TEXT_SIZE alloc
    let sa buf in
        sa dns_server_parse if
            sa buf sockaddr_format puts
        else
            "none" puts
        end
        sa SOCKADDR_SIZE free buf SOCKADDR_TEXT_SIZE free
    end
end

[*, name_addr:ptr, name_len:int | port:int] -> [*]
word show_resolve_sa
    SOCKADDR_SIZE alloc SOCKADDR_TEXT_SIZE alloc
    let na nl port sa buf in
        na nl port sa dns_resolve_sa either puti " " write_buf
        sa buf sockaddr_format puts
        sa SOCKADDR_SIZE free buf SOCKADDR_TEXT_SIZE free
    end
end

# A fake server's answer: the query with the response flags, one answer
# record pointing at the question's name, of type qtype with rdata.

[*, msg:ptr, n:int, qtype:int, rdata:ptr | rdlen:int] -> [* | len:int]
word fake_answer
    let msg n qtype rd rl in
        msg 2 + 129 u8! msg 3 + 128 u8!
        msg 6 + 1 be16!
        msg n +
        dup 49164 be16! 2 +
        dup qtype be16! 2 +
        dup 1 be16! 2 +
        dup 0 be16! 2 + dup 60 be16! 2 +
        dup rl be16! 2 +
        dup rd rl memcpy 2drop rl +
        msg -
    end
end

# A server socket on the address (a port the kernel picks), a client
# querying it; the server answers after a spoofed datagram from another
# socket and one with a wrong id; then a query nobody answers times out.
[*, text_addr:ptr, text_len:int, qtype:int, rdata_hex_addr:ptr | rdata_hex_len:int] -> [*]
word round_trip
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc DNS_MSG_SIZE alloc 64 alloc 256 alloc
    let ta tl qt rha rhl ssa from msg rdata out in
        ssa ta tl 0 sockaddr_ip! drop
        ssa udp_bind_sa ignore
        from ta tl 0 sockaddr_ip! drop
        from udp_bind_sa ignore
        ssa sockaddr_family SOCK_DGRAM sock_open ignore
        let server spoofer client in
            ssa server sock_local_port ignore sockaddr_set_port
            client ssa 16962 "host.test" qt dns_query_send as int puti cr
            server msg DNS_MSG_SIZE from sock_recvfrom ignore
            let n in
                n puti cr
                rha rhl rdata hex>bytes
                let rl in msg n qt rdata rl fake_answer end
                let len in
                    # the answer from another socket, then with another id
                    spoofer msg len from sock_sendto ignore drop
                    msg 16963 be16!
                    server msg len from sock_sendto ignore drop
                    msg 16962 be16!
                    server msg len from sock_sendto ignore drop
                end
            end
            client ssa 16962 qt out 4 2000 dns_response_recv ignore
            out swap qt DNS_AAAA == if show_v6s else show_v4s end
            # nobody answers this one
            client ssa 7 "host.test" qt dns_query_send if "send failed" puts end
            client ssa 7 qt out 4 50 dns_response_recv either puti cr
            "host.test" qt ssa out 4 50 dns_resolve_with either puti cr
            server sock_close spoofer sock_close client sock_close
        end
        ssa SOCKADDR_SIZE free from SOCKADDR_SIZE free
        msg DNS_MSG_SIZE free rdata 64 free out 256 free
    end
end

# Builds a name of labels labels of label_len 'a's and shows its query.
[*, labels:int | label_len:int] -> [*]
word long_name
    1024 alloc
    let labels ll buf in
        buf 1024 97 memset
        0 while dup labels < do
            dup 0 > if buf over ll 1 + * + 1 - 46 u8! end
            1 +
        end
        drop
        1 buf labels ll 1 + * 1 - DNS_A
        DNS_MSG_SIZE alloc
        let id na nl qt msg in
            msg id na nl qt dns_query_build either puti
            # nothing written past the longest query (12 + 255 + 4 bytes)
            0 msg 271 + dup DNS_MSG_SIZE + 271 - swap
            while 2dup > do dup u8@ 0 != if rot 1 + -rot end 1 + end 2drop
            32 putc puti cr
            msg DNS_MSG_SIZE free
        end
        buf 1024 free
    end
end

# Hosts-file text: names compared without regard to case, comments cut,
# max kept, IPv4 lines for A and IPv6 lines for AAAA.
[*] -> [*]
word hosts_cases
    "# hosts\n127.0.0.1 localhost\n10.0.0.5  MyBox mybox.lan   # comment\n10.0.0.6\tother mybox\n::1 localhost ip6-localhost\n2001:db8::7 mybox\n"
    256 alloc
    let text tlen out in
        text tlen "mybox" DNS_A out 4 dns_hosts_find out swap show_v4s
        text tlen "MYBOX.lan" DNS_A out 4 dns_hosts_find out swap show_v4s
        text tlen "mybox" DNS_A out 1 dns_hosts_find out swap show_v4s
        text tlen "mybox" DNS_AAAA out 4 dns_hosts_find out swap show_v6s
        text tlen "comment" DNS_A out 4 dns_hosts_find out swap show_v4s
        text tlen "" DNS_A out 4 dns_hosts_find out swap show_v4s
        out 256 free
    end
end

# Answers one length-prefixed query on the TCP socket sfd with 10.1.2.3.
[* | sfd:Fd] -> [*]
word serve_tcp
    DNS_MSG_SIZE 2 + alloc 64 alloc
    let sfd buf rdata in
        sfd buf 2 sock_recv ignore drop
        buf be16@
        let qlen in
            sfd buf 2 + qlen sock_recv ignore drop
            "0a010203" rdata hex>bytes
            let rl in buf 2 + qlen DNS_A rdata rl fake_answer end
            let len in
                buf len be16!
                sfd buf len 2 + sock_send ignore drop
            end
        end
        buf DNS_MSG_SIZE 2 + free rdata 64 free
    end
end

# The TCP halves over the loopback interface: a client connected to a
# listener (a port the kernel picks) sends a query, the server answers it.
[*] -> [*]
word tcp_round_trip
    SOCKADDR_SIZE alloc 64 alloc
    let sa out in
        INADDR_LOOPBACK 0 4 tcp_listen ignore
        let lfd in
            sa INADDR_LOOPBACK lfd sock_local_port ignore sockaddr_in!
            sa sockaddr_family SOCK_STREAM sock_open ignore
            let cfd in
                cfd sa sock_connect as int puti cr
                cfd 4660 "host.test" DNS_A dns_tcp_query_send as int puti cr
                lfd tcp_accept ignore
                let sfd in sfd serve_tcp sfd sock_close end
                cfd 4660 DNS_A out 4 2000 dns_tcp_response_recv ignore out swap show_v4s
                cfd sock_close
            end
            lfd sock_close
        end
        sa SOCKADDR_SIZE free out 64 free
    end
end

# Answers one UDP query truncated (its TC bit set), then one TCP query.
[*, ufd:Fd | lfd:Fd] -> [*]
word truncating_server
    DNS_MSG_SIZE alloc SOCKADDR_SIZE alloc
    let ufd lfd buf from in
        ufd buf DNS_MSG_SIZE from sock_recvfrom ignore
        let n in
            buf 2 + 131 u8! buf 3 + 128 u8!
            ufd buf n from sock_sendto ignore drop
        end
        lfd tcp_accept ignore
        let sfd in sfd serve_tcp sfd sock_close end
        buf DNS_MSG_SIZE free from SOCKADDR_SIZE free
    end
end

# Two server sockets on one port of 127.0.0.1, whose address sa becomes.  The
# kernel picks the port for UDP; another program may have it for TCP, then
# it is another one's turn.
[* | sa:ptr] -> [*, udp_fd:Fd | tcp_fd:Fd]
word same_port
    let sa in
        begin
            sa "127.0.0.1" 0 sockaddr_ip! drop
            sa udp_bind_sa ignore
            let ufd in
                sa ufd sock_local_port ignore sockaddr_set_port
                sa 4 tcp_listen_sa either
                dup EADDRINUSE neg != if ufd swap ret end
                drop ufd sock_close
            end
        again
    end
end

# dns_resolve_with against a server in a child process whose UDP answer is
# truncated: the query is asked again over TCP, which it answers.
[*] -> [*]
word fallback
    SOCKADDR_SIZE alloc
    let sa in
        sa same_port
        let ufd lfd in
            fork if "no fork" die end
            dup 0 == if drop ufd lfd truncating_server 0 exit end
            let pid in
                ufd sock_close lfd sock_close
                64 alloc
                let out in
                    "host.test" DNS_A sa out 4 3000 dns_resolve_with ignore out swap show_v4s
                    out 64 free
                end
                pid 0 waitpid ignore nip exit_code puti cr
            end
        end
        sa SOCKADDR_SIZE free
    end
end

word main
    # queries
    4660 "example.com" DNS_A show_query
    4660 "example.com." DNS_AAAA show_query
    65535 "a.b" 16 show_query
    0 "" DNS_NS show_query
    0 "." DNS_NS show_query
    1 "a..b" DNS_A show_query
    1 ".a" DNS_A show_query
    1 "a.." DNS_A show_query
    1 63 long_name
    1 64 long_name
    4 62 long_name
    4 63 long_name
    15 63 long_name                                 # 960 bytes: refused before any is written

    # a CNAME, then two A records for it (names compressed)
    "1234 8180 0001 0003 0000 0000 03777777 076578616d706c65 03636f6d 00 0001 0001 c00c 0005 0001 00000e10 0006 03776562 c010 c02d 0001 0001 00000e10 0004 5db8d822 c02d 0001 0001 00000e10 0004 5db8d823"
    let resp rlen in
        resp rlen 4660 DNS_A answers drop
        resp rlen 4660 DNS_AAAA answers drop     # a question for A: not this query's
        resp rlen 4660 DNS_CNAME answers drop
        resp rlen 4661 DNS_A answers drop
        resp 121 4660 DNS_A answers drop
        resp rlen 12 show_name
        resp rlen 45 show_name
        resp rlen 51 show_name
        resp rlen 200 show_name
    end
    "abcd 8180 0001 0001 0000 0000 076578616d706c65 03636f6d 00 001c 0001 c00c 001c 0001 00000e10 0010 26062800022000010248189325c81946" 43981 DNS_AAAA answers drop
    # NXDOMAIN, SERVFAIL, a query (not a response), truncated
    "1234 8183 0001 0000 0000 0000 01 78 00 0001 0001" 4660 DNS_A answers drop
    "1234 8182 0001 0000 0000 0000 01 78 00 0001 0001" 4660 DNS_A answers drop
    "1234 0100 0001 0000 0000 0000 01 78 00 0001 0001" 4660 DNS_A answers drop
    "1234 8380 0001 0000 0000 0000 01 78 00 0001 0001" 4660 DNS_A answers drop
    "1234 8180 0001 0000 0000 0000 01 78 00 0001 0001" 4660 DNS_A answers drop
    "1234 8180" 4660 DNS_A answers drop
    "1234 8180 0001 0001 0000 0000 01 78 00 0001 0001 c00c 0001 0001 00000e10 0004 0102" 4660 DNS_A answers drop
    "1234 8180 0001 0000 0000 0000 41 78 00 0001 0001" 4660 DNS_A answers drop
    # an A record for another name ("y") is left out; the one for "x" is taken
    "1234 8180 0001 0002 0000 0000 01 78 00 0001 0001 01 79 00 0001 0001 00000e10 0004 01020304 c00c 0001 0001 00000e10 0004 05060708" 4660 DNS_A answers drop
    # pointer loops and forward pointers
    "1234 8180 0001 0000 0000 0000 c00c" 12 show_name
    "1234 8180 0001 0000 0000 0000 c00e 01 78 00" 12 show_name
    "1234 8180 0001 0000 0000 0000 01 78 c00c" 12 show_name
    "1234 8180 0001 0000 0000 0000 00" 12 show_name

    # resolv.conf
    "# a comment\nsearch lan\nnameserver 192.168.1.1\nnameserver 8.8.8.8\n" show_server
    "options ndots:2\n  nameserver\tfe80::1%eth0 \n" show_server
    "nameserver bogus\nnameserver ::1" show_server
    "nameservers 1.1.1.1\n; nameserver 1.1.1.1\n" show_server
    "" show_server

    # literals and localhost need no server
    "127.0.0.1" 80 show_resolve_sa
    "::1" 443 show_resolve_sa
    "localhost" 8080 show_resolve_sa

    # a fake server over the loopback interface
    "127.0.0.1" DNS_A "0a010203" round_trip
    "::1" DNS_AAAA "20010db8000000000000000000000007" round_trip

    # /etc/hosts text, the TCP halves, and the fallback to TCP
    hosts_cases
    tcp_round_trip
    fallback
    0
end
