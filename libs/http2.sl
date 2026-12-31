# http2 - HTTP/2 for http_server.sl (RFC 9113)
#
#   http_server_new let s:HttpServer in
#       s http2_serve                   # before its listeners
#       s "0.0.0.0" 443 "cert.pem" "key.pem" &answer https_listen
#
# Handlers stay as they are: each request is a task of its own with an exchange of
# its own, and many of one client go over one connection at a time.  Over TLS the
# client is told that it may (http_tls.sl); without TLS it is spoken to one that
# begins with it (a proxy, curl --http2-prior-knowledge).  Others get HTTP/1.1.
#
# A client may use up no more than with HTTP/1.1.  The fields of HttpServer count
# for each request; for a connection, beside that:
#
# - requests at once, and those it gives up faster than they are answered
# - what it sends that no handler has read: that much is all it may send
# - the bytes of a head, also of one in many frames or of headers named again and
#   again; frames that do nothing
# - what waits for it because it does not read
#
# Pushing is not done, and what a client says about priorities is not looked at: the
# answers under way take turns, a piece each.

import stdlib.sl
import linux.sl
import hma.sl
import math.sl
import enum.sl
import arena.sl
import str.sl
import strbuf.sl
import time.sl
import net.sl
import except.sl
import async.sl
import quot.sl
import taskgroup.sl
import http_head.sl
import http_server.sl
import hpack.sl
import short_circuit.sl

# Requests of one connection at once.
const HTTP2_AT_ONCE 100
# Bytes of a body, and of all bodies of a connection, that may wait for their handlers.
const __H2_STREAM_ROOM 262144
const __H2_CONN_ROOM 524288
# The largest frame taken and sent: what everyone has to take.
const __H2_FRAME 16384
const __H2_IN 32768
# So much of answers waits to be sent, and of all that is to be sent.
const __H2_OUT 65536
const __H2_OUT_MOST 524288
# Requests given up that are too many at once; each that is answered makes up for one.
const __H2_CALM 200
# Frames in a second that do nothing.
const __H2_IDLE_FRAMES 1000
# Frames a head may come in.
const __H2_HEAD_FRAMES 64
const __H2_WINDOW_MOST 2147483647
# Requests ended here of which more may still be on the way.
const __H2_ENDED 128

enum __H2Type data headers priority reset settings push ping goaway window continuation end

enum __H2Error
    none protocol internal flow settings_late closed size refused cancel compression connect calm
end

const __H2_LAST 1               # the flags: the last frame of a side of a request (and,
                                # of SETTINGS and PING, an answer to one)
const __H2_WHOLE 4              # the last frame of a head
const __H2_PADDED 8
const __H2_WEIGHED 32

struct Http2Stream
    field next Http2Stream*
    field conn Http2Conn*
    field http HttpConn*        # the request's record
    field id i64
    field status i64            # what its head was worth
    field window i64            # so much may be sent for it
    field room i64              # so much may still come
    field due i64               # read by the handler, and the client not told yet
    field input ptr             # a string buffer: the body, as far as it has come,
    field read i64              # and how much of it the handler has
    field length i64            # the body's, -1: not said
    field came i64              # of it, so far
    field ended bool            # no more comes
    field closed bool           # all was sent
    field gone bool             # nobody waits for the answer
    field reading bool          # the task waits for the body,
    field waiting bool          # or for its turn to send
    field turn i64              # when it last sent
end

struct Http2Conn
    field conn HttpConn*
    field streams Http2Stream*
    field count i64
    field last i64              # the newest request's number
    field input ptr             # what was read: from `at` to `have`
    field at i64
    field have i64
    field out ptr               # string buffers: what is to be sent,
    field going ptr             # what is being sent,
    field work ptr              # and for one word's use
    field writer ptr            # the task that sends
    field ending bool           # it ends when all is out
    field lost bool             # the client is gone
    field told bool             # it was told that this is the end
    field leaving i64           # 1: the server ends, soon; 2: no new requests
    field last_taken i64        # when leaving is 2: the last request that counts
    field coming HpackTable*
    field sending HpackTable*
    field window i64            # so much may be sent,
    field first_window i64      # for a new request too
    field room i64              # so much may still come
    field due i64
    field turn i64
    field head ptr              # a string buffer: a head that has not ended,
    field head_id i64           # its request (0: there is none)
    field head_flags i64
    field head_frames i64
    field calm i64
    field idle_frames i64       # in the second that began then
    field idle_from i64
    field ended i64 128         # the last requests ended here before they were over,
    field ended_n i64           # and how many
end

[*] -> [* | ms:int]
word __ms monotonic_ns 1000000 / end

# ---------------------------------------------------------------------------
#  Heads, as HTTP/2 and 3 have them
# ---------------------------------------------------------------------------

# What of a head goes before its headers.
struct __HttpFirst
    field method str
    field scheme str
    field path str
    field authority str
    field seen i64              # which of them came: 1, 2, 4, 8
    field cookie ptr            # a string buffer, 0 without one
end

