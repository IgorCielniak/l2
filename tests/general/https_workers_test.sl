# TLS in several processes (web/workers.sl): a client that comes back goes on with its session,
# whichever of them takes it.
import stdlib.sl
import web/server.sl
import web/server_tls.sl
import web/workers.sl
import tls.sl
import net.sl
import process.sl
import str.sl
import test.sl
import ./import_helpers/free_port.sl

extern void* SSL_get1_session(void* ssl)
extern int SSL_set_session(void* ssl, void* session)
extern int SSL_session_reused(void* ssl)
extern void SSL_SESSION_free(void* session)

[* | x:HttpExchange] -> [*]
word answer let x:HttpExchange in x resp_buffer getpid as int strbuf_append_int drop end end

# serve PORT
[*] -> [* | exit_code:int]
word serve
    http_server_new tls_server_ctx let s:HttpServer ctx in
        ctx "localhost" tls_ctx_self_signed not if 3 ret end
        s "127.0.0.1" 2 arg parse_int drop ctx &answer https_listen_ctx drop
        s 3 http_run_workers
    end
end

global the_port

# A connection, with the session when it is not 0: the worker that answered, whether TLS took
# the session, and the one for the next time.
[*, client:ptr | session:ptr] -> [*, pid:int, reused:bool | session:ptr]
word visits
    INADDR_LOOPBACK the_port @ tcp_connect 0 assert= 4096 alloc let client session fd:Fd buf in
        defer fd close ignore buf 4096 free end
        client fd "localhost" tls_new_client let ssl in
            defer ssl tls_close end
            session if ssl session SSL_set_session 1 assert= session SSL_SESSION_free end
            ssl tls_handshake 0 assert=
            ssl "GET / HTTP/1.1\r\nHost: a\r\n\r\n" tls_write 0 assert= 0 assert>
            ssl buf 4096 tls_read ignore buf swap let text:str in
                text "\r\n\r\n" index_of 4 + let at in
                    text.ptr at + text.len at - parse_int drop
                end
            end
            ssl SSL_session_reused
            ssl SSL_get1_session
        end
    end
end

test "a session goes on in another process"
    20000 free_port the_port!
    "/proc/self/exe" cmd_new "serve" cmd_arg the_port @ int>str cmd_arg cmd_tied
    fork if "no fork" die end let cmd pid in
        pid 0 == if cmd cmd_exec ignore 127 exit end
        250 for
            INADDR_LOOPBACK the_port @ tcp_connect 0 == if close ignore break end drop
            20 sleep_ms
        end
        tls_client_ctx let client in
            client 0 tls_ctx_verify
            client 0 as ptr visits let first reused session in
                reused 0 assert=
                0 let others in
                    # (until another one than the first has taken it)
                    200 for
                        client session visits session! 1 assert= first != if 1 others! break end
                    end
                    others assert-true
                end
                session SSL_SESSION_free
            end
            client tls_ctx_free
        end
        pid SIGTERM kill ignore
        pid wait_code 0 assert=
    end
end

[*] -> [* | int]
word main 1 arg "serve" streq if serve else run-tests end end
