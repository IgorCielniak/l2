# password - passwords kept so that nobody can read them, with Argon2id
#
#   import password.sl
#
#   "correct horse" password_hash let kept:str in ... end    # what is written down (str_free)
#   "correct horse" kept password_check                      # 1
#
# The text says how it was made ($argon2id$v=19$m=19456,t=2,p=1$SALT$HASH), as other
# programs write it, so PASSWORD_MEMORY and PASSWORD_ROUNDS can be raised later: old ones
# are still understood, and password_old? tells which should be made anew at the next login.
# One takes about 20 ms and 19 MB: this is what makes guessing slow, so a server has to limit
# how often it is asked.
#
# A program that imports this file is linked with OpenSSL's libcrypto, 3.2 or later.

import stdlib.sl
import encoding.sl
import except.sl
import fmt.sl
import hma.sl
import str.sl
import lang/short_circuit.sl
import secret.sl

flags "-l libcrypto.so.3|libcrypto.so.4"

extern void* EVP_KDF_fetch(void* libctx, const char* algorithm, const char* properties)
extern void EVP_KDF_free(void* kdf)
extern void* EVP_KDF_CTX_new(void* kdf)
extern void EVP_KDF_CTX_free(void* ctx)
extern int EVP_KDF_derive(void* ctx, void* key, long keylen, void* params)

const PASSWORD_MEMORY 19456     # KiB
const PASSWORD_ROUNDS 2
const __PW_SALT 16
const __PW_HASH 32
const __PW_MOST 1024            # a longer password is refused
const E_PASSWORD -1130          # no Argon2id here, or a password that is too long

# OpenSSL's OSSL_PARAM.
struct __PwParam
    field name ptr
    field kind i64              # 2: an unsigned number, 5: bytes, 0: the end
    field data ptr
    field size
    field returned
end

[*, p:__PwParam, name:ptr, kind:int, data:ptr | size:int] -> [* | next:__PwParam]
word __pw_param
    let p:__PwParam name kind data size in
        name p.name! kind p.kind! data p.data! size p.size! 0 p.returned!
        p __PwParam.size +
    end
end

# The hash of the password with that salt, at out.
[*, pw:str, salt:ptr, salt_len:int, memory:int, rounds:int, lanes:int, out:ptr | out_len:int] -> [*]
word __pw_derive
    let pw:str salt salt_len memory rounds lanes out out_len in
        pw.len __PW_MOST > if E_PASSWORD "the password is too long" err_new throw end
        0 as ptr "ARGON2ID" drop 0 as ptr EVP_KDF_fetch let kdf in
            kdf 0 == if E_PASSWORD "this OpenSSL has no Argon2id (3.2 has)" err_new throw end
            kdf EVP_KDF_CTX_new
            __PwParam.size 8 * 32 + halloc dup __PwParam.size 8 * + let ctx params n in
                n memory ! n 8 + rounds ! n 16 + lanes ! n 24 + 1 !
                params as __PwParam
                "pass" drop 5 pw __pw_param
                "salt" drop 5 salt salt_len __pw_param
                "memcost" drop 2 n 4 __pw_param
                "iter" drop 2 n 8 + 4 __pw_param
                "lanes" drop 2 n 16 + 4 __pw_param
                "threads" drop 2 n 24 + 4 __pw_param
                0 as ptr 0 0 as ptr 0 __pw_param drop
                ctx out out_len params EVP_KDF_derive
                params hfree ctx EVP_KDF_CTX_free kdf EVP_KDF_free
                1 != if E_PASSWORD "Argon2id failed" err_new throw end
            end
        end
    end
end

# The text to keep of a password (str_free).  Throws E_PASSWORD.
[* | pw:str] -> [* | own kept:str]
word password_hash
    let pw:str in
        __PW_SALT __PW_HASH + halloc let b in
            defer b hfree end
            b __PW_SALT secret_bytes
            pw b __PW_SALT PASSWORD_MEMORY PASSWORD_ROUNDS 1 b __PW_SALT + __PW_HASH __pw_derive
            b __PW_SALT base64_encode b __PW_SALT + __PW_HASH base64_encode let salt:str hash:str in
                PASSWORD_MEMORY PASSWORD_ROUNDS
                salt '=' __pw_before hash '=' __pw_before "$argon2id$v=19$m=%d,t=%d,p=1$%s$%s" sprintf
                salt str_free hash str_free
            end
        end
    end
end
must-use

# The text up to that byte.
[*, s:str | c:int] -> [* | s:str]
word __pw_before cut_char 2drop end

# What a kept text says: its numbers, salt and hash.
struct __PwKept
    field memory
    field rounds
    field lanes
    field salt str
    field hash str
end

[* | k:__PwKept] -> [*]
word __pw_free let k:__PwKept in k.salt@ str_free k.hash@ str_free k hfree end end

# The bytes of a base64 text without = (str_free); "" when it is none.
[* | s:str] -> [* | own b:str]
word __pw_bytes
    let s:str in
        s "===" drop 4 s.len 3 band - 3 band str_cat let full:str in
            full base64_decode let b:str ok in
                full str_free
                ok if b else b str_free "" str_copy end
            end
        end
    end
end

# 0 when the text is none that this module understands.
[* | kept:str] -> [* | k:__PwKept]
word __pw_read
    let s:str in
        s "$argon2id$v=19$m=" starts_with? not if 0 as __PwKept ret end
        s.ptr 17 + s.len 17 - '$' cut_char '$' cut_char let numbers:str salt:str hash:str in
            numbers ',' cut_char ',' cut_char let m:str t:str p:str in
                t "t=" starts_with? p "p=" starts_with? and not if 0 as __PwKept ret end
                m parse_int t.ptr 2 + t.len 2 - parse_int p.ptr 2 + p.len 2 - parse_int
                let mem a rounds b lanes c in
                    a b c and and not if 0 as __PwKept ret end
                    # (more than 1 GB or 100 rounds is no text of ours, but a way to stop the program)
                    mem 8 < mem 1048576 > or rounds 1 < or rounds 100 > or lanes 1 < or lanes 16 > or if 0 as __PwKept ret end
                    __PwKept.size halloc as __PwKept let k:__PwKept in
                        mem k.memory! rounds k.rounds! lanes k.lanes!
                        salt __pw_bytes k.salt! hash __pw_bytes k.hash!
                        k.salt@ nip 8 < k.hash@ nip 16 < or k.hash@ nip 64 > or if k __pw_free 0 as __PwKept ret end
                        k
                    end
                end
            end
        end
    end
end

# Whether it is the password that this text was kept of.  Throws E_PASSWORD when Argon2id
# cannot run, never for a wrong password.
[*, pw:str | kept:str] -> [* | bool]
word password_check
    let pw:str kept:str in
        pw.len __PW_MOST > if 0 ret end
        kept __pw_read let k:__PwKept in
            k 0 == if 0 ret end
            defer k __pw_free end
            64 halloc let out in
                defer out hfree end
                k.salt@ k.hash@ let salt:str hash:str in
                    pw salt k.memory@ k.rounds@ k.lanes@ out hash.len __pw_derive
                    out hash.len hash secret_eq?
                end
            end
        end
    end
end

# Whether it was kept with less than what password_hash takes now.
[* | kept:str] -> [* | bool]
word password_old?
    __pw_read let k:__PwKept in
        k 0 == if 1 ret end
        k.memory@ PASSWORD_MEMORY < k.rounds@ PASSWORD_ROUNDS < or k __pw_free
    end
end
