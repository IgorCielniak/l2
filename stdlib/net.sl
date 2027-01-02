# net - TCP and UDP sockets over IPv4 and IPv6 on raw Linux syscalls
#
#   INADDR_LOOPBACK 8080 4096 tcp_listen ?ret   # the socket
#   dup tcp_accept ?ret                    # a client's
#   ... read / write_all on it ...
#   sock_close
#
#   SOCKADDR_SIZE halloc                   # a socket address (either family)
#   dup "::1" 5353 sockaddr_ip! drop       # [::1]:5353 (or "127.0.0.1")
#   dup udp_bind_sa ?ret                   # a UDP socket bound there
#   ... buf len sa sock_sendto / sock_recvfrom ...
#
#   16 alloc "2001:db8::1" 2 pick ipv6_parse   # 16 bytes, and 1 when valid
#
# IPv4 addresses and ports are passed in host byte order (127.0.0.1 is
# `127 0 0 1 ipv4`, or INADDR_LOOPBACK); the words convert them.  An IPv6
# address is 16 bytes in memory, in network order.  A socket address
# (struct sockaddr_in or sockaddr_in6) takes SOCKADDR_SIZE bytes; the words
# taking one read its family.

import stdlib.sl
import core/linux.sl
import hma.sl
import blk.sl
import time.sl
import lang/short_circuit.sl

const INADDR_LOOPBACK 2130706433
const SOL_SOCKET 1
const SO_REUSEADDR 2
const SO_RCVTIMEO 20
const SO_SNDTIMEO 21
const IPPROTO_IPV6 41
const IPV6_V6ONLY 26
# sizeof(struct sockaddr_in6), room for either family
const SOCKADDR_SIZE 28
# the longest IPv6 text with its port: "[" 45 characters "]:65535"
const SOCKADDR_TEXT_SIZE 56
# the longest IPv6 text (INET6_ADDRSTRLEN, with room for a NUL)
const IPV6_TEXT_SIZE 46

# Swaps the two low bytes (16-bit host to network byte order).
[* | int] -> [* | y:int]
word htons
    dup 255 band 8 shl swap 8 shr 255 band bor
end

# The same as htons: swaps the two low bytes (16-bit network to host
# byte order).
[* | int] -> [* | y:int]
word ntohs htons end

# Reverses the four low bytes (32-bit host to network byte order).
[* | int] -> [* | y:int]
word htonl
    dup 255 band 24 shl
    over 8 shr 255 band 16 shl bor
    over 16 shr 255 band 8 shl bor
    swap 24 shr 255 band bor
end

# The same as htonl: reverses the four low bytes (32-bit network to host
# byte order).
[* | int] -> [* | y:int]
word ntohl htonl end

# The address a.b.c.d in host byte order.
[*, a:int, b:int, c:int | d:int] -> [* | ip:int]
word ipv4
    255 band
    swap 255 band 8 shl bor
    swap 255 band 16 shl bor
    swap 255 band 24 shl bor
end

# Writes a 16-byte struct sockaddr_in for ip:port at addr.
[*, addr:ptr, ip:int | port:int] -> [*]
word sockaddr_in!
    let sa ip port in
        AF_INET
        port htons 16 shl bor
        ip htonl 32 shl bor
        sa swap !
        sa 8 + 0 !
    end
end

# The socket, or closed what went wrong with it.
[*, fd:Fd | err:Err] -> [*, fd:Fd | err:Err]
word __sock_kept
    dup if swap close ignore fail-ret end
end

# A TCP socket listening on ip:port, with SO_REUSEADDR set so a restarted
# server can bind the port again at once.  backlog: how many clients may wait to
# be accepted (at most /proc/sys/net/core/somaxconn, 4096).  One more has to try
# again, a second later: a server takes 4096.
[*, ip:int, port:int | backlog:int] -> [*, fd:Fd | err:Err]
word tcp_listen
    SOCKADDR_SIZE halloc let ip port backlog sa in
        sa ip port sockaddr_in!
        sa backlog tcp_listen_sa
        sa hfree
    end
end

