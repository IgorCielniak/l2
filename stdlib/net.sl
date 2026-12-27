# net - TCP and UDP sockets over IPv4 and IPv6 on raw Linux syscalls
#
#   INADDR_LOOPBACK 8080 4096 tcp_listen     # fd, or a negative errno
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

#htons [* | x:int] -> [* | y:int]
# Swaps the two low bytes (16-bit host to network byte order).
word htons
    dup 255 band 8 shl swap 8 shr 255 band bor
end

#ntohs [* | x:int] -> [* | y:int]
# The same as htons: swaps the two low bytes (16-bit network to host
# byte order).
word ntohs htons end

#htonl [* | x:int] -> [* | y:int]
# Reverses the four low bytes (32-bit host to network byte order).
word htonl
    dup 255 band 24 shl
    over 8 shr 255 band 16 shl bor
    over 16 shr 255 band 8 shl bor
    swap 24 shr 255 band bor
end

#ntohl [* | x:int] -> [* | y:int]
# The same as htonl: reverses the four low bytes (32-bit network to host
# byte order).
word ntohl htonl end

#ipv4 [*, a:int, b:int, c:int | d:int] -> [* | ip:int]
# The address a.b.c.d in host byte order.
word ipv4
    255 band
    swap 255 band 8 shl bor
    swap 255 band 16 shl bor
    swap 255 band 24 shl bor
end

#sockaddr_in! [*, addr:ptr, ip:int | port:int] -> [*]
# Writes a 16-byte struct sockaddr_in for ip:port at addr.
word sockaddr_in!
    let sa ip port in
        AF_INET
        port htons 16 shl bor
        ip htonl 32 shl bor
        sa swap !
        sa 8 + 0 !
    end
end

#tcp_listen [*, ip:int, port:int | backlog:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A TCP socket listening on ip:port, with SO_REUSEADDR set so a restarted
# server can bind the port again at once.  backlog: how many clients may wait to
# be accepted (at most /proc/sys/net/core/somaxconn, 4096).  One more has to try
# again, a second later: a server takes 4096.
word tcp_listen
    let ip port backlog in
        AF_INET SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
        dup 0 >= if
            24 halloc
            let fd mem in
                mem 1 !
                fd SOL_SOCKET SO_REUSEADDR mem 4 syscall.setsockopt
                dup 0 >= if
                    drop
                    mem 8 + ip port sockaddr_in!
                    fd mem 8 + 16 syscall.bind
                end
                dup 0 >= if
                    drop
                    fd backlog syscall.listen
                end
                dup 0 >= if
                    drop fd
                else
                    fd syscall.close drop
                end
                mem hfree
            end
        end
    end
end
must-use

#tcp_connect [*, ip:int | port:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A TCP socket connected to ip:port.
word tcp_connect
    let ip port in
        AF_INET SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
        dup 0 >= if
            16 halloc
            let fd mem in
                mem ip port sockaddr_in!
                fd mem 16 syscall.connect
                dup 0 >= if
                    drop fd
                else
                    fd syscall.close drop
                end
                mem hfree
            end
        end
    end
end
must-use

#tcp_accept [* | fd:Fd] -> [* | client_fd:Fd] || [* | neg_errno:int]
# Waits for the next connection on a listening socket (the new socket
# closed on exec, as every socket of this file's).
word tcp_accept
    0 0 SOCK_CLOEXEC syscall.accept4
end
must-use

#sock_close [* | fd:Fd] -> [*]
# Closes the socket fd, ignoring errors.
word sock_close
    close ignore
end

# ---------------------------------------------------------------------------
#  Address text: IPv4 dotted quads and IPv6 (RFC 4291, RFC 5952)
# ---------------------------------------------------------------------------

#_hex_at [*, addr:ptr, len:int | i:int] -> [* | v:int]
# The hex value of the byte at index i, or -1 (past the end too).
word _hex_at
    2dup <= if drop 2drop -1 else nip + u8@ hex_digit_value end
end

