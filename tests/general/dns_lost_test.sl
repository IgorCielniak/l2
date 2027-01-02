# dns.sl when queries get lost, nobody listens, or no connection is made: the
# query is sent again, and no call takes longer than it may.

import stdlib.sl
import net.sl
import dns.sl
import process.sl
import time.sl
import encoding.sl
import test.sl

# A UDP socket on a port of its own of 127.0.0.1, whose address sa becomes.
[* | sa:ptr] -> [* | fd:Fd]
word server_at
    let sa in
        sa "127.0.0.1" 0 sockaddr_ip! drop
        sa udp_bind_sa ignore let fd:Fd in
            sa fd sock_local_port ignore sockaddr_set_port
            fd
        end
    end
end

# Takes a query and answers it with the code (0: 10.1.2.3); -1: not at all.
[*, fd:Fd | rcode:int] -> [*]
word take
    DNS_MSG_SIZE halloc SOCKADDR_SIZE halloc let fd:Fd rcode m from in
        defer m hfree from hfree end
        fd 5000 sock_readable? not if 9 exit end
        fd m DNS_MSG_SIZE from sock_recvfrom ignore let n in
            rcode 0 < if ret end
            m 2 + 129 u8! m 3 + 128 rcode bor u8!
            rcode 0 == if
                m 6 + 1 be16!
                "c00c000100010000003c00040a010203" m n + hex_decode 2drop drop
                16 n+!
            end
            fd m n from sock_sendto ignore drop
        end
    end
end

sized_global g_sa 32
sized_global g_out 64

[* | ms:int] -> [*, n:int | err:Err]
word asked let ms in "host.test" DNS_A g_sa g_out 4 ms dns_resolve_with end end

[* | t0:int] -> [* | bool]
word at_once? elapsed_ms 1000 < end

test "the first query gets no answer, the second one does"
    g_sa server_at let fd:Fd in
        fork if "no fork" die end let pid in
            pid 0 == if fd -1 take fd 0 take 0 exit end
            600 asked 0 assert= 1 assert=
            g_out u32@ ntohl 0x0a010203 assert=
            pid wait_code 0 assert=
        end
        fd close ignore
    end
end

test "it is asked three times in the time given, no longer"
    g_sa server_at let fd:Fd in
        monotonic_ns let t0 in
            150 asked DNS_E_TIMEOUT assert= 0 assert=
            t0 elapsed_ms 149 >= assert-true
            t0 at_once? assert-true
        end
        3 for fd -1 take end
        fd 0 sock_readable? assert-false
        fd close ignore
    end
end

test "nobody listens there: told at once"
    g_sa server_at close ignore
    monotonic_ns let t0 in
        5000 asked ECONNREFUSED neg assert= 0 assert=
        t0 at_once? assert-true
    end
end

test "over TCP, a connection that is not made has the time limit too"
    g_sa "127.0.0.1" 0 sockaddr_ip! drop
    g_sa 0 tcp_listen_sa ignore let fd:Fd in
        g_sa fd sock_local_port ignore sockaddr_set_port
        # (one waits to be accepted: there is no room for a second)
        g_sa tcp_connect_sa ignore let first:Fd in
            monotonic_ns let t0 in
                "host.test" DNS_A g_sa g_out 4 100 dns_resolve_tcp DNS_E_TIMEOUT assert= 0 assert=
                t0 at_once? assert-true
            end
            first close ignore
        end
        fd close ignore
    end
end
