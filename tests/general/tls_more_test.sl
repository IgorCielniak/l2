# tls.sl's words no other test calls: tls_ctx_trust_file (a PEM
# certificate this test writes, a file that does not exist, a file with no
# certificate in it), and tls_connect, tls_accept and tls_close on
# blocking sockets: the server runs in a child process on one end of a
# socket pair, with the certificate and key files (a self-signed EC
# certificate for "localhost", made once with the openssl command and
# valid until 2126); the client trusts the certificate file, exchanges
# bytes, and reads the server's close as 0.  A client asking for another
# host name is refused (62, host name mismatch), and so is one trusting
# nothing (18, self-signed).
import stdlib.sl
import str.sl
import fs.sl
import core/linux.sl
import net.sl
import process.sl
import tls.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# The certificate (CN and DNS name "localhost").
[*] -> [*, addr:ptr | len:int]
word cert-pem
    "-----BEGIN CERTIFICATE-----\nMIIBdDCCARqgAwIBAgIUTnylANREjLr5oQKXBEMLqgEproQwCgYIKoZIzj0EAwIw\nFDESMBAGA1UEAwwJbG9jYWxob3N0MCAXDTI2MTIxODE4Mjk0OVoYDzIxMjYxMTI0\nMTgyOTQ5WjAUMRIwEAYDVQQDDAlsb2NhbGhvc3QwWTATBgcqhkjOPQIBBggqhkjO\nPQMBBwNCAAT5jIDRxzoScaIemlaUxYKvUh7Oy6fd8fnF0Z9JlBJ4AGMRpdpMmAqr\nQYfhKoB+WerAs2V581uP3PbJYzzo3mZOo0gwRjAdBgNVHQ4EFgQUBqb99ipXvwRL\nOG7dOmF4lC3BcXowDwYDVR0TAQH/BAUwAwEB/zAUBgNVHREEDTALgglsb2NhbGhv\nc3QwCgYIKoZIzj0EAwIDSAAwRQIhAPY+aC5kcUKXcxEzXqKxpSoDLay7ReGBetkr\nOHDNuCa5AiA+8jkTdnSLsohp7prfAI6s5lSAkYhdMG4vUcFYQmFmHw==\n-----END CERTIFICATE-----\n"
end

# Its private key (a test key, of no use elsewhere).
[*] -> [*, addr:ptr | len:int]
word key-pem
    "-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgIWrFeNFF/EcCymsf\n1ndRwYEu9xvLWnWKJhDax9XfQmahRANCAAT5jIDRxzoScaIemlaUxYKvUh7Oy6fd\n8fnF0Z9JlBJ4AGMRpdpMmAqrQYfhKoB+WerAs2V581uP3PbJYzzo3mZO\n-----END PRIVATE KEY-----\n"
end

# /tmp/l2_tls_more_PID_NAME, a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word tmp-path
    "/tmp/l2_tls_more_" getpid as int int>str str_cat "_" str_cat 2swap str_cat
end

# The server, in the child: accepts the handshake, answers "ping" with
# "pong" and closes the TLS connection; then waits for the client to
# close the socket (so the client never writes to a closed one).  0, or 1
# when the handshake failed.
[*, ctx:ptr | fd:Fd] -> [* | code:any]
word serve
    16 alloc
    let ctx fd buf in
        ctx fd tls_accept
        0 == if
            let ssl in
                ssl buf 4 tls_read ignore drop
                ssl "pong" tls_write ignore drop
                ssl tls_close
            end
            0
        else
            dup if tls_free else drop end
            1
        end
        while fd buf 16 syscall.read 0 > do end
        buf 16 free
    end
end

# A server of sctx in a child process and a client of cctx for the host
# name, over a blocking socket pair: the handshake's result and the verify
# result; when it succeeded, "ping" sent, the answer, and the read after
# the server closed; then the child's exit code.
[*, sctx:ptr, cctx:ptr, host_addr:ptr | host_len:int] -> [*]
word session
    SOCK_STREAM socketpair ignore 16 alloc
    let sctx cctx ha hl cfd sfd buf in
        fork if "no fork" die end
        dup 0 == if
            drop cfd sock_close
            sctx sfd serve
            sfd sock_close buf 16 free
            exit
        end
        let pid in
            sfd sock_close
            cctx cfd ha hl tls_connect
            let ssl res in
                res as int puti 32 putc ssl tls_verify_result puti
                res 0 == if
                    32 putc
                    ssl "ping" tls_write either puti 32 putc
                    ssl buf 16 tls_read ignore buf swap write_buf 32 putc
                    ssl buf 16 tls_read either puti
                    ssl tls_close
                else
                    ssl if ssl tls_free end
                end
                cr
            end
            cfd sock_close
            pid 0 waitpid ignore nip exit_code puti cr
        end
        buf 16 free
    end
end

word main
    "cert.pem" tmp-path "key.pem" tmp-path "none.pem" tmp-path
    let c cn k kn x xn in
        c cn cert-pem file_write ignore
        k kn key-pem file_write ignore
        tls_server_ctx
        let sctx in
            sctx c cn k kn tls_ctx_cert_files puti cr
            # trusting the file: verified
            tls_client_ctx
            dup c cn tls_ctx_trust_file puti cr
            dup sctx swap "localhost" session
            # the certificate is not for this name
            dup sctx swap "example.com" session
            tls_ctx_free
            # trusting nothing of it
            tls_client_ctx
            dup sctx swap "localhost" session
            # files with no certificate: refused
            dup x xn tls_ctx_trust_file puti 32 putc
            dup k kn tls_ctx_trust_file puti cr
            tls_ctx_free
            # TLS 1.2 (SSL_CTRL_SET_MAX_PROTO_VERSION) with a cipher of today, and with one of before
            2 for i in
                tls_client_ctx
                dup c cn tls_ctx_trust_file drop
                dup 124 771 0 SSL_CTX_ctrl drop
                dup i if "ECDHE-ECDSA-AES128-SHA" else "ECDHE-ECDSA-AES128-GCM-SHA256" end drop SSL_CTX_set_cipher_list puti cr
                dup sctx swap "localhost" session
                tls_ctx_free
            end
            sctx tls_ctx_free
        end
        c cn unlink ignore k kn unlink ignore
        c cn str_free k kn str_free x xn str_free
    end
    0
end
