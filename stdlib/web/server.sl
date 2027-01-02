# web/server - an HTTP/1.1 server for the internet, one task a connection
#
#   [* | x:HttpExchange] -> [*]
#   word answer
#       let x:HttpExchange in
#           x req_path "/" streq not if 404 http_refuse end
#           x "text/html; charset=utf-8" resp_type
#           x "<h1>Hello</h1>" resp_write
#       end
#   end
#
#   word main
#       http_server_new let s:HttpServer in
#           s "127.0.0.1" 8080 &answer http_listen
#           s http_run                      # until SIGTERM or SIGINT: 0
#       end
#   end
#
# The handler is a word that is given the exchange: what is asked (req_...)
# and the answer to it (resp_...).  It runs in a task of async.sl, so it reads
# as if it waited for its client while the others are served.  What it writes
# is kept until it returns and sent with a Content-Length; resp_flush sends
# what there is so far, for an answer that goes on (then it goes in chunks);
# resp_file sends a part of a file.  `STATUS http_refuse` ends the handler with
# an error page; an error it throws and does not catch is a 500 one.
# HttpServer.on_error makes these pages, when it is set.
#
# It runs in an arena-scope that lasts until the answer is out: what it takes
# from arena_current (rows of a sqlite/tables.sl query, for one) is freed then.
#
# Requests are read by http_head.sl, strictly.  What a client may use up is
# limited, by the fields of HttpServer (see there): the size of a head and of
# a body, the time for each, the connections in all and from one address.  A
# client that is slow gets more time as long as bytes move.
#
# http_run serves in this process, with one thread.  web/workers.sl runs it
# in several processes, one a core, and starts new ones without losing a
# request.  web/server_tls.sl adds HTTPS.
#
# A handler that computes for long holds up the others of its process: it
# should `yield` now and then, or leave the work to another program.
#
# What it speaks, and how that was tested with the suites others wrote (2026-12-31; what
# is left over is told in each file):
#
#   HTTP/1.1    this file        our own tests and fuzzing (tests/general/http_*)
#   HTTP/2      http2.sl         h2spec 2.6.0, strict: 146 of 147
#   HTTP/3      http3.sl         h3spec 0.1.15: 69 or 70 of 86, the rest is in OpenSSL
#   WebSocket   websocket.sl     Autobahn's fuzzingclient: all 517
#   TLS         server_tls.sl    1.2 and 1.3, by OpenSSL 3

import ../stdlib.sl
import ../core/linux.sl
import ../errno.sl
import ../except.sl
import ../lang/gvars.sl
import ../lang/enum.sl
import ../hma.sl
import ../hashmap.sl
import ../math.sl
import ../fs.sl
import ../arena.sl
import ../str.sl
import ../strbuf.sl
import ../time.sl
import ../net.sl
import ../async.sl
import ../lang/quot.sl
import ../taskgroup.sl
import ../process.sl
import ../signalfd.sl
import http_head.sl
import ../lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  Records
# ---------------------------------------------------------------------------

# How a listener's connections move their bytes when it is not by plain reads
# and writes (web/server_tls.sl has one).  The words wait as async.sl's do.
struct HttpTransport
    field open ptr(HttpConn -> bool)                # before the first request
    field ready ptr(HttpConn -> )                   # waits until there may be something to read
    field read ptr(HttpConn ptr int -> int)         # how many, HTTP_STIRRED (see
                                                    # HttpConn.stirs), 0 or less else: over
    field write ptr(HttpConn ptr int -> bool)       # all of them
    field close ptr(HttpConn -> )                   # may be called twice
    field start ptr(HttpListener -> )               # 0, or once, when requests are taken
    # for one that is not over TCP (http3.sl), else 0: opens a socket for the listener's
    # address, and starts the tasks that serve on it, until the server ends
    field listen ptr(HttpListener -> Fd Err)
    field serve ptr(HttpListener -> )
end

# How the requests of a connection come and go when it is not as HTTP/1.1 text
# (http2.sl has one).  The connection has one, and so has each request, which then
# is an HttpConn of its own, with the connection as its `parent`.  A word that is 0
# is not needed there.
struct HttpCarrier
    # sends the answer's head (a string buffer with it as HTTP/1.1 has it, or 0 when it is
    # out), then a piece of the body; `last`: that is all.  0: the client is gone
    field send ptr(HttpExchange ptr ptr int bool -> bool)
    # of the request's body, as req_read; less than 0: the client is gone
    field read ptr(HttpExchange ptr int -> int)
    field cut ptr(HttpConn -> )                     # ends it, called by another task
    field late ptr(HttpConn -> )                    # its time is up
    field stop ptr(HttpConn -> )                    # the server is to end
    field version str                               # "HTTP/2.0", for a log
end

struct HttpListener
    field next HttpListener*
    field socket Fd             # -1 until it is open
    field address u8 28         # a sockaddr
    field handler ptr(HttpExchange -> )
    field transport HttpTransport*  # 0: plain
    field data ptr              # the transport's
    field acceptor TaskCall*
    field sockets ptr           # web/workers.sl's: one for each worker, when `transport` has
                                # a `listen` of its own; 0: they share the one above
end

struct HttpServer
    field listeners HttpListener*
    field head_most i64         # bytes of a request's head (16384)
    field body_most i64         # of a body req_body reads (1 MiB)
    field connections i64       # at once, in each process (1024)
    field per_address i64       # of them, from one address (100)
    field per_second i64        # requests from one address, over time (0: as many as come);
    field at_once i64           # so many may come together before that counts (200)
    field head_ms i64           # for a whole head to arrive (10 s)
    field idle_ms i64           # between two requests (60 s)
    field move_ms i64           # for the next piece of a body or an answer (30 s)
    field slowest i64           # bytes a second: who sends or takes fewer has move_ms in all (240; 0: any)
    field answer_ms i64         # for a handler to send something (60 s)
    field stop_ms i64           # for the open answers when the server ends (30 s)
    field https_only_s i64      # so long is a browser that came by https to take no other way (0: as it likes)
    field on_error ptr(HttpExchange int -> )    # makes the page for a status
    field log ptr(HttpExchange -> )             # called when an answer is out
    field ready ptr( -> )       # called once the server takes requests; a task_start in it
                                # starts what goes on beside them, until the server ends
    field told ptr(ptr int -> ) # called for what http_tell says (its text)
    field tell ptr(ptr int -> ) # web/workers.sl's: says it to the other processes
    field http2 ptr(HttpConn -> )   # http2.sl's: serves a connection that speaks HTTP/2
    field http3 ptr(HttpServer HttpListener -> )    # http3.sl's: told of a listener with TLS
    field alt_svc str               # said to clients that came over TLS and TCP: where
                                    # HTTP/3 is spoken; "": nowhere
    # web/workers.sl's, for what is not over TCP: a worker that goes on for a while after
    # another has taken its place gets what is still for it by a socket, `passed`, and the
    # other one sends that to its `elder`; -1: there is none.  A single byte says that the
    # other one did not stay
    field passed Fd
    field elder Fd
    # workers.sl's: 80 random bytes that all processes have, with which TLS packs a session for
    # its client: one that comes back need not begin anew, whoever takes it.  0: none
    field tickets ptr
    field board ptr             # and in memory all of them see: how many connections each has
    field board_n i64           # (-1: that one does not run), so that they share new ones
    field slot i64              # which one this process is
    field numbers ptr           # there too: _HTTP_NUMBERS bytes of each process, for
    field counts ptr(ptr -> )   # server_log.sl, whose word takes those of this one
    # the server's own
    field conns HttpConn*
    field open i64
    field from ptr              # a hash map: how many each address has of them
    field spare HttpExchange*   # what a request needs, of those that are over (their `next`),
    field spares i64
    field rooms ptr             # and rooms of connections, which begin with the next one
    field rooms_n i64
    field served i64            # requests
    field stopping bool
    field stop_at i64           # when the answers still open are cut
    field heard ptr             # who asked lately: __HTTP_HEARD pairs of an address and
                                # when all it asked for is made up for (monotonic us)
    field date_for i64          # the second `date` is of
    field date u8 32
end

enum HttpPhase opening idle reading answering closing end

