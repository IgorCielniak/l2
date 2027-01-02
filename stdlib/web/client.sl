# web/client - an HTTP/1.1 server toolkit and a small client
#
# The server side:
#   INADDR_LOOPBACK 8080 4096 tcp_listen ?ret    # see net.sl
#   8192 http_request_new
#   ... for each connection, client fd on the stack (above the request):
#   2dup http_read if
#       over http_path "/hello" streq if
#           dup "200 OK" "text/plain" "hi\n" 1 http_respond drop
#       end
#   end
#   sock_close
#
# http_read reads one request (up to the end of its headers) and splits its
# request line; http_header looks a header up, http_read_body reads the
# body its Content-Length gives; http_respond writes a complete response
# that closes the connection.  web/client_async.sl reads and writes the same
# requests and responses in tasks of async.sl.
#
# A server that keeps connections open (with responses of its own: http_respond's
# say that it closes) reads the first request of each with http_read and the
# others with http_read_next.  A client may send a second request before the
# first is answered: http_read_next has it, http_read would begin anew.
#
# The client side (http:// only, no TLS):
#   import errno.sl                              # strerror
#   "http://example.com/" http_get let resp err in
#       err if "no answer: " write_buf err strerror puts ret end
#       resp http_resp_status puti cr  resp http_resp_body write_buf
#       resp http_resp_free
#   end
#
# http_fetch sends any method with a body; the response is read to its end
# (the request asks the server to close the connection, but one that says how
# long it is need not) and its body decoded from chunks when it was sent so.
# One that breaks off before its end is an error, not a shorter body.

import ../stdlib.sl
import ../core/io.sl
import ../errno.sl
import ../net.sl
import ../dns.sl
import ../strbuf.sl
import ../str.sl
import ../fs.sl
import ../url.sl
import ../hma.sl
import ../lang/short_circuit.sl

# Request layout (88 bytes, heap allocated):
#   [req + 0]   buffer address        [req + 8]   buffer capacity
#   [req + 16]  bytes read
#   [req + 24]  method address        [req + 32]  method length
#   [req + 40]  path address          [req + 48]  path length
#   [req + 56]  query address         [req + 64]  query length
#   [req + 72]  bytes of the body that http_read_body read from the descriptor
#   [req + 80]  so many of the bytes read have no blank line

# A request whose buffer holds `capacity` bytes: the most of a request
# (request line and headers) http_read keeps.
[* | capacity:int] -> [* | own req:ptr]
word http_request_new
    88 halloc
    dup 88 0 memset_bytes
    over halloc over swap !
    dup 8 + rot !
end
must-use

[* | own req:ptr] -> [*]
word http_request_free
    dup @ hfree hfree
end

# Stores value in the request's cell at offset.
[*, req:ptr, offset:int | value:any] -> [*]
word __http_field! -rot + swap ! end

[* | req:ptr] -> [* | addr:ptr in req]
word http_buf @ end

# The bytes read for the request.
[* | req:ptr] -> [*, addr:ptr in req | len:int]
word http_raw dup @ swap 16 + @ end

[* | req:ptr] -> [*, addr:ptr in req | len:int]
word http_method dup 24 + @ swap 32 + @ end

# The request target without its query string ("/a/b" for "/a/b?x=1").
[* | req:ptr] -> [*, addr:ptr in req | len:int]
word http_path dup 40 + @ swap 48 + @ end

# The query string after '?', empty when there is none.
[* | req:ptr] -> [*, addr:ptr in req | len:int]
word http_query dup 56 + @ swap 64 + @ end

# 1 once the bytes read contain the blank line that ends the headers.
[* | req:ptr] -> [* | bool]
word http_headers_done?
    let req in
        req http_raw req 80 + @ let a n seen in
            # (what was looked through is not again, however few come at a time)
            seen n min 3 - 0 max seen!
            a seen + n seen - "\r\n\r\n" index_of 0 >= if 1 ret end
            req 80 + n !
            0
        end
    end
end

# Splits "METHOD /path?query HTTP/1.1" into the method, path and query
# fields; 0 when the request line (the bytes before the first CR or LF) is
# malformed: no space after the method, or none after the target.
[* | req:ptr] -> [* | ok:bool]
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
# web/client_async.sl builds the same loop on non-blocking reads.  They keep
# no state in `let` locals, so a loop built from them may yield.

# Forgets the previous request read into req.
[* | req:ptr] -> [*]
word http_request_reset
    16 + 72 0 memset_bytes
end

