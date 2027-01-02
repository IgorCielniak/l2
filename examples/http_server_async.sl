# An asynchronous HTTP/1.1 server: every connection is a task (stdlib/async.sl,
# stdlib/taskgroup.sl), so a slow or idle client does not hold up the others.
# It shows only that; serve/ is a whole file server built on tasks.
#
#   l2 run examples/http_server_async.sl            # listens on 127.0.0.1:8080
#   l2 run examples/http_server_async.sl 9000       # or on another port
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
import lang/fill.sl
import lang/gvars.sl
import str.sl
import strbuf.sl
import net.sl
import except.sl
import async.sl
import taskgroup.sl
import web/client.sl
import web/client_async.sl

const DEFAULT_PORT 8080
const BACKLOG 4096
const REQ_CAP 8192
const CLIENT_MS 30000

global acceptor:TaskCall    # the task that accepts connections
global served
global open_conns

# ---------------------------------------------------------------------------
#  Connections and responses
# ---------------------------------------------------------------------------

struct Conn
    field fd Fd
    field request ptr       # web/client.sl's
    field body bool         # whether the answer carries one: not for HEAD
end

[*, c:Conn, status:str, kind:str | body:str] -> [*]
word respond
    let c:Conn status:str kind:str body:str in
        c.fd@ status kind body c.body@ http_respond_async ignore
    end
end

[* | c:Conn] -> [*]
word refuse_method
    let c:Conn in
        "only GET and HEAD are supported\n" let body:str in
            c.fd@
            256 strbuf_new "405 Method Not Allowed" "text/plain" body.len http_response_head
            "Allow: GET, HEAD\r\n\r\n" strbuf_append body strbuf_append
            http_send_async ignore
        end
    end
end

# ---------------------------------------------------------------------------
#  Routes
# ---------------------------------------------------------------------------

[*] -> [* | html:str]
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

[* | c:Conn] -> [*]
word stats_page
    64 strbuf_new
    "requests served: " strbuf_append served@ strbuf_append_int
    "\nopen connections: " strbuf_append open_conns@ strbuf_append_int
    "\n" strbuf_append
    let c text in
        c "200 OK" "text/plain" text strbuf_str respond
        text strbuf_free
    end
end

# Stops accepting; HEAD changes nothing.
[* | c:Conn] -> [*]
word shutdown_page
    let c:Conn in
        c.body@ if acceptor@ task_cancel end
        c "200 OK" "text/plain" "bye\n" respond
    end
end

[* | c:Conn] -> [*]
word route
    let c:Conn in
        c.request@ http_path
        match
            ["/"] => c "200 OK" "text/html; charset=utf-8" index_page respond
            ["/hello"] => c "200 OK" "text/plain" "Hello from L2!\n" respond
            ["/stats"] => c stats_page
            ["/echo"] => c "200 OK" "text/plain" c.request@ http_raw respond
            ["/shutdown"] => c shutdown_page
            [_] => c "404 Not Found" "text/plain" "not found\n" respond
        end
    end
end

# ---------------------------------------------------------------------------
#  Tasks
# ---------------------------------------------------------------------------

# Answers a request whose request line was read.
[* | c:Conn] -> [*]
word handle_request
    1 served+!
    let c:Conn in
        c.request@ http_method write_buf " " write_buf c.request@ http_path puts
        c.request@ http_method
        match
            ["GET"] => c route
            ["HEAD"] => 0 as bool c.body! c route
            [_] => c refuse_method
        end
    end
end

# Serves one connection: reads its request and answers it.
[* | fd:Fd] -> [*]
word serve_client
    let fd in
        Conn.size halloc Conn{ fd: fd  request: REQ_CAP http_request_new  body: 1 as bool }
        let c:Conn in
            1 open_conns+!
            defer c.request@ http_request_free c hfree -1 open_conns+! end
            c.request@ fd http_read_async if c handle_request
            elif c.request@ http_raw nip if
                # (no request line; one that sent nothing gets no answer)
                c "400 Bad Request" "text/plain" "bad request\n" respond
            end
        end
    end
end

# A connection's task.  What goes wrong in it is reported and stays there:
# an error that left the task would end the whole group.
[* | fd:Fd] -> [*]
word client_task
    let fd in
        # (here, as the group itself cannot begin when no descriptor is left for its clock)
        defer fd sock_close end
        try
            CLIENT_MS task-group-ms fd serve_client end
        catch
            let err in err err_msg eputs err err_free end
        end
    end
end

# Starts a task for each new connection, until it is cancelled.
[* | listener:Fd] -> [*]
word acceptor_task
    let listener in
        defer listener sock_close end
        begin
            # (out of descriptors: some will be back soon)
            listener async_accept if drop 100 async_sleep_ms continue end
            let fd in q( fd | fd client_task ) task_start end
        again
    end
end

# ---------------------------------------------------------------------------
#  Startup
# ---------------------------------------------------------------------------

# The port that is meant, 0 when the text is none.
[* | text:str] -> [* | port:int]
word port_number
    parse_int
    let n number in number n 1 >= and n 65535 <= and if n else 0 end end
end

word main
    argc 1 > if 1 arg port_number else DEFAULT_PORT end
    let port in
        port 0 == if "invalid port (expected 1-65535)" die end
        INADDR_LOOPBACK port BACKLOG tcp_listen
        if "could not listen (port already in use?)" die end
        let listener in
            listener set_nonblocking if "the socket cannot be made nonblocking" die end
            "listening on http://127.0.0.1:" write_buf port puti cr
            task-group
                q( listener | listener acceptor_task ) task_call acceptor!
            end
        end
    end
    "served " write_buf served@ puti " requests, shutting down" puts
    0
end
