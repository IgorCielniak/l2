# secret.sl's random keys, encoding.sl's base32, hash.sl's hmac_sha1, totp.sl and
# password.sl, against what their RFCs and OpenSSL give.
#
#   tools/l2tests/run.sh tools/l2tests/test_keys.sl

import test.sl
import stdlib.sl
import hma.sl
import str.sl
import encoding.sl
import hash.sl
import secret.sl
import except.sl
import totp.sl
import password.sl

test "random keys"
    26 secret_text let a:str in
        26 secret_text let b:str in
            a.len 26 assert=
            a b streq 0 assert=
            a.len for i in a.ptr i + u8@ let c in c 'a' >= c 'z' <= and c '2' >= c '7' <= and or assert-true end end
            a str_free b str_free
        end
    end
    0 secret_text let none:str in none "" assert-str= none str_free end
    # (more than the kernel gives at once; that all are 0 does not happen)
    1000 halloc let p in
        p 1000 memzero p 1000 secret_bytes
        0 1000 for i in p i + u8@ 0 == + end 40 assert<
        p hfree
    end
end

# The base32 of the text, and the text back from it.
[*, plain:str | coded:str] -> [*]
word both-ways
    let plain:str coded:str in
        plain base32_encode let s:str in s coded assert-str= s str_free end
        coded base32_decode assert-true let s:str in s plain assert-str= s str_free end
    end
end

test "base32"
    "" "" both-ways
    "f" "MY======" both-ways
    "fo" "MZXQ====" both-ways
    "foo" "MZXW6===" both-ways
    "foob" "MZXW6YQ=" both-ways
    "fooba" "MZXW6YTB" both-ways
    "foobar" "MZXW6YTBOI======" both-ways
    "mzxw 6ytb oi" base32_decode assert-true let s:str in s "foobar" assert-str= s str_free end
    "MZXW1" base32_decode 0 assert= str_free
end

[*, key:str, msg:str | hex:str] -> [*]
word mac-is
    let key:str msg:str hex:str in
        64 halloc let b in
            key msg b hmac_sha1
            b 20 to_hex let s:str in s hex assert-str= s str_free end
            b hfree
        end
    end
end

test "HMAC-SHA-1"
    "Jefe" "what do ya want for nothing?" "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79" mac-is
    "\x0b" 20 str_repeat let key:str in
        key "Hi There" "b617318655057264e28bc0b6fb378c8ef146be00" mac-is
        key str_free
    end
    # (a key longer than a block)
    "\xaa" 80 str_repeat let key:str in
        key "Test Using Larger Than Block-Size Key - Hash Key First" "aa4ae5e15272d00e95705637ce8a3b55ed402112" mac-is
        key str_free
    end
end

const KEY "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ"

test "codes of a login app"
    # (RFC 6238's, their last six digits)
    KEY "287082" 59 0 totp_check 1 assert=
    KEY "081 804" 1111111109 0 totp_check 37037036 assert=
    KEY "005924" 1234567890 0 totp_check 41152263 assert=
    "gezd gnbv gy3t qojq gezd gnbv gy3t qojq" "279037" 2000000000 0 totp_check 66666666 assert=
    # one step early and late, but not two
    KEY "287082" 29 0 totp_check 1 assert=
    KEY "287082" 89 0 totp_check 1 assert=
    KEY "287082" 120 0 totp_check 0 assert=
    # not twice
    KEY "287082" 59 1 totp_check 0 assert=
    KEY "28708" 59 0 totp_check 0 assert=
    KEY "28708x" 59 0 totp_check 0 assert=
    KEY "" 59 0 totp_check 0 assert=
    "not a key!" "287082" 59 0 totp_check 0 assert=
end

test "passwords"
    "correct horse" password_hash let kept:str in
        kept "$argon2id$v=19$m=19456,t=2,p=1$" starts_with? assert-true
        "correct horse" kept password_check assert-true
        "correct horsf" kept password_check 0 assert=
        "" kept password_check 0 assert=
        kept password_old? 0 assert=
        "correct horse" password_hash let other:str in other kept streq 0 assert= other str_free end
        kept str_free
    end
    # (the reference implementation's own example)
    "password" "$argon2id$v=19$m=65536,t=2,p=1$c29tZXNhbHQ$CTFhFdXPJO1aFaMaO6Mm5c8y7cJHAph8ArZWb2GRPPc" password_check assert-true
    "$argon2id$v=19$m=8192,t=2,p=1$c29tZXNhbHQ$CTFhFdXPJO1aFaMaO6Mm5c8y7cJHAph8ArZWb2GRPPc" password_old? assert-true
    "x" "" password_check 0 assert=
    "x" "$argon2id$v=19$m=99999999999,t=2,p=1$c29tZXNhbHQ$CTFhFdXPJO1aFaMaO6Mm5c8y7cJHAph8ArZWb2GRPPc" password_check 0 assert=
    "x" "$2b$12$abcdefghijklmnopqrstuv" password_check 0 assert=
    "x" 1025 str_repeat let long:str in
        try long password_hash str_free "" catch err_msg end "the password is too long" assert-str=
        long str_free
    end
end
