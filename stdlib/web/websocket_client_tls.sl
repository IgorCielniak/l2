# web/websocket_client_tls - websocket_client.sl for wss:// addresses too
#
#   import web/websocket_client_tls.sl
#
#   "wss://example.org/feed" "" 10000 wss_connect let c:WsClient err in
#       err if err wss_error eputs 1 exit end
#       c "hello" wsc_send  ...  c wsc_free
#   end
#
# The server has to show a certificate for its name that the system trusts, or that
# `https_ctx path tls_ctx_trust_file` has added (web/client_tls.sl).  It links the program with OpenSSL.

import ../stdlib.sl
import ../tls.sl
import ../net.sl
import ../url.sl
import ../fs.sl
import client_tls.sl
import websocket_client.sl

[*, c:WsClient, buf:ptr, n:int | ms:int] -> [* | got:int]
word __wss_read
    let c:WsClient buf n ms in
        monotonic_ns 1000000 / ms + let until_ in
            begin
                c.link@ buf n tls_read let got err in
                    err 0 == if got dup 0 == if drop -1 end ret end
                    err TLS_WANT_READ == err TLS_WANT_WRITE == or not if -1 ret end
                    until_ monotonic_ns 1000000 / - 0 max ms!
                    c.fd@ err TLS_WANT_READ == if 1 else 4 end ms _wsc_wait dup 0 <= if ret end drop
                end
            again
        end
    end
end

[*, c:WsClient, a:ptr | n:int] -> [* | ok:bool]
word __wss_write
    let c:WsClient a n in
        while n 0 > do
            c.link@ a n tls_write let did err in
                err 0 == if a did + a! n did - n! continue end
                err TLS_WANT_READ == err TLS_WANT_WRITE == or not if 0 ret end
                c.fd@ err TLS_WANT_READ == if 1 else 4 end c.move_ms@ _wsc_wait 0 <= if 0 ret end
            end
        end
        1
    end
end

[* | ssl:ptr] -> [*]
word __wss_free tls_close end

# Reads and writes of the connection that would wait fail instead.
[* | fd:Fd] -> [* | err:Err]
word __wss_no_waits
    dup 3 0 syscall.fcntl checked ?ret          # F_GETFL
    2048 bor 4 swap syscall.fcntl               # O_NONBLOCK, F_SETFL
end

# TLS put on the connection, for the URL's host.
[*, c:WsClient | url:ptr] -> [* | err:Err]
word __wss_begin
    let c:WsClient url in
        https_ctx dup 0 == if drop E_HTTPS_TLS ret end
        c.fd@ url url_host c.move_ms@ _https_connect let ssl err in
            ssl 0 == if E_HTTPS_TLS ret end
            err if ssl tls_free E_HTTPS_TLS ret end
            ssl c.link! &__wss_read c.link_read! &__wss_write c.link_write! &__wss_free c.link_free!
        end
        # (from here on it waits by poll, so that no wait is longer than it may be)
        c.fd@ __wss_no_waits
    end
end

# Connects to a wss:// or ws:// address, as ws_connect, and with its errors and E_HTTPS_TLS.
[*, address:str, headers:str | ms:int] -> [*, own c:WsClient|0 | err:Err]
word wss_connect &__wss_begin _wsc_connect end

# What an error of wss_connect means.
[* | err:Err] -> [* | text:str]
word wss_error let e in e E_HTTPS_TLS == if e https_error else e wsc_error end end end
