# dns - a DNS stub resolver (A and AAAA records)
#
#   64 alloc
#   "example.com" DNS_A 3 pick 4 dns_resolve   # up to 4 IPv4 addresses
#   ...                                        # n (4 bytes each), or an error
#
#   SOCKADDR_SIZE alloc
#   "example.com" 443 2 pick dns_resolve_sa    # 1: an address in the sockaddr
#
# dns_resolve looks in /etc/hosts first, then sends one query to the first
# nameserver of /etc/resolv.conf (127.0.0.1 when there is none, as the C
# library does) and waits up to DNS_TIMEOUT_MS for the answer;
# dns_resolve_with takes the server and the time.  Only replies from the
# server, with the query's id, are taken.  A reply truncated to fit a UDP
# datagram is asked again over TCP (dns_resolve_tcp).
# Addresses are copied in network order: 4 bytes for A records (read one
# with `@ 4294967295 band ntohl`), 16 for AAAA (as ipv6_format takes them).
# dns_resolve_sa also takes IP literals and "localhost" (127.0.0.1)
# without asking a server.
#
# The message words work on byte buffers and need no network:
# dns_query_build writes a query, dns_answers checks a response and
# copies its addresses, dns_name_skip / dns_name_read walk (compressed)
# names, dns_hosts_find reads hosts-file text.  dns_query_send and
# dns_response_recv are the two halves of dns_resolve_with, for a socket
# of your own (dns_tcp_query_send and dns_tcp_response_recv over TCP).
#
# Results are counts, or negative: a negative errno from a system call, or
# one of the DNS_E_ errors below (all under -1000).  Everything here is
# thread-safe (memory comes from alloc).

import stdlib.sl
import linux.sl
import net.sl
import time.sl
import fs.sl

const DNS_A 1
const DNS_NS 2
const DNS_CNAME 5
const DNS_AAAA 28
const DNS_PORT 53
# room for a message over UDP without EDNS
const DNS_MSG_SIZE 512
# room for a name in text form (dns_name_read)
const DNS_NAME_SIZE 256
const DNS_TIMEOUT_MS 3000

# a malformed message (cut short, a bad label or name pointer)
const DNS_E_FORMAT -1001
# not a response to the query (its id, or not a response at all)
const DNS_E_ID -1002
# the server truncated the answer (it needs TCP)
const DNS_E_TRUNCATED -1003
# the name does not exist (NXDOMAIN)
const DNS_E_NXDOMAIN -1004
# the server failed or refused (another response code)
const DNS_E_SERVFAIL -1005
# no answer in time
const DNS_E_TIMEOUT -1006
# the name cannot be queried (an empty label, a label over 63 bytes, over
# 255 bytes in all)
const DNS_E_NAME -1007

# ---------------------------------------------------------------------------
#  Messages
# ---------------------------------------------------------------------------

#__dns_encode_name [*, p, addr | len] -> [* | next]
# Writes the dotted name as DNS labels at p: the address after it, or 0
# when the name is not valid.  A trailing dot is allowed; "" and "." are
# the root.
word __dns_encode_name
    with p s n in
        n @ 0 > if s @ n @ + 1 - c@ 46 == if n n @ 1 - ! end end
        p @ 0 1
        with q i ok in
            # what is left must not end with a dot ("a.." or "..")
            n @ 0 > if s @ n @ + 1 - c@ 46 == if ok 0 ! end end
            while ok @ i @ n @ < and do
                i @
                while dup n @ < if dup s @ + c@ 46 != else 0 end do 1 + end
                with j in
                    # (a label of 1 to 63 bytes, the name 255 bytes at most
                    # with it and the root's: checked before writing)
                    j @ i @ - dup 0 == swap 63 >
                    or q @ j @ i @ - + 2 + p @ - 255 > or if ok 0 ! else
                        q @ j @ i @ - c!
                        q @ 1 + s @ i @ + j @ i @ - memcpy 2drop
                        q q @ j @ i @ - 1 + + !
                        i j @ 1 + !
                    end
                end
            end
            ok @ if
                q @ 0 c!
                q @ 1 + dup p @ - 255 > if drop 0 end
            else
                0
            end
        end
    end
