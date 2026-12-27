# http - an HTTP/1.1 server toolkit and a small client
#
# The server side:
#   INADDR_LOOPBACK 8080 4096 tcp_listen         # see net.sl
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
# request line; http_header looks a header up, http_read_body reads the
# body its Content-Length gives; http_respond writes a complete response
# that closes the connection.  http_async.sl reads and writes the same
# requests and responses in tasks of async.sl.
#
# A server that keeps connections open (with responses of its own: http_respond's
# say that it closes) reads the first request of each with http_read and the
# others with http_read_next.  A client may send a second request before the
# first is answered: http_read_next has it, http_read would begin anew.
#
# The client side (http:// only, no TLS):
#   "http://example.com/" http_get              # resp, or a negative error
#   dup 0 > if
#       dup http_resp_status puti  dup http_resp_body write_buf
#       http_resp_free
#   end
#
# http_fetch sends any method with a body; the response is read to its end
# (the request asks the server to close the connection) and its body
# decoded from chunks when it was sent so.

import stdlib.sl
import io.sl
import net.sl
import dns.sl
import strbuf.sl
import str.sl
import fs.sl
import url.sl
import hma.sl

# Request layout (80 bytes, heap allocated):
#   [req + 0]   buffer address        [req + 8]   buffer capacity
#   [req + 16]  bytes read
#   [req + 24]  method address        [req + 32]  method length
#   [req + 40]  path address          [req + 48]  path length
#   [req + 56]  query address         [req + 64]  query length
#   [req + 72]  bytes of the body that http_read_body read from the descriptor

#http_request_new [* | capacity:int] -> [* | own req:ptr]
# A request whose buffer holds `capacity` bytes: the most of a request
# (request line and headers) http_read keeps.
word http_request_new
    80 halloc
    dup 80 0 memset_bytes
    over halloc over swap !
    dup 8 + rot !
end
must-use

#http_request_free [* | req:ptr] -> [*]
word http_request_free
    dup @ hfree hfree
end

#__http_field! [*, req:ptr, offset:int | value] -> [*]
# Stores value in the request's cell at offset.
word __http_field! -rot + swap ! end

#http_buf [* | req:ptr] -> [* | addr:ptr]
word http_buf @ end

#http_raw [* | req:ptr] -> [*, addr:ptr | len:int]
# The bytes read for the request.
word http_raw dup @ swap 16 + @ end

#http_method [* | req:ptr] -> [*, addr:ptr | len:int]
word http_method dup 24 + @ swap 32 + @ end

#http_path [* | req:ptr] -> [*, addr:ptr | len:int]
# The request target without its query string ("/a/b" for "/a/b?x=1").
word http_path dup 40 + @ swap 48 + @ end

#http_query [* | req:ptr] -> [*, addr:ptr | len:int]
# The query string after '?', empty when there is none.
word http_query dup 56 + @ swap 64 + @ end

#http_headers_done? [* | req:ptr] -> [* | flag:flag]
# 1 once the bytes read contain the blank line that ends the headers.
word http_headers_done?
    http_raw "\r\n\r\n" index_of 0 >=
end

#http_parse_request_line [* | req:ptr] -> [* | ok:flag]
# Splits "METHOD /path?query HTTP/1.1" into the method, path and query
# fields; 0 when the request line (the bytes before the first CR or LF) is
# malformed: no space after the method, or none after the target.
word http_parse_request_line
    let req in
        # (the request line: up to the first CR or LF)
        req http_raw 10 index_of_byte dup 0 < if drop req 16 + @ end
        req http_raw 13 index_of_byte dup 0 < if drop req 16 + @ end
        min
        let line_len in
            req http_buf line_len 32 index_of_byte
            dup 0 <= if
                drop 0
            else
                let method_len in
                    req 24 req http_buf __http_field!
                    req 32 method_len __http_field!
                    req http_buf method_len + 1 +
                    line_len method_len - 1 -
                    let target target_len in
                        target target_len 32 index_of_byte
                        dup 0 <= if
                            drop 0
                        else
                            let tlen in
                                target tlen 63 index_of_byte
                                dup 0 < if drop tlen end
                                let plen in
                                    req 40 target __http_field!
                                    req 48 plen __http_field!
                                    plen tlen < if
                                        req 56 target plen + 1 + __http_field!
                                        req 64 tlen plen - 1 - __http_field!
                                    else
                                        req 56 target __http_field!
                                        req 64 0 __http_field!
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
end

