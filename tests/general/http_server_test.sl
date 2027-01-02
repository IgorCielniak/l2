# The HTTP server (stdlib/web/server.sl), asked over real connections.
import stdlib.sl
import web/server.sl
import process.sl
import test.sl

global the_port
global the_server_pid
global waiting              # the exchange that waits (/wait)
global gone                 # how many of these have ended

# ---------------------------------------------------------------------------
#  The server under test
# ---------------------------------------------------------------------------

# Waits until /wake, for as many milliseconds as the query says.
[* | x:HttpExchange] -> [*]
word wait_here
    let x:HttpExchange in
        x waiting!
        defer 0 waiting! 1 gone+! end
        x x x req_query parse_int drop http_wait if "woken" else http_stopping? if "ending" else "time" end end resp_write
    end
end

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/" streq if x "hello" resp_write ret end
            path "/peer" streq if x x req_peer resp_write ret end
            path "/echo" streq if x x req_body resp_write ret end
            path "/unread" streq if x "ok" resp_write ret end
            path "/none" streq if x 204 resp_status x "never seen" resp_write ret end
            path "/moved" streq if x "/there?a=b" resp_redirect ret end
            path "/split" streq if x "X-A" x req_query resp_header x "X-B" "a\r\nSet-Cookie: b" resp_header ret end
            path "/throw" streq if x "half" resp_write ENOENT neg throw end
            path "/late" streq if x "half" resp_write x resp_flush ENOENT neg throw end
            path "/slow" streq if 300 async_sleep_ms x "slow" resp_write ret end
            path "/wait" streq if x wait_here ret end
            path "/wake" streq if waiting @ if waiting @ http_wake end x "ok" resp_write ret end
            # (a wake that comes before the wait counts, once)
            path "/early" streq if x http_wake x wait_here x wait_here ret end
            path "/gone" streq if x resp_buffer gone @ strbuf_append_int drop ret end
            path "/hang" streq if 60000 async_sleep_ms ret end
            path "/count" streq if
                0 let n in
                    64 alloc let buf in
                        defer buf 64 free end
                        begin x buf 7 req_read dup 0 == if drop break end n+! again
                    end
                    x resp_buffer n strbuf_append_int drop
                end
                ret
            end
            path "/stream" streq if
                3 for x "abc" resp_write x resp_flush end x "end" resp_write
                ret
            end
            path "/big" streq if 3000 for x "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789" resp_write end ret end
            path "/file" streq if
                "/proc/self/exe\0" drop 0 0 syscall.open as Fd let f:Fd in
                    defer f close ignore end
                    x f 0 10 resp_file
                end
                ret
            end
            path "/short" streq if
                "/dev/null\0" drop 0 0 syscall.open as Fd let f:Fd in
                    defer f close ignore end
                    x f 0 10 resp_file
                end
                ret
            end
            404 http_refuse
        end
    end
end


[*, x:HttpExchange | status:int] -> [*]
word own_page
    let x:HttpExchange status in
        x "X-Own" "1" resp_header
        # (it has a handler's memory, also when no request could be read)
        x resp_buffer arena_current "own " arena_strdup strbuf_append status strbuf_append_int drop
        x req_query "bad" streq if EINVAL neg throw end
    end
end

# Starts a server in another process, with short times, set up by the word.
[* | more:ptr(HttpServer -> )] -> [*]
word serve
    http_server_new let more s:HttpServer in
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        1200 s.head_ms!  1200 s.idle_ms!  1200 s.move_ms!  1500 s.answer_ms!  2000 s.stop_ms!
        1000 s.body_most!
        s more call
        fork if "no fork" die end let pid in
            pid 0 == if
                # (it does not outlive its test: PR_SET_PDEATHSIG)
                1 SIGKILL 0 0 0 syscall.prctl drop
                # (what it says about errors is not the test's output)
                "/dev/null\0" drop 1 0 syscall.open 2 syscall.dup2 drop
                s http_run exit
            end
            pid the_server_pid!  0 told_to_end!
        end
    end
end

[* | s:HttpServer] -> [*]
word as_it_is drop end

# Tells it to end, once: a second signal could find it done with them already, and kill it.
global told_to_end
[*] -> [*]
word tell_to_end told_to_end @ not if 1 told_to_end! the_server_pid @ SIGTERM kill ignore end end

# Ends it: its exit code.
[*] -> [* | code:int]
word served
    # (0 would be this whole group of processes)
    the_server_pid @ 0 <= if -1 ret end
    tell_to_end
    the_server_pid @ wait_code
end

# ---------------------------------------------------------------------------
#  A client that sends what it likes
# ---------------------------------------------------------------------------

[*] -> [* | fd:Fd]
word connected
    INADDR_LOOPBACK the_port @ tcp_connect if "cannot connect" die end
