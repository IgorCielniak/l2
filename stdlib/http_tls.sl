# http_tls - HTTPS for http_server.sl
#
#   s "0.0.0.0" 443 "cert.pem" "key.pem" &answer https_listen
#   s "0.0.0.0" 80 &http_to_https http_listen     # http:// goes to https://
#   s http_run
#
# The certificate file holds the server's certificate and those it was signed
# with, in that order; both files are PEM.  TLS 1.2 is the oldest version
# taken.  https_listen_ctx takes a context made with tls.sl's words instead of
# the files (tls_ctx_self_signed makes one for a test).
#
# A program that imports this file is linked with OpenSSL (see tls.sl).  Its
# requests are the same as over HTTP; req_secure? tells which it was.

import stdlib.sl
import async.sl
import tls.sl
import http_server.sl
import short_circuit.sl

extern long SSL_CTX_set_options(void* ctx, unsigned long options)

# Waits for what TLS needs next: 1, or 0 when that is nothing more.
[*, c:HttpConn | res:int] -> [* | more:bool]
word __https_wait
    let c:HttpConn res in
        res TLS_WANT_READ == if c.socket@ await_readable 1 ret end
        res TLS_WANT_WRITE == if c.socket@ await_writable 1 ret end
        0
    end
end

[* | c:HttpConn] -> [* | ok:bool]
word __https_open
    let c:HttpConn in
        c.listener@ HttpListener.data@ c.socket@ tls_new_server dup c.transport_data!
        0 == if 0 ret end
        begin
            c.transport_data@ tls_handshake let res in
                res 0 > if 1 ret end
                c res __https_wait not if 0 ret end
            end
        again
    end
end

[*, c:HttpConn, buf:ptr | n:int] -> [* | n:int]
word __https_read
    let c:HttpConn buf n in
        begin
            c.transport_data@ buf n tls_read let res in
                res 0 >= if res ret end
                c res __https_wait not if res ret end
            end
        again
    end
end

[*, c:HttpConn, buf:ptr | n:int] -> [* | ok:bool]
word __https_write
    let c:HttpConn buf n in
        begin
            # (all of it or nothing: again with the same bytes until it is out)
            c.transport_data@ buf n tls_write let res in
                res 0 > if 1 ret end
                c res __https_wait not if 0 ret end
            end
        again
    end
end

# Says goodbye, when there is anyone, and frees what TLS keeps.
[* | c:HttpConn] -> [*]
word __https_close
    let c:HttpConn in
        c.transport_data@ if
            c.transport_data@ tls_close
            0 as ptr c.transport_data!
        end
    end
end

global __https_words

[*] -> [* | t:HttpTransport]
word __https_transport
    __https_words @ dup if as HttpTransport ret end drop
    HttpTransport.size halloc as HttpTransport let t:HttpTransport in
        &__https_open t.open!
        &__https_read t.read!
        &__https_write t.write!
        &__https_close t.close!
        t __https_words!
        t
    end
end

# http_listen for HTTPS, with a server context of tls.sl that has its
# certificate.  The context is the listener's from now on.
[*, s:HttpServer, address:str, port:int, ctx:ptr | handler:ptr(HttpExchange -> )] -> [* | l:HttpListener]
word https_listen_ctx
    let s:HttpServer address:str port ctx handler in
        # (a connection that waits keeps no buffers: SSL_MODE_RELEASE_BUFFERS;
        # nor may a client ask for a new handshake: SSL_OP_NO_RENEGOTIATION)
        ctx 33 16 0 SSL_CTX_ctrl drop
        ctx 0x40000000 SSL_CTX_set_options drop
        s address port handler http_listen_new let l:HttpListener in
            ctx l.data!
            __https_transport l.transport!
            l
        end
    end
end

# http_listen for HTTPS with the certificate and key of two PEM files: 0 when
# they cannot be read or do not belong together.
[*, s:HttpServer, address:str, port:int, cert:str, key:str | handler:ptr(HttpExchange -> )] -> [* | ok:bool]
word https_listen
    tls_server_ctx let s:HttpServer address:str port cert:str key:str handler ctx in
        ctx 0 == if 0 ret end
        ctx cert key tls_ctx_cert_files not if ctx tls_ctx_free 0 ret end
        s address port ctx handler https_listen_ctx drop
        1
    end
end
must-use

# A handler for port 80: the same address with https://.  308 keeps what a form
# sent.
[* | x:HttpExchange] -> [*]
word http_to_https
    let x:HttpExchange in
        x req_host nip 0 == if 400 http_refuse end
        x 308 resp_status
        256 strbuf_new let sb in
            defer sb strbuf_free end
            sb "https://" strbuf_append
            # (the host without its port; an IPv6 address has colons in its [ ])
            x req_host let host:str in
                host ']' index_of_byte 1 + let from in
                    host.ptr from + host.len from - ':' index_of_byte
                    dup 0 < if drop host.len else from + end
                end
                host.ptr swap
            end strbuf_append
            x.head@ HttpHead.path@ strbuf_append
            x req_query nip if '?' strbuf_append_char x req_query strbuf_append end
            drop
            x "Location" sb strbuf_str resp_header
        end
    end
end