# The pieces of a read loop; http_read below is one, and
# http_async.sl builds the same loop on non-blocking reads.  They keep
# no state in `with` locals, so a loop built from them may yield.

#http_request_reset [* | req:ptr] -> [*]
# Forgets the previous request read into req.
word http_request_reset
    16 + 64 0 memset_bytes
end

#http_room [* | req:ptr] -> [*, addr:ptr | len:int]
# Where the next bytes read go, and how many fit.
word http_room
    dup http_buf over 16 + @ +
    swap dup 8 + @ swap 16 + @ -
end

#http_wants_more? [* | req:ptr] -> [* | flag:flag]
# 1 while there is room and the headers have not ended.
word http_wants_more?
    dup http_room nip 0 > swap http_headers_done? not band
end

#http_add_read [*, req:ptr | n:int] -> [*]
# Counts n more bytes read into the room.
word http_add_read
    over 16 + @ + swap 16 + swap !
end

#http_finish_read [* | req:ptr] -> [* | ok:flag]
# Parses the request line once reading is over; 0 when nothing was read or
# the request line is malformed.
word http_finish_read
    dup 16 + @ 0 > if http_parse_request_line else drop 0 end
end

#__http_read_on [*, req:ptr | fd:Fd] -> [* | ok:flag]
# http_read's loop, behind the bytes the request has.
word __http_read_on
    while over http_wants_more? do
        over http_room 2 pick -rot syscall.read
        dup -4 == if
            drop                            # EINTR: read again
        elif dup 0 <= if
            drop break
        else
            2 pick swap http_add_read
        end
    end
    drop http_finish_read
end

#http_read [*, req:ptr | fd:Fd] -> [* | ok:flag]
# Reads a request from fd until the end of its headers (or until the buffer
# is full, or the client stops sending), then parses its request line.
# 1 when a request line was read.
word http_read
    over http_request_reset
    __http_read_on
end

#http_response_head [*, sb:ptr, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int | body_len:int] -> [* | sb:ptr]
# Appends the status line ("200 OK" for status) and the Content-Type,
# Content-Length, Server and Connection: close headers.  Append any other
# headers, then "\r\n" to end the header block.
word http_response_head
    let sb st st_len ty ty_len n in
        sb "HTTP/1.1 " strbuf_append st st_len strbuf_append
        "\r\nContent-Type: " strbuf_append ty ty_len strbuf_append
        "\r\nContent-Length: " strbuf_append n strbuf_append_int
        "\r\nServer: l2\r\nConnection: close\r\n" strbuf_append
    end
end

#http_send [*, fd:Fd | own sb:ptr] -> [* | written:int]
# Writes the buffer's contents to fd and frees the buffer; the bytes
# written, or a negative errno.
word http_send
    dup strbuf_str
    let fd sb addr len in
        fd addr len write_all
        sb strbuf_free
    end
end

#http_build_response [*, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int, body_addr:ptr, body_len:int | with_body:flag] -> [* | own sb:ptr]
# A whole response in a new string buffer.  Content-Length is always the
# body's length; the body itself is left out when with_body is 0 (for a
# HEAD request).
word http_build_response
    let st st_len ty ty_len body body_len with_body in
        256 body_len + strbuf_new
        st st_len ty ty_len body_len http_response_head
        "\r\n" strbuf_append
        with_body if body body_len strbuf_append end
    end
end