# A TCP socket connected to ip:port.
[*, ip:int | port:int] -> [*, fd:Fd | err:Err]
word tcp_connect
    SOCKADDR_SIZE halloc let ip port sa in
        sa ip port sockaddr_in!
        sa tcp_connect_sa
        sa hfree
    end
end

# Waits for the next connection on a listening socket (the new socket
# closed on exec, as every socket of this file's).  A signal does not break it off.
[* | fd:Fd] -> [*, client_fd:Fd | err:Err]
word tcp_accept
    0 let fd since in
        begin
            fd 0 0 SOCK_CLOEXEC syscall.accept4
            dup -4 != if checked ret end
            drop
            fd SO_RCVTIMEO &since __sock_goes_on? not if -11 checked ret end
        again
    end
end

# Closes the socket fd, ignoring errors.
[* | fd:Fd] -> [*]
word sock_close
    close ignore
end

# ---------------------------------------------------------------------------
#  Address text: IPv4 dotted quads and IPv6 (RFC 4291, RFC 5952)
# ---------------------------------------------------------------------------

# The hex value of the byte at index i, or -1 (past the end too).
[*, addr:ptr, len:int | i:int] -> [* | v:int]
word _hex_at
    2dup <= if drop 2drop -1 else nip + u8@ hex_digit_value end
end

# Up to max digits of base (10 or 16) from index i: their value and the
# index after them (i itself when there is no digit).
[*, addr:ptr, len:int, i:int, base:int | max:int] -> [*, value:int | next:int]
word __num_at
    let s n i base max in
        0 i
        while
            dup i max + < and-if
                s n 2 pick _hex_at dup 0 >= swap base < and
            end
        do
            swap base * s n 3 pick _hex_at + swap 1 +
        end
    end
end

# Parses a dotted quad (four decimal numbers up to 255, without leading
# zeros): the address in host byte order and 1, or 0 0.
[*, addr:ptr | len:int] -> [*, ip:int | ok:bool]
word ipv4_parse
    0 0 0 1
    let s n ip i part ok in
        while ok part 4 < and do
            s n i 10 3 __num_at
            let v j in
                j i == v 255 > or
                j i - 1 > if s i + u8@ 48 == or end
                if 0 ok! end
                ip 8 shl v bor ip!
                j i!
            end
            1 part+!
            ok part 4 < and if
                i n < and-if s i + u8@ 46 == end
                if 1 i+! else 0 ok! end
            end
        end
        ok i n == and
        dup if ip else 0 end swap
    end
end

# 1 when a '.' comes before the next ':' from index i.
[*, addr:ptr, len:int | i:int] -> [* | bool]
word __v6_dotted?
    let s n i in
        0
        while i n < and-if s i + u8@ 58 != end do
            s i + u8@ 46 == if drop 1 end
            1 i+!
        end
    end
end

# Parses an IPv6 address in text form into 16 bytes at out (network
# order): eight groups of up to four hex digits, one "::" standing for a
# run of zero groups, and the last 32 bits possibly a dotted quad (as in
# ::ffff:192.0.2.1).  1, or 0 when the text is not an address (out is
# then undefined).
[*, addr:ptr, len:int | out:ptr] -> [* | ok:bool]
word ipv6_parse
    let s n out in
        out 16 memzero
        0 0 -1 1
        let i cnt gap ok in
            n 2 >= if
                s u8@ 58 == s 1 + u8@ 58 == and if 0 gap! 2 i! end
            end
            n 0 > if
                s u8@ 58 == i 0 == and if 0 ok! end
            else
                0 ok!
            end
            while ok i n < and do
                cnt 8 >= if 0 ok! else
                s n i __v6_dotted? if
                    s i + n i - ipv4_parse
                    cnt 6 <= and 0 == if drop 0 ok! else
                        out cnt 2 * + over 16 shr be16!
                        out cnt 2 * + 2 + swap be16!
                        2 cnt+!
                        n i!
                    end
                else
                    s n i 16 4 __num_at
                    let v j in
                        j i == if 0 ok! else
                            out cnt 2 * + v be16!
                            1 cnt+!
                            j i!
                            i n < if
                                s i + u8@ 58 != if 0 ok! else
                                    1 i+!
                                    i n < and-if s i + u8@ 58 == end if
                                        gap 0 >= if 0 ok! end
                                        cnt gap!
                                        1 i+!
                                    else
                                        i n == if 0 ok! end
                                    end
                                end
                            end
                        end
                    end
                end
                end
            end
            gap 0 < if
                ok cnt 8 == and
            else
                ok cnt 7 <= and dup if
                    # move the groups after the gap to the end
                    cnt gap - 2 *
                    let tail in
                        out 16 + tail - out gap 2 * + tail memmove
                        out gap 2 * + 16 gap 2 * - tail - memzero
                    end
                end
            end
        end
    end
