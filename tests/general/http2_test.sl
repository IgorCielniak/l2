# HTTP/2 (stdlib/web/http2.sl) over real connections: a client that sends frames as it likes.
#
# What it sends is written so: one frame a line, or parts of a line with ';' between:
#
#   TYPE FLAGS REQUEST TEXT       TYPE and FLAGS are numbers; the text is
#     =abc                        these characters,
#     #0a0b                       these bytes,
#     @GET /path a=b c=d          a head with these headers
#   N* ...                        N times the same
#
# and what comes back: `1=200` a head, `1+text` a piece of a body, `1.` the end of an
# answer, `1!8` a request ended with an error, `pong`, `bye 0` the end and why, `closed`.
import stdlib.sl
import web/server.sl
import web/http2.sl
import web/server_tls.sl
import web/hpack.sl
import tls.sl
import encoding.sl
import process.sl
import test.sl

extern int SSL_set_alpn_protos(void* ssl, void* protos, unsigned int n)

global the_port
global the_pid
global secure_port
global trusted
global gone                 # how many of those that waited have ended
global waiting

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/" streq if x "hello" resp_write ret end
            path "/echo" streq if x x req_body resp_write ret end
            path "/unread" streq if x "ok" resp_write ret end
            path "/none" streq if x 204 resp_status ret end
            path "/late" streq if x "half" resp_write x resp_flush -2 throw end
            path "/hang" streq if 60000 async_sleep_ms ret end
            path "/slow" streq if 200 async_sleep_ms x "slow" resp_write ret end
            path "/stream" streq if 3 for x "abc" resp_write x resp_flush end x "end" resp_write ret end
            path "/said" streq if
                x req_host x resp_buffer -rot strbuf_append " " strbuf_append x "cookie" req_field drop strbuf_append drop ret
            end
            path "/headers" streq if x "Set-Cookie" "a=b" resp_header x "X-Two" "Yes" resp_header ret end
            path "/big" streq if 100000 for x "0123456789" resp_write end ret end
            path "/file" streq if
                "/proc/self/exe\0" drop 0 0 syscall.open as Fd let f:Fd in
                    defer f close ignore end
                    x f 1 100000 resp_file
                end
                ret
            end
            path "/count" streq if
                0 4096 halloc let n buf in
                    defer buf hfree end
                    begin x buf 4096 req_read dup 0 == if drop break end n+! again
                    x resp_buffer n strbuf_append_int drop
                end
                ret
            end
            path "/wait" streq if
                x waiting!
                defer 0 waiting! 1 gone+! end
                x 5000 http_wait if x "woken" resp_write end ret
            end
            path "/wake" streq if waiting @ if waiting @ as HttpExchange http_wake end ret end
            path "/gone" streq if x resp_buffer gone @ strbuf_append_int drop ret end
            404 http_refuse
        end
    end
end

[*] -> [*]
word serve
    http_server_new tls_server_ctx tls_client_ctx let s:HttpServer ctx client in
        s http2_serve
        ctx "localhost" tls_ctx_self_signed assert-true
        client ctx tls_ctx_trust_ctx assert-true  client trusted!
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=  l http_listener_port the_port!
        end
        s "127.0.0.1" 0 ctx &answer https_listen_ctx let l:HttpListener in
            l http_listener_open 0 assert=  l http_listener_port secure_port!
        end
        1200 s.head_ms!  600 s.idle_ms!  600 s.move_ms!  1000 s.answer_ms!  2000 s.stop_ms!
        600000 s.body_most!
        fork if "no fork" die end let pid in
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
    field out ptr               # frames to send
    field in ptr                # what came,
    field at i64                # and how much of it was looked at
    field told ptr              # what it was, as text
    field packed HpackTable*
    field coming HpackTable*
    field memory ptr
    field bytes i64             # of bodies
    field quiet bool            # bodies are counted only
end

const FIRST "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"