end

#dns_query_build [*, buf, id, name_addr, name_len | qtype] -> [* | len]
# Writes a query for the name's records of qtype (DNS_A, DNS_AAAA, ...),
# class IN, recursion desired, with the 16-bit id, to buf (DNS_MSG_SIZE
# bytes): its length, or DNS_E_NAME.
word dns_query_build
    with buf id na nl qtype in
        buf @ 12 memzero
        buf @ id @ __be16!
        buf @ 2 + 256 __be16!
        buf @ 4 + 1 __be16!
        buf @ 12 + na @ nl @ __dns_encode_name
        dup 0 == if
            drop DNS_E_NAME
        else
            dup qtype @ __be16! 2 +
            dup 1 __be16! 2 +
            buf @ -
        end
    end
end

#dns_name_skip [*, msg, len | off] -> [* | next]
# The offset after the name at off (labels, ending with a 0 byte or a
# pointer), or DNS_E_FORMAT.
word dns_name_skip
    0
    with m n off res in
        while res @ 0 == do
            off @ n @ >= if res DNS_E_FORMAT ! else
                m @ off @ + c@
                dup 0 == if drop res off @ 1 + ! else
                dup 192 band 192 == if
                    drop
                    off @ 2 + n @ > if res DNS_E_FORMAT ! else res off @ 2 + ! end
                else
                dup 192 band 0 != if drop res DNS_E_FORMAT ! else
                    off swap off @ + 1 + !
                end end end
            end
        end
        res @
    end
end

#dns_name_read [*, msg, len, off | out] -> [*, next | name_len]
# Reads the name at off, following compression pointers, as dotted text
# into out (DNS_NAME_SIZE bytes; the root is ""): the offset after the
# name where it started, and the text's length; 0 and DNS_E_FORMAT when it
# is malformed.  Each pointer must point before the part of the name that
# holds it, so a chain of pointers always ends.
word dns_name_read
    0 -1 0 4 pick
    with m n pos out olen next err limit in
        while err @ 0 == if pos @ 0 >= else 0 end do
            pos @ n @ >= if err 1 ! else
                m @ pos @ + c@
                dup 0 == if
                    drop
                    next @ 0 < if next pos @ 1 + ! end
                    pos -1 !
                else
                dup 192 band 192 == if
                    63 band 8 shl
                    pos @ 1 + n @ >= if drop err 1 ! else
                        m @ pos @ + 1 + c@ bor
                        next @ 0 < if next pos @ 2 + ! end
                        dup limit @ >= if drop err 1 ! else dup limit swap ! pos swap ! end
                    end
                else
                dup 192 band 0 != if drop err 1 ! else
                    with l in
                        pos @ 1 + l @ + n @ > olen @ l @ + 254 > or if err 1 ! else
                            olen @ 0 > if out @ olen @ + 46 c! olen olen @ 1 + ! end
                            out @ olen @ + m @ pos @ + 1 + l @ memcpy 2drop
                            olen olen @ l @ + !
                            pos pos @ l @ + 1 + !
                        end
                    end
                end end end
            end
        end
        err @ if 0 DNS_E_FORMAT else next @ olen @ end
    end
end

#__dns_rdsize [* | qtype] -> [* | size]
# The size of an A (4) or AAAA (16) record's data; 0 for other types.
word __dns_rdsize
    dup DNS_A == if drop 4 else DNS_AAAA == if 16 else 0 end end
end

#__dns_lower [* | byte] -> [* | byte]
# An ASCII capital as its small letter.
word __dns_lower dup 65 >= over 90 <= and if 32 + end end

