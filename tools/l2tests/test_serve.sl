# examples/serve, the file server: its own unit tests (the words with
# `test` after them, run by the test plugin), and the program driven over
# real sockets: what it answers, what it must never hand out, and clients
# that are slow, silent, too many or gone.
#
#   tools/l2tests/run.sh tools/l2tests/test_serve.sl

import ./support.sl
import net.sl
import poll.sl
import time.sl
import core/linux.sl

global g_pid
global g_out
global g_port

# ---------------------------------------------------------------------------
#  The server under test and its directory
# ---------------------------------------------------------------------------

# examples/serve built with the flags (split at spaces).
[*, flags:ptr | flags_len:int] -> [*, exe:ptr | exe_len:int]
word build-serve
    "serve" scratch-path
    let f fn e en in
        compiler-path cmd_new "examples/serve/serve.sl" root-path cmd_arg "--no-cache" cmd_arg
        f fn args "-o" cmd_arg e en cmd_arg target-env 300000 cmd_timeout run
        code 0 != if "the build failed:\n" out+err str_cat fail-test end
        e en
    end
end

# A symbolic link in the scratch directory.
[*, to:ptr, to_len:int, name:ptr | name_len:int] -> [*]
word link
    scratch-path drop -rot str_copy drop swap syscall.symlink 0 assert=
end

# The served directory, www, with a neighbour it must not reach (made once
# in a test).
[*] -> [*, dir:ptr | dir_len:int]
word site
    "www" scratch-path is_dir? if "www" scratch-path ret end
    "secret.txt" "secret\n" write-scratch 2drop
    "www/sub/deep" scratch-path mkdir_p 0 assert=
    "www/site" scratch-path mkdir_p 0 assert=
    "www/.git" scratch-path mkdir_p 0 assert=
    "www/a.txt" "0123456789" write-scratch 2drop
    "www/.git/config" "hidden\n" write-scratch 2drop
    "www/.env" "hidden\n" write-scratch 2drop
    "www/site/index.html" "<h1>index</h1>" write-scratch 2drop
    "www/<b>&\"'.txt" "odd\n" write-scratch 2drop
    "www/sp ace?#%.txt" "space\n" write-scratch 2drop
    "www/a:b" "colon\n" write-scratch 2drop
    "a.txt" "www/inside" link
    "../a.txt" "www/sub/up-inside" link
    "../secret.txt" "www/outside" link
    "../../secret.txt" "www/sub/outside" link
    "secret.txt" scratch-path "www/absolute" link
    ".." "www/parent" link
    "/etc" "www/etc" link
    "www" scratch-path
end

# The next line from the descriptor (10 seconds at most), a new string.
[* | fd:Fd] -> [*, addr:ptr | len:int]
word line-of
    64 strbuf_new 8 alloc
    let fd sb b in
        begin
            fd POLLIN 10000 wait_fd ignore not if break end
            fd b 1 read ignore not if break end
            b u8@ 10 == if break end
            sb b u8@ strbuf_append_char drop
        again
        b 8 free
        sb strbuf_detach
    end
end

# Starts the server on a free port with the options and the scratch
# directory's www.
[*, exe:ptr, exe_len:int, options:ptr | options_len:int] -> [*]
word serving
    let e en o on in
        site
        let d dn in
            open_pipe 0 assert=
            let r w in
                e en cmd_new "-p" cmd_arg "0" cmd_arg o on args d dn cmd_arg -1 w 2 _cmd_fork3
                0 assert= g_pid! w close ignore r g_out!
            end
            g_out @ line-of
            let l ln in
                l ln "serving " assert-starts-with
                l ln "/ (Ctrl-C ends)" assert-ends-with
                l ln ":" last_index_of 1 +
                l over + swap ln swap - "/" index_of
                l ln ":" last_index_of 1 + l + swap parse_int assert-true g_port!
            end
        end
    end
end

# The server's wait status, or -1 when it still runs after ms.
[* | ms:int] -> [* | status:int]
word wait-end
    1000000 * monotonic_ns +
    let dl in
        begin
            g_pid @ WNOHANG waitpid ignore
            over g_pid @ == if nip ret end
            2drop
            monotonic_ns dl >= if -1 ret end
            5 sleep_ms
        again
    end
end

