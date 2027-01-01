# tls - TLS connections through OpenSSL (libssl and libcrypto 3 or 4)
#
#   tls_client_ctx                    # checks servers against the system's CAs
#   dup fd "example.com" tls_connect  # ssl and 1 when the handshake succeeded
#   ... ssl buf len tls_write / tls_read ...
#   tls_close  fd sock_close  tls_ctx_free
#
#   tls_server_ctx
#   dup "cert.pem" "key.pem" tls_ctx_cert_files drop
#   dup client_fd tls_accept          # ssl and 1
#
# Importing the module links the program with libssl.so.3 and
# libcrypto.so.3, or the .so.4 ones where OpenSSL 3 is not installed (its
# flags line names both: the first installed is linked).  A client context checks the server's
# certificate chain against the system's trusted CAs and the host name
# given to tls_connect (also sent as SNI); TLS 1.2 is the oldest version
# either side accepts.  tls_ctx_trust_file and tls_ctx_trust_ctx add
# trusted certificates; tls_ctx_verify 0 turns checking off (the handshake
# then succeeds whatever tls_verify_result says).  tls_ctx_self_signed
# gives a context a new key and a self-signed certificate (for tests and
# local servers).
#
# The descriptor stays the caller's: tls_free and tls_close do not close
# it.  On a non-blocking socket, start with tls_new_client / tls_new_server
# and call tls_handshake, tls_read and tls_write again when they return
# TLS_WANT_READ or TLS_WANT_WRITE, once the socket is ready (sock_wait).
# Strings passed to OpenSSL are copied with a terminating NUL.
#
# The errors of tls_handshake, tls_read and tls_write are TLS_WANT_READ,
# TLS_WANT_WRITE, TLS_ERROR_SSL, TLS_ERROR_SYSCALL and TLS_ERROR (-2001 to
# -2005).  tls_verify_result tells why a certificate
# was refused (an X509_V_ERR_ code: 18 self-signed, 19 self-signed in the
# chain, 20 unknown issuer, 10 expired, 62 host name mismatch) and
# tls_error_string gives OpenSSL's last error as text.
#
# OpenSSL keeps per-thread state (its error queue, lock owners) in the C
# library's thread-local storage, which threads.sl threads share with the
# main thread: use this module from one thread only.

import stdlib.sl
import net.sl
import lang/gvars.sl

flags "-l libssl.so.3|libssl.so.4 -l libcrypto.so.3|libcrypto.so.4"

# The codes are -2001 to -2005, clear of Linux's errno numbers (-1 to -133) and of dns.sl's
# DNS_E_ codes (-1001 to -1007).
const TLS_WANT_READ -2001
const TLS_WANT_WRITE -2002
const TLS_ERROR_SSL -2003
const TLS_ERROR_SYSCALL -2004
const TLS_ERROR -2005
# room for tls_error_string and tls_peer_subject
const TLS_TEXT_SIZE 256

extern void* TLS_client_method()
extern void* TLS_server_method()
extern void* SSL_CTX_new(void* method)
extern void SSL_CTX_free(void* ctx)
extern long SSL_CTX_ctrl(void* ctx, int cmd, long larg, void* parg)
extern int SSL_CTX_set_cipher_list(void* ctx, char* list)
extern int SSL_CTX_set_default_verify_paths(void* ctx)
extern void SSL_CTX_set_verify(void* ctx, int mode, void* callback)
extern int SSL_CTX_load_verify_locations(void* ctx, const char* file, const char* path)
extern int SSL_CTX_use_certificate_chain_file(void* ctx, const char* file)
extern int SSL_CTX_use_PrivateKey_file(void* ctx, const char* file, int type)
extern int SSL_CTX_use_certificate(void* ctx, void* x509)
extern int SSL_CTX_use_PrivateKey(void* ctx, void* pkey)
extern int SSL_CTX_check_private_key(void* ctx)
extern void* SSL_CTX_get0_certificate(void* ctx)
extern void* SSL_CTX_get_cert_store(void* ctx)
extern int X509_STORE_add_cert(void* store, void* x509)
extern void* SSL_new(void* ctx)
extern void SSL_free(void* ssl)
extern int SSL_set_fd(void* ssl, int fd)
extern int SSL_get_fd(void* ssl)
extern long SSL_ctrl(void* ssl, int cmd, long larg, void* parg)
extern int SSL_set1_host(void* ssl, const char* host)
extern void SSL_set_connect_state(void* ssl)
extern void SSL_set_accept_state(void* ssl)
extern int SSL_do_handshake(void* ssl)
extern int SSL_read(void* ssl, void* buf, int len)
extern int SSL_write(void* ssl, void* buf, int len)
extern int SSL_get_error(void* ssl, int ret)
extern int SSL_shutdown(void* ssl)
extern long SSL_get_verify_result(void* ssl)
extern char* SSL_get_version(void* ssl)
extern void* SSL_get_current_cipher(void* ssl)
extern char* SSL_CIPHER_get_name(void* cipher)
extern void* SSL_get1_peer_certificate(void* ssl)
extern unsigned long ERR_peek_last_error()
extern void ERR_error_string_n(unsigned long e, char* buf, size_t len)
extern void ERR_clear_error()
extern void* EVP_PKEY_Q_keygen(void* libctx, const char* propq, const char* type, ...)
extern void EVP_PKEY_free(void* pkey)
extern void* EVP_sha256()
extern void* X509_new()
extern void X509_free(void* x509)
extern int X509_set_version(void* x509, long version)
extern void* X509_get_serialNumber(void* x509)
extern int ASN1_INTEGER_set(void* a, long v)
extern void* X509_getm_notBefore(void* x509)
extern void* X509_getm_notAfter(void* x509)
extern void* X509_gmtime_adj(void* t, long seconds)
extern int X509_set_pubkey(void* x509, void* pkey)
extern void* X509_get_subject_name(void* x509)
extern int X509_set_issuer_name(void* x509, void* name)
extern int X509_NAME_add_entry_by_txt(void* name, const char* field, int type, const char* bytes, int len, int loc, int set)
extern char* X509_NAME_oneline(void* name, char* buf, int size)
extern int X509_sign(void* x509, void* pkey, void* md)