#__dns_name_eq [*, a, alen, b | blen] -> [* | flag]
# Whether the names at a and b are the same, without regard to case.
word __dns_name_eq
    with a an b bn in
        an @ bn @ != if 0 else
            1 0
            with ok i in
                while ok @ i @ an @ < and do
                    a @ i @ + c@ __dns_lower b @ i @ + c@ __dns_lower != if ok 0 ! end
                    i i @ 1 + !
                end
                ok @
            end
        end
    end
end

#__dns_scan [*, msg, len, qtype, out | max] -> [* | n]
# Copies the data of the answers of qtype (class IN) to out, up to max of
# them: how many, or DNS_E_FORMAT.  Only answers for the question's name
# count, or for the name a CNAME answer for it gives (followed in order):
# records for other names in the answer section are left out.  A question
# for another type (or class) is DNS_E_ID: not the answer to this query.
word __dns_scan
    DNS_NAME_SIZE 2 * alloc
    with m n qtype out max names in
        m @ 4 + __be16@ m @ 6 + __be16@ 12 0 0 qtype @ __dns_rdsize 0
        with qd an off cnt err size curlen in
            qd @ 0 == if err DNS_E_FORMAT ! end
            err @ 0 == if
                m @ n @ off @ names @ dns_name_read
                dup 0 < if err swap ! drop else
                    curlen swap !
                    dup 4 + n @ > if drop err DNS_E_FORMAT ! else
                        # (a question for another type: not this query's answer)
                        dup m @ + __be16@ qtype @ != over m @ + 2 + __be16@ 1 != or if
                            err DNS_E_ID !
                        end
                        4 + off swap !
                    end
                end
            end
            # (the questions after the first; `max` is a local here)
            qd @ dup 0 > if 1 - end for
                err @ 0 == if
                    m @ n @ off @ dns_name_skip
                    dup 0 < if err swap ! else
                        4 + dup n @ > if drop err DNS_E_FORMAT ! else off swap ! end
                    end
                end
            end
            an @ for
                err @ 0 == if
                    m @ n @ off @ names @ DNS_NAME_SIZE + dns_name_read
                    dup 0 < if err swap ! drop else
                        with p ol in
                            p @ 10 + n @ > if err DNS_E_FORMAT ! else
                                p @ m @ + __be16@
                                p @ m @ + 2 + __be16@
                                p @ m @ + 8 + __be16@
                                names @ DNS_NAME_SIZE + ol @ names @ curlen @ __dns_name_eq
                                with t c rl mine in
                                    p @ 10 + rl @ + n @ > if err DNS_E_FORMAT ! else
                                        t @ qtype @ == c @ 1 == and mine @ and
                                        size @ 0 == rl @ size @ == or and
                                        cnt @ max @ < and if
                                            size @ 0 > if
                                                out @ cnt @ size @ * + m @ p @ + 10 + size @ memcpy 2drop
                                            end
                                            cnt cnt @ 1 + !
                                        else
                                            # (a CNAME for the name: its target is the name now)
                                            t @ DNS_CNAME == c @ 1 == and mine @ and qtype @ DNS_CNAME != and if
                                                m @ n @ p @ 10 + names @ dns_name_read
                                                dup 0 < if err swap ! drop else curlen swap ! drop end
                                            end
                                        end
                                        off p @ 10 + rl @ + !
                                    end
                                end
                            end
                        end
                    end
                end
            end
            err @ if err @ else cnt @ end
        end
        names @ DNS_NAME_SIZE 2 * free
    end
end

#dns_answers [*, msg, len, id, qtype, out | max] -> [* | n]
# Checks that the message is a response to the query with this id and
# copies the data of up to max answers of qtype to out (4 bytes each for
# DNS_A, 16 for DNS_AAAA; other types are only counted): how many (0 when
# the name has none), or DNS_E_ID, DNS_E_TRUNCATED, DNS_E_NXDOMAIN,
# DNS_E_SERVFAIL or DNS_E_FORMAT.  Only records for the question's name
# (or the names its CNAMEs give) are taken, and the question must be for
# qtype (else DNS_E_ID).
word dns_answers
    with m n id qtype out max in
        n @ 12 < if DNS_E_FORMAT else
        m @ __be16@ id @ != m @ 2 + c@ 128 band 0 == or if DNS_E_ID else
        m @ 2 + c@ 2 band if DNS_E_TRUNCATED else
        m @ 3 + c@ 15 band
        dup 3 == if drop DNS_E_NXDOMAIN else
        0 != if DNS_E_SERVFAIL else
            m @ n @ qtype @ out @ max @ __dns_scan
        end end end end end
    end