[*] -> [* | c:Client]
word client_new
    Client.size halloc as Client let c:Client in
        c Client.size memzero
        INADDR_LOOPBACK the_port @ tcp_connect if "cannot connect" die end c.fd!
        256 strbuf_new c.out!  1024 strbuf_new c.in!  256 strbuf_new c.told!
        4096 hpack_new c.packed!  4096 hpack_new c.coming!  4096 arena_new_heap c.memory!
        c.out@ FIRST strbuf_append drop
        c
    end
end

[* | c:Client] -> [*]
word client_free
    let c:Client in
        c.fd@ sock_close
        c.out@ strbuf_free c.in@ strbuf_free c.told@ strbuf_free
        c.packed@ hpack_free c.coming@ hpack_free c.memory@ arena_free
        c hfree
    end
end

[*, sb:ptr, type:int, flags:int, id:int | text:str] -> [* | sb:ptr]
word frame+
    let sb type flags id text:str in
        9 alloc let p in
            defer p 9 free end
            p text.len 8 shl be32!  p 3 + type u8!  p 4 + flags u8!  p 5 + id be32!
            sb p 9 strbuf_append text strbuf_append
        end
    end
end

# "GET /path a=b": a head.
[*, c:Client, sb:ptr | text:str] -> [* | sb:ptr]
word head+
    let c:Client sb text:str in
        text ' ' cut_char text! let method:str in
            text ' ' cut_char text! let path:str in
                c.packed@ sb ":method" method HpackKeep.keep hpack_put sb!
                c.packed@ sb ":scheme" "http" HpackKeep.keep hpack_put sb!
                c.packed@ sb ":path" path HpackKeep.once hpack_put sb!
                c.packed@ sb ":authority" "a.dev" HpackKeep.keep hpack_put sb!
            end
        end
        while text.len do
            text ' ' cut_char text! '=' cut_char let name:str value:str in
                c.packed@ sb name value HpackKeep.secret hpack_put sb!
            end
        end
        sb
    end
end

# One frame, as above.
[*, c:Client | line:str] -> [*]
word frame
    trim let c:Client line:str in
        1 let n in
            line "* " index_of let star in
                star 0 >= if line.ptr star parse_int drop n! line.ptr star + 2 + line.len star - 2 - line! end
            end
            line ' ' cut_char line! parse_int drop
            line ' ' cut_char line! parse_int drop
            line ' ' cut_char line! parse_int drop
            let type flags id in
                256 strbuf_new let sb in
                    line.len if
                        line.ptr 1 + line.len 1 - let text:str in
                            line.ptr u8@ '=' == if sb text strbuf_append sb! end
                            line.ptr u8@ '#' == if text from_hex let raw:str ok in sb raw strbuf_append sb! raw str_free end end
                            line.ptr u8@ '@' == if c sb text head+ sb! end
                        end
                    end
                    n for c.out@ type flags id sb strbuf_str frame+ c.out! end
                    sb strbuf_free
                end
            end
        end
    end
end

[*, c:Client | lines:str] -> [*]
word frames
    let c:Client lines:str in
        while lines.len do lines ';' cut_char lines! c -rot frame end
        c.fd@ c.out@ strbuf_str sock_send_all ignore
        c.out@ strbuf_reset drop
    end
end

[*, c:Client, id:int | text:str] -> [*]
word tell
    let c:Client id text:str in
        c.told@ strbuf_len if c.told@ " " strbuf_append c.told! end
        id if c.told@ id strbuf_append_int c.told! end
        c.told@ text strbuf_append c.told!
    end
end

