# acme.sl: a server gets its certificate from an authority that is played here, which checks
# every signature, number and answer as a real one does.
import stdlib.sl
import web/acme.sl
import arena.sl
import str.sl
import strbuf.sl
import fmt.sl
import fs.sl
import hash.sl
import encoding.sl
import json.sl
import web/client.sl
import web/server.sl
import web/server_tls.sl
import tls.sl
import process.sl
import test.sl

extern void* d2i_PUBKEY(void* out, void* from, long len)
extern void* ECDSA_SIG_new()
extern int ECDSA_SIG_set0(void* sig, void* r, void* s)
extern int i2d_ECDSA_SIG(void* sig, void* out)
extern void* BN_bin2bn(void* from, int len, void* n)
extern int EVP_DigestVerifyInit(void* ctx, void* pctx, void* md, void* engine, void* key)
extern int EVP_DigestVerify(void* ctx, void* sig, size_t siglen, void* data, size_t len)
extern void* d2i_X509_REQ(void* out, void* from, long len)
extern void* X509_REQ_get_pubkey(void* req)
extern int X509_REQ_verify(void* req, void* key)
extern void* X509_REQ_get_extensions(void* req)
extern int X509_add_ext(void* x509, void* ext, int at)
extern int OPENSSL_sk_num(void* list)
extern void* OPENSSL_sk_value(void* list, int i)
extern int PEM_write_bio_X509(void* bio, void* x509)

global ca_port
global web_port
global safe_port
global ca_pid
global web_pid
global dir_a
global dir_n
global nonce            # the one that was given last, a number
global given            # the one the request has to have
global account          # the account's key as JSON, "" until there is one
global account_len
global refused          # how many requests were told their nonce is too old
global orders
global shown            # the name was shown to be theirs
global made
global made_len
global days_left        # of the certificates that are given
global the_web

[*] -> [* | dir:str] word dir dir_a @ dir_n @ end

# In this test nothing that is made for an answer is freed.
[* | s:str] -> [* | s:str]
word unb64
    let s:str in
        s str_copy let c:str in
            c.len for i in c.ptr i + let p in p u8@ '-' == if p '+' u8! end p u8@ '_' == if p '/' u8! end end end
            c "===" drop 4 c.len 4 % - 4 % str_cat base64_decode drop
        end
    end
end

[* | what:str] -> [*]
word bad let what:str in "the authority: " what str_cat eputs 400 http_refuse end end

[*, j:ptr | name:str] -> [* | s:str]
word text_of json_get dup if json_str else drop "" end end

[* | path:str] -> [* | s:str]
word there_ let p:str in ca_port @ p "http://127.0.0.1:%d%s" sprintf end end

# The key of a JWK.
[* | jwk:ptr] -> [* | key:ptr]
word key_of
    let j in
        "3059301306072a8648ce3d020106082a8648ce3d03010703420004" from_hex drop j "x" text_of unb64 str_cat j "y" text_of unb64 str_cat
        let der:str in
            der.len 91 assert=
            der.ptr let at in 0 as ptr &at der.len d2i_PUBKEY end
        end
    end
end

[* | jwk:ptr] -> [* | s:str]
word print_of
    32 halloc let j out in
        j "x" text_of j "y" text_of "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"%s\",\"y\":\"%s\"}" sprintf out sha256
        out 32 base64url_encode
    end
end

[*, key:ptr, text:str | sig:str] -> [* | ok:bool]
word signed?
    let key text:str sig:str in
        sig.len 64 != if 0 ret end
        ECDSA_SIG_new 200 halloc EVP_MD_CTX_new let two der ctx in
            two sig.ptr 32 0 as ptr BN_bin2bn sig.ptr 32 + 32 0 as ptr BN_bin2bn ECDSA_SIG_set0 drop
            der let at in
                two &at i2d_ECDSA_SIG let n in
                    ctx 0 as ptr EVP_sha256 0 as ptr key EVP_DigestVerifyInit drop
                    ctx der n text EVP_DigestVerify 1 ==
                end
            end
        end
    end
end

[* | x:HttpExchange] -> [*]
word new_nonce
    nonce @ given!  nonce @ 1 + nonce!
    nonce @ int>str let n:str in "Replay-Nonce" n resp_header end
