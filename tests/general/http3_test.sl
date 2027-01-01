# HTTP/3 (stdlib/web/http3.sl) over real connections: a client that sends frames as it likes, see
# import_helpers/http3_client.sl.
import stdlib.sl
import web/server.sl
import web/http2.sl
import web/http3.sl
import web/server_tls.sl
import tls.sl
import process.sl
import ./import_helpers/http3_client.sl
import ./import_helpers/free_port.sl
import test.sl

global the_pid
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
    http_server_new tls_server_ctx let s:HttpServer ctx in
        s http3_serve
        ctx "localhost" tls_ctx_self_signed assert-true
        # (one that the kernel gives for TCP may be another test's for UDP)
        22000 free_port the_port!
        s "127.0.0.1" the_port @ ctx &answer https_listen_ctx let l:HttpListener in
            l http_listener_open 0 assert=
            # (the one over UDP: a packet that comes before the server runs waits there)
            l.next@ http_listener_open 0 assert=
        end
        # (long enough for a busy machine: each of them is waited for in one test only)
        3000 s.head_ms!  4500 s.idle_ms!  600 s.move_ms!  1000 s.answer_ms!  2000 s.stop_ms!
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

suite "http/3"
before-each serve end
after-each served 0 assert= end

test-each "an answer"
    ( "0 1 1 @GET /" "0=200 0+hello 0." )
    ( "0 1 1 @HEAD /" "0=200 0." )
    ( "0 1 1 @GET /none" "0=204 0." )
    ( "0 1 1 @GET /nowhere" "0=404 0+404 Not Found\n 0." )
    ( "0 1 1 @GET /headers" "0=200 set-cookie x-two 0." )
    ( "0 1 1 @GET /said cookie=a cookie=b" "0=200 0+a.dev a; b 0." )
    ( "0 1 1 @GET /stream" "0=200 0+abc 0+abc 0+abc 0+end 0." )
    ( "0 0 1 @POST /echo;0 0 0 =ab;0 1 0 =cd" "0=200 0+abcd 0." )
    ( "0 0 1 @POST /echo content-length=4;0 0 0 =ab;0 1 0 =cd" "0=200 0+abcd 0." )
    ( "0 0 1 @POST /echo;0 0 0 =ab;0 1 1 #00002161026162" "0=200 0+ab 0." )
    ( "0 0 1 @POST /unread" "0=200 0+ok 0." )
    ( "0 0 33 =what;0 1 1 @GET /" "0=200 0+hello 0." )
    ( "0 1 1 @GET /slow;4 1 1 @GET /" "4=200 4+hello 4. 0=200 0+slow 0." )
    ( "6 0 - #21;10 0 - #02;14 0 - #03;0 1 1 @GET /" "0=200 0+hello 0." )
    ( "2 0 7 #00;2 0 13 #05;2 0 13 #05;2 0 64 =new;0 1 1 @GET /" "0=200 0+hello 0." )
    let lines:str want:str in lines asked want told_is end
end

test "an answer that goes wrong when it has begun is cut off"
    "0 1 1 @GET /late" asked let got:str in got "0!2" ends_with? assert-true got str_free end
end

test "a client that waits for \"100 Continue\" is told to go on"
    client_new let c:Client in
        defer c client_free end
        c "2 0 - #000400;0 0 1 @POST /echo expect=100-continue" frames
        c "0=100" 500 listen
        c "0 1 0 =cd" frames
        c "0." 500 listen
        c.told@ strbuf_str "0=100 0=200 0+cd 0." assert-str=
    end
end

test-each "a request that is none ends alone"
    ( "x-a=b connection=close" 1 )  ( "transfer-encoding=chunked" 1 )  ( "te=gzip" 1 )  ( "Upper=1" 1 )
    ( ":path=/" 1 )  ( ":status=200" 1 )  ( "host=b.dev" 1 )  ( "content-length=5" 1 )
    ( "te=trailers" 0 )  ( "host=a.dev" 0 )
    let headers:str wrong in
        128 strbuf_new "0 1 1 @GET / " strbuf_append headers strbuf_append ";4 1 1 @GET /" strbuf_append let lines in
            lines strbuf_str asked let got:str in
                got "4=200 4+hello 4." contains? assert-true
                got "0!14" contains? wrong assert=
                got "0=200" contains? wrong not assert=
                got "closed" contains? assert-false
                got str_free
            end
            lines strbuf_free
        end
    end
end

