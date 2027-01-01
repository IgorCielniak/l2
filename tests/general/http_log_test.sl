# web/server_log.sl: the lines of an access log, what a client cannot do to it, its turning, and
# the numbers of several processes together (the program itself is the server).
import stdlib.sl
import web/server.sl
import web/server_log.sl
import web/workers.sl
import process.sl
import fs.sl
import str.sl
import strbuf.sl
import test.sl
import ./import_helpers/free_port.sl
import net.sl

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/numbers" streq if
                http_numbers let n:HttpNumbers in
                    x resp_buffer n.answers@ strbuf_append_int ' ' strbuf_append_char n.sent@ strbuf_append_int
                    6 for i in ' ' strbuf_append_char n.by_class.addr i 8 * + @ strbuf_append_int end drop
                    n hfree
                end ret
            end
            path "/text" streq if x x resp_buffer http_numbers_text drop drop ret end
            path "/no" streq if 404 http_refuse end
            x "hello" resp_write
        end
    end
end

# What the log says of an address.
[* | x:HttpExchange] -> [* | path:str]
word shown req_path 2dup "/key/" starts_with? if 2drop "/key/..." end end

# serve PORT FILE WORKERS MOST QUERY
[*] -> [* | exit_code:int]
word serve
    http_server_new let s:HttpServer in
        s "127.0.0.1" 2 arg parse_int drop &answer http_listen
        s 3 arg http_log_to let l in
            5 arg parse_int drop l.most! 2 l.kept!
            6 arg "query" streq l.query!
            &shown l.address!
        end
        s http_count
        s 4 arg parse_int drop http_run_workers
    end
end

# ---------------------------------------------------------------------------

global the_port
global the_file
global the_file_len
global the_pid

[*] -> [* | path:str]
word file the_file @ as ptr the_file_len @ end

[*, workers:str, most:str | query:str] -> [*]
word start
    let workers:str most:str query:str in
        18000 free_port the_port!
        the_port @ int>str let port:str in
            "/tmp/l2_http_log_" port str_cat the_file_len! the_file!
            "/proc/self/exe" cmd_new "serve" cmd_arg port cmd_arg file cmd_arg workers cmd_arg most cmd_arg query cmd_arg cmd_spawn 0 assert= as int the_pid!
        end
        200 for INADDR_LOOPBACK the_port @ tcp_connect let fd:Fd err in err 0 == if fd sock_close break end end 20 sleep_ms end
    end
end

[*] -> [*]
word stop
    the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code 0 assert=
    file unlink ignore
    2 for i in file i 1 + int>str "." 2swap str_cat str_cat unlink ignore end
end

# What comes back for the bytes.
[* | text:str] -> [* | answer:str]
word ask
    INADDR_LOOPBACK the_port @ tcp_connect 0 assert= 4096 strbuf_new let text:str fd:Fd sb in
        defer fd sock_close end
        fd text sock_send_all ignore
        sb fd strbuf_read_fd ignore drop
        sb strbuf_detach
    end
end

# The path asked for, with more lines of the head.
[*, path:str | more:str] -> [* | body:str]
word get
    let path:str more:str in
        "GET " path str_cat " HTTP/1.1\r\nHost: a\r\nConnection: close\r\n" str_cat more str_cat "\r\n" str_cat ask
        2dup "\r\n\r\n" index_of 4 + let a n k in a k + n k - end
    end
end

# The log once it has so many lines, without the times.
[* | lines:int] -> [* | text:str]
word logged
    let lines in
        200 for file file_read if 2drop else '\n' count_byte lines >= if break end end 10 sleep_ms end
        file file_read 0 assert= 256 strbuf_new let text:str sb in
            while text.len do
                text '\n' cut_char text! let line:str in
                    line '[' cut_char let a:str rest:str in rest ']' cut_char let time:str b:str in
                        time.len 26 assert=
                        b b.len let c n len in len c n ' ' last_index_of_byte let k in sb a strbuf_append "[]" strbuf_append c k strbuf_append '\n' strbuf_append_char sb! end drop end
                    end end
                end
            end
            sb strbuf_detach
        end
    end
end

suite "http log"
after-each stop end

test "a line for each answer"
    "1" "1000000" "" start
    "/a?token=secret" "User-Agent: me\r\nReferer: http://b/\r\n" get "hello" assert-str=
    "/no" "" get 2drop
    # nothing that a client sends makes a line of its own, or ends a part of one
    "/\"x\\" "User-Agent: a\"b\\c\xff\r\n" get 2drop
    "GARBAGE\r\n\r\n" ask 2drop
    "HEAD / HTTP/1.0\r\n\r\n" ask 2drop
    "/key/hidden" "" get 2drop
    6 logged let text:str in
        text '\n' count_byte 6 assert=
        text "\"GET /key/... HTTP/1.1\" 200" assert-contains
        text "hidden" contains? assert-false
        text "127.0.0.1 - - [] \"GET /a HTTP/1.1\" 200 5 \"http://b/\" \"me\"\n" assert-contains
        text "\"GET /no HTTP/1.1\" 404 " assert-contains
        text "secret" contains? assert-false
        text "a\\x22b\\x5cc\\xff" assert-contains
        text "[] \"-\" 400 " assert-contains
        text "\"HEAD / HTTP/1.0\" 200 0 \"-\" \"-\"\n" assert-contains
    end
end

test "what follows the '?', when it is wanted"
    "1" "1000000" "query" start
    "/a?b=c" "" get 2drop
    1 logged "GET /a?b=c HTTP/1.1" assert-contains
end

test "a file that is long enough becomes the old one"
    "3" "2000" "" start
    120 for "/" "" get 2drop end
    0 let lines in
        file file_read 0 assert= 2dup '\n' count_byte lines+! str_free
        file file_size 0 assert= 2500 < assert-true
        file ".1" str_cat file_read 0 assert= 2dup '\n' count_byte lines+! str_free
        file ".2" str_cat exists? assert-true
        file ".3" str_cat exists? assert-false
        lines 20 > assert-true
    end
    # another program takes it away
    file file ".2" str_cat rename ignore
    60 for "/" "" get 2drop end
    file exists? assert-true
end

test "the numbers of all processes"
    "3" "1000000" "" start
    40 for "/" "" get 2drop end
    "/no" "" get 2drop
    # (an answer is counted when it is out)
    0 let all in
        100 for "/numbers" "" get ' ' cut_char 2drop parse_int drop all! all 41 >= if break end 5 sleep_ms end
        all 41 >= assert-true
    end
    "/text" "" get let text:str in
        text "http_responses_total{class=\"4xx\"} 1\n" assert-contains
        text "http_response_seconds_bucket{le=\"+Inf\"} " assert-contains
    end
end

word main
    1 arg "serve" streq if serve exit end
    run-tests
end
