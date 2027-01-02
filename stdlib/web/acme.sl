# web/acme - certificates that a server gets and renews by itself, from Let's Encrypt
#
#   word answer ... end
#   word main
#       http_server_new let s:HttpServer in
#           s "0.0.0.0" 443 "example.org www.example.org" "certs" &answer https_listen_acme
#           s "0.0.0.0" 80 &acme_or_https http_listen
#           s http_run
#       end
#   end
#
# The directory gets two files: account.pem (the key we are known by there) and
# cert.pem (the certificate and its key), which only the owner can read.  Until
# the first certificate is there the server shows one it made itself, which
# browsers warn about; that takes some seconds.  It is renewed when a third of
# its time is left.
#
# The names have to lead to this machine, and port 80 of it has to be open: that
# is how the other side sees that the names are ours (RFC 8555, "http-01").  On
# port 80 acme_or_https answers it and sends everything else to https://; a
# handler of your own asks acme_answer first.
#
# An address works in place of a name, "203.0.113.7" or "2001:db8::7", one that the whole
# internet can reach.  Its certificate is good for six days (the profile "shortlived").
#
# By using it you agree to the terms of who gives the certificates
# (https://letsencrypt.org/repository/).  acme_server names another one, and
# acme_email an address for their mails; both before https_listen_acme.
# ACME_TRY is Let's Encrypt's for trying: it has no strict limits, and
# browsers do not trust its certificates.
#
# In a program without web/server.sl's loop:
#
#   "example.org" "certs" acme_left      # seconds the certificate is good for, 0: there is none
#   "example.org" "certs" acme_get       # gets one, waiting: "" or why not (str_free)
#
# with something on port 80 that serves DIR/answers/TOKEN at
# /.well-known/acme-challenge/TOKEN.
#
# What goes wrong is said on stderr, and it is tried again: after 5 minutes, then
# each time after twice as long, up to 12 hours.  Several workers (web/workers.sl)
# and several programs may share the directory: one of them does it.
#
# It links the program with OpenSSL (see tls.sl).

import ../stdlib.sl
import ../errno.sl
import ../except.sl
import ../arena.sl
import ../str.sl
import ../fmt.sl
import ../strbuf.sl
import ../fs.sl
import ../core/linux.sl
import ../process.sl
import ../time.sl
import ../json.sl
import ../encoding.sl
import ../hash.sl
import ../secret.sl
import ../async.sl
import ../taskgroup.sl
import client.sl
import client_tls.sl
import server.sl
import ../tls.sl
import server_tls.sl
import ../lang/short_circuit.sl

const E_ACME -1150

[*] -> [* | url:str]
inline word ACME_REAL "https://acme-v02.api.letsencrypt.org/directory" end
[*] -> [* | url:str]
inline word ACME_TRY "https://acme-staging-v02.api.letsencrypt.org/directory" end

extern void* BIO_new_mem_buf(const void* buf, int len)
extern void* BIO_new(void* type)
extern void* BIO_s_mem()
extern int BIO_free(void* bio)
extern int BIO_read(void* bio, void* buf, int len)
extern void* PEM_read_bio_PrivateKey(void* bio, void* out, void* callback, void* arg)
extern int PEM_write_bio_PrivateKey(void* bio, void* key, void* cipher, void* pass, int len, void* callback, void* arg)
extern void* PEM_read_bio_X509(void* bio, void* out, void* callback, void* arg)
extern void* X509_get0_notAfter(void* x509)
extern void* X509_get0_notBefore(void* x509)
extern int ASN1_TIME_diff(void* days, void* seconds, void* from, void* to)
extern int X509_check_private_key(void* x509, void* key)
extern int X509_check_ip_asc(void* x509, const char* ip, unsigned int flags)
extern int X509_check_host(void* x509, const char* name, size_t len, unsigned int flags, void* peer)
extern int EVP_PKEY_get_octet_string_param(void* key, const char* name, void* buf, size_t most, void* len)
extern void* EVP_MD_CTX_new()
extern void EVP_MD_CTX_free(void* ctx)
extern int EVP_DigestSignInit(void* ctx, void* pctx, void* md, void* engine, void* key)
extern int EVP_DigestSign(void* ctx, void* out, void* outlen, void* data, size_t len)
extern void* d2i_ECDSA_SIG(void* out, void* from, long len)
extern void ECDSA_SIG_free(void* sig)
extern void* ECDSA_SIG_get0_r(void* sig)
extern void* ECDSA_SIG_get0_s(void* sig)
extern int BN_bn2binpad(void* n, void* to, int len)
extern void* X509_REQ_new()
extern void X509_REQ_free(void* req)
extern int X509_REQ_set_pubkey(void* req, void* key)
extern int X509_REQ_add_extensions(void* req, void* list)
extern int X509_REQ_sign(void* req, void* key, void* md)
extern int i2d_X509_REQ(void* req, void* out)
extern void* X509V3_EXT_conf_nid(void* conf, void* ctx, int nid, const char* value)
extern void X509_EXTENSION_free(void* ext)
extern void* OPENSSL_sk_new_null()
extern int OPENSSL_sk_push(void* list, void* what)
extern void OPENSSL_sk_free(void* list)

