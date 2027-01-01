# web/client.sl's words no other test calls, and web/client_async.sl's: a request read
# by hand in pieces through the read-loop words (http_room, http_add_read,
# http_wants_more?, http_headers_done?, http_finish_read,
# http_request_reset, http_buf); http_parse_request_line on good and
# malformed request lines; http_content_length (missing, not a number,
# negative, padded, any case); responses built with http_response_head and
# http_build_response (with a body and without, for HEAD) and written with
# http_send to a pipe and to a closed descriptor; then http_read_async,
# http_respond_async and http_send_async in tasks of async.sl over a
# socket pair, the client sending its request in two pieces.
import stdlib.sl
import core/mem.sl
import str.sl
import strbuf.sl
import fs.sl
import net.sl
import async.sl
import lang/gvars.sl
import web/client.sl
import web/client_async.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# Prints the bytes with each carriage return as "\r", and a newline.
[*, addr:ptr | len:int] -> [*]
word show_crlf
    for
        dup u8@ dup 13 == if drop "\\r" write_buf else putc end
        1 +
    end
    drop cr
end

# Copies the bytes into the request's room (as a read would) and counts
# them.
[*, req:ptr, addr:ptr | len:int] -> [*]
word feed
    let req a n in
        req http_room drop a n memcpy 2drop
        req n http_add_read
    end
end

# Prints the room left, http_wants_more? and http_headers_done?.
[* | req:ptr] -> [*]
word state
    dup http_room nip puti 32 putc
    dup http_wants_more? puti 32 putc
    http_headers_done? puti cr
end

# Prints the method, the path and the query, separated by "|".
[* | req:ptr] -> [*]
word fields
    dup http_method write_buf 124 putc
    dup http_path write_buf 124 putc
    http_query puts
end

word reading
    128 http_request_new
    let req in
        # the room starts at the buffer, which is the request's first cell
        req http_buf req @ == puti 32 putc
        req http_room drop req http_buf == puti cr
        req state
        req "GET /a/b?x" feed
        req state
        req http_room drop req http_buf 10 + == puti cr
        # the request line is not whole yet
        req http_finish_read puti cr
        req "=1 HTTP/1.1\r\nHost: h\r\ncontent-length:  12 \r\n" feed
        req state
        req "\r\n" feed
        req state
        req http_finish_read puti 32 putc req fields
        req http_content_length puti cr
        req http_raw nip puti cr
        # forgotten: nothing read, the room the whole buffer again
        req http_request_reset
        req state
        req http_raw nip puti 32 putc
        req http_finish_read puti 32 putc
        req http_path nip puti cr
        req http_request_free
    end
    # a full buffer stops the reading before the headers end
    16 http_request_new
    let req in
        req "GET / HTTP/1.1\r\n" feed
        req state
        req http_finish_read puti 32 putc req fields
        req http_request_free
    end
end

# Makes the bytes the request read and prints what
# http_parse_request_line makes of them.
[*, req:ptr, addr:ptr | len:int] -> [*]
word line
    let req a n in
        req http_request_reset
        req a n feed
        req http_parse_request_line
        dup puti
        if 32 putc req fields else cr end
    end
end

# Prints the Content-Length of a request with the given headers.
[*, req:ptr, addr:ptr | len:int] -> [*]
word length
    let req a n in
        req http_request_reset
        req "POST / HTTP/1.1\r\n" feed
        req a n feed
        req "\r\n" feed
        req http_finish_read drop
        req http_content_length puti cr
    end
end

word parsing
    256 http_request_new
    let req in
        req "POST /submit HTTP/1.0\r\n\r\n" line
        req "DELETE /x?a=1&b=2 HTTP/1.1\r\n\r\n" line
        req "GET /? HTTP/1.1\r\n\r\n" line
        req "OPTIONS * HTTP/1.1\r\n\r\n" line
        # no space, a leading space, an empty target, nothing after it
        req "GET\r\n\r\n" line
        req " /x HTTP/1.1\r\n\r\n" line
        req "GET  HTTP/1.1\r\n\r\n" line
        req "GET /x" line
        # spaces only past the request line: still malformed
        req "GET /x\r\nHost: a b\r\n\r\n" line
        req "garbage\r\nX: y z\r\n\r\n" line
        req "" length
        req "Content-Length: 0\r\n" length
        req "Content-Length: 1234\r\n" length
        req "CONTENT-LENGTH:7\r\n" length
        req "Content-Length: abc\r\n" length
        req "Content-Length: -5\r\n" length
        req "X: 1\r\nContent-Length: 3\r\nContent-Length: 4\r\n" length
        req http_request_free
    end
end

word responses
    64 strbuf_new
    "404 Not Found" "text/html" 5 http_response_head
    "X-Extra: 1\r\n" strbuf_append "\r\n" strbuf_append
    dup strbuf_str show_crlf strbuf_free
    "200 OK" "text/plain" "hello" 1 http_build_response
    dup strbuf_str show_crlf strbuf_free
    # HEAD: the length of the body, not the body
    "200 OK" "text/plain" "hello" 0 http_build_response
    dup strbuf_str show_crlf strbuf_free
    "204 No Content" "text/plain" "" 1 http_build_response
    dup strbuf_len puti cr strbuf_free
    # written to a pipe, then read back
    open_pipe ignore
    let r w in
        "201 Created" "application/json" "{}" 1 http_build_response
        w swap http_send as int puti cr
        w close ignore
        r fd_read_all ignore 2dup show_crlf str_free
        r close ignore
        # a closed descriptor: the error, and the buffer freed all the same
        w "200 OK" "text/plain" "x" 1 http_build_response http_send as int puti cr
    end
end

# ── over a socket pair, in tasks ─────────────────────────────

global server_fd
global client_fd

# Reads the request, answers it, then sends a second response built by
# hand; then closes its end.
[*] -> [*]
word server
    256 http_request_new
    let req in
        req server_fd @ http_read_async puti 32 putc req fields
        server_fd @ "200 OK" "text/plain" "hi\n" 1 http_respond_async as int puti cr
        server_fd @
        "200 OK" "text/plain" "!" 1 http_build_response http_send_async as int puti cr
        server_fd @ sock_close
        req http_request_free
    end
end

# Sends a request in two pieces, letting the server run between them,
# then reads everything until the server closes.
[*] -> [*]
word client
    client_fd @ "GET /hello?who=" async_write_all if "write failed" puts end
    yield
    client_fd @ "l2 HTTP/1.1\r\nHost: x\r\n\r\n" async_write_all if "write failed" puts end
    256 alloc
    let buf in
        64 strbuf_new
        begin
            client_fd @ buf 256 async_read either
            dup 0 <= if drop break end
            buf swap strbuf_append
        again
        dup strbuf_str show_crlf strbuf_free
        buf 256 free
    end
    client_fd @ sock_close
end

# http_read_async on a socket whose peer closed before sending anything.
[*] -> [*]
word eof
    64 http_request_new
    let req in
        req server_fd @ http_read_async puti cr
        server_fd @ sock_close
        req http_request_free
    end
end

word async_pair
    SOCK_STREAM socketpair ignore
    let a b in
        a set_nonblocking ignore b set_nonblocking ignore
        server_fd a ! client_fd b !
        4 sched_new
        &server sched_spawn
        &client sched_spawn
        sched_run
        sched_free
    end
    SOCK_STREAM socketpair ignore
    let a b in
        a set_nonblocking ignore
        b sock_close
        server_fd a !
        4 sched_new &eof sched_spawn sched_run sched_free
    end
end

word main reading parsing responses async_pair 0 end
