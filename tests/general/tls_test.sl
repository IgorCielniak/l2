import stdlib.sl
import linux.sl
import net.sl
import tls.sl

# TLS through OpenSSL (stdlib/tls.sl) without a network: a server context
# with a new self-signed certificate for "localhost", and clients talking
# to it over a non-blocking socketpair in this one thread, the two
# handshakes stepped in turn (tls_handshake returning TLS_WANT_READ).  A
# client trusting the certificate connects and exchanges bytes both ways;
# one trusting nothing is refused (self-signed), one asking for another
# host name is refused (host mismatch), one not verifying connects; the
# close notification reads as 0.

#pair [*] -> [*, a | b]
# Two connected non-blocking stream sockets.
word pair
    16 alloc
    with sv in
        AF_UNIX SOCK_STREAM O_NONBLOCK bor 0 sv @ syscall.socketpair drop
        sv @ @ 4294967295 band
        sv @ 4 + @ 4294967295 band
        sv @ 16 free
    end
end

#handshake [*, cssl | sssl] -> [*, cres | sres]
# Steps both handshakes until each is done or failed (at most 50 rounds):
# the last results.
word handshake
    TLS_WANT_READ TLS_WANT_READ 0
    with c s cr sr k in
        while
            cr @ 1 != cr @ 0 < and cr @ TLS_WANT_READ == cr @ TLS_WANT_WRITE == or and
            sr @ 1 != sr @ 0 < and sr @ TLS_WANT_READ == sr @ TLS_WANT_WRITE == or and
            or k @ 50 < and
        do
            cr @ TLS_WANT_READ == cr @ TLS_WANT_WRITE == or if cr c @ tls_handshake ! end
            sr @ TLS_WANT_READ == sr @ TLS_WANT_WRITE == or if sr s @ tls_handshake ! end
            k k @ 1 + !
        end
        cr @ sr @
    end
end

#session [*, server_ctx, client_ctx, host_addr | host_len] -> [*]
# A client of client_ctx (for the host name) and a server of server_ctx
# over a socketpair: the handshake results and the verify result, then,
# when both succeeded, the version, the subject, and bytes both ways.
word session
    pair TLS_TEXT_SIZE alloc 64 alloc
    with sctx cctx ha hl cfd sfd text buf in
        cctx @ cfd @ ha @ hl @ tls_new_client
        sctx @ sfd @ tls_new_server
        with c s in
            c @ s @ handshake
            with cres sres in
                "handshake " write_buf cres @ puti " " write_buf sres @ puti
                " verify " write_buf c @ tls_verify_result puti cr
                cres @ 1 == sres @ 1 == and if
                    c @ tls_version write_buf " " write_buf
                    c @ tls_cipher nip 0 > puti " " write_buf
                    c @ text @ tls_peer_subject write_buf cr
                    s @ text @ tls_peer_subject "[" write_buf write_buf "]" puts
                    c @ "GET / HTTP/1.0\r\n" tls_write_all puti cr
                    s @ buf @ 64 tls_read buf @ swap write_buf
                    s @ "hello over TLS" tls_write puti cr
                    c @ buf @ 64 tls_read buf @ swap write_buf cr
                    # nothing more to read yet
                    c @ buf @ 64 tls_read puti cr
                    # the server closes: the client reads the end
                    s @ tls_shutdown puti cr
                    c @ buf @ 64 tls_read puti cr
                else
                    text @ tls_error_string nip 0 > puti cr
                end
            end
            c @ tls_free s @ tls_free
        end
        cfd @ sock_close sfd @ sock_close
        text @ TLS_TEXT_SIZE free buf @ 64 free
    end
end

word main
    tls_server_ctx
    with server in
        server @ 0 != puti cr
        server @ "localhost" tls_ctx_self_signed puti cr
        # missing files
        tls_server_ctx
        dup "/nonexistent/cert.pem" "/nonexistent/key.pem" tls_ctx_cert_files puti cr
        tls_ctx_free
        # OpenSSL's message for it, then none
        TLS_TEXT_SIZE alloc
        dup tls_error_string nip 0 > puti cr
        dup tls_error_string nip puti cr
        TLS_TEXT_SIZE free

        "trusted:" puts
        tls_client_ctx
        dup server @ tls_ctx_trust_ctx puti cr
        dup server @ swap "localhost" session
        "another host name:" puts
        dup server @ swap "example.com" session
        tls_ctx_free

        "not trusted:" puts
        tls_client_ctx
        dup server @ swap "localhost" session
        "not verified:" puts
        dup 0 tls_ctx_verify
        dup server @ swap "example.com" session
        tls_ctx_free

        server @ tls_ctx_free
    end
    0
end
