# net - TCP and UDP sockets over IPv4 and IPv6 on raw Linux syscalls
#
#   INADDR_LOOPBACK 8080 16 tcp_listen     # fd, or a negative errno
#   dup tcp_accept                         # a client's fd
#   ... read / write_all on it ...
#   sock_close
#
#   SOCKADDR_SIZE alloc                    # a socket address (either family)
#   dup "::1" 5353 sockaddr_ip! drop       # [::1]:5353 (or "127.0.0.1")
#   dup udp_bind_sa                        # a UDP socket bound there
#   ... buf len sa sock_sendto / sock_recvfrom ...
#
#   16 alloc "2001:db8::1" 2 pick ipv6_parse   # 16 bytes, and 1 when valid
#
# IPv4 addresses and ports are passed in host byte order (127.0.0.1 is
# `127 0 0 1 ipv4`, or INADDR_LOOPBACK); the words convert them.  An IPv6
# address is 16 bytes in memory, in network order.  A socket address
# (struct sockaddr_in or sockaddr_in6) takes SOCKADDR_SIZE bytes; the words
# taking one read its family.  Errors are negative errnos, as the system
# calls return them.
#
# The socket address, UDP and IPv6 words allocate (when they do) with
# alloc, so they are thread-safe; tcp_listen and tcp_connect use hma.sl's
# heap, which is not (see threads.sl).

import stdlib.sl
import linux.sl
import hma.sl
import time.sl

const INADDR_LOOPBACK 2130706433
const SOL_SOCKET 1
const SO_REUSEADDR 2
const IPPROTO_IPV6 41
const IPV6_V6ONLY 26
# sizeof(struct sockaddr_in6), room for either family
const SOCKADDR_SIZE 28
# the longest IPv6 text with its port: "[" 45 characters "]:65535"
const SOCKADDR_TEXT_SIZE 56
# the longest IPv6 text (INET6_ADDRSTRLEN, with room for a NUL)
const IPV6_TEXT_SIZE 46

#htons [* | x] -> [* | y]
# Swaps the two low bytes (16-bit host to network byte order).
word htons
    dup 255 band 8 shl swap 8 shr 255 band bor
end

#ntohs [* | x] -> [* | y]
# The same as htons: swaps the two low bytes (16-bit network to host
# byte order).
word ntohs htons end

#htonl [* | x] -> [* | y]
# Reverses the four low bytes (32-bit host to network byte order).
word htonl
    dup 255 band 24 shl
    over 8 shr 255 band 16 shl bor
    over 16 shr 255 band 8 shl bor
    swap 24 shr 255 band bor
end

#ntohl [* | x] -> [* | y]
# The same as htonl: reverses the four low bytes (32-bit network to host
# byte order).
word ntohl htonl end

#ipv4 [*, a, b, c | d] -> [* | ip]
# The address a.b.c.d in host byte order.
word ipv4
    255 band
    swap 255 band 8 shl bor
    swap 255 band 16 shl bor
    swap 255 band 24 shl bor
end

#sockaddr_in! [*, addr, ip | port] -> [*]
# Writes a 16-byte struct sockaddr_in for ip:port at addr.
word sockaddr_in!
    with sa ip port in
        AF_INET
        port @ htons 16 shl bor
        ip @ htonl 32 shl bor
        sa @ swap !
        sa @ 8 + 0 !
    end
end

#tcp_listen [*, ip, port | backlog] -> [* | fd] || [* | neg_errno]
# A TCP socket listening on ip:port, with SO_REUSEADDR set so a restarted
# server can bind the port again at once.
word tcp_listen
    with ip port backlog in
        AF_INET SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
        dup 0 >= if
            24 halloc
            with fd mem in
                mem @ 1 !
                fd @ SOL_SOCKET SO_REUSEADDR mem @ 4 syscall.setsockopt
                dup 0 >= if
                    drop
                    mem @ 8 + ip @ port @ sockaddr_in!
                    fd @ mem @ 8 + 16 syscall.bind
                end
                dup 0 >= if
                    drop
                    fd @ backlog @ syscall.listen
                end
                dup 0 >= if
                    drop fd @
                else
                    fd @ syscall.close drop
                end
                mem @ hfree
            end
        end
    end
end

