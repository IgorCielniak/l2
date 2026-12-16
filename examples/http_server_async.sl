# An asynchronous HTTP/1.1 server: every connection is a task of
# stdlib/async.sl, so a slow or idle client does not hold up the others.
#
#   python3 main.py examples/http_server_async.sl -o http_server_async
#   ./http_server_async            # listens on 127.0.0.1:8080
#   ./http_server_async 9000       # or on another port
#
# The routes are those of examples/http_server.sl:
#   GET /          an HTML page linking the other routes
#   GET /hello     plain text greeting
#   GET /stats     requests served so far, and connections open right now
#   GET /echo      sends the raw request back
#   GET /shutdown  stops the server once the open connections are answered
#   anything else  404 Not Found
# HEAD gets the same headers as GET without the body; other methods get 405.
#
# One task accepts connections and spawns a task per client; the scheduler
# runs whichever tasks can make progress and sleeps in poll() when none can.

import stdlib.sl
import gvars.sl
import str.sl
import strbuf.sl
import net.sl
import async.sl
import libs/http.sl
import libs/http_async.sl

const DEFAULT_PORT 8080
const BACKLOG 64
const REQ_CAP 8192
const SHUT_RD 0

global server_fd
global running
global served
global open_conns

# ---------------------------------------------------------------------------
#  Connections
# ---------------------------------------------------------------------------

# A connection record (24 bytes):
#   [conn + 0]   the client's socket
#   [conn + 8]   its request (libs/http.sl)
#   [conn + 16]  1 when the response carries a body (0 for HEAD)

#conn_fd [* | conn] -> [* | fd]
word conn_fd @ end

#conn_req [* | conn] -> [* | req]
word conn_req 8 + @ end

#conn_body? [* | conn] -> [* | flag]
word conn_body? 16 + @ end

#conn_set_body [*, conn | flag] -> [*]
word conn_set_body swap 16 + swap ! end

# ---------------------------------------------------------------------------
#  Responses
# ---------------------------------------------------------------------------

#respond [*, conn, status_addr, status_len, type_addr, type_len, body_addr | body_len] -> [*]
word respond
    6 pick conn_body? http_build_response
    over conn_fd swap http_send_async
    2drop
end

#method_not_allowed [* | conn] -> [*]
word method_not_allowed
    256 strbuf_new
    "405 Method Not Allowed" "text/plain" 32 http_response_head
    "Allow: GET, HEAD\r\n\r\n" strbuf_append
    "only GET and HEAD are supported\n" strbuf_append
    over conn_fd swap http_send_async
    2drop
end

# ---------------------------------------------------------------------------
#  Routes
# ---------------------------------------------------------------------------

#path= [*, conn, addr | len] -> [*, conn | flag]
word path=
    2 pick conn_req http_path streq
end

word index_page
"<!doctype html>
<html><head><title>L2 async HTTP server</title></head>
<body style=\"font-family: sans-serif; max-width: 40em; margin: 3em auto\">
<h1>Hello from L2</h1>
<p>This page is served by a native x86-64 binary compiled from L2: every
connection is a cooperative task with its own stacks, scheduled around
non-blocking sockets and poll().</p>
<ul>
<li><a href=\"/hello\">/hello</a> plain text</li>
<li><a href=\"/stats\">/stats</a> request and connection counters</li>
<li><a href=\"/echo\">/echo</a> your request, sent back</li>
<li><a href=\"/shutdown\">/shutdown</a> stop the server</li>
</ul>
</body></html>
"
end

#stats_page [* | conn] -> [*]
word stats_page
    64 strbuf_new
    "requests served: " strbuf_append served @ strbuf_append_int
    "\nopen connections: " strbuf_append open_conns @ strbuf_append_int
    "\n" strbuf_append
    >r "200 OK" "text/plain" r@ strbuf_str respond
    r> strbuf_free
end

#shutdown_page [* | conn] -> [*]
# Stops accepting; HEAD changes nothing.
word shutdown_page
    dup conn_body? if
        0 running swap !
        # Wakes the accepting task: accept() on the socket now fails.
        server_fd @ SHUT_RD syscall.shutdown drop
    end
    "200 OK" "text/plain" "bye\n" respond
end

#route [* | conn] -> [*]
word route
    "/" path= if
        "200 OK" "text/html; charset=utf-8" index_page respond
    else "/hello" path= if
        "200 OK" "text/plain" "Hello from L2!\n" respond
    else "/stats" path= if
        stats_page
    else "/echo" path= if
        "200 OK" "text/plain" 4 pick conn_req http_raw respond
    else "/shutdown" path= if
        shutdown_page
    else
        "404 Not Found" "text/plain" "not found\n" respond
    end
end

# ---------------------------------------------------------------------------
#  Tasks
# ---------------------------------------------------------------------------

#handle_request [* | conn] -> [*]
# Answers a request whose request line was read.
word handle_request
    served served @ 1 + !
    dup conn_req http_method write_buf " " write_buf
    dup conn_req http_path puts
    dup conn_req http_method
    2dup "GET" streq if
        2drop dup 1 conn_set_body route
    else "HEAD" streq if
        dup 0 conn_set_body route
    else
        dup 1 conn_set_body method_not_allowed
    end
end

#client_task [* | fd] -> [*]
# Serves one connection: reads its request, answers it, closes it.
word client_task
    open_conns open_conns @ 1 + !
    24 alloc dup rot !                      # conn, with conn_fd set
    REQ_CAP http_request_new over 8 + swap !
    dup conn_req over conn_fd http_read_async if
        dup handle_request
    else
        # Something that is not a request line gets 400; a client that
        # sent nothing just goes away.
        dup conn_req http_raw nip 0 > if
            dup 1 conn_set_body
            dup "400 Bad Request" "text/plain" "bad request\n" respond
        end
    end
    dup conn_fd sock_close
    dup conn_req http_request_free
    24 free
    open_conns open_conns @ 1 - !
end

#acceptor_task [* | server_fd] -> [*]
# Spawns a task for each new connection until the server shuts down.
word acceptor_task
    while running @ do
        dup async_accept
        dup 0 >= if
            sched_current &client_task rot sched_spawn_arg drop
        else
            drop
        end
    end
    sock_close
end

# ---------------------------------------------------------------------------
#  Startup
# ---------------------------------------------------------------------------

#parse_port [*] -> [* | port]
word parse_port
    argc 2 >= if
        1 argv@ dup strlen parse_int drop          # value is 0 when invalid
    else
        DEFAULT_PORT
    end
    dup 1 < over 65535 > or if drop "invalid port (expected 1-65535)" die end
end

word main
    parse_port
    dup INADDR_LOOPBACK swap BACKLOG tcp_listen
    dup 0 < if drop "could not listen (port already in use?)" die end
    dup set_nonblocking drop
    dup server_fd swap !
    swap "listening on http://127.0.0.1:" write_buf puti cr
    1 running swap !
    16 sched_new
    &acceptor_task server_fd @ sched_spawn_arg
    sched_run
    sched_free
    drop
    "served " write_buf served @ putu " requests, shutting down\n" write_buf
    0
end