end

# What comes until the server closes, or nothing for 5 s.
[* | fd:Fd] -> [* | text:str]
word heard
    1024 strbuf_new let fd:Fd sb in
        while fd 5000 sock_readable? do
            sb 65536 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 65536 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        end
        sb strbuf_detach
    end
end

[*, fd:Fd | text:str] -> [*]
word say sock_send_all ignore end

# One connection: sends the text and gives all of the answer.
[* | text:str] -> [* | answer:str]
word ask
    connected let text:str fd:Fd in
        defer fd sock_close end
        fd text say
        fd heard
    end
end

[*, answer:str | part:str] -> [* | n:int]
word times count_of end

# The answer starts with that status.
[*, answer:str | status:int] -> [*]
word status_is
    let answer:str status in
        answer.ptr 9 + 3 parse_int drop status assert=
    end
end

[*, answer:str | part:str] -> [*]
word has contains? assert-true end

# ---------------------------------------------------------------------------

suite "http server"
before-each &as_it_is serve end
after-each served 0 assert= end

test "an answer"
    "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask let got:str in
        got 200 status_is
        got "\r\nContent-Length: 5\r\n" has
        got "\r\nConnection: close\r\n" has
        got " GMT\r\n" has
        got "\r\n\r\nhello" ends_with? assert-true
    end
end

test "the client's address"
    "GET /peer HTTP/1.0\r\n\r\n" ask "\r\n\r\n127.0.0.1" ends_with? assert-true
end

test "requests sent before the first answer are all answered, in order"
    "POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 3\r\n\r\noneGET / HTTP/1.1\r\nHost: a\r\n\r\nPOST /echo HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n3\r\ntwo\r\n0\r\n\r\nGET /peer HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n"
    ask let got:str in
        got "HTTP/1.1 200 OK" times 4 assert=
        got "\r\n\r\noneHTTP/1.1" has
        got "\r\n\r\nhelloHTTP/1.1" has
        got "\r\n\r\ntwoHTTP/1.1" has
        got "\r\n\r\n127.0.0.1" ends_with? assert-true
    end
end

test "a request a byte at a time"
    connected let fd:Fd in
        defer fd sock_close end
        "GET /count HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n5\r\nabcde\r\nC\r\n0123456789ab\r\n0\r\n\r\n" let text:str in
            fd 1 tcp_nodelay ignore
            text.len for i in fd text.ptr i + 1 say 1 sleep_ms end
        end
        fd heard let got:str in got 200 status_is got "\r\n\r\n17" ends_with? assert-true end
    end
end

test-each "refused" ( "GET / HTTP/1.1\r\n\r\n" 400 ) ( "GET / HTTP/3.0\r\nHost: a\r\n\r\n" 505 ) ( "\x16\x03\x01\n" 400 )
    ( "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\nGET /peer HTTP/1.1\r\nHost: a\r\n\r\n" 400 )
    ( "POST /echo HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\nGET /peer HTTP/1.1\r\nHost: a\r\n\r\n" 400 )
    ( "POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 100000\r\n\r\n" 413 )
    let text:str want in
        # (one answer, and nothing behind it was taken for a request)
        text ask let got:str in
            got want status_is
            got "HTTP/1.1 " times 1 assert=
            got "\r\nConnection: close\r\n" has
        end
    end
end

test "a head that is too long"
    40000 strbuf_new let sb in
        defer sb strbuf_free end
        sb "GET / HTTP/1.1\r\nHost: a\r\nX: " strbuf_append drop
        20000 for sb 'x' strbuf_append_char drop end
        sb strbuf_str ask 431 status_is
        sb strbuf_reset "GET /" strbuf_append drop
        20000 for sb 'x' strbuf_append_char drop end
        sb strbuf_str ask 414 status_is
    end
end

test "a chunked body that is too long"
    20000 strbuf_new let sb in
        defer sb strbuf_free end
        sb "POST /echo HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n2000\r\n" strbuf_append drop
        8192 for sb 'x' strbuf_append_char drop end
        sb strbuf_str ask 413 status_is
    end
end

test "slow clients"
    "GET / HT" ask let got:str in got 408 status_is end
    "" ask "" assert-str=
    "POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 10\r\n\r\nabc" ask "" assert-str=
    "GET / HTTP/1.1\r\nHost: a\r\n\r\n" ask "\r\n\r\nhello" ends_with? assert-true
end

test "the head may take as long as it is allowed to, not a wait at each byte"
    connected let fd:Fd in
        defer fd sock_close end
        40 for i in fd "GET / HTTP/1.1 and so on, and on, and on, and on" drop i + 1 say 50 sleep_ms end
        fd heard 408 status_is
    end
