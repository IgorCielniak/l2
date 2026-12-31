# web/websocket - messages both ways between a page and web/server.sl (RFC 6455)
#
#   import websocket.sl
#
#   [* | w:WebSocket] -> [*]
#   word echo
#       let w:WebSocket in
#           begin
#               w ws_next let text:str what in
#                   what WsEvent.text == if w text ws_send
#                   elif what WsEvent.closed == if break end
#               end
#           again
#       end
#   end
#
#   ... in a handler:   x &echo ws_serve
#
# and in the page:      let s = new WebSocket("wss://example.org/echo")
#
# The word runs in the task of its connection and has it for as long as it likes; when it
# returns, the other side is told that this was all.  ws_send may be called from any task
# of the process: what another task sends goes out when this one waits in ws_next (or
# sends something itself).  A page of another site is refused; programs, which do not say
# where they come from, are not.
#
# When nothing is heard for a while the other side is asked whether it is there still, so
# a connection that is gone without a word is noticed, and one that is only quiet stays.
#
# It is for HTTP/1.1, which is what browsers use for it, whatever else they speak with the
# server.
#
# Messages of pack_from bytes and more are sent compressed when the browser can read that
# (permessage-deflate, RFC 7692), and compressed ones are read.  Each is for itself, so a
# connection keeps no memory for that.
#
# Tested with all 517 cases of Autobahn's fuzzingclient (2026-12-31), also with
# --check-memory: 514 pass strictly, 3 only inform.

import ../stdlib.sl
import server.sl
import ../str.sl
import ../strbuf.sl
import ../lang/enum.sl
import ../errno.sl
import ../except.sl
import ../encoding.sl
import ../hash.sl
import ../net.sl
import ../compress.sl
import ../lang/quot.sl
import ../lang/short_circuit.sl

# What ws_next has for its caller.
enum WsEvent
    closed      # it is over; code and reason say why
    text        # a message
    binary
    woken       # ws_wake was called
    quiet       # nothing came for quiet_ms
end

struct WebSocket
    field exchange HttpExchange*    # the request it began with
    field most i64                  # bytes of a message; the server's body_most until changed
    field quiet_ms i64              # ws_next returns when nothing came for so long; 0: it waits on
    field ask_ms i64                # the other side is asked when it was quiet for that long (30 s)
    field behind_most i64           # bytes that may wait to be sent by this task (4 MiB): one
                                    # that takes them too slowly is disconnected
    field pack_from i64             # a message of so many bytes is sent compressed (200); WS_NEVER: none
    field code i64                  # why it was closed: 1000 and up, 1006: without a word
    field reason str                # and what was said to it
    field data ptr                  # the program's own
    # the library's own
    field closed bool               # nothing is sent any more
    field told bool                 # ws_next has said so
    field asked bool                # and no answer yet
    field heard i64                 # when the last bytes came (monotonic ms)
    field reads i64
    field out ptr                   # string buffers: what is to be sent,
    field going ptr                 # what is being sent
    field message ptr               # the message so far
    field control u8 128            # and a control frame's text
    field control_len i64
    field kind i64                  # the message's opcode, 0: none has begun
    field pack_bits i64             # how far back a compressed message may look, as a power of 2;
                                    # 0: none was agreed on
    field packed bool               # the message is compressed
    field good i64                  # so many of its bytes are known to be UTF-8, when it is text
    # the frame whose text is being read
    field inside bool
    field op i64
    field last bool
    field left i64
    field mask i64                  # its 4 bytes twice, turned so that the next byte's is lowest
end

const __WS_MORE 0
const __WS_TEXT 1
const __WS_BINARY 2
const __WS_CLOSE 8
const __WS_PING 9
const __WS_PONG 10

# In a frame's first byte: its message is compressed.
const __WS_PACKED 0x40

# For pack_from.
const WS_NEVER 0x7fffffffffffffff

# How much is sent, or read into a message, at once.
const __WS_PIECE 65536

[*] -> [* | ms:int]
word __ws_now monotonic_ns 1000000 / end

# ---------------------------------------------------------------------------
#  Sending
# ---------------------------------------------------------------------------