end

# ---------------------------------------------------------------------------
#  The nameserver
# ---------------------------------------------------------------------------

#__dns_blank? [* | byte] -> [* | flag]
# Space, tab or carriage return.
word __dns_blank? dup 32 == over 9 == or swap 13 == or end

#dns_server_parse [*, text_addr, text_len | sa] -> [* | found]
# Reads the first usable "nameserver ADDRESS" line of resolv.conf text
# into sa (port 53; an IPv6 zone such as %eth0 is left out): 1, or 0 when
# there is none.
word dns_server_parse
    0 0
    with s n sa i found in
        while found @ 0 == i @ n @ < and do
            while i @ n @ < if s @ i @ + c@ __dns_blank? else 0 end do i i @ 1 + ! end
            i @
            while dup n @ < if dup s @ + c@ 10 != else 0 end do 1 + end
            with e in
                e @ i @ - 10 > if
                    s @ i @ + "nameserver" memeq
                    s @ i @ + 10 + c@ __dns_blank? and if
                        i @ 10 +
                        while dup e @ < if dup s @ + c@ __dns_blank? else 0 end do 1 + end
                        dup
                        while
                            dup e @ < if
                                dup s @ + c@ dup __dns_blank? swap 37 == or 0 ==
                            else 0 end
                        do 1 + end
                        with ts te in
                            sa @ s @ ts @ + te @ ts @ - DNS_PORT sockaddr_ip! if found 1 ! end
                        end
                    end
                end
                i e @ 1 + !
            end
        end
        found @
    end
end

#dns_default_server [* | sa] -> [* | found]
# The nameserver of /etc/resolv.conf in sa (1), or 127.0.0.1:53 when the
# file has none or cannot be read (0).
word dns_default_server
    8192 alloc
    with sa buf in
        "/etc/resolv.conf" buf @ 8192 file_read_into
        dup 0 > if buf @ swap sa @ dns_server_parse else drop 0 end
        dup 0 == if sa @ "127.0.0.1" DNS_PORT sockaddr_ip! drop end
        buf @ 8192 free
    end
end

# ---------------------------------------------------------------------------
#  Queries over UDP
# ---------------------------------------------------------------------------

#__dns_random16 [*] -> [* | n]
# 16 random bits (getrandom), for query ids.
:asm __dns_random16 {
    sub rsp, 16
    mov qword [rsp], 0
    mov rdi, rsp
    mov esi, 2
    xor edx, edx
    mov eax, 318                ; getrandom
    syscall
    movzx eax, word [rsp]
    add rsp, 16
    sub r12, 8
    mov [r12], rax
}
;

#dns_query_send [*, fd, sa, id, name_addr, name_len | qtype] -> [* | res]
# Sends a query (dns_query_build) from the UDP socket fd to the server at
# sa: the bytes sent, DNS_E_NAME, or a negative errno.
word dns_query_send
    DNS_MSG_SIZE alloc
    with fd sa id na nl qtype buf in
        buf @ id @ na @ nl @ qtype @ dns_query_build
        dup 0 >= if fd @ buf @ rot sa @ sock_sendto end
        buf @ DNS_MSG_SIZE free
    end
end

