# WebSockets (stdlib/web/websocket.sl) over real connections: a client that sends frames as it likes.
#
# What it sends is written so, with ';' between the frames:
#
#   81 =abc           the first byte in hex, and these characters
#   82 #0a0b          these bytes
#   81 *70000         so many times 'x'
#   ! #0a0b           no frame, just bytes
#   N* ...            N times the same
#   c1 ~abc           these characters, compressed; c1 ~*70000: so many times 'x'
#
# and what comes back: `1=abc` the kind and the text (`1*70000` of a long one of 'x'), `8=1000 why`
# a goodbye, `closed`.  `~1=abc` was compressed.
import stdlib.sl
import web/server.sl
import web/websocket.sl
import encoding.sl
import compress.sl
import process.sl
import lang/quot.sl
import taskgroup.sl
import test.sl

global the_port
global the_pid
global ended                # handlers that are over, their defers run

[* | w:WebSocket] -> [*]
word from_beside
    let w:WebSocket in
        20 async_sleep_ms
        w "one" ws_send w "two" ws_send
        20 async_sleep_ms
        w "three" ws_send
    end
end

[* | w:WebSocket] -> [*]
word wake_beside let w:WebSocket in 20 async_sleep_ms w ws_wake end end

[* | w:WebSocket] -> [*]
word close_beside let w:WebSocket in 20 async_sleep_ms w 4002 "from beside" ws_close end end

[*, w:WebSocket | what:str] -> [*]
word asked_of
    let w:WebSocket what:str in
        what "beside" streq if q( w | w as WebSocket from_beside ) task_start ret end
        what "wake" streq if q( w | w as WebSocket wake_beside ) task_start ret end
        what "close beside" streq if q( w | w as WebSocket close_beside ) task_start ret end
        what "ask" streq if 400 w.ask_ms! ret end
        what "bye" streq if w 4000 "done" ws_close ret end
        what "throw" streq if -2 throw end
        what "done" streq if http_done end
        what "quiet" streq if 50 w.quiet_ms! ret end
        what "large" streq if 1500000 strbuf_new let sb in 1500000 for sb 'x' strbuf_append_char drop end w sb strbuf_str ws_send sb strbuf_free end ret end
        what "flood" streq if
            4096 strbuf_new let sb in
                defer sb strbuf_free end
                4096 for sb 'y' strbuf_append_char drop end
                1000 for i in w sb strbuf_str ws_send end
            end
            ret
        end
        what "ended" streq if w ended @ int>str ws_send ret end
        w what ws_send
    end
end

[* | w:WebSocket] -> [*]
word talk
    let w:WebSocket in
        defer ended @ 1 + ended! end
        200000 w.most!
        begin
            w ws_next let text:str what in
                what WsEvent.text == if w text asked_of
                elif what WsEvent.binary == if w text ws_send_bytes
                elif what WsEvent.woken == if w "woken" ws_send
                elif what WsEvent.quiet == if w "quiet" ws_send 0 w.quiet_ms!
                elif text "again" streq not if break end
            end
        again
    end
end

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path "/talk" streq if
            x "Sec-WebSocket-Protocol" req_field if "chat" streq if x "Sec-WebSocket-Protocol" "chat" resp_header end else 2drop end
            x &talk ws_serve ret
        end
        x "a page" resp_write
    end
end

[*] -> [*]
word serve
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in
            l http_listener_open 0 >= assert-true  l http_listener_port the_port!
        end
        600 s.idle_ms!  600 s.move_ms!  1000 s.answer_ms!  2000 s.stop_ms!
        fork let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                "/dev/null\0" drop 1 0 syscall.open 2 syscall.dup2 drop
                s http_run exit
            end
            pid the_pid!
        end
    end
end

[*] -> [* | code:int]
word served
    the_pid @ 0 <= if -1 ret end
    the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code
end

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

struct Client
    field fd Fd
    field in ptr                # what came,
    field at i64                # and how much of it was looked at
    field told ptr              # what it was, as text
    field over bool
end

const HELLO "Host: a.dev\r\nUpgrade: websocket\r\nConnection: keep-alive, Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"

[*, c:Client | text:str] -> [*]
word say let c:Client text:str in c.fd@ text sock_send_all ignore end end