end

# Reads a request as one has to be: its payload.
[* | x:HttpExchange] -> [* | payload:str]
word read_
    let x:HttpExchange in
        x "Content-Type" req_field drop "application/jose+json" assert-str=
        x req_body json_parse let j in
            j "protected" text_of unb64 json_parse let head in
                head "alg" text_of "ES256" assert-str=
                head "url" text_of x req_path there_ streq not if "another address" bad end
                head "nonce" text_of parse_int drop given @ != if "a nonce that was not given" bad end
                head "jwk" json_get let jwk in
                    jwk 0 == if head "kid" text_of "/account/7" there_ assert-str= account @ account_len @ json_parse jwk! end
                    jwk key_of j "protected" text_of j "payload" text_of "%s.%s" sprintf j "signature" text_of unb64 signed? not if "a wrong signature" bad end
                    head "jwk" json_get if 512 strbuf_new jwk json_emit strbuf_str account_len! account! end
                end
            end
            j "payload" text_of unb64
        end
    end
end

# The names a request for a certificate is for, and the certificate of 90 days.
[* | der:str] -> [* | pem:str]
word certified
    let der:str in
        der.ptr let at in 0 as ptr &at der.len d2i_X509_REQ end let req in
            req 0 != assert-true
            req req X509_REQ_get_pubkey X509_REQ_verify 1 assert=
            X509_new 0 0 "EC" drop "P-256" drop 1 EVP_PKEY_Q_keygen BIO_s_mem BIO_new 8192 halloc let x key bio buf in
                x 2 X509_set_version drop
                x X509_get_serialNumber 77 ASN1_INTEGER_set drop
                x X509_getm_notBefore days_left @ 90 - 86400 * X509_gmtime_adj drop
                x X509_getm_notAfter days_left @ 86400 * X509_gmtime_adj drop
                x req X509_REQ_get_pubkey X509_set_pubkey drop
                x X509_get_subject_name dup "CN" drop 4097 "from the authority\0" drop -1 -1 0 X509_NAME_add_entry_by_txt drop
                x swap X509_set_issuer_name drop
                req X509_REQ_get_extensions let list in
                    list OPENSSL_sk_num for i in x list i OPENSSL_sk_value -1 X509_add_ext drop end
                end
                x key EVP_sha256 X509_sign drop
                bio x PEM_write_bio_X509 drop
                buf bio buf 8192 BIO_read
            end
        end
    end
end

[*] -> [* | state:str]
word name_state shown @ match [0] => "pending" [1] => "valid" [_] => "invalid" end end