end

test "a body a byte at a time ends as well, one that is slow and whole does not"
    connected let fd:Fd in
        defer fd sock_close end
        fd "POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 100\r\n\r\n" say
        0 let n in
            # (each of them comes in time)
            while n 100 < and-if fd 50 sock_readable? not end do fd "x" say 1 n+! end
            n 100 < assert-true
        end
    end
    connected let fd:Fd in
        defer fd sock_close end
        fd "POST /echo HTTP/1.1\r\nHost: a\r\nConnection: close\r\nContent-Length: 1000\r\n\r\n" say
        40 for fd "0123456789012345678901234" say 50 sleep_ms end
        fd heard 200 status_is
    end
end

test "a body the handler does not read"
    "POST /unread HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\nGET /GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask let got:str in
        got "HTTP/1.1 200 OK" times 2 assert=
        got "hello" ends_with? assert-true
    end
    "POST /unread HTTP/1.1\r\nHost: a\r\nContent-Length: 500000\r\n\r\nabc" ask let got:str in
        got 200 status_is
        got "HTTP/1.1 " times 1 assert=
    end
end

test "100-continue"
    connected let fd:Fd in
        defer fd sock_close end
        fd "POST /echo HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\nExpect: 100-continue\r\nConnection: close\r\n\r\n" say
        fd 5000 sock_readable? assert-true
        fd "hi" say
        fd heard let got:str in
            got "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\n" starts_with? assert-true
            got "\r\n\r\nhi" ends_with? assert-true
        end
    end
    "POST /unread HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\nExpect: 100-continue\r\n\r\n" ask let got:str in
        got 200 status_is got "Connection: close" has
    end
end

test "answers without a body"
    "HEAD / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask let got:str in
        got "Content-Length: 5\r\n" has got "\r\n\r\n" ends_with? assert-true
    end
    "HEAD /stream HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask "\r\n\r\n" ends_with? assert-true
    "HEAD /file HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask "\r\n\r\n" ends_with? assert-true
    "GET /none HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask let got:str in
        got 204 status_is got "\r\n\r\n" ends_with? assert-true got "Content-Length" contains? assert-false
    end
end

test "errors of the handler"
    "GET /nowhere HTTP/1.0\r\n\r\n" ask let got:str in got 404 status_is got "\r\n\r\n404 Not Found\n" ends_with? assert-true end
    "GET /throw HTTP/1.0\r\n\r\n" ask let got:str in got 500 status_is got "half" contains? assert-false end
    # (a part is out: the client sees that the rest is missing)
    "GET /late HTTP/1.1\r\nHost: a\r\n\r\n" ask let got:str in got "half\r\n" ends_with? assert-true end
    "GET /hang HTTP/1.1\r\nHost: a\r\n\r\n" ask "" assert-str=
end

test "no header can be made of what a client sent"
    "GET /split?a%0d%0ab HTTP/1.0\r\n\r\n" ask let got:str in got 500 status_is got "Set-Cookie" contains? assert-false end
end

test "somewhere else"
    "GET /moved HTTP/1.0\r\n\r\n" ask let got:str in got 303 status_is got "\r\nLocation: /there?a=b\r\n" has end
end

test "an answer in pieces"
    "GET /stream HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n" ask let got:str in
        got "\r\nTransfer-Encoding: chunked\r\n" has
        got "\r\n\r\n3\r\nabc\r\n3\r\nabc\r\n3\r\nabc\r\n3\r\nend\r\n0\r\n\r\n" ends_with? assert-true
    end
    "GET /stream HTTP/1.0\r\nConnection: keep-alive\r\n\r\n" ask let got:str in
        got "\r\nConnection: close\r\n" has
        got "\r\n\r\nabcabcabcend" ends_with? assert-true
    end
end

test "files"
    "GET /file HTTP/1.0\r\n\r\n" ask let got:str in got "Content-Length: 10\r\n" has got "\x7fELF" has end
    "GET /short HTTP/1.0\r\n\r\n" ask let got:str in got "\r\n\r\n" ends_with? assert-true end
end

test "a large answer, and a client that leaves in the middle of one"
    "GET /big HTTP/1.0\r\n\r\n" ask nip 300000 > assert-true
    20 for
        connected let fd:Fd in fd "GET /big HTTP/1.1\r\nHost: a\r\n\r\n" say fd sock_close end
    end
    "GET / HTTP/1.0\r\n\r\n" ask 200 status_is
end

