# The client's end of a WebSocket (web/websocket_client.sl and its TLS part): with our own server, and with
# one that answers as no server should.
import stdlib.sl
import web/server_tls.sl
import web/websocket.sl
import web/websocket_client_tls.sl
import web/client_tls.sl
import process.sl
import fmt.sl
import test.sl

global the_port
global plain_port
global raw_port
global the_pid
global raw_pid

# ---------------------------------------------------------------------------
#  Our own server
# ---------------------------------------------------------------------------

[* | w:WebSocket] -> [*]
word talk
    let w:WebSocket in
        1048576 w.most!
        begin
            w ws_next let text:str what in
                what WsEvent.binary == if w text ws_send_bytes
                elif what WsEvent.closed == if break
                elif text "bye" streq if w 4001 "that was all" ws_close
                elif text "three" streq if 3 for w "x" ws_send end
                elif text "silence" streq if 100000 w.ask_ms!
                else w text ws_send end
            end
        again
    end
end

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path "/talk" streq if &talk x swap ws_serve ret end
        x req_path "/secret" streq if
            x "Authorization" req_field drop "Bearer x" streq not if 403 http_refuse end
            x &talk ws_serve ret
        end
        x "a page" resp_write
    end
end

# ---------------------------------------------------------------------------
#  A server that answers what it likes: the path's number says what
# ---------------------------------------------------------------------------

const BEGUN "HTTP/1.1 101 Switching Protocols\r\nUpgrade: WebSocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Accept: "

# What it says after the head's key; the first ones are other heads.
[* | n:int] -> [* | text:str]
word said
    match
        [10] => "\r\n\r\n\x81\x02hi\x89\x01p\x01\x01a\x80\x01b\x88\x05\x03\xe8end"
        [11] => "\r\n\r\n\x81\x82abcdhi"              # a mask
        [12] => "\r\n\r\n\xc1\x02hi"                  # compressed, which was not agreed on
        [13] => "\r\n\r\n\x83\x02hi"                  # no such kind
        [14] => "\r\n\r\n\x80\x02hi"                  # a part of nothing
        [15] => "\r\n\r\n\x81\x02\xff\xff"            # no UTF-8
        [16] => "\r\n\r\n\x82\x7f\x7f\xff\xff\xff\xff\xff\xff\xff"
        [17] => "\r\n\r\n\x81\x7e\x00\x02hi"          # a length written too long
        [18] => "\r\n\r\n\x88\x01a"
        [19] => "\r\n\r\n\x88\x02\x03\xed"            # 1005 is for nobody to send
        [20] => "\r\nSec-WebSocket-Extensions: permessage-deflate; server_no_context_takeover\r\n\r\n\xc1\x07\xf2\x48\xcd\xc9\xc9\x07\x00\x88\x00"
        [21] => "\r\nSec-WebSocket-Extensions: permessage-deflate\r\n\r\n"
        [22] => "\r\nSec-WebSocket-Extensions: x-own\r\n\r\n"
        [23] => "\r\nSec-WebSocket-Extensions: permessage-deflate; server_no_context_takeover\r\n\r\n\xc1\x03\xff\xff\xff"
        [_] => "\r\n\r\n"
    end
end

[* | fd:Fd] -> [*]
word raw_answer
    4096 halloc let fd buf in
        defer buf hfree fd close ignore end
        fd buf 4096 sock_recv ignore let n in
            buf 5 + n 5 - 32 cut_char 2drop parse_int drop let number in
                number match
                    [1] => fd "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nhi" sock_send_all ignore
                    [2] => fd "no HTTP at all\r\n\r\n" sock_send_all ignore
                    [3] => 400 sleep_ms
                    [4] => fd "HTTP/1.1 101 Ok\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: AAAA\r\n\r\n" sock_send_all ignore
                    [5] =>
                    [_] =>
                        buf n "Sec-WebSocket-Key: " index_of 19 + buf + 24 ws_accept_key let accept:str in
                            fd BEGUN sock_send_all ignore fd accept sock_send_all ignore fd number said sock_send_all ignore
                            accept str_free
                        end
                        # (what the client says to it is not looked at)
                        fd 300 sock_readable? drop
                end
            end
        end
    end