#tcp_connect [*, ip | port] -> [* | fd] || [* | neg_errno]
# A TCP socket connected to ip:port.
word tcp_connect
    with ip port in
        AF_INET SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
        dup 0 >= if
            16 halloc
            with fd mem in
                mem @ ip @ port @ sockaddr_in!
                fd @ mem @ 16 syscall.connect
                dup 0 >= if
                    drop fd @
                else
                    fd @ syscall.close drop
                end
                mem @ hfree
            end
        end
    end
end

#tcp_accept [* | fd] -> [* | client_fd] || [* | neg_errno]
# Waits for the next connection on a listening socket (the new socket
# closed on exec, as every socket of this file's).
word tcp_accept
    0 0 SOCK_CLOEXEC syscall.accept4
end

#sock_close [* | fd] -> [*]
# Closes the socket fd, ignoring errors.
word sock_close
    syscall.close drop
end

# ---------------------------------------------------------------------------
#  Address text: IPv4 dotted quads and IPv6 (RFC 4291, RFC 5952)
# ---------------------------------------------------------------------------

#__hex_at [*, addr, len | i] -> [* | v]
# The hex value of the byte at index i, or -1 (past the end too).
word __hex_at
    2dup <= if drop 2drop -1 else nip + c@ hex_digit_value end
end

#__num_at [*, addr, len, i, base | max] -> [*, value | next]
# Up to max digits of base (10 or 16) from index i: their value and the
# index after them (i itself when there is no digit).
word __num_at
    with s n i base max in
        0 i @
        while
            dup i @ max @ + < if
                s @ n @ 2 pick __hex_at dup 0 >= swap base @ < and
            else 0 end
        do
            swap base @ * s @ n @ 3 pick __hex_at + swap 1 +
        end
    end
end

#ipv4_parse [*, addr | len] -> [*, ip | ok]
# Parses a dotted quad (four decimal numbers up to 255, without leading
# zeros): the address in host byte order and 1, or 0 0.
word ipv4_parse
    0 0 0 1
    with s n ip i part ok in
        while ok @ part @ 4 < and do
            s @ n @ i @ 10 3 __num_at
            with v j in
                j @ i @ == v @ 255 > or
                j @ i @ - 1 > if s @ i @ + c@ 48 == or end
                if ok 0 ! end
                ip ip @ 8 shl v @ bor !
                i j @ !
            end
            part part @ 1 + !
            ok @ part @ 4 < and if
                i @ n @ < if s @ i @ + c@ 46 == else 0 end
                if i i @ 1 + ! else ok 0 ! end
            end
        end
        ok @ i @ n @ == and
        dup if ip @ else 0 end swap
    end
end

#__v6_dotted? [*, addr, len | i] -> [* | flag]
# 1 when a '.' comes before the next ':' from index i.
word __v6_dotted?
    with s n i in
        0
        while i @ n @ < if s @ i @ + c@ 58 != else 0 end do
            s @ i @ + c@ 46 == if drop 1 end
            i i @ 1 + !
        end
    end
end

#ipv6_parse [*, addr, len | out] -> [* | ok]
# Parses an IPv6 address in text form into 16 bytes at out (network
# order): eight groups of up to four hex digits, one "::" standing for a
# run of zero groups, and the last 32 bits possibly a dotted quad (as in
# ::ffff:192.0.2.1).  1, or 0 when the text is not an address (out is
# then undefined).
word ipv6_parse
    with s n out in
        out @ 16 memzero
        0 0 -1 1
        with i cnt gap ok in
            n @ 2 >= if
                s @ c@ 58 == s @ 1 + c@ 58 == and if gap 0 ! i 2 ! end
            end
            n @ 0 > if
                s @ c@ 58 == i @ 0 == and if ok 0 ! end
            else
                ok 0 !
            end
            while ok @ i @ n @ < and do
                cnt @ 8 >= if ok 0 ! else
                s @ n @ i @ __v6_dotted? if
                    s @ i @ + n @ i @ - ipv4_parse
                    cnt @ 6 <= and 0 == if drop ok 0 ! else
                        out @ cnt @ 2 * + over 16 shr be16!
                        out @ cnt @ 2 * + 2 + swap be16!
                        cnt cnt @ 2 + !
                        i n @ !
                    end
                else
                    s @ n @ i @ 16 4 __num_at
                    with v j in
                        j @ i @ == if ok 0 ! else
                            out @ cnt @ 2 * + v @ be16!
                            cnt cnt @ 1 + !
                            i j @ !
                            i @ n @ < if
                                s @ i @ + c@ 58 != if ok 0 ! else
                                    i i @ 1 + !
                                    i @ n @ < if s @ i @ + c@ 58 == else 0 end if
                                        gap @ 0 >= if ok 0 ! end
                                        gap cnt @ !
                                        i i @ 1 + !
                                    else
                                        i @ n @ == if ok 0 ! end
                                    end
                                end
                            end
                        end
                    end
                end
                end
            end
            gap @ 0 < if
                ok @ cnt @ 8 == and
            else
                ok @ cnt @ 7 <= and dup if
                    # move the groups after the gap to the end
                    cnt @ gap @ - 2 *
                    with tail in
                        out @ 16 + tail @ - out @ gap @ 2 * + tail @ memmove
                        out @ gap @ 2 * + 16 gap @ 2 * - tail @ - memzero
                    end
                end
            end
        end
    end