# One that starts with a ':' ; 0 when there is none of that name, or it came before.
[*, f:__HttpFirst, name:str | value:str] -> [* | ok:bool]
word __http_first
    let f:__HttpFirst name:str value:str in
        0 let bit in
            name ":method" streq if 1 bit! value f.method!
            elif name ":scheme" streq if 2 bit! value f.scheme!
            elif name ":path" streq if 4 bit! value f.path!
            elif name ":authority" streq if 8 bit! value f.authority!
            else 0 ret end
            f.seen@ bit band if 0 ret end
            f.seen@ bit bor f.seen!
        end
        1
    end
end

# Whether it may be a header of HTTP/2 and 3: small letters, none of those that are about a
# connection of HTTP/1.1.
[*, name:str | value:str] -> [* | bool]
word __http_header?
    let name:str value:str in
        name http_token? value http_value? and not if 0 ret end
        name.len for i in name.ptr i + u8@ is_upper? if 0 ret end end
        value.len if
            value.ptr u8@ 33 < value.ptr value.len + 1 - u8@ 33 < or if 0 ret end
        end
        name "te" streq if value "trailers" streq ret end
        name "connection" streq name "transfer-encoding" streq or name "upgrade" streq or
        name "keep-alive" streq or name "proxy-connection" streq or not
    end
end

# What _http_fields_read says beside a status.
const _HTTP_NO_REQUEST -1       # the headers are none of a request
const _HTTP_NOT_PACKED -2       # they could not be unpacked

# Begins a head, once what goes before its headers is there: the status.
[*, h:HttpHead | f:__HttpFirst] -> [* | status:int]
word __http_fields_begin
    let h:HttpHead f:__HttpFirst in
        f.seen@ 7 band 7 != f.path@ nip 0 == or if _HTTP_NO_REQUEST ret end
        h f.method@ f.path@ http_head_start dup 200 != if ret end drop
        f.path@ "/" starts_with? f.path@ "*" streq or not if 400 ret end
        f.seen@ 8 band if h "host" f.authority@ http_head_add else 200 end
    end
end

# Reads a request's headers into the exchange's head: 200, the status to refuse it with, or
# one of the two above.  The reader has its table, text and `most`; `next` is hpack_next
# or qpack_next.  ended: no body comes.  length: what the head says of it, -1: nothing.
[*, x:HttpExchange, r:HpackReader, next:ptr(HpackReader -> bool) | ended:bool] -> [*, length:int | status:int]
word _http_fields_read
    __HttpFirst.size alloc as __HttpFirst let x:HttpExchange r:HpackReader next ended f:__HttpFirst in
        defer f.cookie@ if f.cookie@ strbuf_free end f __HttpFirst.size free end
        f __HttpFirst.size memzero
        x.memory@ r.memory!
        x.head@ 0 200 let head:HttpHead begun status in
            # (to its end, whatever it is: the table has to be kept)
            while r next call do
                status _HTTP_NO_REQUEST == r.much@ or if continue end
                r.name@ r.value@ let name:str value:str in
                    name ":" starts_with? if
                        begun value http_value? not or if _HTTP_NO_REQUEST status!
                        elif f name value __http_first not if _HTTP_NO_REQUEST status! end
                        continue
                    end
                    begun not if
                        1 begun!
                        head f __http_fields_begin status!
                        status _HTTP_NO_REQUEST == if continue end
                    end
                    name value __http_header? not if _HTTP_NO_REQUEST status! continue end
                    name "host" streq f.seen@ 8 band and if
                        value f.authority@ streq_ci not if _HTTP_NO_REQUEST status! end
                    elif name "cookie" streq if
                        f.cookie@ if f.cookie@ "; " strbuf_append else 256 strbuf_new end value strbuf_append f.cookie!
                    elif status 200 == if
                        head name value http_head_add status!
                    end
                end
            end
            r.wrong@ if -1 _HTTP_NOT_PACKED ret end
            r.much@ if -1 431 ret end
            begun not status 200 == and if head f __http_fields_begin status! end
            f.cookie@ status 200 == and if head "cookie" x.memory@ f.cookie@ strbuf_str arena_strdup http_head_add status! end
            status 200 == if head http_head_ready status! end
            status 200 != if -1 status ret end
            head "content-length" http_head_field nip nip if head.length@ else -1 end let length in
                ended length 0 > and if -1 _HTTP_NO_REQUEST ret end
                # (a body whose length is not said is read to its end)
                ended not length 0 < and head.chunked!
                1 head.keep!
                length 200
            end
        end
    end
end

[* | name:str] -> [* | how:HpackKeep]
word __http_keep
    let name:str in
        name "set-cookie" streq if HpackKeep.secret ret end
        name "content-length" streq name "etag" streq or name "last-modified" streq or
        name "location" streq or name "content-range" streq or if HpackKeep.once else HpackKeep.keep end
    end
end

# Gives each header of an answer's head, which is as HTTP/1.1 has it, to the word, the
# status first; those that are about a connection of HTTP/1.1 are left out.
[*, x:HttpExchange, head:str, data:ptr | put:ptr(ptr ptr int ptr int HpackKeep -> )] -> [*]
word _http_answer_fields
    let x:HttpExchange head:str data put in
        data ":status" head.ptr 9 + 3 HpackKeep.keep put call
        head '\n' cut_char head! 2drop
        begin
            head '\n' cut_char head! 1 - let line:str in
                line.len 0 <= if break end
                line ':' cut_char let name:str value:str in
                    name "connection" streq_ci name "transfer-encoding" streq_ci or name "keep-alive" streq_ci or not if
                        x.memory@ name arena_strdup to_lower! name!
                        data name value trim name __http_keep put call
                    end
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Sending frames
# ---------------------------------------------------------------------------