test "an answer under way when the server is told to end"
    connected connected let slow:Fd idle:Fd in
        defer slow sock_close end
        defer idle sock_close end
        slow "GET /slow HTTP/1.1\r\nHost: a\r\n\r\n" say
        100 sleep_ms
        tell_to_end
        100 sleep_ms
        # (a connection that was there before, with its first request)
        idle "GET / HTTP/1.1\r\nHost: a\r\n\r\n" say
        idle heard "hello" ends_with? assert-true
        slow heard let got:str in got "slow" ends_with? assert-true got "Connection: close" has end
    end
end

test "a handler that waits: woken, its time over, its client gone, the server's end"
    connected let fd:Fd in
        defer fd sock_close end
        fd "GET /wait?5000 HTTP/1.0\r\n\r\n" say
        50 sleep_ms
        "GET /wake HTTP/1.0\r\n\r\n" ask 200 status_is
        fd heard "\r\nwoken" ends_with? assert-true
    end
    "GET /wait?150 HTTP/1.0\r\n\r\n" ask "\r\ntime" ends_with? assert-true
    # (longer than a handler may be silent otherwise)
    "GET /wait?1200 HTTP/1.0\r\n\r\n" ask "\r\ntime" ends_with? assert-true
    "GET /early?100 HTTP/1.0\r\n\r\n" ask "\r\nwokentime" ends_with? assert-true
    "GET /gone HTTP/1.0\r\n\r\n" ask "\r\n5" ends_with? assert-true
    connected let fd:Fd in
        fd "GET /wait?5000 HTTP/1.1\r\nHost: a\r\n\r\n" say
        50 sleep_ms
        fd sock_close
        50 sleep_ms
    end
    "GET /gone HTTP/1.0\r\n\r\n" ask "\r\n6" ends_with? assert-true
    connected let fd:Fd in
        defer fd sock_close end
        fd "GET /wait?5000 HTTP/1.0\r\n\r\n" say
        50 sleep_ms
        tell_to_end
        fd heard "\r\nending" ends_with? assert-true
    end
end

suite "http server's limits"

[* | s:HttpServer] -> [*]
word few_each let s:HttpServer in 2 s.per_address! end end

[* | s:HttpServer] -> [*]
word few let s:HttpServer in 2 s.connections! 5000 s.idle_ms! end end

[* | s:HttpServer] -> [*]
word own_pages let s:HttpServer in &own_page s.on_error! end end

test "connections from one address"
    &few_each serve
    connected connected let a:Fd b:Fd in
        100 sleep_ms
        "GET / HTTP/1.0\r\n\r\n" ask "" assert-str=
        a sock_close b sock_close
        100 sleep_ms
        "GET / HTTP/1.0\r\n\r\n" ask 200 status_is
    end
    served 0 assert=
end

[* | s:HttpServer] -> [*]
word seldom let s:HttpServer in 5 s.per_second! 3 s.at_once! end end

test "requests from one address over time"
    &seldom serve
    3 for i in "GET / HTTP/1.0\r\n\r\n" ask 200 status_is end
    "GET / HTTP/1.0\r\n\r\n" ask let s:str in s "\r\nRetry-After: 1\r\n" contains? assert-true s 429 status_is end
    # one more each 200 ms
    250 sleep_ms
    "GET / HTTP/1.0\r\n\r\n" ask 200 status_is
    "GET / HTTP/1.0\r\n\r\n" ask 429 status_is
    served 0 assert=
end

test "when all are taken, one between two requests makes room"
    &few serve
    connected connected let a:Fd b:Fd in
        a "GET / HTTP/1.1\r\nHost: a\r\n\r\n" say a 5000 sock_readable? assert-true
        b "GET /hang HTTP/1.1\r\nHost: a\r\n\r\n" say
        100 sleep_ms
        "GET / HTTP/1.0\r\n\r\n" ask 200 status_is
        a sock_close b sock_close
    end
    served 0 assert=
end

test "error pages of one's own"
    &own_pages serve
    "GET /x HTTP/1.0\r\n\r\n" ask let got:str in
        got 404 status_is got "X-Own: 1\r\n" has got "own 404" ends_with? assert-true
    end
    "GET /x?bad HTTP/1.0\r\n\r\n" ask let got:str in
        got 404 status_is got "404 Not Found\n" ends_with? assert-true
    end
    "BAD\r\n\r\n" ask "own 400" ends_with? assert-true
    served 0 assert=
end

test "no descriptor left for the signals that end it: it does not begin"
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &answer http_listen
        fork if "no fork" die end let pid in
            pid 0 == if
                "/dev/null\0" drop 1 0 syscall.open 2 syscall.dup2 drop
                # (0, 1, 2, the listener's and one more)
                3 2147483647 0 syscall.close_range drop
                16 halloc let most in most 5 ! most 8 + 5 ! 7 most syscall.setrlimit drop end
                s http_run exit
            end
            pid wait_code 1 assert=
        end
    end
end
