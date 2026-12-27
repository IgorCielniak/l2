# http_async - http.sl's server words for tasks of async.sl
#
# The same requests and responses, read and written on non-blocking sockets:
# while one connection waits for its client, the scheduler runs the others.
#
#   fd set_nonblocking drop
#   req fd http_read_async if
#       fd "200 OK" "text/plain" "hi\n" 1 http_respond_async drop
#   end

import stdlib.sl
import async.sl
import strbuf.sl
import http.sl
import short_circuit.sl

#__http_read_on [*, req:ptr | fd:Fd] -> [* | ok:flag]
# http_read_async's loop, behind the bytes the request has.
word __http_read_on
    while over http_wants_more? do
        over http_room 2 pick -rot async_read
        dup 0 <= if
            drop break
        else
            2 pick swap http_add_read
        end
    end
    drop http_finish_read
end

#http_read_async [*, req:ptr | fd:Fd] -> [* | ok:flag]
# http_read on a non-blocking fd: waits for the client without blocking the
# other tasks.  1 when a request line was read.
word http_read_async
    over http_request_reset
    __http_read_on
end

#http_read_next_async [*, req:ptr | fd:Fd] -> [* | ok:flag]
# http_read_next on a non-blocking fd: the next request of a connection, also
# when the client sent it before the last one was answered.
word http_read_next_async
    let req fd:Fd in req http_next_request and-if req fd __http_read_on end end
end

#http_read_body_async [*, req:ptr, fd:Fd | max:int] -> [*, addr:ptr, len:int | ok:flag]
# http_read_body on a non-blocking fd.
word http_read_body_async
    let req fd:Fd max in
        req max _http_body_start let sb len in
            # (freed too when the task is cancelled while the client is slow)
            defer sb if sb strbuf_free end end
            sb 0 == if 0 0 0 ret end
            while sb strbuf_len len < do
                fd sb len _http_body_room async_read
                dup 0 <= if drop 0 0 0 ret end
                let n in req sb n _http_body_add end
            end
            sb strbuf_detach 1
            0 as ptr sb!
        end
    end
end

#http_send_async [*, fd:Fd | sb:ptr] -> [* | written:int]
# Writes the buffer's contents to fd and frees the buffer; the bytes
# written, or a negative errno.
word http_send_async
    let fd sb in
        # (freed too when the task is cancelled while the client is slow)
        defer sb strbuf_free end
        fd sb strbuf_str async_write_all
    end
end

#http_respond_async [*, fd:Fd, status_addr:ptr, status_len:int, type_addr:ptr, type_len:int, body_addr:ptr, body_len:int | with_body:flag] -> [* | written:int]
# http_respond on a non-blocking fd.
word http_respond_async
    http_build_response http_send_async
end
