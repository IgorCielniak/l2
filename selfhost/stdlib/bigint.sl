# bigint - integers of any size
#
#   "123456789012345678901234567890" big_parse drop     # a
#   dup big_mul                                         # a*a
#   dup big_to_str puts str_free big_free ...
#
# A big is a value from hma.sl's halloc that no word changes: each word
# returns a new one, freed with big_free (big_free of 0 does nothing).
# The arithmetic is Python's: big_div and big_mod floor (the remainder takes
# the divisor's sign), big_divmod returns both.  big_to_str returns a new
# string (free it with str_free).
#
# A big's block: its sign (1 negative, 0 otherwise), its count of limbs,
# then the limbs, base 10^9, the lowest first; zero has none.

import stdlib.sl
import hma.sl

const __BIG_BASE 1000000000

#__big_new [*, n | neg] -> [* | big]
# A big of n limbs, all 0, with the sign given.
word __big_new
    with n neg in
        n @ 8 * 16 + halloc
        dup neg @ !
        dup 8 + n @ !
        dup 16 + n @ 8 * memzero
    end
end

#__big_norm [* | big] -> [* | big]
# Its zero limbs at the top dropped (zero not negative).
word __big_norm
    dup 8 + @
    with b n in
        while n @ 0 > if b @ 16 + n @ 1 - 8 * + @ 0 == else 0 end do
            n n @ 1 - !
        end
        b @ 8 + n @ !
        n @ 0 == if b @ 0 ! end
        b @
    end
end

#__big_at [*, big | i] -> [* | limb]
# Limb i, or 0 past the top one.
word __big_at
    over 8 + @ over > if 8 * + 16 + @ else 2drop 0 end
end

#__big_cmp_mag [*, a | b] -> [* | c]
# -1, 0 or 1 as |a| is less than, equal to or more than |b|.
word __big_cmp_mag
    with a b in
        a @ 8 + @ b @ 8 + @ != if
            a @ 8 + @ b @ 8 + @ < if -1 else 1 end ret
        end
        a @ 8 + @
        with i in
            while i @ 0 > do
                i i @ 1 - !
                a @ 16 + i @ 8 * + @ b @ 16 + i @ 8 * + @
                with x y in
                    x @ y @ != if x @ y @ < if -1 else 1 end ret end
                end
            end
        end
        0
    end
end

#__big_add_mag [*, a, b | neg] -> [* | big]
# |a| + |b|, with the sign given.
word __big_add_mag
    with a b neg in
        a @ 8 + @ b @ 8 + @ max 1 +
        dup neg @ __big_new
        0 0
        with n r carry i in
            while i @ n @ < do
                a @ i @ __big_at b @ i @ __big_at + carry @ +
                dup __BIG_BASE >= if __BIG_BASE - carry 1 ! else carry 0 ! end
                r @ 16 + i @ 8 * + swap !
                i i @ 1 + !
            end
            r @ __big_norm
        end
    end
end

#__big_sub_mag [*, a, b | neg] -> [* | big]
# |a| - |b| (|a| >= |b|), with the sign given.
word __big_sub_mag
    with a b neg in
        a @ 8 + @
        dup neg @ __big_new
        0 0
        with n r borrow i in
            while i @ n @ < do
                a @ i @ __big_at b @ i @ __big_at - borrow @ -
                dup 0 < if __BIG_BASE + borrow 1 ! else borrow 0 ! end
                r @ 16 + i @ 8 * + swap !
                i i @ 1 + !
            end
            r @ __big_norm
        end
    end
end

#__big_addsg [*, a, b | bneg] -> [* | big]
# a + b, b taken with the sign given.
word __big_addsg
    with a b bn in
        a @ @ bn @ == if a @ b @ a @ @ __big_add_mag ret end
        a @ b @ __big_cmp_mag 0 >= if
            a @ b @ a @ @ __big_sub_mag
        else
            b @ a @ bn @ __big_sub_mag
        end
    end
end

#big_free [* | big] -> [*]
word big_free
    dup if hfree else drop end
end

#big_copy [* | big] -> [* | big]
word big_copy
    dup 8 + @ 8 * 16 +
    with a sz in
        sz @ halloc dup a @ sz @ memcpy 2drop
    end
end

#big_from_int [* | n] -> [* | big]
word big_from_int
    with n in
        3 n @ 0 < __big_new 0
        with r i in
            while n @ 0 != do
                n @ __BIG_BASE % dup 0 < if 0 swap - end
                r @ 16 + i @ 8 * + swap !
                n n @ __BIG_BASE / !
                i i @ 1 + !
            end
            r @ __big_norm
        end
    end
end

#big_to_int [* | big] -> [*, n | ok]
# Its value, when it fits in a cell (ok 1); 0 0 when it does not.
word big_to_int
    with b in
        b @ 8 + @ 0
        with i acc in
            while i @ 0 > do
                i i @ 1 - !
                b @ 16 + i @ 8 * + @
                with limb in
                    # (counted below zero, where a cell reaches further)
                    acc @ -9223372036 < if 0 0 ret end
                    acc @ __BIG_BASE *
                    dup -9223372036854775807 1 - limb @ + < if drop 0 0 ret end
                    limb @ - acc swap !
                end
            end
            b @ @ if
                acc @ 1
            else
                acc @ -9223372036854775807 1 - == if 0 0 else 0 acc @ - 1 end
            end
        end
    end
