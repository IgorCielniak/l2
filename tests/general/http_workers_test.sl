# web/workers.sl: the program itself is the server (it is run again for the
# server and for each worker), and the tests ask it and send it signals.
import stdlib.sl
import web/server.sl
import web/workers.sl
import process.sl
import fs.sl
import str.sl
import test.sl
import ./import_helpers/free_port.sl
import net.sl
import hashmap.sl

global told                     # what the file said when the worker started
global told_len
global heard                    # how much http_tell told this process, in bytes

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/" streq if x told @ as ptr told_len @ resp_write ret end
            path "/pid" streq if x resp_buffer getpid as int strbuf_append_int drop ret end
            path "/slow" streq if 500 async_sleep_ms x "slow" resp_write ret end
            path "/say" streq if "hello" http_tell x "said" resp_write ret end
            path "/say-long" streq if
                HTTP_TELL_MOST alloc HTTP_TELL_MOST let long:str in long 'a' memset long http_tell end
                HTTP_TELL_MOST 1 + alloc HTTP_TELL_MOST 1 + let longer:str in
                    try longer http_tell "said" catch EMSGSIZE neg == if "too long" else "?" end end x -rot resp_write
                end
                ret
            end
            path "/heard" streq if x resp_buffer getpid as int strbuf_append_int ' ' strbuf_append_char heard @ strbuf_append_int drop ret end
            path "/rounds" streq if 50 async_sleep_ms x rounds @ 2 > if "many" else "none" end resp_write ret end
            path "/crash" streq if getpid SIGKILL kill ignore end
            404 http_refuse
        end
    end
end

[*, text:ptr | n:int] -> [*]
word hears let text:str in text "hello" streq text.len HTTP_TELL_MOST >= or if text.len heard+! end end end

# What goes on beside the requests, in every worker.
global rounds
[*] -> [*]
word beside up q( begin 10 async_sleep_ms rounds @ 1 + rounds! again ) task_start end

# A worker is there: a byte more in a file beside that of what it says.
[*] -> [*]
word up 3 arg ".up" str_cat let name:str in name "x" file_append ignore name str_free end end

# serve PORT FILE WORKERS
[*] -> [* | exit_code:int]
word serve
    3 arg file_read if 2drop 3 ret end told_len! told!
    told @ as ptr told_len @ "bad" starts_with? if 4 ret end
    http_server_new let s:HttpServer in
        s "127.0.0.1" 2 arg parse_int drop &answer http_listen
        s &hears HttpServer.told!
        &beside s.ready!
        s 4 arg parse_int drop http_run_workers
    end
end

# ---------------------------------------------------------------------------

global the_port
global the_file
global the_file_len
global the_pid

[*] -> [* | name:str]
word file the_file @ as ptr the_file_len @ end

[* | text:str] -> [*]
word file_says file 2swap file_write 0 assert= end

# One request, by itself: the body, "" when there is no answer.
[* | path:str] -> [* | body:str]
word ask
    INADDR_LOOPBACK the_port @ tcp_connect if drop 2drop "" ret end
    65536 strbuf_new let path:str fd:Fd sb in
        defer fd sock_close end
        sb "GET " strbuf_append path strbuf_append " HTTP/1.0\r\n\r\n" strbuf_append strbuf_str let q:str in
            fd q sock_send_all ignore
        end
        sb strbuf_reset drop
        begin
            fd sb strbuf_data sb strbuf_len + 4096 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        again
        sb strbuf_str 2dup "\r\n\r\n" index_of let all:str at in
            at 0 < if "" else all.ptr at + 4 + all.len at - 4 - end
        end
    end
end

# Asks until the answer is that text, for 5 s.
[*, path:str | want:str] -> [* | came:bool]
word comes_to
    let path:str want:str in
        250 for path ask want streq if 1 ret end 20 sleep_ms end
        0
    end
end

# Whether it is that text 20 times in a row, before 5 s are over (an old worker may still
# answer for a moment).
[*, path:str | want:str] -> [* | bool]
word stays_at
    0 let path:str want:str n in
        500 for
            path ask want streq if 1 n+! else 0 n! 10 sleep_ms end
            n 20 == if 1 ret end
        end
        0
    end
end

[* | sig:int] -> [*]
word send the_pid @ as Pid swap kill 0 assert= end

[* | workers:str] -> [*]
word begin_server
    let workers:str in
        "l2hw" mkdtemp 0 assert= "said" path_join the_file_len! the_file!
        "one" file_says
        20000 free_port the_port!
        "/proc/self/exe" cmd_new "serve" cmd_arg the_port @ int>str cmd_arg file cmd_arg workers cmd_arg
        cmd_tied
        fork if "no fork" die end let cmd pid in
            pid 0 == if
                # (what it says is looked at by nobody)
                "/dev/null\0" drop 1 0 syscall.open 2 syscall.dup2 drop
                cmd cmd_exec ignore 127 exit
            end
            pid the_pid!
        end
    end
end

[*] -> [* | code:int]
word ended
    SIGTERM send
    file path_dir rm_tree ignore
    the_pid @ as Pid wait_code
end

# Until so many workers are there: before that, one more of the first ones would read what
# the file says by then.
[* | n:int] -> [*]
word are_up
    file ".up" str_cat let n name:str in
        500 for
            name file_read ignore let text:str in text.len text str_free end n >= if break end
            20 sleep_ms
        end
        name str_free
    end
end

suite "http workers"

test "all of them answer, and one that dies is replaced"
    "3" begin_server
    "/" "one" comes_to assert-true
    "/crash" ask "" assert-str=
    "/" "one" comes_to assert-true
    "/crash" ask "" assert-str=
    "/crash" ask "" assert-str=
    "/" "one" comes_to assert-true
    ended 0 assert=