# What the server wrote until its end.
[*] -> [*, addr:ptr | len:int]
word rest-of-output g_out @ fd_read_all ignore g_out @ close ignore end

# Ends the server as Ctrl-C does: it exits with 0.  Its log.
[*] -> [*, log:ptr | log_len:int]
word end-server
    g_pid @ SIGINT kill ignore
    5000 wait-end
    dup -1 == if g_pid @ SIGKILL kill ignore end
    0 assert=
    rest-of-output
end

# ---------------------------------------------------------------------------
#  Requests
# ---------------------------------------------------------------------------

[*] -> [* | fd:Fd]
word connect-to-it
    INADDR_LOOPBACK g_port @ tcp_connect 0 assert=
    dup 15000 sock_set_timeout ignore
end

[*, fd:Fd, text:ptr | text_len:int] -> [*]
word say sock_send_all ignore end

# Everything until the server closes the connection.
[* | fd:Fd] -> [*, addr:ptr | len:int]
word rest dup fd_read_all ignore rot sock_close end

# The answer to a request: its first line, and lines more of its own.
[*, request:ptr | request_len:int] -> [*, addr:ptr | len:int]
word ask
    let q qn in
        connect-to-it
        dup q qn "\r\nHost: x\r\n\r\n" str_cat say rest
    end
end