# Where the next bytes read go, and how many fit.
[* | req:ptr] -> [*, addr:ptr | len:int]
word http_room
    dup http_buf over 16 + @ +
    swap dup 8 + @ swap 16 + @ -
end

# 1 while there is room and the headers have not ended.
[* | req:ptr] -> [* | bool]
word http_wants_more?
    dup http_room nip 0 > swap http_headers_done? not band
end

# Counts n more bytes read into the room.
[*, req:ptr | n:int] -> [*]
word http_add_read
    over 16 + @ + swap 16 + swap !
end

# Parses the request line once reading is over; 0 when nothing was read or
# the request line is malformed.
[* | req:ptr] -> [* | ok:bool]
word http_finish_read
    dup 16 + @ 0 > if http_parse_request_line else drop 0 end
end

# Reads once: how many bytes, 0 or less when no more come.  A signal does not break it off, and
# the time limit of a socket holds all the same.
[*, fd:Fd, buf:ptr | n:int] -> [* | got:int]
word __http_read_some
    let fd buf n in
        begin
            fd buf n syscall.read dup EINTR neg != if ret end drop
            fd buf n sock_recv let got err in
                # (what is no socket has no limit)
                err ENOTSOCK neg != if err if err as int else got end ret end
            end
        again
    end
end

# http_read's loop, behind the bytes the request has.
[*, req:ptr | fd:Fd] -> [* | ok:bool]
word __http_read_on
    while over http_wants_more? do
        over http_room 2 pick -rot __http_read_some
        dup 0 <= if
            drop break
        else
            2 pick swap http_add_read
        end
    end
    drop http_finish_read
end

# Reads a request from fd until the end of its headers (or until the buffer
# is full, or the client stops sending), then parses its request line.
# 1 when a request line was read.
[*, req:ptr | fd:Fd] -> [* | ok:bool]
word http_read
    over http_request_reset
    __http_read_on
end

# Appends the status line ("200 OK" for status) and the Content-Type,
# Content-Length, Server and Connection: close headers.  Append any other
# headers, then "\r\n" to end the header block.
[*, sb:ptr, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int | body_len:int] -> [* | sb:ptr]
word http_response_head
    let sb st st_len ty ty_len n in
        sb "HTTP/1.1 " strbuf_append st st_len strbuf_append
        "\r\nContent-Type: " strbuf_append ty ty_len strbuf_append
        "\r\nContent-Length: " strbuf_append n strbuf_append_int
        "\r\nServer: l2\r\nConnection: close\r\n" strbuf_append
    end
end

# Writes the buffer's contents to fd and frees the buffer.
[*, fd:Fd | own sb:ptr] -> [* | err:Err]
word http_send
    dup strbuf_str
    let fd sb addr len in
        fd addr len write_all
        sb strbuf_free
    end
end

# A whole response in a new string buffer.  Content-Length is always the
# body's length; the body itself is left out when with_body is 0 (for a
# HEAD request).
[*, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int, body_addr:ptr, body_len:int | with_body:bool] -> [* | own sb:ptr]
word http_build_response
    let st st_len ty ty_len body body_len with_body in
        256 body_len + strbuf_new
        st st_len ty ty_len body_len http_response_head
        "\r\n" strbuf_append
        with_body if body body_len strbuf_append end
    end
end

# Writes a whole response (see http_build_response).
[*, fd:Fd, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int, body_addr:ptr, body_len:int | with_body:bool] -> [* | err:Err]
word http_respond
    http_build_response http_send
end

# ---------------------------------------------------------------------------
#  Headers and bodies
# ---------------------------------------------------------------------------

# Looks a header up in the head of a message (its first line, then lines
# "Name: value" ending in \r\n or \n, to a blank line): the value of the
# first one with the name, in any case, with the white space around it
# dropped; 0 0 0 when there is none.
[*, text_addr:ptr, text_len:int, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:bool]
word __http_find_header
    let t n k kn in
        t n 10 index_of_byte dup 0 < if drop 0 0 0 ret end 1 +
        let i in
            while i n < do
                t i + n i - 10 index_of_byte dup 0 < if drop n i - end
                let ln in
                    t i + ln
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
                    ln 1 + i+!
                end
            end
            0 0 0
        end
    end
end

# Where the body starts: after the first blank line (\r\n\r\n or \n\n), or
# -1 when there is none yet.
[*, addr:ptr | len:int] -> [* | n:int]
word __http_head_end
    2dup "\r\n\r\n" index_of dup 0 >= if nip nip 4 + ret end drop
    "\n\n" index_of dup 0 >= if 2 + end
end