struct __AcRun
    field key ptr               # the account's
    field kid str               # its address there, once it is known
    field nonce str             # each request needs one: the answer before gave it
    field nonces str            # where to ask for one
    field accounts str
    field orders str
end

struct __AcAnswer
    field status i64
    field text str
    field json ptr              # 0: it is none
    field where str             # Location
end

global __acme_server
global __acme_server_len
global __acme_email
global __acme_email_len
global __acme_dir               # https_listen_acme's directory and names
global __acme_dir_len
global __acme_names
global __acme_names_len

# Who gives the certificates: the address of its directory (default ACME_REAL).
[* | url:str] -> [*]
word acme_server __acme_server_len! __acme_server! end

# Where they may write to, when something is wrong with a certificate.
[* | address:str] -> [*]
word acme_email __acme_email_len! __acme_email! end

# ---------------------------------------------------------------------------
#  Texts of one acme_get: all in its arena
# ---------------------------------------------------------------------------

# The new text, moved to the arena.
[* | own s:str] -> [* | s:str]
word __ac_kept let s:str in arena_current s arena_strdup let t:str in s str_free t end end end

[*, a:str | b:str] -> [* | s:str]
word __ac+ str_cat __ac_kept end

[* | why:str] -> [*]
word __ac_fail let why:str in E_ACME why err_new throw end end
noreturn

# What cannot go wrong unless memory is gone or OpenSSL is not as it was.
[*, ok:bool | what:str] -> [*]
word __ac_must let ok what:str in ok not if "OpenSSL cannot " what __ac+ __ac_fail end end end

[* | s:str] -> [* | s:str]
word __ac_b64 base64url_encode __ac_kept end

# The text in quotes, as JSON.
[* | s:str] -> [* | s:str]
word __ac_quoted let s:str in s.len 2 * 16 + strbuf_new s json_emit_string strbuf_detach __ac_kept end end

[*, dir:str | name:str] -> [* | path:str]
word __ac_path path_join __ac_kept end

# The file's text, "" when it is not there.  (One that is there and cannot be read is an
# error: a new account or a new key would take the place of the old one.)
[* | path:str] -> [* | text:str]
word __ac_file
    let path:str in
        path file_read let text:str err in
            err 0 == if text __ac_kept ret end
            err is? [-2 | -20] not if "cannot read " path __ac+ ": " __ac+ err err_msg __ac+ __ac_fail end
            ""
        end
    end
end

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

[*] -> [* | own key:ptr]
word __ac_new_key
    0 as ptr 0 as ptr "EC" drop "P-256" drop 1 EVP_PKEY_Q_keygen let key in key 0 != "make a key" __ac_must key end
end

# The key as PEM text.
[* | key:ptr] -> [* | text:str]
word __ac_key_text
    BIO_s_mem BIO_new arena_current 4096 arena_alloc let key bio buf in
        defer bio BIO_free drop end
        bio key 0 as ptr 0 as ptr 0 0 as ptr 0 as ptr PEM_write_bio_PrivateKey 1 == "write a key" __ac_must
        buf bio buf 4096 BIO_read 0 max
    end
end

