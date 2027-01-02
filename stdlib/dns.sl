# dns - a DNS stub resolver (A and AAAA records)
#
#   64 alloc
#   "example.com" DNS_A 3 pick 4 dns_resolve   # up to 4 IPv4 addresses
#   ...                                        # n (4 bytes each), and an error
#
#   SOCKADDR_SIZE halloc
#   "example.com" 443 2 pick dns_resolve_sa    # 1 0: an address in the sockaddr
#
# dns_resolve looks in /etc/hosts first, then asks the nameservers of
# /etc/resolv.conf (the first three; 127.0.0.1 when there is none, as the C
# library does) and waits up to DNS_TIMEOUT_MS in all for the answer;
# dns_resolve_with takes one server and the time.  A query or an answer may get
# lost: a server that says nothing is asked again, or the next one is, and the
# first answer of any of them is taken.  One that fails or that nobody listens at
# is passed over.  Only replies from the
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
# The errors are those of the system calls, or one of the DNS_E_ below (all
# under -1000).  Everything here is
# thread-safe (memory comes from alloc).

import stdlib.sl
import core/linux.sl
import net.sl
import time.sl
import fs.sl
import lang/short_circuit.sl
import lang/is.sl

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

# Writes the dotted name as DNS labels at p: the address after it, or 0
# when the name is not valid.  A trailing dot is allowed; "" and "." are
# the root.
[*, p:ptr, addr:ptr | len:int] -> [* | next:ptr]
word __dns_encode_name
    let p s n in
        n 0 > if s n + 1 - u8@ 46 == if -1 n+! end end
        p 0 1
        let q i ok in
            # what is left must not end with a dot ("a.." or "..")
            n 0 > if s n + 1 - u8@ 46 == if 0 ok! end end
            while ok i n < and do
                i
                while dup n < and-if dup s + u8@ 46 != end do 1 + end
                let j in
                    # (a label of 1 to 63 bytes, the name 255 bytes at most
                    # with it and the root's: checked before writing)
                    j i - dup 0 == swap 63 >
                    or q j i - + 2 + p - 255 > or if 0 ok! else
                        q j i - u8!
                        q 1 + s i + j i - memcpy 2drop
                        j i - 1 + q+!
                        j 1 + i!
                    end
                end
            end
            ok if
                q 0 u8!
                q 1 + dup p - 255 > if drop 0 end
            else
                0
            end
        end
    end
end

# Writes a query for the name's records of qtype (DNS_A, DNS_AAAA, ...),
# class IN, recursion desired, with the 16-bit id, to buf (DNS_MSG_SIZE
# bytes): its length.  The error is DNS_E_NAME.
[*, buf:ptr, id:int, name_addr:ptr, name_len:int | qtype:int] -> [*, len:int | err:Err]
word dns_query_build
    let buf id na nl qtype in
        buf 12 memzero
        buf id be16!
        buf 2 + 256 be16!
        buf 4 + 1 be16!
        buf 12 + na nl __dns_encode_name
        dup 0 == if DNS_E_NAME fail-ret end
        dup qtype be16! 2 +
        dup 1 be16! 2 +
        buf - 0
    end
end

# The offset after the name at off (labels, ending with a 0 byte or a
# pointer).  The error is DNS_E_FORMAT.
[*, msg:ptr, len:int | off:int] -> [*, next:int | err:Err]
word dns_name_skip
    0
    let m n off res in
        while res 0 == do
            off n >= if DNS_E_FORMAT res! else
                m off + u8@
                dup 0 == if drop off 1 + res! else
                dup 192 band 192 == if
                    drop
                    off 2 + n > if DNS_E_FORMAT res! else off 2 + res! end
                else
                dup 192 band 0 != if drop DNS_E_FORMAT res! else
                    &off swap off + 1 + !
                end end end
            end
        end
        res checked
    end
end