struct HttpConn
    field next HttpConn*
    field prev HttpConn*
    field socket Fd
    field listener HttpListener*
    field phase HttpPhase
    field deadline i64          # when the keeper ends it (monotonic ms)
    field late bool             # its time for a request was up
    field waited_from i64       # the client is waited for since then (monotonic ms)
    field slow_ms i64           # so much longer than its bytes take at the slowest speed that is allowed
    field waits_to i64          # until when http_wait waits (0: it does not)
    field woken bool            # http_wake was called
    field stirs bool            # a read of it is over, with HTTP_STIRRED, once waits_to is 0
    field requests i64
    field address i64           # whom it counts for: an IPv4 address, or the
                                # half of an IPv6 one that names a network
    field peer u8 48            # the address as text
    field peer_len i64
    field room ptr              # what was read: the head, then what follows it; 0 while the
                                # client has nothing to say, as `exchange`
    field start i64             # the first byte not used yet
    field have i64              # the end of the bytes
    field dry bool              # the socket had no more when it was read
    field transport_data ptr
    field carrier HttpCarrier*  # 0: HTTP/1.1
    field carried ptr           # the carrier's
    field parent HttpConn*      # 0: this is a connection, not a request of one
    field task ptr              # 0 until it runs
    field exchange HttpExchange*
end

enum HttpAnswer waiting streaming sent end

struct HttpExchange
    field next HttpExchange*
    field conn HttpConn*
    field head HttpHead*
    field status i64            # 200 until resp_status
    field headers ptr           # string buffers: the answer's headers,
    field body ptr              # what is not sent of its body,
    field input ptr             # and req_body's
    field answer HttpAnswer
    field typed bool            # it has a Content-Type
    field left i64              # bytes of the request's body to come
    field chunks HttpChunks*
    field asked bool            # the body was asked for, or need not be
    field keep bool             # the connection may go on
    field began i64             # when the head was there (monotonic ns)
    field sent i64              # bytes of the answer's body
    field memory ptr            # an arena, the handler's arena-scope
    field data ptr              # the handler's own
end

global __http_server_now:HttpServer

# The server that runs in this process.
[*] -> [* | s:HttpServer]
inline word http_server __http_server_now@ end

# What http_refuse throws, with a status added; alone: the client is gone.
const __HTTP_STOP 18432
const __HTTP_DONE 18632           # (that and 200)
# What a piece of an answer or a file may have.
const __HTTP_PIECE 65536
# A frame of HTTP/2 with so much of an answer, and its 9 bytes, is one record of TLS.
const _HTTP_CARRIED 16375
# So much of a file goes out before the others have a turn, however fast its client is.
const __HTTP_TURN_BYTES 1048576
# Room behind a head, for the bytes of a body.
const _HTTP_BEHIND 4096
# What a process counts has so much room in the memory that all of them see.
const _HTTP_NUMBERS 1024

# ---------------------------------------------------------------------------
#  Setting up
# ---------------------------------------------------------------------------

# How many spare ones of what a request needs are kept.
const __HTTP_SPARES 64
# A buffer that has grown to more than this is not.
const __HTTP_SPARE_BYTES 32768

# What a request and its answer need.
[*] -> [* | x:HttpExchange]
word __http_exchange_new
    http_server HttpServer.spare@ let x:HttpExchange in
        x if
            http_server x.next@ HttpServer.spare!
            http_server HttpServer.spares.addr -1 +!
            0 as HttpExchange x.next!
            x ret
        end
        HttpExchange.size halloc as HttpExchange x!
        x HttpExchange.size memzero
        HttpHead.size halloc as HttpHead x.head!
        HttpChunks.size halloc as HttpChunks x.chunks!
        256 strbuf_new x.headers!
        1024 strbuf_new x.body!
        4096 arena_new_heap x.memory!
        x
    end
end

[* | x:HttpExchange] -> [*]
word __http_exchange_free
    let x:HttpExchange in
        x.headers@ strbuf_free
        x.body@ strbuf_free
        x.input@ if x.input@ strbuf_free end
        x.memory@ arena_free
        x.head@ hfree
        x.chunks@ hfree
        x hfree
    end
end

# The request is over: the next one, whoever sends it, gets all this.
[* | x:HttpExchange] -> [*]
word __http_exchange_over
    http_server let x:HttpExchange s:HttpServer in
        s.spares@ __HTTP_SPARES >= x.headers@ strbuf_cap x.body@ strbuf_cap max __HTTP_SPARE_BYTES > or
        or-if x.input@ and-if x.input@ strbuf_cap __HTTP_SPARE_BYTES > end end if x __http_exchange_free ret end
        x.memory@ arena_reset drop
        x.input@ if x.input@ strbuf_reset drop end
        0 as HttpConn x.conn!
        HttpAnswer.waiting x.answer!
        200 x.status!
        0 x.typed!  0 x.left!  0 x.asked!  0 x.keep!  0 x.began!  0 x.sent!  0 as ptr x.data!
        s.spare@ x.next!  x s.spare!  1 s.spares+!
    end
end

[*] -> [* | n:int]
inline word __http_room_size http_server HttpServer.head_most@ _HTTP_BEHIND + end

# The connection has a room and an exchange.
[* | c:HttpConn] -> [*]
word _http_conn_take
    http_server let c:HttpConn s:HttpServer in
        c.exchange@ not if __http_exchange_new c.exchange!  c.exchange@ c HttpExchange.conn! end
        c.room@ if ret end
        s.rooms@ let room in
            room if room @ s.rooms!  -1 s.rooms_n+! else __http_room_size blk_alloc room! end
            room c.room!
        end
    end
end

# The connection needs neither, until its client says something.
[* | c:HttpConn] -> [*]
word _http_conn_give
    http_server let c:HttpConn s:HttpServer in
        c.exchange@ if c.exchange@ __http_exchange_over  0 as HttpExchange c.exchange! end
        c.room@ let room in
            room not if ret end
            0 as ptr c.room!  0 c.start!  0 c.have!
            s.rooms_n@ __HTTP_SPARES >= if room __http_room_size blk_free ret end
            room s.rooms@ !  room s.rooms!  1 s.rooms_n+!
        end
    end
end

[* | s:HttpServer] -> [*]
word __http_spares_free
    let s:HttpServer in
        while s.spare@ do s.spare@ s.spare@ HttpExchange.next@ s.spare! __http_exchange_free end
        while s.rooms@ do s.rooms@ dup @ s.rooms! s.head_most@ _HTTP_BEHIND + blk_free end
        0 s.spares!  0 s.rooms_n!
        s.from@ if s.from@ hm_free 0 as ptr s.from! end
    end
end

# A server with the limits above and no listener.  Most live as long as their
# program; http_server_free is for one that does not.
[*] -> [* | own s:HttpServer]
word http_server_new
    HttpServer.size halloc as HttpServer let s:HttpServer in
        s HttpServer.size memzero
        16384 s.head_most!  1048576 s.body_most!
        1024 s.connections!  100 s.per_address!  200 s.at_once!
        -1 as Fd s.passed!  -1 as Fd s.elder!
        10000 s.head_ms!  60000 s.idle_ms!  30000 s.move_ms!  240 s.slowest!  60000 s.answer_ms!  30000 s.stop_ms!
        s
    end
end

# Adds a listener for the address ("127.0.0.1", "::1"; "0.0.0.0" or "::" for
# every one) and the port, whose requests the word answers.  It is opened when
# the server starts.  -EINVAL is thrown for what is no address.
[*, s:HttpServer, address:str, port:int | handler:ptr(HttpExchange -> )] -> [* | l:HttpListener]
word http_listen_new
    HttpListener.size halloc as HttpListener let s:HttpServer address:str port handler l:HttpListener in
        l HttpListener.size memzero
        -1 as Fd l.socket!
        handler l.handler!
        l.address.addr address port sockaddr_ip! not if EINVAL neg throw end
        # (the last one of the list: they are opened in the order they were added)
        s.listeners.addr while dup @ do @ HttpListener.next.addr end l !
        l
    end
end

[*, s:HttpServer, address:str, port:int | handler:ptr(HttpExchange -> )] -> [*]
word http_listen http_listen_new drop end