#__num_at [*, addr:ptr, len:int, i:int, base:int | max:int] -> [*, value:int | next:int]
# Up to max digits of base (10 or 16) from index i: their value and the
# index after them (i itself when there is no digit).
word __num_at
    let s n i base max in
        0 i
        while
            dup i max + < if
                s n 2 pick _hex_at dup 0 >= swap base < and
            else 0 end
        do
            swap base * s n 3 pick _hex_at + swap 1 +
        end
    end
end

#ipv4_parse [*, addr:ptr | len:int] -> [*, ip:int | ok:flag]
# Parses a dotted quad (four decimal numbers up to 255, without leading
# zeros): the address in host byte order and 1, or 0 0.
word ipv4_parse
    0 0 0 1
    with s n ip i part ok in
        while ok @ part @ 4 < and do
            s @ n @ i @ 10 3 __num_at
            let v j in
                j i @ == v 255 > or
                j i @ - 1 > if s @ i @ + u8@ 48 == or end
                if ok 0 ! end
                ip ip @ 8 shl v bor !
                i j !
            end
            part part @ 1 + !
            ok @ part @ 4 < and if
                i @ n @ < if s @ i @ + u8@ 46 == else 0 end
                if i i @ 1 + ! else ok 0 ! end
            end
        end
        ok @ i @ n @ == and
        dup if ip @ else 0 end swap
    end
end

#__v6_dotted? [*, addr:ptr, len:int | i:int] -> [* | flag:flag]
# 1 when a '.' comes before the next ':' from index i.
word __v6_dotted?
    with s n i in
        0
        while i @ n @ < if s @ i @ + u8@ 58 != else 0 end do
            s @ i @ + u8@ 46 == if drop 1 end
            i i @ 1 + !
        end
    end
end

#ipv6_parse [*, addr:ptr, len:int | out:ptr] -> [* | ok:flag]
# Parses an IPv6 address in text form into 16 bytes at out (network
# order): eight groups of up to four hex digits, one "::" standing for a
# run of zero groups, and the last 32 bits possibly a dotted quad (as in
# ::ffff:192.0.2.1).  1, or 0 when the text is not an address (out is
# then undefined).
word ipv6_parse
    let s n out in
        out 16 memzero
        0 0 -1 1
        with i cnt gap ok in
            n 2 >= if
                s u8@ 58 == s 1 + u8@ 58 == and if gap 0 ! i 2 ! end
            end
            n 0 > if
                s u8@ 58 == i @ 0 == and if ok 0 ! end
            else
                ok 0 !
            end
            while ok @ i @ n < and do
                cnt @ 8 >= if ok 0 ! else
                s n i @ __v6_dotted? if
                    s i @ + n i @ - ipv4_parse
                    cnt @ 6 <= and 0 == if drop ok 0 ! else
                        out cnt @ 2 * + over 16 shr be16!
                        out cnt @ 2 * + 2 + swap be16!
                        cnt cnt @ 2 + !
                        i n !
                    end
                else
                    s n i @ 16 4 __num_at
                    let v j in
                        j i @ == if ok 0 ! else
                            out cnt @ 2 * + v be16!
                            cnt cnt @ 1 + !
                            i j !
                            i @ n < if
                                s i @ + u8@ 58 != if ok 0 ! else
                                    i i @ 1 + !
                                    i @ n < if s i @ + u8@ 58 == else 0 end if
                                        gap @ 0 >= if ok 0 ! end
                                        gap cnt @ !
                                        i i @ 1 + !
                                    else
                                        i @ n == if ok 0 ! end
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
                    let tail in
                        out 16 + tail - out gap @ 2 * + tail memmove
                        out gap @ 2 * + 16 gap @ 2 * - tail - memzero
                    end
                end
            end
        end
    end
end

#__put_ipv4 [*, p:ptr | ip:int] -> [* | next:ptr]
# Writes ip (host byte order) as a dotted quad at p.
word __put_ipv4
    let ip in
        ip 24 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 16 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 8 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 255 band 10 0 uint>buf
    end
end

#ipv4_format [*, ip:int | buf:ptr] -> [*, addr:ptr | len:int]
# The dotted quad of ip (host byte order), written to buf (16 bytes).
word ipv4_format
    dup rot __put_ipv4 over -
end

#__v6_zero_run [* | a:ptr] -> [*, start:int | len:int]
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