[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word get "GET " 2swap str_cat " HTTP/1.1" str_cat ask end

[*, addr:ptr | len:int] -> [* | status:int]
word status-of 12 < if drop 0 else 9 + 3 parse_int drop end end

[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word body-of
    let a n in
        a n "\r\n\r\n" index_of dup 0 < if drop "" ret end
        4 + n over - swap a + swap
    end
end

# "PATH: STATUS".  (A check of it says which path failed, and the test goes on
# to where it ends the server, as fail-test would not.)
[*, path:ptr, path_len:int | status:int] -> [*, addr:ptr | len:int]
word answered int>s ": " 2swap str_cat str_cat end

# GET of the path is answered with the status and the body.
[*, path:ptr, path_len:int, status:int, body:ptr | body_len:int] -> [*]
word gives
    let p pn st b bn in
        p pn get
        let a n in
            p pn a n status-of answered p pn st answered assert-str=
            a n body-of b bn assert-str=
        end
    end
end

# GET of the path is refused, with nothing of the neighbour's in it.
[*, path:ptr, path_len:int | status:int] -> [*]
word refused
    let p pn st in
        p pn get
        let a n in
            p pn a n status-of answered p pn st answered assert-str=
            a n "secret" assert-not-contains
            a n "root:" assert-not-contains
            a n "hidden" assert-not-contains
        end
    end
end

# ---------------------------------------------------------------------------
#  Tests
# ---------------------------------------------------------------------------

@timeout 300000
test-each "its own tests" ( "-p test -O0" ) ( "-p test -O3" ) ( "-p test --check-memory" )
    build-serve cmd_new 60000 cmd_timeout run
    code 0 assert=
    out " passed" assert-contains
    out "failed" assert-not-contains
end

@timeout 300000
test-each "files, parts of files and directories" ( "-O0" ) ( "-O3" ) ( "--debug" ) ( "--check-memory" )
    build-serve "" serving

    "/a.txt" get
    let a n in
        a n "HTTP/1.1 200 OK\r\n" assert-starts-with
        a n "\r\nContent-Type: text/plain; charset=utf-8\r\n" assert-contains
        a n "\r\nContent-Length: 10\r\n" assert-contains
        a n "\r\nX-Content-Type-Options: nosniff\r\n" assert-contains
        a n "\r\nLast-Modified: " assert-contains
        a n body-of "0123456789" assert-str=
    end
    "/a.txt?v=2" 200 "0123456789" gives
    "//./a.txt" 200 "0123456789" gives
    "/%61.txt" 200 "0123456789" gives
    "/sp%20ace%3F%23%25.txt" 200 "space\n" gives
    "/a:b" 200 "colon\n" gives
    "/nothing" 404 "404 Not Found\n" gives
    "/a.txt/" 404 "404 Not Found\n" gives
    "/a.txt/x" 404 "404 Not Found\n" gives

    # parts
    "GET /a.txt HTTP/1.1\r\nRange: bytes=2-4" ask
    2dup "HTTP/1.1 206 Partial Content\r\n" assert-starts-with
    2dup "\r\nContent-Range: bytes 2-4/10\r\n" assert-contains
    body-of "234" assert-str=
    "GET /a.txt HTTP/1.1\r\nRange: bytes=-3" ask body-of "789" assert-str=
    "GET /a.txt HTTP/1.1\r\nRange: bytes=10-" ask
    2dup status-of 416 assert= "\r\nContent-Range: bytes */10\r\n" assert-contains
    "GET /a.txt HTTP/1.1\r\nRange: bytes=2-4\r\nIf-Range: Sun, 06 Nov 1994 08:49:37 GMT" ask
    2dup status-of 200 assert= body-of "0123456789" assert-str=

    # what the browser has already, and only the first lines
    "GET /a.txt HTTP/1.1\r\nIf-Modified-Since: Fri, 01 Jan 2100 00:00:00 GMT" ask
    2dup status-of 304 assert= body-of "" assert-str=
    "GET /a.txt HTTP/1.1\r\nIf-Modified-Since: Sun, 06 Nov 1994 08:49:37 GMT" ask status-of 200 assert=
    "HEAD /a.txt HTTP/1.1" ask
    2dup status-of 200 assert= 2dup "\r\nContent-Length: 10\r\n" assert-contains body-of "" assert-str=
    "HEAD /nothing HTTP/1.1" ask 2dup status-of 404 assert= body-of "" assert-str=

    # other methods, and what is no request
    "POST /a.txt HTTP/1.1\r\nContent-Length: 0" ask
    2dup status-of 405 assert= "\r\nAllow: GET, HEAD\r\n" assert-contains
    "garbage" ask status-of 400 assert=
    "GET a.txt HTTP/1.1" ask status-of 400 assert=

    # directories: the slash at the end, index.html, the page
    "/site?x=1" get
    2dup status-of 301 assert= "\r\nLocation: /site/?x=1\r\n" assert-contains
    "//site" get "\r\nLocation: /site/\r\n" assert-contains
    "/site/" 200 "<h1>index</h1>" gives
    "/" get body-of
    let a n in
        # folders first; names escaped in the address and in the text
        a n "<a href=\"./site/\">site/</a>" index_of a n "<a href=\"./a.txt\">a.txt</a>" index_of assert<
        a n "<a href=\"./sp%20ace%3F%23%25.txt\">sp ace?#%.txt</a>" assert-contains
        a n "<a href=\"./%3Cb%3E%26%22%27.txt\">&lt;b&gt;&amp;&quot;&#39;.txt</a>" assert-contains
        a n "<a href=\"./a%3Ab\">a:b</a>" assert-contains
        a n "<b>" assert-not-contains
        # no links out of the directory, no hidden names, nothing above it
        a n "inside</a>" assert-contains
        a n "outside" assert-not-contains
        a n "absolute" assert-not-contains
        a n "etc" assert-not-contains
        a n ".git" assert-not-contains
        a n "../" assert-not-contains
    end
    "/sub/" get body-of
    2dup "<a href=\"../\">" assert-contains
    2dup "up-inside" assert-contains
    "outside" assert-not-contains

    # the status page, for this machine and not for a proxy's client
    "/_status" get 2dup status-of 200 assert= body-of "<td>/_status</td>" assert-contains
    "GET /_status HTTP/1.1\r\nX-Forwarded-For: 10.1.2.3" ask status-of 404 assert=
    # and the same numbers for Prometheus
    "/_metrics" get
    2dup "\r\nContent-Type: text/plain; version=0.0.4; charset=utf-8\r\n" assert-contains
    body-of
    2dup "\n# TYPE http_answers_total counter\nhttp_answers_total{status=\"200\"} " assert-contains
    2dup "\nhttp_request_seconds_bucket{le=\"+Inf\"} " assert-contains
    "\nhttp_open_connections 1\n" assert-contains
    "GET /_metrics HTTP/1.1\r\nX-Forwarded-For: 10.1.2.3" ask status-of 404 assert=

    end-server
    let l ln in
        l ln " GET /a.txt 200 10 B " assert-contains
        l ln " GET /nothing 404 14 B " assert-contains
        l ln " answers, " assert-contains
        l ln "\e[" assert-not-contains
    end
end

@timeout 300000
test-each "nothing outside the directory" ( "-O0" ) ( "-O3" )
    build-serve "" serving
    "/../secret.txt" 403 refused
    "/sub/../../secret.txt" 403 refused
    "/sub/../a.txt" 403 refused
    "/%2e%2e/secret.txt" 403 refused
    "/%2E./secret.txt" 403 refused
    "/..%2fsecret.txt" 400 refused
    "/..%2Fsecret.txt" 400 refused
    "/sub%2f..%2f..%2fsecret.txt" 400 refused
    "/%2fetc%2fpasswd" 400 refused
    "//etc/passwd" 403 refused
    "/a.txt%00" 400 refused
    "/%00/../secret.txt" 400 refused
    "/%" 400 refused
    "/%2" 400 refused
    "/%252e%252e/secret.txt" 404 refused
    "/..\\secret.txt" 404 refused
    # links: those that stay inside work
    "/inside" 200 "0123456789" gives
    "/sub/up-inside" 200 "0123456789" gives
    "/outside" 403 refused
    "/sub/outside" 403 refused
    "/absolute" 403 refused
    "/parent/" 403 refused
    "/parent/secret.txt" 403 refused
    "/etc/passwd" 403 refused
    # hidden names are not there
    "/.env" 404 refused
    "/.git/config" 404 refused
    "/%2egit/config" 404 refused
    # a pipe (mode 0010644) would make the server wait for a writer
    "www/pipe" scratch-path drop 4516 0 syscall.mknod 0 assert=
    "/pipe" 403 refused
    end-server 2drop
end

@timeout 300000
test "--hidden, -q and the address"
    "" build-serve
    let e en in
        e en "--hidden -q" serving
        "/.env" 200 "hidden\n" gives
        "/" get ".git/</a>" assert-contains
        # (only 127.0.0.1 is listened on)
        0x7f000002 g_port @ tcp_connect 0 assert< drop
        end-server "/.env" assert-not-contains
        e en "-b 0.0.0.0" serving
        0x7f000002 g_port @ tcp_connect 0 assert= sock_close
        end-server 2drop
        e en cmd_new "-p" cmd_arg "x" cmd_arg 10000 cmd_timeout run
        code 1 assert= err "serve: port: a bad number\n" assert-str=
        e en cmd_new "-b" cmd_arg "nowhere" cmd_arg 10000 cmd_timeout run
        code 1 assert= err "nowhere: not an address" assert-contains
        e en cmd_new "nothing" scratch-path cmd_arg 10000 cmd_timeout run
        code 1 assert= err "No such file" assert-contains
        e en cmd_new "--nope" cmd_arg 10000 cmd_timeout run
        code 2 assert=
        e en cmd_new "--help" cmd_arg 10000 cmd_timeout run
        code 0 assert= out "127.0.0.1" assert-contains
    end
end

@timeout 300000
test-each "slow, silent and too many clients" ( "-O0" ) ( "-O3" )
    build-serve "-t 1 -c 3" serving
    connect-to-it connect-to-it
    let silent slow in
        slow "GET /a.txt HTT" say
        # the others are served meanwhile
        monotonic_ns
        "/a.txt" 200 "0123456789" gives
        monotonic_ns swap - 500000000 assert<
        # a third waits too: the next is one too many
        connect-to-it
        let third in
            50 sleep_ms
            connect-to-it rest status-of 503 assert=
            third sock_close
        end
        # when their time is up the one that began to ask is told so; one
        # that said nothing is only let go
        monotonic_ns
        slow rest status-of 408 assert=
        silent rest "" assert-str=
        monotonic_ns swap - 4000000000 assert<
    end
    # a byte now and then does not buy more time
    connect-to-it
    let drip in
        monotonic_ns
        "GET /a.txt HTTP/1.1\r\nX: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        let t0 a n in
            n for i in
                drip a i + 1 say
                drip POLLIN 100 wait_fd ignore if break end
            end
            monotonic_ns t0 - 2500000000 assert<
        end
        drip rest status-of 408 assert=
    end
    # first lines without an end
    connect-to-it
    let endless in
        endless "GET /a.txt HTTP/1.1\r\nX: " say
        endless "a" 20000 str_repeat say
        endless rest status-of 431 assert=
    end
    "/a.txt" 200 "0123456789" gives
    end-server " 408 " assert-contains
end

# A size in the server's /proc/PID/status.
[*, field:ptr | field_len:int] -> [* | kB:int]
word status-kb
    g_pid @ int>s "/proc/" 2swap str_cat "/status" str_cat file_read ignore
    let f fn a n in
        a n f fn index_of fn +
        let at in a at + n at - split_ws 0 strlist_get parse_int drop end
    end
end

# www/big.bin: that many bytes, zeros but for an end mark (a sparse file).
[* | size:int] -> [*]
word big-file
    let size in
        "www/big.bin" "" write-scratch O_WRONLY 0 open_file 0 assert=
        let fd in
            fd size 3 - 0 syscall.lseek drop
            fd "end" write_all 0 assert=
            fd close ignore
        end
    end
end

# Reads the connection to its end: how many bytes, and whether the last are
# big-file's mark.
[* | fd:Fd] -> [*, n:int | ends:bool]
word count-bytes
    1048576 alloc 0 0
    let fd buf n ends in
        begin
            fd buf 1048576 read ignore
            dup 0 == if drop break end
            let got in
                got n+!
                got 3 >= if buf got + 3 - 3 "end" streq ends! end
            end
        again
        buf 1048576 free
        n ends
    end
end

@timeout 300000
test-each "a big file, and clients that stop taking it" ( "-O0" ) ( "-O3" )
    build-serve "-t 1" serving
    200000000 big-file
    connect-to-it
    let stuck in
        # asks and takes nothing: the others are served, and it is cut
        stuck "GET /big.bin HTTP/1.1\r\n\r\n" say
        100 sleep_ms
        "/a.txt" 200 "0123456789" gives
        connect-to-it
        let fd in
            fd "GET /big.bin HTTP/1.1\r\n\r\n" say
            fd count-bytes 1 assert= 200000000 assert>
            fd sock_close
        end
        # none of it was in the server's memory
        "VmHWM:" status-kb 20000 assert<
        1500 sleep_ms
        stuck count-bytes drop 200000000 assert<
        stuck sock_close
    end
    # one that goes away in the middle takes nothing with it
    connect-to-it
    let gone in
        gone "GET /big.bin HTTP/1.1\r\n\r\n" say
        gone 1000 alloc 1000 read 0 assert= 0 assert>
        gone sock_close
    end
    "/a.txt" 200 "0123456789" gives
    end-server " (cut, of 200.0 MB)" assert-contains
end

@timeout 300000
test "Ctrl-C lets a transfer end, and SIGTERM again cuts it"
    "" build-serve
    let e en in
        2 for twice in
            e en "" serving
            100000000 big-file
            connect-to-it connect-to-it
            let fd idle in
                fd "GET /big.bin HTTP/1.1\r\n\r\n" say
                50 sleep_ms
                g_pid @ SIGINT kill ignore
                # (the one that has not asked is let go at once)
                idle rest "" assert-str=
                INADDR_LOOPBACK g_port @ tcp_connect 0 assert< drop
                twice if
                    g_pid @ SIGTERM kill ignore
                    3000 wait-end 0 assert=
                    fd count-bytes 0 assert= 100000000 assert<
                else
                    fd count-bytes 1 assert= 100000000 assert>
                    3000 wait-end 0 assert=
                end
                fd sock_close
            end
            rest-of-output 2drop
        end
    end
end

# The server's memory of its own now, in the swap too (pages of files come and go).
[*] -> [* | kB:int]
word resident "RssAnon:" status-kb "VmSwap:" status-kb + end

# How many descriptors the server has open.
[*] -> [* | n:int]
word descriptors
    g_pid @ int>s "/proc/" 2swap str_cat "/fd" str_cat listdir ignore dl_len
end

@timeout 300000
test-each "a thousand requests leave nothing behind" ( "-O0" ) ( "-O3" )
    build-serve "-q" serving
    # (the first ones fill what is kept: the heap's blocks, the time zone, the room for a long listing)
    100 for "/a.txt" get 2drop "/" get 2drop "/nothing" get 2drop "/parent/" get 2drop end
    20 sleep_ms
    resident descriptors
    let kb fds in
        1000 for "/a.txt" get 2drop "/" get 2drop "/nothing" get 2drop "/parent/" get 2drop end
        20 sleep_ms
        resident kb 200 + assert<
        descriptors fds assert=
    end
    end-server "4400 answers" assert-contains
end