# Opens the listener's socket.
[* | l:HttpListener] -> [* | err:Err]
word http_listener_open
    let l:HttpListener in
        l.transport@ let t:HttpTransport in
            t and-if t.listen@ end if l t.listen@ call else l.address.addr 4096 tcp_listen_sa end
        end
        ?ret
        dup l.socket! set_nonblocking
    end
end

# Opens the listener when it is not open: 0 when that fails, which is said on
# stderr.
[* | l:HttpListener] -> [* | ok:bool]
word _http_listener_open_or_say
    let l:HttpListener in
        l.socket@ 0 >= if 1 ret end
        l http_listener_open let err in
            err 0 == if 1 ret end
            "http_server: cannot listen on " ewrite_buf
            SOCKADDR_TEXT_SIZE halloc let text in
                l.address.addr text sockaddr_format ewrite_buf
                text hfree
            end
            ": " ewrite_buf err strerror eputs
            0
        end
    end
end

# Closes the listeners and frees the server, once http_run has returned.
[* | own s:HttpServer] -> [*]
word http_server_free
    let s:HttpServer in
        s.listeners@ let l:HttpListener in
            while l do
                l.socket@ 0 >= if l.socket@ sock_close end
                l l.next@ l! hfree
            end
        end
        s __http_spares_free
        s.heard@ if s.heard@ hfree end
        s.alt_svc@ nip if s.alt_svc@ str_free end
        s hfree
    end
end

# The port the listener has (the one the kernel picked, when it was 0); 0 when it is not open.
[* | l:HttpListener] -> [* | port:int]
word http_listener_port HttpListener.socket@ sock_local_port ignore end

# ---------------------------------------------------------------------------
#  Connections
# ---------------------------------------------------------------------------

[*] -> [* | ms:int]
word __now_ms monotonic_ns 1000000 / end

# Gives the connection that long from now.
[*, c:HttpConn | ms:int] -> [*]
word _http_allow __now_ms + HttpConn.deadline! end

# The client is waited for from now on, with a piece of a body or of an answer.
[* | c:HttpConn] -> [*]
word _http_waits let c:HttpConn in __now_ms c.waited_from! end end

# n bytes of it came or went: the next piece has its time.  Waiting that the bytes do not
# make up for adds up, and who sends a byte now and then comes to an end as well.
[*, c:HttpConn | n:int] -> [*]
word _http_moved
    http_server __now_ms let c:HttpConn n s:HttpServer now in
        s.slowest@ 0 > if c.slow_ms@ now c.waited_from@ - + n 1000 * s.slowest@ / - 0 max c.slow_ms! end
        now c.waited_from!
        now s.move_ms@ c.slow_ms@ - 0 max + c.deadline!
    end
end

# Fills in whom the connection is from.
[*, c:HttpConn | sa:ptr] -> [*]
word __http_peer
    let c:HttpConn sa in
        sa sockaddr_family AF_INET6 == if
            sa sockaddr_ip6 let ip in
                # (an IPv4 address in an IPv6 socket's form)
                ip @ 0 == ip 8 + be32@ 0xffff == and if
                    ip 12 + be32@ dup c.address!
                    c.peer.addr ipv4_format nip c.peer_len!
                else
                    ip @ c.address!
                    ip c.peer.addr ipv6_format nip c.peer_len!
                end
            end
        else
            sa sockaddr_ip4 dup c.address!
            c.peer.addr ipv4_format nip c.peer_len!
        end
    end
end

# A record for a connection or a request, on the server's list.
[*, l:HttpListener | socket:Fd] -> [* | c:HttpConn]
word __http_record
    HttpConn.size halloc as HttpConn
    let l:HttpListener socket:Fd c:HttpConn in
        c HttpConn.size memzero
        socket c.socket!
        l c.listener!
        http_server let s:HttpServer in
            s.conns@ c.next!
            s.conns@ if s.conns@ c HttpConn.prev! end
            c s.conns!
        end
        c
    end
end

# One connection more, or less, of this address.
[*, address:int | by:int] -> [*]
word __http_count
    http_server let address by s:HttpServer in
        s.from@ not if 64 hm_new s.from! end
        address _http_from by + let n in
            n 0 > if s.from@ address n hm_set else s.from@ address hm_remove drop end drop
        end
        s.open.addr by +!
        s.board@ if s.board@ s.slot@ 8 * + s.open@ ! end
    end
end

# Whether another process has so many connections less that new ones should be its.
[* | s:HttpServer] -> [* | bool]
word __http_over_share?
    let s:HttpServer in
        s.board@ not if 0 ret end
        s.open@ s.board_n@ for i in
            s.board@ i 8 * + @ let n in n 0 < if s.open@ else n end end min
        end
        let least in s.open@ least least 8 / + 1 + > end
    end
end

# How many connections the address has.
[* | address:int] -> [* | n:int]
word _http_from
    http_server HttpServer.from@ let address from in
        from not if 0 ret end
        from address hm_find if as int else drop 0 end
    end
end

# The record of a new connection; sa: its client's address.
[*, l:HttpListener, sa:ptr | socket:Fd] -> [* | c:HttpConn]
word __http_conn_new
    let l:HttpListener sa socket:Fd in
        l socket __http_record let c:HttpConn in
            c sa __http_peer
            c.address@ 1 __http_count
            c
        end
    end
end

# The record of a connection that has no socket of its own, with that client.
[*, l:HttpListener | sa:ptr] -> [* | c:HttpConn]
word _http_conn_new_from
    let l:HttpListener sa in
        l -1 as Fd __http_record let c:HttpConn in
            c sa __http_peer
            c.address@ 1 __http_count
            c
        end
    end
end

# The record of a request that comes over the connection beside others.  It has its
# memory, where its head may go.
[*, parent:HttpConn | w:HttpCarrier] -> [* | c:HttpConn]
word _http_request_new
    over HttpConn.listener@ -1 as Fd __http_record let p:HttpConn w:HttpCarrier c:HttpConn in
        w c.carrier!
        p c.parent!
        p.address@ c.address!
        c.peer.addr p.peer.addr p.peer_len@ memcpy 2drop
        p.peer_len@ c.peer_len!
        HttpPhase.answering c.phase!
        __http_exchange_new c.exchange!  c.exchange@ c HttpExchange.conn!
        c http_server HttpServer.answer_ms@ _http_allow
        c
    end
end

# Takes the record off the list and frees it; a connection is closed.
[* | c:HttpConn] -> [*]
word _http_conn_free
    let c:HttpConn in
        c.prev@ if c.prev@ c.next@ HttpConn.next! else http_server c.next@ HttpServer.conns! end
        c.next@ if c.next@ c.prev@ HttpConn.prev! end
        c.parent@ not if
            c.address@ -1 __http_count
            c.listener@ HttpListener.transport@ let t:HttpTransport in
                t and-if t.close@ end if c t.close@ call end
            end
            c.socket@ 0 >= if c.socket@ sock_close end
        end
        c _http_conn_give
        c hfree
    end
end

# One read of the socket, once it has something: -EAGAIN when it had nothing after all.
[*, c:HttpConn, buf:ptr | n:int] -> [* | n:int]
word __http_socket_read
    let c:HttpConn buf n in
        c.dry@ if c.socket@ POLLIN await_drained end
        # (recv and send are shorter ways through the kernel than read and write)
        c.socket@ buf n 0 0 0 syscall.recvfrom let got in
            # (less than there was room for: the next read would find nothing)
            got n < got 0 > got EAGAIN neg == or and c.dry!
            got
        end
    end
end

# Up to n bytes from the client: how many; 0 or less when no more come.
[*, c:HttpConn, buf:ptr | n:int] -> [* | n:int]
word _http_conn_read
    let c:HttpConn buf n in
        c.listener@ HttpListener.transport@ let t:HttpTransport in
            t if c buf n t.read@ call else
                begin
                    c buf n __http_socket_read let got in
                        got EAGAIN neg == got EINTR neg == or not if got break end
                    end
                again
            end
        end
    end
end

# What a read says that ended before anything came, for _http_conn_read_until.
const HTTP_STIRRED -1000

