# HTTP/3 (libs/http3.sl) in several processes (libs/http_workers.sl): the program itself is
# the server, and new workers take the place of those that still answer.
import stdlib.sl
import libs/http_server.sl
import libs/http_workers.sl
import libs/http_tls.sl
import libs/http3.sl
import ./import_helpers/http3_client.sl
import tls.sl
import process.sl
import fs.sl
import str.sl
import test.sl

global told                     # what the file said when the worker started
global told_len

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/" streq if x told @ as ptr told_len @ resp_write ret end
            path "/long" streq if 12 for x "abc" resp_write x resp_flush 100 async_sleep_ms end x "end" resp_write ret end
            path "/echo" streq if x x req_body resp_write ret end
            404 http_refuse
        end
    end
end

# A worker is there: a byte more in a file beside that of what it says.
[*] -> [*]
word up 3 arg ".up" str_cat let name:str in name "x" file_append drop name str_free end end

# serve PORT FILE WORKERS
[*] -> [* | exit_code:int]
word serve
    3 arg file_read not if 2drop 3 ret end told_len! told!
    told @ as ptr told_len @ "bad" starts_with? if 4 ret end
    http_server_new tls_server_ctx let s:HttpServer ctx in
        ctx "localhost" tls_ctx_self_signed drop
        s http3_serve  &up s.ready!
        s "127.0.0.1" 2 arg parse_int drop ctx &answer https_listen_ctx drop
        s 4 arg parse_int drop http_run_workers
    end
end

# ---------------------------------------------------------------------------

global the_file
global the_file_len
global the_pid

[*] -> [* | name:str]
word file the_file @ as ptr the_file_len @ end

[* | text:str] -> [*]
word file_says file 2swap file_write 0 >= assert-true end

[* | sig:int] -> [*]
word send the_pid @ as Pid swap kill 0 assert= end

[* | workers:str] -> [*]
word begin_server
    let workers:str in
        "l2hw" mkdtemp 0 assert= "said" path_join the_file_len! the_file!
        "one" file_says
        # (one that no connection of another test is given meanwhile: these are above 32767)
        getpid as int 10000 % 10000 + the_port!
        "/proc/self/exe" cmd_new "serve" cmd_arg the_port @ int>str cmd_arg file cmd_arg workers cmd_arg
        cmd_tied
        fork let cmd pid in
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

# One request on a connection of its own: what came back, "" when there is no server.
[* | line:str] -> [* | told:str]
word ask
    client_new let line:str c:Client in
        defer c client_free end
        c "2 0 - #000400" frames
        c line frames
        c "0." 1000 listen
        c.told@ strbuf_str str_copy
    end
end

# Asks until the file says that, for 5 s.
[* | want:str] -> [* | came:bool]
word comes_to
    let want:str in
        100 for "0 1 1 @GET /" ask want ends_with? if 1 ret end 50 sleep_ms end
        0
    end
end

# (whether there is a server yet is asked over TCP: a client over UDP waits long for one)
[*] -> [*]
word begun
    500 for
        INADDR_LOOPBACK the_port @ tcp_connect dup 0 >= if sock_close break end drop 10 sleep_ms
    end
    "0+one 0." comes_to assert-true
end

# Until so many workers are there: before that, one more of the first ones would read what
# the file says by then.
[* | n:int] -> [*]
word are_up
    file ".up" str_cat let n name:str in
        500 for
            name file_read if let text:str in text.len text str_free end else 2drop 0 end n >= if break end
            20 sleep_ms
        end
        name str_free
    end
end

suite "http/3 workers"

test "new workers take the place of those that still answer"
    "2" begin_server
    begun
    # (more than there are workers: each has some)
    8 da_new as List(Client) let all:List(Client) in
        6 for
            client_new let c:Client in
                c "2 0 - #000400;0 1 1 @GET /long;4 0 1 @POST /echo;4 0 0 =ab" frames
                all c da_push all!
            end
        end
        6 for i in all i da_get "0+abc" 1000 listen end
        "two" file_says
        SIGHUP send
        "0+two 0." comes_to assert-true
        # (what they send now comes to the new ones, which hand it on)
        6 for i in all i da_get "4 1 0 =cd" frames end
        6 for i in
            all i da_get let c:Client in
                c "4." 1000 listen  c "0." 3000 listen
                c.told@ strbuf_str let got:str in
                    got "4+abcd 4." contains? assert-true
                    got "0+abc" count_of 12 assert=
                    got "0+end 0." contains? assert-true
                end
                c client_free
            end
        end
        all da_free
    end
    20 for "0 1 1 @GET /" ask "0=200 0+two 0." assert-str= end
    ended 0 assert=
end

test "when the new ones do not start the old ones go on"
    "2" begin_server
    begun
    2 are_up
    "bad" file_says
    SIGHUP send
    300 sleep_ms
    20 for "0 1 1 @GET /" ask "0=200 0+one 0." assert-str= end
    "three" file_says
    SIGHUP send
    "0+three 0." comes_to assert-true
    ended 0 assert=
end

word main 1 arg "serve" streq if serve else run-tests end end
