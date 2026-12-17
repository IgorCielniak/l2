# http.sl's client: http_get and http_fetch against a forked server (a plain
# response, a chunked one with a header, a POST echoed with its headers, a
# body read to the close, garbage), and URLs it refuses.
import stdlib.sl
import process.sl
import strbuf.sl
import http.sl

word serve_one
    with lfd req in
        lfd @ tcp_accept
        with fd in
            req @ fd @ http_read drop
            req @ http_path
            2dup "/hello" streq if 2drop
                fd @ "200 OK" "text/plain" "hi\n" 1 http_respond drop
            else 2dup "/chunked" streq if 2drop
                fd @ "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nX-Thing:  yes  \r\n\r\n5\r\nhello\r\n7;ext=1\r\n, world\r\n0\r\n\r\n" write_all drop
            else 2dup "/echo" streq if 2drop
                req @ fd @ 100 http_read_body
                with ba bn ok in
                    256 strbuf_new
                    req @ http_method strbuf_append 32 strbuf_append_char
                    req @ "content-length" http_header drop strbuf_append 32 strbuf_append_char
                    req @ "HOST" http_header nip nip strbuf_append_uint 32 strbuf_append_char
                    req @ http_query strbuf_append 32 strbuf_append_char
                    ok @ strbuf_append_uint 32 strbuf_append_char
                    ba @ bn @ strbuf_append
                    with sb in
                        fd @ "201 Created" "text/plain" sb @ strbuf_str 1 http_respond drop
                        sb @ strbuf_free
                    end
                    ba @ bn @ str_free
                end
            else 2dup "/nolen" streq if 2drop
                fd @ "HTTP/1.0 404 Not Found\r\nServer: x\r\n\r\nuntil the end" write_all drop
            else 2drop
                fd @ "not http at all\n" write_all drop
            end
            fd @ close drop
        end
    end
end

word show
    dup 0 < if "error " write_buf puti cr ret end
    dup http_resp_status puti 32 putc
    dup "x-thing" http_resp_header puti 91 putc write_buf 93 putc 32 putc
    dup http_resp_body write_buf cr
    http_resp_free
end

word urlf
    with port p pn in
        64 strbuf_new "http://127.0.0.1:" strbuf_append port @ strbuf_append_uint p @ pn @ strbuf_append
    end
end

word main
    INADDR_LOOPBACK 0 16 tcp_listen
    dup sock_local_port
    with lfd port in
        fork dup 0 == if
            drop
            4096 http_request_new
            5 for lfd @ over serve_one end
            http_request_free
            0 exit
        end
        with pid in
            lfd @ close drop
            port @ "/hello" urlf dup strbuf_str http_get show strbuf_free
            port @ "/chunked" urlf dup strbuf_str http_get show strbuf_free
            port @ "/echo?a=1" urlf "POST" 2 pick strbuf_str "the body" http_fetch show strbuf_free
            port @ "/nolen" urlf dup strbuf_str http_get show strbuf_free
            port @ "/x" urlf dup strbuf_str http_get show strbuf_free
            pid @ wait_code puti cr
        end
    end
    "https://example.com/" http_get show
    "nope" http_get show
    "http://[::1/" http_get show
    "http://127.0.0.1:1/" http_get show
    0
end