# A frame at the end of what is to be sent.
[*, w:WebSocket, op:int | text:str] -> [*]
word __ws_put
    let w:WebSocket op text:str in
        w.out@ op 0x80 bor strbuf_append_char
        text.len 126 < if text.len strbuf_append_char
        elif text.len 65536 < if 126 strbuf_append_char text.len 8 shr strbuf_append_char text.len 255 band strbuf_append_char
        else
            127 strbuf_append_char
            8 for i in text.len 56 i 8 * - shr 255 band strbuf_append_char end
        end
        text strbuf_append drop
    end
end

# The client is gone: whatever is sent from here on is dropped.
[* | w:WebSocket] -> [*]
word __ws_gone
    let w:WebSocket in
        w.closed@ not if 1 w.closed! 1006 w.code! "" w.reason! end
        w.out@ strbuf_reset drop
    end
end

[* | w:WebSocket] -> [* | c:HttpConn]
word __ws_conn WebSocket.exchange@ HttpExchange.conn@ end

# Sends what waits; by the connection's own task.
[* | w:WebSocket] -> [*]
word __ws_flush
    let w:WebSocket in
        while w.out@ strbuf_len 0 > do
            # (other tasks go on adding to the other one meanwhile)
            w.out@ w.going@ w.out! w.going!
            w __ws_conn let c:HttpConn in
                w.going@ strbuf_str let rest:str in
                    while rest.len 0 > do
                        rest.len __WS_PIECE min let n in
                            c http_server HttpServer.move_ms@ _http_allow
                            c rest.ptr n _http_conn_write not if w.going@ strbuf_reset drop w __ws_gone ret end
                            n w.exchange@ HttpExchange.sent.addr swap +!
                            rest.ptr n + rest.len n - rest!
                        end
                    end
                end
            end
            w.going@ strbuf_reset drop
        end
    end
end

[*, w:WebSocket, op:int | text:str] -> [*]
word __ws_say
    let w:WebSocket op text:str in
        w.closed@ if ret end
        w op text __ws_put
        w __ws_conn let c:HttpConn in
            c.task@ current_task == if
                w.out@ strbuf_len __WS_PIECE >= if w __ws_flush end
            else
                w.out@ strbuf_len w.behind_most@ > if w __ws_gone end
                c _http_rouse
            end
        end
    end
end

# A message, compressed when that was agreed on and makes it shorter.
[*, w:WebSocket, op:int | text:str] -> [*]
word __ws_message
    let w:WebSocket op text:str in
        w.closed@ if ret end
        w.pack_bits@ 0 != text.len w.pack_from@ >= and if
            text.len 2 / 64 + strbuf_new text w.pack_bits@ _deflate_message let sb in
                defer sb strbuf_free end
                # (its last four bytes are known to the other side)
                sb strbuf_len 4 - text.len < if w op __WS_PACKED bor sb strbuf_data sb strbuf_len 4 - __ws_say ret end
            end
        end
        w op text __ws_say
    end
end

# Sends a message of text, which has to be UTF-8.  It is copied.  After the end nothing
# is sent, and nothing said about that: ws_next tells it.
[*, w:WebSocket | text:str] -> [*]
word ws_send let w:WebSocket text:str in w __WS_TEXT text __ws_message end end

# Sends a message of bytes.
[*, w:WebSocket | bytes:str] -> [*]
word ws_send_bytes let w:WebSocket text:str in w __WS_BINARY text __ws_message end end

# Ends it: the code (1000: all is well; 4000 to 4999: the program's own) and a reason of
# 123 bytes at the most are told to the other side.  What was sent before still arrives.
[*, w:WebSocket, code:int | reason:str] -> [*]
word ws_close
    let w:WebSocket code reason:str in
        w.closed@ if ret end
        reason.len 123 > if EINVAL neg throw end
        128 alloc let buf in
            defer buf 128 free end
            buf code be16!
            buf 2 + reason memcpy 2drop
            w __WS_CLOSE buf reason.len 2 + __ws_put
        end
        1 w.closed! code w.code! "" w.reason!
        w __ws_conn _http_rouse
    end
end

# ws_next returns with WsEvent.woken, now or when it is called next.
[* | w:WebSocket] -> [*]
word ws_wake WebSocket.exchange@ http_wake end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

# The other side made a mistake: it is told, and that was all.
[*, w:WebSocket, code:int | reason:str] -> [* | what:int]
word __ws_wrong
    let w:WebSocket code reason:str in
        w code reason ws_close
        reason w.reason!
        WsEvent.closed as int
    end