end

#__put_ipv4 [*, p | ip] -> [* | next]
# Writes ip (host byte order) as a dotted quad at p.
word __put_ipv4
    with ip in
        ip @ 24 shr 255 band 10 0 uint>buf dup 46 c! 1 +
        ip @ 16 shr 255 band 10 0 uint>buf dup 46 c! 1 +
        ip @ 8 shr 255 band 10 0 uint>buf dup 46 c! 1 +
        ip @ 255 band 10 0 uint>buf
    end
end

#ipv4_format [*, ip | buf] -> [*, addr | len]
# The dotted quad of ip (host byte order), written to buf (16 bytes).
word ipv4_format
    dup rot __put_ipv4 over -
end

#__v6_zero_run [* | a] -> [*, start | len]
# The first longest run of zero groups in the 16-byte address at a, when
# it is at least two groups long; else -1 0.
word __v6_zero_run
    -1 0 -1 0 0
    with a bs bl cs cl k in
        while k @ 8 < do
            a @ k @ 2 * + be16@ 0 == if
                cs @ 0 < if cs k @ ! end
                cl cl @ 1 + !
                cl @ bl @ > if bs cs @ ! bl cl @ ! end
            else
                cs -1 ! cl 0 !
            end
            k k @ 1 + !
        end
        bl @ 2 < if -1 0 else bs @ bl @ end
    end
end

#__v6_mapped? [* | a] -> [* | flag]
# 1 for an IPv4-mapped address (::ffff:a.b.c.d).
word __v6_mapped?
    dup @ 0 == over 8 + c@ 0 == and over 9 + c@ 0 == and
    over 10 + c@ 255 == and swap 11 + c@ 255 == and
end

#ipv6_format [*, a | buf] -> [*, addr | len]
# The text of the 16-byte address at a, as RFC 5952 recommends: lowercase
# hex without leading zeros, the first longest run of two or more zero
# groups written "::", and an IPv4-mapped address as ::ffff:a.b.c.d.
# Written to buf (IPV6_TEXT_SIZE bytes).
word ipv6_format
    with a buf in
        a @ __v6_mapped? if
            buf @ "::ffff:" memcpy +
            a @ 12 + @ 4294967295 band ntohl __put_ipv4
        else
            a @ __v6_zero_run
            with bs bl in
                buf @ 0
                while dup 8 < do
                    dup bs @ == if
                        swap dup 58 c! 1 + dup 58 c! 1 + swap
                        bl @ +
                    else
                        dup 0 > over bs @ bl @ + != and if
                            swap dup 58 c! 1 + swap
                        end
                        swap over a @ swap 2 * + be16@ 16 0 uint>buf swap
                        1 +
                    end
                end
                drop
            end
        end
        buf @ swap over -
    end
end

# ---------------------------------------------------------------------------
#  Socket addresses of either family
# ---------------------------------------------------------------------------

#sockaddr_in6! [*, sa, ip6 | port] -> [*]
# Writes a 28-byte struct sockaddr_in6 for [ip6]:port at sa (ip6: the
# address of 16 bytes).
word sockaddr_in6!
    with sa ip6 port in
        sa @ SOCKADDR_SIZE memzero
        sa @ AF_INET6 port @ htons 16 shl bor !
        sa @ 8 + ip6 @ 16 memcpy 2drop
    end
