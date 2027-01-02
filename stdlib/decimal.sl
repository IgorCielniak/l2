# decimal - exact decimal numbers, for amounts of money
#
#   import decimal.sl
#
#   "19.99" dec_parse drop let price:Dec in
#       3 dec_from_int let n:Dec in
#           price n dec_mul                            # 59.97, exact
#           dup dec_to_str 2dup puts str_free dec_free
#           price n 2 ROUND_HALF_EVEN dec_div          # 6.66: 2 digits, rounded
#           dup dec_to_str 2dup puts str_free dec_free
#           n dec_free
#       end
#       price dec_free
#   end
#
# A Dec is a whole number and a scale, how many of its digits stand after the
# point: 19.90 is 1990 and 2.  Nothing is rounded but by the words that take a
# rounding mode.  A sum and a difference have the larger scale of the two
# (1.5 + 2.25 = 3.75), a product the sum of both (1.10 * 2.0 = 2.200); dec_round
# sets it.  1.0 and 1.00 are equal for dec_cmp.
#
# No word changes a Dec: each returns a new one, and every Dec is freed with
# dec_free.  One whose number is from -2^55 to 2^55-1 (16 digits always fit)
# and whose scale is at most 127 is in the cell itself: it allocates nothing
# and dec_free does nothing.  A larger one is a block of hma.sl's halloc with a
# big of bigint.sl.  Which it is shows in no result, so free them all.
#
# The rounding modes (kind Rounding), for the digits dropped, with 2.5 and -2.5
# to 0 places:
#   ROUND_HALF_EVEN   the nearer one; a tie to the even digit (2, -2)
#   ROUND_HALF_UP     a tie away from zero (3, -3)
#   ROUND_HALF_DOWN   a tie toward zero (2, -2)
#   ROUND_UP          away from zero (3, -3)
#   ROUND_DOWN        toward zero (2, -2)
#   ROUND_CEILING     up (3, -2)
#   ROUND_FLOOR       down (2, -3)

import stdlib.sl
import hma.sl
import bigint.sl
import strbuf.sl
import float.sl
import lang/short_circuit.sl
import lang/is.sl

type Dec ptr
type Rounding int

const ROUND_HALF_EVEN 0
const ROUND_HALF_UP 1
const ROUND_HALF_DOWN 2
const ROUND_UP 3
const ROUND_DOWN 4
const ROUND_CEILING 5
const ROUND_FLOOR 6

# ---------------------------------------------------------------------------
#  A Dec's cell: the number << 8, the scale << 1, and 1; or a block's address,
#  which is even: the scale, then the number's big
# ---------------------------------------------------------------------------

[* | d:Dec] -> [* | bool]
inline word __dec_small? as int 1 band end

# The number of a small one.
[* | d:Dec] -> [* | v:int]
inline word __dec_val as int 8 sar end

# The block of one that is not small.  (Only here is a 0 seen, dec_parse's and
# dec_div's for none: ended with a message, not a fault.)
[* | d:Dec] -> [* | block:ptr]
word __dec_big
    dup 0 == if "error: decimal.sl: 0 is no Dec (dec_parse of another text, or dec_div by zero, gives it)" eputs 1 exit end
    as ptr
end

# The Dec of a big, which it takes over, and a scale (0 or more).
[*, big:ptr | scale:int] -> [* | d:Dec]
word __dec_wrap
    let b s in
        b big_to_int let v ok in
            ok v -36028797018963968 >= and v 36028797018963968 < and s 127 <= and if
                b big_free
                v 256 * s 1 shl bor 1 bor as Dec ret
            end
        end
        16 halloc dup s ! dup 8 + b ! as Dec
    end
end

# n with its last scale digits after the point: 1999 2 is 19.99 (scale 0 or
# more).
[*, n:int | scale:int] -> [* | own d:Dec]
word dec_new
    let v s in
        v -36028797018963968 >= v 36028797018963968 < and s 127 <= and if
            v 256 * s 1 shl bor 1 bor as Dec ret
        end
        v big_from_int s __dec_wrap
    end
end
must-use

[* | n:int] -> [* | own d:Dec]
word dec_from_int 0 dec_new end
must-use

# As dec_new, for a big of bigint.sl's (which stays the caller's).
[*, big:ptr | scale:int] -> [* | own d:Dec]
word dec_from_big swap big_copy swap __dec_wrap end
must-use

# Frees it (nothing for 0, which dec_parse and dec_div leave for no Dec).
[* | d:Dec] -> [*]
word dec_free
    let d in
        d __dec_small? d 0 == or if ret end
        d 8 + @ big_free d hfree
    end
