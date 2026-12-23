# Runs the interactive examples instead of only compiling them: snake under
# a pseudo-terminal with scripted keys, and the HTTP servers (one
# connection at a time, and the async one) driven over real sockets.  Built
# by the compiler under test (support.sl's compiler-path) into the scratch
# directory.  The requests are sent as Python's http.client sends them
# (Host and Accept-Encoding headers) and the reply read to its end (each
# response closes the connection).
#
# A test does not end early (fail-test) while its example runs, so it
# always stops the example it started.
#
#   selfhost/l2s tools/l2tests/test_examples_run.sl -o build/l2tests/test_examples_run
#   build/l2tests/test_examples_run

import ./support.sl
import net.sl
import poll.sl
import time.sl
import linux.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

#compile-example [*, name | name_len] -> [*, exe | exe_len]
# Builds examples/NAME.sl into the scratch directory with the compiler
# under test (in the root, with the target's settings): the executable.
word compile-example
    with n nn in
        n @ nn @ scratch-path
        with e en in
            l2s "examples/" n @ nn @ str_cat ".sl" str_cat root-path cmd_arg "-o" cmd_arg e @ en @ cmd_arg
            target-env 300000 cmd_timeout run
            "compiling " n @ nn @ str_cat ok
            e @ en @
        end
    end
end

#wait-exit [*, pid | ms] -> [* | status]
# Waits for the child up to ms milliseconds: its wait status, or -1 when
# it is still running.
word wait-exit
    1000000 * monotonic_ns +
    with pid dl in
        begin
            pid @ WNOHANG waitpid
            over pid @ == if nip ret end
            2drop
            monotonic_ns dl @ >= if -1 ret end
            10 sleep_ms
        again
    end
end

#stop [* | pid] -> [*]
# Kills the child (SIGKILL) and waits for it.
word stop dup 9 kill drop 0 waitpid 2drop end

#read-until [*, fd, sb, needle, needle_len | ms] -> [* | found]
# Reads from fd into the string buffer until it holds the needle, the
# input ends, or ms milliseconds pass: whether it holds the needle.
word read-until
    1000000 * monotonic_ns +
    4096 alloc
    with fd sb nd ndn dl buf in
        begin
            sb @ strbuf_str nd @ ndn @ contains? if 1 ret end
            dl @ monotonic_ns - 1000000 / dup 0 <= if drop 0 ret end
            fd @ POLLIN rot wait_fd
            dup 0 < if drop 0 ret end
            0 == if continue end
            fd @ buf @ 4096 read
            dup 0 <= if drop sb @ strbuf_str nd @ ndn @ contains? ret end
            sb @ buf @ rot strbuf_append drop
        again
    end
end

# ---------------------------------------------------------------------------
#  A pseudo-terminal (pty.openpty) and its settings (termios.tcgetattr)
# ---------------------------------------------------------------------------

const TIOCGPTN 0x80045430
const TIOCSPTLCK 0x40045431
const ECHO 8
const ICANON 2

#open-pty [*] -> [*, master | slave]
# A new pseudo-terminal: its master (closed on exec) and slave ends; -1 -1
# when there is none.
word open-pty
    "/dev/ptmx" drop O_RDWR O_NOCTTY bor O_CLOEXEC bor 0 syscall.open
    dup 0 < if drop -1 -1 ret end
    8 alloc dup 0 !
    with m n in
        m @ TIOCSPTLCK n @ syscall.ioctl 0 < if m @ syscall.close drop -1 -1 ret end
        m @ TIOCGPTN n @ syscall.ioctl 0 < if m @ syscall.close drop -1 -1 ret end
        "/dev/pts/" n @ @ 4294967295 band int>s str_cat drop O_RDWR O_NOCTTY bor 0 syscall.open
        dup 0 < if drop m @ syscall.close drop -1 -1 ret end
        m @ swap
    end
end

#lflag [* | fd] -> [* | flags]
# The terminal's local modes (c_lflag of TCGETS), or -1 when it is not one.
word lflag
    64 alloc
    with fd t in
        fd @ TCGETS t @ syscall.ioctl 0 < if -1 else t @ 12 + u32@ end
    end
end

#piece [*, addr, len, sep, sep_len | i] -> [*, addr | len]
# The i-th piece of the text split at SEP (from 0; -1 the last), as
# Python's split()[i] ("" past the pieces).
word piece
    with a n s sn i in
        a @ n @ s @ sn @ split
        with sl in
            i @ 0 < if sl @ strlist_len i @ + else i @ end
            dup 0 < over sl @ strlist_len >= or if drop "" else sl @ swap strlist_get end
        end
    end
end