# The writer goes on, if it waits.
[* | h:Http2Conn] -> [*]
word __h2_send_on Http2Conn.writer@ dup if task_wake else drop end end

# A frame's first nine bytes, at the end of what is to be sent.
[*, h:Http2Conn, type:int, flags:int, id:int | n:int] -> [*]
word __h2_frame
    let h:Http2Conn type flags id n in
        h.out@ 9 strbuf_reserve let sb in
            sb h.out!
            sb strbuf_data sb strbuf_len + let p in
                p n 8 shr be16! p 2 + n u8!
                p 3 + type u8! p 4 + flags u8! p 5 + id be32!
            end
            sb 8 + 9 +!
        end
        h __h2_send_on
    end
end

# A number of 4 bytes behind it.
[*, h:Http2Conn | v:int] -> [*]
word __h2_put4
    let h:Http2Conn v in
        h.out@ 4 strbuf_reserve let sb in
            sb h.out!
            sb strbuf_data sb strbuf_len + v be32!
            sb 8 + 4 +!
        end
    end
end

# One of the settings.
[*, h:Http2Conn, what:int | value:int] -> [*]
word __h2_setting
    let h:Http2Conn what value in
        h.out@ what 8 shr strbuf_append_char what 255 band strbuf_append_char h.out!
        h value __h2_put4
    end
end

# Says that this is the end, and why; 0.
[*, h:Http2Conn | why:__H2Error] -> [* | go_on:bool]
word __h2_fail
    let h:Http2Conn why in
        h.told@ not if
            1 h.told!
            h __H2Type.goaway as int 0 0 8 __h2_frame
            h h.last@ __h2_put4
            h why as int __h2_put4
        end
        0
    end
end

# Ends a request early, for the client.
[*, h:Http2Conn, id:int | why:__H2Error] -> [*]
word __h2_reset
    let h:Http2Conn id why in
        h __H2Type.reset as int 0 id 4 __h2_frame
        h why as int __h2_put4
        h.ended_n@ __H2_ENDED 1 - band id h.ended![]
        h.ended_n@ 1 + h.ended_n!
    end
end

# Whether it was ended here lately: what still comes for it is no mistake.
[*, h:Http2Conn | id:int] -> [* | bool]
word __h2_ended?
    let h:Http2Conn id in
        __H2_ENDED for i in i h.ended@[] id == if 1 ret end end
        0
    end
end

# The client may send so much more: said in larger steps.
[*, h:Http2Conn, s:Http2Stream|0 | n:int] -> [*]
word __h2_credit
    let h:Http2Conn s:Http2Stream n in
        h.due@ n + h.due!
        h.due@ __H2_CONN_ROOM 4 / >= if
            h __H2Type.window as int 0 0 4 __h2_frame  h h.due@ __h2_put4
            h.room@ h.due@ + h.room!  0 h.due!
        end
        s and-if s.ended@ s.gone@ or not end if
            s.due@ n + s.due!
            s.due@ __H2_STREAM_ROOM 4 / >= if
                h __H2Type.window as int 0 s.id@ 4 __h2_frame  h s.due@ __h2_put4
                s.room@ s.due@ + s.room!  0 s.due!
            end
        end
    end
end

# The task that sends, as long as the connection lasts.
[* | h:Http2Conn] -> [*]
word __h2_writer
    let h:Http2Conn in
        current_task h.writer!
        begin
            while h.out@ strbuf_len 0 == do
                h.ending@ if ret end
                task_park
            end
            h.out@ h.going@ h.out! h.going!
            h __h2_wake
            h.going@ strbuf_str let text:str in
                while text.len 0 > do
                    text.len 16384 min let n in
                        h.conn@ text.ptr n _http_conn_write not if
                            1 h.lost!
                            # (the reader finds out)
                            h.conn@ HttpConn.socket@ SHUT_RDWR sock_shutdown ignore
                            ret
                        end
                        n text.ptr+!  n neg text.len+!
                    end
                end
            end
            h.going@ strbuf_reset drop
        again
    end
end

# ---------------------------------------------------------------------------
#  Turns
# ---------------------------------------------------------------------------

# Whether there is room for a piece of an answer.
[* | h:Http2Conn] -> [* | bool]
word __h2_room? let h:Http2Conn in h.window@ 0 > h.out@ strbuf_len __H2_OUT < and end end

# The request that waits longest to send and may; 0 without one.
[* | h:Http2Conn] -> [* | s:Http2Stream|0]
word __h2_next
    0 as Http2Stream swap Http2Conn.streams@ let best:Http2Stream s:Http2Stream in
        while s do
            s.waiting@ s.window@ 0 > and and-if best 0 == or-if s.turn@ best.turn@ < end end if s best! end
            s.next@ s!
        end
        best
    end
end

