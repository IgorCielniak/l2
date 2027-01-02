# web/client_tls - requests to http:// and https:// addresses, with headers
#
#   import web/client_tls.sl
#
#   "GET" "https://example.org/" "" "" 10000 https_ask let r err in
#       err if err https_error puts
#       else r http_resp_status puti cr r http_resp_body puts r http_resp_free end
#   end
#
#   "POST" url "Authorization: Bearer x\r\n" body 10000 https_ask
#
# The answer is web/client.sl's: http_resp_status, http_resp_header, http_resp_body,
# http_resp_free.  The server has to show a certificate for its name that the
# system trusts, or `https_ctx path tls_ctx_trust_file` has added.  Redirections are not followed.
#
# It links the program with OpenSSL (see tls.sl); web/client.sl's http_fetch does http:// alone.
# Each request has a connection of its own, and the words wait: in a program with
# tasks run them in a thread.

import ../stdlib.sl
import ../errno.sl
import ../threads.sl
import ../time.sl
import ../str.sl
import ../strbuf.sl
import ../fs.sl
import ../net.sl
import ../url.sl
import ../dns.sl
import ../tls.sl
import client.sl
import ../lang/short_circuit.sl

# What https_ask gives when the server is not who it should be, or speaks no TLS.
const E_HTTPS_TLS -1140

global __https_ctx

# The TLS context all requests use, a client's of tls.sl, 0 when there is none: with
# tls_ctx_trust_file it trusts one more certificate.
[*] -> [* | ctx:ptr]
word https_ctx
    __https_ctx @ dup if ret end drop
    tls_client_ctx let made in
        __https_ctx 0 made atomic_cas not if made if made tls_ctx_free end end
    end
    __https_ctx @
end

# Whether what ended with that goes on: a signal broke it off, and not the socket's time limit,
# which ends it ms after `from` (monotonic ns).
[*, err:Err, from:int | ms:int] -> [* | bool]
word __https_goes_on?
    let err from ms in
        err TLS_WANT_READ == err TLS_WANT_WRITE == or and-if monotonic_ns from - ms 1000000 * < end
    end
end

# TLS with that host, as tls_connect, on a socket whose time limit is ms.
[*, ctx:ptr, fd:Fd, host:str | ms:int] -> [*, own ssl:ptr | err:Err]
word _https_connect
    monotonic_ns let ctx fd:Fd host:str ms from in
        ctx fd host tls_new_client let ssl in
            ssl 0 == if 0 as ptr TLS_ERROR ret end
            begin ssl tls_handshake let err in err from ms __https_goes_on? not if ssl err ret end end again
        end
    end
end

# Sends the text.
[*, ssl:ptr, text:str | ms:int] -> [* | err:Err]
word __https_write
    monotonic_ns let ssl text:str ms from in
        while text.len 0 > do
            ssl text.ptr text.len tls_write let n err in
                err if err from ms __https_goes_on? not if err ret end continue end
                n text.ptr+!  n neg text.len+!  monotonic_ns from!
            end
        end
        0
    end
end

# What comes, as _http_receive.
[*, method:str, ssl:ptr | ms:int] -> [*, own a:ptr, n:int | err:Err]
word __https_read
    4096 strbuf_new monotonic_ns let m:str ssl ms sb from in
        begin
            sb 16384 strbuf_reserve sb!
            ssl sb strbuf_data sb strbuf_len + 16384 tls_read let n err in
                n 0 == if
                    err from ms __https_goes_on? if continue end
                    # (an end without TLS's own goodbye may be anybody's doing)
                    sb strbuf_detach err 0 == if 0 elif err TLS_WANT_READ == err TLS_WANT_WRITE == or if EAGAIN neg as Err else ECONNRESET neg as Err end ret
                end
                sb 8 + n +!  monotonic_ns from!
                sb _http_pass_over
                m sb strbuf_str _http_whole 1 == if sb strbuf_detach 0 ret end
            end
        again
    end
end

# Sends the request, with "Name: value\r\n" for each header more, and reads the
# whole response, waiting ms at each step: a resp (http_resp_free).  The errors
# are http_fetch's, and E_HTTPS_TLS.
[*, method:str, url:str, headers:str, body:str | ms:int] -> [*, own resp:ptr|0 | err:Err]
word https_ask
    let m:str u:str h:str b:str ms in
        u url_parse let url in
            url 0 == if EINVAL fail-ret end
            defer url url_free end
            url url_scheme "https" streq_ci let secure in
                secure or-if url url_scheme "http" streq_ci end and-if url url_host nip 0 > end not if EPROTONOSUPPORT fail-ret end
                url ms _http_dial ?ret let fd:Fd in
                    defer fd close ignore end
                    m url h b _http_request_text let sb in
                        defer sb strbuf_free end
                        secure not if
                            fd sb strbuf_str sock_send_all ?ret
                            m m fd _http_receive _http_response ret
                        end
                        https_ctx let ctx in
                            ctx 0 == if E_HTTPS_TLS fail-ret end
                            ctx fd url url_host ms _https_connect let ssl err in
                                defer ssl if ssl tls_free end end
                                err if E_HTTPS_TLS fail-ret end
                                ssl sb strbuf_str ms __https_write if EPIPE fail-ret end
                                m m ssl ms __https_read _http_response
                                ssl tls_shutdown drop
                            end
                        end
                    end
                end
            end
        end
    end
end

# What an error of https_ask means.
[* | err:Err] -> [* | text:str]
word https_error
    let e in
        e E_HTTPS_TLS == if "no safe connection: its certificate is not trusted, or it speaks no TLS"
        elif e E_HTTP_REACH == if "that address may not be called from here"
        elif e DNS_E_NAME == if "there is no such host"
        elif e -1000 < if "the host's address cannot be found"
        else e strerror end
    end
end