# A NUL-terminated copy of the string (free it with __tls_cstr_free).
[*, addr:ptr | len:int] -> [* | cstr:ptr]
word __tls_cstr
    dup 1 + alloc
    let s n c in
        c s n memcpy 2drop
        c n + 0 u8!
        c
    end
end

# Frees a string from __tls_cstr.
[* | cstr:ptr] -> [*]
word __tls_cstr_free dup strlen 1 + free end

# A C string as an L2 string ("" for NULL).
[* | cstr:ptr] -> [*, addr:ptr | len:int]
word __tls_cstring dup 0 == if 0 else dup strlen end end

# A context for the method, accepting TLS 1.2 and later; 0 on failure.
[* | method:ptr] -> [* | ctx:ptr]
word __tls_ctx
    SSL_CTX_new
    dup 0 != if dup 123 771 0 SSL_CTX_ctrl drop end
end

# A client context verifying servers against the system's trusted CAs; 0
# on failure.
[*] -> [* | own ctx:ptr]
word tls_client_ctx
    TLS_client_method __tls_ctx
    dup 0 != if
        dup SSL_CTX_set_default_verify_paths drop
        dup 1 0 SSL_CTX_set_verify
    end
end

# A server context; give it a certificate (tls_ctx_cert_files or
# tls_ctx_self_signed).  0 on failure.  With TLS 1.2 it takes only ciphers
# whose keys are new for each connection and that find a changed byte
# (ECDHE with AES-GCM or ChaCha20): what every client of the last ten years has.
[*] -> [* | own ctx:ptr]
word tls_server_ctx
    TLS_server_method __tls_ctx
    dup 0 != if dup "ECDHE+AESGCM:ECDHE+CHACHA20" drop SSL_CTX_set_cipher_list drop end
end

# Releases the context (SSL_CTX_free).
[* | ctx:ptr] -> [*]
word tls_ctx_free SSL_CTX_free end

# 1: the peer must present a certificate that verifies (a client context's
# default; a server's then refuses a client with none, and needs the CAs
# to check them with: tls_ctx_trust_file); 0: anything is accepted (no
# protection against impostors).
[*, ctx:ptr | bool] -> [*]
word tls_ctx_verify 0 != if 3 else 0 end 0 SSL_CTX_set_verify end

# Trusts the CA certificates of a PEM file.
[*, ctx:ptr, path_addr:ptr | path_len:int] -> [* | ok:bool]
word tls_ctx_trust_file
    __tls_cstr
    let ctx p in
        ctx p 0 SSL_CTX_load_verify_locations 1 ==
        p __tls_cstr_free
    end
end

# The certificate chain and private key the context presents, from PEM
# files; 1 when both load and match.
[*, ctx:ptr, cert_addr:ptr, cert_len:int, key_addr:ptr | key_len:int] -> [* | ok:bool]
word tls_ctx_cert_files
    __tls_cstr -rot __tls_cstr swap
    let ctx cert key in
        ctx cert SSL_CTX_use_certificate_chain_file 1 ==
        ctx key 1 SSL_CTX_use_PrivateKey_file 1 == and
        dup if drop ctx SSL_CTX_check_private_key 1 == end
        cert __tls_cstr_free key __tls_cstr_free
    end
