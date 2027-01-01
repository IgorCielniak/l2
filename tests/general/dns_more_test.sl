# dns.sl's words no other test calls: dns_name_skip (labels, the root,
# pointers, names cut short, bad label types); dns_hosts_lookup and
# dns_default_server checked against dns_hosts_find and dns_server_parse
# on /etc/hosts and /etc/resolv.conf as this test reads them (whatever the
# machine has in them); dns_resolve for a name /etc/hosts has and for a
# name that cannot be queried (neither asks a server); dns_resolve_tcp
# against a server in a child process on a loopback port (an answer,
# NXDOMAIN, no answer in time), and on a port nobody listens on.
import stdlib.sl
import core/mem.sl
import encoding.sl
import fs.sl
import net.sl
import dns.sl
import process.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# The bytes the hex digits stand for, written to buf.
[*, hex_addr:ptr, hex_len:int | buf:ptr] -> [*, buf:ptr | n:int]
word msg hex_decode drop end

# Prints dns_name_skip at off of the message given in hex.
[*, hex_addr:ptr, hex_len:int | off:int] -> [*]
word skip
    64 alloc
    let ha hl off buf in
        ha hl buf msg off dns_name_skip either puti cr
        buf 64 free
    end
end

word names
    # "x" "com" and the root at 0: the offset after the 0 byte
    "017803636f6d00ffff" 0 skip
    "00" 0 skip
    # a pointer ends the name: 2 bytes
    "017800c000" 3 skip
    "0178c000" 0 skip
    # labels, then a pointer
    "c000" 0 skip
    # a pointer cut short, a name running off the end, label types 01 and 10
    "c0" 0 skip
    "0378" 0 skip
    "417800" 0 skip
    "4178" 0 skip
    "8178" 0 skip
    # past the end
    "00" 1 skip
end

# Prints n IPv4 addresses (4 bytes each) as dotted quads, or the error n.
[*, out:ptr | n:int] -> [*]
word v4s
    dup 0 < if puti cr drop ret end
    16 alloc
    let out n buf in
        n puti
        0 while dup n < do
            32 putc
            out over 4 * + @ 4294967295 band ntohl buf ipv4_format write_buf
            1 +
        end
        drop cr
        buf 16 free
    end
end

# Prints 1 when dns_hosts_lookup gives the name the addresses
# dns_hosts_find finds in /etc/hosts (read here), else 0.
[*, name_addr:ptr, name_len:int | qtype:int] -> [*]
word same_as_hosts
    256 alloc 256 alloc
    let na nl qt a b in
        "/etc/hosts" file_read
        if
            2drop 0
        else
            let text tlen in
                text tlen na nl qt a 8 dns_hosts_find
                text tlen str_free
            end
        end
        na nl qt b 8 dns_hosts_lookup
        let n m in
            n m == a b n 16 * memeq and puti cr
        end
        a 256 free b 256 free
    end
end

word hosts
    "localhost" DNS_A same_as_hosts
    "LOCALHOST" DNS_A same_as_hosts
    "localhost" DNS_AAAA same_as_hosts
    "no-such-name.invalid" DNS_A same_as_hosts
    # nothing there for it
    "no-such-name.invalid" DNS_A 0 0 dns_hosts_lookup puti cr
    # dns_resolve takes /etc/hosts' addresses when it has some
    256 alloc 256 alloc
    let a b in
        "localhost" DNS_A a 4 dns_hosts_lookup
        dup 0 > if
            "localhost" DNS_A b 4 dns_resolve ignore
            over == a b 3 pick 4 * memeq and puti cr
        else
            # (no localhost line: nothing asked of a server)
            1 puti cr
        end
        drop
        # a name that cannot be queried: no server is asked
        "a..b" DNS_A b 4 dns_resolve either puti cr
        a 256 free b 256 free
    end
end

# Prints the socket address as text.
[* | sa:ptr] -> [*]
word sa_text
    SOCKADDR_TEXT_SIZE alloc
    let sa buf in
        sa buf sockaddr_format puts
        buf SOCKADDR_TEXT_SIZE free
    end
end

word server
    SOCKADDR_SIZE alloc SOCKADDR_SIZE alloc
    let sa sb in
        sa dns_default_server
        "/etc/resolv.conf" file_read
        if
            2drop 0
        else
            let text tlen in
                text tlen sb dns_server_parse
                text tlen str_free
            end
        end
        # found the same way, and the same address (127.0.0.1:53 when none)
        2dup == puti cr
        0 == if sb "127.0.0.1" DNS_PORT sockaddr_ip! drop end
        drop
        sa sb sockaddr_equal? puti cr
        sa sockaddr_port puti cr
        sa SOCKADDR_SIZE free sb SOCKADDR_SIZE free
    end
end

# Reads one length-prefixed query from the TCP socket sfd and answers it
# with the response code (0: with the A record 10.1.2.3).
[*, sfd:Fd | rcode:int] -> [*]
word answer
    DNS_MSG_SIZE 2 + alloc
    let sfd rcode buf in
        sfd buf 2 -1 sock_recv_exact ignore drop
        buf be16@
        let qlen in
            sfd buf 2 + qlen -1 sock_recv_exact ignore drop
            buf 2 +
            let m in
                m 2 + 129 u8! m 3 + 128 rcode bor u8!
                rcode 0 == if
                    m 6 + 1 be16!
                    "c00c000100010000003c00040a010203" m qlen + hex_decode 2drop drop
                    16 qlen+!
                end
                buf qlen be16!
                sfd buf qlen 2 + sock_send ignore drop
            end
        end
        buf DNS_MSG_SIZE 2 + free
    end
end

# The server (in the child): an answer, NXDOMAIN, then a query it reads
# and never answers (it waits for the client to close).
[* | lfd:Fd] -> [*]
word serve
    8 alloc
    let lfd buf in
        lfd tcp_accept either dup 0 answer sock_close
        lfd tcp_accept either dup 3 answer sock_close
        lfd tcp_accept ignore
        let sfd in
            sfd buf 2 -1 sock_recv_exact ignore drop
            # until the client closes
            while sfd buf 1 sock_recv either 0 > do end
            sfd sock_close
        end
        buf 8 free
    end
end

word tcp
    SOCKADDR_SIZE alloc 64 alloc
    let sa out in
        sa "127.0.0.1" 0 sockaddr_ip! drop
        sa 4 tcp_listen_sa ignore
        let lfd in
            sa lfd sock_local_port ignore sockaddr_set_port
            fork if "no fork" die end
            dup 0 == if drop lfd serve lfd sock_close 0 exit end
            let pid in
                lfd sock_close
                "host.test" DNS_A sa out 4 3000 dns_resolve_tcp ignore out swap v4s
                "host.test" DNS_A sa out 4 3000 dns_resolve_tcp either puti cr
                "host.test" DNS_A sa out 4 100 dns_resolve_tcp either puti cr
                pid 0 waitpid ignore nip exit_code puti cr
            end
            # nobody listens on the port now: ECONNREFUSED
            "host.test" DNS_A sa out 4 100 dns_resolve_tcp either puti cr
        end
        sa SOCKADDR_SIZE free out 64 free
    end
end

word main names hosts server tcp 0 end