# The key in the PEM text, 0 when there is none.
[* | text:str] -> [* | own key:ptr]
word __ac_key_of
    let text:str in
        text BIO_new_mem_buf let bio in
            defer bio BIO_free drop end
            bio 0 as ptr 0 as ptr 0 as ptr PEM_read_bio_PrivateKey
        end
    end
end

# The key's two numbers, 32 bytes each.
[* | key:ptr] -> [*, x:str | y:str]
word __ac_public
    arena_current 128 arena_alloc 0 let key buf n in
        key "pub" drop buf 128 &n EVP_PKEY_get_octet_string_param 1 == and-if n 65 == end and-if buf u8@ 4 == end "read a key" __ac_must
        buf 1 + 32 buf 33 + 32
    end
end

# The key as a JWK, its members in the order the thumbprint needs.
[* | key:ptr] -> [* | json:str]
word __ac_jwk
    __ac_public let x:str y:str in
        "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"" x __ac_b64 __ac+ "\",\"y\":\"" __ac+ y __ac_b64 __ac+ "\"}" __ac+
    end
end

[* | key:ptr] -> [* | print:str]
word __ac_print
    __ac_jwk arena_current 32 arena_alloc let j:str out in j out sha256 out 32 __ac_b64 end
end

# ES256: the two numbers of the signature, 64 bytes.
[*, key:ptr | text:str] -> [* | sig:str]
word __ac_sign
    arena_current 256 arena_alloc EVP_MD_CTX_new 128 let key text:str buf ctx n in
        defer ctx EVP_MD_CTX_free end
        ctx 0 as ptr EVP_sha256 0 as ptr key EVP_DigestSignInit 1 == and-if ctx buf &n text EVP_DigestSign 1 == end "sign" __ac_must
        # (it is DER: the numbers are taken out)
        buf let at in
            0 as ptr &at n d2i_ECDSA_SIG let sig in
                sig 0 != "read a signature" __ac_must
                sig ECDSA_SIG_get0_r buf 128 + 32 BN_bn2binpad drop
                sig ECDSA_SIG_get0_s buf 160 + 32 BN_bn2binpad drop
                sig ECDSA_SIG_free
            end
        end
        buf 128 + 64
    end
end

# ---------------------------------------------------------------------------
#  Certificates
# ---------------------------------------------------------------------------

# The next of the names with blanks between: "" when there is none.
[* | names:str] -> [*, rest:str | name:str]
word __ac_name
    trim ' ' str_cut drop 2swap
end

[* | text:str] -> [* | own x509:ptr]
word __ac_cert_of
    let text:str in
        text BIO_new_mem_buf let bio in
            defer bio BIO_free drop end
            bio 0 as ptr 0 as ptr 0 as ptr PEM_read_bio_X509
        end
    end
end

# Seconds from one of a certificate's times to another; 0 is now.
[*, from:ptr | to:ptr] -> [* | seconds:int]
word __ac_between
    0 0 let from to days secs in
        &days &secs from to ASN1_TIME_diff 1 != if 0 ret end
        &days i32@ 86400 * &secs i32@ +
    end
end

# Whether it is an address and no name.
[* | name:str] -> [* | bool]
word __ac_ip?
    let name:str in
        name ipv4_parse nip if 1 ret end
        name arena_current 16 arena_alloc ipv6_parse
    end
end

# How long the certificate in the directory is good for, in seconds, and for how long
# it was made: 0 0 when there is none for all of these names.
[*, names:str | dir:str] -> [*, left:int | whole:int]
word __ac_life
    let names:str dir:str in
        arena-scope
            dir "cert.pem" __ac_path __ac_file __ac_cert_of let x in
                x 0 == if 0 0 ret end
                defer x X509_free end
                begin
                    names __ac_name let name:str in
                        names!
                        name.len 0 == if break end
                        name __ac_ip? if x arena_current name arena_strdup drop 0 X509_check_ip_asc
                        else x name 0 0 as ptr X509_check_host end 1 != if 0 0 ret end
                    end
                again
                0 as ptr x X509_get0_notAfter __ac_between 0 max
                x X509_get0_notBefore x X509_get0_notAfter __ac_between
            end
        end
    end
end

