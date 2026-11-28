# net - IPv4 TCP sockets on raw Linux syscalls
#
#   INADDR_LOOPBACK 8080 16 tcp_listen     # fd, or a negative errno
#   dup tcp_accept                         # a client's fd
#   ... read / write_all on it ...
#   sock_close
#
# Addresses and ports are passed in host byte order (127.0.0.1 is
# `127 0 0 1 ipv4`, or INADDR_LOOPBACK); the words convert them.

import stdlib.sl
import linux.sl
import hma.sl

const INADDR_LOOPBACK 2130706433
const SOL_SOCKET 1
const SO_REUSEADDR 2

#htons [* | x] -> [* | y]
# Swaps the two low bytes (16-bit host to network byte order).
word htons
    dup 255 band 8 shl swap 8 shr 255 band bor
end

#ntohs [* | x] -> [* | y]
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
        AF_INET SOCK_STREAM 0 syscall.socket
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
        AF_INET SOCK_STREAM 0 syscall.socket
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
# Waits for the next connection on a listening socket.
word tcp_accept
    0 0 syscall.accept
end

#sock_close [* | fd] -> [*]
word sock_close
    syscall.close drop
end