# Notes a frame that came.
[*, c:Client, type:int, flags:int, id:int | text:str] -> [*]
word came
    let c:Client type flags id text:str in
        type 0 == if
            c.bytes@ text.len + c.bytes!
            text.len c.quiet@ not and if c id "+" tell c.told@ text strbuf_append c.told! end
        elif type 1 == if
            HpackReader.size alloc as HpackReader let r:HpackReader in
                r HpackReader.size memzero
                c.coming@ r.table!  text r.text!  c.memory@ r.memory!  99999 r.most!
                while r hpack_next do
                    r.name@ ":status" streq if c id "=" tell c.told@ r.value@ strbuf_append c.told! end
                    r.name@ "x-two" streq r.name@ "set-cookie" streq or if c 0 r.name@ tell end
                end
                r.wrong@ assert-false
                r HpackReader.size free
            end
        elif type 3 == if c id "!" tell c.told@ text.ptr be32@ strbuf_append_int c.told!
        elif type 6 == if c 0 "pong" tell
        elif type 7 == if c 0 "bye " tell c.told@ text.ptr 4 + be32@ strbuf_append_int c.told! end
        type 2 < flags 1 band and if c id "." tell end
    end
end

# Takes what comes until it was told `until`, the server closes, or nothing comes for so long.
[*, c:Client, until:str | ms:int] -> [*]
word listen
    let c:Client until_:str ms in
        begin
            until_ nip and-if c.told@ strbuf_str until_ contains? end if ret end
            c.in@ strbuf_len c.at@ - let have in
                c.in@ strbuf_data c.at@ + let p in
                    have 9 >= and-if have p be32@ 8 shr 9 + >= end if
                        p be32@ 8 shr let n in
                            c p 3 + u8@ p 4 + u8@ p 5 + be32@ p 9 + n came
                            c.at@ 9 + n + c.at!
                        end
                        continue
                    end
                end
            end
            c.fd@ ms sock_readable? not if ret end
            c.in@ 65536 strbuf_reserve c.in!
            c.fd@ c.in@ strbuf_data c.in@ strbuf_len + 65536 syscall.read
            dup 0 <= if drop c 0 "closed" tell ret end
            c.in@ 8 + swap +!
        again
    end
end

# Listens until n bytes of bodies are there, and for a moment more: how many there are.
[*, c:Client | n:int] -> [* | n:int]
word listen_for
    let c:Client n in
        100 for c.bytes@ n < if c "" 50 listen end end
        c "" 100 listen
        c.bytes@
    end
end

# A connection of its own: sends the settings and these frames; what comes back.
[*, lines:str | ms:int] -> [* | told:str]
word asked_for
    client_new let lines:str ms c:Client in
        defer c client_free end
        c "4 0 0" frames
        c lines frames
        c "" ms listen
        c.told@ strbuf_str str_copy
    end
end

[* | lines:str] -> [* | told:str]
word asked 250 asked_for end

[*, got:str | want:str] -> [*]
word told_is
    let got:str want:str in got want assert-str= got str_free end
end

# ---------------------------------------------------------------------------

suite "http/2"
before-each serve end
after-each served 0 assert= end

test-each "an answer"
    ( "1 5 1 @GET /" "1=200 1+hello 1." )
    ( "1 5 1 @HEAD /" "1=200 1." )
    ( "1 5 1 @GET /none" "1=204 1." )
    ( "1 5 1 @GET /nowhere" "1=404 1+404 Not Found\n 1." )
    ( "1 5 1 @GET /headers" "1=200 set-cookie x-two 1." )
    ( "1 5 1 @GET /said cookie=a cookie=b" "1=200 1+a.dev a; b 1." )
    ( "1 5 1 @GET /stream" "1=200 1+abc 1+abc 1+abc 1+end 1." )
    ( "1 5 1 @GET /late" "1=200 1+half 1!2" )
    ( "1 4 1 @POST /echo;0 0 1 =ab;0 1 1 =cd" "1=200 1+abcd 1." )
    ( "1 4 1 @POST /echo content-length=4;0 0 1 =ab;0 1 1 =cd" "1=200 1+abcd 1." )
    ( "1 4 1 @POST /echo expect=100-continue;0 1 1 =cd" "1=200 1+cd 1." )
    ( "1 4 1 @POST /echo;0 0 1 =ab;1 5 1 #0001610162" "1=200 1+ab 1." )
    ( "1 4 1 @POST /echo;0 9 1 #02610000" "1=200 1+a 1." )
    ( "1 4 1 @POST /echo;0 9 1 #05616200" "bye 1 closed" )
    ( "1 4 1 @POST /unread" "1=200 1+ok 1. 1!0" )
    ( "6 0 0 =12345678;1 5 1 @GET /" "pong 1=200 1+hello 1." )
    ( "2 0 3 #0000000105;99 7 1 =what;1 5 1 @GET /" "1=200 1+hello 1." )
    ( "1 5 1 @GET /slow;1 5 3 @GET /" "3=200 3+hello 3. 1=200 1+slow 1." )
    ( "1 5 1 @GET /slow;7 0 0 #0000000000000000" "1=200 1+slow 1." )
    # (one that does not say whom it asks)
    ( "1 5 1 #828784" "1!1" )
    let lines:str want:str in lines asked want told_is end