#trailing-newlines [*, addr | len] -> [*, addr | len]
# The text without the \r and \n at its end (Python's rstrip(b"\r\n")).
word trailing-newlines
    begin
        dup 0 == if break end
        2dup + 1 - c@ dup 10 == swap 13 == or not if break end
        1 -
    again
end

@timeout 120000
test "snake steers, quits and restores the terminal"
    "snake" compile-example
    open-pty
    with exe exen master slave in
        master @ 0 < if "cannot open a pseudo-terminal" fail-test end
        slave @ lflag
        exe @ exen @ cmd_new slave @ slave @ slave @ _cmd_fork3
        4096 strbuf_new
        with before pid seen in
            pid @ 0 > assert-true
            master @ seen @ "Score: 0" 10000 read-until assert-true
            # raw mode: no echo, no line buffering
            slave @ lflag
            dup ECHO band 0 assert=
            ICANON band 0 assert=
            master @ "s" syscall.write drop          # steer down for a few frames
            1000 sleep_ms
            master @ "q" syscall.write drop
            pid @ 10000 wait-exit
            with status in
                # (still running: killed, and the test fails)
                status @ 0 < if pid @ stop end
                status @ 0 >= assert-true
                master @ seen @ "\e[?1049l" 2000 read-until drop
                slave @ lflag
                master @ syscall.close drop slave @ syscall.close drop
                with after in
                    status @ 0 >= if status @ exit_code 0 assert= end
                    seen @ strbuf_str
                    with t tn in
                        # alternate screen and hidden cursor on entry, both undone
                        # on exit
                        t @ tn @ "\e[?1049h" assert-contains
                        t @ tn @ "\e[?25l" assert-contains
                        t @ tn @ trailing-newlines "\e[?25h\e[?1049l" assert-ends-with
                        t @ tn @ "Snake (WASD to steer, q to quit)" assert-contains
                        # steering down moved the head off the starting row
                        t @ tn @ "\e[2J\e[H" split strlist_len 3 assert>
                        t @ tn @ "\e[2J\e[H" 1 piece "Score" 1 piece
                        t @ tn @ "\e[2J\e[H" -1 piece "Score" 1 piece assert-str!=
                    end
                    # the terminal settings are back to what they were
                    after @ before @ assert=
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  An HTTP client (http.client's requests) and the servers' processes
# ---------------------------------------------------------------------------

global __status
global __head
global __headn
global __body
global __bodyn

#free-port [*] -> [* | port]
# A TCP port of 127.0.0.1 nothing listens on (one the kernel picks).
word free-port
    INADDR_LOOPBACK 0 1 tcp_listen
    dup 0 < if "cannot open a socket" fail-test end
    dup sock_local_port swap sock_close
end

#connect-to [* | port] -> [* | fd]
# A connection to 127.0.0.1:port whose reads and writes wait 10 seconds
# at most (a negative errno when it fails).
word connect-to
    INADDR_LOOPBACK swap tcp_connect
    dup 0 >= if dup 10000 sock_set_timeout drop end
end

#send-text [*, fd, addr | len] -> [*]
# Sends the bytes.
word send-text sock_send_all drop end

#request-text [*, method, method_len, path, path_len | port] -> [*, addr | len]
# The request http.client sends for METHOD PATH to 127.0.0.1:port.
word request-text
    with m mn p pn port in
        m @ mn @ " " str_cat p @ pn @ str_cat " HTTP/1.1\r\nHost: 127.0.0.1:" str_cat
        port @ int>s str_cat "\r\nAccept-Encoding: identity\r\n\r\n" str_cat
    end
end

#reply-of [* | fd] -> [*, addr | len]
# Everything the server sends on the connection, until it closes it (the
# connection is closed then).
word reply-of dup fd_read_all drop rot sock_close end

#header [*, name | name_len] -> [*, addr | len]
# The value of the header NAME of the last reply ("" when it has none).
word header
    with nm nmn in
        __head @ __headn @ "\r\n" split
        with sl in
            sl @ strlist_len upto
                dup if
                    sl @ swap strlist_get 58 str_cut
                    with h hn t tn found in
                        found @ h @ hn @ nm @ nmn @ streq and if t @ tn @ trim ret end
                    end
                else drop end
            end
            ""
        end
    end
end

#parse-reply [*, addr, len | head] -> [*]
# Keeps the reply's status code, headers and body for status, header and
# body; the body is what its Content-Length gives (none for a reply to
# HEAD).
word parse-reply
    with a n hd in
        n @ 12 >= if a @ 9 + 3 parse_int drop else 0 end __status swap !
        a @ n @ "\r\n\r\n" index_of
        dup 0 < if drop n @ end
        with he in
            __head a @ ! __headn he @ !
            a @ he @ + 4 + n @ he @ - 4 - 0 max
            hd @ if drop 0 end
            "Content-Length" header dup if parse_int drop min else 2drop end
            __bodyn swap ! __body swap !
        end
    end
end

#status [*] -> [* | code]
# The last reply's status code (0 when there was none).
word status __status @ end

#body [*] -> [*, addr | len]
# The last reply's body.
word body __body @ __bodyn @ end

#request [*, method, method_len, path, path_len | port] -> [*]
# Sends the request to 127.0.0.1:port and reads the reply (status, header
# and body give it); a status of 0 when it cannot connect.
word request
    with m mn p pn port in
        port @ connect-to
        dup 0 < if drop 0 __status swap ! 0 __headn swap ! "" __bodyn swap ! __body swap ! ret end
        dup m @ mn @ p @ pn @ port @ request-text send-text
        reply-of m @ mn @ "HEAD" streq parse-reply
    end
end

global __srv_pid
global __srv_out
global __srv_err

#start-server [*, exe, exe_len | port] -> [*]
# Starts the server on the port, its stdout read through a pipe and its
# stderr kept in an anonymous file.
word start-server
    with e en port in
        open_pipe
        "l2-stderr" drop 1 syscall.memfd_create
        with r w errfd in
            e @ en @ cmd_new port @ int>s cmd_arg -1 w @ errfd @ _cmd_fork3
            __srv_pid swap !
            w @ syscall.close drop
            r @ __srv_out swap ! errfd @ __srv_err swap !
        end
    end
end

#server-line [*] -> [*, addr | len]
# The next line the server writes to stdout (up to 30 seconds), without
# its newline.
word server-line
    64 strbuf_new 1 alloc
    with sb b in
        monotonic_ns 30000000000 +
        begin
            __srv_out @ POLLIN 1000 wait_fd 0 > if
                __srv_out @ b @ 1 read 1 != if break end
                b @ c@ 10 == if break end
                sb @ b @ c@ strbuf_append_char drop
            end
            monotonic_ns over >= if break end
        again
        drop sb @ strbuf_detach
    end
end

#finish-server [*] -> [*, out, out_len, err, err_len | status]
# Reads the server's stdout to its end and waits for it to exit (10
# seconds at most, then it is killed): the rest of its stdout, its stderr
# and its wait status (-1 when it was killed).
word finish-server
    __srv_out @ 10000 with fd ms in
        64 strbuf_new 4096 alloc monotonic_ns 10000000000 +
        with sb buf dl in
            begin
                dl @ monotonic_ns - 1000000 / dup 0 <= if drop break end
                fd @ POLLIN rot wait_fd 0 <= if break end
                fd @ buf @ 4096 read
                dup 0 <= if drop break end
                sb @ buf @ rot strbuf_append drop
            again
            sb @ strbuf_detach
        end
    end
    __srv_out @ syscall.close drop
    __srv_err @ 0 0 syscall.lseek drop __srv_err @ fd_read_all drop __srv_err @ syscall.close drop
    __srv_pid @ 10000 wait-exit
    dup 0 < if __srv_pid @ stop end
end

#cpu-ticks [* | pid] -> [* | ticks]
# The process's user and system time in clock ticks (/proc/PID/stat).
word cpu-ticks
    int>s "/proc/" 2swap str_cat "/stat" str_cat file_read drop
    2dup ")" last_index_of 1 + tuck - -rot + swap split_ws
    dup 11 strlist_get parse_int drop swap 12 strlist_get parse_int drop +
end

#first-lines [*, sl | n] -> [*, addr | len]
# The list's first n strings, each followed by a newline (a new string).
word first-lines
    with sl n in
        ""
        sl @ strlist_len n @ min upto sl @ swap strlist_get str_cat "\n" str_cat end
    end
end

@timeout 120000
test "the HTTP server's routes"
    "http_server" compile-example
    free-port
    with exe exen port in
        exe @ exen @ port @ start-server
        server-line "listening on http://127.0.0.1:" port @ int>s str_cat assert-str=

        "GET" "/" port @ request
        status 200 assert=
        "Content-Type" header "text/html; charset=utf-8" assert-str=
        body "<h1>Hello from L2</h1>" assert-contains
        "Content-Length" header parse_int drop body nip assert=

        "GET" "/hello" port @ request status 200 assert= body "Hello from L2!\n" assert-str=
        "GET" "/stats" port @ request status 200 assert= body "requests served: 3\n" assert-str=

        "GET" "/echo?x=1" port @ request
        status 200 assert=
        body "GET /echo?x=1 HTTP/1.1\r\n" assert-starts-with

        "GET" "/missing" port @ request status 404 assert= body "not found\n" assert-str=

        "HEAD" "/hello" port @ request
        status 200 assert= body "" assert-str= "Content-Length" header "15" assert-str=

        "POST" "/hello" port @ request
        status 405 assert= "Allow" header "GET, HEAD" assert-str=

        # a request line without spaces is a bad request
        port @ connect-to
        dup 0 >= assert-true
        dup 0 >= if
            dup "garbage\r\n\r\n" send-text reply-of "HTTP/1.1 400 Bad Request\r\n" assert-starts-with
        else drop end

        # HEAD /shutdown changes nothing; GET stops the server.  (The bad
        # request above is not counted as served.)
        "HEAD" "/shutdown" port @ request status 200 assert=
        "GET" "/stats" port @ request body "requests served: 9\n" assert-str=
        "GET" "/shutdown" port @ request status 200 assert= body "bye\n" assert-str=
        finish-server
        with o on e en st in
            st @ 0 >= if st @ exit_code else -1 end 0 assert=
            o @ on @ lines
            with log in
                log @ 3 first-lines "GET /\nGET /hello\nGET /stats\n" assert-str=
                log @ strlist_len 0 > if
                    log @ dup strlist_len 1 - strlist_get "served 10 requests, shutting down" assert-str=
                else "the server logged nothing" fail-test end
            end
        end
    end
end

test "the HTTP server reports a port in use"
    "http_server" compile-example
    INADDR_LOOPBACK 0 1 tcp_listen
    with exe exen busy in
        busy @ 0 >= assert-true
        exe @ exen @ cmd_new busy @ sock_local_port int>s cmd_arg 10000 cmd_timeout run
        busy @ sock_close
        code 1 assert=
        err "error: could not listen (port already in use?)\n" assert-str=
    end
end

@timeout 120000
test "the async HTTP server"
    "http_server_async" compile-example
    free-port
    with exe exen port in
        exe @ exen @ port @ start-server
        server-line "listening on http://127.0.0.1:" port @ int>s str_cat assert-str=

        "GET" "/" port @ request
        status 200 assert= "Content-Type" header "text/html; charset=utf-8" assert-str=
        body "<h1>Hello from L2</h1>" assert-contains
        "Content-Length" header parse_int drop body nip assert=
        "HEAD" "/hello" port @ request
        status 200 assert= body "" assert-str= "Content-Length" header "15" assert-str=
        "POST" "/hello" port @ request
        status 405 assert= "Allow" header "GET, HEAD" assert-str=
        "GET" "/missing" port @ request status 404 assert= body "not found\n" assert-str=

        # Two clients that send nothing (one half a request) do not hold up
        # anyone: requests are answered while they wait.
        port @ connect-to port @ connect-to
        with idle0 idle1 in
            idle0 @ 0 >= idle1 @ 0 >= and assert-true
            idle0 @ "GET /echo HT" send-text
            monotonic_ns
            "GET" "/hello" port @ request status 200 assert= body "Hello from L2!\n" assert-str=
            monotonic_ns swap - 2000000000 assert<
            "GET" "/stats" port @ request body "requests served: 6\nopen connections: 3\n" assert-str=

            # while every task waits, the server sleeps in poll()
            __srv_pid @ cpu-ticks
            1000 sleep_ms
            __srv_pid @ cpu-ticks swap - 5 assert<=

            # the half request completes and is answered
            idle0 @ "TP/1.1\r\n\r\n" send-text
            idle0 @ reply-of
            2dup "HTTP/1.1 200 OK\r\n" assert-starts-with
            "GET /echo HTTP/1.1\r\n" assert-contains

            # many clients at once: 50 connections, each sends its request,
            # then the replies are read
            50 cells alloc
            with fds in
                50 upto
                    port @ connect-to
                    dup 0 >= if dup "GET" "/hello" port @ request-text send-text end
                    fds @ rot rot cell!
                end
                0
                50 upto
                    fds @ swap cell@
                    dup 0 >= if
                        reply-of 0 parse-reply
                        status 200 == body "Hello from L2!\n" streq and if 1 + end
                    else drop end
                end
                50 assert=
            end

            # a client that connects and goes away without a request
            idle1 @ sock_close
        end
        "GET" "/shutdown" port @ request status 200 assert= body "bye\n" assert-str=
        finish-server
        with o on e en st in
            st @ 0 >= if st @ exit_code else -1 end 0 assert=
            o @ on @ lines
            with log in
                log @ 2 first-lines "GET /\nHEAD /hello\n" assert-str=
                log @ strlist_len 0 > if
                    log @ dup strlist_len 1 - strlist_get "served 58 requests, shutting down" assert-str=
                else "the server logged nothing" fail-test end
            end
        end
    end
end
