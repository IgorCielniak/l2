# metrics_http - a server's /metrics, for Prometheus
#
#   req fd metrics_answer if fd sock_close continue end        # http.sl
#   req fd metrics_answer_async if ... end                     # a task of http_async.sl
#   ...                                                        # the server's own paths
#
# Whoever can ask reads every metric with its labels: a server open to all
# asks first who it is, or answers this on a port of its own.

import stdlib.sl
import metrics.sl
import http.sl
import http_async.sl

#metrics_type [*] -> [*, addr:ptr | len:int]
# The Content-Type of metrics_text's text (it ends with a NUL).
word metrics_type "text/plain; version=0.0.4; charset=utf-8" end

#metrics_response [* | req:ptr] -> [*, own sb:ptr | ok:flag]
# The whole answer to a request for /metrics in a new string buffer (without
# the body for HEAD, 405 for what is no GET); 0 0 when it is for another path.
word metrics_response
    let req in
        req http_path "/metrics" streq not if 0 0 ret end
        req http_method "HEAD" streq
        let head in
            head req http_method "GET" streq or not if
                256 strbuf_new "405 Method Not Allowed" "text/plain" 0 http_response_head
                "Allow: GET, HEAD\r\n\r\n" strbuf_append 1 ret
            end
            4096 strbuf_new metrics_text
            let text in
                "200 OK" metrics_type text strbuf_str head not http_build_response
                text strbuf_free
                1
            end
        end
    end
end

#metrics_answer [*, req:ptr | fd:Fd] -> [* | done:flag]
# Answers a request for /metrics; 0 when it is for another path.  The
# connection stays open: closing it is the server's.
word metrics_answer
    let req fd:Fd in
        req metrics_response if fd swap http_send ignore 1 else drop 0 end
    end
end

#metrics_answer_async [*, req:ptr | fd:Fd] -> [* | done:flag]
# metrics_answer on a non-blocking fd, in a task.
word metrics_answer_async
    let req fd:Fd in
        req metrics_response if fd swap http_send_async ignore 1 else drop 0 end
    end
end