# Forgets the request read and keeps what came behind it, the start of the
# connection's next one, for http_read_next.  0, and nothing kept, when it is not
# known where the next one starts: no request was read, its body was not read
# to its end (http_read_body), or it has no plain length (Transfer-Encoding, a
# Content-Length that is no number).  The connection must be closed then.
[* | req:ptr] -> [* | ok:bool]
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

# The value of a header of the request read (the name in any case, the
# value trimmed): a piece of its buffer, or 0 0 0.
[*, req:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr in req, len:int | found:bool]
word http_header
    rot http_raw 2swap __http_find_header
end

# A Content-Length header's value: the number, or -1.
[*, addr:ptr, len:int | found:bool] -> [* | n:int]
word __http_length
    not if 2drop -1 ret end
    parse_int if dup 0 < if drop -1 end else drop -1 end
end

# The request's Content-Length, or -1 when it has none (or it is not a
# number).
[* | req:ptr] -> [* | n:int]
word http_content_length
    "Content-Length" http_header __http_length
end

# The request's body as far as it came with the head, in a buffer with room for
# all of its len bytes; 0 0 when there is no whole head or it is longer than most.
[*, req:ptr | most:int] -> [*, sb:ptr | len:int]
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

# Where the body's next bytes go, and how many are missing.
[*, sb:ptr | len:int] -> [*, addr:ptr | len:int]
word _http_body_room
    let sb len in sb strbuf_data sb strbuf_len + len sb strbuf_len - end
end

# Counts n more bytes read into the room.
[*, req:ptr, sb:ptr | n:int] -> [*]
word _http_body_add
    let req sb n in req 72 + n +!  sb 8 + n +! end
end

# The request's body, as long as its Content-Length says (none: empty),
# from the bytes http_read took past the headers and then from fd: a new
# string (free it with str_free).  On failure (a body longer than max, the
# connection closed early, a read error) addr and len are 0 and ok 0.
[*, req:ptr, fd:Fd | max:int] -> [*, own addr:ptr, len:int | ok:bool]
word http_read_body
    let req fd max in
        req max _http_body_start let sb len in
            sb 0 == if 0 0 0 ret end
            while sb strbuf_len len < do
                fd sb len _http_body_room __http_read_some
                dup 0 <= if drop sb strbuf_free 0 0 0 ret end
                let n in req sb n _http_body_add end
            end
            sb strbuf_detach 1
        end
    end
end

# http_read for the next request of the same connection: what came behind the
# last one is its start (see http_next_request; 0 when that gives 0).
[*, req:ptr | fd:Fd] -> [* | ok:bool]
word http_read_next
    let req fd in req http_next_request and-if req fd __http_read_on end end
end

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

# How long the client waits on a read or a write before it fails.
const HTTP_TIMEOUT_MS 30000

# Response layout (cells): [0] the bytes read (addr len), [16] the status,
# [24] the head (addr len), [40] the body (addr len), [56] 1 when the body
# is memory of its own (decoded from chunks).

# A chunked body decoded, as a new string (as much of it as there is when
# it is cut short or malformed), and whether its last chunk, the empty one, was there.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ended:bool]
word __http_dechunk
    let a n in
        n 1 + strbuf_new 0 0
        let sb i ended in
            begin
                0 0
                let sz nd in
                    while i n < nd 15 < and and-if a i + u8@ hex_digit_value 0 >= end do
                        sz 4 shl a i + u8@ hex_digit_value + sz!
                        1 nd+! &i 1 +!
                    end
                    nd 0 == if break end
                    a i + n i - 10 index_of_byte dup 0 < if drop break end
                    &i swap 1 + +!
                    sz 0 == if 1 ended! break end
                    sz n i - min
                    sb a i + 2 pick strbuf_append drop
                    i+!
                    i n < if a i + u8@ 13 == if &i 1 +! end end
                    i n < if a i + u8@ 10 == if &i 1 +! end end
                end
            again
            sb strbuf_detach ended
        end
    end
end

# The response's status code (200, 404, ...).
[* | resp:ptr] -> [* | status:int]
word http_resp_status 16 + @ end

# The value of one of the response's headers, as http_header.
[*, resp:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr in resp, len:int | found:bool]
word http_resp_header
    rot dup 24 + @ swap 32 + @ 2swap __http_find_header
end

# The response's body (decoded when it came in chunks), valid until
# http_resp_free.
[* | resp:ptr] -> [*, addr:ptr in resp | len:int]
word http_resp_body dup 40 + @ swap 48 + @ end

[* | own resp:ptr] -> [*]
word http_resp_free
    dup 56 + @ if dup http_resp_body str_free end
    dup @ over 8 + @ str_free
    hfree