# As _http_conn_read, but for ms milliseconds at the most: HTTP_STIRRED when they are over,
# with _http_rouse, and when the server is to end.
[*, c:HttpConn, buf:ptr, n:int | ms:int] -> [* | n:int]
word _http_conn_read_until
    let c:HttpConn buf n ms in
        __now_ms ms + 1 max c.waits_to!
        1 c.stirs!
        c.listener@ HttpListener.transport@ let t:HttpTransport in
            t if c buf n t.read@ call else
                begin
                    c buf n __http_socket_read let got in
                        got EAGAIN neg == got EINTR neg == or not if got break end
                        c.waits_to@ 0 == if HTTP_STIRRED break end
                    end
                again
            end
        end
        0 c.stirs! 0 c.waits_to!
    end
end

# n bytes to the client, 0 when it is gone.
[*, c:HttpConn, buf:ptr | n:int] -> [* | ok:bool]
word _http_conn_write
    let c:HttpConn buf n in
        c.listener@ HttpListener.transport@ let t:HttpTransport in
            t if c buf n t.write@ call else
                c.socket@ buf n MSG_NOSIGNAL 0 0 syscall.sendto 0 max let out in
                    out n == or-if c.socket@ buf out + n out - async_write_all 0 == end
                end
            end
        end
    end
end

# All of the text to the client, in pieces: each that is taken buys time for
# the next.  0 when the client is gone.
[*, c:HttpConn | text:str] -> [* | ok:bool]
word __http_conn_write
    let c:HttpConn text:str in
        c _http_waits
        while text.len 0 > do
            text.len __HTTP_PIECE min let n in
                c text.ptr n _http_conn_write not if 0 ret end
                text.ptr n + text.len n - text!
                c n _http_moved
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  The request
# ---------------------------------------------------------------------------

[* | x:HttpExchange] -> [* | method:str in x]
word req_method HttpExchange.head@ HttpHead.method@ end

# The path as it was sent, percent-encoded: it starts with a '/' (or is "*").
[* | x:HttpExchange] -> [* | path:str in x]
word req_path HttpExchange.head@ HttpHead.path@ end

# What follows the path's '?', "" without one.
[* | x:HttpExchange] -> [* | query:str in x]
word req_query HttpExchange.head@ HttpHead.query@ end

# The host the client asked for, with a port when it was sent.
[* | x:HttpExchange] -> [* | host:str in x]
word req_host HttpExchange.head@ HttpHead.host@ end

# A header of the request, its name in any case: "" and 0 without one.
[*, x:HttpExchange | name:str] -> [*, value:str in x | found:bool]
word req_field rot HttpExchange.head@ -rot http_head_field end

# n bytes of memory that are good until the handler returns.
[*, x:HttpExchange | n:int] -> [* | p:ptr]
word req_alloc
    let x:HttpExchange n in
        x.memory@ n arena_alloc
    end
end

# The client's address as text, without its port.
[* | x:HttpExchange] -> [* | address:str in x]
word req_peer HttpExchange.conn@ let c:HttpConn in c.peer.addr c.peer_len@ end end

# 1 when the request came over TLS.
[* | x:HttpExchange] -> [* | bool]
word req_secure? HttpExchange.conn@ HttpConn.listener@ HttpListener.transport@ 0 != end

# A request a browser sends for a page of another site: it says so
# (Sec-Fetch-Site), an old one gives that page's Origin.  Programs send neither.
[* | x:HttpExchange] -> [* | bool]
word req_foreign?
    let x:HttpExchange in
        x "Sec-Fetch-Site" req_field if "same-origin" 2over streq -rot "none" streq or not ret end 2drop
        x "Origin" req_field if
            2dup "://" index_of dup 0 < if drop 2drop 1 ret end
            3 + let a n k in a k + n k - x req_host streq_ci not end ret
        end 2drop
        0
    end
end

# Ends the handler with that status (400 to 599) and its error page.  When a
# part of the answer is out already, the connection is cut instead.
[* | status:int] -> [*]
word http_refuse __HTTP_STOP + throw end
noreturn

# Ends the handler, with the answer that it has made: from a word that it calls, after a
# redirect for one.
[*] -> [*]
word http_done __HTTP_DONE throw end
noreturn

# Whether that was thrown by http_done.
[* | e:int] -> [* | bool]
word _http_is_done? err_code __HTTP_DONE == end

# Ends the handler: its client is gone.
[*] -> [*]
word __http_gone __HTTP_STOP throw end
noreturn

# More bytes of a body into the connection's room; the client is gone when
# none come.
[* | c:HttpConn] -> [*]
word __http_fill
    let c:HttpConn in
        c.exchange@ HttpExchange.head@ HttpHead.bytes@ let base in
            # (used bytes make room; the head stays, its pieces are looked at)
            c.start@ base > if
                c.room@ base + c.room@ c.start@ + c.have@ c.start@ - memmove
                c.have@ c.start@ - base + c.have!
                base c.start!
            end
        end
        c _http_waits
        c c.room@ c.have@ + http_server HttpServer.head_most@ _HTTP_BEHIND + c.have@ - _http_conn_read
        dup 0 <= if drop c.late@ if 408 http_refuse else __http_gone end end
        dup c.have@ + c.have!
        c swap _http_moved
    end
end

# Up to n bytes of the request's body: how many, 0 at its end.  It takes a
# body of any size; req_body is for those that fit in memory.
[*, x:HttpExchange, buf:ptr | n:int] -> [* | n:int]
word req_read
    let x:HttpExchange buf n in
        n 0 <= if 0 ret end
        x.conn@ x.head@ let c:HttpConn h:HttpHead in
            x.left@ 0 == if 0 ret end
            c.carrier@ if x buf n c.carrier@ HttpCarrier.read@ call dup 0 < if __http_gone end ret end
            x.asked@ not if
                1 x.asked!
                x.answer@ HttpAnswer.waiting == and-if c "HTTP/1.1 100 Continue\r\n\r\n" __http_conn_write not end if __http_gone end
            end
            h.chunked@ if
                begin
                    x.chunks@ c.room@ c.start@ + c.have@ c.start@ - n min http_chunks_next
                    let piece:str used status in
                        buf piece memcpy 2drop
                        used c.start@ + c.start!
                        status 400 == if 0 x.keep! 0 x.left! 400 http_refuse end
                        status 200 == if 0 x.left! end
                        piece.len 0 != status 200 == or if piece.len ret end
                        # (a line longer than n: it is looked at whole)
                        used 0 == if
                            c.have@ c.start@ - n > n _HTTP_BEHIND < and if _HTTP_BEHIND n! continue end
                            c __http_fill
                        end
                    end
                again
            end
            c.have@ c.start@ - n min x.left@ min let had in
                had 0 > if
                    buf c.room@ c.start@ + had memcpy 2drop
                    had c.start@ + c.start!
                    x.left@ had - x.left!
                    had ret
                end
            end
            # (nothing is waiting here: straight to where it is wanted)
            c _http_waits
            c buf n x.left@ min _http_conn_read let got in
                got 0 <= if c.late@ if 408 http_refuse else __http_gone end end
                x.left@ got - x.left!
                c got _http_moved
                got
            end
        end
    end
end

# The request's whole body, "" without one; 413 is the answer when it is
# longer than HttpServer.body_most.  It is good until the handler returns.
[* | x:HttpExchange] -> [* | body:str in x]
word req_body
    http_server HttpServer.body_most@ let x:HttpExchange most in
        x.head@ HttpHead.length@ most > if 413 http_refuse end
        x.input@ not if 4096 strbuf_new x.input! end
        begin
            x.input@ 4096 strbuf_reserve let sb in
                x sb strbuf_data sb strbuf_len + sb strbuf_cap sb strbuf_len - req_read
                dup 0 == if drop sb strbuf_str ret end
                sb 8 + swap +!
                sb strbuf_len most > if 413 http_refuse end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  The answer
# ---------------------------------------------------------------------------

