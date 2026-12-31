# The strict reading of requests (stdlib/web/http_head.sl).
import stdlib.sl
import web/http_head.sl
import strbuf.sl
import str.sl
import test.sl

# The status a request's head is given; the record is freed.
[* | text:str] -> [* | status:int]
word status_of
    let text:str in
        HttpHead.size alloc as HttpHead let h:HttpHead in
            defer h HttpHead.size free end
            h text http_head_parse
        end
    end
end

# The request with that header line beside a Host.
[* | line:str] -> [* | status:int]
word with_header
    let line:str in
        128 strbuf_new let sb in
            defer sb strbuf_free end
            sb "GET / HTTP/1.1\r\nHost: a\r\n" strbuf_append line strbuf_append
            "\r\n\r\n" strbuf_append strbuf_str status_of
        end
    end
end

# The request with that first line.
[* | line:str] -> [* | status:int]
word with_line
    let line:str in
        128 strbuf_new let sb in
            defer sb strbuf_free end
            sb line strbuf_append "\r\nHost: a\r\n\r\n" strbuf_append strbuf_str status_of
        end
    end
end

suite "head"

test "a plain request"
    HttpHead.size alloc as HttpHead let h:HttpHead in
        defer h HttpHead.size free end
        h "GET /a/b?x=1 HTTP/1.1\r\nHost: l2.dev:80\r\nUser-Agent:  me \t\r\n\r\nrest" http_head_parse
        200 assert=
        h.method@ "GET" assert-str=
        h.target@ "/a/b?x=1" assert-str=
        h.path@ "/a/b" assert-str=
        h.query@ "x=1" assert-str=
        h.host@ "l2.dev:80" assert-str=
        h.keep@ 1 assert=
        h.chunked@ 0 assert=
        h.length@ 0 assert=
        h.count@ 2 assert=
        h.bytes@ 61 assert=
        h "user-agent" http_head_field 1 assert= "me" assert-str=
        h "Cookie" http_head_field 0 assert= "" assert-str=
    end
end

test "every shorter part of a head is not one yet"
    "GET / HTTP/1.1\r\nHost: a\r\n\r\n" let text:str in
        text.len for i in text.ptr i status_of 0 assert= end
        text status_of 200 assert=
    end
end

test "the end is found from anywhere before it"
    "GET / HTTP/1.1\r\nHost: a\r\n\r\nmore" let text:str in
        text.len 4 - for i in text i http_head_end text.len 4 - assert= end
    end
end

test-each "first line" ( "GET / HTTP/1.1" 200 ) ( "GET / HTTP/1.0" 200 ) ( "M-SEARCH /x HTTP/1.1" 200 )
    ( "GET  / HTTP/1.1" 400 ) ( "GET /  HTTP/1.1" 400 ) ( "GET / HTTP/1.1 " 400 ) ( " GET / HTTP/1.1" 400 )
    ( "GET /" 400 ) ( "GET" 400 ) ( "GET / HTTP/2.0" 505 ) ( "GET / HTTP/1.x" 400 ) ( "GET / http/1.1" 400 )
    ( "G(T / HTTP/1.1" 400 ) ( "GET a HTTP/1.1" 400 ) ( "GET /a#b HTTP/1.1" 400 ) ( "GET /ł HTTP/1.1" 400 )
    ( "GET /a\tb HTTP/1.1" 400 ) ( "OPTIONS * HTTP/1.1" 200 ) ( "GET * HTTP/1.1" 400 )
    ( "CONNECT a:443 HTTP/1.1" 501 ) ( "GET http://b/x HTTP/1.1" 200 ) ( "GET http://b HTTP/1.1" 400 )
    ( "GET http:///x HTTP/1.1" 400 ) ( "GET http://b@c\"/x HTTP/1.1" 400 ) ( "GET /\0 HTTP/1.1" 400 )
    let line:str want in line with_line want assert= end
end

test-each "header" ( "A: b" 200 ) ( "A:" 200 ) ( "A:b:c" 200 ) ( "A : b" 400 ) ( " A: b" 400 ) ( "A" 400 )
    ( ": b" 400 ) ( "A: b\r\n c" 400 ) ( "A: b\rc" 400 ) ( "A: b\nC: d" 400 ) ( "A: \0" 400 ) ( "A: \x7f" 400 )
    ( "Host: b" 400 ) ( "host: a" 400 )
    ( "Content-Length: 5" 200 ) ( "Content-Length: +5" 400 ) ( "Content-Length: 5, 5" 400 )
    ( "Content-Length: 0x5" 400 ) ( "Content-Length:" 400 ) ( "Content-Length: -1" 400 )
    ( "Content-Length: 99999999999999999999" 400 ) ( "Content-Length: 5\r\nContent-Length: 5" 400 )
    ( "Transfer-Encoding: chunked" 200 ) ( "Transfer-Encoding: Chunked" 200 ) ( "Transfer-Encoding: gzip" 501 )
    ( "Transfer-Encoding: gzip, chunked" 501 ) ( "Transfer-Encoding: \x0bchunked" 400 )
    ( "Transfer-Encoding: chunked\r\nTransfer-Encoding: chunked" 400 )
    ( "Transfer-Encoding: chunked\r\nContent-Length: 5" 400 )
    ( "Expect: 100-continue" 200 ) ( "Expect: cake" 417 )
    let line:str want in line with_header want assert= end
end