end

#sockaddr_family [* | sa] -> [* | family]
# AF_INET or AF_INET6.
word sockaddr_family @ 65535 band end

#sockaddr_port [* | sa] -> [* | port]
# The port of a socket address of either family (host byte order).
word sockaddr_port 2 + be16@ end

#sockaddr_set_port [*, sa | port] -> [*]
# Changes the port of a socket address of either family.
word sockaddr_set_port swap 2 + swap be16! end

#sockaddr_len [* | sa] -> [* | len]
# The size of the address: 28 for IPv6, else 16.
word sockaddr_len sockaddr_family AF_INET6 == if 28 else 16 end end

#sockaddr_ip4 [* | sa] -> [* | ip]
# The IPv4 address of an AF_INET socket address (host byte order).
word sockaddr_ip4 4 + @ 4294967295 band ntohl end

#sockaddr_ip6 [* | sa] -> [* | addr]
# The address of the 16 bytes of an AF_INET6 socket address.
word sockaddr_ip6 8 + end

#sockaddr_ip! [*, sa, text_addr, text_len | port] -> [* | ok]
# A socket address from an IPv4 or IPv6 address in text form and a port:
# 1, or 0 when the text is neither.
word sockaddr_ip!
    with sa ta tl port in
        ta @ tl @ ipv4_parse if
            sa @ swap port @ sockaddr_in!
            sa @ 16 + 0 !
            sa @ 20 + 0 !
            1
        else
            drop
            ta @ tl @ sa @ 8 + ipv6_parse if
                sa @ AF_INET6 port @ htons 16 shl bor !
                sa @ 24 + 4 memzero
                1
            else
                0
            end
        end
    end
end

#sockaddr_equal? [*, sa | sb] -> [* | flag]
# 1 when two socket addresses have the same family, address and port.
word sockaddr_equal?
    with a b in
        a @ sockaddr_family b @ sockaddr_family == if
            a @ sockaddr_family AF_INET6 == if
                a @ 2 + b @ 2 + 2 memeq a @ 8 + b @ 8 + 16 memeq and
            else
                a @ 2 + b @ 2 + 6 memeq
            end
        else
            0
        end
    end
end

#sockaddr_format [*, sa | buf] -> [*, addr | len]
# "a.b.c.d:port" or "[ipv6]:port", written to buf (SOCKADDR_TEXT_SIZE
# bytes).
word sockaddr_format
    with sa buf in
        sa @ sockaddr_family AF_INET6 == if
            buf @ 91 c!
            sa @ 8 + buf @ 1 + ipv6_format + dup 93 c! 1 +
        else
            sa @ sockaddr_ip4 buf @ ipv4_format +
        end
        dup 58 c! 1 +
        sa @ sockaddr_port 10 0 uint>buf
        buf @ swap over -
    end
end

# ---------------------------------------------------------------------------
#  Sockets of either family, and UDP
# ---------------------------------------------------------------------------

#sock_open [*, family | type] -> [* | fd] || [* | neg_errno]
# A socket: AF_INET or AF_INET6, SOCK_STREAM or SOCK_DGRAM (closed on exec:
# a program started from this one does not inherit it).
word sock_open SOCK_CLOEXEC bor 0 syscall.socket end

#sock_bind [*, fd | sa] -> [* | res]
# Binds the socket to the address (port 0: one the kernel picks): 0 or a
# negative errno.
word sock_bind dup sockaddr_len syscall.bind end

#sock_connect [*, fd | sa] -> [* | res]
# Connects the socket to the address (for UDP: sets where sock_send goes
# and from where it receives): 0 or a negative errno.
word sock_connect dup sockaddr_len syscall.connect end

#sock_listen [*, fd | backlog] -> [* | res]
# Makes the socket accept connections, queueing up to backlog of them:
# 0 or a negative errno.
word sock_listen syscall.listen end