# How many seconds the certificate in the directory is still good for: 0 when there is
# none, or one that does not have all of these names (blanks between them).
[*, names:str | dir:str] -> [* | seconds:int]
word acme_left __ac_life drop end

# Whether it is time for a new one: less than a third is left.
[*, names:str | dir:str] -> [* | bool]
word __ac_due? __ac_life let left whole in left 3 * whole <= end end

# The request for a certificate for the names, signed with its key: DER.
[*, key:ptr | names:str] -> [* | der:str]
word __ac_request
    X509_REQ_new OPENSSL_sk_new_null "" let key names:str req list alt:str in
        defer req X509_REQ_free list OPENSSL_sk_free end
        begin
            names __ac_name let name:str in
                names!
                name.len 0 == if break end
                alt alt.len if "," __ac+ end name __ac_ip? if "IP:" else "DNS:" end __ac+ name __ac+ alt!
            end
        again
        # (85: subjectAltName)
        0 as ptr 0 as ptr 85 arena_current alt arena_strdup drop X509V3_EXT_conf_nid let ext in
            ext 0 != "take these names" __ac_must
            defer ext X509_EXTENSION_free end
            list ext OPENSSL_sk_push drop
            req key X509_REQ_set_pubkey 1 == and-if req list X509_REQ_add_extensions 1 == end and-if req key EVP_sha256 X509_REQ_sign 0 > end
            "make a request" __ac_must
        end
        req 0 as ptr i2d_X509_REQ let n in
            arena_current n 0 max 8 + arena_alloc dup let buf at in req &at i2d_X509_REQ drop buf n end
        end
    end
end

# ---------------------------------------------------------------------------
#  What is asked there (RFC 8555)
# ---------------------------------------------------------------------------

# A member that is a text, "" when it is not there.
[*, json:ptr | name:str] -> [* | s:str]
word __ac_text
    let j name:str in
        j 0 == if "" ret end
        j name json_get dup if json_str else drop "" end
    end
end

[*, r:__AcRun, method:str, url:str | body:str] -> [* | a:__AcAnswer]
word __ac_ask
    arena_current __AcAnswer.size arena_zalloc as __AcAnswer let r:__AcRun method:str url:str body:str a:__AcAnswer in
        method url "Content-Type: application/jose+json\r\n" body 20000 https_ask let got err in
            err if url ": " __ac+ err https_error __ac+ __ac_fail end
            defer got http_resp_free end
            got http_resp_status a.status!
            arena_current got http_resp_body arena_strdup a.text!
            got "Location" http_resp_header if arena_current -rot arena_strdup a.where! else 2drop end
            got "Replay-Nonce" http_resp_header if arena_current -rot arena_strdup r.nonce! else 2drop end
            a.text@ nip if arena_current a.text@ json_parse_in a.json! end
        end
        a
    end
end

# What a problem says of itself, with its parts.
[* | json:ptr] -> [* | why:str]
word __ac_problem
    let j in
        j "detail" __ac_text j "subproblems" json_get let why:str parts in
            why.len 0 == if j "type" __ac_text why! end
            parts if parts json_len for i in why "; " __ac+ parts i json_at "detail" __ac_text __ac+ why! end end
            why
        end
    end
end

# What was wrong with the proof: said at one of the challenges, which may stand in another
# order than when they were asked for.
[* | challenges:ptr] -> [* | why:str]
word __ac_why_not
    let all in
        all if all json_len for i in all i json_at "error" json_get dup if __ac_problem ret end drop end end
        "it was not shown that the name is ours"
    end
end