test-each "whole head" ( "GET / HTTP/1.1\r\n\r\n" 400 ) ( "GET / HTTP/1.0\r\n\r\n" 200 )
    ( "\r\nGET / HTTP/1.0\r\n\r\n" 200 ) ( "\r\n\r\nGET / HTTP/1.0\r\n\r\n" 400 ) ( "\nGET / HTTP/1.0\r\n\r\n" 400 )
    ( "GET / HTTP/1.0\n\n" 400 ) ( "GET / HTTP/1.0\r\n\n" 400 ) ( "\r\n\r\n" 400 ) ( "" 0 )
    ( "GET / HTTP/1.0\r\nTransfer-Encoding: chunked\r\n\r\n" 400 )
    ( "GET / HTTP/1.1\r\nHost:\r\n\r\n" 400 ) ( "GET / HTTP/1.1\r\nHost: a/b\r\n\r\n" 400 )
    ( "GET / HTTP/1.1\r\nHost: [::1]:80\r\n\r\n" 200 )
    let text:str want in text status_of want assert= end
end

test "a URL as the target says the host"
    HttpHead.size alloc as HttpHead let h:HttpHead in
        defer h HttpHead.size free end
        h "GET HTTP://b:1/x?y HTTP/1.1\r\nHost: a\r\n\r\n" http_head_parse 200 assert=
        h.host@ "b:1" assert-str=  h.path@ "/x" assert-str=  h.query@ "y" assert-str=
    end
end

test "as many headers as there is room for, and one more"
    2048 strbuf_new let sb in
        defer sb strbuf_free end
        sb "GET / HTTP/1.0\r\n" strbuf_append drop
        HTTP_FIELDS_MAX for sb "A: b\r\n" strbuf_append drop end
        sb strbuf_len let n in
            sb "\r\n" strbuf_append strbuf_str status_of 200 assert=
            sb n strbuf_truncate drop
            sb "A: b\r\n\r\n" strbuf_append strbuf_str status_of 431 assert=
        end
    end
end

# The Connection header's say, and the version's.
test-each "keep" ( "HTTP/1.1" "" 1 ) ( "HTTP/1.1" "close" 0 ) ( "HTTP/1.1" "te, Close" 0 ) ( "HTTP/1.1" "keep-alive" 1 )
    ( "HTTP/1.0" "" 0 ) ( "HTTP/1.0" "Keep-Alive" 1 ) ( "HTTP/1.0" "keep-alive, close" 0 )
    let version:str value:str want in
        HttpHead.size alloc as HttpHead 128 strbuf_new let h:HttpHead sb in
            defer h HttpHead.size free end
            defer sb strbuf_free end
            h sb "GET / " strbuf_append version strbuf_append "\r\nHost: a\r\nConnection: " strbuf_append
            value strbuf_append "\r\n\r\n" strbuf_append strbuf_str http_head_parse 200 assert=
            h.keep@ want assert=
        end
    end
end

suite "chunks"

# The body that comes `step` bytes at a time, and the last status; what is
# left over is appended after a '|'.
[*, out:ptr, text:str | step:int] -> [* | status:int]
word unchunk
    let out text:str step in
        HttpChunks.size alloc as HttpChunks let c:HttpChunks in
            defer c HttpChunks.size free end
            c HttpChunks.size memzero
            0 step text.len min let used have in
                begin
                    c text.ptr used + have used - http_chunks_next
                    let piece:str n status in
                        out piece strbuf_append drop
                        n used+!
                        status 200 == if
                            out '|' strbuf_append_char text.ptr used + text.len used - strbuf_append drop
                        end
                        status 0 != if status ret end
                        n 0 == if
                            have text.len == if 0 ret end
                            have step + text.len min have!
                        end
                    end
                again
            end
        end
    end
end

test-each "body" ( "0\r\n\r\n" 200 "|" ) ( "3\r\nabc\r\n0\r\n\r\nGET" 200 "abc|GET" )
    ( "3\r\nabc\r\nA;x=\"y\"\r\n0123456789\r\n00\r\nT: v\r\n\r\n" 200 "abc0123456789|" )
    ( "3\r\nabcd\r\n0\r\n\r\n" 400 "abc" ) ( "3\nabc\r\n0\r\n\r\n" 400 "" ) ( "g\r\n" 400 "" ) ( "\r\n" 400 "" )
    ( "-1\r\n" 400 "" ) ( " 3\r\nabc" 400 "" ) ( "0x3\r\nabc" 400 "" ) ( "fffffffffffffffff\r\n" 400 "" )
    ( "3\r\nabc" 0 "abc" ) ( "3;a\rb\r\nabc" 400 "" ) ( "0\r\nT: v" 0 "" )
    let text:str want_status want:str in
        # (whatever the pieces are that it comes in)
        text.len for i in
            64 strbuf_new let sb in
                defer sb strbuf_free end
                sb text i 1 + unchunk want_status assert=
                sb strbuf_str want assert-str=
            end
        end
    end
end

test "a size's line and the last lines have a limit"
    8192 strbuf_new 64 strbuf_new let sb out in
        defer sb strbuf_free end
        defer out strbuf_free end
        sb '1' strbuf_append_char ';' strbuf_append_char drop
        400 for sb 'x' strbuf_append_char drop end
        out sb strbuf_str 7 unchunk 400 assert=
        sb strbuf_reset drop
        sb "0\r\n" strbuf_append drop
        200 for sb "Name: 0123456789012345\r\n" strbuf_append drop end
        out sb strbuf_str 100 unchunk 400 assert=
    end
end