#sock_setopt [*, fd, level, option | value] -> [* | res]
# setsockopt with an int value (SOL_SOCKET SO_REUSEADDR 1, IPPROTO_IPV6
# IPV6_V6ONLY 1, ...): 0 or a negative errno.
:asm sock_setopt {
    mov rax, [r12]              ; value
    mov rdx, [r12 + 8]          ; option
    mov rsi, [r12 + 16]         ; level
    mov rdi, [r12 + 24]         ; fd
    add r12, 24
    sub rsp, 16
    mov [rsp], eax
    mov r10, rsp
    mov r8d, 4
    mov eax, 54                 ; setsockopt
    syscall
    add rsp, 16
    mov [r12], rax
}
;

#sock_sendto [*, fd, buf, len | sa] -> [* | n] || [* | neg_errno]
# Sends a datagram to the address (sa 0: to the connected peer).  A peer
# that closed its end gives -EPIPE (-32), not the SIGPIPE that would end
# the program (MSG_NOSIGNAL).
word sock_sendto
    with fd buf len sa in
        fd @ buf @ len @ 16384 sa @
        sa @ if sa @ sockaddr_len else 0 end
        syscall.sendto
    end
end

#sock_send [*, fd, buf | len] -> [* | n] || [* | neg_errno]
# Sends on a connected socket.
word sock_send 0 sock_sendto end

#sock_recvfrom [*, fd, buf, len | sa] -> [* | n] || [* | neg_errno]
# Receives a datagram (waiting for one) into buf: its length, with the
# sender's address written to sa (SOCKADDR_SIZE bytes; 0: not wanted).
:asm sock_recvfrom {
    mov r8, [r12]               ; sa or 0
    mov rdx, [r12 + 8]          ; len
    mov rsi, [r12 + 16]         ; buf
    mov rdi, [r12 + 24]         ; fd
    add r12, 24
    sub rsp, 16
    mov qword [rsp], 28         ; the room at sa
    xor r9d, r9d
    test r8, r8
    jz .call
    mov r9, rsp
.call:
    xor r10d, r10d              ; no flags
    mov eax, 45                 ; recvfrom
    syscall
    add rsp, 16
    mov [r12], rax
}
;

#sock_recv [*, fd, buf | len] -> [* | n] || [* | neg_errno]
# Receives from a socket, not asking for the sender.
word sock_recv 0 sock_recvfrom end

#__sock_name [*, fd, sa | nr] -> [* | res]
# getsockname (51) or getpeername (52) into sa.
:asm __sock_name {
    mov rax, [r12]              ; the system call
    mov rsi, [r12 + 8]          ; sa
    mov rdi, [r12 + 16]         ; fd
    add r12, 16
    sub rsp, 16
    mov qword [rsp], 28
    mov rdx, rsp
    syscall
    add rsp, 16
    mov [r12], rax
}
;

#sock_name [*, fd | sa] -> [* | res]
# The socket's own address, written to sa (SOCKADDR_SIZE bytes): 0 or a
# negative errno.
word sock_name 51 __sock_name end

#sock_peer [*, fd | sa] -> [* | res]
# The address of a connected socket's peer, written to sa.
word sock_peer 52 __sock_name end

#sock_local_port [* | fd] -> [* | port] || [* | neg_errno]
# The port the socket is bound to (the one the kernel picked for port 0).
word sock_local_port
    SOCKADDR_SIZE alloc
    with fd sa in
        fd @ sa @ sock_name
        dup 0 >= if drop sa @ sockaddr_port end
        sa @ SOCKADDR_SIZE free
    end
end

#sock_wait [*, fd, events | timeout_ms] -> [* | revents] || [* | neg_errno]
# poll() on one descriptor (events: 1 readable, 4 writable; timeout -1:
# no limit): the events that happened (8 error, 16 hang-up), 0 when the
# time ran out.
:asm sock_wait {
    mov rdx, [r12]              ; timeout
    mov rax, [r12 + 8]          ; events
    mov rcx, [r12 + 16]         ; fd
    add r12, 16
    sub rsp, 16
    mov [rsp], ecx
    mov [rsp + 4], ax
    mov word [rsp + 6], 0
    mov rdi, rsp
    mov esi, 1
    mov eax, 7                  ; poll
    syscall
    test rax, rax
    jle .result                 ; the timeout (0) or an error
    movzx eax, word [rsp + 6]
.result:
    add rsp, 16
    mov [r12], rax
}
;

#sock_readable? [*, fd | timeout_ms] -> [* | flag]
# 1 when data (or an end of input) can be read within timeout_ms.
word sock_readable? 1 swap sock_wait 0 > end