# A status' name; "" for one that has none here.
[* | status:int] -> [* | name:str]
word http_status_name
    match
        [200] => "OK"
        [201] => "Created"
        [202] => "Accepted"
        [204] => "No Content"
        [206] => "Partial Content"
        [301] => "Moved Permanently"
        [302] => "Found"
        [303] => "See Other"
        [304] => "Not Modified"
        [307] => "Temporary Redirect"
        [308] => "Permanent Redirect"
        [400] => "Bad Request"
        [401] => "Unauthorized"
        [403] => "Forbidden"
        [404] => "Not Found"
        [405] => "Method Not Allowed"
        [406] => "Not Acceptable"
        [408] => "Request Timeout"
        [409] => "Conflict"
        [410] => "Gone"
        [411] => "Length Required"
        [412] => "Precondition Failed"
        [413] => "Content Too Large"
        [414] => "URI Too Long"
        [415] => "Unsupported Media Type"
        [416] => "Range Not Satisfiable"
        [417] => "Expectation Failed"
        [421] => "Misdirected Request"
        [422] => "Unprocessable Content"
        [426] => "Upgrade Required"
        [429] => "Too Many Requests"
        [431] => "Request Header Fields Too Large"
        [500] => "Internal Server Error"
        [501] => "Not Implemented"
        [502] => "Bad Gateway"
        [503] => "Service Unavailable"
        [504] => "Gateway Timeout"
        [505] => "HTTP Version Not Supported"
        [_] => ""
    end
end

# The answer's status, 200 when none is set.
[*, x:HttpExchange | status:int] -> [*]
word resp_status HttpExchange.status! end

# Adds a header to the answer.  -EINVAL is thrown for a name or a value that
# could end the header early (a \r or \n that came from a client), and for the
# headers the server writes itself: Content-Length, Transfer-Encoding,
# Connection and Date.
[*, x:HttpExchange, name:str | value:str] -> [*]
word resp_header
    let x:HttpExchange name:str value:str in
        name http_token? value http_value? and not
        name "Content-Length" streq_ci or name "Transfer-Encoding" streq_ci or
        name "Connection" streq_ci or name "Date" streq_ci or if EINVAL neg throw end
        name "Content-Type" streq_ci if 1 x.typed! end
        x.headers@ name strbuf_append ": " strbuf_append value strbuf_append "\r\n" strbuf_append drop
    end
end

# What the answer is, such as "text/html; charset=utf-8" (plain text when it is
# not said).
[*, x:HttpExchange | type:str] -> [*]
word resp_type "Content-Type" 2swap resp_header end

# Adds to the answer's body.
[*, x:HttpExchange | text:str] -> [*]
word resp_write rot HttpExchange.body@ -rot strbuf_append drop end

# The string buffer that holds what is not sent of the answer's body.
[* | x:HttpExchange] -> [* | sb:ptr]
word resp_buffer HttpExchange.body@ end

# Sends the client elsewhere, with 303 (it asks for the new place with GET).
[*, x:HttpExchange | where:str] -> [*]
word resp_redirect
    let x:HttpExchange where:str in
        x 303 resp_status
        x "Location" where resp_header
    end
end

# Appends the date header; its text is made once a second.
[* | sb:ptr] -> [* | sb:ptr]
word __http_date
    realtime_ns 1000000000 / http_server let sb now s:HttpServer in
        s.date_for@ now != if
            32 strbuf_new "%a, %d %b %Y %H:%M:%S GMT" now 0 strbuf_append_time let text in
                s.date.addr text strbuf_str 29 min memcpy 2drop
                text strbuf_free
            end
            now s.date_for!
        end
        sb "Date: " strbuf_append s.date.addr 29 strbuf_append "\r\n" strbuf_append
    end
end

# 1 for a status whose answers have no body.
[* | status:int] -> [* | bool]
word __http_bodyless? let st in st 204 == st 304 == or st 200 < or end end

# 1 when what is left of the request's body is little enough to be read for the
# next request's sake.
[* | x:HttpExchange] -> [* | bool]
word __http_skippable?
    let x:HttpExchange in
        x.left@ 0 == if 1 ret end
        # (a client that waits for "100 Continue" may send it or not)
        x.asked@ not if 0 ret end
        x.head@ HttpHead.chunked@ x.left@ __HTTP_PIECE <= or
    end
end

# The answer's head in a new buffer.  length: the body's, -1 for one in chunks
# (or, for HTTP/1.0, one that ends with the connection).
[*, x:HttpExchange | length:int] -> [* | own sb:ptr]
word __http_answer_head
    let x:HttpExchange length in
        length 0 < x.head@ HttpHead.minor@ 0 == and if 0 x.keep! end
        http_server HttpServer.stopping@ x __http_skippable? not or if 0 x.keep! end
        512 x.headers@ strbuf_len + strbuf_new
        "HTTP/1.1 " strbuf_append x.status@ strbuf_append_int ' ' strbuf_append_char
        x.status@ http_status_name strbuf_append "\r\n" strbuf_append
        __http_date
        http_server HttpServer.alt_svc@ nip and-if x.conn@ HttpConn.listener@ HttpListener.transport@ let t:HttpTransport in t and-if t.serve@ 0 == end end end if
            "Alt-Svc: " strbuf_append http_server HttpServer.alt_svc@ strbuf_append "\r\n" strbuf_append
        end
        http_server HttpServer.https_only_s@ 0 > and-if x.conn@ HttpConn.listener@ HttpListener.transport@ 0 != end if
            "Strict-Transport-Security: max-age=" strbuf_append http_server HttpServer.https_only_s@ strbuf_append_int "\r\n" strbuf_append
        end
        x.headers@ strbuf_str strbuf_append
        x.status@ __http_bodyless? not if
            x.typed@ not if "Content-Type: text/plain; charset=utf-8\r\n" strbuf_append end
            # (a browser takes it for what it is said to be, not for what it looks like)
            "X-Content-Type-Options: nosniff\r\n" strbuf_append
            length 0 >= if
                "Content-Length: " strbuf_append length strbuf_append_int "\r\n" strbuf_append
            elif x.head@ HttpHead.minor@ 0 != if
                "Transfer-Encoding: chunked\r\n" strbuf_append
            end
        end
        x.keep@ not if "Connection: close\r\n" strbuf_append
        elif x.head@ HttpHead.minor@ 0 == if "Connection: keep-alive\r\n" strbuf_append end
        "\r\n" strbuf_append
    end
end

# 1 when the answer's body is not to be sent: to a HEAD request, or with a
# status that has none.
[* | x:HttpExchange] -> [* | bool]
word __http_silent?
    let x:HttpExchange in x.head@ HttpHead.method@ "HEAD" streq x.status@ __http_bodyless? or end
end

# Sends a buffer made here and frees it.
[*, c:HttpConn | own sb:ptr] -> [* | ok:bool]
word __http_send_buffer
    let c:HttpConn sb in
        defer sb strbuf_free end
        c sb strbuf_str __http_conn_write
    end
end

# As __http_send_buffer, for a head that sendfile sends the body behind: they go together.
[*, c:HttpConn | own sb:ptr] -> [* | ok:bool]
word __http_send_first
    let c:HttpConn sb in
        defer sb strbuf_free end
        # (MSG_NOSIGNAL, MSG_MORE)
        c.socket@ sb strbuf_str 0xc000 0 0 syscall.sendto 0 max let sent in
            sent sb strbuf_len == if 1 ret end
            c sb strbuf_data sent + sb strbuf_len sent - __http_conn_write
        end
    end
end

# Sends the head (0: it is out already), which is freed, and a piece of the body by the
# request's carrier.
[*, x:HttpExchange, own head:ptr, text:str | last:bool] -> [* | ok:bool]
word __http_carry
    let x:HttpExchange head text:str last in
        defer head if head strbuf_free end end
        x head text last x.conn@ HttpConn.carrier@ HttpCarrier.send@ call
    end
end

# Sends what was written so far; the rest of the answer follows, in chunks.
# The handler ends when the client is gone.
[* | x:HttpExchange] -> [*]
word resp_flush
    let x:HttpExchange in
        x.conn@ x.body@ let c:HttpConn body in
            0 as ptr
            x.answer@ HttpAnswer.waiting == if
                drop x -1 __http_answer_head
                HttpAnswer.streaming x.answer!
            end
            x __http_silent? if body strbuf_reset drop end
            c.carrier@ if
                body strbuf_len x.sent.addr swap +!
                x swap body strbuf_str 0 __http_carry
                body strbuf_reset drop
                not if 0 x.keep! __http_gone end
                ret
            end
            body strbuf_len 0 > if
                dup 0 == if drop body strbuf_len 32 + strbuf_new end
                body strbuf_len x.sent.addr swap +!
                x.head@ HttpHead.minor@ let chunked in
                    chunked if body strbuf_len strbuf_append_hex "\r\n" strbuf_append end
                    body strbuf_str strbuf_append
                    chunked if "\r\n" strbuf_append end
                end
                body strbuf_reset drop
            end
            dup 0 == if drop ret end
            c swap __http_send_buffer not if 0 x.keep! __http_gone end
        end
    end