# Reads the name at off, following compression pointers, as dotted text
# into out (DNS_NAME_SIZE bytes; the root is ""): the offset after the
# name where it started, and the text's length.  The error is DNS_E_FORMAT
# when it is malformed.  Each pointer must point before the part of the name that
# holds it, so a chain of pointers always ends.
[*, msg:ptr, len:int, off:int | out:ptr] -> [*, next:int, name_len:int | err:Err]
word dns_name_read
    0 -1 0 4 pick
    let m n pos out olen next err limit_ in
        while err 0 == and-if pos 0 >= end do
            pos n >= if 1 err! else
                m pos + u8@
                dup 0 == if
                    drop
                    next 0 < if pos 1 + next! end
                    -1 pos!
                else
                dup 192 band 192 == if
                    63 band 8 shl
                    pos 1 + n >= if drop 1 err! else
                        m pos + 1 + u8@ bor
                        next 0 < if pos 2 + next! end
                        dup limit_ >= if drop 1 err! else dup limit_! pos! end
                    end
                else
                dup 192 band 0 != if drop 1 err! else
                    let l in
                        pos 1 + l + n > olen l + 254 > or if 1 err! else
                            olen 0 > if out olen + 46 u8! 1 olen+! end
                            out olen + m pos + 1 + l memcpy 2drop
                            l olen+!
                            l 1 + pos+!
                        end
                    end
                end end end
            end
        end
        err if DNS_E_FORMAT fail-ret end
        next olen 0
    end
end

# The size of an A (4) or AAAA (16) record's data; 0 for other types.
[* | qtype:int] -> [* | size:int]
word __dns_rdsize
    dup DNS_A == if drop 4 elif DNS_AAAA == if 16 else 0 end
end

# An ASCII capital as its small letter.
[* | byte:int] -> [* | byte:int]
word __dns_lower dup is? [65..90] if 32 + end end

# Whether the names at a and b are the same, without regard to case.
[*, a:ptr, alen:int, b:ptr | blen:int] -> [* | bool]
word __dns_name_eq
    let a an b bn in
        an bn != if 0 else
            1 0
            let ok i in
                while ok i an < and do
                    a i + u8@ __dns_lower b i + u8@ __dns_lower != if 0 ok! end
                    1 i+!
                end
                ok
            end
        end
    end
end

# Copies the data of the answers of qtype (class IN) to out, up to max of
# them: how many, or an error.  Only answers for the question's name
# count, or for the name a CNAME answer for it gives (followed in order):
# records for other names in the answer section are left out.  A question
# for another type (or class) is DNS_E_ID: not the answer to this query.
[*, msg:ptr, len:int, qtype:int, out:ptr | max:int] -> [* | n:int|Err]
word __dns_scan
    DNS_NAME_SIZE 2 * alloc
    let m n qtype out max names in
        m 4 + be16@ m 6 + be16@ 12 0 0 qtype __dns_rdsize 0
        let qd an off cnt err size curlen in
            qd 0 == if DNS_E_FORMAT err! end
            err 0 == if
                m n off names dns_name_read
                dup if err! 2drop else drop
                    curlen!
                    dup 4 + n > if drop DNS_E_FORMAT err! else
                        # (a question for another type: not this query's answer)
                        dup m + be16@ qtype != over m + 2 + be16@ 1 != or if
                            DNS_E_ID err!
                        end
                        4 + off!
                    end
                end
            end
            # (the questions after the first; `max` is a local here)
            qd dup 0 > if 1 - end for
                err 0 == if
                    m n off dns_name_skip
                    dup if err! drop else drop
                        4 + dup n > if drop DNS_E_FORMAT err! else off! end
                    end
                end
            end
            an for
                err 0 == if
                    m n off names DNS_NAME_SIZE + dns_name_read
                    dup if err! 2drop else drop
                        let p ol in
                            p 10 + n > if DNS_E_FORMAT err! else
                                p m + be16@
                                p m + 2 + be16@
                                p m + 8 + be16@
                                names DNS_NAME_SIZE + ol names curlen __dns_name_eq
                                let t c rl mine in
                                    p 10 + rl + n > if DNS_E_FORMAT err! else
                                        t qtype == c 1 == and mine and
                                        size 0 == rl size == or and
                                        cnt max < and if
                                            size 0 > if
                                                out cnt size * + m p + 10 + size memcpy 2drop
                                            end
                                            1 cnt+!
                                        else
                                            # (a CNAME for the name: its target is the name now)
                                            t DNS_CNAME == c 1 == and mine and qtype DNS_CNAME != and if
                                                m n p 10 + names dns_name_read
                                                dup if err! 2drop else drop curlen! drop end
                                            end
                                        end
                                        p 10 + rl + off!
                                    end
                                end
                            end
                        end
                    end
                end
            end
            err if err else cnt end
        end
        names DNS_NAME_SIZE 2 * free
    end
end