# Lets the next one send, if there is room.
[* | h:Http2Conn] -> [*]
word __h2_wake
    let h:Http2Conn in
        h __h2_room? if h __h2_next let s:Http2Stream in s if s.http@ HttpConn.task@ task_wake end end end
    end
end

# Waits until the request may send a piece: 0 when nobody waits for it any more.
[* | s:Http2Stream] -> [* | ok:bool]
word __h2_turn
    let s:Http2Stream in
        s.conn@ let h:Http2Conn in
            begin
                s.gone@ h.lost@ or if 0 ret end
                s.window@ 0 > h __h2_room? and if
                    h __h2_next let o:Http2Stream in o 0 == or-if o.turn@ s.turn@ >= end if 1 ret end end
                end
                1 s.waiting!
                task_park
                0 s.waiting!
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Answers
# ---------------------------------------------------------------------------

# Packs one header into the buffer `work` of the connection.
[*, h:Http2Conn, name:str, value:str | how:HpackKeep] -> [*]
word __h2_pack
    let h:Http2Conn name:str value:str how:HpackKeep in
        h.sending@ h.work@ name value how hpack_put h.work!
    end
end

# Sends what was packed as the request's head.
[*, h:Http2Conn, id:int | last:bool] -> [*]
word __h2_put_head
    let h:Http2Conn id last in
        h.work@ strbuf_str __H2Type.headers as int let text:str type in
            begin
                text.len __H2_FRAME min let n in
                    h type last if __H2_LAST else 0 end n text.len == if __H2_WHOLE bor end id n __h2_frame
                    h.out@ text.ptr n strbuf_append h.out!
                    n text.ptr+!  n neg text.len+!
                end
                0 last! __H2Type.continuation as int type!
                text.len 0 == if break end
            again
        end
        h.work@ strbuf_reset drop
    end
end

# HttpCarrier's words for a request.
[*, x:HttpExchange, head:ptr, text:str | last:bool] -> [* | ok:bool]
word __h2_send
    let x:HttpExchange head text:str last in
        x.conn@ let c:HttpConn in
            c.carried@ as Http2Stream let s:Http2Stream in
                s.conn@ let h:Http2Conn in
                    s.gone@ h.lost@ or if 0 ret end
                    head if
                        x head strbuf_str h &__h2_pack _http_answer_fields
                        text.len 0 == last and let all in
                            h s.id@ all __h2_put_head
                            all if 1 s.closed! 1 ret end
                        end
                    end
                    while text.len 0 > do
                        s __h2_turn not if 0 ret end
                        text.len __H2_FRAME min s.window@ min h.window@ min let n in
                            last n text.len == and s.closed!
                            h __H2Type.data as int s.closed@ if __H2_LAST else 0 end s.id@ n __h2_frame
                            h.out@ text.ptr n strbuf_append h.out!
                            n text.ptr+!  n neg text.len+!
                            s.window@ n - s.window!  h.window@ n - h.window!
                        end
                        h.turn@ 1 + dup h.turn! s.turn!
                        h __h2_wake
                        c http_server HttpServer.move_ms@ _http_allow
                    end
                    last s.closed@ not and if
                        h __H2Type.data as int __H2_LAST s.id@ 0 __h2_frame
                        1 s.closed!
                    end
                    1
                end
            end
        end
    end
end

[*, x:HttpExchange, buf:ptr | n:int] -> [* | n:int]
word __h2_read
    let x:HttpExchange buf n in
        x.conn@ let c:HttpConn in
            c.carried@ as Http2Stream let s:Http2Stream in
                s.conn@ let h:Http2Conn in
                    x.asked@ not if
                        1 x.asked!
                        s.came@ 0 == s.ended@ not and x.answer@ HttpAnswer.waiting == and if
                            h ":status" "100" HpackKeep.keep __h2_pack  h s.id@ 0 __h2_put_head
                        end
                    end
                    begin
                        s.input@ strbuf_len s.read@ - let left in
                            left 0 > if
                                left n min n!
                                buf s.input@ strbuf_data s.read@ + n memcpy 2drop
                                s.read@ n + s.read!
                                s.read@ s.input@ strbuf_len == if s.input@ strbuf_reset drop 0 s.read! end
                                h s n __h2_credit
                                n ret
                            end
                        end
                        s.ended@ if 0 x.left! 0 ret end
                        1 s.reading!
                        task_park
                        0 s.reading!
                    again
                end
            end
        end
    end
end

# Nobody waits for the request's answer any more: its task ends.
[* | s:Http2Stream] -> [*]
word __h2_drop
    let s:Http2Stream in
        s.gone@ if ret end
        1 s.gone!
        # (a task that has not begun looks at `gone`)
        s.http@ HttpConn.task@ if s.http@ HttpConn.task@ cancel_task end
    end
end

[* | c:HttpConn] -> [*]
word __h2_cut
    HttpConn.carried@ as Http2Stream let s:Http2Stream in
        s.gone@ if ret end
        s.conn@ s.id@ __H2Error.cancel __h2_reset
        s __h2_drop
    end
end

# ---------------------------------------------------------------------------
#  How long a connection may take
# ---------------------------------------------------------------------------