end

# Sends `count` bytes of the file from `first` on as the whole body.  A file
# that is shorter by then cuts the connection.
[*, x:HttpExchange, file:Fd, first:int | count:int] -> [*]
word resp_file
    let x:HttpExchange file:Fd first count in
        x.answer@ HttpAnswer.waiting != if EINVAL neg throw end
        x.conn@ let c:HttpConn in
            HttpAnswer.streaming x.answer!
            c.carrier@ if
                x x count __http_answer_head "" x __http_silent? count 0 == or __http_carry
            elif c.listener@ HttpListener.transport@ count 0 == or x __http_silent? or if c x count __http_answer_head __http_send_buffer
            else c x count __http_answer_head __http_send_first end
            not if __http_gone end
            x __http_silent? if HttpAnswer.sent x.answer! ret end
            count x.sent!
            c.listener@ HttpListener.transport@ c.carrier@ or if
                # (pieces that the carrier need not cut up)
                c.carrier@ if _HTTP_CARRIED 2 * else 32768 end x.body@ strbuf_reset 32768 strbuf_reserve strbuf_data let piece buf in
                    while count 0 > do
                        file buf count piece min first syscall.pread64
                        dup 0 <= if drop __http_gone end
                        let n in
                            c.carrier@ if x 0 as ptr buf n count n == __http_carry else c buf n __http_conn_write end
                            not if __http_gone end
                            n first+!  count n - count!
                            first piece / 32 % 0 == if yield end
                        end
                    end
                end
            else
                c _http_waits
                while count 0 > do
                    # (sendfile moves `first` on by itself)
                    c.socket@ file &first count __HTTP_TURN_BYTES min syscall.sendfile
                    dup EAGAIN neg == if
                        drop c.socket@ await_writable
                    elif dup EINTR neg == if
                        drop
                    elif dup 0 <= if
                        drop __http_gone
                    else
                        dup __HTTP_TURN_BYTES == if yield end
                        c over _http_moved
                        count swap - count!
                    end
                end
            end
            HttpAnswer.sent x.answer!
        end
    end
end

# How many bytes are on their way to the client, which has not said yet that it has them:
# for a handler that leaves out what a slow client would only see too late.
[* | x:HttpExchange] -> [* | n:int]
word resp_unsent
    HttpExchange.conn@ let c:HttpConn in
        c.parent@ if c.parent@ c! end
        # (SIOCOUTQ)
        0 let n in c.socket@ 0x5411 &n syscall.ioctl 0 < if 0 else n 0xffffffff band end end
    end
end

# Gives the handler that long from now: for one that waits, between two
# flushes, for something to tell.
[*, x:HttpExchange | ms:int] -> [*]
word http_allow swap HttpExchange.conn@ swap _http_allow end

const __HTTP_POLLRDHUP 8192

# Waits in a handler until another task calls http_wake for this exchange: 1,
# or 0 when ms milliseconds have passed or the server is to end (http_stopping?).
# A http_wake that came before counts.  When the client goes, the handler ends
# here, its defers run.
[*, x:HttpExchange | ms:int] -> [* | woken:bool]
word http_wait
    swap HttpExchange.conn@ let ms c:HttpConn in
        c.woken@ not http_stopping? not and if
            __now_ms ms + 1 max c.waits_to!
            c ms http_server HttpServer.answer_ms@ + _http_allow
            # (a request beside others: its connection ends this task when the client goes)
            c.parent@ if task_park else c.socket@ __HTTP_POLLRDHUP await_fd end
            # (neither http_wake nor the clock: the client has closed)
            c.waits_to@ if 0 c.waits_to! __http_gone end
        end
        c.woken@ 0 c.woken!
    end
end

# The handler goes on that waits, or will wait, for it with http_wait.
[* | x:HttpExchange] -> [*]
word http_wake HttpExchange.conn@ dup 1 HttpConn.woken! _http_rouse end

# What http_wait or a read waits for has come, if one does.
[* | c:HttpConn] -> [*]
word _http_rouse
    let c:HttpConn in
        c.waits_to@ if 0 c.waits_to! c.task@ _task_rouse end
    end
end

# The longest text http_tell can say.
const HTTP_TELL_MOST 4096

# Says a text to every process of the server: `told` of each is called with it,
# this one's before http_tell returns.  One over HTTP_TELL_MOST bytes throws -EMSGSIZE,
# also when there is only one process.
[* | text:str] -> [*]
word http_tell
    http_server let text:str s:HttpServer in
        text.len HTTP_TELL_MOST > if EMSGSIZE neg throw end
        s.told@ if text s.told@ call end
        s.tell@ if text s.tell@ call end
    end
end

# 1 when the server is about to end: a handler that goes on for long returns.
[*] -> [* | bool]
word http_stopping? http_server HttpServer.stopping@ end

# ---------------------------------------------------------------------------
#  One exchange
# ---------------------------------------------------------------------------

# Nothing of the answer that was begun is left.
[* | x:HttpExchange] -> [*]
word __http_answer_reset
    let x:HttpExchange in
        x.headers@ strbuf_reset drop
        x.body@ strbuf_reset drop
        0 x.typed!
        0 x.sent!
        HttpAnswer.waiting x.answer!
    end
end

# The answer to a request that is refused.
[*, x:HttpExchange | status:int] -> [*]
word __http_error_page
    let x:HttpExchange status in
        x __http_answer_reset
        x status resp_status
        http_server HttpServer.on_error@ let page in
            page if
                try x status page call 1 catch drop 0 end if ret end
                x __http_answer_reset
                x status resp_status
            end
        end
        x.body@ status strbuf_append_int ' ' strbuf_append_char
        status http_status_name strbuf_append '\n' strbuf_append_char drop
    end
end

# What is left of the answer goes out: 0 when the client is gone.
[* | x:HttpExchange] -> [* | ok:bool]
word __http_finish
    let x:HttpExchange in
        x.answer@ HttpAnswer.sent == if 1 ret end
        x.answer@ HttpAnswer.streaming == if
            try x resp_flush 1 catch drop 0 end not if 0 ret end
            x.conn@ HttpConn.carrier@ if x 0 as ptr "" 1 __http_carry ret end
            x __http_silent? x.head@ HttpHead.minor@ 0 == or if 1 ret end
            x.conn@ "0\r\n\r\n" __http_conn_write ret
        end
        HttpAnswer.sent x.answer!
        x.status@ __http_bodyless? if x.body@ strbuf_reset drop end
        x x.body@ strbuf_len __http_answer_head
        x.conn@ HttpConn.carrier@ if
            x __http_silent? if x.body@ strbuf_reset drop end
            x.body@ strbuf_len x.sent!
            x swap x.body@ strbuf_str 1 __http_carry ret
        end
        x __http_silent? not if
            x.body@ strbuf_len x.sent!
            # (a small one goes with its head in one piece)
            x.body@ strbuf_len __HTTP_PIECE <= if
                x.body@ strbuf_str strbuf_append
            else
                x.conn@ swap __http_send_buffer not if 0 ret end
                x.conn@ x.body@ strbuf_str __http_conn_write ret
            end
        end
        x.conn@ swap __http_send_buffer
    end
end

# How many addresses are remembered, and in how many places one can be.
const __HTTP_HEARD 4096
const __HTTP_NEAR 8

# Whether the address has asked too often: each request takes a second / per_second to be
# made up for, and may be ahead by at_once of them.  When all the places of an address
# are taken it gets the one that is free first.
[*, s:HttpServer | address:int] -> [* | bool]
word __http_often?
    let s:HttpServer address in
        s.per_second@ 0 <= if 0 ret end
        s.heard@ not if __HTTP_HEARD 16 * halloc dup __HTTP_HEARD 16 * memzero s.heard! end
        monotonic_ns 1000 / 1000000 s.per_second@ / 1 max 0
        s.heard@ address mix64 __HTTP_HEARD __HTTP_NEAR / 1 - band __HTTP_NEAR * 16 * +
        let now step best at in
            at best!
            __HTTP_NEAR for i in
                at i 16 * + let p in
                    p @ address == if p best! break end
                    p 8 + @ best 8 + @ < if p best! end
                end
            end
            best @ address == if best 8 + @ now max else now end let until in
                until now - s.at_once@ 1 - 0 max step * > if 1 ret end
                best address !  best 8 + until step + !
            end
            0
        end
    end