# A signed request; the payload is "" where something is only asked for.
[*, r:__AcRun, url:str | payload:str] -> [* | a:__AcAnswer]
word __ac_post
    let r:__AcRun url:str payload:str in
        4 for i in
            r.nonce@ nip 0 == if r "HEAD" r.nonces@ "" __ac_ask drop end
            "{\"alg\":\"ES256\",\"nonce\":" r.nonce@ __ac_quoted __ac+ ",\"url\":" __ac+ url __ac_quoted __ac+
            r.kid@ nip if ",\"kid\":" __ac+ r.kid@ __ac_quoted __ac+ else ",\"jwk\":" __ac+ r.key@ __ac_jwk __ac+ end "}" __ac+
            __ac_b64 payload __ac_b64 let head:str said:str in
                r.key@ head "." __ac+ said __ac+ __ac_sign __ac_b64 let sig:str in
                    "" r.nonce!
                    r "POST" url
                    "{\"protected\":\"" head __ac+ "\",\"payload\":\"" __ac+ said __ac+ "\",\"signature\":\"" __ac+ sig __ac+ "\"}" __ac+
                    __ac_ask
                end
            end
            let a:__AcAnswer in
                a.status@ 400 < if a ret end
                # (a nonce may be too old by now: the answer has a new one)
                a.json@ "type" __ac_text ":badNonce" ends_with? not or-if i 3 == end if
                    a.json@ if a.json@ __ac_problem else a.status@ "it answered %d" sprintf __ac_kept end __ac_fail
                end
            end
        end
    end
    0 as __AcAnswer
end

# Asks for the thing until it is no more in one of the two states, for two minutes.
[*, r:__AcRun, url:str, a:__AcAnswer, one:str | other:str] -> [* | a:__AcAnswer]
word __ac_until
    let r:__AcRun url:str a:__AcAnswer one:str other:str in
        40 for i in
            a.json@ "status" __ac_text let state:str in
                state one streq or-if state other streq end not if a ret end
            end
            i 2 / 1 + 4 min 1000 * i 0 == if 4 / end sleep_ms
            r url "" __ac_post a!
        end
        "it takes too long" __ac_fail
    end
end

# A token is put into a path and an address.
[* | token:str] -> [* | bool]
word __ac_token?
    let t:str in
        t.len 0 == or-if t.len 200 > end if 0 ret end
        t.len for i in t.ptr i + u8@ is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '-' | '_'] not if 0 ret end end
        1
    end
end

# Shows that one of the names is ours.
[*, r:__AcRun, dir:str | url:str] -> [*]
word __ac_prove
    let r:__AcRun dir:str url:str in
        r url "" __ac_post let a:__AcAnswer in
            a.json@ "status" __ac_text "valid" streq if ret end
            a.json@ "challenges" json_get let all in
                all 0 == if "it asks for nothing" __ac_fail end
                all json_len for i in
                    all i json_at let c in
                        c "type" __ac_text "http-01" streq not if continue end
                        c "token" __ac_text let token:str in
                            token __ac_token? not if "it gave a wrong token" __ac_fail end
                            dir "answers" __ac_path token __ac_path let path:str in
                                path token "." __ac+ r.key@ __ac_print __ac+ file_write_atomic 0 < if "cannot write " path __ac+ __ac_fail end
                                defer path unlink ignore end
                                r c "url" __ac_text "{}" __ac_post drop
                                r url r url "" __ac_post "pending" "processing" __ac_until a!
                            end
                        end
                        a.json@ "status" __ac_text "valid" streq if ret end
                        a.json@ "identifier" json_get "value" __ac_text ": " __ac+
                        a.json@ "challenges" json_get __ac_why_not __ac+ __ac_fail
                    end
                end
                "it knows no way that works here (http-01)" __ac_fail
            end
        end
    end
end

# The account's key: the one in the directory, or a new one.
[* | dir:str] -> [* | own key:ptr]
word __ac_account_key
    "account.pem" __ac_path let path:str in
        path __ac_file let text:str in
            text.len if
                text __ac_key_of let key in key 0 == if path " is no key" __ac+ __ac_fail end key ret end
            end
        end
        __ac_new_key let key in
            path key __ac_key_text file_write_atomic 0 < if key EVP_PKEY_free "cannot write " path __ac+ __ac_fail end
            key
        end
    end
end

