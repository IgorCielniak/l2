import stdlib.sl
import libs/http.sl

# libs/http.sl without a network: requests are read from a pipe and the
# response is written to stdout.

#pipe_with [*, addr | len] -> [* | read_fd]
# A pipe holding the given bytes, its write end closed.
word pipe_with
    16 alloc
    with data len fds in
        fds @ syscall.pipe drop
        fds @ 4 + @ 4294967295 band data @ len @ write_all drop
        fds @ 4 + @ 4294967295 band syscall.close drop
        fds @ @ 4294967295 band
        fds @ 16 free
    end
end

#show [* | req] -> [*]
word show
    dup http_method write_buf "|" write_buf
    dup http_path write_buf "|" write_buf
    http_query write_buf "|" puts
end

word main
    64 http_request_new
    with req in
        req @ "GET /a/b?x=1&y=2 HTTP/1.1\r\nHost: h\r\n\r\n" pipe_with
        dup >r http_read puti cr r> syscall.close drop
        req @ show

        req @ "HEAD / HTTP/1.0\r\n\r\n" pipe_with
        dup >r http_read puti cr r> syscall.close drop
        req @ show

        # No request line: no spaces, or nothing at all.
        req @ "garbage\r\n\r\n" pipe_with
        dup >r http_read puti cr r> syscall.close drop
        req @ "" pipe_with
        dup >r http_read puti cr r> syscall.close drop

        # Longer than the buffer: the first 64 bytes are kept.
        req @ "GET /long HTTP/1.1\r\nX: 0123456789012345678901234567890123456789\r\n\r\n" pipe_with
        dup >r http_read puti cr r> syscall.close drop
        req @ show
        req @ http_raw nip puti cr

        req @ http_request_free
    end

    1 "200 OK" "text/plain" "hello\n" 1 http_respond puti cr
    1 "404 Not Found" "text/plain" "gone\n" 0 http_respond puti cr
    0
end