#dns_response_recv [*, fd, sa, id, qtype, out, max | timeout_ms] -> [* | n]
# Waits up to timeout_ms on the UDP socket fd for the server at sa to
# answer the query with this id, and takes its answers as dns_answers
# does.  Datagrams from elsewhere, or with another id, are ignored.
# DNS_E_TIMEOUT when no answer came.
word dns_response_recv
    DNS_MSG_SIZE alloc SOCKADDR_SIZE alloc monotonic_ns
    with fd sa id qtype out max ms buf from t0 in
        DNS_E_TIMEOUT 1
        with res go in
            while go @ do
                ms @ t0 @ elapsed_ms -
                dup 0 <= if drop go 0 ! else
                    fd @ swap sock_readable? 0 == if go 0 ! else
                        fd @ buf @ DNS_MSG_SIZE from @ sock_recvfrom
                        dup 0 < if res swap ! go 0 ! else
                            from @ sa @ sockaddr_equal? if
                                buf @ swap id @ qtype @ out @ max @ dns_answers
                                dup DNS_E_ID == if drop else res swap ! go 0 ! end
                            else
                                drop
                            end
                        end
                    end
                end
            end
            res @
        end
        buf @ DNS_MSG_SIZE free
        from @ SOCKADDR_SIZE free
    end
end

# ---------------------------------------------------------------------------
#  Queries over TCP (for an answer too large for a datagram)
# ---------------------------------------------------------------------------

#__dns_send_all [*, fd, buf | len] -> [* | res]
# Sends all len bytes on the socket fd: len, or a negative errno.
word __dns_send_all
    0 0
    with fd buf n sent res in
        while sent @ n @ < res @ 0 == and do
            fd @ buf @ sent @ + n @ sent @ - sock_send
            dup 0 > if sent swap sent @ + ! else
                dup 0 == if drop -32 end res swap !      # nothing sent: EPIPE
            end
        end
        res @ 0 < if res @ else n @ end
    end
end

#__dns_recv_exact [*, fd, buf, len | timeout_ms] -> [* | res]
# Reads exactly len bytes from the socket fd into buf, waiting up to
# timeout_ms in all: len, DNS_E_TIMEOUT, DNS_E_FORMAT (the connection
# closed first) or a negative errno.
word __dns_recv_exact
    monotonic_ns 0 0
    with fd buf n ms t0 got res in
        while got @ n @ < res @ 0 == and do
            ms @ t0 @ elapsed_ms -
            dup 0 <= if drop res DNS_E_TIMEOUT ! else
                fd @ swap sock_readable? 0 == if res DNS_E_TIMEOUT ! else
                    fd @ buf @ got @ + n @ got @ - sock_recv
                    dup 0 > if got swap got @ + ! else
                        dup 0 == if drop DNS_E_FORMAT end res swap !
                    end
                end
            end
        end
        res @ 0 < if res @ else n @ end
    end
end

#dns_tcp_query_send [*, fd, id, name_addr, name_len | qtype] -> [* | res]
# Sends a query (dns_query_build) on the connected TCP socket fd, after
# its length in two bytes as DNS over TCP has it: the bytes sent,
# DNS_E_NAME, or a negative errno.
word dns_tcp_query_send
    DNS_MSG_SIZE 2 + alloc
    with fd id na nl qtype buf in
        buf @ 2 + id @ na @ nl @ qtype @ dns_query_build
        dup 0 >= if
            dup buf @ swap __be16!
            2 + fd @ buf @ rot __dns_send_all
        end
        buf @ DNS_MSG_SIZE 2 + free
    end
end

#dns_tcp_response_recv [*, fd, id, qtype, out, max | timeout_ms] -> [* | n]
# Reads the length-prefixed answer to the query with this id from the TCP
# socket fd, waiting up to timeout_ms, and takes its answers as
# dns_answers does; DNS_E_TIMEOUT when it did not come.
word dns_tcp_response_recv
    monotonic_ns 2 alloc
    with fd id qtype out max ms t0 lenbuf in
        fd @ lenbuf @ 2 ms @ __dns_recv_exact
        dup 0 >= if
            drop lenbuf @ __be16@
            dup 12 < if drop DNS_E_FORMAT else
                dup alloc
                with len msg in
                    fd @ msg @ len @ ms @ t0 @ elapsed_ms - __dns_recv_exact
                    dup 0 >= if drop msg @ len @ id @ qtype @ out @ max @ dns_answers end
                    msg @ len @ free
                end
            end
        end
        lenbuf @ 2 free
    end