end

#big_parse [*, addr | len] -> [*, big | ok]
# The decimal text (a sign, then digits) as a big; 0 0 when it is not one.
word big_parse
    0
    with a n neg in
        n @ 0 > if a @ c@ dup 45 == swap 43 == or else 0 end if
            a @ c@ 45 == neg swap !
            a a @ 1 + ! n n @ 1 - !
        end
        n @ 0 == if 0 0 ret end
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@ dup 48 < swap 57 > or if 0 0 ret end
                i i @ 1 + !
            end
        end
        n @ 8 + 9 / neg @ __big_new 0 n @
        with r k e in
            # (9 digits a limb, from the end)
            while e @ 0 > do
                e @ 9 - 0 max 0 over
                with s v j in
                    while j @ e @ < do
                        v v @ 10 * a @ j @ + c@ 48 - + !
                        j j @ 1 + !
                    end
                    r @ 16 + k @ 8 * + v @ !
                    e s @ !
                end
                k k @ 1 + !
            end
            r @ __big_norm 1
        end
    end
end

#big_to_str [* | big] -> [*, addr | len]
# Its decimal text, as a new string.
word big_to_str
    dup 8 + @
    with b n in
        n @ 0 == if 1 halloc dup 48 c! 1 ret end
        b @ 16 + n @ 1 - 8 * + @ 0
        with top td in
            top @
            while dup 0 > do 10 / td td @ 1 + ! end
            drop
            b @ @ td @ + n @ 1 - 9 * +
            dup halloc over 0
            with len p at i in
                while i @ n @ < do
                    b @ 16 + i @ 8 * + @
                    i @ n @ 1 - == if td @ else 9 end
                    with v k in
                        while k @ 0 > do
                            at at @ 1 - !
                            v @ 10 % 48 + p @ at @ + swap c!
                            v v @ 10 / !
                            k k @ 1 - !
                        end
                    end
                    i i @ 1 + !
                end
                b @ @ if p @ 45 c! end
                p @ len @
            end
        end
    end
end

#big_sign [* | big] -> [* | sign]
# -1, 0 or 1.
word big_sign
    dup 8 + @ 0 == if drop 0 else @ if -1 else 1 end end
end

#big_zero? [* | big] -> [* | flag]
word big_zero?
    8 + @ 0 ==
end

#big_cmp [*, a | b] -> [* | c]
# -1, 0 or 1 as a is less than, equal to or more than b.
word big_cmp
    with a b in
        a @ @ b @ @ != if a @ @ if -1 else 1 end ret end
        a @ b @ __big_cmp_mag a @ @ if 0 swap - end
    end
end

#big_neg [* | big] -> [* | big]
word big_neg
    big_copy dup 8 + @ if dup dup @ not ! end
end

#big_abs [* | big] -> [* | big]
word big_abs
    big_copy dup 0 !
end

#big_add [*, a | b] -> [* | big]
word big_add
    dup @ __big_addsg
end

#big_sub [*, a | b] -> [* | big]
word big_sub
    dup @ not __big_addsg
end

#big_mul [*, a | b] -> [* | big]
word big_mul
    with a b in
        a @ 8 + @ b @ 8 + @
        with la lb in
            la @ lb @ + a @ @ b @ @ != __big_new 0
            with r i in
                while i @ la @ < do
                    a @ 16 + i @ 8 * + @ 0 0
                    with x carry j in
                        x @ if
                            while j @ lb @ < do
                                r @ 16 + i @ j @ + 8 * +
                                dup @ x @ b @ 16 + j @ 8 * + @ * + carry @ +
                                dup __BIG_BASE / carry swap !
                                __BIG_BASE % !
                                j j @ 1 + !
                            end
                            r @ 16 + i @ lb @ + 8 * + carry @ !
                        end
                    end
                    i i @ 1 + !
                end
                r @ __big_norm
            end
        end
    end
end

#__big_divmod_small [*, a | d] -> [*, q | rem]
# |a| divided by d (0 < d < 10^9): the quotient (not negative) and the
# remainder.
word __big_divmod_small
    with a d in
        a @ 8 + @ dup 0 __big_new 0
        with n q rem in
            while n @ 0 > do
                n n @ 1 - !
                rem @ __BIG_BASE * a @ 16 + n @ 8 * + @ +
                dup d @ / q @ 16 + n @ 8 * + swap !
                d @ % rem swap !
            end
            q @ __big_norm rem @
        end
    end
end

#__big_scale [*, src, n, dst | d] -> [*]
# dst's n+1 limbs: src's n limbs times d (d < 10^9).
word __big_scale
    0 0
    with src n dst d carry i in
        while i @ n @ < do
            src @ i @ 8 * + @ d @ * carry @ +
            dup __BIG_BASE / carry swap !
            __BIG_BASE % dst @ i @ 8 * + swap !
            i i @ 1 + !
        end
        dst @ n @ 8 * + carry @ !
    end