# Gets the certificate and writes it; throws why not.
[*, names:str | dir:str] -> [*]
word __ac_get
    arena_current __AcRun.size arena_zalloc as __AcRun let names:str dir:str r:__AcRun in
        dir 0o700 mkdir_mode ignore
        dir "answers" __ac_path 0o700 mkdir_mode drop
        r "GET" __acme_server_len @ if __acme_server @ __acme_server_len @ else ACME_REAL end "" __ac_ask __AcAnswer.json@ let there in
            there "newNonce" __ac_text r.nonces!  there "newAccount" __ac_text r.accounts!  there "newOrder" __ac_text r.orders!
        end
        r.orders@ nip 0 == if "this is no address of certificates" __ac_fail end
        dir __ac_account_key r.key!
        defer r.key@ EVP_PKEY_free end
        r r.accounts@ "{\"termsOfServiceAgreed\":true"
        __acme_email_len @ if ",\"contact\":[" __ac+ "mailto:" __acme_email @ __acme_email_len @ __ac+ __ac_quoted __ac+ "]" __ac+ end "}" __ac+
        __ac_post __AcAnswer.where@ r.kid!

        "" names 0 let list:str left:str short in
            begin
                left __ac_name let name:str in
                    left!
                    name.len 0 == if break end
                    list list.len if "," __ac+ end name __ac_ip? if 1 short! "{\"type\":\"ip\",\"value\":" else "{\"type\":\"dns\",\"value\":" end __ac+ name __ac_quoted __ac+ "}" __ac+ list!
                end
            again
            r r.orders@ "{\"identifiers\":[" list __ac+ "]" __ac+ short if ",\"profile\":\"shortlived\"" __ac+ end "}" __ac+ __ac_post
        end
        let order:__AcAnswer in
            order.where@ order.json@ "authorizations" json_get let at:str all in
                all if all json_len for i in r dir all i json_at json_str __ac_prove end end
                __ac_new_key let key in
                    defer key EVP_PKEY_free end
                    r order.json@ "finalize" __ac_text "{\"csr\":\"" key names __ac_request __ac_b64 __ac+ "\"}" __ac+ __ac_post drop
                    r at r at "" __ac_post "processing" "ready" __ac_until order!
                    order.json@ "status" __ac_text "valid" streq not if
                        order.json@ "error" json_get dup if __ac_problem else drop "it gave no certificate" end __ac_fail
                    end
                    r order.json@ "certificate" __ac_text "" __ac_post __AcAnswer.text@ let chain:str in
                        chain __ac_cert_of let x in
                            x 0 == if "what it gave is no certificate" __ac_fail end
                            x key X509_check_private_key x X509_free 1 != if "the certificate is for another key" __ac_fail end
                        end
                        dir "cert.pem" __ac_path key __ac_key_text chain __ac+ file_write_atomic 0 < if "cannot write cert.pem" __ac_fail end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  One at a time, and not too often
# ---------------------------------------------------------------------------

[*] -> [* | seconds:int]
word __ac_now realtime drop end

# How often it went wrong since the last certificate, and when it did last (Unix seconds): the
# file DIR/failed.  Without it, it is tried at once.
[* | dir:str] -> [*, times:int | at:int]
word __ac_failed
    arena-scope
        "failed" __ac_path __ac_file ' ' str_cut drop let times:str at:str in
            times parse_int drop at trim parse_int drop
        end
    end
end

# Whether it has to wait after what went wrong.
[* | dir:str] -> [* | bool]
word __ac_waits?
    __ac_failed let times at in
        times 0 <= if 0 ret end
        # (a clock that was set back does not make it wait for ever)
        __ac_now at - let since in since 0 >= and-if since 300 times 1 - 8 min shl 43200 min < end end
    end
end

# The directory's lock (closing it gives it back): how 2: waits, 6: does not.
[*, dir:str | how:int] -> [*, fd:Fd | err:Err]
word __ac_lock
    let dir:str how in
        dir 0o700 mkdir_mode ignore
        dir "lock" __ac_path O_RDWR O_CREAT bor O_CLOEXEC bor 0o600 open_file ?ret let fd in
            fd how syscall.flock 0 < if fd close ignore EAGAIN fail-ret end
            fd 0
        end
    end
end

# Gets a certificate for the names (blanks between them) and writes it to the directory; it
# waits.  "" when it worked, or why not (str_free).
[*, names:str | dir:str] -> [* | own why:str]
word acme_get
    let names:str dir:str in
        arena-scope
            dir 2 __ac_lock let lock err in
                defer err 0 == if lock close ignore end end
                try
                    names dir __ac_get
                    dir "failed" __ac_path unlink ignore
                    "" str_copy
                catch let e in
                    e err_msg str_copy e err_free
                    256 strbuf_new let sb in
                        dir __ac_failed drop 0 max 1 + sb swap strbuf_append_int ' ' strbuf_append_char __ac_now strbuf_append_int drop
                        dir "failed" __ac_path sb strbuf_str file_write_atomic ignore
                        sb strbuf_free
                    end
                end end
            end
        end
    end