[*, c:Client | text:str] -> [*]
word tell
    let c:Client text:str in
        c.told@ strbuf_len if c.told@ " " strbuf_append drop end
        c.told@ text strbuf_append drop
    end
end

# Notes a frame that came.
[*, c:Client, kind:int | text:str] -> [*]
word came
    let c:Client kind text:str in
        c "" tell
        c.told@ kind strbuf_append_int drop
        kind 8 == if
            c.told@ "=" strbuf_append drop
            text.len 2 >= if
                c.told@ text.ptr be16@ strbuf_append_int drop
                text.len 2 > if c.told@ " " strbuf_append text.ptr 2 + text.len 2 - strbuf_append drop end
            end
        elif text.len 40 > if c.told@ "*" strbuf_append text.len strbuf_append_int drop
        else c.told@ "=" strbuf_append text strbuf_append drop end
    end
end

# Looks at what came: 1 when that was a whole frame.
[* | c:Client] -> [* | bool]
word look
    let c:Client in
        c.in@ strbuf_data c.at@ + c.in@ strbuf_len c.at@ - let p n in
            n 2 < if 0 ret end
            p 1 + u8@ 2 let len used in
                # (a server's frames have no mask, and these are all whole messages)
                len 127 > p u8@ 0x80 < or if "a wrong frame" die end
                len 126 == if n 4 < if 0 ret end p 2 + be16@ len! 4 used!
                elif len 127 == if n 10 < if 0 ret end p 2 + be64@ len! 10 used! end
                n used len + < if 0 ret end
                p u8@ 0x40 band if
                    # (a compressed one: `~1=text`)
                    64 strbuf_new p used + len strbuf_append "\x00\x00\xff\xff" strbuf_append let sb in
                        sb strbuf_str 10000000 _inflate_message 1 assert= let text:str in
                            c.told@ strbuf_len if c.told@ " " strbuf_append drop end
                            c.told@ "~" strbuf_append p u8@ 15 band strbuf_append_int
                            text.len 40 > if "*" strbuf_append text.len strbuf_append_int else "=" strbuf_append text strbuf_append end drop
                            text str_free
                        end
                        sb strbuf_free
                    end
                else c p u8@ 15 band p used + len came end
                c.at@ used + len + c.at!
                1
            end
        end
    end
end

# Takes what comes until it was told `until`, the server closes, or nothing comes for so long.
[*, c:Client, until:str | ms:int] -> [*]
word listen
    let c:Client until_:str ms in
        begin
            until_ nip and-if c.told@ strbuf_str until_ contains? end if ret end
            c.over@ if ret end
            c look if continue end
            c.fd@ ms sock_readable? not if ret end
            c.in@ 65536 strbuf_reserve drop
            c.fd@ c.in@ strbuf_data c.in@ strbuf_len + 65536 syscall.read let got in
                got 0 <= if 1 c.over! c "closed" tell ret end
                c.in@ 8 + got +!
            end
        again
    end
end

# A connection; with "" none is opened as a WebSocket.
[* | head:str] -> [* | c:Client]
word client_with
    Client.size halloc as Client let head:str c:Client in
        c Client.size memzero
        INADDR_LOOPBACK the_port @ tcp_connect dup 0 < if "cannot connect" die end as Fd c.fd!
        1024 strbuf_new c.in!  256 strbuf_new c.told!
        c head say
        c
    end
end

# The answer's head, up to the blank line, which is there no longer.
[* | c:Client] -> [* | head:str]
word head_of
    let c:Client in
        begin
            c.in@ strbuf_str "\r\n\r\n" index_of let end_ in
                end_ 0 >= if
                    end_ 4 + c.at!
                    c.in@ strbuf_data end_ ret
                end
            end
            c.fd@ 5000 sock_readable? not if "" ret end
            c.in@ 4096 strbuf_reserve drop
            c.fd@ c.in@ strbuf_data c.in@ strbuf_len + 4096 syscall.read let got in
                got 0 <= if "" ret end
                c.in@ 8 + got +!
            end
        again
    end
end

# (what the client offers, a header's line or more)
global the_offer
global the_offer_len

[*] -> [* | c:Client]
word client_new
    256 strbuf_new "GET /talk HTTP/1.1\r\n" strbuf_append HELLO strbuf_append the_offer @ as ptr the_offer_len @ strbuf_append "\r\n" strbuf_append let sb in
        defer sb strbuf_free end
        sb strbuf_str client_with let c:Client in
            c head_of "HTTP/1.1 101 " starts_with? assert-true
            c
        end
    end