#socketpair [* | type] -> [*, fd1 | fd2]
# Two connected Unix-domain sockets of the type (SOCK_STREAM or
# SOCK_DGRAM, with SOCK_CLOEXEC bor to close them on exec): what is
# written to one is read from the other.  On failure both are the
# negative errno.
word socketpair
    0 with type fds in
        AF_UNIX type @ 0 fds syscall.socketpair
        dup 0 < if dup ret end
        drop fds @ 4294967295 band fds @ 32 shr
    end
end

#sock_send_all [*, fd, buf | len] -> [* | res]
# Sends all len bytes on the connected socket fd, as many sends as it
# takes: len, or a negative errno (-32, EPIPE, when nothing more could be
# sent).
word sock_send_all
    0 0
    with fd buf n sent res in
        while sent @ n @ < res @ 0 == and do
            fd @ buf @ sent @ + n @ sent @ - sock_send
            dup 0 > if sent swap sent @ + ! else
                dup 0 == if drop -32 end res swap !
            end
        end
        res @ 0 < if res @ else n @ end
    end
end

#sock_recv_exact [*, fd, buf, len | timeout_ms] -> [* | res]
# Reads len bytes from the socket fd into buf, waiting up to timeout_ms in
# all (-1: no limit): len; fewer when the connection closed first; -110
# (ETIMEDOUT) when the time ran out; or a negative errno.
word sock_recv_exact
    monotonic_ns 0 0
    with fd buf n ms t0 got res in
        while got @ n @ < res @ 0 == and do
            ms @ 0 < if -1 else ms @ t0 @ elapsed_ms - end
            dup 0 < ms @ 0 >= and if drop 0 end
            ms @ 0 >= over 0 == and if drop res -110 ! else
                fd @ swap sock_readable? 0 == if res -110 ! else
                    fd @ buf @ got @ + n @ got @ - sock_recv
                    dup 0 > if got swap got @ + ! else
                        dup 0 == if drop 1 end res swap !      # 1: closed
                    end
                end
            end
        end
        res @ 0 < if res @ else res @ 0 > if got @ else n @ end end
    end
end

#__sock_bound [*, sa, type | backlog] -> [* | fd] || [* | neg_errno]
# A socket of sa's family bound to sa (with SO_REUSEADDR for SOCK_STREAM),
# listening with backlog when that is not negative.
word __sock_bound
    with sa type backlog in
        sa @ sockaddr_family type @ sock_open
        dup 0 >= if
            with fd in
                type @ SOCK_STREAM == if
                    fd @ SOL_SOCKET SO_REUSEADDR 1 sock_setopt drop
                end
                fd @ sa @ sock_bind
                dup 0 >= backlog @ 0 >= and if
                    drop fd @ backlog @ sock_listen
                end
                dup 0 >= if
                    drop fd @
                else
                    fd @ syscall.close drop
                end
            end
        end
    end
end

#udp_bind_sa [* | sa] -> [* | fd] || [* | neg_errno]
# A UDP socket bound to the address.
word udp_bind_sa SOCK_DGRAM -1 __sock_bound end

#tcp_listen_sa [*, sa | backlog] -> [* | fd] || [* | neg_errno]
# tcp_listen for a socket address of either family.
word tcp_listen_sa SOCK_STREAM swap __sock_bound end

#tcp_connect_sa [* | sa] -> [* | fd] || [* | neg_errno]
# tcp_connect for a socket address of either family.
word tcp_connect_sa
    with sa in
        sa @ sockaddr_family SOCK_STREAM sock_open
        dup 0 >= if
            with fd in
                fd @ sa @ sock_connect
                dup 0 >= if drop fd @ else fd @ syscall.close drop end
            end
        end
    end
end

#udp_bind [*, ip | port] -> [* | fd] || [* | neg_errno]
# A UDP socket bound to ip:port (IPv4, host byte order; port 0: any).
word udp_bind
    SOCKADDR_SIZE alloc
    with ip port sa in
        sa @ ip @ port @ sockaddr_in!
        sa @ udp_bind_sa
        sa @ SOCKADDR_SIZE free
    end
end