end

# Whether the head says that the body comes in chunks.
[* | head:str] -> [* | bool]
word __http_chunked?
    "Transfer-Encoding" __http_find_header
    if dup 7 >= if + 7 - 7 "chunked" streq_ci else 2drop 0 end else 2drop 0 end
end

# A response's head is looked for in so many bytes.
const __HTTP_HEAD_MOST 262144

# Whether these bytes are a whole response to a request of that method: 1, 0 when more has to
# come, -1 when only the end of the connection tells.
[*, method:str | text:str] -> [* | whole:int]
word _http_whole
    let m:str text:str in
        text.ptr text.len __HTTP_HEAD_MOST min __http_head_end let at in
            at 0 < if 0 ret end
            # (the answer to a HEAD has the length that a GET's would have)
            m "HEAD" streq if 1 ret end
            text.ptr at ' ' str_cut drop 2swap 2drop 3 min match
                ["204" | "304"] => 1 ret
                [_] =>
            end
            text.ptr at __http_chunked? if
                # (the blank line behind the last chunk, or one of the body's)
                text "\r\n\r\n" ends_with? not if 0 ret end
                text.ptr at + text.len at - __http_dechunk let body:str ended in body str_free ended end ret
            end
            text.ptr at "Content-Length" __http_find_header __http_length let n in
                n 0 < if -1 else text.len at - n >= end
            end
        end
    end
end

# The heads at the beginning that only announce a response (100 Continue, 103 Early Hints) taken
# out of what came; 101 is a response.
[* | sb:ptr] -> [*]
word _http_pass_over
    let sb in
        begin
            sb strbuf_str let text:str in
                text.len 12 < if ret end
                text.ptr 5 "HTTP/" streq not if ret end
                text.ptr text.len __HTTP_HEAD_MOST min ' ' index_of_byte 1 + let at in
                    at 0 == at 3 + text.len > or if ret end
                    text.ptr at + u8@ '1' != if ret end
                    text.ptr at + 3 "101" streq if ret end
                end
                text.ptr text.len __HTTP_HEAD_MOST min __http_head_end let head in
                    head 0 < if ret end
                    text.ptr dup head + text.len head - memmove
                    sb 8 + head neg +!
                end
            end
        again
    end
end

# A response from the bytes read (which it takes over).  The error is -EPROTO
# (the bytes freed) when they do not start with a status line.
[*, own addr:ptr | len:int] -> [*, own resp:ptr|0 | err:Err]
word _http_parse_resp
    let a n in
        n 12 < if a n str_free -71 fail-ret end
        a "HTTP/" drop 5 memeq not if a n str_free -71 fail-ret end
        a n 32 index_of_byte
        dup 0 < over 4 + n > or if drop a n str_free -71 fail-ret end
        a + 1 + 3 parse_int not over 100 < or over 999 > or if drop a n str_free -71 fail-ret end
        64 halloc dup 64 memzero
        let st resp in
            resp a ! resp 8 + n ! resp 16 + st !
            a n __http_head_end dup 0 < if drop n end
            let he in
                resp 24 + a ! resp 32 + he !
                a he + n he -
                let ba bn in
                    a he __http_chunked? if
                        ba bn __http_dechunk drop
                        resp 48 + swap ! resp 40 + swap ! resp 56 + 1 !
                    else
                        resp "Content-Length" http_resp_header __http_length
                        dup 0 < if drop bn else bn min end
                        resp 48 + swap ! resp 40 + ba !
                    end
                end
            end
            resp 0
        end
    end
end

# Appends the Host header's value: the host (an IPv6 one in brackets),
# then :port when the URL gives one.
[*, sb:ptr | url:ptr] -> [* | sb:ptr]
word _http_host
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

# The text of a request: headers are lines "Name: value\r\n" beside those it always has.
[*, method:str, url:ptr, headers:str | body:str] -> [* | own sb:ptr]
word _http_request_text
    let m:str url h:str b:str in
        256 h.len + b.len + strbuf_new
        m strbuf_append 32 strbuf_append_char
        url url_path dup 0 == if 2drop "/" end strbuf_append
        url url_query nip if 63 strbuf_append_char url url_query strbuf_append end
        " HTTP/1.1\r\nHost: " strbuf_append url _http_host
        "\r\nUser-Agent: l2\r\nAccept: */*\r\nConnection: close\r\n" strbuf_append h strbuf_append
        b.len 0 > or-if m "POST" streq end if "Content-Length: " strbuf_append b.len strbuf_append_uint "\r\n" strbuf_append end
        "\r\n" strbuf_append b strbuf_append
    end