end

# Another one of the same value, to free on its own.
[* | d:Dec] -> [* | own d:Dec]
word dec_copy
    let d:Dec in
        d __dec_small? if d ret end
        d __dec_big 8 + @ big_copy d @ __dec_wrap
    end
end
must-use

# How many digits it has after the point.
[* | d:Dec] -> [* | scale:int]
word dec_scale
    dup __dec_small? if as int 1 shr 127 band else __dec_big @ end
end

# The number without its point (19.90 is 1990), a new big.
[* | d:Dec] -> [* | own big:ptr]
word dec_to_big
    dup __dec_small? if __dec_val big_from_int else __dec_big 8 + @ big_copy end
end
must-use

# -1, 0 or 1.
[* | d:Dec] -> [* | sign:int]
word dec_sign
    dup __dec_small? if __dec_val dup 0 > swap 0 < - else __dec_big 8 + @ big_sign end
end

[* | d:Dec] -> [* | bool]
word dec_zero? dec_sign 0 == end

# ---------------------------------------------------------------------------
#  Powers of ten
# ---------------------------------------------------------------------------

# The product, and whether it fits in a cell.
[*, a:int:rax | b:int:rcx] -> [*, product:int:rax | ok:bool:rdx]
:asm __dec_mul? {
    xor edx, edx
    imul rax, rcx
    setno dl
}
;

# v times ten to the e (e >= 0); ok 0 when that is 2^62 or more in size.
[*, v:int | e:int] -> [*, v:int | ok:bool]
word __dec_times
    let v e in
        v 0 == if 0 1 ret end
        e 18 > if 0 0 ret end
        1 e for 10 * end
        v __dec_mul? not if 0 ret end
        dup abs 4611686018427387904 <
    end
end

# The big, which is freed, times ten to the e (e >= 0).
[*, big:ptr | e:int] -> [* | big:ptr]
word __dec_big_times
    let b e in
        e 0 <= if b ret end
        10 big_from_int dup e big_pow let ten p in
            b p big_mul
            ten big_free p big_free b big_free
        end
    end
end

# The Dec of a big, which it takes over, and a scale that may be below 0.
[*, big:ptr | scale:int] -> [* | d:Dec]
word __dec_shift
    dup 0 < if neg __dec_big_times 0 end
    __dec_wrap
end

# The numbers of both at the larger scale of the two, when both are small and
# stay below 2^62.
[*, a:Dec | b:Dec] -> [*, va:int, vb:int, scale:int | ok:bool]
word __dec_aligned
    let a b in
        a __dec_small? b __dec_small? and not if 0 0 0 0 ret end
        a dec_scale b dec_scale let sa sb in
            sa sb == if a __dec_val b __dec_val sa 1 ret end
            sa sb max let s in
                a __dec_val s sa - __dec_times
                b __dec_val s sb - __dec_times
                let va oka vb okb in va vb s oka okb and end
            end
        end
    end
end

# The same as new bigs, of any two.
[*, a:Dec | b:Dec] -> [*, biga:ptr, bigb:ptr | scale:int]
word __dec_bigs
    let a b in
        a dec_scale b dec_scale max let s in
            a dec_to_big s a dec_scale - __dec_big_times
            b dec_to_big s b dec_scale - __dec_big_times
            s
        end
    end
end

# ---------------------------------------------------------------------------
#  Arithmetic
# ---------------------------------------------------------------------------

# -1, 0 or 1 as a is less than, equal to or more than b.
[*, a:Dec | b:Dec] -> [* | c:int]
word dec_cmp
    let a b in
        a b __dec_aligned let va vb s ok in
            ok if va vb > va vb < - ret end
        end
        a b __dec_bigs drop let ba bb in
            ba bb big_cmp ba big_free bb big_free
        end
    end
end

[*, a:Dec | b:Dec] -> [* | own d:Dec]
word dec_add
    let a b in
        a b __dec_aligned let va vb s ok in
            ok if va vb + s dec_new ret end
        end
        a b __dec_bigs let ba bb s in
            ba bb big_add s __dec_wrap ba big_free bb big_free
        end
    end
end
must-use

[*, a:Dec | b:Dec] -> [* | own d:Dec]
word dec_sub
    let a b in
        a b __dec_aligned let va vb s ok in
            ok if va vb - s dec_new ret end
        end
        a b __dec_bigs let ba bb s in
            ba bb big_sub s __dec_wrap ba big_free bb big_free
        end
    end
end
must-use