end

# Runs the handler and sends its answer: 0 when the connection is of no more
# use.
[* | x:HttpExchange] -> [* | ok:bool]
word __http_answer
    let x:HttpExchange in
        http_server x.conn@ HttpConn.address@ __http_often? if
            x 429 __http_error_page  x "Retry-After" "1" resp_header
            x __http_finish ret
        end
        try
ifdef L2_WEB_DEBUG
            x web_debug_answers? if 0 else x x.conn@ HttpConn.listener@ HttpListener.handler@ call 0 end
elsedef
            x x.conn@ HttpConn.listener@ HttpListener.handler@ call 0
endif
        catch
            dup err_code __HTTP_STOP - let status in
                status 0 >= status 600 < and if
                    drop status
                    status 0 == if drop -1 elif status __HTTP_DONE __HTTP_STOP - == if drop 0 end
                else
                    "http_server: " ewrite_buf x req_method ewrite_buf " " ewrite_buf x req_path ewrite_buf
                    ": " ewrite_buf dup err_msg eputs
                    err_free
                    500
                end
            end
        end
        let status in
            status 0 < if 0 ret end
            status 0 > if
                x.answer@ HttpAnswer.waiting != if 0 ret end
                x status __http_error_page
            end
        end
        x __http_finish
    end
end

# Reads what the handler left of the request's body, when it is little: 0 when
# the next request cannot be found.
[* | x:HttpExchange] -> [* | ok:bool]
word __http_skip_body
    let x:HttpExchange in
        x.left@ 0 == if 1 ret end
        x __http_skippable? not if 0 ret end
        try
            __HTTP_PIECE let most in
                while x.left@ 0 != most 0 > and do
                    x x.body@ strbuf_reset 4096 strbuf_reserve strbuf_data 4096 req_read most swap - most!
                end
            end
            x.left@ 0 ==
        catch drop 0 end
    end
end

# ---------------------------------------------------------------------------
#  One connection
# ---------------------------------------------------------------------------

# Waits for the client's next word.  Most connections do that most of the time: they keep
# no memory for a request meanwhile, and those that have one share what is in the
# processor's caches.
[* | c:HttpConn] -> [*]
word __http_rest
    let c:HttpConn in
        c.listener@ HttpListener.transport@ let t:HttpTransport in
            t if
                c.requests@ and-if t.ready@ end if c _http_conn_give c t.ready@ call end
            elif c.dry@ if
                c _http_conn_give
                c.socket@ POLLIN await_drained
                0 c.dry!
            end
        end
        c.exchange@ and-if c.room@ end not if c _http_conn_take end
        0 c.start!  0 c.have!
    end
end

# Reads the next request's head: 200, the status to refuse it with, or 0 when
# the client has none.
[* | c:HttpConn] -> [* | status:int]
word __http_read_head
    http_server let c:HttpConn s:HttpServer in
        0 c.late!
        HttpPhase.idle c.phase!
        c c.requests@ if s.idle_ms@ else s.head_ms@ end _http_allow
        c.have@ c.start@ > if
            # (what came behind the last request is this one's start)
            c.room@ c.room@ c.start@ + c.have@ c.start@ - memmove
            c.have@ c.start@ - c.have!
            0 c.start!
        else
            c __http_rest
        end
        c.exchange@ 0 let x:HttpExchange seen in
            begin
                c.have@ 0 > if
                    c.phase@ HttpPhase.idle == if
                        HttpPhase.reading c.phase!
                        c s.head_ms@ _http_allow
                    end
                    c.room@ c.have@ s.head_most@ min seen http_head_end let n in
                        n HTTP_BROKEN == if 400 ret end
                        n 0 > if
                            n c.start!
                            x.head@ c.room@ c.have@ n http_head_read ret
                        end
                    end
                    c.have@ s.head_most@ >= if
                        c.room@ c.have@ 10 index_of_byte 0 < if 414 else 431 end ret
                    end
                    c.have@ seen!
                end
                c c.room@ c.have@ + s.head_most@ c.have@ - _http_conn_read let n in
                    n 0 <= if c.late@ c.have@ 0 > and if 408 else 0 end ret end
                    n c.have@ + c.have!
                end
            again
        end
    end
end

# The client may still be sending.  Closing with its bytes unread would throw
# away the answer on its way to it, so they are read, for a second.
[* | c:HttpConn] -> [*]
word _http_drain
    let c:HttpConn in
        HttpPhase.closing c.phase!
        c 1000 _http_allow
        # (its goodbye comes before the end of what is sent)
        c.listener@ HttpListener.transport@ let t:HttpTransport in t if c t.close@ call end end
        c.socket@ SHUT_WR sock_shutdown ignore
        c _http_conn_take
        while c.socket@ c.room@ http_server HttpServer.head_most@ async_read ignore 0 > do end
    end
end

# Runs the handler for the request whose head was read, with that status (200: it is
# fine), and sends the answer: 1 when that went well and the connection may go on.
[*, c:HttpConn | status:int] -> [* | ok:bool]
word _http_exchange
    http_server 2 pick HttpConn.exchange@ let c:HttpConn status s:HttpServer x:HttpExchange in
        HttpPhase.answering c.phase!
        c s.answer_ms@ _http_allow
        monotonic_ns x.began!
        0 c.woken!
        c.requests@ 1 + c.requests!
        s.served.addr 1 +!
        x __http_answer_reset
        200 x.status!
        0 as ptr x.data!
        x.input@ if x.input@ strbuf_reset drop end
        x.head@ let h:HttpHead in
            status 200 == if
                h.keep@ x.keep!
                h.expects@ not x.asked!
                h.chunked@ if -1 else h.length@ end x.left!
                x.chunks@ HttpChunks.size memzero
                x.memory@ arena-scope-in x __http_answer end
            else
                # (its answer is one to an HTTP/1.1 GET, whatever it was)
                0 x.keep!
                0 x.left!
                h HttpHead.fields.offset memzero
                1 h.minor!
                # (on_error's page takes memory as a handler does)
                x.memory@ arena-scope-in x status __http_error_page x __http_finish end
            end
        end
        s.log@ if try x s.log@ call catch err_free end end
    end
end

# How a client that speaks HTTP/2 begins, as far as it looks like a head.
const __HTTP2_FIRST "PRI * HTTP/2.0\r\n\r\n"

# One request and its answer: 1 when the connection goes on.
[* | c:HttpConn] -> [* | more:bool]
word __http_exchange
    http_server let c:HttpConn s:HttpServer in
        c __http_read_head c.exchange@ let status x:HttpExchange in
            status 0 == if 0 ret end
            status 505 == c.requests@ 0 == and s.http2@ 0 != and and-if c.room@ c.start@ __HTTP2_FIRST streq end if
                c s.http2@ call 0 ret
            end
            x.memory@ arena_reset drop
            c status _http_exchange not if 0 ret end
            x.keep@ and-if x __http_skip_body end if 1 ret end
            # (a request that was read to its end: nothing more comes)
            status 200 == x.left@ 0 == and c.have@ c.start@ == and not if c _http_drain end
            0
        end
    end
end

# The task of a connection.
[* | c:HttpConn] -> [*]
word __http_client
    let c:HttpConn in
        defer c _http_conn_free end
        current_task c.task!
        c http_server HttpServer.head_ms@ _http_allow
        c.listener@ HttpListener.transport@ let t:HttpTransport in
            t if c t.open@ call not if ret end end
        end
        while c __http_exchange do end
    end
end

# ---------------------------------------------------------------------------
#  The server's tasks
# ---------------------------------------------------------------------------

# Ends a connection from outside its task, whatever that waits for: its
# defers, the handler's too, run and close what is open.
[* | c:HttpConn] -> [*]
word _http_cut
    let c:HttpConn in
        c.parent@ if c c.carrier@ HttpCarrier.cut@ call ret end
        c.socket@ SHUT_RDWR sock_shutdown ignore
        c.task@ if c.task@ cancel_task end
    end