end

#dns_resolve_tcp [*, name_addr, name_len, qtype, sa, out, max | timeout_ms] -> [* | n]
# Asks the server at sa over TCP, as dns_resolve_with does over UDP (the
# connection is made as the system makes it; the answer is waited for up
# to timeout_ms).
word dns_resolve_tcp
    with na nl qtype sa out max ms in
        sa @ sockaddr_family SOCK_STREAM sock_open
        dup 0 >= if
            __dns_random16
            with fd id in
                fd @ sa @ sock_connect
                dup 0 >= if
                    drop fd @ id @ na @ nl @ qtype @ dns_tcp_query_send
                    dup 0 >= if drop fd @ id @ qtype @ out @ max @ ms @ dns_tcp_response_recv end
                end
                fd @ sock_close
            end
        end
    end
end

#dns_resolve_with [*, name_addr, name_len, qtype, sa, out, max | timeout_ms] -> [* | n]
# Asks the server at sa for the name's records of qtype, waiting up to
# timeout_ms (again over TCP when the answer came truncated): as
# dns_answers, or DNS_E_TIMEOUT, DNS_E_NAME or a negative errno.
word dns_resolve_with
    with na nl qtype sa out max ms in
        sa @ sockaddr_family SOCK_DGRAM sock_open
        dup 0 >= if
            __dns_random16
            with fd id in
                fd @ sa @ id @ na @ nl @ qtype @ dns_query_send
                dup 0 >= if
                    drop fd @ sa @ id @ qtype @ out @ max @ ms @ dns_response_recv
                end
                fd @ sock_close
            end
        end
        dup DNS_E_TRUNCATED == if
            drop na @ nl @ qtype @ sa @ out @ max @ ms @ dns_resolve_tcp
        end
    end
end

# ---------------------------------------------------------------------------
#  /etc/hosts
# ---------------------------------------------------------------------------

#__dns_skip [*, s, i, e | blank] -> [* | j]
# The first index from i (below e) whose byte is not blank (blank 1), or
# is blank (blank 0); e when there is none.
word __dns_skip
    with s i e blank in
        while i @ e @ < if s @ i @ + c@ __dns_blank? blank @ == else 0 end do
            i i @ 1 + !
        end
        i @
    end
end

#__dns_find_byte [*, s, i, e | byte] -> [* | j]
# The first index from i (below e) holding byte, or e.
word __dns_find_byte
    with s i e byte in
        while i @ e @ < if s @ i @ + c@ byte @ != else 0 end do
            i i @ 1 + !
        end
        i @
    end
end

#__dns_put_ip4 [*, addr | ip] -> [*]
# The IPv4 address ip (host order) as its 4 bytes in network order at addr.
word __dns_put_ip4
    with addr ip in
        addr @ ip @ 24 shr 255 band c!
        addr @ 1 + ip @ 16 shr 255 band c!
        addr @ 2 + ip @ 8 shr 255 band c!
        addr @ 3 + ip @ 255 band c!
    end
end

#__dns_hosts_line [*, s, a, le, na, nl, qtype | dest] -> [* | added]
# One line of hosts text, from a to le (its comment cut): when one of its
# names is the name, its address (of qtype's family) copied to dest; 1, or 0.
word __dns_hosts_line
    with s a le na nl qtype dest in
        s @ a @ le @ 1 __dns_skip
        dup s @ swap le @ 0 __dns_skip
        0 over
        with ip0 ip1 found j in
            while j @ le @ < found @ 0 == and do
                s @ j @ le @ 1 __dns_skip
                dup s @ swap le @ 0 __dns_skip
                with k1 k2 in
                    k2 @ k1 @ > if s @ k1 @ + k2 @ k1 @ - na @ nl @ __dns_name_eq found swap ! end
                    j k2 @ !
                end
            end
            found @ ip1 @ ip0 @ > and if
                qtype @ DNS_A == if
                    s @ ip0 @ + ip1 @ ip0 @ - ipv4_parse
                    if dest @ swap __dns_put_ip4 1 else drop 0 end
                else
                    qtype @ DNS_AAAA == if s @ ip0 @ + ip1 @ ip0 @ - dest @ ipv6_parse else 0 end
                end
            else
                0
            end
        end
    end