end

# Undoes the mask of n bytes, and turns it to where the next ones begin.
[*, w:WebSocket, p:ptr | n:int] -> [*]
word __ws_unmask
    let w:WebSocket p n in
        w.mask@ let mask in
            while n 8 >= do p p @ mask bxor ! 8 p+! -8 n+! end
            n for i in p i + p i + u8@ mask i 8 * shr 255 band bxor u8! end
            n if mask n 8 * shr mask 64 n 8 * - shl bor w.mask! end
        end
    end
end
wrapping

# The four bytes of a mask twice.
[* | mask:int] -> [* | mask:int]
word __ws_twice dup 32 shl bor end
wrapping

# What is there of a frame's head: 1 when it was whole, 0 when more is needed; `what`
# is one of WsEvent, or -1: nothing yet.
[* | w:WebSocket] -> [*, what:int | read:bool]
word __ws_head
    let w:WebSocket in
        w __ws_conn let c:HttpConn in
            c.room@ c.start@ + c.have@ c.start@ - let p n in
                n 2 < if -1 0 ret end
                p u8@ dup 15 band swap 128 band 0 !=  p 1 + u8@ 127 band  2 let op last len used in
                    # (that a message is compressed is said in its first frame)
                    p u8@ 0x70 band let bits in
                        bits __WS_PACKED == w.pack_bits@ 0 != and op __WS_TEXT == op __WS_BINARY == or and bits 0 == or not if
                            w 1002 "a frame with an extension's bits" __ws_wrong 0 ret
                        end
                    end
                    p 1 + u8@ 128 band 0 == if w 1002 "a frame without a mask" __ws_wrong 0 ret end
                    op 8 >= if
                        op __WS_PONG > if w 1002 "a frame of an unknown kind" __ws_wrong 0 ret end
                        last not len 125 > or if w 1002 "a control frame that is too long or in parts" __ws_wrong 0 ret end
                    elif op __WS_BINARY > if w 1002 "a frame of an unknown kind" __ws_wrong 0 ret
                    elif op __WS_MORE == w.kind@ 0 == == if w 1002 "a part of a message where none may be" __ws_wrong 0 ret end
                    len 126 == if
                        n 4 < if -1 0 ret end
                        p 2 + be16@ len! 4 used!
                        len 126 < if w 1002 "a length written too long" __ws_wrong 0 ret end
                    elif len 127 == if
                        n 10 < if -1 0 ret end
                        p 2 + be64@ len! 10 used!
                        len 65536 < if w 1002 "a length written too long" __ws_wrong 0 ret end
                    end
                    n used 4 + < if -1 0 ret end
                    op 8 < if
                        op __WS_MORE != if w.message@ strbuf_reset drop op w.kind! 0 w.good! p u8@ __WS_PACKED band 0 != w.packed! end
                        # (len may be anything: no sum of it)
                        len w.most@ w.message@ strbuf_len - > if w 1009 "The message is too long." __ws_wrong 0 ret end
                    else 0 w.control_len! end
                    p used + u32@ __ws_twice w.mask!
                    op w.op! last w.last! len w.left! 1 w.inside!
                    c.start@ used + 4 + c.start!
                    -1 1
                end
            end
        end
    end
end

# Whether a goodbye may have that code.
[* | code:int] -> [* | bool]
word __ws_code?
    let code in
        code 1000 >= code 1003 <= and  code 1007 >= code 1014 <= and or  code 3000 >= code 4999 <= and or
    end
end

# The other side said that it is over.
[* | w:WebSocket] -> [* | what:int]
word __ws_over
    let w:WebSocket in
        w.control.addr w.control_len@ let text:str in
            text.len 1 == if w 1002 "a goodbye of one byte" __ws_wrong ret end
            1005 let code in
                text.len 2 >= if
                    text.ptr be16@ code!  text.ptr 2 + text.ptr! text.len 2 - text.len!
                    code __ws_code? not if
                        w 1002 "a goodbye with a code that does not exist" __ws_wrong ret
                    end
                    text utf8_valid? not if w 1007 "a reason that is not UTF-8" __ws_wrong ret end
                end
                w code 1005 == if 1000 else code end "" ws_close
                code w.code! text w.reason!
            end
        end
        WsEvent.closed as int
    end