#__v6_mapped? [* | a:ptr] -> [* | flag:flag]
# 1 for an IPv4-mapped address (::ffff:a.b.c.d).
word __v6_mapped?
    dup @ 0 == over 8 + u8@ 0 == and over 9 + u8@ 0 == and
    over 10 + u8@ 255 == and swap 11 + u8@ 255 == and
end

#ipv6_format [*, a:ptr | buf:ptr] -> [*, addr:ptr | len:int]
# The text of the 16-byte address at a, as RFC 5952 recommends: lowercase
# hex without leading zeros, the first longest run of two or more zero
# groups written "::", and an IPv4-mapped address as ::ffff:a.b.c.d.
# Written to buf (IPV6_TEXT_SIZE bytes).
word ipv6_format
    let a buf in
        a __v6_mapped? if
            buf "::ffff:" memcpy +
            a 12 + u32@ ntohl __put_ipv4
        else
            a __v6_zero_run
            let bs bl in
                buf 0
                while dup 8 < do
                    dup bs == if
                        swap dup 58 u8! 1 + dup 58 u8! 1 + swap
                        bl +
                    else
                        dup 0 > over bs bl + != and if
                            swap dup 58 u8! 1 + swap
                        end
                        swap over a swap 2 * + be16@ 16 0 uint>buf swap
                        1 +
                    end
                end
                drop
            end
        end
        buf swap over -
    end
end

# ---------------------------------------------------------------------------
#  Socket addresses of either family
# ---------------------------------------------------------------------------

#sockaddr_in6! [*, sa:ptr, ip6:ptr | port:int] -> [*]
# Writes a 28-byte struct sockaddr_in6 for [ip6]:port at sa (ip6: the
# address of 16 bytes).
word sockaddr_in6!
    let sa ip6 port in
        sa SOCKADDR_SIZE memzero
        sa AF_INET6 port htons 16 shl bor !
        sa 8 + ip6 16 memcpy 2drop
    end
end

#sockaddr_family [* | sa:ptr] -> [* | family:int]
# AF_INET or AF_INET6.
word sockaddr_family @ 65535 band end

#sockaddr_port [* | sa:ptr] -> [* | port:int]
# The port of a socket address of either family (host byte order).
word sockaddr_port 2 + be16@ end

#sockaddr_set_port [*, sa:ptr | port:int] -> [*]
# Changes the port of a socket address of either family.
word sockaddr_set_port swap 2 + swap be16! end

#sockaddr_len [* | sa:ptr] -> [* | len:int]
# The size of the address: 28 for IPv6, else 16.
word sockaddr_len sockaddr_family AF_INET6 == if 28 else 16 end end

#sockaddr_ip4 [* | sa:ptr] -> [* | ip:int]
# The IPv4 address of an AF_INET socket address (host byte order).
word sockaddr_ip4 4 + u32@ ntohl end

#sockaddr_ip6 [* | sa:ptr] -> [* | addr:ptr]
# The address of the 16 bytes of an AF_INET6 socket address.
word sockaddr_ip6 8 + end

#sockaddr_ip! [*, sa:ptr, text_addr:ptr, text_len:int | port:int] -> [* | ok:flag]
# A socket address from an IPv4 or IPv6 address in text form and a port:
# 1, or 0 when the text is neither.
word sockaddr_ip!
    let sa ta tl port in
        ta tl ipv4_parse if
            sa swap port sockaddr_in!
            sa 16 + 0 !
            sa 20 + 0 !
            1
        else
            drop
            ta tl sa 8 + ipv6_parse if
                sa AF_INET6 port htons 16 shl bor !
                sa 24 + 4 memzero
                1
            else
                0
            end
        end
    end
end

#sockaddr_equal? [*, sa:ptr | sb:ptr] -> [* | flag:flag]
# 1 when two socket addresses have the same family, address and port.
word sockaddr_equal?
    let a b in
        a sockaddr_family b sockaddr_family == if
            a sockaddr_family AF_INET6 == if
                a 2 + b 2 + 2 memeq a 8 + b 8 + 16 memeq and
            else
                a 2 + b 2 + 6 memeq
            end
        else
            0
        end
    end
end