end

test-each "a request that is none ends alone"
    ( "x-a=b connection=close" 1 )  ( "transfer-encoding=chunked" 1 )  ( "te=gzip" 1 )  ( "upgrade=h2c" 1 )
    ( "Upper=1" 1 )  ( ":path=/" 1 )  ( ":status=200" 1 )  ( "host=b.dev" 1 )  ( "a:b=c" 1 )  ( "content-length=5" 1 )
    ( "te=trailers" 0 )  ( "host=a.dev" 0 )
    let headers:str wrong in
        128 strbuf_new "1 5 1 @GET / " strbuf_append headers strbuf_append ";1 5 3 @GET /" strbuf_append let lines in
            lines strbuf_str asked let got:str in
                got "3=200 3+hello 3." contains? assert-true
                got "1!1" contains? wrong assert=
                got "1=200" contains? wrong not assert=
                got "bye" contains? assert-false
                got str_free
            end
            lines strbuf_free
        end
    end
end

test-each "a mistake of the client ends the connection"
    ( "4 0 1" 1 )  ( "4 0 0 =abcde" 6 )  ( "4 1 0 =abcdef" 6 )  ( "4 0 0 #000200000002" 1 )  ( "4 0 0 #000480000000" 3 )
    ( "4 0 0 #000500003fff" 1 )  ( "6 0 0 =123" 6 )  ( "6 0 1 =12345678" 1 )  ( "8 0 0 #00000000" 1 )  ( "8 0 0 #7fffffff" 3 )
    ( "8 0 1 #00000001" 1 )  ( "3 0 1 #00000001" 1 )  ( "0 1 1 =x" 1 )  ( "0 1 0 =x" 1 )  ( "1 5 2 @GET /" 1 )  ( "9 4 1 =x" 1 )
    ( "5 4 1 =x" 1 )  ( "1 5 5 @GET /;1 5 3 @GET /" 5 )  ( "1 5 1 @GET /hang;0 1 1 =x" 5 )  ( "1 4 1 @POST /echo;3 0 1 #00000008;0 1 1 =x" 5 )  ( "1 1 1 @GET /;6 0 0 =12345678" 1 )
    ( "1 5 1 #ffffff" 9 )  ( "1 5 1 #80" 9 )  ( "1 5 1 #3fe17f" 9 )
    ( "1 1 1 @GET /;200* 9 0 1" 11 )  ( "3000* 6 0 0 =12345678" 11 )  ( "3000* 4 0 0" 11 )  ( "1 4 1 @POST /echo;3000* 0 0 1" 11 )
    let lines:str why in
        # (it ends by itself: the time is for a slow machine)
        lines 5000 asked_for let got:str in
            got "bye" contains? assert-true
            got " closed" ends_with? assert-true
            got.ptr got "bye " index_of + 4 + got.len got "bye " index_of - 4 - ' ' cut_char 2drop parse_int drop why assert=
            got str_free
        end
    end
end

