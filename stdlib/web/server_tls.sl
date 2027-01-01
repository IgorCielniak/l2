# web/server_tls - HTTPS for web/server.sl
#
#   s "0.0.0.0" 443 "cert.pem" "key.pem" &answer https_listen
#   s "0.0.0.0" 80 &http_to_https http_listen     # http:// goes to https://
#   s http_run
#
# The certificate file holds the server's certificate and those it was signed
# with, in that order; both files are PEM, and may be one file.  When they
# change, new connections get the new certificate, without a restart (acme.sl
# gets certificates and renews them by itself).  TLS 1.2 is the oldest version
# taken.  https_listen_ctx takes a context made with tls.sl's words instead of
# the files (tls_ctx_self_signed makes one for a test).
#
# A program that imports this file is linked with OpenSSL (see tls.sl).  Its
# requests are the same as over HTTP; req_secure? tells which it was.  A client is told
# that it may speak HTTP/2 or HTTP/3 when the server does (http2.sl, http3.sl).

import ../stdlib.sl
import ../fs.sl
import ../hma.sl
import ../str.sl
import ../time.sl
import ../async.sl
import ../tls.sl
import server.sl
import ../lang/short_circuit.sl

extern long SSL_CTX_set_options(void* ctx, unsigned long options)
extern int SSL_has_pending(void* ssl)
extern void SSL_CTX_set_alpn_select_cb(void* ctx, void* cb, void* arg)

# How often it is looked whether the certificate's files are others by now.
const __HTTPS_LOOK_MS 2000

# What a listener keeps.
struct HttpsData
    field ctx ptr               # tls.sl's context for new connections
    field cert str              # the files, "" when the context was given
    field key str
    field changed i64           # when the certificate's file was written (ns), 0: it is not there
    field looked i64            # when that was last asked (monotonic ms)
end

# OpenSSL asks which of the protocols the client names (each a byte that is its length,
# and its name) it is to be: HTTP/2 when the server speaks it (http2.sl), else HTTP/1.1.
# With neither, the handshake fails.
[*, ssl:ptr, out:ptr, out_len:ptr, names:ptr, n:int | arg:ptr] -> [* | result:int]
word __https_protocol
    drop let ssl out out_len names n in
        0 as ptr let best in
            while n 1 > do
                names u8@ let len in
                    len n >= if break end
                    names 1 + len let name:str in
                        name "h2" streq http_server HttpServer.http2@ 0 != and if names best! break end
                        name "http/1.1" streq if names best! end
                    end
                    len 1 + dup names + names! neg n + n!
                end
            end
            best 0 == if 2 ret end      # SSL_TLSEXT_ERR_ALERT_FATAL
            out best 1 + !
            out_len best u8@ u8!
        end
        0
    end
end
callback int __https_protocol(void* ssl, void* out, void* out_len, void* names, unsigned int n, void* arg)

# The context packs its sessions as the other processes of the server do
# (SSL_CTRL_SET_TLSEXT_TICKET_KEYS).
[* | ctx:ptr] -> [*]
word _https_tickets
    let ctx in
        http_server and-if http_server HttpServer.tickets@ end if ctx 59 80 http_server HttpServer.tickets@ SSL_CTX_ctrl drop end
    end
end

# Takes the context for new connections.  Those that are open keep the old one.
[*, d:HttpsData | ctx:ptr] -> [*]
word __https_ctx!
    let d:HttpsData ctx in
        # (a connection that waits keeps no buffers: SSL_MODE_RELEASE_BUFFERS; the
        # certificate's chain is what its file has, and not looked for at each handshake:
        # SSL_MODE_NO_AUTO_CHAIN; nor may a client ask for a new handshake:
        # SSL_OP_NO_RENEGOTIATION)
        ctx 33 24 0 SSL_CTX_ctrl drop
        ctx 0x40000000 SSL_CTX_set_options drop
        # (what came is read at once, not each record's length and then the rest:
        # SSL_CTRL_SET_READ_AHEAD)
        ctx 41 1 0 SSL_CTX_ctrl drop
        ctx __https_protocol.cb 0 SSL_CTX_set_alpn_select_cb
        ctx _https_tickets
        d.ctx@ if d.ctx@ tls_ctx_free end
        ctx d.ctx!
    end
end

# Reads the files: 0 when they cannot be read or do not belong together.
[* | d:HttpsData] -> [* | ok:bool]
word __https_load
    tls_server_ctx let d:HttpsData ctx in
        ctx 0 == if 0 ret end
        d.cert@ file_mtime_ns ignore d.changed!
        ctx d.cert@ d.key@ tls_ctx_cert_files not if ctx tls_ctx_free 0 ret end
        d ctx __https_ctx!
        1
    end