# Checks that the message is a response to the query with this id and
# copies the data of up to max answers of qtype to out (4 bytes each for
# DNS_A, 16 for DNS_AAAA; other types are only counted): how many (0 when
# the name has none).  The errors are DNS_E_ID, DNS_E_TRUNCATED,
# DNS_E_NXDOMAIN, DNS_E_SERVFAIL and DNS_E_FORMAT.  Only records for the question's name
# (or the names its CNAMEs give) are taken, and the question must be for
# qtype (else DNS_E_ID).
[*, msg:ptr, len:int, id:int, qtype:int, out:ptr | max:int] -> [*, n:int | err:Err]
word dns_answers
    let m n id qtype out max in
        n 12 < if DNS_E_FORMAT else
        m be16@ id != m 2 + u8@ 128 band 0 == or if DNS_E_ID else
        m 2 + u8@ 2 band if DNS_E_TRUNCATED else
        m 3 + u8@ 15 band
        dup 3 == if drop DNS_E_NXDOMAIN else
        0 != if DNS_E_SERVFAIL else
            m n qtype out max __dns_scan
        end end end end end
        checked
    end
end

# ---------------------------------------------------------------------------
#  The nameserver
# ---------------------------------------------------------------------------

# Space, tab or carriage return.
[* | byte:int] -> [* | bool]
word __dns_blank? is? [32 | 9 | 13] end

# The next usable "nameserver ADDRESS" line of resolv.conf text from i on, into
# sa: where the line after it begins, and 1, or 0 when there is none.
[*, text_addr:ptr, text_len:int, i:int | sa:ptr] -> [*, next:int | found:bool]
word __dns_server_next
    0
    let s n i sa found in
        while found 0 == i n < and do
            while i n < and-if s i + u8@ __dns_blank? end do 1 i+! end
            i
            while dup n < and-if dup s + u8@ 10 != end do 1 + end
            let e in
                e i - 10 > if
                    s i + "nameserver" memeq
                    s i + 10 + u8@ __dns_blank? and if
                        i 10 +
                        while dup e < and-if dup s + u8@ __dns_blank? end do 1 + end
                        dup
                        while
                            dup e < and-if
                                dup s + u8@ dup __dns_blank? swap 37 == or 0 ==
                            end
                        do 1 + end
                        let ts te in
                            sa s ts + te ts - DNS_PORT sockaddr_ip! if 1 found! end
                        end
                    end
                end
                e 1 + i!
            end
        end
        i found
    end
end

# Reads the first usable "nameserver ADDRESS" line of resolv.conf text
# into sa (port 53; an IPv6 zone such as %eth0 is left out): 1, or 0 when
# there is none.
[*, text_addr:ptr, text_len:int | sa:ptr] -> [* | found:bool]
word dns_server_parse 0 swap __dns_server_next nip end

const __DNS_SERVERS 3           # so many of resolv.conf are asked, as the C library does

# The nameservers of /etc/resolv.conf, one socket address after the other (room for max),
# and how many; 0 when the file has none or cannot be read.
[*, sas:ptr | max:int] -> [* | n:int]
word __dns_servers
    8192 alloc 0 0 0
    let sas max buf n i got in
        "/etc/resolv.conf" buf 8192 file_read_into ignore n!
        while got max < and-if buf n i sas got SOCKADDR_SIZE * + __dns_server_next swap i! end do 1 got+! end
        buf 8192 free
        got
    end
end

# The nameserver of /etc/resolv.conf in sa (1), or 127.0.0.1:53 when the
# file has none or cannot be read (0).
[* | sa:ptr] -> [* | found:bool]
word dns_default_server
    let sa in
        sa 1 __dns_servers
        dup 0 == if sa "127.0.0.1" DNS_PORT sockaddr_ip! drop end
    end
end

# ---------------------------------------------------------------------------
#  Queries over UDP
# ---------------------------------------------------------------------------

# 16 random bits (getrandom), for query ids.
[*] -> [* | n:int:rax]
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
}
;

# Sends a query (dns_query_build) from the UDP socket fd to the server at
# sa.
[*, fd:Fd, sa:ptr, id:int, name_addr:ptr, name_len:int | qtype:int] -> [* | err:Err]
word dns_query_send
    DNS_MSG_SIZE alloc
    let fd sa id na nl qtype buf in
        buf id na nl qtype dns_query_build
        dup 0 == if drop fd buf rot sa sock_sendto end nip
        buf DNS_MSG_SIZE free
    end
end