end

[* | c:Client] -> [*]
word client_free
    let c:Client in c.fd@ sock_close c.in@ strbuf_free c.told@ strbuf_free c hfree end
end

# One frame, as above, at the end of the buffer.
[*, sb:ptr | line:str] -> [*]
word frame+
    trim let sb line:str in
        1 256 strbuf_new let n body in
            defer body strbuf_free end
            line "* " index_of let star in
                star 0 >= if line.ptr star parse_int drop n! line.ptr star + 2 + line.len star - 2 - line! end
            end
            line ' ' cut_char line! let first:str in
                line.len if
                    line.ptr 1 + line.len 1 - let text:str in
                        line.ptr u8@ '=' == if body text strbuf_append drop end
                        line.ptr u8@ '*' == if text parse_int drop for body 'x' strbuf_append_char drop end end
                        line.ptr u8@ '~' == if
                            text "*" starts_with? if
                                text.ptr 1 + text.len 1 - parse_int drop let many in many alloc many let long:str in long 'x' memset body long 15 _deflate_message drop long free end end
                            else body text 15 _deflate_message drop end
                            body 8 + -4 +!
                        end
                        line.ptr u8@ '#' == if text from_hex let raw:str ok in body raw strbuf_append drop raw str_free end end
                    end
                end
                n for
                    first "!" streq not if
                        first from_hex let raw:str ok in sb raw strbuf_append drop raw str_free end
                        body strbuf_len let len in
                            len 126 < if sb len 128 bor strbuf_append_char
                            elif len 65536 < if sb 254 strbuf_append_char len 8 shr strbuf_append_char len 255 band strbuf_append_char
                            else sb 255 strbuf_append_char 8 for i in len 56 i 8 * - shr 255 band strbuf_append_char end end
                            0x12 strbuf_append_char 0x34 strbuf_append_char 0xa6 strbuf_append_char 0xf8 strbuf_append_char drop
                            len for i in sb body strbuf_data i + u8@ 0xf8a63412 i 3 band 8 * shr 255 band bxor strbuf_append_char drop end
                        end
                    else sb body strbuf_str strbuf_append drop end
                end
            end
        end
    end
end

[*, c:Client | lines:str] -> [*]
word frames
    4096 strbuf_new let c:Client lines:str sb in
        while lines.len do lines ';' cut_char lines! sb -rot frame+ end
        c sb strbuf_str say
        sb strbuf_free
    end
end

# A connection of its own: sends the frames and a goodbye; what comes back until it is closed.
[* | lines:str] -> [* | told:str]
word asked
    client_new let lines:str c:Client in
        defer c client_free end
        c lines frames
        c "88 #03e8" frames
        c "closed" 5000 listen
        c.told@ strbuf_str str_copy
    end
end

[*, got:str | want:str] -> [*]
word told_is
    let got:str want:str in got want assert-str= got str_free end
end

suite "websocket"
before-each serve end
after-each served 0 assert= end

test-each "what is said comes back"
    ( "81 =hello" "1=hello 8=1000 closed" )
    ( "81" "1= 8=1000 closed" )
    ( "82 #000102" "2=\x00\x01\x02 8=1000 closed" )
    ( "82" "2= 8=1000 closed" )
    ( "81 *125;81 *126;81 *127;81 *65535;81 *65536;81 *200000" "1*125 1*126 1*127 1*65535 1*65536 1*200000 8=1000 closed" )
    ( "81 =a;81 =b;82 =c" "1=a 1=b 2=c 8=1000 closed" )
    ( "89" "10= 8=1000 closed" )
    ( "89 =are you there" "10=are you there 8=1000 closed" )
    ( "89 *125" "10*125 8=1000 closed" )
    ( "8a =nobody asked;81 =a" "1=a 8=1000 closed" )
    ( "10* 89 =p" "10=p 10=p 10=p 10=p 10=p 10=p 10=p 10=p 10=p 10=p 8=1000 closed" )
    # (in parts, with something else between them)
    ( "01 =ab;80 =cd" "1=abcd 8=1000 closed" )
    ( "01;00;80" "1= 8=1000 closed" )
    ( "01 =ab;89 =p;00 =cd;8a;89 =q;80 =ef" "10=p 10=q 1=abcdef 8=1000 closed" )
    ( "02 #ff;80 #fe" "2=\xff\xfe 8=1000 closed" )
    ( "01 #ce;80 #ba" "1=\xce\xba 8=1000 closed" )
    ( "01 =a;80 =b;80 =c" "1=ab 8=1002 a part of a message where none may be closed" )
    ( "01;5000* 00 =xy;80" "1*10000 8=1000 closed" )
    let lines:str want:str in lines asked want told_is end