end

#dns_hosts_find [*, text_addr, text_len, name_addr, name_len, qtype, out | max] -> [* | n]
# The addresses that hosts-file text (an address, then its names, on each
# line; # starts a comment) gives the name for qtype: the IPv4 ones for
# DNS_A, the IPv6 ones for DNS_AAAA, up to max, copied to out as
# dns_resolve copies them (network order): how many.  Names are compared
# without regard to case.
word dns_hosts_find
    0 0
    with s n na nl qtype out max i cnt in
        while i @ n @ < cnt @ max @ < and do
            s @ i @ n @ 10 __dns_find_byte
            with e in
                s @ i @ e @ 35 __dns_find_byte
                with le in
                    s @ i @ le @ na @ nl @ qtype @
                    out @ cnt @ qtype @ DNS_AAAA == if 16 else 4 end * +
                    __dns_hosts_line
                    cnt swap cnt @ + !
                end
                i e @ 1 + !
            end
        end
        cnt @
    end
end

#dns_hosts_lookup [*, name_addr, name_len, qtype, out | max] -> [* | n]
# dns_hosts_find over /etc/hosts, all of it (none when it cannot be read).
word dns_hosts_lookup
    "/etc/hosts" file_size
    dup 0 <= if drop 2drop 2drop drop 0 ret end
    # (a few bytes more: a file that grew meanwhile is read up to them)
    4096 + dup alloc
    dup 0 < if drop drop 2drop 2drop drop 0 ret end
    with na nl qtype out max size buf in
        "/etc/hosts" buf @ size @ file_read_into
        dup 0 > if buf @ swap na @ nl @ qtype @ out @ max @ dns_hosts_find else drop 0 end
        buf @ size @ free
    end
end

#dns_resolve [*, name_addr, name_len, qtype, out | max] -> [* | n]
# The name's addresses in /etc/hosts (dns_hosts_lookup), or else
# dns_resolve_with the nameserver of /etc/resolv.conf and DNS_TIMEOUT_MS.
word dns_resolve
    SOCKADDR_SIZE alloc
    with na nl qtype out max sa in
        na @ nl @ qtype @ out @ max @ dns_hosts_lookup
        dup 0 == if
            drop sa @ dns_default_server drop
            na @ nl @ qtype @ sa @ out @ max @ DNS_TIMEOUT_MS dns_resolve_with
        end
        sa @ SOCKADDR_SIZE free
    end
end

#dns_resolve_sa [*, name_addr, name_len, port | sa] -> [* | res]
# A socket address for name:port in sa: an IP literal or "localhost"
# (127.0.0.1) as it is, else the name's first IPv4 address, or its first
# IPv6 address when it has no IPv4 one.  1, 0 when the name has no
# address, or a negative error as dns_resolve's.
word dns_resolve_sa
    with na nl port sa in
        sa @ na @ nl @ port @ sockaddr_ip! if 1 else
        nl @ 9 == if na @ "localhost" memeq else 0 end if
            sa @ "127.0.0.1" port @ sockaddr_ip! drop 1
        else
            16 alloc
            with buf in
                na @ nl @ DNS_A buf @ 1 dns_resolve
                dup 1 == if
                    drop sa @ buf @ @ 4294967295 band ntohl port @ sockaddr_in! 1
                else
                    dup 0 == if
                        drop na @ nl @ DNS_AAAA buf @ 1 dns_resolve
                        dup 1 == if drop sa @ buf @ port @ sockaddr_in6! 1 end
                    end
                end
                buf @ 16 free
            end
        end end
    end
end