end

# Whether the text so far can still become UTF-8: one that cannot is not waited for.
[* | w:WebSocket] -> [* | bool]
word __ws_text?
    let w:WebSocket in
        w.kind@ __WS_TEXT != w.packed@ or if 1 ret end
        w.message@ strbuf_data w.good@ + w.message@ strbuf_len w.good@ - utf8_whole let n in
            n 0 < if 0 else w.good@ n + w.good! 1 end
        end
    end
end

[* | w:WebSocket] -> [* | what:int]
word __ws_no_text 1007 "a text that is not UTF-8" __ws_wrong end

# The message is whole: what it is when it is no longer compressed.  -1, or one of WsEvent.
[* | w:WebSocket] -> [* | what:int]
word __ws_unpack
    let w:WebSocket in
        0 w.packed!
        w.message@ "\x00\x00\xff\xff" strbuf_append strbuf_str w.most@ _inflate_message let text:str ok in
            ok 0 > if w.message@ strbuf_reset text strbuf_append drop end
            text str_free
            ok 0 < if w 1009 "The message is too long." __ws_wrong ret end
            ok not if w 1007 "a compressed message that is broken" __ws_wrong ret end
        end
        -1
    end
end

# A whole frame is there.
[* | w:WebSocket] -> [* | what:int]
word __ws_frame
    let w:WebSocket in
        0 w.inside!
        w.op@ let op in
            op __WS_CLOSE == if w __ws_over ret end
            op __WS_PING == if w __WS_PONG w.control.addr w.control_len@ __ws_say -1 ret end
            op __WS_PONG == if -1 ret end
        end
        w.last@ not if -1 ret end
        w.packed@ if w __ws_unpack dup 0 >= if ret end drop w __ws_text? not if w __ws_no_text ret end end
        w.kind@ 0 w.kind! __WS_BINARY == if WsEvent.binary as int ret end
        w.good@ w.message@ strbuf_len != if w __ws_no_text ret end
        WsEvent.text as int
    end
end

# n bytes of the frame's text have come, at p.
[*, w:WebSocket, p:ptr | n:int] -> [*]
word __ws_came
    let w:WebSocket p n in
        w p n __ws_unmask
        w.left@ n - w.left!
        w.op@ 8 < if w.message@ p n strbuf_append drop
        else
            w.control.addr w.control_len@ + p n memcpy 2drop
            w.control_len@ n + w.control_len!
        end
    end
end

# Goes through the bytes that are there: one of WsEvent, or -1 when they are used up.
[* | w:WebSocket] -> [* | what:int]
word __ws_look
    let w:WebSocket in
        w __ws_conn let c:HttpConn in
            begin
                w.inside@ not if w __ws_head not if ret end drop end
                c.have@ c.start@ - w.left@ min let n in
                    w c.room@ c.start@ + n __ws_came
                    c.start@ n + c.start!
                end
                w __ws_text? not if w __ws_no_text ret end
                w.left@ if -1 ret end
                w __ws_frame dup 0 >= if ret end drop
            again
        end
    end
end

# Waits for more bytes, until the monotonic ms `until` (0: for as long as it takes), or until it
# is woken; meanwhile it asks one that is quiet whether it is still there.
[*, w:WebSocket | until:int] -> [*]
word __ws_fill
    let w:WebSocket until_ in
        w.reads@ 1 + w.reads!
        # (others have their turn, however fast these come)
        w.reads@ 15 band 0 == if yield end
        __ws_now w.heard@ - w.ask_ms@ >= if
            w.asked@ if w __ws_gone ret end
            1 w.asked!
            w __WS_PING "" __ws_say
        end
        w __ws_flush
        w.closed@ if ret end
        w.heard@ w.ask_ms@ w.asked@ if 2 * end + __ws_now - 1 max let ms in
            until_ if until_ __ws_now - 1 max ms min ms! end
            w __ws_conn let c:HttpConn in
                c ms http_server HttpServer.answer_ms@ + _http_allow
                w.inside@ w.op@ 8 < and c.start@ c.have@ == and w.left@ 4096 >= and if
                    # (much of it is to come: straight to where it is wanted)
                    w.message@ w.left@ __WS_PIECE min strbuf_reserve let sb in
                        c sb strbuf_data sb strbuf_len + w.left@ __WS_PIECE min ms _http_conn_read_until let got in
                            got 0 > if
                                w sb strbuf_data sb strbuf_len + got __ws_unmask
                                w.left@ got - w.left!
                                sb 8 + got +!
                            end
                            got
                        end
                    end
                else
                    w.exchange@ HttpExchange.head@ HttpHead.bytes@ let base in
                        # (the head stays, its pieces are looked at)
                        c.start@ base > if
                            c.room@ base + c.room@ c.start@ + c.have@ c.start@ - memmove
                            c.have@ c.start@ - base + c.have!
                            base c.start!
                        end
                        c c.room@ c.have@ + http_server HttpServer.head_most@ _HTTP_BEHIND + c.have@ - ms _http_conn_read_until let got in
                            got 0 > if c.have@ got + c.have! end
                            got
                        end
                    end
                end
                let got in
                    got HTTP_STIRRED == if ret end
                    got 0 <= if w __ws_gone ret end
                    __ws_now w.heard!
                    0 w.asked!
                end
            end
        end
    end