end

# Gives the context a new P-256 key and a self-signed certificate for the
# common name cn (a host name), valid from an hour ago for a day.
[*, ctx:ptr, cn_addr:ptr | cn_len:int] -> [* | ok:bool]
word tls_ctx_self_signed
    __tls_cstr
    let ctx cn in
        0 0 "EC" drop "P-256" drop 1 EVP_PKEY_Q_keygen
        X509_new
        let key x in
            key 0 != x 0 != and
            dup if
                drop
                x 2 X509_set_version drop
                x X509_get_serialNumber 1 ASN1_INTEGER_set drop
                x X509_getm_notBefore -3600 X509_gmtime_adj drop
                x X509_getm_notAfter 86400 X509_gmtime_adj drop
                x key X509_set_pubkey drop
                x X509_get_subject_name
                dup "CN" drop 4097 cn -1 -1 0 X509_NAME_add_entry_by_txt drop
                x swap X509_set_issuer_name drop
                x key EVP_sha256 X509_sign 0 >
                ctx x SSL_CTX_use_certificate 1 == and
                ctx key SSL_CTX_use_PrivateKey 1 == and
            end
            key if key EVP_PKEY_free end
            x if x X509_free end
        end
        cn __tls_cstr_free
    end
end

# Trusts the certificate the other context presents (a test server's
# self-signed one, for instance).
[*, ctx:ptr | other:ptr] -> [* | ok:bool]
word tls_ctx_trust_ctx
    SSL_CTX_get0_certificate
    dup 0 == if nip else
        swap SSL_CTX_get_cert_store swap X509_STORE_add_cert 1 ==
    end
end

# A client connection over the connected socket fd, for the host name
# (sent as SNI, and the name the certificate must carry when verifying;
# an empty name skips both): the handshake is still to be done
# (tls_handshake).  0 on failure.
[*, ctx:ptr, fd:Fd, host_addr:ptr | host_len:int] -> [* | own ssl:ptr]
word tls_new_client
    let ctx fd ha hl in
        ctx SSL_new
        dup 0 != if
            let ssl in
                ssl fd SSL_set_fd drop
                hl 0 > if
                    ha hl __tls_cstr
                    let host in
                        ssl 55 0 host SSL_ctrl 0 !=
                        ssl host SSL_set1_host 0 != and
                        host __tls_cstr_free
                    end
                else
                    1
                end
                # (no connection that would not check the name it was given)
                if
                    ssl SSL_set_connect_state
                    ssl
                else
                    ssl SSL_free 0
                end
            end
        end
    end
end
must-use

# A server connection over the accepted socket fd, the handshake still to
# be done.  0 on failure.
[*, ctx:ptr | fd:Fd] -> [* | own ssl:ptr]
word tls_new_server
    swap SSL_new
    dup 0 != if
        dup rot SSL_set_fd drop
        dup SSL_set_accept_state
    else
        nip
    end
end
must-use

# ret when positive, 0 for a closed connection, or the error.
[*, ssl:ptr | ret:int] -> [*, n:int | err:Err]
word __tls_result
    dup 0 > if nip else
        SSL_get_error
        dup 6 == if drop 0 else
        dup 2 == if drop TLS_WANT_READ else
        dup 3 == if drop TLS_WANT_WRITE else
        dup 1 == if drop TLS_ERROR_SSL else
        5 == if TLS_ERROR_SYSCALL else TLS_ERROR end
        end end end end
    end
    checked
end

# A write to a peer that is gone would end the process with SIGPIPE, and OpenSSL cannot be told to
# send without it: this thread holds the signal back meanwhile.

global _tls_no_sigpipe          # 1: the program ignores it, as a server does

# SIGPIPE held back: 1 when it was not before.
[*] -> [* | held:bool]
word __tls_hold
    _tls_no_sigpipe @ if 0 ret end
    4096 0 let pipe before in
        0 &pipe &before 8 syscall.rt_sigprocmask 0 == before 4096 band 0 == and
    end
end

# And no longer: one that waits by now goes, when the write failed.
[*, held:bool | failed:bool] -> [*]
word __tls_let_go
    4096 let held failed pipe in
        held not if ret end
        failed if
            16 alloc let none in
                none 16 memzero
                &pipe 0 none 8 syscall.rt_sigtimedwait drop
                none 16 free
            end
        end
        1 &pipe 0 8 syscall.rt_sigprocmask drop
    end
end