end

# What a request gives whose host is at an address that http_only_to refused.
const E_HTTP_REACH -1141

global __http_reach:ptr(ptr -> bool)

# Asks the word about each address before a request is sent there (its socket address; 0: do
# not), the same one that is then connected to: what a name leads to cannot change in between.
# `&sockaddr_public? http_only_to` is for a server that calls addresses which others typed: it
# reaches no machine of its own network.  0: every address, as at the start.
[* | may:ptr(ptr -> bool)] -> [*]
word http_only_to __http_reach! end

[*, sa:ptr | may:ptr(ptr -> bool)] -> [* | bool]
word __reach_asked call end

# A connection to the URL's host; making it may take ms, and so may each receive and send.
[*, url:ptr | ms:int] -> [*, fd:Fd | err:Err]
word _http_dial
    SOCKADDR_SIZE halloc let url ms sa in
        defer sa hfree end
        url url_host url url_port sa dns_resolve_sa ?ret
        not if DNS_E_NAME fail-ret end
        __http_reach@ if sa __http_reach@ __reach_asked not if E_HTTP_REACH fail-ret end end
        sa sockaddr_family SOCK_STREAM sock_open ?ret let fd:Fd in
            # (without the limit, a refused option: it only waits longer)
            fd ms sock_set_timeout ignore
            fd sa sock_connect let err in
                # (EINPROGRESS: the time is up)
                err EINPROGRESS neg == if ETIMEDOUT neg as Err err! end
                err if fd close ignore err fail-ret end
            end
            fd 0
        end
    end
end

# What comes from the socket until the response to a request of that method is whole, or the
# connection ends; its time limit holds for each receive, signals or not.
[*, method:str | fd:Fd] -> [*, own a:ptr, n:int | err:Err]
word _http_receive
    4096 strbuf_new let m:str fd sb in
        begin
            sb strbuf_cap sb strbuf_len == if sb 16384 strbuf_reserve sb! end
            fd sb strbuf_data sb strbuf_len + sb strbuf_cap sb strbuf_len - sock_recv let n err in
                err n 0 == or if sb strbuf_detach err ret end
                sb 8 + n +!
                sb _http_pass_over
                m sb strbuf_str _http_whole 1 == if sb strbuf_detach 0 ret end
            end
        again
    end
end

# The response to a request of that method from all the bytes that came (freed) and how reading
# them ended.  One that is not whole is an error: what ended it, or -ECONNRESET.
[*, method:str, own a:ptr, n:int | err:Err] -> [*, own resp:ptr|0 | err:Err]
word _http_response
    let m:str ra rn err in
        rn 0 == if ra rn str_free err dup if fail-ret end drop -71 fail-ret end
        m ra rn _http_whole let whole in
            whole -1 == if err elif whole 1 == if 0 else err dup 0 == if drop ECONNRESET neg as Err end end err!
        end
        ra rn _http_parse_resp let resp wrong in
            wrong if wrong fail-ret end
            err if resp http_resp_free err fail-ret end
            resp 0
        end
    end
end

# Sends a request (the body, when there is one, with its Content-Length)
# to an http:// URL and reads the whole response: a new resp (free it with
# http_resp_free).  The errors: -EINVAL for a URL that is not one,
# -EPROTONOSUPPORT for one that is not http://, -EPROTO for a reply that is
# not HTTP, -ETIMEDOUT when no connection is made in time, -EAGAIN for a
# reply that stops coming, -ECONNRESET for one that ends
# too early, and dns.sl's DNS_E_ ones.  (web/client_tls.sl's https_ask takes
# https:// too, and headers.)
[*, method_addr:ptr, method_len:int, url_addr:ptr, url_len:int, body_addr:ptr | body_len:int] -> [*, own resp:ptr|0 | err:Err]
word http_fetch
    let m mn u un b bn in
        u un url_parse dup 0 == if -22 fail-ret end
        let url in
            defer url url_free end
            url url_scheme "http" streq_ci url url_host nip 0 > and not if -93 fail-ret end
            url HTTP_TIMEOUT_MS _http_dial ?ret let fd in
                defer fd close ignore end
                m mn url "" b bn _http_request_text let sb in
                    fd sb strbuf_str sock_send_all
                    sb strbuf_free
                    ?ret
                end
                m mn 2dup fd _http_receive _http_response
            end
        end
    end
end

# http_fetch with GET and no body.
[*, url_addr:ptr | url_len:int] -> [*, own resp:ptr|0 | err:Err]
word http_get
    "GET" 2swap 0 0 http_fetch
end
