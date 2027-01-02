# web/live_pages.sl: many browsers that come, wait for names and leave, in any order: each hears
# of what it waits for, once, and of nothing else
import stdlib.sl
import web/server.sl
import web/live_pages.sl
import process.sl
import rand.sl
import fmt.sl
import test.sl

global the_port
global the_pid

const MOST 60
global line                     # the connection of each, -1: none
global waits                    # a bit for each of 40 names it waits for

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path "/live" streq if x live-events ret end
        x "name" req_param drop live_changed
        x "ok" resp_write
    end
end

[*] -> [*]
word serve
    http_server_new let s:HttpServer in
        1000 s.per_address!
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in l http_listener_open 0 assert= l http_listener_port the_port! end
        fork if "no fork" die end let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid the_pid!
        end
    end
end

[*] -> [*]
word served the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code 0 assert= end

[* | head:str] -> [* | fd:Fd]
word asked
    let head:str in
        INADDR_LOOPBACK the_port @ tcp_connect 0 assert= let fd:Fd in
            fd 10000 sock_set_timeout 0 assert=
            head "GET %s HTTP/1.1\r\nHost: h\r\n\r\n" sprintf let t:str in fd t sock_send_all 0 assert= t str_free end
            fd
        end
    end
end

# What comes from there until it ends in that text.
[*, fd:Fd | till:str] -> [* | got:str]
word got_till
    256 strbuf_new let fd:Fd till:str sb in
        begin
            sb strbuf_str till contains? if break end
            sb 4096 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 4096 sock_recv 0 assert= dup 0 assert> sb 8 + swap +!
        again
        sb strbuf_detach
    end
end

[* | name:str] -> [*]
word change
    let name:str in
        name "/change?name=%s" sprintf let path:str in
            path asked path str_free let fd:Fd in
                fd "\r\n\r\nok" got_till str_free
                fd close ignore
            end
        end
    end
end

# One comes, with some of the names, and all of them wait for "every".
[*, i:int | rng:ptr] -> [*]
word come
    256 strbuf_new 0 let i rng sb bits in
        sb "/live?since=99999999999999&on=every" strbuf_append drop
        40 for k in rng 8 rng_below 0 == if 1 k shl bits bor bits! sb "+n" strbuf_append k strbuf_append_int drop end end
        bits waits @ i 8 * + swap !
        sb strbuf_str asked let fd:Fd in
            fd ":\n\n" got_till str_free
            line @ i 8 * + fd as int !
        end
        sb strbuf_free
    end
end

suite "listeners"
before-all serve end
after-all served end

test "each hears what it waits for"
    RNG_SIZE alloc 3 1 pcg32_init let rng in
        defer rng RNG_SIZE free end
        MOST 8 * halloc line! MOST 8 * halloc waits!
        defer line @ hfree waits @ hfree end
        MOST for i in line @ i 8 * + -1 ! end
        12 for
            MOST for i in
                line @ i 8 * + @ let fd in
                    fd 0 < if rng 2 rng_below if i rng come end
                    elif rng 3 rng_below 0 == if fd as Fd close ignore line @ i 8 * + -1 ! end
                end
            end
            rng 40 rng_below rng 40 rng_below let a b in
                # (n1 is the beginning of n10)
                a "n%d" sprintf change  b "n%d" sprintf change  "n" change  "every" change
                MOST for i in
                    line @ i 8 * + @ waits @ i 8 * + @ let fd bits in
                        fd 0 >= if
                            fd as Fd "data: every\n\n" got_till let got:str in
                                got "data: " count_of
                                1 bits a shr 1 band + bits b shr 1 band + assert=
                                bits a shr 1 band if got a "data: n%d\n" sprintf assert-contains end
                                bits b shr 1 band if got b "data: n%d\n" sprintf assert-contains end
                                got str_free
                            end
                        end
                    end
                end
            end
        end
    end
end
