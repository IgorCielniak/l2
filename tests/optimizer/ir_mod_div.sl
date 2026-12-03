import stdlib.sl

# -O3: a remainder by a constant (not a power of 2) before the quotient of
# the same operands is x - q * k with the quotient made there, which the
# later quotient then is (one division where there were two); negative
# dividends and the least number too.

#digits_rev [* | n] -> [* | sum]
# The digits of n (any sign), the last times 1, the one before times 2, ...
word digits_rev
    0 1 with n s p in
        while n @ 0 != do
            s s @ n @ 10 % p @ * + !
            p p @ 2 * !
            n n @ 10 / !
        end
        s @
    end
end noinline

#qr7 [* | x] -> [*, r | q]
word qr7 dup 7 % swap 7 / end noinline

#qr_way [* | x] -> [* | v]
# the quotient on one way only
word qr_way dup 1000 % swap dup 0 > if 1000 / + else drop end end noinline

word main
    12345 digits_rev puti cr
    -9876 digits_rev puti cr
    0 digits_rev puti cr
    100 qr7 puti 32 putc puti cr
    -100 qr7 puti 32 putc puti cr
    -9223372036854775807 1 - qr7 puti 32 putc puti cr
    9223372036854775807 qr7 puti 32 putc puti cr
    123456 qr_way puti 32 putc -123456 qr_way puti cr
    0
end