#http_respond [*, fd:Fd, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int, body_addr:ptr, body_len:int | with_body:flag] -> [* | written:int]
# Writes a whole response (see http_build_response); the bytes written, or
# a negative errno.
word http_respond
    http_build_response http_send
end

# ---------------------------------------------------------------------------
#  Headers and bodies
# ---------------------------------------------------------------------------

#__http_find_header [*, text_addr:ptr, text_len:int, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# Looks a header up in the head of a message (its first line, then lines
# "Name: value" ending in \r\n or \n, to a blank line): the value of the
# first one with the name, in any case, with the white space around it
# dropped; 0 0 0 when there is none.
word __http_find_header
    let t n k kn in
        t n 10 index_of_byte dup 0 < if drop 0 0 0 ret end 1 +
        with i in
            while i @ n < do
                t i @ + n i @ - 10 index_of_byte dup 0 < if drop n i @ - end
                let ln in
                    t i @ + ln
                    dup 0 > if 2dup + 1 - u8@ 13 == if 1 - end end
                    let la lnn in
                        lnn 0 == if 0 0 0 ret end
                        la lnn 58 index_of_byte
                        let c in
                            c 0 > if
                                la c k kn streq_ci if
                                    la c + 1 + lnn c - 1 - trim 1 ret
                                end
                            end
                        end
                    end
                    i ln 1 + +!
                end
            end
            0 0 0
        end
    end
end

#__http_head_end [*, addr:ptr | len:int] -> [* | n:int]
# Where the body starts: after the first blank line (\r\n\r\n or \n\n), or
# -1 when there is none yet.
word __http_head_end
    2dup "\r\n\r\n" index_of dup 0 >= if nip nip 4 + ret end drop
    "\n\n" index_of dup 0 >= if 2 + end
end

#http_next_request [* | req:ptr] -> [* | ok:flag]
# Forgets the request read and keeps what came behind it, the start of the
# connection's next one, for http_read_next.  0, and nothing kept, when it is not
# known where the next one starts: no request was read, its body was not read
# to its end (http_read_body), or it has no plain length (Transfer-Encoding, a
# Content-Length that is no number).  The connection must be closed then.
word http_next_request
    let req in
        req http_raw __http_head_end  req http_content_length  req http_raw nip
        let head body all in
            req "Transfer-Encoding" http_header nip nip
            body 0 < if req "Content-Length" http_header nip nip or 0 body! end
            head 0 < or if req http_request_reset 0 ret end
            # (the part of the body that came with the head)
            all head - body min let had in
                had req 72 + @ + body < if req http_request_reset 0 ret end
                all head - had - let left in
                    req http_buf dup head + had + left memmove
                    req http_request_reset
                    req left http_add_read
                end
            end
        end
        1
    end
end

#http_header [*, req:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of a header of the request read (the name in any case, the
# value trimmed): a piece of its buffer, or 0 0 0.
word http_header
    rot http_raw 2swap __http_find_header
end

#__http_length [*, addr:ptr, len:int, found:flag] -> [* | n:int]
# A Content-Length header's value: the number, or -1.
word __http_length
    not if 2drop -1 ret end
    parse_int if dup 0 < if drop -1 end else drop -1 end
end

#http_content_length [* | req:ptr] -> [* | n:int]
# The request's Content-Length, or -1 when it has none (or it is not a
# number).
word http_content_length
    "Content-Length" http_header __http_length
end

#_http_body_start [*, req:ptr | most:int] -> [*, sb:ptr | len:int]
# The request's body as far as it came with the head, in a buffer with room for
# all of its len bytes; 0 0 when there is no whole head or it is longer than most.
word _http_body_start
    let req most in
        req http_raw __http_head_end  req http_content_length 0 max
        let start len in
            start 0 < len most > or if 0 as ptr 0 ret end
            len 1 + strbuf_new
            req http_raw start - swap start + swap len min strbuf_append
            len
        end
    end
end