# (a body that is not as long as was said; one that ends before its head; one given up)
test-each "a request that goes wrong later"
    ( "0 0 1 @POST /echo content-length=4;0 1 0 =abcde" "0!14" )
    ( "0 0 1 @POST /echo content-length=4;0 1 0 =abc" "0!14" )
    ( "0 1 33 =what" "0!13" )
    ( "0 0 1 @POST /echo;0 1 1 #0000510130" "0!14" )
    # (one that does not say whom it asks)
    ( "0 1 1 #0000d1d7c1" "0!14" )
    let lines:str want:str in lines asked want told_is end
end

test-each "a mistake of the client ends the connection"
    # (frames where they may not be, and ones that end too early)
    ( "0 0 0 =x" 5 )  ( "0 0 4 =x" 5 )  ( "0 0 7 #00" 5 )  ( "0 0 5 #00" 5 )  ( "0 0 2 =x" 5 )  ( "0 0 13 #00" 5 )
    ( "0 0 1 @POST /echo;0 0 1 #0000;0 0 0 =x" 5 )  ( "0 0 1 @POST /echo;0 0 3 #00" 5 )
    ( "0 1 - #0110" 6 )  ( "0 1 - #01" 6 )  ( "0 0 1 @POST /echo;0 1 - #000561" 6 )
    # (the control stream: settings first and once, never closed, only one)
    ( "2 0 4 #" 5 )  ( "2 0 0 =x" 5 )  ( "2 0 1 =x" 5 )  ( "2 0 6 #00" 5 )  ( "2 1 33 =x" 4 )
    ( "6 0 - #00" 3 )  ( "6 0 - #02;10 0 - #02" 3 )  ( "6 0 - #01" 3 )  ( "6 1 - #02" 4 )  ( "6 1 - #03" 4 )
    ( "2 0 7 #" 6 )  ( "!2 0 - #00070100" 10 )  ( "!2 0 - #00210100" 10 )
    ( "!2 0 - #0004020200" 9 )  ( "!2 0 - #0004020000" 9 )  ( "!2 0 - #00040406000600" 9 )  ( "!2 0 - #00040106" 6 )
    ( "!2 0 - #000406404000404000" 9 )  ( "2 0 - #07c000000040000000" 7 )
    ( "2 0 7 #04;2 0 7 #08" 8 )  ( "2 0 13 #04;2 0 13 #03" 8 )  ( "2 0 3 #00" 8 )  ( "2 0 7 #40;2 0 33 =x" 6 )
    # (heads that are not packed right, and tables that are not there)
    ( "0 1 1 #ffffff" 256 )  ( "0 1 1 #000080" 256 )  ( "0 1 1 #0000ff40" 256 )  ( "0 1 1 #0200d1" 256 )
    ( "6 0 - #0220" -1 )  ( "6 0 - #0221" 257 )  ( "6 0 - #023f00" 257 )  ( "6 1 - #023f" 4 )  ( "6 0 - #02c00130" 257 )  ( "6 0 - #0380" 258 )  ( "6 0 - #0301" 258 )  ( "6 0 - #0340" -1 )
    # (much that does nothing)
    ( "0 0 1 @POST /echo;2000* 0 0 0" 7 )  ( "2000* 2 0 33" 7 )
    let lines:str why in
        why 0 < if lines asked "" told_is ret end
        lines 5000 asked_for let got:str in
            64 strbuf_new "closed " strbuf_append why strbuf_append_int let want in
                got want strbuf_str ends_with? not if got want strbuf_str assert-str= end
                want strbuf_free
            end
            got str_free
        end
    end
end

test "requests asked and given up at once are too many before long"
    client_new let c:Client in
        defer c client_free end
        c "2 0 - #000400" frames
        400 for i in
            c.over@ if break end
            64 strbuf_new i 4 * strbuf_append_int " 2 1 @GET /hang" strbuf_append let sb in c sb strbuf_str frames sb strbuf_free end
            i 20 % 0 == if c "" 2 listen end
        end
        c "closed" 5000 listen
        c.told@ strbuf_str "closed 7" ends_with? assert-true
    end
end

test "a hundred requests at once"
    client_new let c:Client in
        defer c client_free end
        c "2 0 - #000400" frames
        100 for i in
            64 strbuf_new i 4 * strbuf_append_int " 1 1 @GET /slow" strbuf_append let sb in c sb strbuf_str frames sb strbuf_free end
        end
        c "396." 5000 listen
        c "" 100 listen
        c.told@ strbuf_str "+slow" count_of 100 assert=
    end
end