end

# Ends the connection that has waited longest for a next request, if any does.
[*] -> [*]
word __http_make_room
    0 as HttpConn http_server HttpServer.conns@ let oldest:HttpConn c:HttpConn in
        while c do
            c.phase@ HttpPhase.idle == c.requests@ 0 > and if
                oldest 0 == or-if c.deadline@ oldest.deadline@ < end if c oldest! end
            end
            c.next@ c!
        end
        oldest if oldest _http_cut end
    end
end

# How many connections a listener's task takes at most before the others go on.  It begins
# with one, so that a few that come at once are shared by the processes; when more wait
# each time, twice as many: a crowd would wait long for the rounds of a busy server.
const __HTTP_TAKE 32
const __HTTP_TURN 16             # after so many it is another process' turn
# A process with more than its share leaves the next ones to the others for so long, but not
# more often than each 2 ms over time (four times may come together).
const __HTTP_NAP_NS 100000
const __HTTP_NAP_EACH 2000000

# Leaves what comes to the listener to the other processes for a moment.
[* | socket:Fd] -> [*]
word __http_nap
    await_shared_end
    CLOCK_MONOTONIC O_NONBLOCK O_CLOEXEC bor syscall.timerfd_create dup 0 < if drop yield ret end
    as Fd 32 halloc dup 32 memzero let timer:Fd at in
        defer timer close ignore at hfree end
        at 24 + __HTTP_NAP_NS !
        timer 0 at 0 syscall.timerfd_settime drop
        timer await_readable
    end
end

# The task that takes a listener's connections.
[* | l:HttpListener] -> [*]
word __http_acceptor
    # (what it accepts has this from it)
    dup HttpListener.socket@ 1 tcp_nodelay drop
    http_server 0 1 0 0 SOCKADDR_SIZE halloc let l:HttpListener s:HttpServer taken most all napped sa in
        # (what comes from now on is for the other processes)
        defer l.socket@ await_shared_end sa hfree end
        begin
            # (when full, new ones wait in the kernel, or go to another process)
            s.open@ s.connections@ >= if l.socket@ await_shared_end __http_make_room 20 async_sleep_ms continue end
            SOCKADDR_SIZE let n in l.socket@ sa &n O_NONBLOCK O_CLOEXEC bor syscall.accept4 end
            dup EAGAIN neg == if
                drop 0 taken! 1 most!
                # (the kernel wakes the process first that has waited longest since it began to:
                # so they take turns)
                all __HTTP_TURN >= if 0 all! l.socket@ await_shared_end end
                l.socket@ await_shared continue
            end
            # (out of descriptors: some will be back soon)
            dup 0 < if drop l.socket@ await_shared_end 100 async_sleep_ms continue end
            as Fd dup async_fd_new l swap sa swap __http_conn_new let c:HttpConn in
                c.address@ _http_from s.per_address@ > if c _http_conn_free continue end
                q( c | c __http_client ) task_start
            end
            1 taken+!  1 all+!
            taken most >= if
                0 taken!
                s __http_over_share? if
                    # (the others are on their way: it takes a while to wake them.  Seldom, as
                    # a connection may also be over that soon)
                    1 most!
                    monotonic_ns let now in
                        now __HTTP_NAP_EACH 4 * - napped max __HTTP_NAP_EACH + let next in
                            next now <= if next napped! l.socket@ __http_nap else yield end
                        end
                    end
                else
                    most 2 * __HTTP_TAKE min most!
                    yield
                end
            end
        again
    end
end

# How long a connection between two requests stays when the server ends.  Its
# client may just be sending the next one: that is still answered.
const __HTTP_LAST_MS 1000

# Takes no more connections, and ends those that are open after their next
# answer.  One between two requests ends in a second, one that has not sent its
# first may still do so.
[*] -> [*]
word http_stop
    http_server let s:HttpServer in
        s.stopping@ if __now_ms s.stop_at! ret end
        1 s.stopping!
        __now_ms s.stop_ms@ + s.stop_at!
        s.listeners@ let l:HttpListener in
            while l do
                l.acceptor@ if l.acceptor@ task_cancel end
                l.next@ l!
            end
        end
        s.conns@ let c:HttpConn in
            while c do
                c.carrier@ and-if c.carrier@ HttpCarrier.stop@ end if c c.carrier@ HttpCarrier.stop@ call
                elif c.phase@ HttpPhase.idle == c.requests@ 0 > and if
                    c.deadline@ __now_ms __HTTP_LAST_MS + min c.deadline!
                end
                c.next@ c!
            end
        end
    end
end

# Ends a connection when its time is up.  One that did not finish its request
# can still be told so: only its reading is shut.
[* | c:HttpConn] -> [*]
word __http_cut_late
    let c:HttpConn in
        c.deadline@ __now_ms >= if ret end
        c.carrier@ and-if c.carrier@ HttpCarrier.late@ end if c c.carrier@ HttpCarrier.late@ call ret end
        c.phase@ HttpPhase.reading == c.late@ not and if
            1 c.late!
            c.socket@ SHUT_RD sock_shutdown ignore
            c 1000 _http_allow
        else
            c _http_cut
        end
    end
end

const __HTTP_TICK_MS 100

# The task that looks at the clock; it ends when the server is to.
[*] -> [*]
word __http_keeper
    http_server let s:HttpServer in
        while s.stopping@ s.open@ 0 == and not do
            s.stopping@ __now_ms s.stop_at@ >= and s.conns@ let all c:HttpConn in
                while c do
                    c.waits_to@ and-if s.stopping@ c.waits_to@ __now_ms <= or end if c _http_rouse end
                    all if c _http_cut else c __http_cut_late end
                    c.next@ c!
                end
            end
            __HTTP_TICK_MS async_sleep_ms
        end
    end
end

# The task that waits for a signal to end.
[* | fd:Fd] -> [*]
word __http_signal
    let fd:Fd in
        begin
            fd await_readable
            fd signalfd_read ignore if http_stop end
        again
    end
end

# Serves until SIGTERM or SIGINT comes, or a handler calls http_stop, and the
# answers under way are out: 0, or 1 when an address could not be opened or the
# signals not be waited for (that is said on stderr).  A second signal cuts what is still open.
[* | s:HttpServer] -> [* | exit_code:int]
word http_run
    let s:HttpServer in
        s __http_server_now!
        # (a connection is an open file)
        raise_open_files drop
        s.listeners@ let l:HttpListener in
            while l do
                l _http_listener_open_or_say not if 1 ret end
                l.next@ l!
            end
        end
        SIGPIPE signal_ignore ignore
        SIGTERM signalfd_new SIGINT signalfd_new let term:Fd no_term interrupt:Fd no_interrupt in
            no_term no_interrupt or if
                "http_server: cannot wait for a signal: " ewrite_buf no_term if no_term else no_interrupt end strerror eputs
                no_term not if term close ignore SIGTERM sig_unblock ignore end
                no_interrupt not if interrupt close ignore SIGINT sig_unblock ignore end
                1 ret
            end
            task-group
                async_epoll
                q( term | term __http_signal ) task_start
                q( interrupt | interrupt __http_signal ) task_start
                s.listeners@ let l:HttpListener in
                    while l do
                        l.transport@ let t:HttpTransport in
                            t and-if t.serve@ end if l t.serve@ call else q( l | l __http_acceptor 0 ) task_call l.acceptor! end
                        end
                        l.next@ l!
                    end
                end
                s.listeners@ let l:HttpListener in
                    while l do
                        l.transport@ let t:HttpTransport in t and-if t.start@ end if l t.start@ call end end
                        l.next@ l!
                    end
                end
                s.ready@ if s.ready@ call end
ifdef L2_WEB_DEBUG
                web_debug_begin
endif
                __http_keeper
                # (the others would go on for ever)
                task_group_current task_group_cancel
            end
            term close ignore interrupt close ignore
            SIGTERM sig_unblock ignore SIGINT sig_unblock ignore
        end
        s __http_spares_free
        0
    end
end

# (l2 run --debug: the pages are shown as their files are now)
ifdef L2_WEB_DEBUG
flags "--live"
import ./debug_pages.sl
endif