[*, a:Dec | b:Dec] -> [* | own d:Dec]
word dec_mul
    let a b in
        a dec_scale b dec_scale + let s in
            a __dec_small? b __dec_small? and if
                a __dec_val b __dec_val __dec_mul? if s dec_new ret end drop
            end
            a dec_to_big b dec_to_big let ba bb in
                ba bb big_mul s __dec_wrap ba big_free bb big_free
            end
        end
    end
end
must-use

[* | d:Dec] -> [* | d:Dec]
word dec_neg
    let d in
        d __dec_small? if d __dec_val neg d dec_scale dec_new ret end
        d __dec_big 8 + @ big_neg d dec_scale __dec_wrap
    end
end
must-use

[* | d:Dec] -> [* | d:Dec]
word dec_abs dup dec_sign 0 < if dec_neg else dec_copy end end
must-use

# ---------------------------------------------------------------------------
#  Rounding and division
# ---------------------------------------------------------------------------

# Whether a quotient with a remainder goes one away from zero: half is -1, 0
# or 1 as the remainder is less than, just or more than half the divisor.
[*, neg:bool, half:int, odd:bool | mode:Rounding] -> [* | bool]
word __dec_away?
    let minus half odd mode in
        mode match
            [ROUND_HALF_EVEN] => half 0 > half 0 == odd and or
            [ROUND_HALF_UP] => half 0 >=
            [ROUND_HALF_DOWN] => half 0 >
            [ROUND_UP] => 1
            [ROUND_DOWN] => 0
            [ROUND_CEILING] => minus not
            [ROUND_FLOOR] => minus
            [_] => "decimal.sl: no such rounding mode" die 0
        end
    end
end

# a / b rounded to a whole number (both below 2^62 in size, b not 0).
[*, a:int, b:int | mode:Rounding] -> [* | q:int]
word __dec_quotient
    let a b mode in
        a b / a b % let q r in
            r 0 == if q ret end
            r abs 2 * b abs let twice whole in
                a 0 < b 0 < != twice whole > twice whole < - q 1 band mode __dec_away?
            end
            if a 0 < b 0 < != if q 1 - else q 1 + end else q end
        end
    end
end

# The same of two bigs, which are freed.
[*, a:ptr, b:ptr | mode:Rounding] -> [* | q:ptr]
word __dec_big_quotient
    let a b mode in
        a big_sign b big_sign * 0 < a big_abs b big_abs let minus ma mb in
            a big_free b big_free
            ma mb big_divmod let q r in
                r big_zero? not if
                    r r big_add let twice in
                        # (the lowest of q's limbs, base 10^9, is odd when q is)
                        minus twice mb big_cmp q big_zero? if 0 else q 16 + @ 1 band end mode __dec_away?
                        twice big_free
                    end
                    if
                        1 big_from_int let one in
                            q one big_add q big_free q! one big_free
                        end
                    end
                end
                r big_free ma big_free mb big_free
                minus if q big_neg q big_free else q end
            end
        end
    end
end

# a / b with places digits after the point, rounded by the mode; 0, which is
# no Dec, when b is zero.  places below 0 round to tens, hundreds, ...
[*, a:Dec, b:Dec, places:int | mode:Rounding] -> [* | own d:Dec]
word dec_div
    let a:Dec b:Dec places mode:Rounding in
        b dec_zero? if 0 as Dec ret end
        # (a's number times ten to the up, by b's)
        places a dec_scale - b dec_scale + let up in
            a __dec_small? b __dec_small? and if
                a __dec_val up 0 max __dec_times b __dec_val up neg 0 max __dec_times
                let na oka nb okb in
                    oka okb and if
                        na nb mode __dec_quotient
                        places 0 >= if places dec_new ret end
                        big_from_int places __dec_shift ret
                    end
                end
            end
            a dec_to_big up 0 max __dec_big_times
            b dec_to_big up neg 0 max __dec_big_times
            mode __dec_big_quotient places __dec_shift
        end
    end
end
must-use

# d with places digits after the point: rounded by the mode when it has more,
# with zeros added when it has fewer (2.5 to 2 places is 2.50).  places below
# 0 round to tens, hundreds, ... (1250 to -2 places is 1200 by half-even).
[*, d:Dec, places:int | mode:Rounding] -> [* | own d:Dec]
word dec_round
    let d places mode in d 1 dec_from_int places mode dec_div end
end
must-use

