# http_server - a small HTTP/1.1 server on raw Linux syscalls
#
#   l2 run examples/http_server.sl             # listens on 127.0.0.1:8080
#   l2 run examples/http_server.sl 9000        # or on another port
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
# `page` finds the answer for a path, `handle` reads a request from a
# connection and writes the answer, `serve` takes one connection after the
# other; every response closes the connection.  This is the short version, to
# read first: http_server_async.sl answers many clients at once, and serve/ is
# a server to use.  Sockets come from stdlib/net.sl, requests and responses
# from stdlib/http.sl.
#
# docs/projects/http_server.md builds this program step by step.

import stdlib.sl
import http.sl
import process.sl
import str.sl
import strbuf.sl

const DEFAULT_PORT 8080
const BACKLOG 4096
const REQ_CAP 8192
const SILENCE_MS 5000       # a client that sends nothing is given up

struct Server
    field request ptr       # the request it is at (http_request_new)
    field text ptr          # a strbuf for a page made at runtime
    field served int        # how many requests it has answered
    field running int       # 0 once it shall stop
end

#server_new [*] -> [* | s:Server]
word server_new
    Server.size halloc
    let s:Server in
        REQ_CAP http_request_new s.request!
        64 strbuf_new s.text!
        0 s.served! 1 s.running!
        s
    end
end

#server_free [* | s:Server] -> [*]
word server_free
    let s:Server in s.request@ http_request_free s.text@ strbuf_free s hfree end
end

# ── Pages ─────────────────────────────────────────────────────

#index_page [*] -> [* | html:str]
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

#stats_page [* | s:Server] -> [* | text:str]
# Good until the next request.
word stats_page
    let s:Server in
        s.text@ strbuf_reset "requests served: " strbuf_append s.served@ strbuf_append_int "\n" strbuf_append
        dup s.text! strbuf_str
    end
end

#page [*, s:Server | path:str] -> [*, status:str, kind:str | body:str]
# The answer for a path.
word page
    let s:Server path:str in
        path
        match
            ["/"] => "200 OK" "text/html; charset=utf-8" index_page
            ["/hello"] => "200 OK" "text/plain" "Hello from L2!\n"
            ["/stats"] => "200 OK" "text/plain" s stats_page
            ["/echo"] => "200 OK" "text/plain" s.request@ http_raw
            ["/shutdown"] => "200 OK" "text/plain" "bye\n"
            [_] => "404 Not Found" "text/plain" "not found\n"
        end
    end
end

# ── A request ─────────────────────────────────────────────────

#refuse_method [* | fd:Fd] -> [*]
# The answer to other methods than GET and HEAD, with the header that names
# these.
word refuse_method
    let fd in
        "only GET and HEAD are supported\n"
        let body:str in
            fd
            256 strbuf_new "405 Method Not Allowed" "text/plain" body.len http_response_head
            "Allow: GET, HEAD\r\n\r\n" strbuf_append body strbuf_append
            http_send ignore
        end
    end
end

#handle [*, s:Server | fd:Fd] -> [*]
# Reads a request from the connection, prints its first words, and answers.
word handle
    let s:Server fd in
        s.request@ fd http_read not if
            # (one that sent nothing gets no answer)
            s.request@ http_raw nip if fd "400 Bad Request" "text/plain" "bad request\n" 1 http_respond ignore end
            ret
        end
        s.served@ 1 + s.served!
        s.request@ http_method write_buf " " write_buf s.request@ http_path puts
        s.request@ http_path
        let path:str in
            s.request@ http_method
            match
                ["GET"] =>
                    fd s path page 1 http_respond ignore
                    path "/shutdown" streq if 0 s.running! end
                ["HEAD"] => fd s path page 0 http_respond ignore
                [_] => fd refuse_method
            end
        end
    end
end

# ── The server ────────────────────────────────────────────────

#serve [*, s:Server | listener:Fd] -> [*]
# Answers one client after the other until it shall stop.
word serve
    let s:Server listener in
        while s.running@ do
            listener tcp_accept
            let fd in
                fd 0 < if continue end
                fd SILENCE_MS sock_set_timeout ignore
                s fd handle
                fd sock_close
            end
        end
    end
end

#port_number [* | text:str] -> [* | port:int]
# The port that is meant, 0 when the text is none.
word port_number
    parse_int
    let n number in number n 1 >= and n 65535 <= and if n else 0 end end
end

word main
    # (a client that goes away early shall not end the server)
    SIGPIPE signal_ignore ignore
    argc 1 > if 1 arg port_number else DEFAULT_PORT end
    let port in
        port 0 == if "invalid port (expected 1-65535)" die end
        INADDR_LOOPBACK port BACKLOG tcp_listen
        let listener in
            listener 0 < if "could not listen (port already in use?)" die end
            "listening on http://127.0.0.1:" write_buf port puti cr
            server_new
            let s:Server in
                s listener serve
                listener sock_close
                "served " write_buf s.served@ puti " requests, shutting down" puts
                s server_free
            end
        end
    end
    0
end