#udp6_bind [*, ip6 | port] -> [* | fd] || [* | neg_errno]
# A UDP socket bound to [ip6]:port (ip6: the address of 16 bytes).
word udp6_bind
    SOCKADDR_SIZE alloc
    with ip6 port sa in
        sa @ ip6 @ port @ sockaddr_in6!
        sa @ udp_bind_sa
        sa @ SOCKADDR_SIZE free
    end
end

#tcp6_listen [*, ip6, port | backlog] -> [* | fd] || [* | neg_errno]
# A TCP socket listening on [ip6]:port.
word tcp6_listen
    SOCKADDR_SIZE alloc
    with ip6 port backlog sa in
        sa @ ip6 @ port @ sockaddr_in6!
        sa @ backlog @ tcp_listen_sa
        sa @ SOCKADDR_SIZE free
    end
end

#tcp6_connect [*, ip6 | port] -> [* | fd] || [* | neg_errno]
# A TCP socket connected to [ip6]:port.
word tcp6_connect
    SOCKADDR_SIZE alloc
    with ip6 port sa in
        sa @ ip6 @ port @ sockaddr_in6!
        sa @ tcp_connect_sa
        sa @ SOCKADDR_SIZE free
    end
end

const SOL_TCP 6
const TCP_NODELAY 1
const SO_RCVTIMEO 20
const SO_SNDTIMEO 21
const SHUT_RD 0
const SHUT_WR 1
const SHUT_RDWR 2

#__unix_sa [*, path_addr | path_len] -> [* | sa]
# A sockaddr_un for the path in a new 112-byte block (free it with
# hfree), or 0 for a path of 108 bytes or more.
word __unix_sa
    dup 108 >= if 2drop 0 ret end
    112 halloc dup 112 memzero
    dup AF_UNIX u16!
    with a n sa in
        sa @ 2 + a @ n @ memcpy 2drop
        sa @
    end
end

#unix_listen [*, path_addr, path_len | backlog] -> [* | fd] || [* | neg_errno]
# A Unix stream socket bound to the path (which must not exist yet) and
# listening with backlog: its descriptor, or a negative errno (-36 for a
# path of 108 bytes or more).
word unix_listen
    with a n backlog in
        a @ n @ __unix_sa dup 0 == if drop -36 ret end
        with sa in
            AF_UNIX SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
            dup 0 >= if
                with fd in
                    fd @ sa @ n @ 3 + syscall.bind
                    dup 0 >= if drop fd @ backlog @ sock_listen end
                    dup 0 >= if drop fd @ else fd @ syscall.close drop end
                end
            end
            sa @ hfree
        end
    end
end

#unix_connect [*, path_addr | path_len] -> [* | fd] || [* | neg_errno]
# A Unix stream socket connected to the path: its descriptor, or a
# negative errno.
word unix_connect
    with a n in
        a @ n @ __unix_sa dup 0 == if drop -36 ret end
        with sa in
            AF_UNIX SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
            dup 0 >= if
                with fd in
                    fd @ sa @ n @ 3 + syscall.connect
                    dup 0 >= if drop fd @ else fd @ syscall.close drop end
                end
            end
            sa @ hfree
        end
    end
end

#sock_set_timeout [*, fd | ms] -> [* | res]
# A time limit for each receive and send on the socket (0: none): a call
# that waits longer fails with -11 (EAGAIN).  0 or a negative errno.
word sock_set_timeout
    16 alloc
    with fd ms tv in
        tv @ ms @ 1000 / !
        tv @ 8 + ms @ 1000 % 1000 * !
        fd @ SOL_SOCKET SO_RCVTIMEO tv @ 16 syscall.setsockopt
        dup 0 >= if
            drop fd @ SOL_SOCKET SO_SNDTIMEO tv @ 16 syscall.setsockopt
        end
        tv @ 16 free
    end
end

#tcp_nodelay [*, fd | flag] -> [* | res]
# Turns Nagle's algorithm off (flag 1: small writes go out at once) or on.
word tcp_nodelay
    0 != >r SOL_TCP TCP_NODELAY r> sock_setopt
end

#sock_shutdown [*, fd | how] -> [* | res]
# Ends the reading (SHUT_RD), the writing (SHUT_WR: the peer reads the
# end) or both (SHUT_RDWR) of a connection: 0 or a negative errno.
word sock_shutdown syscall.shutdown end