# Runs (or goes on with) the handshake: it is done when there is no error
# (TLS_WANT_READ / TLS_WANT_WRITE: call again when the socket is ready).
[* | ssl:ptr] -> [* | err:Err]
word tls_handshake
    # (SSL_get_error reads the error queue: nothing old in it)
    ERR_clear_error
    __tls_hold let held in dup SSL_do_handshake held over 1 != __tls_let_go end
    dup 1 == if 2drop 0 ret end
    __tls_result nip dup 0 == if drop TLS_ERROR end
end

# tls_new_client and its handshake on a blocking socket.  The connection is
# there also with an error (0 if none was made): tls_verify_result and
# tls_error_string tell what failed, tls_free frees it.
[*, ctx:ptr, fd:Fd, host_addr:ptr | host_len:int] -> [*, own ssl:ptr | err:Err]
word tls_connect
    tls_new_client
    dup 0 == if TLS_ERROR else dup tls_handshake end
end

# tls_new_server and its handshake on a blocking socket, as tls_connect.
[*, ctx:ptr | fd:Fd] -> [*, own ssl:ptr | err:Err]
word tls_accept
    tls_new_server
    dup 0 == if TLS_ERROR else dup tls_handshake end
end

# Reads up to len bytes (2^31 - 1 at most at a time): how many, 0 when the
# peer closed the connection.
[*, ssl:ptr, buf:ptr | len:int] -> [*, n:int | err:Err]
word tls_read
    ERR_clear_error
    2147483647 min
    2 pick -rot SSL_read __tls_result
end

# Writes the bytes (all of them on a blocking socket): how many.
[*, ssl:ptr, buf:ptr | len:int] -> [*, n:int | err:Err]
word tls_write
    dup 0 == if nip nip 0 else
        ERR_clear_error
        2147483647 min
        2 pick -rot __tls_hold let held in SSL_write held over 0 <= __tls_let_go end
        dup 0 == if TLS_ERROR fail-ret end __tls_result
    end
end

# Waits until the connection's socket has one of the events (a signal ends
# it too).
[*, ssl:ptr | events:int] -> [* | err:Err]
word __tls_wait
    swap SSL_get_fd as Fd swap -1 sock_wait nip
    dup -4 == if drop 0 end
end

# tls_write until every byte is written, waiting on the socket while it
# would block.
[*, ssl:ptr, buf:ptr | len:int] -> [* | err:Err]
word tls_write_all
    0
    let ssl buf len done in
        while done len < do
            ssl buf done + len done - tls_write
            dup TLS_WANT_READ == if 2drop ssl 1 __tls_wait ?ret continue end
            dup TLS_WANT_WRITE == if 2drop ssl 4 __tls_wait ?ret continue end
            ?ret
            done+!
        end
        0
    end
end

# Sends the close notification (SSL_shutdown's result: 0 when the peer's
# has not arrived yet, 1 when it has).
[* | ssl:ptr] -> [* | res:int]
word tls_shutdown __tls_hold let held in SSL_shutdown held 1 __tls_let_go end end

# Frees the connection (its socket stays open).
[* | ssl:ptr] -> [*]
word tls_free SSL_free end

# tls_shutdown and tls_free.
[* | ssl:ptr] -> [*]
word tls_close dup tls_shutdown drop SSL_free end

# 0 when the peer's certificate verified, else the X509_V_ERR_ code.
[* | ssl:ptr] -> [* | code:int]
word tls_verify_result SSL_get_verify_result end

# The protocol version, such as "TLSv1.3".
[* | ssl:ptr] -> [*, addr:ptr | len:int]
word tls_version SSL_get_version __tls_cstring end

# The cipher suite in use ("" before the handshake).
[* | ssl:ptr] -> [*, addr:ptr | len:int]
word tls_cipher
    SSL_get_current_cipher dup 0 == if 0 else SSL_CIPHER_get_name __tls_cstring end
end

# The subject of the peer's certificate in one line ("/CN=example.com"),
# written to buf (TLS_TEXT_SIZE bytes); "" when there is none.
[*, ssl:ptr | buf:ptr] -> [*, addr:ptr | len:int]
word tls_peer_subject
    swap SSL_get1_peer_certificate
    dup 0 == if drop 0 else
        let buf cert in
            cert X509_get_subject_name buf TLS_TEXT_SIZE X509_NAME_oneline drop
            cert X509_free
            buf dup strlen
        end
    end
end

# OpenSSL's last error as text, written to buf (TLS_TEXT_SIZE bytes; ""
# when there is none); the error queue is cleared.
[* | buf:ptr] -> [*, addr:ptr | len:int]
word tls_error_string
    ERR_peek_last_error
    dup 0 == if drop 0 else
        over TLS_TEXT_SIZE ERR_error_string_n
        dup strlen
    end
    ERR_clear_error
end
