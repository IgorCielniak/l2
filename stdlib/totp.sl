# totp - the six digits of a login app (RFC 6238)
#
#   import totp.sl
#
#   32 secret_text let key:str in ... end           # secret.sl: a key for the app (160 bits)
#   key "492039" now last totp_check                # the step the code is of, 0: it is wrong
#
# The app is given its key by a link, "otpauth://totp/NAME?secret=KEY&issuer=SITE", or typed.
# The key is in base32; upper or lower case, blanks are passed over.  A code is right for 30
# seconds, and here one step before and after its time too, as clocks differ.
#
# Keep the step that totp_check gives, and give it as `last` the next time: then a code
# somebody saw being typed is good for nothing.

import stdlib.sl
import encoding.sl
import hash.sl
import hma.sl
import secret.sl
import str.sl

# The six digits of the step (a time in seconds / 30) under the key's bytes
# (RFC 6238, as the apps have it: SHA-1, 30 seconds), as a number.
[*, key:str | step:int] -> [* | code:int]
word totp_code
    let key:str step in
        32 halloc let b in
            8 for i in b i + step 56 i 8 * - shr u8! end
            key b 8 b 8 + hmac_sha1
            b 27 + u8@ 15 band b + 8 + let p in
                p u8@ 127 band 24 shl p 1 + u8@ 16 shl bor p 2 + u8@ 8 shl bor p 3 + u8@ bor 1000000 %
            end
            b hfree
        end
    end
end

# The step the code belongs to when it is right at that time (in seconds), or was 30
# seconds before or after, and is later than the step `last`; else 0.  key is base32.
[*, key:str, code:str, now:int | last:int] -> [* | step:int]
word totp_check
    let key:str code:str now last in
        0 0 code.len for i in
            code.ptr i + u8@ let c in
                c '0' >= c '9' <= and if 10 * c '0' - + swap 1 + swap elif c ' ' != if 2drop 0 ret end
            end
        end
        let digits n in
            digits 6 != if 0 ret end
            key base32_decode not if str_free 0 ret end
            0 let k:str step in
                3 for i in now 30 / i + 1 - let s in s last > and-if k s totp_code n == end if s step! end end end
                k secret_wipe k str_free
                step
            end
        end
    end
end
