# web/server_tls.sl: the server of web/server.sl over TLS, asked by a TLS client.
import stdlib.sl
import web/server.sl
import web/server_tls.sl
import tls.sl
import process.sl
import test.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global the_port
global plain_port
global the_pid
global trusted

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/" streq if x x req_secure? if "secure" else "plain" end resp_write ret end
            path "/echo" streq if x x req_body resp_write ret end
            path "/big" streq if 50000 for x "0123456789" resp_write end ret end
            path "/stream" streq if 3 for x "abc" resp_write x resp_flush end ret end
            path "/file" streq if
                "/proc/self/exe\0" drop 0 0 syscall.open as Fd let f:Fd in
                    defer f close ignore end
                    x f 1 100000 resp_file
                end
                ret
            end
            404 http_refuse
        end
    end
end

[*] -> [*]
word serve
    http_server_new tls_server_ctx tls_client_ctx let s:HttpServer ctx client in
        ctx "localhost" tls_ctx_self_signed assert-true
        client ctx tls_ctx_trust_ctx assert-true
        client trusted!
        s "127.0.0.1" 0 ctx &answer https_listen_ctx let l:HttpListener in
            l http_listener_open 0 assert=  l http_listener_port the_port!
        end
        s "127.0.0.1" 0 &http_to_https http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=  l http_listener_port plain_port!
        end
        500 s.head_ms!  500 s.idle_ms!
        fork if "no fork" die end let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                s http_run exit
            end
            pid the_pid!
        end
    end
end

[*] -> [* | code:int]
word served the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code end

[* | port:int] -> [* | fd:Fd]
word connected INADDR_LOOPBACK swap tcp_connect if "cannot connect" die end end

# All that comes for the text, over TLS; `clean` when the server said goodbye.
[* | text:str] -> [*, answer:str | clean:bool]
word ask
    the_port @ connected 4096 strbuf_new let text:str fd:Fd sb in
        defer fd sock_close end
        fd 3000 sock_set_timeout ignore
        trusted @ as ptr fd "localhost" tls_connect 0 assert= let ssl in
            defer ssl tls_free end
            ssl text tls_write_all 0 assert=
            begin
                sb 16384 strbuf_reserve drop
                ssl sb strbuf_data sb strbuf_len + 16384 tls_read either
                dup 0 <= if sb strbuf_detach rot 0 == ret end
                sb 8 + swap +!
            again
        end
    end
end

suite "https"
before-each serve end
after-each served 0 assert= end

test "answers, and a goodbye"
    "GET / HTTP/1.1\r\nHost: a\r\n\r\nPOST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\nConnection: close\r\n\r\nhi" ask let got:str clean in
        got "HTTP/1.1 200 OK" count_of 2 assert=
        got "\r\n\r\nsecureHTTP" contains? assert-true
        got "\r\n\r\nhi" ends_with? assert-true
        clean assert-true
    end
end

test "large answers, answers in pieces, files"
    "GET /big HTTP/1.0\r\n\r\n" ask assert-true nip 500000 > assert-true
    "GET /stream HTTP/1.0\r\n\r\n" ask assert-true "\r\n\r\nabcabcabc" ends_with? assert-true
    "GET /file HTTP/1.0\r\n\r\n" ask assert-true 2dup "\r\n\r\nELF" contains? assert-true nip 100000 > assert-true
end

test "a request that is refused is told so"
    "nonsense\r\n\r\n" ask let got:str clean in got "HTTP/1.1 400 " starts_with? assert-true clean assert-true end
end

test "clients that speak no TLS, or nothing"
    the_port @ connected the_port @ connected 64 alloc let a:Fd b:Fd buf in
        a "GET / HTTP/1.0\r\n\r\n" sock_send_all ignore
        a 1000 sock_readable? assert-true
        # (the one that says nothing has its time, then it is over)
        b 100 sock_readable? assert-false
        b 1000 sock_readable? assert-true
        b buf 64 syscall.read 0 assert=
        a sock_close b sock_close
        buf 64 free
    end
    "GET / HTTP/1.0\r\n\r\n" ask assert-true "secure" ends_with? assert-true
end

# The Location header for a request to the plain port.
[*, host:str | target:str] -> [* | where:str]
word sent_to
    plain_port @ connected 1024 strbuf_new let host:str target:str fd:Fd sb in
        defer fd sock_close end
        sb "GET " strbuf_append target strbuf_append " HTTP/1.1\r\nHost: " strbuf_append host strbuf_append
        "\r\nConnection: close\r\n\r\n" strbuf_append strbuf_str let q:str in fd q sock_send_all ignore end
        sb strbuf_reset drop
        begin
            fd sb strbuf_data sb strbuf_len + 512 syscall.read dup 0 <= if drop break end
            sb 8 + swap +!
        again
        sb strbuf_str "Location: " str_cut_at
    end
end

# What follows the part, to the end of its line.
[*, text:str | part:str] -> [* | rest:str]
word str_cut_at
    let text:str part:str in
        text part index_of let at in
            at 0 < if "" ret end
            text.ptr at + part.len + text.len at - part.len - '\r' str_cut drop 2drop
        end
    end
end

test-each "http goes to https" ( "a.dev" "/x/y?z=1" "https://a.dev/x/y?z=1" ) ( "a.dev:80" "/" "https://a.dev/" )
    ( "[::1]:80" "/" "https://[::1]/" ) ( "[::1]" "/q" "https://[::1]/q" )
    let host:str target:str want:str in host target sent_to want assert-str= end
end