end

test-each "a mistake of the client ends it"
    # (bits and kinds that nobody has agreed on)
    ( "c1 =a" 1002 )  ( "a1 =a" 1002 )  ( "91 =a" 1002 )  ( "f1 =a" 1002 )  ( "d9" 1002 )
    ( "83" 1002 )  ( "84 =a" 1002 )  ( "87" 1002 )  ( "8b" 1002 )  ( "8f =a" 1002 )
    # (control frames: short and whole)
    ( "09 =a" 1002 )  ( "89 *126" 1002 )  ( "8a *126" 1002 )  ( "88 *126" 1002 )  ( "08 #03e8" 1002 )
    # (parts of a message)
    ( "80 =a" 1002 )  ( "00 =a" 1002 )  ( "01 =a;81 =b" 1002 )  ( "01 =a;01 =b" 1002 )  ( "02 =a;82 =b" 1002 )
    # (no mask, lengths written too long, one that is no length)
    ( "! #810161" 1002 )  ( "! #81fe000112345678" 1002 )  ( "! #81ff000000000000010012345678" 1002 )
    ( "! #82ff800000000000000012345678" 1002 )  ( "! #82ff7fffffffffffffff12345678" 1009 )
    # (too long, at once and in parts)
    ( "82 *200001" 1009 )  ( "02 *150000;00 *50001" 1009 )
    # (text that is not UTF-8)
    # (it is said at once, though more of it is to come)
    ( "01 #cef4" 1007 )  ( "01 #f490" 1007 )  ( "01 #61;00 #eda0" 1007 )  ( "! #81880000000061f49061" 1007 )
    ( "81 #ff" 1007 )  ( "81 #cebae1bdb9cf83cebcceb5eda080656469746564" 1007 )  ( "81 #c080" 1007 )  ( "81 #f4908080" 1007 )  ( "01 #ce;80" 1007 )
    # (goodbyes)
    ( "88 #03" 1002 )  ( "88 #0000" 1002 )  ( "88 #03e7" 1002 )  ( "88 #03ec" 1002 )  ( "88 #03ed" 1002 )  ( "88 #03ee" 1002 )
    ( "88 #03f7" 1002 )  ( "88 #0bb7" 1002 )  ( "88 #1388" 1002 )  ( "88 #ffff" 1002 )  ( "88 #03e8ff" 1007 )
    let lines:str why in
        lines asked let got:str in
            64 strbuf_new "8=" strbuf_append why strbuf_append_int " " strbuf_append let want in
                got want strbuf_str starts_with? not if got want strbuf_str assert-str= end
                want strbuf_free
            end
            got " closed" ends_with? assert-true
            got str_free
        end
    end
end

test-each "a goodbye is answered with the same"
    ( "88" "8=1000 closed" )
    ( "88 #03e8" "8=1000 closed" )
    ( "88 #03e8616263" "8=1000 closed" )
    ( "88 #03e9" "8=1001 closed" )
    ( "88 #03f6" "8=1014 closed" )
    ( "88 #0bb8" "8=3000 closed" )
    ( "88 #1387" "8=4999 closed" )
    ( "88 #03e8;81 =late;88 #03e9" "8=1000 closed" )
    let lines:str want:str in lines asked want told_is end
end

test-each "the handler ends it"
    ( "81 =bye;81 =late" "8=4000 done closed" )
    ( "81 =done" "8=1000 closed" )
    ( "81 =throw" "8=1011 closed" )
    ( "81 =close beside;89 =p" "10=p 8=4002 from beside closed" )
    let lines:str want:str in
        client_new let c:Client in
            defer c client_free end
            c lines frames
            c "closed" 5000 listen
            c.told@ strbuf_str want assert-str=
        end
        # (its defers have run)
        client_new let c:Client in
            defer c client_free end
            c "81 =ended" frames
            c "1=1" 5000 listen
            c.told@ strbuf_str "1=1" assert-str=
        end
    end