end

# Writes ip (host byte order) as a dotted quad at p.
[*, p:ptr | ip:int] -> [* | next:ptr]
word __put_ipv4
    let ip in
        ip 24 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 16 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 8 shr 255 band 10 0 uint>buf dup 46 u8! 1 +
        ip 255 band 10 0 uint>buf
    end
end

# The dotted quad of ip (host byte order), written to buf (16 bytes).
[*, ip:int | buf:ptr] -> [*, addr:ptr | len:int]
word ipv4_format
    dup rot __put_ipv4 over -
end

# The first longest run of zero groups in the 16-byte address at a, when
# it is at least two groups long; else -1 0.
[* | a:ptr] -> [*, start:int | len:int]
word __v6_zero_run
    -1 0 -1 0 0
    let a bs bl cs cl k in
        while k 8 < do
            a k 2 * + be16@ 0 == if
                cs 0 < if k cs! end
                1 cl+!
                cl bl > if cs bs! cl bl! end
            else
                -1 cs! 0 cl!
            end
            1 k+!
        end
        bl 2 < if -1 0 else bs bl end
    end
end

# 1 for an IPv4-mapped address (::ffff:a.b.c.d).
[* | a:ptr] -> [* | bool]
word __v6_mapped?
    dup @ 0 == over 8 + u8@ 0 == and over 9 + u8@ 0 == and
    over 10 + u8@ 255 == and swap 11 + u8@ 255 == and
end

# The text of the 16-byte address at a, as RFC 5952 recommends: lowercase
# hex without leading zeros, the first longest run of two or more zero
# groups written "::", and an IPv4-mapped address as ::ffff:a.b.c.d.
# Written to buf (IPV6_TEXT_SIZE bytes).
[*, a:ptr | buf:ptr] -> [*, addr:ptr | len:int]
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

# Writes a 28-byte struct sockaddr_in6 for [ip6]:port at sa (ip6: the
# address of 16 bytes).
[*, sa:ptr, ip6:ptr | port:int] -> [*]
word sockaddr_in6!
    let sa ip6 port in
        sa SOCKADDR_SIZE memzero
        sa AF_INET6 port htons 16 shl bor !
        sa 8 + ip6 16 memcpy 2drop
    end
end

# AF_INET or AF_INET6.
[* | sa:ptr] -> [* | family:int]
word sockaddr_family @ 65535 band end

# The port of a socket address of either family (host byte order).
[* | sa:ptr] -> [* | port:int]
word sockaddr_port 2 + be16@ end

# Changes the port of a socket address of either family.
[*, sa:ptr | port:int] -> [*]
word sockaddr_set_port swap 2 + swap be16! end

# The size of the address: 28 for IPv6, else 16.
[* | sa:ptr] -> [* | len:int]
word sockaddr_len sockaddr_family AF_INET6 == if 28 else 16 end end

# The IPv4 address of an AF_INET socket address (host byte order).
[* | sa:ptr] -> [* | ip:int]
word sockaddr_ip4 4 + u32@ ntohl end

# The address of the 16 bytes of an AF_INET6 socket address.
[* | sa:ptr] -> [* | addr:ptr]
word sockaddr_ip6 8 + end

