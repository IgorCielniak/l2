# http - a minimal HTTP/1.1 server toolkit
#
#   INADDR_LOOPBACK 8080 16 tcp_listen         # see stdlib/net.sl
#   8192 http_request_new
#   ... for each connection, client fd on the stack:
#   2dup swap http_read if
#       over http_path "/hello" streq if
#           dup "200 OK" "text/plain" "hi\n" 1 http_respond drop
#       end
#   end
#   sock_close
#
# http_read reads one request (up to the end of its headers) and splits its
# request line; http_respond writes a complete response that closes the
# connection.  Request bodies are not read.

import stdlib/stdlib.sl
import stdlib/io.sl
import stdlib/net.sl
import stdlib/strbuf.sl
import stdlib/str.sl
import stdlib/hma.sl

# Request layout (72 bytes, heap allocated):
#   [req + 0]   buffer address        [req + 8]   buffer capacity
#   [req + 16]  bytes read
#   [req + 24]  method address        [req + 32]  method length
#   [req + 40]  path address          [req + 48]  path length
#   [req + 56]  query address         [req + 64]  query length

#http_request_new [* | capacity] -> [* | req]
# A request whose buffer holds `capacity` bytes: the most of a request
# (request line and headers) http_read keeps.
word http_request_new
    72 halloc
    dup 72 0 memset_bytes
    over halloc over swap !
    dup 8 + rot !
end

#http_request_free [* | req] -> [*]
word http_request_free
    dup @ hfree hfree
end

#http_field! [*, req, offset | value] -> [*]
word http_field! -rot + swap ! end

#http_buf [* | req] -> [* | addr]
word http_buf @ end

#http_raw [* | req] -> [*, addr | len]
# The bytes read for the request.
word http_raw dup @ swap 16 + @ end

#http_method [* | req] -> [*, addr | len]
word http_method dup 24 + @ swap 32 + @ end

#http_path [* | req] -> [*, addr | len]
# The request target without its query string ("/a/b" for "/a/b?x=1").
word http_path dup 40 + @ swap 48 + @ end

#http_query [* | req] -> [*, addr | len]
# The query string after '?', empty when there is none.
word http_query dup 56 + @ swap 64 + @ end

#http_headers_done [* | req] -> [* | bool]
# 1 once the bytes read contain the blank line that ends the headers.
word http_headers_done
    http_raw "\r\n\r\n" index_of 0 >=
end

#http_parse_request_line [* | req] -> [* | ok]
# Splits "METHOD /path?query HTTP/1.1" into the method, path and query
# fields; 0 when the request line is malformed.
word http_parse_request_line
    with req in
        req @ http_raw 32 index_of_byte
        dup 0 <= if
            drop 0
        else
            with method_len in
                req @ 24 req @ http_buf http_field!
                req @ 32 method_len @ http_field!
                req @ http_buf method_len @ + 1 +
                req @ 16 + @ method_len @ - 1 -
                with target target_len in
                    target @ target_len @ 32 index_of_byte
                    dup 0 <= if
                        drop 0
                    else
                        with tlen in
                            target @ tlen @ 63 index_of_byte
                            dup 0 < if drop tlen @ end
                            with plen in
                                req @ 40 target @ http_field!
                                req @ 48 plen @ http_field!
                                plen @ tlen @ < if
                                    req @ 56 target @ plen @ + 1 + http_field!
                                    req @ 64 tlen @ plen @ - 1 - http_field!
                                else
                                    req @ 56 target @ http_field!
                                    req @ 64 0 http_field!
                                end
                            end
                            1
                        end
                    end
                end
            end
        end
    end
end

# The pieces of a read loop; http_read below is one, and
# libs/http_async.sl builds the same loop on non-blocking reads.  They keep
# no state in `with` locals, so a loop built from them may yield.

#http_request_reset [* | req] -> [*]
# Forgets the previous request read into req.
word http_request_reset
    16 + 56 0 memset_bytes
end

#http_room [* | req] -> [*, addr | len]
# Where the next bytes read go, and how many fit.
word http_room
    dup http_buf over 16 + @ +
    swap dup 8 + @ swap 16 + @ -
end

#http_wants_more [* | req] -> [* | bool]
# 1 while there is room and the headers have not ended.
word http_wants_more
    dup http_room nip 0 > swap http_headers_done not band
end

#http_add_read [*, req | n] -> [*]
# Counts n more bytes read into the room.
word http_add_read
    over 16 + @ + swap 16 + swap !
end

#http_finish_read [* | req] -> [* | ok]
# Parses the request line once reading is over; 0 when nothing was read or
# the request line is malformed.
word http_finish_read
    dup 16 + @ 0 > if http_parse_request_line else drop 0 end
end

#http_read [*, req | fd] -> [* | ok]
# Reads a request from fd until the end of its headers (or until the buffer
# is full, or the client stops sending), then parses its request line.
# 1 when a request line was read.
word http_read
    over http_request_reset
    while over http_wants_more do
        over http_room 2 pick -rot syscall.read
        dup -4 == if
            drop                            # EINTR: read again
        else dup 0 <= if
            drop break
        else
            2 pick swap http_add_read
        end
    end
    drop http_finish_read
end

#http_response_head [*, sb, status_addr, status_len, type_addr, type_len | body_len] -> [* | sb]
# Appends the status line ("200 OK" for status) and the Content-Type,
# Content-Length, Server and Connection: close headers.  Append any other
# headers, then "\r\n" to end the header block.
word http_response_head
    with sb st st_len ty ty_len n in
        sb @ "HTTP/1.1 " strbuf_append st @ st_len @ strbuf_append
        "\r\nContent-Type: " strbuf_append ty @ ty_len @ strbuf_append
        "\r\nContent-Length: " strbuf_append n @ strbuf_append_int
        "\r\nServer: l2\r\nConnection: close\r\n" strbuf_append
    end
end

#http_send [*, fd | sb] -> [* | written]
# Writes the buffer's contents to fd and frees the buffer; the bytes
# written, or a negative errno.
word http_send
    dup strbuf_str
    with fd sb addr len in
        fd @ addr @ len @ write_all
        sb @ strbuf_free
    end
end

#http_build_response [*, status_addr, status_len, type_addr, type_len, body_addr, body_len | with_body] -> [* | sb]
# A whole response in a new string buffer.  Content-Length is always the
# body's length; the body itself is left out when with_body is 0 (for a
# HEAD request).
word http_build_response
    with st st_len ty ty_len body body_len with_body in
        256 body_len @ + strbuf_new
        st @ st_len @ ty @ ty_len @ body_len @ http_response_head
        "\r\n" strbuf_append
        with_body @ if body @ body_len @ strbuf_append end
    end
end

#http_respond [*, fd, status_addr, status_len, type_addr, type_len, body_addr, body_len | with_body] -> [* | written]
# Writes a whole response (see http_build_response); the bytes written, or
# a negative errno.
word http_respond
    http_build_response http_send
end