end

test-each "what is not said by the client"
    ( "beside" "1=three" "1=one 1=two 1=three" )
    ( "wake" "1=woken" "1=woken" )
    ( "quiet" "1=quiet" "1=quiet" )
    let ask:str until_:str want:str in
        client_new let c:Client in
            defer c client_free end
            64 strbuf_new "81 =" strbuf_append ask strbuf_append let sb in c sb strbuf_str frames sb strbuf_free end
            c until_ 5000 listen
            c.told@ strbuf_str want assert-str=
            c "81 =still" frames
            c "1=still" 5000 listen
            c.told@ strbuf_str "1=still" ends_with? assert-true
        end
    end
end

# A frame comes in as many pieces as the network likes.
test "a byte at a time"
    client_new 256 strbuf_new let c:Client sb in
        defer c client_free sb strbuf_free end
        sb "81 =hello" frame+  sb "01 *130" frame+  sb "89 =p" frame+  sb "80 =end" frame+
        sb strbuf_len for i in
            c sb strbuf_data i + 1 say
            i 20 % 0 == if 2 sleep_ms end
        end
        c "1*133" 5000 listen
        c.told@ strbuf_str "1=hello 10=p 1*133" assert-str=
    end
end

test "one that is quiet is asked, and one that does not answer is given up"
    client_new let c:Client in
        defer c client_free end
        c "81 =ask" frames
        c "9=" 5000 listen
        c.told@ strbuf_str "9=" assert-str=
        c "8a" frames
        c "9= 9=" 5000 listen
        c.told@ strbuf_str "9= 9=" assert-str=
        c "closed" 5000 listen
        c.told@ strbuf_str "9= 9= closed" assert-str=
    end
end

# More than the network holds: the handler waits until the client takes it, or gives it up.
test "large messages, and a client that does not take them"
    client_new let c:Client in
        defer c client_free end
        c "81 =large" frames
        c "1*1500000" 5000 listen
        c.told@ strbuf_str "1*1500000" assert-str=
        c "5* 81 =flood" frames
        3000 sleep_ms
        c "closed" 5000 listen
        c.told@ strbuf_str "closed" ends_with? assert-true
    end
    client_new let c:Client in
        defer c client_free end
        c "81 =ended" frames
        c "1=1" 5000 listen
        c.told@ strbuf_str "1=1" assert-str=
    end
end

test "the server ends: everyone is told"
    client_new let c:Client in
        defer c client_free end
        c "81 =a" frames
        c "1=a" 5000 listen
        the_pid @ as Pid SIGTERM kill ignore
        c "closed" 5000 listen
        c.told@ strbuf_str "1=a 8=1001 The server ends. closed" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  Compressed messages
# ---------------------------------------------------------------------------

[* | offer:str] -> [*]
word offering the_offer_len! the_offer! end

test-each "compressed messages, both ways"
    # (a short one goes back as it is)
    ( "c1 ~hello" "1=hello 8=1000 closed" )
    ( "c1 ~*300;c2 ~*70000;c1 ~*200000" "~1*300 ~2*70000 ~1*200000 8=1000 closed" )
    ( "81 *300;81 *199" "~1*300 1*199 8=1000 closed" )
    ( "c1 #00" "1= 8=1000 closed" )
    # (in parts, only the first one says it)
    ( "41 #4a;89 =p;00 #4c4a;80 #0600" "10=p 1=abc 8=1000 closed" )
    ( "41 #4a;c0 #4c4a0600" "8=1002 a frame with an extension's bits closed" )
    ( "c9 =p" "8=1002 a frame with an extension's bits closed" )
    ( "a1 =a" "8=1002 a frame with an extension's bits closed" )
    ( "e1 =a" "8=1002 a frame with an extension's bits closed" )
    # (broken, no UTF-8, and few bytes that stand for more than is allowed)
    ( "c1 #ffff" "8=1007 a compressed message that is broken closed" )
    ( "c1 #fa0f00" "8=1007 a text that is not UTF-8 closed" )
    ( "c1 ~*200001" "8=1009 The message is too long. closed" )
    ( "c1 ~*9000000" "8=1009 The message is too long. closed" )
    let lines:str want:str in
        "Sec-WebSocket-Extensions: permessage-deflate; client_max_window_bits\r\n" offering
        lines asked want told_is
        "" offering
    end