end

# Waits for the next message, or for what else there is to tell: see WsEvent.  The text is
# the message (or, at the end, the reason the other side gave), and good until ws_next is
# called again.  After WsEvent.closed there is nothing more: a handler that calls it
# again ends there, its defers run.  When the server ends, that closes it too.
[* | w:WebSocket] -> [*, text:str | what:WsEvent]
word ws_next
    let w:WebSocket in
        w.told@ if http_done end
        # (one large message does not keep its memory)
        w.kind@ 0 == w.message@ strbuf_cap __WS_PIECE 2 * > and if w.message@ strbuf_free 256 strbuf_new w.message! end
        w.quiet_ms@ if __ws_now w.quiet_ms@ + else 0 end w __ws_conn let until_ c:HttpConn in
            begin
                c.woken@ w.closed@ not and if 0 c.woken! "" WsEvent.woken ret end
                http_stopping? if w 1001 "The server ends." ws_close end
                w.closed@ not if
                    w __ws_look let what in
                        what 0 >= what WsEvent.closed as int != and if w.message@ strbuf_str what as WsEvent ret end
                    end
                end
                w.closed@ if
                    1 w.told!
                    w __ws_flush
                    w.reason@ WsEvent.closed ret
                end
                until_ if __ws_now until_ >= if "" WsEvent.quiet ret end end
                w until_ __ws_fill
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Beginning and ending
# ---------------------------------------------------------------------------

# Answers with a status of its own, and ends the handler.
[*, x:HttpExchange, status:int, name:str | value:str] -> [*]
word __ws_refuse
    let x:HttpExchange status name:str value:str in
        x status resp_status
        x name value resp_header
        x status http_status_name resp_write
        http_done
    end
end
noreturn

# What the answer has to say to the key, to show that it was understood: a new string.
[* | key:str] -> [*, own addr:ptr | len:int]
word ws_accept_key
    64 strbuf_new -rot strbuf_append "258EAFA5-E914-47DA-95CA-C5AB0DC85B11" strbuf_append 24 alloc let sb digest in
        defer digest 24 free sb strbuf_free end
        sb strbuf_str digest sha1
        digest 20 base64_encode
    end
end

# The answer's head goes out: 0 when the client is gone.
[*, x:HttpExchange, key:str | pack_bits:int] -> [* | ok:bool]
word __ws_begin
    let x:HttpExchange key:str pack_bits in
        key ws_accept_key 512 strbuf_new let accept:str sb in
            defer accept str_free sb strbuf_free end
            sb "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " strbuf_append
            accept strbuf_append "\r\n" strbuf_append
            pack_bits if
                "Sec-WebSocket-Extensions: permessage-deflate; server_no_context_takeover; client_no_context_takeover" strbuf_append
                pack_bits 15 < if "; server_max_window_bits=" strbuf_append pack_bits strbuf_append_int end
                "\r\n" strbuf_append
            end
            x.headers@ strbuf_str strbuf_append "\r\n" strbuf_append drop
            x.conn@ sb strbuf_str _http_conn_write
        end
    end
end