# Without the zeros at its end after the point: 2.500 is 2.5, 3.00 is 3.
[* | d:Dec] -> [* | own d:Dec]
word dec_trim
    let d:Dec in
        d dec_scale let s in
            d __dec_small? if
                d __dec_val let v in
                    while s 0 > and-if v 10 % 0 == end do v 10 / v! -1 s+! end
                    v s dec_new ret
                end
            end
            d dec_to_str let a n in
                0 while dup s < a n + 1 - 2 pick - u8@ '0' == and do 1 + end
                a n str_free
                let zeros in d s zeros - ROUND_DOWN dec_round end
            end
        end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Text, integers and floats
# ---------------------------------------------------------------------------

# The digits of an exponent, a sign before them (at most 9999 in size, so
# that a short text can not ask for much memory).
[*, addr:ptr | len:int] -> [*, e:int | ok:bool]
word __dec_exponent
    0 0 let a n minus e in
        n 0 > if a u8@ dup '-' == dup minus! swap '+' == or if 1 a+! -1 n+! end end
        n 0 <= if 0 0 ret end
        n for i in
            a i + u8@ '0' - let k in
                k 0 < k 9 > or if 0 0 ret end
                e 10 * k + e!
                e 9999 > if 0 0 ret end
            end
        end
        minus if e neg else e end 1
    end
end

# The number a text is: a sign, digits with a point, an exponent, as in 12,
# -0.50, .5, 1.5e3; its scale is the number of digits after the point, less
# the exponent (at least 0).  Any other text, a space in it too, leaves 0 0.
[*, addr:ptr | len:int] -> [*, own d:Dec | ok:bool]
word dec_parse
    let a n in
        n 0 > and-if a u8@ '-' == end
        n 0 > and-if a u8@ is? ['-' | '+'] end if 1 a+! -1 n+! end
        # (up to 18 digits with no exponent, as most are, at once)
        n 1 - 19 u< if
            0 -1 n let v frac i in
                while i 0 > do
                    a n + i - u8@ '0' - let k in
                        k 10 u< if v 10 * k + v!
                        elif k '.' '0' - == frac 0 < and if i 1 - frac!
                        else break end
                    end
                    -1 i+!
                end
                i 0 == n frac 0 < if 19 < else 1 > end and if
                    if v neg v! end
                    v frac 0 max dec_new 1 ret
                end
            end
        end
        # (the digits put together; the first of them gives way to a -)
        n 1 + halloc 1 0 0 0
        let minus digits len point frac e in
            digits '-' u8!
            n for i in
                a i + u8@ let ch in
                    ch is? ['0'..'9'] if
                        digits len + ch u8! 1 len+! point frac+!
                    elif ch '.' == point not and if
                        1 point!
                    elif ch is? ['e' | 'E'] len 1 > and if
                        a i + 1 + n i - 1 - __dec_exponent not if drop digits hfree 0 as Dec 0 ret end
                        e! break
                    else
                        digits hfree 0 as Dec 0 ret
                    end
                end
            end
            len 1 == if digits hfree 0 as Dec 0 ret end
            digits minus if len else 1 + len 1 - end big_parse drop
            digits hfree
            frac e - __dec_shift 1
        end
    end
end
# (19 digits are more than a cell holds: they are read again, one by one)
wrapping

# Its text, as a new string (free it with str_free): all its digits, those of
# the scale after the point, no exponent: -0.50, 12, 1000.00.
[* | d:Dec] -> [*, own addr:ptr | len:int]
word dec_to_str
    let d in
        d __dec_small? if d __dec_val abs uint>str else d __dec_big 8 + @ big_abs dup big_to_str rot big_free end
        d dec_scale d dec_sign 0 < let a n s minus in
            n s + 4 + strbuf_new
            minus if '-' strbuf_append_char end
            n s > if a n s - strbuf_append else '0' strbuf_append_char end
            s 0 > if
                '.' strbuf_append_char
                s n - 0 max for '0' strbuf_append_char end
                a n s - 0 max + n s min strbuf_append
            end
            d __dec_small? not if a n str_free end
            strbuf_detach
        end
    end
end

# The whole number it rounds to by the mode, when that fits in a cell (ok 1);
# 0 0 when it does not.
[*, d:Dec | mode:Rounding] -> [*, n:int | ok:bool]
word dec_to_int
    0 swap dec_round let r in
        r __dec_small? if r __dec_val 1 else r 8 + @ big_to_int end
        r dec_free
    end
end

# The double nearest to it.
[* | d:Dec] -> [* | float]
word dec_to_float
    dec_to_str let a n in
        a n str>float drop a n str_free
    end
end

# The shortest decimal that reads back as the same double (0.1 is 0.1), not
# the double's exact value; 0 0 for an infinity or nan.
[* | float] -> [*, own d:Dec | ok:bool]
word dec_from_float f>str_short dec_parse end
