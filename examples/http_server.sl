# A small HTTP/1.1 server written in plain L2 on raw Linux syscalls.
#
#   l2s examples/http_server.sl -o http_server
#   ./http_server            # listens on 127.0.0.1:8080
#   ./http_server 9000       # or on another port
#
# Routes:
#   GET /          an HTML page linking the other routes
#   GET /hello     plain text greeting
#   GET /stats     number of requests served so far (built at runtime)
#   GET /echo      sends the raw request back
#   GET /shutdown  stops the server
#   anything else  404 Not Found
#
# HEAD gets the same headers as GET without the body; other methods get 405.
#
# One connection is handled at a time; every response closes the connection.
# This is the short version, to read first: http_server_async.sl answers many
# clients at once, and serve/ is a server to use.
# Sockets come from stdlib/net.sl, requests and responses from stdlib/http.sl.

import stdlib.sl
import gvars.sl
import str.sl
import strbuf.sl
import http.sl

const DEFAULT_PORT 8080
const BACKLOG 16
const REQ_CAP 8192

global client_fd
global request
global running
global send_body
global served

# ---------------------------------------------------------------------------
#  Responses
# ---------------------------------------------------------------------------

#respond [*, status_addr, status_len, type_addr, type_len, body_addr | body_len] -> [*]
# The body is left out for a HEAD request.
word respond
    >r >r >r >r >r >r client_fd @ r> r> r> r> r> r>
    send_body @ http_respond drop
end

word method_not_allowed
    "only GET and HEAD are supported\n"
    let body body_len in
        256 strbuf_new
        "405 Method Not Allowed" "text/plain" body_len http_response_head
        "Allow: GET, HEAD\r\n\r\n" strbuf_append
        body body_len strbuf_append
        client_fd @ swap http_send drop
    end
end

# ---------------------------------------------------------------------------
#  Routes
# ---------------------------------------------------------------------------

#path= [*, addr | len] -> [* | flag]
word path=
    request @ http_path streq
end

word index_page
"<!doctype html>
<html><head><title>L2 HTTP server</title></head>
<body style=\"font-family: sans-serif; max-width: 40em; margin: 3em auto\">
<h1>Hello from L2</h1>
<p>This page is served by a native x86-64 binary compiled from L2,
talking to the kernel through raw syscalls: no libc, no runtime.</p>
<ul>
<li><a href=\"/hello\">/hello</a> plain text</li>
<li><a href=\"/stats\">/stats</a> request counter</li>
<li><a href=\"/echo\">/echo</a> your request, sent back</li>
<li><a href=\"/shutdown\">/shutdown</a> stop the server</li>
</ul>
</body></html>
"
end

word stats_page
    64 strbuf_new
    "requests served: " strbuf_append served @ strbuf_append_int "\n" strbuf_append
    dup >r
    "200 OK" "text/plain" r@ strbuf_str respond
    r> strbuf_free
    drop
end

word route
    "/" path= if
        "200 OK" "text/html; charset=utf-8" index_page respond
    elif "/hello" path= if
        "200 OK" "text/plain" "Hello from L2!\n" respond
    elif "/stats" path= if
        stats_page
    elif "/echo" path= if
        "200 OK" "text/plain" request @ http_raw respond
    elif "/shutdown" path= if
        "200 OK" "text/plain" "bye\n" respond
        send_body @ if 0 running! end          # HEAD changes nothing
    else
        "404 Not Found" "text/plain" "not found\n" respond
    end
end

# ---------------------------------------------------------------------------
#  Request handling
# ---------------------------------------------------------------------------

#handle_client [*] -> [*]
# Reads one request and answers it.
word handle_client
    request @ client_fd @ http_read
    0 == if
        request @ http_raw nip 0 > if
            1 send_body!
            "400 Bad Request" "text/plain" "bad request\n" respond
        end
    else
        1 served+!
        request @ http_method
        2dup write_buf " " write_buf request @ http_path puts
        2dup "GET" streq if
            2drop 1 send_body! route
        elif "HEAD" streq if
            0 send_body! route
        else
            1 send_body! method_not_allowed
        end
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
    let port server_fd in
        "listening on http://127.0.0.1:" write_buf port puti cr
        REQ_CAP http_request_new request!
        1 running!
        while running @ do
            server_fd tcp_accept
            dup 0 < if drop else
                client_fd!
                handle_client
                client_fd @ sock_close
            end
        end
        server_fd sock_close
        request @ http_request_free
        "served " write_buf served @ putu " requests, shutting down\n" write_buf
    end
    0
end