#sockaddr_format [*, sa:ptr | buf:ptr] -> [*, addr:ptr | len:int]
# "a.b.c.d:port" or "[ipv6]:port", written to buf (SOCKADDR_TEXT_SIZE
# bytes).
word sockaddr_format
    let sa buf in
        sa sockaddr_family AF_INET6 == if
            buf 91 u8!
            sa 8 + buf 1 + ipv6_format + dup 93 u8! 1 +
        else
            sa sockaddr_ip4 buf ipv4_format +
        end
        dup 58 u8! 1 +
        sa sockaddr_port 10 0 uint>buf
        buf swap over -
    end
end

# ---------------------------------------------------------------------------
#  Sockets of either family, and UDP
# ---------------------------------------------------------------------------

#sock_open [*, family:int | type:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A socket: AF_INET or AF_INET6, SOCK_STREAM or SOCK_DGRAM (closed on exec:
# a program started from this one does not inherit it).
word sock_open SOCK_CLOEXEC bor 0 syscall.socket end
must-use

#sock_bind [*, fd:Fd | sa:ptr] -> [* | res:int]
# Binds the socket to the address (port 0: one the kernel picks): 0 or a
# negative errno.
word sock_bind dup sockaddr_len syscall.bind end
must-use

#sock_connect [*, fd:Fd | sa:ptr] -> [* | res:int]
# Connects the socket to the address (for UDP: sets where sock_send goes
# and from where it receives): 0 or a negative errno.
word sock_connect dup sockaddr_len syscall.connect end
must-use

#sock_listen [*, fd:Fd | backlog:int] -> [* | res:int]
# Makes the socket accept connections, queueing up to backlog of them:
# 0 or a negative errno.
word sock_listen syscall.listen end
must-use

#sock_setopt [*, fd:Fd, level:int, option:int | value:int] -> [* | res:int]
# setsockopt with an int value (SOL_SOCKET SO_REUSEADDR 1, IPPROTO_IPV6
# IPV6_V6ONLY 1, ...): 0 or a negative errno.
:asm sock_setopt [*, fd:Fd:rdi, level:int:rsi, option:int:rdx | value:int:rax] -> [* | res:int:rax] {
    sub rsp, 16
    mov [rsp], eax
    mov r10, rsp
    mov r8d, 4
    mov eax, 54                 ; setsockopt
    syscall
    add rsp, 16
}
;
must-use

#sock_sendto [*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [* | n:int] || [* | neg_errno:int]
# Sends a datagram to the address (sa 0: to the connected peer).  A peer
# that closed its end gives -EPIPE (-32), not the SIGPIPE that would end
# the program (MSG_NOSIGNAL).
word sock_sendto
    let fd buf len sa in
        fd buf len 16384 sa
        sa if sa sockaddr_len else 0 end
        syscall.sendto
    end
end
must-use

#sock_send [*, fd:Fd, buf:ptr | len:int] -> [* | n:int] || [* | neg_errno:int]
# Sends on a connected socket.
word sock_send 0 sock_sendto end
must-use

#sock_recvfrom [*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [* | n:int] || [* | neg_errno:int]
# Receives a datagram (waiting for one) into buf: its length, with the
# sender's address written to sa (SOCKADDR_SIZE bytes; 0: not wanted).
:asm sock_recvfrom [*, fd:Fd:rdi, buf:ptr:rsi, len:int:rdx | sa:ptr:r8] -> [* | n:int:rax] {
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
}
;
must-use

#sock_recv [*, fd:Fd, buf:ptr | len:int] -> [* | n:int] || [* | neg_errno:int]
# Receives from a socket, not asking for the sender.
word sock_recv 0 sock_recvfrom end
must-use

#__sock_name [*, fd:Fd, sa:ptr | nr:int] -> [* | res:int]
# getsockname (51) or getpeername (52) into sa.
:asm __sock_name [*, fd:Fd:rdi, sa:ptr:rsi | nr:int:rax] -> [* | res:int:rax] {
    sub rsp, 16
    mov qword [rsp], 28
    mov rdx, rsp
    syscall
    add rsp, 16
}
;

#sock_name [*, fd:Fd | sa:ptr] -> [* | res:int]
# The socket's own address, written to sa (SOCKADDR_SIZE bytes): 0 or a
# negative errno.
word sock_name 51 __sock_name end
must-use