# Sets when the connection's time is up, after a request or a head has begun or ended.
[* | h:Http2Conn] -> [*]
word __h2_time
    http_server let h:Http2Conn server:HttpServer in
        h.conn@ let c:HttpConn in
            c.phase@ HttpPhase.closing == if ret end
            h.count@ if HttpPhase.answering else HttpPhase.idle end c.phase!
            h.leaving@ 1 == if ret end
            h.leaving@ 2 == h.count@ 0 == and if c.socket@ SHUT_RD sock_shutdown ignore ret end
            h.head_id@ if c server.head_ms@ _http_allow ret end
            # (the requests have times of their own)
            c h.count@ if 86400000 else server.idle_ms@ end _http_allow
        end
    end
end

# A connection's time is up.
[* | c:HttpConn] -> [*]
word __h2_late
    let c:HttpConn in
        c.carried@ as Http2Conn let h:Http2Conn in
            c.phase@ HttpPhase.closing == if c _http_cut ret end
            h.leaving@ 1 == if
                2 h.leaving!
                h.last@ h.last_taken!
                h __H2Error.none __h2_fail drop
                h __h2_time
                h.count@ if c 86400000 _http_allow ret end
            else
                h __H2Error.none __h2_fail drop
            end
            HttpPhase.closing c.phase!
            c.socket@ SHUT_RD sock_shutdown ignore
            c 1000 _http_allow
        end
    end
end

# The server is to end: the client is told, and what it asks in the next second is
# still answered.
[* | c:HttpConn] -> [*]
word __h2_stop
    let c:HttpConn in
        c.carried@ as Http2Conn let h:Http2Conn in
            h.leaving@ h.told@ or if ret end
            1 h.leaving!
            h __H2Type.goaway as int 0 0 8 __h2_frame
            h __H2_WINDOW_MOST __h2_put4  h 0 __h2_put4
            c 1000 _http_allow
        end
    end
end

# ---------------------------------------------------------------------------
#  Requests
# ---------------------------------------------------------------------------

global __h2_request_words
global __h2_conn_words

[* | which:ptr] -> [* | w:HttpCarrier]
word __h2_words
    let which in
        which @ 0 == if HttpCarrier.size halloc dup HttpCarrier.size memzero which swap ! end
        which @ as HttpCarrier
    end
end

# The record of a request.
[*, h:Http2Conn | id:int] -> [* | s:Http2Stream]
word __h2_stream_new
    Http2Stream.size halloc as Http2Stream let h:Http2Conn id s:Http2Stream in
        s Http2Stream.size memzero
        h s.conn!  id s.id!
        h.first_window@ s.window!
        __H2_STREAM_ROOM s.room!
        256 strbuf_new s.input!
        -1 s.length!
        h.conn@ __h2_request_words __h2_words _http_request_new s.http!
        s.http@ s HttpConn.carried!
        h.streams@ s.next!  s h.streams!
        h.count@ 1 + h.count!
        s
    end
end

# A request is over: what is left of it goes.
[* | s:Http2Stream] -> [*]
word __h2_over
    let s:Http2Stream in
        s.conn@ let h:Http2Conn in
            s.gone@ not if
                # (an answer that was cut off; or one that did not need all of the body)
                s.closed@ not if h s.id@ __H2Error.internal __h2_reset
                elif s.ended@ not if h s.id@ __H2Error.none __h2_reset end
                h.calm@ 1 + __H2_CALM min h.calm!
            end
            1 s.gone!
            s.input@ strbuf_len s.read@ - let n in n if h 0 as Http2Stream n __h2_credit end end
            h.streams.addr while dup @ s != do @ Http2Stream.next.addr end s.next@ !
            h.count@ 1 - h.count!
            s.input@ strbuf_free
            s.http@ _http_conn_free
            s hfree
            h __h2_time
            h __h2_wake
        end
    end
end

# The task of a request.
[* | s:Http2Stream] -> [*]
word __h2_answer
    let s:Http2Stream in
        defer s __h2_over end
        s.http@ current_task HttpConn.task!
        s.gone@ if ret end
        s.http@ s.status@ _http_exchange drop
    end
end

[*, h:Http2Conn | id:int] -> [* | s:Http2Stream|0]
word __h2_find
    let h:Http2Conn id in
        h.streams@ let s:Http2Stream in
            while s do s.id@ id == if s ret end s.next@ s! end
        end
        0 as Http2Stream
    end
end

# The client made a mistake with this request, or gave it up: 0 when that was once too often.
[* | h:Http2Conn] -> [* | go_on:bool]
word __h2_given_up
    let h:Http2Conn in
        h.calm@ 1 - h.calm!
        h.calm@ 0 < if h __H2Error.calm __h2_fail else 1 end
    end
end

# Ends the request because of a mistake.
[*, h:Http2Conn, s:Http2Stream | why:__H2Error] -> [* | go_on:bool]
word __h2_refuse
    let h:Http2Conn s:Http2Stream why in
        s.gone@ not if h s.id@ why __h2_reset end
        s __h2_drop
        h __h2_given_up
    end
end

# A frame that does nothing came.
[* | h:Http2Conn] -> [* | go_on:bool]
word __h2_idle_frame
    __ms let h:Http2Conn now in
        now h.idle_from@ - 1000 > if now h.idle_from! 0 h.idle_frames! end
        h.idle_frames@ 1 + h.idle_frames!
        h.idle_frames@ __H2_IDLE_FRAMES > if h __H2Error.calm __h2_fail else 1 end
    end