test "a client that does not read its answer loses it, not the others"
    client_new let c:Client in
        defer c client_free end
        1 c.quiet!
        1 c.deaf!
        c "2 0 - #000400;0 1 1 @GET /big" frames
        c "" 3000 listen
        c "4 1 1 @GET /" frames
        c "" 100 listen
        0 c.deaf!
        c "4." 5000 listen
        c "0!12" 5000 listen
        c.told@ strbuf_str "0!12" contains? assert-true
        c.told@ strbuf_str "4." contains? assert-true
        c.told@ strbuf_str "0." contains? assert-false
    end
end

test "a large body, taken as it is read, and a large answer"
    client_new 1048576 halloc let c:Client block in
        defer block hfree c client_free end
        block 1048576 'x' memset
        c "2 0 - #000400;0 0 1 @POST /count" frames
        c 0 stream_of assert-found let s:Stream in
            64 strbuf_new 0 number+ 1048576 number+ let sb in c s sb strbuf_str 0 send_all sb strbuf_free end
            c s block 1048576 1 send_all
        end
        c "0." 2000 listen
        c.told@ strbuf_str "0=200 0+1048576 0." assert-str=
        # (one that is larger than req_body takes)
        c "4 0 1 @POST /echo" frames
        c 4 stream_of assert-found let s:Stream in
            64 strbuf_new 0 number+ 700000 number+ let sb in c s sb strbuf_str 0 send_all sb strbuf_free end
            c s block 700000 1 send_all
        end
        c "4." 2000 listen
        c.told@ strbuf_str "4=413" contains? assert-true
        1 c.quiet! 0 c.bytes!
        c "8 1 1 @GET /big" frames
        c "8." 2000 listen
        c.bytes@ 1000000 assert=
        c "12 1 1 @GET /file" frames
        c "12." 2000 listen
        c.bytes@ 1100000 assert=
    end
end

test "one that waits is woken by another, and ends when its client goes"
    client_new let c:Client in
        defer c client_free end
        c "2 0 - #000400;0 1 1 @GET /wait" frames
        c "" 50 listen
        c "4 1 1 @GET /wake" frames
        c "0." 5000 listen
        c.told@ strbuf_str "0=200 0+woken 0." contains? assert-true
        c "8 1 1 @GET /wait" frames
        c "" 50 listen
        c 8 stream_of assert-found let s:Stream in 268 let code in s.ssl@ &code 8 SSL_stream_reset drop end s.ssl@ SSL_free c s stream_drop end
        c "" 50 listen
        c.told@ strbuf_reset c.told!
        c "12 1 1 @GET /gone" frames
        c "12." 5000 listen
        c.told@ strbuf_str "12=200 12+2 12." assert-str=
        c "16 1 1 @GET /wait" frames
        c "" 50 listen
    end
    50 1000000 * sleep_ns
    "0 1 1 @GET /gone" asked "0=200 0+3 0." told_is
end

test "a connection with nothing to do is closed, and a head that does not end"
    "0 1 1 @GET /" 10000 asked_for "0=200 0+hello 0. closed 0" told_is
    client_new let c:Client in
        defer c client_free end
        c "0 0 - #0140" frames
        c "0!12" 10000 listen
        c.told@ strbuf_str "0!12" contains? assert-true
    end
end

test "the server ends: what was asked is answered, and what comes in the next second"
    client_new let c:Client in
        defer c client_free end
        c "2 0 - #000400;0 1 1 @GET /slow" frames
        c "" 50 listen
        the_pid @ as Pid SIGTERM kill ignore
        c "leaving" 5000 listen
        c "4 1 1 @GET /" frames
        c "closed" 5000 listen
        c.told@ strbuf_str let got:str in
            got "0=200 0+slow 0." contains? assert-true
            got "4=200 4+hello 4." contains? assert-true
            got "leaving" count_of 2 assert=
            got " closed 0" ends_with? assert-true
        end
    end
end

test "who comes over TCP is told where HTTP/3 is"
    INADDR_LOOPBACK the_port @ tcp_connect 0 assert= tls_client_ctx let fd:Fd ctx in
        defer ctx tls_ctx_free fd sock_close end
        ctx 0 tls_ctx_verify
        ctx fd "localhost" tls_new_client 4096 halloc let ssl buf in
            defer ssl tls_free buf hfree end
            ssl tls_handshake 0 assert=
            ssl "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" tls_write_all 0 assert=
            64 strbuf_new "\r\nAlt-Svc: h3=\":" strbuf_append the_port @ strbuf_append_int "\"; ma=86400\r\n" strbuf_append let want in
                buf ssl buf 4096 tls_read ignore want strbuf_str contains? assert-true
                want strbuf_free
            end
        end
    end
end