[* | x:HttpExchange] -> [*]
word authority
    let x:HttpExchange in
        x new_nonce
        x req_path let path:str in
            path "/dir" streq if
                x "/nonce" there_ "/account" there_ "/order" there_ "{\"newNonce\":\"%s\",\"newAccount\":\"%s\",\"newOrder\":\"%s\"}" sprintf resp_write ret
            end
            path "/nonce" streq if ret end
            # (the first is told that its nonce is too old)
            refused @ 0 == if
                1 refused!  x 400 resp_status  x "{\"type\":\"urn:ietf:params:acme:error:badNonce\",\"detail\":\"too old\"}" resp_write ret
            end
            x read_ let said:str in
                path "/account" streq if
                    said "{\"termsOfServiceAgreed\":true,\"contact\":[\"mailto:me@a.test\"]}" assert-str=
                    x 201 resp_status  x "Location" "/account/7" there_ resp_header  x "{\"status\":\"valid\"}" resp_write ret
                end
                path "/order" streq if
                    said "limited.test" contains? if
                        x 429 resp_status  x "{\"type\":\"urn:ietf:params:acme:error:rateLimited\",\"detail\":\"too many certificates\",\"subproblems\":[{\"detail\":\"wait a week\"}]}" resp_write ret
                    end
                    said "ip" contains? if
                        said "{\"identifiers\":[{\"type\":\"ip\",\"value\":\"127.0.0.1\"},{\"type\":\"ip\",\"value\":\"2001:db8::7\"}],\"profile\":\"shortlived\"}" assert-str=
                    else
                        said "{\"identifiers\":[{\"type\":\"dns\",\"value\":\"a.test\"},{\"type\":\"dns\",\"value\":\"www.a.test\"}]}" assert-str=
                    end
                    orders @ 1 + orders!  0 shown!  0 made_len!
                    x 201 resp_status  x "Location" "/order/1" there_ resp_header
                    x "/authz/1" there_ "/finalize" there_ "{\"status\":\"pending\",\"authorizations\":[\"%s\"],\"finalize\":\"%s\"}" sprintf resp_write ret
                end
                path "/authz/1" streq if
                    x name_state name_state "/challenge/1" there_
                    "{\"status\":\"%s\",\"identifier\":{\"type\":\"dns\",\"value\":\"a.test\"},\"challenges\":[{\"type\":\"dns-01\",\"url\":\"-\",\"token\":\"x\"},{\"type\":\"http-01\",\"status\":\"%s\",\"url\":\"%s\",\"token\":\"tok-en_1\",\"error\":{\"detail\":\"the answer was another\"}}]}" sprintf resp_write ret
                end
                path "/challenge/1" streq if
                    said "{}" assert-str=
                    web_port @ "http://127.0.0.1:%d/.well-known/acme-challenge/tok-en_1" sprintf http_get ignore let r in
                        r 0 > and-if r http_resp_body account @ account_len @ json_parse print_of "tok-en_1.%s" sprintf streq end if 1 else 2 end shown!
                    end
                    x "{\"status\":\"processing\"}" resp_write ret
                end
                path "/finalize" streq if
                    shown @ 1 assert=
                    said json_parse "csr" text_of unb64 certified made_len! made!
                    x "{\"status\":\"processing\"}" resp_write ret
                end
                path "/order/1" streq if
                    x "/finalize" there_ "/certificate" there_ "{\"status\":\"valid\",\"finalize\":\"%s\",\"certificate\":\"%s\"}" sprintf resp_write ret
                end
                path "/certificate" streq if x made @ made_len @ resp_write ret end
            end
        end
        404 http_refuse
    end
end

[* | x:HttpExchange] -> [*]
word hello "hello" resp_write end

[* | s:HttpServer] -> [* | pid:int]
word beside_
    let s:HttpServer in
        fork if "no fork" die end let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid as int
        end
    end
end

[* | l:HttpListener] -> [* | port:int]
word opened let l:HttpListener in l http_listener_open 0 assert= l http_listener_port end end

[*] -> [*]
word begin_
    "/tmp/l2_acme_XXXXXX" mkdtemp 0 assert= dir_n! dir_a!
    days_left @ 0 == if 90 days_left! end
    http_server_new http_server_new let ca:HttpServer web:HttpServer in
        ca "127.0.0.1" 0 &authority http_listen_new opened ca_port!
        "/dir" there_ acme_server  "me@a.test" acme_email
        web "127.0.0.1" 0 "a.test www.a.test" dir "certs" path_join &hello https_listen_acme
        web.listeners@ opened safe_port!
        web "127.0.0.1" 0 &acme_or_https http_listen_new opened web_port!
        web the_web!
        ca beside_ ca_pid!
        web beside_ web_pid!
    end
end

[* | days:int] -> [*]
word in_days days_left! end

# The server ended and starts anew, at the same addresses.
[*] -> [*]
word web_again the_web @ as HttpServer beside_ web_pid! end

[*] -> [*]
word end_
    ca_pid @ as Pid SIGKILL kill ignore web_pid @ as Pid SIGTERM kill ignore
    ca_pid @ as Pid wait_code ignore web_pid @ as Pid wait_code 0 assert=
    dir rm_tree 0 assert=
end

# Whom the server's certificate is of.
[*] -> [* | who:str]
word shows
    tls_client_ctx INADDR_LOOPBACK safe_port @ tcp_connect 0 assert= TLS_TEXT_SIZE halloc let ctx fd:Fd buf in
        ctx 0 tls_ctx_verify
        ctx fd "a.test" tls_connect 0 assert= let ssl in ssl buf tls_peer_subject ssl tls_free end
        fd close ignore ctx tls_ctx_free
    end
end

