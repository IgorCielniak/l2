# web/client_tls - requests to http:// and https:// addresses, with headers
#
#   import client_tls.sl
#
#   "GET" "https://example.org/" "" "" 10000 https_ask let r in
#       r 0 < if r https_error puts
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

# All that comes, as fd_read_all.
[* | ssl:ptr] -> [*, own a:ptr, n:int | res:int]
word __https_read
    4096 strbuf_new 0 let ssl sb res in
        begin
            sb 16384 strbuf_reserve drop
            ssl sb strbuf_data sb strbuf_len + 16384 tls_read let n in
                n 0 <= if n res! break end
                sb 8 + n +!
            end
        again
        sb strbuf_detach res
    end
end

# Sends the request, with "Name: value\r\n" for each header more, and reads the
# whole response, waiting ms at each step: a resp (http_resp_free), or a negative
# error: http_fetch's, or E_HTTPS_TLS.
[*, method:str, url:str, headers:str, body:str | ms:int] -> [* | own resp:any]
word https_ask
    let m:str u:str h:str b:str ms in
        u url_parse let url in
            url 0 == if EINVAL neg ret end
            defer url url_free end
            url url_scheme "https" streq_ci let secure in
                secure or-if url url_scheme "http" streq_ci end and-if url url_host nip 0 > end not if EPROTONOSUPPORT neg ret end
                url ms _http_dial as Fd let fd:Fd in
                    fd as int 0 < if fd as int ret end
                    defer fd close ignore end
                    m url h b _http_request_text let sb in
                        defer sb strbuf_free end
                        secure not if
                            fd sb strbuf_str sock_send_all dup 0 < if ret end drop
                            fd fd_read_all _http_response ret
                        end
                        https_ctx let ctx in
                            ctx 0 == if E_HTTPS_TLS ret end
                            ctx fd url url_host tls_connect let ssl res in
                                defer ssl if ssl tls_free end end
                                res 1 != if E_HTTPS_TLS ret end
                                ssl sb strbuf_str tls_write_all 0 < if EPIPE neg ret end
                                ssl __https_read _http_response
                                ssl tls_shutdown drop
                            end
                        end
                    end
                end
            end
        end
    end
end
must-use

# What a negative result of https_ask is.
[* | error:int] -> [* | text:str]
word https_error
    let e in
        e E_HTTPS_TLS == if "no safe connection: its certificate is not trusted, or it speaks no TLS"
        elif e DNS_E_NAME == if "there is no such host"
        elif e -1000 < if "the host's address cannot be found"
        else e strerror end
    end
end