#_http_body_room [*, sb:ptr | len:int] -> [*, addr:ptr | len:int]
# Where the body's next bytes go, and how many are missing.
word _http_body_room
    let sb len in sb strbuf_data sb strbuf_len + len sb strbuf_len - end
end

#_http_body_add [*, req:ptr, sb:ptr | n:int] -> [*]
# Counts n more bytes read into the room.
word _http_body_add
    let req sb n in req 72 + n +!  sb 8 + n +! end
end

#http_read_body [*, req:ptr, fd:Fd | max:int] -> [*, own addr:ptr, len:int | ok:flag]
# The request's body, as long as its Content-Length says (none: empty),
# from the bytes http_read took past the headers and then from fd: a new
# string (free it with str_free).  On failure (a body longer than max, the
# connection closed early, a read error) addr and len are 0 and ok 0.
word http_read_body
    let req fd max in
        req max _http_body_start let sb len in
            sb 0 == if 0 0 0 ret end
            while sb strbuf_len len < do
                fd sb len _http_body_room syscall.read
                dup -4 == if drop continue end
                dup 0 <= if drop sb strbuf_free 0 0 0 ret end
                let n in req sb n _http_body_add end
            end
            sb strbuf_detach 1
        end
    end
end

#http_read_next [*, req:ptr | fd:Fd] -> [* | ok:flag]
# http_read for the next request of the same connection: what came behind the
# last one is its start (see http_next_request; 0 when that gives 0).
word http_read_next
    let req fd in req http_next_request if req fd __http_read_on else 0 end end
end

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

# How long the client waits on a read or a write before it fails.
const HTTP_TIMEOUT_MS 30000

# Response layout (cells): [0] the bytes read (addr len), [16] the status,
# [24] the head (addr len), [40] the body (addr len), [56] 1 when the body
# is memory of its own (decoded from chunks).

#__http_dechunk [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# A chunked body decoded, as a new string (as much of it as there is when
# it is cut short or malformed).
word __http_dechunk
    let a n in
        n 1 + strbuf_new 0
        with sb i in
            begin
                0 0
                with sz nd in
                    while i @ n < nd @ 15 < and if a i @ + u8@ hex_digit_value 0 >= else 0 end do
                        sz @ 4 shl a i @ + u8@ hex_digit_value + sz swap !
                        nd 1 +! i 1 +!
                    end
                    nd @ 0 == if break end
                    a i @ + n i @ - 10 index_of_byte dup 0 < if drop break end
                    i swap 1 + +!
                    sz @ 0 == if break end
                    sz @ n i @ - min
                    sb @ a i @ + 2 pick strbuf_append drop
                    i swap +!
                    i @ n < if a i @ + u8@ 13 == if i 1 +! end end
                    i @ n < if a i @ + u8@ 10 == if i 1 +! end end
                end
            again
            sb @ strbuf_detach
        end
    end
end

#http_resp_status [* | resp:ptr] -> [* | status:int]
# The response's status code (200, 404, ...).
word http_resp_status 16 + @ end

#http_resp_header [*, resp:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of one of the response's headers, as http_header.
word http_resp_header
    rot dup 24 + @ swap 32 + @ 2swap __http_find_header
end

#http_resp_body [* | resp:ptr] -> [*, addr:ptr | len:int]
# The response's body (decoded when it came in chunks), valid until
# http_resp_free.
word http_resp_body dup 40 + @ swap 48 + @ end

#http_resp_free [* | resp:ptr] -> [*]
word http_resp_free
    dup 56 + @ if dup http_resp_body str_free end
    dup @ over 8 + @ str_free
    hfree
end