end
must-use

# In a process of its own: gets one, unless another process does or did.
[*, names:str | dir:str] -> [* | exit_code:int]
word __ac_child
    let names:str dir:str in
        # (it ends with the server, and does not hang)
        1 SIGKILL 0 0 0 syscall.prctl drop
        900 syscall.alarm drop
        arena-scope dir 6 __ac_lock let lock err in
            err if 0 ret end
            names dir __ac_due? not or-if dir __ac_waits? end if 0 ret end
            # (acme_get takes the lock itself: another descriptor would wait for this one)
            lock close ignore
        end end
        names dir acme_get let why:str in
            why.len 0 == if 0 ret end
            "acme: no certificate for " ewrite_buf names ewrite_buf ": " ewrite_buf why eputs
            1
        end
    end
end

# Gets a certificate for the names when there is none and renews it, for ever: for a task beside
# a server's (https_listen_acme starts one).
[*, names:str | dir:str] -> [*]
word acme_keep
    let names:str dir:str in
        begin
            names dir __ac_due? and-if dir __ac_waits? not end if
                fork let pid:Pid err in
                    err 0 == pid 0 == and if names dir __ac_child syscall.exit_group drop end
                    err 0 == if
                        pid pidfd_open let fd:Fd err in
                            err 0 == if fd await_readable fd pidfd_reap ignore fd close ignore end
                        end
                    end
                end
            end
            60000 async_sleep_ms
        again
    end
end

# ---------------------------------------------------------------------------
#  In web/server.sl
# ---------------------------------------------------------------------------

# Answers those who ask whether the name is ours: 0 when the request is another.
[* | x:HttpExchange] -> [* | done:bool]
word acme_answer
    let x:HttpExchange in
        x req_path "/.well-known/acme-challenge/" strip_prefix not if 2drop 0 ret end
        let token:str in
            token __ac_token? not or-if __acme_dir_len @ 0 == end if 0 ret end
            arena-scope
                __acme_dir @ __acme_dir_len @ "answers" __ac_path token __ac_path __ac_file let text:str in
                    text.len 0 == if 0 ret end
                    x "Content-Type" "application/octet-stream" resp_header
                    x text resp_write
                end
            end
        end
        1
    end
end

# A handler for port 80: acme_answer's requests, and the others go to https://.
[* | x:HttpExchange] -> [*]
word acme_or_https let x:HttpExchange in x acme_answer not if x http_to_https end end end

[* | l:HttpListener] -> [*]
word __ac_start
    _https_start
    q( __acme_names @ __acme_names_len @ __acme_dir @ __acme_dir_len @ acme_keep ) task_start
end

# http_listen for HTTPS with a certificate for the names (blanks between them) that is kept in
# the directory, gotten and renewed by itself.  The directory has to belong to the user the
# server runs as (http_run_as).
[*, s:HttpServer, address:str, port:int, names:str, dir:str | handler:ptr(HttpExchange -> )] -> [*]
word https_listen_acme
    let s:HttpServer address:str port names:str dir:str handler in
        names str_copy __acme_names_len! __acme_names!
        dir path_abs __acme_dir_len! __acme_dir!
        dir "cert.pem" path_join tls_server_ctx let path:str ctx in
            defer path str_free end
            path file_mtime_ns ignore let changed in
                ctx 0 != and-if ctx path path tls_ctx_cert_files end not if
                    # (one of its own until the real one is there)
                    ctx if ctx tls_ctx_free end
                    tls_server_ctx ctx!  0 changed!
                    ctx names __ac_name 2swap 2drop tls_ctx_self_signed drop
                end
                s address port ctx handler https_listen_ctx let l:HttpListener in
                    l path path changed _https_files!
                    HttpTransport.size halloc as HttpTransport let t:HttpTransport in
                        t l.transport@ HttpTransport.size memcpy 2drop
                        &__ac_start t.start!
                        t l.transport!
                    end
                end
            end
        end
    end
end