end

# ---------------------------------------------------------------------------
#  A request's head
# ---------------------------------------------------------------------------

# A head is complete: a new request, what comes after a body, or one for a request
# that is over (it has to be unpacked all the same).
[*, h:Http2Conn, text:str, id:int | flags:int] -> [* | go_on:bool]
word __h2_head
    let h:Http2Conn text:str id flags in
        h id __h2_find id h.last@ > let s:Http2Stream fresh in
            fresh if id h.last! end
            fresh and-if h.count@ HTTP2_AT_ONCE < h.leaving@ 2 != and end not if
                # (`most` is 0: nothing of it is kept)
                HpackReader.size alloc as HpackReader let r:HpackReader in
                    r HpackReader.size memzero
                    h.coming@ r.table!  text r.text!
                    while r hpack_next do end
                    r.wrong@ r HpackReader.size free
                end
                if h __H2Error.compression __h2_fail ret end
                fresh if h id __H2Error.refused __h2_reset h __h2_given_up ret end
                s if
                    # (the end of its body)
                    1 s.ended!
                    s.length@ 0 >= s.came@ s.length@ != and if h s __H2Error.protocol __h2_refuse ret end
                    s.reading@ if s.http@ HttpConn.task@ task_wake end
                end
                1 ret
            end
            h id __h2_stream_new s!
            flags __H2_LAST band 0 != s.ended!
            HpackReader.size alloc as HpackReader let r:HpackReader in
                r HpackReader.size memzero
                h.coming@ r.table!  text r.text!  http_server HttpServer.head_most@ r.most!
                s.http@ HttpConn.exchange@ r &hpack_next s.ended@ _http_fields_read s.status! s.length!
                r HpackReader.size free
            end
            s.status@ 0 < if
                s.status@ let why in
                    why _HTTP_NO_REQUEST == if h id __H2Error.protocol __h2_reset end
                    1 s.gone!
                    s __h2_over
                    why _HTTP_NO_REQUEST == if h __h2_given_up else h __H2Error.compression __h2_fail end
                    ret
                end
            end
            h __h2_time
            q( s | s __h2_answer ) task_start
            1
        end
    end
end

# ---------------------------------------------------------------------------
#  Frames
# ---------------------------------------------------------------------------

# Takes the padding, and what HEADERS says about priority, off a frame's text: 0
# when they do not fit in it.
[*, text:str | flags:int] -> [*, text:str | ok:bool]
word __h2_unpadded
    let text:str flags in
        flags __H2_PADDED band if
            text.len 1 < if text 0 ret end
            text.ptr u8@ let pad in
                1 text.ptr+! -1 text.len+!
                pad text.len > if text 0 ret end
                pad neg text.len+!
            end
        end
        text 1
    end
end

[*, h:Http2Conn, flags:int, id:int | text:str] -> [* | go_on:bool]
word __h2_on_headers
    let h:Http2Conn flags id text:str in
        id 1 band 0 == if h __H2Error.protocol __h2_fail ret end
        text flags __h2_unpadded not if 2drop h __H2Error.protocol __h2_fail ret end text!
        0 let own in
            flags __H2_WEIGHED band if
                text.len 5 < if h __H2Error.protocol __h2_fail ret end
                text.ptr be32@ __H2_WINDOW_MOST band id == own!
                5 text.ptr+! -5 text.len+!
            end
            h id __h2_find let s:Http2Stream in
                s if
                    s.ended@ if h __H2Error.closed __h2_fail ret end
                    flags __H2_LAST band 0 == if h __H2Error.protocol __h2_fail ret end
                elif id h.last@ <= if
                    h id __h2_ended? not if h __H2Error.closed __h2_fail ret end
                end
            end
            # (a request that waits for itself)
            own if h __H2Error.protocol __h2_fail ret end
        end
        flags __H2_WHOLE band if h text id flags __h2_head ret end
        id h.head_id!  flags h.head_flags!  1 h.head_frames!
        h.head@ strbuf_reset text strbuf_append h.head!
        h __h2_time
        1
    end
end

[*, h:Http2Conn, flags:int, id:int | text:str] -> [* | go_on:bool]
word __h2_on_continuation
    let h:Http2Conn flags id text:str in
        id h.head_id@ != id 0 == or if h __H2Error.protocol __h2_fail ret end
        h.head_frames@ 1 + h.head_frames!
        h.head@ text strbuf_append h.head!
        h.head_frames@ __H2_HEAD_FRAMES > h.head@ strbuf_len http_server HttpServer.head_most@ > or if
            h __H2Error.calm __h2_fail ret
        end
        flags __H2_WHOLE band 0 == if 1 ret end
        0 h.head_id!
        h h.head@ strbuf_str id h.head_flags@ __h2_head
        h __h2_time
    end
end