end

test-each "what is agreed on"
    ( "permessage-deflate" "" )
    ( "permessage-deflate; client_max_window_bits" "" )
    ( "permessage-deflate; server_no_context_takeover; client_no_context_takeover; client_max_window_bits=9" "" )
    ( "permessage-deflate; server_max_window_bits=10" "; server_max_window_bits=10" )
    ( "permessage-deflate; server_max_window_bits=\"8\"" "; server_max_window_bits=8" )
    ( "permessage-deflate; server_max_window_bits=15" "" )
    # (the first that we can keep to)
    ( "x-other, permessage-deflate; new=1, permessage-deflate; server_max_window_bits=9, permessage-deflate" "; server_max_window_bits=9" )
    ( "permessage-deflate; server_max_window_bits=7" "none" )
    ( "permessage-deflate; server_max_window_bits=16" "none" )
    ( "permessage-deflate; server_max_window_bits=09" "none" )
    ( "permessage-deflate; server_max_window_bits" "none" )
    ( "permessage-deflate; server_no_context_takeover=1" "none" )
    ( "permessage-deflate; server_no_context_takeover; server_no_context_takeover" "none" )
    ( "permessage-deflate; client_max_window_bits=x" "none" )
    ( "x-webkit-deflate-frame" "none" )
    let offer:str want:str in
        1024 strbuf_new "GET /talk HTTP/1.1\r\n" strbuf_append HELLO strbuf_append "Sec-WebSocket-Extensions: " strbuf_append offer strbuf_append "\r\n\r\n" strbuf_append let sb in
            defer sb strbuf_free end
            sb strbuf_str client_with let c:Client in
                defer c client_free end
                c head_of let got:str in
                    got "\r\nSec-WebSocket-Extensions: " index_of let at in
                        want "none" streq if at -1 assert=
                        else
                            sb strbuf_reset "permessage-deflate; server_no_context_takeover; client_no_context_takeover" strbuf_append want strbuf_append drop
                            got.ptr at + 28 + got.len at - 28 - '\r' cut_char 2drop sb strbuf_str assert-str=
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  How it begins
# ---------------------------------------------------------------------------

test-each "a request that is none for it is refused"
    ( "GET /talk HTTP/1.1\r\nHost: a\r\n" "426" "\r\nUpgrade: websocket" )
    ( "GET /talk HTTP/1.0\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" "426" "" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: h2c\r\nConnection: Upgrade\r\n" "426" "\r\nUpgrade: websocket" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\n" "426" "" )
    ( "POST /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" "400" "" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 8\r\n" "426" "\r\nSec-WebSocket-Version: 13" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\n" "400" "" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: YWJj\r\n" "400" "" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nOrigin: https://b\r\n" "403" "" )
    ( "GET /talk HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-Fetch-Site: cross-site\r\n" "403" "" )
    ( "GET /page HTTP/1.1\r\nHost: a\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" "200" "" )
    let head:str status:str and_:str in
        512 strbuf_new head strbuf_append "\r\n" strbuf_append let sb in
            defer sb strbuf_free end
            sb strbuf_str client_with let c:Client in
                defer c client_free end
                c head_of let got:str in
                    got.len 12 > assert-true
                    got.ptr 9 + 3 status assert-str=
                    got and_ contains? assert-true
                end
            end
        end
    end
end

test "the answer shows that the key was understood, and names what was chosen"
    512 strbuf_new "GET /talk HTTP/1.1\r\n" strbuf_append HELLO strbuf_append "Origin: https://a.dev\r\nSec-WebSocket-Protocol: chat\r\n\r\n" strbuf_append let sb in
        defer sb strbuf_free end
        # (and what follows at once is not lost)
        sb "81 =early" frame+
        sb strbuf_str client_with let c:Client in
            defer c client_free end
            c head_of
            "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\nSec-WebSocket-Protocol: chat"
            assert-str=
            c "1=early" 5000 listen
            c.told@ strbuf_str "1=early" assert-str=
        end
    end
end
