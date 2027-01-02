# web/client_tls.sl: requests over TLS and without, with headers, to web/server.sl in a child.
import stdlib.sl
import web/server.sl
import web/server_tls.sl
import tls.sl
import web/client_tls.sl
import process.sl
import fmt.sl
import test.sl

global the_port
global plain_port
global the_pid

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/who" streq if x x "Authorization" req_field drop resp_write x req_secure? if x " safe" resp_write end ret end
            path "/echo" streq if x x req_method resp_write x " " resp_write x x req_body resp_write ret end
            path "/big" streq if 50000 for x "0123456789" resp_write end ret end
            path "/pieces" streq if 3 for x "abc" resp_write x resp_flush end ret end
            path "/late" streq if 100 async_sleep_ms x "late" resp_write ret end
            path "/never" streq if 2000 async_sleep_ms ret end
            # (a file that is shorter than was said: the connection is cut)
            path "/cut" streq if
                "/proc/self/exe\0" drop O_CLOEXEC 0 syscall.open as Fd let f:Fd in
                    defer f close ignore end
                    x f 0 1000000000 resp_file
                end
            end
            404 http_refuse
        end
    end
end

[* | sig:int] -> [*]
word tick drop end
callback void tick(int sig)

# SIGALRM each so many microseconds, 0: no more.
[* | us:int] -> [*]
word ticks_every
    32 alloc let us it in
        it 0 ! it 8 + us ! it 16 + 0 ! it 24 + us !
        0 it 0 syscall.setitimer drop
        it 32 free
    end
end

# The error of a request that is never answered is there in time.
[* | url:str] -> [*]
word gives_up
    monotonic_ns let url:str from in
        "GET" url "" "" 200 https_ask nip 0 assert!=
        monotonic_ns from - 1000000 / dup 199 assert>= 1900 assert<
    end
end

[*] -> [*]
word serve
    http_server_new tls_server_ctx let s:HttpServer ctx in
        600 s.https_only_s!
        ctx "localhost" tls_ctx_self_signed assert-true
        https_ctx ctx tls_ctx_trust_ctx assert-true
        s "127.0.0.1" 0 ctx &answer https_listen_ctx let l:HttpListener in l http_listener_open 0 assert= l http_listener_port the_port! end
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in l http_listener_open 0 assert= l http_listener_port plain_port! end
        fork if "no fork" die end let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid the_pid!
        end
    end
end

[*] -> [*]
word served the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code 0 assert= end

# The address of a path there; it is not freed.
[* | path:str] -> [* | url:str]
word safe let p:str in the_port @ p "https://localhost:%d%s" sprintf end end
[* | path:str] -> [* | url:str]
word open_ let p:str in plain_port @ p "http://localhost:%d%s" sprintf end end

suite "https"
before-each serve end
after-each served end

test "headers and bodies, safe and in the open"
    "GET" "/who" safe "Authorization: Bearer x\r\n" "" 3000 https_ask 0 assert= assert-found let r in
        r http_resp_status 200 assert= r http_resp_body "Bearer x safe" assert-str= r http_resp_free
    end
    "GET" "/who" open_ "Authorization: Bearer x\r\n" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_body "Bearer x" assert-str= r http_resp_free end
    # (a browser is told to come by https from now on, where it did)
    "GET" "/who" safe "" "" 3000 https_ask 0 assert= assert-found let r in r "Strict-Transport-Security" http_resp_header assert-true "max-age=600" assert-str= r http_resp_free end
    "GET" "/who" open_ "" "" 3000 https_ask 0 assert= assert-found let r in r "Strict-Transport-Security" http_resp_header assert-false 2drop r http_resp_free end
    "POST" "/echo" safe "" "hello" 3000 https_ask 0 assert= assert-found let r in r http_resp_body "POST hello" assert-str= r http_resp_free end
    # (one without a body says so)
    "POST" "/echo" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_status 200 assert= r http_resp_body "POST " assert-str= r http_resp_free end
    "GET" "/nothing" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_status 404 assert= r http_resp_free end
end

test "long answers and ones in pieces"
    "GET" "/big" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_body nip 500000 assert= r http_resp_free end
    "GET" "/pieces" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_body "abcabcabc" assert-str= r http_resp_free end
end

test "signals break off no request, and its time limit holds"
    SIGALRM tick.cb signal_handle ignore
    5000 ticks_every
    "GET" "/late" open_ "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_body "late" assert-str= r http_resp_free end
    "GET" "/late" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_body "late" assert-str= r http_resp_free end
    "/never" open_ gives_up
    "/never" safe gives_up
    0 ticks_every
end

test "one over TLS that is cut is an error, the head of one that has no body none"
    "GET" "/cut" safe "" "" 3000 https_ask nip ECONNRESET neg assert=
    "HEAD" "/big" safe "" "" 3000 https_ask 0 assert= assert-found let r in r http_resp_status 200 assert= r http_resp_body nip 0 assert= r http_resp_free end
end