[*, h:Http2Conn, flags:int, id:int | text:str] -> [* | go_on:bool]
word __h2_on_data
    let h:Http2Conn flags id text:str in
        text.len let whole in
            id 0 == if h __H2Error.protocol __h2_fail ret end
            whole h.room@ > if h __H2Error.flow __h2_fail ret end
            h.room@ whole - h.room!
            text flags __h2_unpadded not if 2drop h __H2Error.protocol __h2_fail ret end text!
            h id __h2_find let s:Http2Stream in
                s 0 == if
                    h whole 0 as Http2Stream swap __h2_credit
                    id h.last@ > if h __H2Error.protocol __h2_fail ret end
                    h id __h2_ended? if h __h2_idle_frame else h __H2Error.closed __h2_fail end ret
                end
                s.ended@ if h __H2Error.closed __h2_fail ret end
                whole s.room@ > if h __H2Error.flow __h2_fail ret end
                s.room@ whole - s.room!
                s.gone@ if h s whole __h2_credit 1 ret end
                whole text.len != if h s whole text.len - __h2_credit end
                s.came@ text.len + s.came!
                s.input@ text strbuf_append s.input!
                flags __H2_LAST band if 1 s.ended! end
                s.length@ 0 >= and-if
                    s.came@ s.length@ > s.ended@ s.came@ s.length@ != and or
                end if h s __H2Error.protocol __h2_refuse ret end
                s.reading@ if
                    s.http@ http_server HttpServer.move_ms@ _http_allow
                    s.http@ HttpConn.task@ task_wake
                end
                text.len 0 == s.ended@ not and if h __h2_idle_frame ret end
            end
            1
        end
    end
end

# What the client wants, 6 bytes each.
[*, h:Http2Conn, flags:int, id:int | text:str] -> [* | go_on:bool]
word __h2_on_settings
    let h:Http2Conn flags id text:str in
        id if h __H2Error.protocol __h2_fail ret end
        flags __H2_LAST band if text.len if h __H2Error.size __h2_fail else 1 end ret end
        text.len 6 % if h __H2Error.size __h2_fail ret end
        while text.len 0 > do
            text.ptr be16@ text.ptr 2 + be32@ let what value in
                what match
                    [1] => h.sending@ value hpack_limit
                    [2] => value 1 > if h __H2Error.protocol __h2_fail ret end
                    [4] =>
                        value __H2_WINDOW_MOST > if h __H2Error.flow __h2_fail ret end
                        value h.first_window@ - h.streams@ let more s:Http2Stream in
                            while s do
                                s.window@ more + s.window!
                                s.window@ __H2_WINDOW_MOST > if h __H2Error.flow __h2_fail ret end
                                s.next@ s!
                            end
                        end
                        value h.first_window!
                    [5] => value 16384 < value 16777215 > or if h __H2Error.protocol __h2_fail ret end
                    [_] =>
                end
            end
            6 text.ptr+! -6 text.len+!
        end
        h __H2Type.settings as int __H2_LAST 0 0 __h2_frame
        h __h2_wake
        h __h2_idle_frame
    end
end

[*, h:Http2Conn, id:int | text:str] -> [* | go_on:bool]
word __h2_on_window
    let h:Http2Conn id text:str in
        text.len 4 != if h __H2Error.size __h2_fail ret end
        text.ptr be32@ __H2_WINDOW_MOST band let more in
            id 0 == if
                more 0 == if h __H2Error.protocol __h2_fail ret end
                h.window@ more + h.window!
                h.window@ __H2_WINDOW_MOST > if h __H2Error.flow __h2_fail ret end
            else
                id h.last@ > if h __H2Error.protocol __h2_fail ret end
                h id __h2_find let s:Http2Stream in
                    s 0 == if h __h2_idle_frame ret end
                    more 0 == if h s __H2Error.protocol __h2_refuse ret end
                    s.window@ more + s.window!
                    s.window@ __H2_WINDOW_MOST > if h s __H2Error.flow __h2_refuse ret end
                end
            end
        end
        h __h2_wake
        1
    end
end

# One frame: 0 when it was the last one.
[*, h:Http2Conn, type:int, flags:int, id:int | text:str] -> [* | go_on:bool]
word __h2_on_frame
    let h:Http2Conn type flags id text:str in
        h.head_id@ type __H2Type.continuation as int != and if h __H2Error.protocol __h2_fail ret end
        type match
            [0] => h flags id text __h2_on_data
            [1] => h flags id text __h2_on_headers
            [2] =>
                id 0 == if h __H2Error.protocol __h2_fail ret end
                text.len 5 != if h __H2Error.size __h2_fail ret end
                text.ptr be32@ __H2_WINDOW_MOST band id == if h __H2Error.protocol __h2_fail ret end
                h __h2_idle_frame
            [3] =>
                id 0 == id h.last@ > or if h __H2Error.protocol __h2_fail ret end
                text.len 4 != if h __H2Error.size __h2_fail ret end
                h id __h2_find let s:Http2Stream in
                    s 0 == if h __h2_idle_frame ret end
                    s.gone@ if 1 ret end
                    s __h2_drop
                end
                h __h2_given_up
            [4] => h flags id text __h2_on_settings
            [5] => h __H2Error.protocol __h2_fail
            [6] =>
                id if h __H2Error.protocol __h2_fail ret end
                text.len 8 != if h __H2Error.size __h2_fail ret end
                flags __H2_LAST band 0 == if
                    h __H2Type.ping as int __H2_LAST 0 8 __h2_frame
                    h.out@ text strbuf_append h.out!
                end
                h __h2_idle_frame
            [7] =>
                # (it goes; what it asked for before is still answered)
                id if h __H2Error.protocol __h2_fail ret end
                text.len 8 < if h __H2Error.size __h2_fail else h __h2_idle_frame end
            [8] => h id text __h2_on_window
            [9] => h flags id text __h2_on_continuation
            [_] => h __h2_idle_frame
        end
    end