#sock_peer [*, fd:Fd | sa:ptr] -> [* | res:int]
# The address of a connected socket's peer, written to sa.
word sock_peer 52 __sock_name end

#sock_local_port [* | fd:Fd] -> [* | port:int] || [* | neg_errno:int]
# The port the socket is bound to (the one the kernel picked for port 0).
word sock_local_port
    SOCKADDR_SIZE alloc
    let fd sa in
        fd sa sock_name
        dup 0 >= if drop sa sockaddr_port end
        sa SOCKADDR_SIZE free
    end
end
must-use

#sock_wait [*, fd:Fd, events:int | timeout_ms:int] -> [* | revents:int] || [* | neg_errno:int]
# poll() on one descriptor (events: 1 readable, 4 writable; timeout -1:
# no limit): the events that happened (8 error, 16 hang-up), 0 when the
# time ran out.
:asm sock_wait [*, fd:Fd:rcx, events:int:rax | timeout_ms:int:rdx] -> [* | revents:int:rax] {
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
}
;
must-use

#sock_readable? [*, fd:Fd | timeout_ms:int] -> [* | flag:flag]
# 1 when data (or an end of input) can be read within timeout_ms.
word sock_readable? 1 swap sock_wait 0 > end

#socketpair [* | type:int] -> [*, fd1:Fd | fd2:Fd]
# Two connected Unix-domain sockets of the type (SOCK_STREAM or
# SOCK_DGRAM, with SOCK_CLOEXEC bor to close them on exec): what is
# written to one is read from the other.  On failure both are the
# negative errno.
word socketpair
    0 with type fds in
        AF_UNIX type @ 0 fds syscall.socketpair
        dup 0 < if dup ret end
        drop fds u32@ as Fd fds 4 + u32@ as Fd
    end
end
must-use

#sock_send_all [*, fd:Fd, buf:ptr | len:int] -> [* | res:int]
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
must-use

#sock_recv_exact [*, fd:Fd, buf:ptr, len:int | timeout_ms:int] -> [* | res:int]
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
        res @ 0 < if res @ elif res @ 0 > if got @ else n @ end
    end
end
must-use

#__sock_bound [*, sa:ptr, type:int | backlog:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A socket of sa's family bound to sa (with SO_REUSEADDR for SOCK_STREAM),
# listening with backlog when that is not negative.
word __sock_bound
    let sa type backlog in
        sa sockaddr_family type sock_open
        dup 0 >= if
            let fd in
                type SOCK_STREAM == if
                    # (refused, the bind says whether the address is free)
                    fd SOL_SOCKET SO_REUSEADDR 1 sock_setopt ignore
                end
                fd sa sock_bind
                dup 0 >= backlog 0 >= and if
                    drop fd backlog sock_listen
                end
                dup 0 >= if
                    drop fd
                else
                    fd syscall.close drop
                end
            end
        end
    end
end

#udp_bind_sa [* | sa:ptr] -> [* | fd:Fd] || [* | neg_errno:int]
# A UDP socket bound to the address.
word udp_bind_sa SOCK_DGRAM -1 __sock_bound end
must-use

#tcp_listen_sa [*, sa:ptr | backlog:int] -> [* | fd:Fd] || [* | neg_errno:int]
# tcp_listen for a socket address of either family.
word tcp_listen_sa SOCK_STREAM swap __sock_bound end
must-use

#tcp_connect_sa [* | sa:ptr] -> [* | fd:Fd] || [* | neg_errno:int]
# tcp_connect for a socket address of either family.
word tcp_connect_sa
    let sa in
        sa sockaddr_family SOCK_STREAM sock_open
        dup 0 >= if
            let fd in
                fd sa sock_connect
                dup 0 >= if drop fd else fd syscall.close drop end
            end
        end
    end
end
must-use

#udp_bind [*, ip:int | port:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A UDP socket bound to ip:port (IPv4, host byte order; port 0: any).
word udp_bind
    SOCKADDR_SIZE alloc
    let ip port sa in
        sa ip port sockaddr_in!
        sa udp_bind_sa
        sa SOCKADDR_SIZE free
    end
end
must-use

