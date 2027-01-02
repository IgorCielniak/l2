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