# A socket address from an IPv4 or IPv6 address in text form and a port:
# 1, or 0 when the text is neither.
[*, sa:ptr, text_addr:ptr, text_len:int | port:int] -> [* | ok:bool]
word sockaddr_ip!
    let sa ta tl port in
        ta tl ipv4_parse if
            sa swap port sockaddr_in!
            sa 16 + 0 !
            sa 20 + 0 !
            1
        else
            drop
            ta tl sa 8 + ipv6_parse and-if
                sa AF_INET6 port htons 16 shl bor !
                sa 24 + 4 memzero
                1
            end
        end
    end
end

# 1 when two socket addresses have the same family, address and port.
[*, sa:ptr | sb:ptr] -> [* | bool]
word sockaddr_equal?
    let a b in
        a sockaddr_family b sockaddr_family == and-if
            a sockaddr_family AF_INET6 == if
                a 2 + b 2 + 2 memeq a 8 + b 8 + 16 memeq and
            else
                a 2 + b 2 + 6 memeq
            end
        end
    end
end

# "a.b.c.d:port" or "[ipv6]:port", written to buf (SOCKADDR_TEXT_SIZE
# bytes).
[*, sa:ptr | buf:ptr] -> [*, addr:ptr | len:int]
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

# A socket: AF_INET or AF_INET6, SOCK_STREAM or SOCK_DGRAM (closed on exec:
# a program started from this one does not inherit it).
[*, family:int | type:int] -> [*, fd:Fd | err:Err]
word sock_open SOCK_CLOEXEC bor 0 syscall.socket checked end

# Binds the socket to the address (port 0: one the kernel picks).
[*, fd:Fd | sa:ptr] -> [* | err:Err]
word sock_bind dup sockaddr_len syscall.bind end

# Connects the socket to the address (for UDP: sets where sock_send goes
# and from where it receives).
[*, fd:Fd | sa:ptr] -> [* | err:Err]
word sock_connect dup sockaddr_len __sock_connect end

# connect with the address's length.  A signal that breaks it off does not end it: the
# connection goes on being made, and the same call again waits for that.
[*, fd:Fd, sa:ptr | len:int] -> [* | err:Err]
word __sock_connect
    0 let fd sa len since in
        begin
            fd sa len syscall.connect
            dup -4 != if as Err ret end
            drop
            fd SO_SNDTIMEO &since __sock_goes_on? not if -115 as Err ret end
        again
    end
end

# Makes the socket accept connections, queueing up to backlog of them.
[*, fd:Fd | backlog:int] -> [* | err:Err]
word sock_listen syscall.listen end

# setsockopt with an int value (SOL_SOCKET SO_REUSEADDR 1, IPPROTO_IPV6
# IPV6_V6ONLY 1, ...).
[*, fd:Fd:rdi, level:int:rsi, option:int:rdx | value:int:rax] -> [* | err:Err:rax]
:asm sock_setopt {
    sub rsp, 16
    mov [rsp], eax
    mov r10, rsp
    mov r8d, 4
    mov eax, 54                 ; setsockopt
    syscall
    add rsp, 16
}
;

# Whether a receive or accept (opt: SO_RCVTIMEO) or a send or connect (SO_SNDTIMEO) that
# a signal broke off goes on: the kernel does not begin it again itself on a socket with a
# time limit.  since is a cell with the time of the first such signal, 0 before it: from it
# on the limit counts.
[*, fd:Fd, opt:int | since:ptr] -> [* | bool]
word __sock_goes_on?
    let fd opt since in
        since @ 0 == if since monotonic_ns ! 1 ret end
        24 blk_alloc let tv in
            tv 24 memzero tv 16 + 16 u32!
            fd SOL_SOCKET opt tv tv 16 + syscall.getsockopt drop
            tv @ 1000000000 * tv 8 + @ 1000 * + tv 24 blk_free
        end
        dup 0 == swap monotonic_ns since @ - > or
    end
end noinline