end

#__big_divmod_mag [*, a | b] -> [*, q | r]
# |a| divided by |b| (b of 2 limbs or more, |a| >= |b|): the quotient and
# the remainder, neither negative (Knuth's algorithm D).
word __big_divmod_mag
    with a b in
        b @ 8 + @ a @ 8 + @
        with n la in
            # (scaled so the divisor's top limb is at least half the base)
            __BIG_BASE b @ 16 + n @ 1 - 8 * + @ 1 + /
            la @ 1 + 8 * halloc n @ 1 + 8 * halloc la @ n @ - 1 + 0 __big_new
            with d u v q in
                a @ 16 + la @ u @ d @ __big_scale
                b @ 16 + n @ v @ d @ __big_scale
                v @ n @ 1 - 8 * + @ v @ n @ 2 - 8 * + @ la @ n @ - 1 +
                with vt vs j in
                    while j @ 0 > do
                        j j @ 1 - !
                        u @ j @ n @ + 8 * + @ __BIG_BASE * u @ j @ n @ + 1 - 8 * + @ +
                        dup vt @ / swap vt @ %
                        with qh rh in
                            # (the quotient limb guessed from the top limbs,
                            # at most 2 too large, mostly made right here)
                            begin
                                qh @ __BIG_BASE >=
                                qh @ vs @ * rh @ __BIG_BASE * u @ j @ n @ + 2 - 8 * + @ + > or
                                if
                                    qh qh @ 1 - ! rh rh @ vt @ + !
                                    rh @ __BIG_BASE >= if break end
                                else
                                    break
                                end
                            again
                            0 0 0
                            with carry borrow i in
                                while i @ n @ < do
                                    qh @ v @ i @ 8 * + @ * carry @ +
                                    dup __BIG_BASE / carry swap !
                                    __BIG_BASE %
                                    u @ i @ j @ + 8 * + @ swap - borrow @ -
                                    dup 0 < if __BIG_BASE + borrow 1 ! else borrow 0 ! end
                                    u @ i @ j @ + 8 * + swap !
                                    i i @ 1 + !
                                end
                                u @ j @ n @ + 8 * + @ carry @ - borrow @ -
                                dup 0 < if
                                    # (one too many: the divisor added back)
                                    qh qh @ 1 - !
                                    0 0
                                    with t c2 k in
                                        while k @ n @ < do
                                            u @ k @ j @ + 8 * + @ v @ k @ 8 * + @ + c2 @ +
                                            dup __BIG_BASE >= if __BIG_BASE - c2 1 ! else c2 0 ! end
                                            u @ k @ j @ + 8 * + swap !
                                            k k @ 1 + !
                                        end
                                        u @ j @ n @ + 8 * + t @ c2 @ + !
                                    end
                                else
                                    u @ j @ n @ + 8 * + swap !
                                end
                            end
                            q @ 16 + j @ 8 * + qh @ !
                        end
                    end
                end
                # (the remainder: what is left of u, scaled back)
                n @ 0 __big_new
                with r in
                    r @ 16 + u @ n @ 8 * memcpy 2drop
                    r @ __big_norm d @ __big_divmod_small drop
                    r @ big_free
                end
                u @ hfree v @ hfree
                q @ __big_norm swap
            end
        end
    end
end

#big_divmod [*, a | b] -> [*, q | r]
# a divided by b, Python's way: q floored, r = a - q*b with b's sign;
# 0 0 when b is zero.
word big_divmod
    with a b in
        b @ 8 + @ 0 == if 0 0 ret end
        a @ b @ __big_cmp_mag 0 < if
            0 0 __big_new a @ big_copy
        else b @ 8 + @ 1 == if
            a @ b @ 16 + @ __big_divmod_small big_from_int
        else
            a @ b @ __big_divmod_mag
        end
        with q r in
            q @ 8 + @ if q @ a @ @ b @ @ != ! end
            r @ 8 + @ if r @ a @ @ ! end
            r @ 8 + @ 0 != a @ @ b @ @ != and if
                # (truncated: one less, the remainder taken to b's side)
                1 big_from_int
                with one in
                    q @ one @ big_sub q @ big_free q swap !
                    r @ b @ big_add r @ big_free r swap !
                    one @ big_free
                end
            end
            q @ r @
        end
    end
end

#big_div [*, a | b] -> [* | big]
# a divided by b, floored; 0 when b is zero.
word big_div
    big_divmod big_free
end

#big_mod [*, a | b] -> [* | big]
# a less b times a divided by b, floored (b's sign); 0 when b is zero.
word big_mod
    big_divmod swap big_free
end

#big_pow [*, big | e] -> [* | big]
# big to the power e (e >= 0).
word big_pow
    with b e in
        1 big_from_int b @ big_copy
        with r x in
            while e @ 0 > do
                e @ 1 band if r @ x @ big_mul r @ big_free r swap ! end
                e e @ 1 shr !
                e @ 0 > if x @ x @ big_mul x @ big_free x swap ! end
            end
            x @ big_free r @
        end
    end
end