#udp6_bind [*, ip6:ptr | port:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A UDP socket bound to [ip6]:port (ip6: the address of 16 bytes).
word udp6_bind
    SOCKADDR_SIZE alloc
    let ip6 port sa in
        sa ip6 port sockaddr_in6!
        sa udp_bind_sa
        sa SOCKADDR_SIZE free
    end
end
must-use

#tcp6_listen [*, ip6:ptr, port:int | backlog:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A TCP socket listening on [ip6]:port.
word tcp6_listen
    SOCKADDR_SIZE alloc
    let ip6 port backlog sa in
        sa ip6 port sockaddr_in6!
        sa backlog tcp_listen_sa
        sa SOCKADDR_SIZE free
    end
end
must-use

#tcp6_connect [*, ip6:ptr | port:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A TCP socket connected to [ip6]:port.
word tcp6_connect
    SOCKADDR_SIZE alloc
    let ip6 port sa in
        sa ip6 port sockaddr_in6!
        sa tcp_connect_sa
        sa SOCKADDR_SIZE free
    end
end
must-use

const SOL_TCP 6
const TCP_NODELAY 1
const SO_RCVTIMEO 20
const SO_SNDTIMEO 21
const SHUT_RD 0
const SHUT_WR 1
const SHUT_RDWR 2

#__unix_sa [*, path_addr:ptr | path_len:int] -> [* | sa:ptr]
# A sockaddr_un for the path in a new 112-byte block (free it with
# hfree), or 0 for a path of 108 bytes or more.
word __unix_sa
    dup 108 >= if 2drop 0 ret end
    112 halloc dup 112 memzero
    dup AF_UNIX u16!
    let a n sa in
        sa 2 + a n memcpy 2drop
        sa
    end
end

#unix_listen [*, path_addr:ptr, path_len:int | backlog:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A Unix stream socket bound to the path (which must not exist yet) and
# listening with backlog: its descriptor, or a negative errno (-36 for a
# path of 108 bytes or more).
word unix_listen
    let a n backlog in
        a n __unix_sa dup 0 == if drop -36 ret end
        let sa in
            AF_UNIX SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
            dup 0 >= if
                let fd in
                    fd sa n 3 + syscall.bind
                    dup 0 >= if drop fd backlog sock_listen end
                    dup 0 >= if drop fd else fd syscall.close drop end
                end
            end
            sa hfree
        end
    end
end
must-use

#unix_connect [*, path_addr:ptr | path_len:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A Unix stream socket connected to the path: its descriptor, or a
# negative errno.
word unix_connect
    let a n in
        a n __unix_sa dup 0 == if drop -36 ret end
        let sa in
            AF_UNIX SOCK_STREAM SOCK_CLOEXEC bor 0 syscall.socket
            dup 0 >= if
                let fd in
                    fd sa n 3 + syscall.connect
                    dup 0 >= if drop fd else fd syscall.close drop end
                end
            end
            sa hfree
        end
    end
end
must-use

#sock_set_timeout [*, fd:Fd | ms:int] -> [* | res:int]
# A time limit for each receive and send on the socket (0: none): a call
# that waits longer fails with -11 (EAGAIN).  0 or a negative errno.
word sock_set_timeout
    16 alloc
    let fd ms tv in
        tv ms 1000 / !
        tv 8 + ms 1000 % 1000 * !
        fd SOL_SOCKET SO_RCVTIMEO tv 16 syscall.setsockopt
        dup 0 >= if
            drop fd SOL_SOCKET SO_SNDTIMEO tv 16 syscall.setsockopt
        end
        tv 16 free
    end
end
must-use

#tcp_nodelay [*, fd:Fd | flag:flag] -> [* | res:int]
# Turns Nagle's algorithm off (flag 1: small writes go out at once) or on.
word tcp_nodelay
    0 != >r SOL_TCP TCP_NODELAY r> sock_setopt
end

#sock_shutdown [*, fd:Fd | how:int] -> [* | res:int]
# Ends the reading (SHUT_RD), the writing (SHUT_WR: the peer reads the
# end) or both (SHUT_RDWR) of a connection: 0 or a negative errno.
word sock_shutdown syscall.shutdown end
must-use