test "what does not work is told"
    # (the certificate is for localhost)
    "GET" the_port @ "https://127.0.0.1:%d/" sprintf "" "" 3000 https_ask nip let e in
        e E_HTTPS_TLS assert= e https_error "certificate" assert-contains
    end
    "GET" plain_port @ "https://localhost:%d/" sprintf "" "" 3000 https_ask nip E_HTTPS_TLS assert=
    "GET" "ftp://localhost/" "" "" 3000 https_ask nip EPROTONOSUPPORT neg assert=
    "GET" "http://127.0.0.1:1/" "" "" 3000 https_ask nip ECONNREFUSED neg assert=
    "GET" "nothing" "" "" 3000 https_ask nip 0 assert<
end

test "a program that calls only what the whole net can have"
    &sockaddr_public? http_only_to
    # (the server is there, by either name of this machine)
    "GET" "/who" safe "" "" 3000 https_ask nip let e in e E_HTTP_REACH assert= e https_error "may not be called" assert-contains end
    "GET" "/who" open_ "" "" 3000 https_ask nip E_HTTP_REACH assert=
    "GET" plain_port @ "http://127.0.0.1:%d/" sprintf "" "" 3000 https_ask nip E_HTTP_REACH assert=
    "GET" plain_port @ "http://[::ffff:127.0.0.1]:%d/" sprintf "" "" 3000 https_ask nip E_HTTP_REACH assert=
    "GET" plain_port @ "http://127.1:%d/" sprintf "" "" 3000 https_ask nip 0 assert!=
    0 as ptr http_only_to
    "GET" "/who" open_ "" "" 3000 https_ask 0 assert= assert-found http_resp_free
end

suite "https client"

# A server that gives each client the text, and closes, or not.
[*, text:str | stays:bool] -> [*, port:int | pid:Pid]
word says
    INADDR_LOOPBACK 0 16 tcp_listen 0 assert= let text:str stays l:Fd in
        l sock_local_port ignore
        fork if "no fork" die end let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                4096 alloc let buf in
                    begin
                        l tcp_accept ignore let c:Fd in
                            c buf 4096 syscall.read drop
                            c text sock_send_all ignore
                            stays not if c sock_close end
                        end
                    again
                end
            end
            l sock_close
            pid
        end
    end
end

# How the request for such an answer ends, and how long its body is.
[*, text:str | stays:bool] -> [*, n:int | err:Err]
word answered_with
    says let port pid in
        "GET" port "http://127.0.0.1:%d/" sprintf "" "" 400 https_ask
        pid SIGKILL kill ignore pid wait_code ignore
        dup if nip 0 swap ret end
        over http_resp_body nip rot http_resp_free swap
    end
end

test-each "an answer that breaks off is an error, and one that is whole need not end"
    ( "Content-Length: 9\r\n\r\nhello" 0 0 -104 )
    ( "Transfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n9\r\nwor" 0 0 -104 )
    ( "Transfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n" 0 0 -104 )
    ( "Content-Le" 0 0 -104 )
    ( "\r\nhello" 0 5 0 )
    ( "Content-Length: 9\r\n\r\nhello" 1 0 -11 )
    ( "\r\nhello" 1 0 -11 )
    ( "Content-Length: 5\r\n\r\nhello" 1 5 0 )
    ( "Transfer-Encoding: chunked\r\n\r\n7\r\nhello\r\n\r\n0\r\n\r\n" 1 7 0 )
    let rest:str stays want_n want in
        "HTTP/1.1 200 OK\r\n" rest str_cat let text:str in
            text stays answered_with let n err in n want_n assert= err want assert= end
            text str_free
        end
    end
end

test-each "what only announces an answer is passed over"
    ( "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello" 1 5 0 )
    ( "HTTP/1.1 103 Early Hints\r\nLink: </a.css>\r\n\r\nHTTP/1.1 102 Processing\r\n\r\nHTTP/1.1 200 OK\r\n\r\nhello" 0 5 0 )
    ( "HTTP/1.1 103 Early Hints\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nhello" 0 0 -104 )
    ( "HTTP/1.1 100 Continue\r\n\r\n" 0 0 -71 )
    ( "HTTP/1.1 100 Conti" 0 0 -104 )
    ( "HTTP/1.1 100 Continue\r\n\r\n" 1 0 -11 )
    let text:str stays want_n want in
        text stays answered_with let n err in n want_n assert= err want assert= end
    end
end

test "a host that does not take the connection is waited for no longer than said"
    INADDR_LOOPBACK 0 0 tcp_listen 0 assert= let l:Fd in
        defer l sock_close end
        l sock_local_port ignore let port in
            SOCKADDR_SIZE halloc let sa in
                sa "127.0.0.1" port sockaddr_ip! assert-true
                # (more than wait to be taken: the kernel says nothing to the next ones)
                4 for AF_INET SOCK_STREAM sock_open 0 assert= let fd in fd set_nonblocking ignore fd sa sock_connect ignore end end
                sa hfree
            end
            monotonic_ns let from in
                "GET" port "http://127.0.0.1:%d/" sprintf "" "" 300 https_ask nip ETIMEDOUT neg assert=
                monotonic_ns from - 1000000 / dup 299 assert>= 2000 assert<
            end
        end
    end
end
