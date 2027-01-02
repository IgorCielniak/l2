# web/multipart.sl: the parts of a form as texts, short, long and longer than allowed
import stdlib.sl
import web/server.sl
import web/multipart.sl
import process.sl
import fmt.sl
import test.sl

global the_port
global the_pid

# The parts, with their lengths, each of ?N bytes at most.
[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_query parse_int drop x multipart_open let most m:Multipart in
            while m multipart_next do
                m most multipart_text let t:str in
                    # (a 0 stands behind it)
                    t.ptr t.len + u8@ 0 assert=
                    x resp_buffer t.len strbuf_append_int ":" strbuf_append t strbuf_append " " strbuf_append drop
                end
            end
        end
    end
end

[*] -> [*]
word serve
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in l http_listener_open 0 assert= l http_listener_port the_port! end
        fork if "no fork" die end let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid the_pid!
        end
    end
end

[*] -> [*]
word served the_pid @ as Pid SIGTERM kill ignore the_pid @ as Pid wait_code 0 assert= end

# The answer to a form with a part of each of the two texts.
[*, a:str, b:str | most:int] -> [* | got:str]
word posted
    1024 strbuf_new let a:str b:str most sb in
        sb "--XbX\r\nContent-Disposition: form-data; name=a\r\n\r\n" strbuf_append a strbuf_append
        "\r\n--XbX\r\nContent-Disposition: form-data; name=b\r\n\r\n" strbuf_append b strbuf_append "\r\n--XbX--\r\n" strbuf_append drop
        sb strbuf_detach let form:str in
            most form.len "POST /?%d HTTP/1.1\r\nHost: h\r\nConnection: close\r\nContent-Type: multipart/form-data; boundary=XbX\r\nContent-Length: %d\r\n\r\n" sprintf form str_cat
        end let all:str in
            INADDR_LOOPBACK the_port @ tcp_connect 0 assert= let fd:Fd in
                fd all sock_send_all 0 assert=
                fd fd_read_all 0 assert=
                fd close ignore
            end
        end
    end
end

[*, n:int | c:int] -> [* | s:str]
word many let n c in n 1 + strbuf_new n for c strbuf_append_char end strbuf_detach end end

suite "multipart"
before-all serve end
after-all served end

test-each "texts of every length around where its memory grows"
    (0) (1) (255) (256) (257) (1023) (1024) (1025) (4096) (5000) (70000)
    let n in
        n 'a' many n 1 + 'b' many let a:str b:str in
            a b n 1 + posted let got:str in
                got n a n 1 + b "\r\n\r\n%d:%s %d:%s " sprintf ends_with? assert-true
            end
            a b 100000 posted " 200 " assert-contains
            # (the second has a byte more than it may)
            a b n posted " 413 " assert-contains
        end
    end
end