test "requests asked and given up at once are too many before long"
    2048 strbuf_new let sb in
        400 for i in
            sb "1 5 " strbuf_append i 2 * 1 + strbuf_append_int " @GET /hang;3 0 " strbuf_append i 2 * 1 + strbuf_append_int " #00000008;" strbuf_append sb!
        end
        sb strbuf_str 5000 asked_for 2dup " bye 11 closed" ends_with? assert-true str_free
        sb strbuf_free
    end
end

test "no more than a hundred requests at once"
    2048 strbuf_new let sb in
        101 for i in sb "1 5 " strbuf_append i 2 * 1 + strbuf_append_int " @GET /slow;" strbuf_append sb! end
        sb strbuf_str 500 asked_for let got:str in
            got "201!7" contains? assert-true
            got "+slow" count_of 100 assert=
            got str_free
        end
        sb strbuf_free
    end
end

# So much of a large answer comes as the client said it takes, for each request and for all.
test "an answer is no faster than its client"
    client_new let c:Client in
        defer c client_free end
        1 c.quiet!
        c "4 0 0 #000400001000;1 5 1 @GET /big" frames
        c 4096 listen_for 4096 assert=
        c "8 0 1 #000f4240" frames
        c 65535 listen_for 65535 assert=
        c "8 0 0 #000f4240" frames
        c "1." 5000 listen  c.bytes@ 1000000 assert=
        # (another while the first one had all of the room)
        c "8 0 0 #000f4240;1 5 3 @GET /big;1 5 5 @GET /" frames
        c "5." 5000 listen
        c.told@ strbuf_str "3." contains? assert-false
        c "3 0 3 #00000008;1 5 7 @GET /file;8 0 7 #00100000" frames
        c "7." 5000 listen
        c.bytes@ 1000000 5 + 4096 + 100000 + assert=
    end
end

test "a client that does not read its answer loses it, not the others"
    client_new let c:Client in
        defer c client_free end
        1 c.quiet!
        c "4 0 0 #000400000000;1 5 1 @GET /big" frames
        c "1!8" 5000 listen
        c.told@ strbuf_str "1=200 1!8" assert-str=
        c "4 0 0 #00040000ffff;1 5 3 @GET /" frames
        c "3." 5000 listen
        c.told@ strbuf_str "3." contains? assert-true
    end
end

test "a large body, taken as it is read"
    client_new let c:Client in
        defer c client_free end
        16384 halloc let block in
            defer block hfree end
            block 16384 'x' memset
            c "4 0 0;1 4 1 @POST /count" frames
            # (more than may wait: the server says when it has read some)
            64 for i in
                c.out@ 0 i 63 == 1 block 16384 frame+ c.out!
                i 8 % 7 == if c "" frames c "" 10 listen end
            end
            c "1." 5000 listen
            c.told@ strbuf_str "1=200 1+1048576 1." assert-str=
            # (one that is larger than req_body takes)
            c "1 4 3 @POST /echo;0 0 3 =ab" frames
            40 for c.out@ 0 0 3 block 16384 frame+ c.out! c "" frames c "" 2 listen end
            c "3!0" 5000 listen
            c.told@ strbuf_str "3=413" contains? assert-true
            c "1 5 5 @GET /" frames
            c "5." 5000 listen
            c.told@ strbuf_str "5=200 5+hello 5." contains? assert-true
        end
    end
end

test "one that waits is woken by another, and ends when its client goes"
    client_new let c:Client in
        defer c client_free end
        c "4 0 0;1 5 1 @GET /wait" frames
        c "" 50 listen
        c "1 5 3 @GET /wake" frames
        c "1." 5000 listen
        c.told@ strbuf_str "1=200 1+woken 1." contains? assert-true
        c "1 5 5 @GET /wait" frames
        c "" 50 listen
        c "3 0 5 #00000008;1 5 7 @GET /gone" frames
        c "7." 5000 listen
        c.told@ strbuf_str "7=200 7+2 7." contains? assert-true
        c "1 5 9 @GET /wait" frames
        c "" 50 listen
    end
    50 1000000 * sleep_ns
    "1 5 1 @GET /gone" asked "1=200 1+3 1." told_is