# Waits until the certificate is that one's.
[* | who:str] -> [* | ok:bool]
word comes let who:str in 100 for shows who streq if 1 ret end 100 sleep_ms end 0 end end

[* | name:str] -> [* | path:str]
word at_ let name:str in dir "certs" path_join name path_join end end

suite "acme"

test "a server gets its certificate, shows it, and keeps it"
    begin_
    defer end_ end
    "/CN=from the authority" comes assert-true
    "a.test www.a.test" "certs" let names_:str d:str in
        names_ dir d path_join acme_left 3600 + 86400 / 90 assert=
        "www.a.test" dir d path_join acme_left 0 > assert-true
        # (not for a name it does not have)
        "a.test b.test" dir d path_join acme_left 0 assert=
    end
    "cert.pem" at_ file_read 0 assert= "-----BEGIN PRIVATE KEY-----" starts_with? assert-true
    "account.pem" at_ file_read 0 assert= "PRIVATE KEY" contains? assert-true
    # (the answer is not left lying there)
    "answers/tok-en_1" at_ exists? assert-false
    "failed" at_ exists? assert-false
end

test "a certificate for addresses"
    begin_
    defer end_ end
    "/CN=from the authority" comes assert-true
    dir "certs" path_join let d:str in
        "127.0.0.1 2001:db8::7" d acme_get "" assert-str=
        "127.0.0.1" d acme_left 0 > assert-true
        "2001:db8:0::7" d acme_left 0 > assert-true
        "127.0.0.2" d acme_left 0 assert=
        "a.test" d acme_left 0 assert=
    end
end

test "port 80 sends the rest to https"
    begin_
    defer end_ end
    "/ /x?y /.well-known/acme-challenge/ /.well-known/acme-challenge/none /.well-known/acme-challenge/..%2f..%2faccount.pem /.well-known/acme-challenge/../account.pem"
    " " split foreach let path:str in
        web_port @ path "http://127.0.0.1:%d%s" sprintf http_get ignore assert-found let r in
            r http_resp_status is? [308 | 400] assert-true
            r http_resp_body "KEY" contains? assert-false
        end
    end end
end

test "why there is none is told, and it waits before it tries again"
    begin_
    defer end_ end
    "/CN=from the authority" comes assert-true
    "limited.test" "other" let name:str d:str in
        name dir d path_join acme_get "too many certificates; wait a week" assert-str=
        dir d path_join "failed" path_join file_read 0 assert= "1 " starts_with? assert-true
        name dir d path_join acme_get "too many certificates; wait a week" assert-str=
        dir d path_join "failed" path_join file_read 0 assert= "2 " starts_with? assert-true
        name dir d path_join acme_left 0 assert=
    end
    "http://127.0.0.1:1/dir" acme_server
    name_there acme_get "http://127.0.0.1:1/dir: Connection refused" assert-str=
end

[*] -> [*, names:str | dir:str]
word name_there "a.test" dir "third" path_join end

test "until there is one the server shows its own"
    begin_
    defer end_ end
    # (it is told to end once it runs)
    shows 2drop
    web_pid @ as Pid SIGTERM kill ignore web_pid @ as Pid wait_code 0 assert=
    dir "certs" path_join rm_tree 0 assert=
    # (nobody is there to ask)
    "http://127.0.0.1:1/dir" acme_server
    web_again
    shows "/CN=a.test" assert-str=
    30 for "failed" at_ exists? if break end 100 sleep_ms end
    "failed" at_ file_read 0 assert= "1 " starts_with? assert-true
    "cert.pem" at_ exists? assert-false
end

# A server that finds a certificate of so many days gets another one, or keeps it.
test-each "renewed when a third of its time is left" ( 90 0 ) ( 31 0 ) ( 29 1 )
    let days other in
        days in_days begin_
        defer end_ end
        "/CN=from the authority" comes assert-true
        "cert.pem" at_ file_read 0 assert= let before:str in
            web_pid @ as Pid SIGTERM kill ignore web_pid @ as Pid wait_code 0 assert=
            web_again
            0 let changed in
                20 for "cert.pem" at_ file_read ignore before streq not if 1 changed! break end 100 sleep_ms end
                changed other assert=
            end
        end
    end
end