end

[*] -> [*]
word serve
    http_server_new tls_server_ctx let s:HttpServer ctx in
        ctx "localhost" tls_ctx_self_signed assert-true
        https_ctx ctx tls_ctx_trust_ctx assert-true
        s "127.0.0.1" 0 ctx &answer https_listen_ctx let l:HttpListener in l http_listener_open 0 assert= l http_listener_port the_port! end
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in l http_listener_open 0 assert= l http_listener_port plain_port! end
        fork if "no fork" die end let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid the_pid!
        end
    end
    INADDR_LOOPBACK 0 8 tcp_listen ?fail "no socket" let fd in
        fd sock_local_port ignore raw_port!
        fork if "no fork" die end let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                begin fd 0 0 0 syscall.accept4 as Fd raw_answer again
            end
            pid raw_pid!
        end
        fd close ignore
    end
end

[*] -> [*]
word served
    the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code 0 assert=
    raw_pid @ as Pid SIGKILL kill ignore raw_pid @ as Pid wait_code ignore
end

# ---------------------------------------------------------------------------

[* | path:str] -> [* | url:str]
word safe let p:str in the_port @ p "wss://localhost:%d%s" sprintf end end
[* | path:str] -> [* | url:str]
word open_ let p:str in plain_port @ p "ws://localhost:%d%s" sprintf end end
[* | n:int] -> [* | url:str]
word raw let n in raw_port @ n "ws://127.0.0.1:%d/%d" sprintf end end

# What comes next, as text: `text hi`, `closed 1000 end`, `quiet`.
[* | c:WsClient] -> [* | told:str]
word next
    let c:WsClient in
        c wsc_next let text:str what in
            what match
                [WsEvent.text] => text "text %s" sprintf
                [WsEvent.binary] => text "binary %s" sprintf
                [WsEvent.closed] => c.code@ text "closed %d %s" sprintf
                [_] => "quiet"
            end
        end
    end
end

# All that a server of the other kind says.
[* | n:int] -> [* | told:str]
word all_of
    # (3 is the one that says nothing, for 400 ms: the next waits for its turn)
    let n in n raw "" n 3 == if 200 else 5000 end ws_connect end let c:WsClient err in
        err if err wsc_error ret end
        64 strbuf_new let sb in
            begin
                c next let t:str in
                    sb t strbuf_append drop
                    t "closed" starts_with? if break end
                    sb ", " strbuf_append drop
                end
            again
            c wsc_free
            sb strbuf_detach
        end
    end
end

suite "websocket_client"
before-each serve end
after-each served end

test "messages both ways, in the open and safe"
    2 for i in
        i if "/talk" safe else "/talk" open_ end "" 3000 wss_connect 0 assert= assert-found let c:WsClient in
            c "hello" wsc_send c "" wsc_send c "\x00\x01\x02" wsc_send_bytes
            c next "text hello" assert-str= c next "text " assert-str= c next "binary \x00\x01\x02" assert-str=
            c "three" wsc_send
            3 for c next "text x" assert-str= end
            # (lengths of each of the three kinds; what repeats goes compressed)
            [ 125 126 65535 65536 1000000 ] foreach let n in
                n strbuf_new let sb in
                    n for k in sb k 7 * 251 % k 8 shr + 127 band strbuf_append_char drop end
                    c sb strbuf_str wsc_send
                    c wsc_next WsEvent.text assert= sb strbuf_str assert-str=
                    100 c.pack_from! c sb strbuf_str wsc_send_bytes
                    c wsc_next WsEvent.binary assert= sb strbuf_str assert-str=
                    sb strbuf_free
                end
            end end
            c "bye" wsc_send
            c next "closed 4001 that was all" assert-str=
            # (and that stays so)
            c "more" wsc_send c next "closed 4001 that was all" assert-str=
            c wsc_free
        end
    end