end

test "a connection with nothing to do is closed, and a head that does not end"
    "6 0 0 =12345678" 1500 asked_for "pong bye 0 closed" told_is
    "1 1 1 @GET /" 1500 asked_for "bye 0 closed" told_is
end

test "the server ends: what was asked is answered, and what comes in the next second"
    client_new let c:Client in
        defer c client_free end
        c "4 0 0;1 5 1 @GET /slow" frames
        c "" 50 listen
        the_pid @ as Pid SIGTERM kill ignore
        c "bye 0" 5000 listen
        c "1 5 3 @GET /" frames
        c "" 2500 listen
        c.told@ strbuf_str let got:str in
            got "1=200 1+slow 1." contains? assert-true
            got "3=200 3+hello 3." contains? assert-true
            got "bye 0" count_of 2 assert=
            got " closed" ends_with? assert-true
        end
    end
end

test "HTTP/1.1 goes on as before"
    INADDR_LOOPBACK the_port @ tcp_connect 0 assert= 1024 strbuf_new let fd:Fd sb in
        defer fd sock_close sb strbuf_free end
        fd "GET / HTTP/1.1\r\nHost: a\r\n\r\nPRI * HTTP/2.0\r\n\r\n" sock_send_all ignore
        while fd 1000 sock_readable? do
            sb 4096 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 4096 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        end
        sb strbuf_str "\r\n\r\nhelloHTTP/1.1 505 " contains? assert-true
    end
end

# What the client offers, and what the first bytes of the answer are: a frame of
# SETTINGS, or text.
test-each "over TLS the client is told" ( "\x02h2\x08http/1.1" 1 ) ( "\x08http/1.1" 0 ) ( "\x02h2" 1 ) ( "" 0 )
    INADDR_LOOPBACK secure_port @ tcp_connect 0 assert= let protocols:str two fd:Fd in
        defer fd sock_close end
        fd 3000 sock_set_timeout ignore
        trusted @ as ptr fd "localhost" tls_new_client let ssl in
            defer ssl tls_free end
            protocols.len if ssl protocols SSL_set_alpn_protos 0 assert= end
            ssl tls_handshake 0 assert=
            ssl two if FIRST else "GET / HTTP/1.1\r\nHost: a\r\n\r\n" end tls_write_all 0 assert=
            64 alloc let buf in
                defer buf 64 free end
                ssl buf 64 tls_read 0 assert= 9 >= assert-true
                two if buf be32@ 0x1804 assert= else buf 9 "HTTP/1.1 " assert-str= end
            end
        end
    end
end

# ---------------------------------------------------------------------------

# What the bytes (in hex) stand for: `name=value;`, and `wrong` when they are none.
[*, t:HpackTable, bytes:str | most:int] -> [* | own text:str]
word unpacked
    HpackReader.size alloc as HpackReader 256 strbuf_new let t:HpackTable bytes:str most r:HpackReader sb in
        r HpackReader.size memzero
        t r.table!  4096 arena_new_heap r.memory!  most r.most!
        bytes from_hex assert-true let raw:str in
            raw r.text!
            while r hpack_next do sb r.name@ strbuf_append "=" strbuf_append r.value@ strbuf_append ";" strbuf_append sb! end
            raw str_free
        end
        r.wrong@ if sb "wrong" strbuf_append sb! end
        r.much@ if sb "much" strbuf_append sb! end
        r.memory@ arena_free r HpackReader.size free
        sb strbuf_detach
    end
end

# Packs `name=value;` and unpacks it again: these bytes, and the same.
[*, to:HpackTable, from:HpackTable, heads:str | bytes:str] -> [*]
word goes
    256 strbuf_new let to:HpackTable from:HpackTable heads:str bytes:str sb in
        heads let rest:str in
            while rest.len do
                rest ';' cut_char rest! '=' cut_char let name:str value:str in to sb name value HpackKeep.keep hpack_put sb! end
            end
        end
        sb strbuf_str to_hex 2dup bytes assert-str= str_free
        sb strbuf_free
        from bytes 65536 unpacked 2dup heads assert-str= str_free
    end