end

# Reads until n bytes are there: 0 when no more come.
[*, h:Http2Conn | n:int] -> [* | ok:bool]
word __h2_need
    let h:Http2Conn n in
        begin
            h.have@ h.at@ - n >= if 1 ret end
            h.at@ if
                h.input@ h.input@ h.at@ + h.have@ h.at@ - memmove
                h.have@ h.at@ - h.have!  0 h.at!
            end
            h.conn@ h.input@ h.have@ + __H2_IN h.have@ - _http_conn_read
            dup 0 <= if drop 0 ret end
            h.have@ + h.have!
            # (a client that never stops sending is not the only one)
            yield
        again
    end
end

# The frames, until the client is gone or made a mistake.
[* | h:Http2Conn] -> [*]
word __h2_frames
    1 let h:Http2Conn first in
        begin
            h 9 __h2_need not if ret end
            h.input@ h.at@ + let p in
                p be32@ 8 shr p 3 + u8@ p 4 + u8@ p 5 + be32@ __H2_WINDOW_MOST band let n type flags id in
                    n __H2_FRAME > if h __H2Error.size __h2_fail drop ret end
                    first type __H2Type.settings as int != flags __H2_LAST band or and if h __H2Error.protocol __h2_fail drop ret end
                    0 first!
                    h 9 n + __h2_need not if ret end
                    h type flags id h.input@ h.at@ + 9 + n h.at@ 9 + n + h.at! __h2_on_frame not if ret end
                    h.lost@ h.out@ strbuf_len __H2_OUT_MOST > or if ret end
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  A connection
# ---------------------------------------------------------------------------

[* | c:HttpConn] -> [* | h:Http2Conn]
word __h2_new
    Http2Conn.size halloc as Http2Conn let c:HttpConn h:Http2Conn in
        h Http2Conn.size memzero
        c h.conn!
        __H2_IN halloc h.input!
        4096 strbuf_new h.out!  4096 strbuf_new h.going!
        512 strbuf_new h.work!  512 strbuf_new h.head!
        HPACK_TABLE_MOST hpack_new h.coming!  HPACK_TABLE_MOST hpack_new h.sending!
        65535 h.window!  65535 h.first_window!
        __H2_CONN_ROOM h.room!
        __H2_CALM h.calm!
        # (what was read behind the first line)
        c.have@ c.start@ - h.have!
        h.input@ c.room@ c.start@ + h.have@ memcpy 2drop
        h
    end
end

[* | h:Http2Conn] -> [*]
word __h2_free
    let h:Http2Conn in
        h.input@ hfree
        h.out@ strbuf_free h.going@ strbuf_free h.work@ strbuf_free h.head@ strbuf_free
        h.coming@ hpack_free h.sending@ hpack_free
        h hfree
    end
end

# Serves the connection, whose client has sent the first line of HTTP/2.
[* | c:HttpConn] -> [*]
word __http2
    dup __h2_new let c:HttpConn h:Http2Conn in
        defer 0 as HttpCarrier c.carrier! h __h2_free end
        h c.carried!
        __h2_conn_words __h2_words c.carrier!
        task-group
            q( h | h __h2_writer ) task_start
            h __H2Type.settings as int 0 0 24 __h2_frame
            # (no more than so many at once, a request's window, how large a head may be, and
            # that priorities are not looked at)
            h 3 HTTP2_AT_ONCE __h2_setting
            h 4 __H2_STREAM_ROOM __h2_setting
            h 6 http_server HttpServer.head_most@ __h2_setting
            h 9 1 __h2_setting
            h __H2Type.window as int 0 0 4 __h2_frame  h __H2_CONN_ROOM 65535 - __h2_put4
            http_server HttpServer.stopping@ if c __h2_stop end
            h __h2_time
            h 6 __h2_need if
                h.input@ 6 "SM\r\n\r\n" streq if 6 h.at! h __h2_frames else h __H2Error.protocol __h2_fail drop end
            end
            # (the requests' tasks end, and the writer when all is out)
            HttpPhase.closing c.phase!
            h.streams@ let s:Http2Stream in while s do s __h2_drop s.next@ s! end end
            1 h.ending!
            h __h2_send_on
            c 1000 _http_allow
        end
        h.lost@ not if c _http_drain end
    end
end

# Takes clients that speak HTTP/2, too.
[* | s:HttpServer] -> [*]
word http2_serve
    __h2_request_words __h2_words let w:HttpCarrier in
        &__h2_send w.send!  &__h2_read w.read!  &__h2_cut w.cut!
    end
    __h2_conn_words __h2_words let w:HttpCarrier in
        &__h2_late w.late!  &__h2_stop w.stop!
    end
    &__http2 HttpServer.http2!
end