# Waits up to timeout_ms on the UDP socket fd for the server at sa to
# answer the query with this id, and takes its answers as dns_answers
# does.  Datagrams from elsewhere, or with another id, are ignored.
# DNS_E_TIMEOUT when no answer came.
[*, fd:Fd, sa:ptr, id:int, qtype:int, out:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word dns_response_recv
    DNS_MSG_SIZE alloc SOCKADDR_SIZE halloc monotonic_ns
    let fd sa id qtype out max ms buf from t0 in
        0 DNS_E_TIMEOUT as Err 1
        let res err go_ in
            while go_ do
                ms t0 elapsed_ms -
                dup 0 <= if drop 0 go_! else
                    fd swap sock_readable? 0 == if 0 go_! else
                        fd buf DNS_MSG_SIZE from sock_recvfrom
                        dup if err! drop 0 go_! else drop
                            from sa sockaddr_equal? if
                                buf swap id qtype out max dns_answers
                                dup DNS_E_ID == if 2drop else err! res! 0 go_! end
                            else
                                drop
                            end
                        end
                    end
                end
            end
            res err
        end
        buf DNS_MSG_SIZE free
        from hfree
    end
end

# ---------------------------------------------------------------------------
#  Queries over TCP (for an answer too large for a datagram)
# ---------------------------------------------------------------------------

# sock_recv_exact with DNS's errors: DNS_E_TIMEOUT, and DNS_E_FORMAT when
# the connection closed first.
[*, fd:Fd, buf:ptr, len:int | timeout_ms:int] -> [* | err:Err]
word __dns_recv_exact
    over >r sock_recv_exact
    dup -110 == if drop DNS_E_TIMEOUT end
    dup 0 == if over r@ < if drop DNS_E_FORMAT end end
    nip rdrop
end

# Sends a query (dns_query_build) on the connected TCP socket fd, after
# its length in two bytes as DNS over TCP has it.
[*, fd:Fd, id:int, name_addr:ptr, name_len:int | qtype:int] -> [* | err:Err]
word dns_tcp_query_send
    DNS_MSG_SIZE 2 + alloc
    let fd id na nl qtype buf in
        buf 2 + id na nl qtype dns_query_build
        dup if nip else
            drop dup buf swap be16!
            2 + fd buf rot sock_send_all
        end
        buf DNS_MSG_SIZE 2 + free
    end
end

# Reads the length-prefixed answer to the query with this id from the TCP
# socket fd, waiting up to timeout_ms, and takes its answers as
# dns_answers does; DNS_E_TIMEOUT when it did not come.
[*, fd:Fd, id:int, qtype:int, out:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word dns_tcp_response_recv
    monotonic_ns 2 alloc
    let fd id qtype out max ms t0 lenbuf in
        fd lenbuf 2 ms __dns_recv_exact
        lenbuf be16@ lenbuf 2 free
        swap ?ret
        dup 12 < if DNS_E_FORMAT fail-ret end
        dup alloc
        let len msg in
            fd msg len ms t0 elapsed_ms - __dns_recv_exact
            dup if 0 swap else drop msg len id qtype out max dns_answers end
            msg len free
        end
    end
end

# An error of a socket with a time limit: DNS's when the time is up.
[* | err:Err] -> [* | err:Err]
word __dns_time_up dup is? [-11 | -110 | -115] if drop DNS_E_TIMEOUT as Err end end

# Asks the server at sa over TCP, as dns_resolve_with does over UDP; the
# connection, the query and the answer may take up to timeout_ms in all.
[*, name_addr:ptr, name_len:int, qtype:int, sa:ptr, out:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word dns_resolve_tcp
    monotonic_ns
    let na nl qtype sa out most ms t0 in
        ms 0 <= if DNS_E_TIMEOUT fail-ret end
        sa sockaddr_family SOCK_STREAM sock_open ?ret
        __dns_random16
        let fd:Fd id in
            defer fd close ignore end
            fd ms sock_set_timeout ?ret
            fd sa sock_connect __dns_time_up ?ret
            fd id na nl qtype dns_tcp_query_send __dns_time_up ?ret
            fd id qtype out most ms t0 elapsed_ms - 1 max dns_tcp_response_recv
        end
    end
end

# The n servers at sas (one socket address after the other) are asked in turn, each
# at least twice, one alone three times, and the time shared by these tries.
# What a server says late counts too.  One that fails is not asked again,
# and the next one is asked at once: its error is the result when all have failed.
[*, name_addr:ptr, name_len:int, qtype:int, sas:ptr, n:int, out:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word __dns_ask
    DNS_MSG_SIZE 2 * halloc __DNS_SERVERS 8 * halloc monotonic_ns __dns_random16 0 0 DNS_E_TIMEOUT as Err
    let na nl qtype sas n out most ms buf fds t0 id failed until why:Err in
        defer
            n for j in fds j 8 * + i32@ dup 0 >= if as Fd close ignore else drop end end
            fds hfree buf hfree
        end
        # (pollfds; poll passes over a negative descriptor)
        __DNS_SERVERS for j in fds j 8 * + 0x1ffffffff ! end
        buf id na nl qtype dns_query_build ?ret
        n 1 == if 3 else n 2 * end
        let qn tries in
            tries for k in
                k n % let i in
                    failed i shr 1 band not if
                        sas i SOCKADDR_SIZE * + fds i 8 * + buf qn __dns_ask_one
                        dup if why! failed 1 i shl bor failed! else drop end
                    end
                    monotonic_ns ms t0 elapsed_ms - 0 max 1000000 * tries k - / + until!
                    # until the time of this try is up, or its server has failed
                    while failed i shr 1 band not and-if until monotonic_ns - 0 > end do
                        fds n until monotonic_ns - 0 max 999999 + 1000000 / syscall.poll
                        dup 0 < over -4 != and if as Err fail-ret end
                        0 > if
                            n for j in
                                fds j 8 * + 6 + u16@ if
                                    fds j 8 * + i32@ as Fd buf DNS_MSG_SIZE + id qtype out most __dns_take
                                    let got err:Err in
                                        # (-11: nothing for us)
                                        err 0 == err DNS_E_NXDOMAIN == or if got err ret end
                                        err DNS_E_TRUNCATED == if
                                            na nl qtype sas j SOCKADDR_SIZE * + out most ms t0 elapsed_ms - dns_resolve_tcp ret
                                        end
                                        err -11 != if
                                            err why! failed 1 j shl bor failed!
                                            fds j 8 * + i32@ as Fd close ignore fds j 8 * + 0x1ffffffff !
                                        end
                                    end
                                end
                            end
                        end
                    end
                    failed 1 n shl 1 - == if why fail-ret end
                end
            end
        end
        DNS_E_TIMEOUT fail-ret
    end
end

# Sends the query to the server at sa; its pollfd gets a socket the first time, connected, so
# that it takes only what this server sends, and tells when nobody listens there.
[*, sa:ptr, pfd:ptr, query:ptr | len:int] -> [* | err:Err]
word __dns_ask_one
    let sa pfd query len in
        pfd i32@ 0 < if
            sa sockaddr_family SOCK_DGRAM SOCK_NONBLOCK bor sock_open
            dup if nip ret end drop
            let fd:Fd in
                pfd fd as int 0xffffffff band 1 32 shl bor !
                fd sa sock_connect ?ret
            end
        end
        pfd i32@ as Fd query len sock_send nip
    end
end

# An answer that came from a server: as dns_answers; -11 when it is none to this query.
[*, fd:Fd, buf:ptr, id:int, qtype:int, out:ptr | max:int] -> [*, n:int | err:Err]
word __dns_take
    let fd:Fd buf id qtype out max in
        fd buf DNS_MSG_SIZE sock_recv ?ret
        buf swap id qtype out max dns_answers
        dup DNS_E_ID == if drop -11 as Err end
    end
end

# Asks the server at sa for the name's records of qtype, waiting up to
# timeout_ms in all, in which it is asked three times while no answer comes
# (and over TCP when the answer came truncated): as
# dns_answers.  The error may be DNS_E_TIMEOUT or DNS_E_NAME, too.
[*, name_addr:ptr, name_len:int, qtype:int, sa:ptr, out:ptr, max:int | timeout_ms:int] -> [*, n:int | err:Err]
word dns_resolve_with
    let na nl qtype sa out max ms in na nl qtype sa 1 out max ms __dns_ask end
end

# ---------------------------------------------------------------------------
#  /etc/hosts
# ---------------------------------------------------------------------------

# The first index from i (below e) whose byte is not blank (blank 1), or
# is blank (blank 0); e when there is none.
[*, s:ptr, i:int, e:int | blank:int] -> [* | j:int]
word __dns_skip
    let s i e blank in
        while i e < and-if s i + u8@ __dns_blank? blank == end do
            1 i+!
        end
        i
    end
end

# The first index from i (below e) holding byte, or e.
[*, s:ptr, i:int, e:int | byte:int] -> [* | j:int]
word __dns_find_byte
    let s i e byte in
        s i + e i - byte index_of_byte
        dup 0 < if drop e else i + end
    end
end

# The IPv4 address ip (host order) as its 4 bytes in network order at addr.
[*, addr:ptr | ip:int] -> [*]
word __dns_put_ip4
    let addr ip in
        addr ip 24 shr 255 band u8!
        addr 1 + ip 16 shr 255 band u8!
        addr 2 + ip 8 shr 255 band u8!
        addr 3 + ip 255 band u8!
    end
end

# One line of hosts text, from a to le (its comment cut): when one of its
# names is the name, its address (of qtype's family) copied to dest; 1, or 0.
[*, s:ptr, a:int, le:int, na:ptr, nl:int, qtype:int | dest:ptr] -> [* | added:int]
word __dns_hosts_line
    let s a le na nl qtype dest in
        s a le 1 __dns_skip
        dup s swap le 0 __dns_skip
        0 over
        let ip0 ip1 found j in
            while j le < found 0 == and do
                s j le 1 __dns_skip
                dup s swap le 0 __dns_skip
                let k1 k2 in
                    k2 k1 > if s k1 + k2 k1 - na nl __dns_name_eq found! end
                    k2 j!
                end
            end
            found ip1 ip0 > and and-if
                qtype DNS_A == if
                    s ip0 + ip1 ip0 - ipv4_parse
                    if dest swap __dns_put_ip4 1 else drop 0 end
                else
                    qtype DNS_AAAA == and-if s ip0 + ip1 ip0 - dest ipv6_parse end
                end
            end
        end
    end
end

# The addresses that hosts-file text (an address, then its names, on each
# line; # starts a comment) gives the name for qtype: the IPv4 ones for
# DNS_A, the IPv6 ones for DNS_AAAA, up to max, copied to out as
# dns_resolve copies them (network order): how many.  Names are compared
# without regard to case.
[*, text_addr:ptr, text_len:int, name_addr:ptr, name_len:int, qtype:int, out:ptr | max:int] -> [* | n:int]
word dns_hosts_find
    0 0
    let s n na nl qtype out max i cnt in
        while i n < cnt max < and do
            s i n 10 __dns_find_byte
            let e in
                s i e 35 __dns_find_byte
                let le in
                    s i le na nl qtype
                    out cnt qtype DNS_AAAA == if 16 else 4 end * +
                    __dns_hosts_line
                    cnt+!
                end
                e 1 + i!
            end
        end
        cnt
    end
end

# dns_hosts_find over /etc/hosts, all of it (none when it cannot be read).
[*, name_addr:ptr, name_len:int, qtype:int, out:ptr | max:int] -> [* | n:int]
word dns_hosts_lookup
    # (a few bytes more: a file that grew meanwhile is read up to them)
    "/etc/hosts" file_size ignore 4096 + dup alloc
    let na nl qtype out max size buf in
        "/etc/hosts" buf size file_read_into ignore
        buf swap na nl qtype out max dns_hosts_find
        buf size free
    end
end

# The name's addresses in /etc/hosts (dns_hosts_lookup), or else what the
# nameservers of /etc/resolv.conf answer within DNS_TIMEOUT_MS.
[*, name_addr:ptr, name_len:int, qtype:int, out:ptr | max:int] -> [*, n:int | err:Err]
word dns_resolve
    let na nl qtype out max in
        na nl qtype out max dns_hosts_lookup
        dup if 0 ret end drop
        SOCKADDR_SIZE __DNS_SERVERS * halloc let sas in
            defer sas hfree end
            sas __DNS_SERVERS __dns_servers
            dup 0 == if drop sas "127.0.0.1" DNS_PORT sockaddr_ip! drop 1 end
            let n in na nl qtype sas n out max DNS_TIMEOUT_MS __dns_ask end
        end
    end
end

# A socket address for name:port in sa: an IP literal or "localhost"
# (127.0.0.1) as it is, else the name's first IPv4 address, or its first
# IPv6 address when it has no IPv4 one.  found is 0 when the name has no
# address.
[*, name_addr:ptr, name_len:int, port:int | sa:ptr] -> [*, found:bool | err:Err]
word dns_resolve_sa
    let na nl port sa in
        sa na nl port sockaddr_ip! if 1 0 ret end
        nl 9 == and-if na "localhost" memeq end if
            sa "127.0.0.1" port sockaddr_ip! 0 ret
        end
        16 halloc
        let buf in
            na nl DNS_A buf 1 dns_resolve
            over if sa buf u32@ ntohl port sockaddr_in! end
            2dup or 0 == if
                2drop na nl DNS_AAAA buf 1 dns_resolve
                over if sa buf port sockaddr_in6! end
            end
            buf hfree
        end
    end
end