end

suite "hpack"

# (RFC 7541, C.4)
test "the standard's requests, packed and unpacked"
    4096 hpack_new 4096 hpack_new let to:HpackTable from:HpackTable in
        defer to hpack_free from hpack_free end
        to from ":method=GET;:scheme=http;:path=/;:authority=www.example.com;"
        "828684418cf1e3c2e5f23a6ba0ab90f4ff" goes
        to from ":method=GET;:scheme=http;:path=/;:authority=www.example.com;cache-control=no-cache;"
        "828684be5886a8eb10649cbf" goes
        to from ":method=GET;:scheme=https;:path=/index.html;:authority=www.example.com;custom-key=custom-value;"
        "828785bf408825a849e95ba97d7f8925a849e95bb8e8b4bf" goes
    end
end

# (C.6: a table of 256 bytes, from which entries go)
test "the standard's answers, unpacked"
    256 hpack_new let t:HpackTable in
        defer t hpack_free end
        t "488264025885aec3771a4b6196d07abe941054d444a8200595040b8166e082a62d1bff6e919d29ad171863c78f0b97c8e9ae82ae43d3" 9999 unpacked
        ":status=302;cache-control=private;date=Mon, 21 Oct 2013 20:13:21 GMT;location=https://www.example.com;" told_is
        t "4883640effc1c0bf" 9999 unpacked
        ":status=307;cache-control=private;date=Mon, 21 Oct 2013 20:13:21 GMT;location=https://www.example.com;" told_is
        t "88c16196d07abe941054d444a8200595040b8166e084a62d1bffc05a839bd9ab77ad94e7821dd7f2e6c7b335dfdfcd5b3960d5af27087f3672c1ab270fb5291f9587316065c003ed4ee5b1063d5007" 9999 unpacked
        ":status=200;cache-control=private;date=Mon, 21 Oct 2013 20:13:22 GMT;location=https://www.example.com;content-encoding=gzip;set-cookie=foo=ASDJKHQKBZXOQWEOPIUAXQWEOIU; max-age=3600; version=1;" told_is
    end
end

test-each "bytes that are no head"
    ( "80" "wrong" ) ( "be" "wrong" ) ( "ffffffffffffff" "wrong" ) ( "8220" ":method=GET;wrong" ) ( "3fe21f82" "wrong" )
    ( "40" "wrong" ) ( "400161" "wrong" ) ( "40016105" "wrong" ) ( "0001618300ffff" "wrong" ) ( "0001618100" "wrong" )
    ( "00016184ffffffff" "wrong" ) ( "3fe11f82" ":method=GET;" ) ( "2082" ":method=GET;" ) ( "0001618107" "a=0;" ) ( "" "" )
    4096 hpack_new let bytes:str want:str t:HpackTable in
        t bytes 9999 unpacked want told_is
        t hpack_free
    end
end

# (one header kept, then named again and again: 4 bytes for 4000)
test "a small text that stands for a large one"
    4096 hpack_new 256 strbuf_new let t:HpackTable sb in
        sb "4001617f8c07" strbuf_append sb!
        1035 for sb "7a" strbuf_append sb! end
        1000 for sb "be" strbuf_append sb! end
        t sb strbuf_str 20000 unpacked let got:str in
            got "much" ends_with? assert-true
            got.len 40000 < assert-true
            got str_free
        end
        sb strbuf_free t hpack_free
    end
end

test "a table made smaller and larger again is told so"
    4096 hpack_new 4096 hpack_new let to:HpackTable from:HpackTable in
        defer to hpack_free from hpack_free end
        to from "a=b;" "4001610162" goes
        to 0 hpack_limit  to 100 hpack_limit
        # (0, then 100; and what was in the table is gone)
        to from "a=b;" "203f454001610162" goes
        to from "a=b;" "be" goes
    end
end