end

test "nothing comes: wsc_look and quiet_ms"
    "/talk" safe "" 3000 wss_connect 0 assert= assert-found let c:WsClient in
        c wsc_look WsEvent.quiet assert= 2drop
        30 c.quiet_ms! c next "quiet" assert-str=
        0 c.quiet_ms! c "three" wsc_send c next "text x" assert-str=
        0 let n in
            begin
                c wsc_look let text:str what in what WsEvent.quiet == if 1 sleep_ms else text "x" assert-str= 1 n+! end end
                n 2 == if break end
            again
        end
        # (asked whether it is there, the server answers)
        20 c.ask_ms! 120 c.quiet_ms! c next "quiet" assert-str=
        c "still" wsc_send c next "text still" assert-str=
        c wsc_free
    end
end

test "what was sent before the end arrives"
    "/talk" open_ "" 3000 ws_connect 0 assert= assert-found let c:WsClient in
        200 for c "x" wsc_send end
        c 4000 "enough" wsc_close
        c next "closed 4000 " assert-str=
        c wsc_free
    end
end

test "headers of one's own"
    "/secret" open_ "Authorization: Bearer x\r\n" 3000 ws_connect 0 assert= assert-found let c:WsClient in c "a" wsc_send c next "text a" assert-str= c wsc_free end
    "/secret" open_ "" 3000 ws_connect let c err in E_WS_STATUS 403 - err assert= c 0 assert= end
    "/page" open_ "" 3000 ws_connect let c err in E_WS_STATUS 200 - err assert= err wsc_error "the server refuses a WebSocket there" assert-str= end
end

test "addresses that are none"
    "http://localhost/" "" 100 wss_connect EPROTONOSUPPORT neg assert= drop
    "wss://localhost/" "" 100 ws_connect EPROTONOSUPPORT neg assert= drop
    "ws:" "" 100 ws_connect EINVAL neg assert= drop
    "ws://127.0.0.1:1/" "" 100 ws_connect ECONNREFUSED neg assert= drop
    # (the certificate is for localhost)
    the_port @ "wss://127.0.0.1:%d/talk" sprintf "" 3000 wss_connect nip let e in e E_HTTPS_TLS assert= e wss_error "certificate" assert-contains end
    plain_port @ "wss://localhost:%d/talk" sprintf "" 3000 wss_connect E_HTTPS_TLS assert= drop
end

test "answers that begin nothing"
    1 all_of "the server refuses a WebSocket there" assert-str=
    2 all_of "what answers there is no WebSocket" assert-str=
    3 all_of "Connection timed out" assert-str=
    4 all_of "what answers there is no WebSocket" assert-str=
    5 all_of "what answers there is no WebSocket" assert-str=
    21 all_of "what answers there is no WebSocket" assert-str=
    22 all_of "what answers there is no WebSocket" assert-str=
end

test "parts, pings and mistakes"
    10 all_of "text hi, text ab, closed 1000 end" assert-str=
    11 all_of "closed 1002 a server's frame with a mask" assert-str=
    12 all_of "closed 1002 a frame with an extension's bits" assert-str=
    13 all_of "closed 1002 a frame of an unknown kind" assert-str=
    14 all_of "closed 1002 a part of a message where none may be" assert-str=
    15 all_of "closed 1007 a text that is not UTF-8" assert-str=
    16 all_of "closed 1009 The message is too long." assert-str=
    17 all_of "closed 1002 a length written too long" assert-str=
    18 all_of "closed 1002 a goodbye of one byte" assert-str=
    19 all_of "closed 1002 a goodbye with a code that does not exist" assert-str=
    20 all_of "text Hello, closed 1005 " assert-str=
    23 all_of "closed 1007 a compressed message that is broken" assert-str=
    # (gone without a word)
    24 all_of "closed 1006 " assert-str=
end