end

# The most descriptors the one that watches may have open from now on.
[* | n:int] -> [*]
word may_open
    16 alloc let n both in
        both n ! both 8 + 1024 !
        the_pid @ 7 both 0 syscall.prlimit64 0 assert=
        both 16 free
    end
end

test "one that cannot be started is tried again"
    "2" begin_server
    "/" "one" comes_to assert-true
    2 are_up
    3 may_open
    "/crash" ask "" assert-str=
    300 sleep_ms
    1024 may_open
    3 are_up
    file ".up" str_cat file_size 0 assert= 3 assert=
    ended 0 assert=
end

# How many of `n` connections, opened at once, the worker has that has the fewest.
[* | n:int] -> [* | least:int]
word fewest
    dup 8 * alloc 16 hm_new 4096 alloc let n fds seen buf in
        n for i in fds i 8 * + INADDR_LOOPBACK the_port @ tcp_connect ignore ! end
        n for i in
            fds i 8 * + @ as Fd "GET /pid HTTP/1.1\r\nHost: a\r\n\r\n" sock_send_all ignore
        end
        n for i in
            fds i 8 * + @ as Fd let fd:Fd in
                fd buf 4096 syscall.read 0 max buf swap let text:str in
                    text "\r\n\r\n" index_of 4 + let at in
                        text.ptr at + text.len at - parse_int drop let pid in
                            seen pid 2dup hm_find drop as int 1 + hm_set drop
                        end
                    end
                end
                fd close ignore
            end
        end
        fds n 8 * free buf 4096 free
        # (one that has none is not in it)
        seen hm_len 3 < if 0 else n seen as Map(int int) foreach nip min end end
        seen hm_free
    end
end

test "connections that come together are shared by the workers"
    "3" begin_server
    3 are_up
    # (on a machine that has much to do one may be late)
    0 let least in
        10 for 60 fewest least max least! least 8 >= if break end 50 sleep_ms end
        least 8 assert>=
    end
    ended 0 assert=
end

test "what one says all are told"
    "3" begin_server
    "/" "one" comes_to assert-true
    3 are_up
    # (two that say it: also the one that a worker says itself is heard once)
    "/say" ask "said" assert-str= "/say" ask "said" assert-str=
    50 sleep_ms
    0 0 0 let first second third in
        200 for
            "/heard" ask ' ' str_cut 1 assert= let pid:str n:str in
                n "10" assert-str=
                pid parse_int drop let p in
                    first 0 == first p == or if p first! elif second 0 == second p == or if p second! else p third! end
                end
            end
            third if break end
        end
        third 0 > assert-true
    end
    ended 0 assert=
end

test "the longest text is heard whole by all, and a longer one by nobody"
    "2" begin_server
    "/" "one" comes_to assert-true
    "/say-long" ask "too long" assert-str=
    50 sleep_ms
    0 0 let first second in
        200 for
            "/heard" ask ' ' str_cut 1 assert= let pid:str n:str in
                n "4096" assert-str=
                pid parse_int drop let p in first 0 == first p == or if p first! else p second! end end
            end
            second if break end
        end
        second 0 > assert-true
    end
    ended 0 assert=
end

test "a task of the program's own goes on in each of them"
    "2" begin_server
    "/" "one" comes_to assert-true
    6 for "/rounds" ask "many" assert-str= end
    ended 0 assert=
end

test "SIGHUP starts new ones, and the old ones finish first"
    "2" begin_server
    "/" "one" comes_to assert-true
    "two" file_says
    fork if "no fork" die end let pid in
        pid 0 == if "/slow" ask "slow" streq not exit end
        100 sleep_ms
        SIGHUP send
        "/" "two" stays_at assert-true
        pid wait_code 0 assert=
    end
    ended 0 assert=
end

test "new ones that do not start leave the old ones"
    "2" begin_server
    "/" "one" comes_to assert-true
    2 are_up
    "bad" file_says
    SIGHUP send
    300 sleep_ms
    20 for "/" ask "one" assert-str= end
    "three" file_says
    SIGHUP send
    "/" "three" comes_to assert-true
    ended 0 assert=
end

test "a server that cannot start says so with its exit code"
    "2" begin_server
    "/" "one" comes_to assert-true
    # (the port is taken)
    the_pid @ let first in
        "/proc/self/exe" cmd_new "serve" cmd_arg the_port @ int>str cmd_arg file cmd_arg "2" cmd_arg cmd_capture
        let out:str err:str code in
            code 1 assert=
            err "cannot listen on 127.0.0.1:" contains? assert-true
        end
        first the_pid!
    end
    "/" ask "one" assert-str=
    ended 0 assert=
end

word main 1 arg "serve" streq if serve else run-tests end end

test "no descriptor left for the signals: it says so and does not begin"
    0 let p in
        &p 0 syscall.pipe2 0 assert=
        &p u32@ as Fd &p 4 + u32@ as Fd let r:Fd w:Fd in
            fork if "no fork" die end let pid in
                pid 0 == if
                    w 2 syscall.dup2 drop
                    # (0, 1, 2, the listener's and two more)
                    3 2147483647 0 syscall.close_range drop
                    16 halloc let most in most 6 ! most 8 + 6 ! 7 most syscall.setrlimit drop end
                    http_server_new let s:HttpServer in
                        s "127.0.0.1" 0 &answer http_listen
                        s 1 http_run_workers exit
                    end
                end
                w close ignore
                r fd_read_all ignore let said:str in
                    said "http: cannot wait for a signal: Too many open files\n" streq assert-true
                end
                r close ignore
                pid wait_code 1 assert=
            end
        end
    end
end