# A number of bits as an offer has it, 8 to 15; 0: it is none.
[* | s:str] -> [* | bits:int]
word __ws_bits
    let s:str in
        s "\"" starts_with? s "\"" ends_with? and s.len 2 > and if s.ptr 1 + s.len 2 - s! end
        s.len 2 > if 0 ret end
        s parse_int swap let ok n in
            ok n 8 >= and n 15 <= and s.ptr u8@ '0' != and if n else 0 end
        end
    end
end

# One offer of the client: how far back what we compress may look, 0 when it is not for us.
[* | offer:str] -> [* | bits:int]
word __ws_offer
    15 0 let offer:str bits seen in
        offer ';' cut_char offer! trim "permessage-deflate" streq_ci not if 0 ret end
        while offer.len do
            offer ';' cut_char offer! trim '=' cut_char trim 2swap trim 2swap let name:str value:str in
                name match
                    ["server_no_context_takeover"] => 1
                    ["client_no_context_takeover"] => 2
                    ["server_max_window_bits"] => 4
                    ["client_max_window_bits"] => 8
                    [_] => 0
                end let one in
                    # (one that nobody knows, or that is there twice)
                    one 0 == seen one band 0 != or if 0 ret end
                    one seen bor seen!
                    one 4 < if value.len if 0 ret end
                    elif one 4 == value.len 0 != or if
                        value __ws_bits dup 0 == if ret end
                        one 4 == if bits! else drop end
                    end
                end
            end
        end
        bits
    end
end

# The first of the client's offers that we can keep to, 0: there is none.
[* | h:HttpHead] -> [* | bits:int]
word __ws_offers
    let h:HttpHead in
        h.count@ for i in
            i h.fields[] let f:HttpField in
                f.name@ "Sec-WebSocket-Extensions" streq_ci if
                    f.value@ let rest:str in
                        while rest.len do
                            rest ',' cut_char rest! __ws_offer dup if ret end drop
                        end
                    end
                end
            end
        end
        0
    end
end

# Makes the request a WebSocket and runs the word with it; what the handler does after that
# is only for itself.  Another request is refused: 426 when it does not ask for this, 403
# for a page of another site.  A header given before (resp_header) goes with the answer,
# such as the Sec-WebSocket-Protocol that was chosen from those the client offers.
[*, x:HttpExchange | run:ptr(WebSocket -> )] -> [*]
word ws_serve
    0 let x:HttpExchange run pack_bits in
        x.head@ let h:HttpHead in
            h "Upgrade" "websocket" http_head_lists? h "Connection" "upgrade" http_head_lists? and
            h.minor@ 1 == and x.conn@ HttpConn.parent@ 0 == and not if
                x.conn@ HttpConn.parent@ if 426 http_refuse end
                x 426 "Upgrade" "websocket" __ws_refuse
            end
            h.method@ "GET" streq not x.left@ 0 != or if 400 http_refuse end
            x "Sec-WebSocket-Version" req_field drop "13" streq not if x 426 "Sec-WebSocket-Version" "13" __ws_refuse end
            h __ws_offers pack_bits!
            x "Sec-WebSocket-Key" req_field drop let key:str in
                key base64_decode let bytes:str ok in
                    bytes str_free
                    ok bytes.len 16 == and key.len 24 == and not if 400 http_refuse end
                end
                x req_foreign? if 403 http_refuse end
                HttpAnswer.sent x.answer!  101 x.status!  0 x.keep!
                x key pack_bits __ws_begin not if 0 http_refuse end
            end
        end
        WebSocket.size halloc as WebSocket let w:WebSocket in
            w WebSocket.size memzero
            x w.exchange!
            http_server HttpServer.body_most@ w.most!  30000 w.ask_ms!  4194304 w.behind_most!  200 w.pack_from!  pack_bits w.pack_bits!
            "" w.reason!
            256 strbuf_new w.out!  256 strbuf_new w.going!  256 strbuf_new w.message!
            __ws_now w.heard!
            defer w.out@ strbuf_free w.going@ strbuf_free w.message@ strbuf_free w hfree end
            try w run call
            catch
                # (a handler that is done may say so by http_done)
                dup _http_is_done? if drop else
                    w 1011 "" ws_close w __ws_flush x.conn@ _http_drain
                    throw
                end
            end
            w 1000 "" ws_close
            w __ws_flush
        end
    end
end
