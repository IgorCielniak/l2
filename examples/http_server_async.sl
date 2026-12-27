# An asynchronous HTTP/1.1 server: every connection is a task (stdlib/async.sl,
# stdlib/taskgroup.sl), so a slow or idle client does not hold up the others.
# It shows only that; serve/ is a whole file server built on tasks.
#
#   l2s examples/http_server_async.sl -o http_server_async
#   ./http_server_async            # listens on 127.0.0.1:8080
#   ./http_server_async 9000       # or on another port
#
# The routes are those of examples/http_server.sl:
#   GET /          an HTML page linking the other routes
#   GET /hello     plain text greeting
#   GET /stats     requests served so far, and connections open right now
#   GET /echo      sends the raw request back
#   GET /shutdown  stops the server once the open connections have ended
#   anything else  404 Not Found
# HEAD gets the same headers as GET without the body; other methods get 405.
#
# One task accepts connections and starts a task per client, all in one
# task-group: main goes on when every one of them has ended.  A client has
# CLIENT_MS for its request and its answer; then its task is cancelled, and
# its defers close what it had open.

import stdlib.sl
import gvars.sl
import str.sl
import strbuf.sl
import net.sl
import except.sl
import async.sl
import taskgroup.sl
import http.sl
import http_async.sl

const DEFAULT_PORT 8080
const BACKLOG 4096
const REQ_CAP 8192
const CLIENT_MS 30000

global acceptor
global served
global open_conns

# ---------------------------------------------------------------------------
#  Connections
# ---------------------------------------------------------------------------

# A connection record (24 bytes):
#   [conn + 0]   the client's socket
#   [conn + 8]   its request (stdlib/http.sl)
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
    dup conn_body? if acceptor @ task_cancel end
    "200 OK" "text/plain" "bye\n" respond
end

#route [* | conn] -> [*]
word route
    "/" path= if
        "200 OK" "text/html; charset=utf-8" index_page respond
    elif "/hello" path= if
        "200 OK" "text/plain" "Hello from L2!\n" respond
    elif "/stats" path= if
        stats_page
    elif "/echo" path= if
        "200 OK" "text/plain" 4 pick conn_req http_raw respond
    elif "/shutdown" path= if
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
    served 1 +!
    dup conn_req http_method write_buf " " write_buf
    dup conn_req http_path puts
    dup conn_req http_method
    2dup "GET" streq if
        2drop dup 1 conn_set_body route
    elif "HEAD" streq if
        dup 0 conn_set_body route
    else
        dup 1 conn_set_body method_not_allowed
    end
end

#serve_client [* | fd] -> [*]
# Serves one connection: reads its request, answers it, closes it.
word serve_client
    24 alloc REQ_CAP http_request_new
    let fd conn req in
        defer
            fd sock_close
            req http_request_free
            conn 24 free
            -1 open_conns+!
        end
        1 open_conns+!
        conn fd !
        conn 8 + req !
        req fd http_read_async if
            conn handle_request
        elif req http_raw nip 0 > if
            # Something that is not a request line; a client that sent
            # nothing just goes away.
            conn 1 conn_set_body
            conn "400 Bad Request" "text/plain" "bad request\n" respond
        end
    end
end

#client_task [* | fd] -> [*]
# A connection's task.  What goes wrong in it is reported and stays there:
# an error that left the task would end the whole group.
word client_task
    let fd in
        try
            CLIENT_MS task-group-ms fd serve_client end
        catch
            dup err_msg eputs err_free
        end
    end
end

#acceptor_task [* | listener] -> [*]
# Starts a task for each new connection, until it is cancelled.
word acceptor_task
    let listener in
        defer listener sock_close end
        begin
            listener async_accept
            let fd in
                # (out of descriptors: some will be back soon)
                fd 0 < if 100 async_sleep_ms continue end
                q( fd | fd @ client_task ) task_start
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Startup
# ---------------------------------------------------------------------------

#parse_port [*] -> [* | port]
word parse_port
    active_argc 2 >= if
        1 active_arg parse_int drop          # value is 0 when invalid
    else
        DEFAULT_PORT
    end
    dup 1 < over 65535 > or if drop "invalid port (expected 1-65535)" die end
end

word main
    parse_port
    dup INADDR_LOOPBACK swap BACKLOG tcp_listen
    dup 0 < if drop "could not listen (port already in use?)" die end
    let port listener in
        listener set_nonblocking drop
        "listening on http://127.0.0.1:" write_buf port puti cr
        task-group
            q( listener | listener @ acceptor_task ) task_call acceptor!
        end
    end
    "served " write_buf served @ putu " requests, shutting down\n" write_buf
    0
end
