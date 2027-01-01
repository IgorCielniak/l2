# web/metrics_page.sl: what a server answers for /metrics, over a socket pair;
# also in a task of async.sl.
import stdlib.sl
import web/metrics_page.sl
import net.sl

global near_end
global far_end

# The request written at the far end and read at the near one.
[* | text:str] -> [* | req:ptr]
word request
    let text:str in
        SOCK_STREAM socketpair ignore near_end! far_end!
        far_end @ as Fd text write_all ignore
        1024 http_request_new dup near_end @ as Fd http_read ignore
    end
end

# Prints whether it was answered and with what.
[* | done:int] -> [*]
word answer
    puti cr
    near_end @ as Fd sock_close
    far_end @ as Fd fd_read_all ignore write_buf "--" puts
    far_end @ as Fd sock_close
end

word task
    let req in req near_end @ as Fd metrics_answer_async answer req http_request_free end
end

word main
    "requests_total" "Requests." counter_new counter_inc
    "GET /metrics HTTP/1.1\r\n\r\n" request dup near_end @ as Fd metrics_answer answer http_request_free
    "HEAD /metrics?x=1 HTTP/1.1\r\n\r\n" request dup near_end @ as Fd metrics_answer answer http_request_free
    "POST /metrics HTTP/1.1\r\n\r\n" request dup near_end @ as Fd metrics_answer answer http_request_free
    "GET /metric HTTP/1.1\r\n\r\n" request dup near_end @ as Fd metrics_answer answer http_request_free
    "GET /metrics HTTP/1.1\r\n\r\n" request
    let req in 4 sched_new &task req sched_spawn_arg sched_run sched_free end
    metrics_free
    0
end