# Sends a datagram to the address (sa 0: to the connected peer).  A peer
# that closed its end gives -EPIPE (-32), not the SIGPIPE that would end
# the program (MSG_NOSIGNAL).  A signal does not break it off.
[*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [*, n:int | err:Err]
word sock_sendto
    0 let fd buf len sa since in
        begin
            fd buf len 16384 sa
            sa if sa sockaddr_len else 0 end
            syscall.sendto
            dup -4 != if checked ret end
            drop
            fd SO_SNDTIMEO &since __sock_goes_on? not if -11 checked ret end
        again
    end
end

# Sends on a connected socket: how many bytes it took.
[*, fd:Fd, buf:ptr | len:int] -> [*, n:int | err:Err]
word sock_send 0 sock_sendto end

# sock_recvfrom's system call.
[*, fd:Fd:rdi, buf:ptr:rsi, len:int:rdx | sa:ptr:r8] -> [* | n:int|Err:rax]
:asm __sock_recvfrom {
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

# Whether an address of IPv4 (in the host's order) is one that the whole net can have: not of
# this machine, of a network of one's own, or for a purpose of its own.
[* | ip:int] -> [* | bool]
word __ip4_public?
    let ip in
        ip 24 shr let a in
            a 0 == a 10 == or a 127 == or a 224 >= or if 0 ret end
            # (100.64/10: a provider's own network; 169.254/16: this cable)
            ip 22 shr 0x191 == if 0 ret end
            ip 16 shr 0xA9FE == ip 16 shr 0xC0A8 == or ip 20 shr 0xAC1 == or if 0 ret end
            # (192.0.0/24, 198.18/15 and the three for examples)
            ip 8 shr dup 0xC00000 == over 0xC00002 == or over 0xC63364 == or swap 0xCB0071 == or ip 17 shr 0x6309 == or not
        end
    end
end

# Whether the socket address is one that the whole net can have, and no machine of one's own
# network: see web/client.sl's http_only_to.
[* | sa:ptr] -> [* | bool]
word sockaddr_public?
    let sa in
        sa sockaddr_family AF_INET == if sa 4 + be32@ __ip4_public? ret end
        sa sockaddr_family AF_INET6 != if 0 ret end
        sa 8 + let a in
            # (an address of IPv4 in one of IPv6: ::ffff:a.b.c.d, ::a.b.c.d and 64:ff9b::a.b.c.d)
            a be32@ 0 == a 4 + be32@ 0 == and a 8 + be32@ dup 0 == swap 0xFFFF == or and
            a be32@ 0x64FF9B == a 4 + be32@ 0 == and a 8 + be32@ 0 == and or if a 12 + be32@ __ip4_public? ret end
            # (the public ones are 2000::/3; of these 2001:db8::/32 is for examples, 2002::/16 has one of IPv4 in it)
            a be32@ 0x20010DB8 == if 0 ret end
            a be32@ 16 shr 0x2002 == if a 2 + be32@ __ip4_public? ret end
            a u8@ 5 shr 1 ==
        end
    end
end

# Receives a datagram (waiting for one) into buf: its length, with the
# sender's address written to sa (SOCKADDR_SIZE bytes; 0: not wanted).
# A signal does not break it off.
[*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [*, n:int | err:Err]
word sock_recvfrom
    0 let fd buf len sa since in
        begin
            fd buf len sa __sock_recvfrom
            dup -4 != if checked ret end
            drop
            fd SO_RCVTIMEO &since __sock_goes_on? not if -11 checked ret end
        again
    end
end

# Receives from a socket, not asking for the sender.
[*, fd:Fd, buf:ptr | len:int] -> [*, n:int | err:Err]
word sock_recv 0 sock_recvfrom end

# getsockname (51) or getpeername (52) into sa.
[*, fd:Fd:rdi, sa:ptr:rsi | nr:int:rax] -> [* | err:Err:rax]
:asm __sock_name {
    sub rsp, 16
    mov qword [rsp], 28
    mov rdx, rsp
    syscall
    add rsp, 16
}
;

# The socket's own address, written to sa (SOCKADDR_SIZE bytes).
[*, fd:Fd | sa:ptr] -> [* | err:Err]
word sock_name 51 __sock_name end

# The address of a connected socket's peer, written to sa.
[*, fd:Fd | sa:ptr] -> [* | err:Err]
word sock_peer 52 __sock_name end

# The port the socket is bound to (the one the kernel picked for port 0).
[* | fd:Fd] -> [*, port:int | err:Err]
word sock_local_port
    SOCKADDR_SIZE halloc let fd sa in
        fd sa sock_name
        dup if 0 else sa sockaddr_port end swap
        sa hfree
    end
end

# sock_wait's system call.
[*, fd:Fd:rcx, events:int:rax | timeout_ms:int:rdx] -> [* | revents:int|Err:rax]
:asm __sock_wait {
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

# poll() on one descriptor (events: 1 readable, 4 writable; timeout -1:
# no limit): the events that happened (8 error, 16 hang-up), 0 when the
# time ran out.  A signal does not break it off.
[*, fd:Fd, events:int | timeout_ms:int] -> [*, revents:int | err:Err]
word sock_wait
    dup 0 > if dup 1000000 * monotonic_ns + else 0 end
    let fd events ms until in
        begin
            fd events ms __sock_wait
            dup -4 != if checked ret end
            drop
            # (on for the rest of the time)
            until if until monotonic_ns - 999999 + 1000000 / 0 max ms! end
        again
    end
end

# 1 when data (or an end of input) can be read within timeout_ms.
[*, fd:Fd | timeout_ms:int] -> [* | bool]
word sock_readable? 1 swap sock_wait drop 0 > end

# Two connected Unix-domain sockets of the type (SOCK_STREAM or
# SOCK_DGRAM, with SOCK_CLOEXEC bor to close them on exec): what is
# written to one is read from the other.
[* | type:int] -> [*, fd1:Fd, fd2:Fd | err:Err]
word socketpair
    0 let type fds in
        AF_UNIX type 0 &fds syscall.socketpair ?ret
        &fds u32@ as Fd &fds 4 + u32@ as Fd 0
    end
end

# Sends all len bytes on the connected socket fd, as many sends as it
# takes (-32, EPIPE, when nothing more could be sent).
[*, fd:Fd, buf:ptr | len:int] -> [* | err:Err]
word sock_send_all
    0 let fd buf n sent_ in
        while sent_ n < do
            fd buf sent_ + n sent_ - sock_send ?ret
            dup 0 == if drop -32 fail-ret end
            sent_+!
        end
        0
    end
end

# Reads len bytes from the socket fd into buf, waiting up to timeout_ms in
# all (-1: no limit).  n is less than len when the connection closed first,
# or with an error (-110, ETIMEDOUT, when the time ran out).
[*, fd:Fd, buf:ptr, len:int | timeout_ms:int] -> [*, n:int | err:Err]
word sock_recv_exact
    monotonic_ns 0
    let fd buf n ms t0 got_ in
        while got_ n < do
            ms 0 < if -1 else ms t0 elapsed_ms - 0 max end
            fd swap sock_readable? not if got_ -110 as Err ret end
            fd buf got_ + n got_ - sock_recv
            let r err in
                err if got_ err ret end
                r 0 == if got_ 0 ret end
                r got_+!
            end
        end
        got_ 0
    end
end

# A socket of sa's family bound to sa (with SO_REUSEADDR for SOCK_STREAM),
# listening with backlog when that is not negative.
[*, sa:ptr, type:int | backlog:int] -> [*, fd:Fd | err:Err]
word __sock_bound
    let sa type backlog in
        sa sockaddr_family type sock_open ?ret
        let fd in
            type SOCK_STREAM == if
                # (refused, the bind says whether the address is free)
                fd SOL_SOCKET SO_REUSEADDR 1 sock_setopt ignore
            end
            fd sa sock_bind
            dup 0 == backlog 0 >= and if drop fd backlog sock_listen end
            fd swap __sock_kept
        end
    end
end

# A UDP socket bound to the address.
[* | sa:ptr] -> [*, fd:Fd | err:Err]
word udp_bind_sa SOCK_DGRAM -1 __sock_bound end

# tcp_listen for a socket address of either family.
[*, sa:ptr | backlog:int] -> [*, fd:Fd | err:Err]
word tcp_listen_sa SOCK_STREAM swap __sock_bound end

# tcp_connect for a socket address of either family.
[* | sa:ptr] -> [*, fd:Fd | err:Err]
word tcp_connect_sa
    dup sockaddr_family SOCK_STREAM sock_open ?ret
    tuck swap sock_connect __sock_kept
end

# A UDP socket bound to ip:port (IPv4, host byte order; port 0: any).
[*, ip:int | port:int] -> [*, fd:Fd | err:Err]
word udp_bind
    SOCKADDR_SIZE halloc
    let ip port sa in
        sa ip port sockaddr_in!
        sa udp_bind_sa
        sa hfree
    end
end

# A UDP socket bound to [ip6]:port (ip6: the address of 16 bytes).
[*, ip6:ptr | port:int] -> [*, fd:Fd | err:Err]
word udp6_bind
    SOCKADDR_SIZE halloc
    let ip6 port sa in
        sa ip6 port sockaddr_in6!
        sa udp_bind_sa
        sa hfree
    end
end

# A TCP socket listening on [ip6]:port.
[*, ip6:ptr, port:int | backlog:int] -> [*, fd:Fd | err:Err]
word tcp6_listen
    SOCKADDR_SIZE halloc
    let ip6 port backlog sa in
        sa ip6 port sockaddr_in6!
        sa backlog tcp_listen_sa
        sa hfree
    end
end

# A TCP socket connected to [ip6]:port.
[*, ip6:ptr | port:int] -> [*, fd:Fd | err:Err]
word tcp6_connect
    SOCKADDR_SIZE halloc
    let ip6 port sa in
        sa ip6 port sockaddr_in6!
        sa tcp_connect_sa
        sa hfree
    end
end

const SOL_TCP 6
const TCP_NODELAY 1
const SHUT_RD 0
const SHUT_WR 1
const SHUT_RDWR 2

# A sockaddr_un for the path in a new 112-byte block (free it with
# hfree), or 0 for a path of 108 bytes or more.
[*, path_addr:ptr | path_len:int] -> [* | sa:ptr]
word __unix_sa
    dup 108 >= if 2drop 0 ret end
    112 halloc dup 112 memzero
    dup AF_UNIX u16!
    let a n sa in
        sa 2 + a n memcpy 2drop
        sa
    end
end

# A Unix stream socket bound to the path (which must not exist yet) and
# listening with backlog.  (The error is -36 for a path of 108 bytes or
# more.)
[*, path_addr:ptr, path_len:int | backlog:int] -> [*, fd:Fd | err:Err]
word unix_listen
    let a n backlog in
        AF_UNIX SOCK_STREAM sock_open ?ret
        a n __unix_sa
        let fd sa in
            sa if fd sa n 3 + syscall.bind else -36 end
            dup 0 == if drop fd backlog sock_listen end
            sa hfree
            fd swap __sock_kept
        end
    end
end

# A Unix stream socket connected to the path.
[*, path_addr:ptr | path_len:int] -> [*, fd:Fd | err:Err]
word unix_connect
    let a n in
        AF_UNIX SOCK_STREAM sock_open ?ret
        a n __unix_sa
        let fd sa in
            sa if fd sa n 3 + __sock_connect else -36 as Err end
            sa hfree
            fd swap __sock_kept
        end
    end
end

# A time limit for each receive and send on the socket (0: none): a call
# that waits longer fails with -11 (EAGAIN).
[*, fd:Fd | ms:int] -> [* | err:Err]
word sock_set_timeout
    16 blk_alloc
    let fd ms tv in
        tv ms 1000 / !
        tv 8 + ms 1000 % 1000 * !
        fd SOL_SOCKET SO_RCVTIMEO tv 16 syscall.setsockopt
        dup 0 >= if
            drop fd SOL_SOCKET SO_SNDTIMEO tv 16 syscall.setsockopt
        end
        tv 16 blk_free
    end
end

# Turns Nagle's algorithm off (flag 1: small writes go out at once) or on.
[*, fd:Fd | bool] -> [* | err:Err]
word tcp_nodelay
    0 != >r SOL_TCP TCP_NODELAY r> sock_setopt
end

# Ends the reading (SHUT_RD), the writing (SHUT_WR: the peer reads the
# end) or both (SHUT_RDWR) of a connection.
[*, fd:Fd | how:int] -> [* | err:Err]
word sock_shutdown syscall.shutdown end