#__http_parse_resp [*, addr:ptr | len:int] -> [* | resp]
# A response from the bytes read (which it takes over), or -71 (EPROTO,
# the bytes freed) when they do not start with a status line.
word __http_parse_resp
    let a n in
        n 12 < if a n str_free -71 ret end
        a "HTTP/" drop 5 memeq not if a n str_free -71 ret end
        a n 32 index_of_byte
        dup 0 < over 4 + n > or if drop a n str_free -71 ret end
        a + 1 + 3 parse_int not over 100 < or over 999 > or if drop a n str_free -71 ret end
        64 halloc dup 64 memzero
        let st resp in
            resp a ! resp 8 + n ! resp 16 + st !
            a n __http_head_end dup 0 < if drop n end
            let he in
                resp 24 + a ! resp 32 + he !
                a he + n he -
                let ba bn in
                    resp "Transfer-Encoding" http_resp_header
                    if dup 7 >= if + 7 - 7 "chunked" streq_ci else 2drop 0 end else 2drop 0 end
                    if
                        ba bn __http_dechunk
                        resp 48 + swap ! resp 40 + swap ! resp 56 + 1 !
                    else
                        resp "Content-Length" http_resp_header __http_length
                        dup 0 < if drop bn else bn min end
                        resp 48 + swap ! resp 40 + ba !
                    end
                end
            end
            resp
        end
    end
end

#__http_host [*, sb:ptr | url:ptr] -> [* | sb:ptr]
# Appends the Host header's value: the host (an IPv6 one in brackets),
# then :port when the URL gives one.
word __http_host
    let sb url in
        url url_host 58 index_of_byte 0 >= if
            sb 91 strbuf_append_char url url_host strbuf_append 93 strbuf_append_char drop
        else
            sb url url_host strbuf_append drop
        end
        url 96 + @ 0 >= if sb 58 strbuf_append_char url 96 + @ strbuf_append_uint drop end
        sb
    end
end

#http_fetch [*, method_addr:ptr, method_len:int, url_addr:ptr, url_len:int, body_addr:ptr | body_len:int] -> [* | own resp]
# Sends a request (the body, when there is one, with its Content-Length)
# to an http:// URL and reads the whole response: a new resp (free it with
# http_resp_free), or a negative error: an errno (-22 for a URL that is not
# one, -93 for one that is not http://, -71 for a reply that is not
# HTTP), or one of dns.sl's DNS_E_ errors.
word http_fetch
    let m mn u un b bn in
        u un url_parse dup 0 == if drop -22 ret end
        SOCKADDR_SIZE alloc
        let url sa in
            url url_scheme "http" streq_ci url url_host nip 0 > and not if
                url url_free sa SOCKADDR_SIZE free -93 ret
            end
            url url_host url url_port sa dns_resolve_sa
            dup 1 != if
                dup 0 == if drop DNS_E_NAME end
                url url_free sa SOCKADDR_SIZE free ret
            end
            drop
            sa tcp_connect_sa
            sa SOCKADDR_SIZE free
            dup 0 < if url url_free ret end
            let fd in
                # (without the limit, a refused option: it only waits longer)
                fd HTTP_TIMEOUT_MS sock_set_timeout ignore
                256 bn + strbuf_new
                m mn strbuf_append 32 strbuf_append_char
                url url_path dup 0 == if 2drop "/" end strbuf_append
                url url_query nip if 63 strbuf_append_char url url_query strbuf_append end
                " HTTP/1.1\r\nHost: " strbuf_append url __http_host
                "\r\nUser-Agent: l2\r\nAccept: */*\r\nConnection: close\r\n" strbuf_append
                bn 0 > if "Content-Length: " strbuf_append bn strbuf_append_uint "\r\n" strbuf_append end
                "\r\n" strbuf_append b bn strbuf_append
                url url_free
                let sb in
                    fd sb strbuf_data sb strbuf_len sock_send_all
                    sb strbuf_free
                    dup 0 < if fd close ignore ret end
                    drop
                end
                fd fd_read_all
                fd close ignore
                let ra rn res in
                    res 0 < rn 0 == and if ra rn str_free res ret end
                    ra rn __http_parse_resp
                end
            end
        end
    end
end
must-use

#http_get [*, url_addr:ptr | url_len:int] -> [* | own resp]
# http_fetch with GET and no body.
word http_get
    "GET" 2swap 0 0 http_fetch
end