end

# Reads the files again when they are others.  Those that cannot be used
# change nothing.
[* | d:HttpsData] -> [*]
word _https_look
    monotonic_ns 1000000 / let d:HttpsData now in
        d.cert@ nip 0 == or-if now d.looked@ - __HTTPS_LOOK_MS < end if ret end
        now d.looked!
        d.cert@ file_mtime_ns ignore let at in at and-if at d.changed@ != end if d __https_load drop end end
    end
end

# Waits for what TLS needs next: 1, or 0 when that is nothing more.
[*, c:HttpConn | err:Err] -> [* | more:bool]
word __https_wait
    let c:HttpConn err in
        err TLS_WANT_READ == if c.socket@ await_readable 1 ret end
        err TLS_WANT_WRITE == if c.socket@ await_writable 1 ret end
        0
    end
end

[* | c:HttpConn] -> [* | ok:bool]
word __https_open
    let c:HttpConn in
        c.listener@ HttpListener.data@ as HttpsData let d:HttpsData in
            d _https_look
            d.ctx@ c.socket@ tls_new_server dup c.transport_data!
        end
        0 == if 0 ret end
        begin
            # (http_run has the process ignore it)
            1 _tls_no_sigpipe!
            c.transport_data@ tls_handshake let err in
                err 0 == if 1 ret end
                c err __https_wait not if 0 ret end
            end
        again
    end
end

[*, c:HttpConn, buf:ptr | n:int] -> [* | n:int]
word __https_read
    let c:HttpConn buf n in
        begin
            c.transport_data@ buf n tls_read let got err in
                err 0 == if got ret end
                c err __https_wait not if err as int ret end
                c.stirs@ c.waits_to@ 0 == and if HTTP_STIRRED ret end
            end
        again
    end
end

# Until the client sends something, unless TLS has it already.
[* | c:HttpConn] -> [*]
word __https_ready let c:HttpConn in c.transport_data@ SSL_has_pending not if c.socket@ await_readable end end end

[*, c:HttpConn, buf:ptr | n:int] -> [* | ok:bool]
word __https_write
    let c:HttpConn buf n in
        begin
            # (all of it or nothing: again with the same bytes until it is out)
            c.transport_data@ buf n tls_write nip let err in
                err 0 == if 1 ret end
                c err __https_wait not if 0 ret end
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

# (its context was made before the server knew what the processes share)
[* | l:HttpListener] -> [*]
word _https_start HttpListener.data@ as HttpsData HttpsData.ctx@ _https_tickets end

global __https_words

[*] -> [* | t:HttpTransport]
word __https_transport
    __https_words @ dup if as HttpTransport ret end drop
    HttpTransport.size halloc as HttpTransport let t:HttpTransport in
        t HttpTransport.size memzero
        &__https_open t.open!
        &__https_read t.read!
        &__https_ready t.ready!
        &__https_write t.write!
        &__https_close t.close!
        &_https_start t.start!
        t __https_words!
        t
    end
end

# http_listen for HTTPS, with a server context of tls.sl that has its
# certificate.  The context is the listener's from now on.
[*, s:HttpServer, address:str, port:int, ctx:ptr | handler:ptr(HttpExchange -> )] -> [* | l:HttpListener]
word https_listen_ctx
    let s:HttpServer address:str port ctx handler in
        s address port handler http_listen_new HttpsData.size halloc as HttpsData let l:HttpListener d:HttpsData in
            d HttpsData.size memzero
            d ctx __https_ctx!
            d l.data!
            __https_transport l.transport!
            s.http3@ if s l s.http3@ call end
            l
        end
    end
end

# From now on the listener's certificate comes from these files, when they change after that time.
[*, l:HttpListener, cert:str, key:str | changed:int] -> [*]
word _https_files!
    let l:HttpListener cert:str key:str changed in
        l.data@ as HttpsData let d:HttpsData in
            cert str_copy d.cert!  key str_copy d.key!  changed d.changed!
        end
    end
end

# http_listen for HTTPS with the certificate and key of two PEM files: 0 when
# they cannot be read or do not belong together.
[*, s:HttpServer, address:str, port:int, cert:str, key:str | handler:ptr(HttpExchange -> )] -> [* | ok:bool]
word https_listen
    tls_server_ctx let s:HttpServer address:str port cert:str key:str handler ctx in
        ctx 0 == if 0 ret end
        cert file_mtime_ns ignore let changed in
            ctx cert key tls_ctx_cert_files not if ctx tls_ctx_free 0 ret end
            s address port ctx handler https_listen_ctx cert key changed _https_files!
        end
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
