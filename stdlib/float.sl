# L2 Floating Point Library (Double Precision)

import stdlib.sl

# Arithmetic

#f+ [*, x1:float | x2:float] -> [* | x3:float]
# x1 + x2 for doubles.
:asm f+ [*, x1:float:xmm1 | x2:float:xmm0] -> [* | x3:float:xmm1] { addsd xmm1, xmm0 } ;

#f- [*, x1:float | x2:float] -> [* | x3:float]
# x1 - x2 for doubles.
:asm f- [*, x1:float:xmm1 | x2:float:xmm0] -> [* | x3:float:xmm1] { subsd xmm1, xmm0 } ;

#f* [*, x1:float | x2:float] -> [* | x3:float]
# x1 * x2 for doubles.
:asm f* [*, x1:float:xmm1 | x2:float:xmm0] -> [* | x3:float:xmm1] { mulsd xmm1, xmm0 } ;

#f/ [*, x1:float | x2:float] -> [* | x3:float]
# x1 / x2 for doubles.
:asm f/ [*, x1:float:xmm1 | x2:float:xmm0] -> [* | x3:float:xmm1] { divsd xmm1, xmm0 } ;

#fneg [* | x:float] -> [* | -x:float]
# -x for a double (its sign bit flipped).
:asm fneg [* | x:float:xmm0] -> [* | -x:float:xmm0] {
    mov rax, 0x8000000000000000
    movq xmm1, rax
    xorpd xmm0, xmm1
} ;

# Comparison

#f== [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 == x2, else 0 (0 for a NaN).
:asm f== [*, x1:float:xmm1 | x2:float:xmm0] -> [* | flag:rax] {
    ucomisd xmm0, xmm1
    mov rax, 0
    mov rcx, 0
    setz al
    setnp cl               ; unordered (a NaN) sets ZF and PF
    and rax, rcx
} ;

#f< [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 < x2, else 0 (0 for a NaN).
:asm f< [*, x1:float:xmm1 | x2:float:xmm0] -> [* | flag:rax] {
    ucomisd xmm0, xmm1
    mov rax, 0
    seta al               ; Above (a > b) -> b < a
} ;

#f> [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 > x2, else 0 (0 for a NaN).
:asm f> [*, x1:float:xmm1 | x2:float:xmm0] -> [* | flag:rax] {
    ucomisd xmm1, xmm0
    mov rax, 0
    seta al               ; b > a
} ;

# Conversion

#int>float [* | x] -> [* | xf:float]
# The integer x as a double (rounded when it needs more than 53 bits).
:asm int>float [* | n:rax] -> [* | x:float:xmm0] {
    xorps xmm0, xmm0    ; (cvtsi2sd alone waits for what xmm0 held)
    cvtsi2sd xmm0, rax
} ;

#float>int [* | xf:float] -> [* | x]
# The double truncated toward zero to an integer (a NaN, or a value past the
# range of an integer, gives -2^63).
:asm float>int [* | x:float:xmm0] -> [* | n:rax] { cvttsd2si rax, xmm0 } ;

#f<= [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 <= x2, else 0 (0 for a NaN).
:asm f<= [*, x1:float:xmm1 | x2:float:xmm0] -> [* | flag:rax] {
    ucomisd xmm0, xmm1
    mov rax, 0
    setae al              ; x2 >= x1, not unordered
} ;

#f>= [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 >= x2, else 0 (0 for a NaN).
:asm f>= [*, x1:float:xmm1 | x2:float:xmm0] -> [* | flag:rax] {
    ucomisd xmm1, xmm0
    mov rax, 0
    setae al              ; x1 >= x2, not unordered
} ;

#f!= [*, x1:float | x2:float] -> [* | flag]
# 1 if the double x1 != x2, else 0 (1 for a NaN).
word f!= f== 0 == end

#fnan? [* | x] -> [* | flag]
# 1 when x is a NaN.
word fnan? as int 1 shl 0xffe0000000000000 u> end wrapping

#finf? [* | x] -> [* | flag]
# 1 when x is infinite (either sign).
word finf? as int 1 shl 0xffe0000000000000 == end wrapping

# Constants (the bits of the doubles)

const F_INF 0x7ff0000000000000
const F_NAN 0x7ff8000000000000
const F_PI 0x400921fb54442d18
const F_E 0x4005bf0a8b145769

# Rounding and other operations

#fabs [* | x:float] -> [* | y:float]
# x without its sign.
:asm fabs [* | x:float:rax] -> [* | y:float:rax] { btr rax, 63 } ;

#fsqrt [* | x:float] -> [* | root:float]
# The square root of x (NaN for x < 0).
:asm fsqrt [* | x:float:xmm0] -> [* | root:float:xmm0] { sqrtsd xmm0, xmm0 } ;

#fmin [*, x1:float | x2:float] -> [* | x3:float]
# The smaller of x1 and x2; when one is a NaN, the other.
:asm fmin [*, a:float:xmm1 | b:float:xmm0] -> [* | m:float:xmm1] {
    ucomisd xmm1, xmm1
    jp .second
    ucomisd xmm0, xmm0
    jp .done
    minsd xmm1, xmm0
    jmp .done
.second:
    movapd xmm1, xmm0
.done:
} ;

#fmax [*, x1:float | x2:float] -> [* | x3:float]
# The larger of x1 and x2; when one is a NaN, the other.
:asm fmax [*, a:float:xmm1 | b:float:xmm0] -> [* | m:float:xmm1] {
    ucomisd xmm1, xmm1
    jp .second
    ucomisd xmm0, xmm0
    jp .done
    maxsd xmm1, xmm0
    jmp .done
.second:
    movapd xmm1, xmm0
.done:
} ;

#ffloor [* | x:float] -> [* | y:float]
# The largest integral double not above x.
:asm ffloor {
    sub rsp, 8
    fnstcw [rsp]
    mov ax, [rsp]
    and ax, 0xf3ff
    or ax, 0x0400             ; round down
    mov [rsp + 2], ax
    fldcw [rsp + 2]
    fld qword [r12]
    frndint
    fstp qword [r12]
    fldcw [rsp]
    add rsp, 8
} ;

#fceil [* | x:float] -> [* | y:float]
# The smallest integral double not below x.
:asm fceil {
    sub rsp, 8
    fnstcw [rsp]
    mov ax, [rsp]
    and ax, 0xf3ff
    or ax, 0x0800             ; round up
    mov [rsp + 2], ax
    fldcw [rsp + 2]
    fld qword [r12]
    frndint
    fstp qword [r12]
    fldcw [rsp]
    add rsp, 8
} ;

#ftrunc [* | x:float] -> [* | y:float]
# x without its fraction (rounded toward zero).
:asm ftrunc {
    sub rsp, 8
    fnstcw [rsp]
    mov ax, [rsp]
    or ax, 0x0c00             ; round toward zero
    mov [rsp + 2], ax
    fldcw [rsp + 2]
    fld qword [r12]
    frndint
    fstp qword [r12]
    fldcw [rsp]
    add rsp, 8
} ;

#fround [* | x:float] -> [* | y:float]
# x rounded to the nearest integral double, a half away from zero (C's
# round).
word fround
    dup ftrunc
    with x t in
        x @ t @ f- fabs 0x3fe0000000000000 f>= if
            t @ x @ 0 < if 0xbff0000000000000 else 0x3ff0000000000000 end f+
        else
            t @
        end
    end
end

#fmod [*, x1:float | x2:float] -> [* | r:float]
# The remainder of x1 / x2 with x1's sign, exactly (C's fmod).
:asm fmod {
    fld qword [r12]           ; x2
    fld qword [r12 + 8]       ; x1
.again:
    fprem
    fnstsw ax
    test ah, 4
    jnz .again
    fstp st1
    add r12, 8
    fstp qword [r12]
} ;

#ffloordivmod [*, x1:float | x2:float] -> [*, q:float | r:float]
# Python's divmod on doubles: q is x1 / x2 rounded down (a whole number),
# and r the remainder, 0 or with x2's sign (a zero r has x2's sign).  Both
# are worked out from fmod as Python does, so they agree with each other:
# 1.0 0.1 gives 9.0 and 0.09999999999999995 (1.0 0.1 f/ ffloor is 10.0).
# A 0.0 x2 gives nan twice.
word ffloordivmod
    with x y in
        x @ y @ fmod
        x @ over f- y @ f/
        with m d in
            m @ 0.0 f== if
                m y @ 0 < if -0.0 else 0.0 end !          # copysign(0, y)
            else
                y @ 0.0 f< m @ 0.0 f< != if
                    m m @ y @ f+ !
                    d d @ 1.0 f- !
                end
            end
            d @ 0.0 f== if
                x @ y @ f/ 0 < if -0.0 else 0.0 end       # copysign(0, x / y)
            else
                d @ ffloor
                d @ over f- 0.5 f> if 1.0 f+ end
            end
            m @
        end
    end
end

#ffloordiv [*, x1:float | x2:float] -> [* | q:float]
# x1 / x2 rounded down, as Python's // on doubles (see ffloordivmod).
word ffloordiv ffloordivmod drop end

#ffloormod [*, x1:float | x2:float] -> [* | r:float]
# The remainder of ffloordiv: 0 or with x2's sign, as Python's % on
# doubles (fmod's has x1's sign).
word ffloormod ffloordivmod nip end

# Exponentials, logarithms and trigonometry (the x87 unit's, in 80-bit
# precision, rounded once to a double)

#fsin [* | x:float] -> [* | y:float]
# The sine of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
:asm fsin {
    fld qword [r12]
    fsin
    fnstsw ax
    test ah, 4
    jz .ok
    fstp st0
    mov rax, 0x7ff8000000000000
    mov [r12], rax
    jmp .done
.ok:
    fstp qword [r12]
.done:
} ;

#fcos [* | x:float] -> [* | y:float]
# The cosine of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
:asm fcos {
    fld qword [r12]
    fcos
    fnstsw ax
    test ah, 4
    jz .ok
    fstp st0
    mov rax, 0x7ff8000000000000
    mov [r12], rax
    jmp .done
.ok:
    fstp qword [r12]
.done:
} ;

#ftan [* | x:float] -> [* | y:float]
# The tangent of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
:asm ftan {
    fld qword [r12]
    fptan
    fnstsw ax
    test ah, 4
    jz .ok
    fstp st0
    mov rax, 0x7ff8000000000000
    mov [r12], rax
    jmp .done
.ok:
    fstp st0                  ; the 1.0 fptan pushes
    fstp qword [r12]
.done:
} ;

#fatan2 [*, y:float | x:float] -> [* | angle:float]
# The angle of the point (x, y) from the x axis, -pi to pi.
:asm fatan2 {
    fld qword [r12 + 8]       ; y
    fld qword [r12]           ; x
    fpatan                    ; atan(y / x), in the right quadrant
    add r12, 8
    fstp qword [r12]
} ;

#fatan [* | x:float] -> [* | angle:float]
# The arctangent of x, -pi/2 to pi/2.
word fatan 0x3ff0000000000000 fatan2 end

#__f_exp [* | x] -> [* | y]
# e^x for a finite x (0 or infinity when out of range).
:asm __f_exp {
    fld qword [r12]           ; x
    fldl2e
    fmulp                     ; t = x * log2(e)
    fld st0
    frndint                   ; n t
    fxch                      ; t n
    fsub st0, st1             ; f n (|f| <= 0.5)
    f2xm1                     ; 2^f-1 n
    fld1
    faddp                     ; 2^f n
    fscale                    ; 2^f * 2^n n
    fstp st1
    fstp qword [r12]
} ;

#fexp [* | x:float] -> [* | y:float]
# e^x.
word fexp
    dup fnan? if ret end
    dup F_INF == if ret end
    dup 0xfff0000000000000 == if drop 0 ret end
    __f_exp
end

#__f_powpos [*, x | y] -> [* | z]
# x^y for a finite x > 0 and a finite y (0 or infinity when out of range).
:asm __f_powpos {
    fld qword [r12]           ; y
    fld qword [r12 + 8]       ; x
    fyl2x                     ; t = y * log2(x)
    fld st0
    frndint                   ; n t
    fxch                      ; t n
    fsub st0, st1             ; f n
    f2xm1
    fld1
    faddp
    fscale
    fstp st1
    add r12, 8
    fstp qword [r12]
} ;

#flog [* | x:float] -> [* | y:float]
# The natural logarithm of x (-infinity for 0, NaN below 0).
:asm flog {
    fldln2
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

#flog2 [* | x:float] -> [* | y:float]
# The base-2 logarithm of x.
:asm flog2 {
    fld1
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

#flog10 [* | x:float] -> [* | y:float]
# The base-10 logarithm of x.
:asm flog10 {
    fldlg2
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

#__f_int? [* | x] -> [* | flag]
# 1 when x is an integral double.
word __f_int? dup ftrunc f== end

#__f_ipow [*, x:float | n] -> [* | y]
# x^n by squaring, for an integer n >= 0.
word __f_ipow
    0x3ff0000000000000 rot rot
    with r x n in
        r @
        while n @ 0 > do
            n @ 1 band if x @ f* end
            x x @ x @ f* !
            n n @ 1 shr !
        end
    end
end

#fpow [*, x:float | y:float] -> [* | z:float]
# x raised to the power y (C's pow for the common cases: an integral y of
# any x, 1 for y = 0, NaN for a negative x and a fractional y).
word fpow
    with x y in
        y @ 0 f== if 0x3ff0000000000000 ret end
        x @ fnan? y @ fnan? or if F_NAN ret end
        y @ __f_int? y @ fabs 0x41e0000000000000 f< and if
            y @ float>int
            dup 0 < if
                neg x @ swap __f_ipow 0x3ff0000000000000 swap f/
            else
                x @ swap __f_ipow
            end
            ret
        end
        x @ 0 f== if y @ 0 < if F_INF else 0 end ret end
        x @ 0 < if F_NAN ret end
        x @ F_INF == if y @ 0 < if 0 else F_INF end ret end
        y @ finf? if
            # an infinite y: 0 or infinity, by whether |x| is below 1
            x @ fabs 0x3ff0000000000000 f== if 0x3ff0000000000000 ret end
            x @ fabs 0x3ff0000000000000 f< y @ 0 < == if F_INF else 0 end ret
        end
        x @ y @ __f_powpos
    end
end

# ---------------------------------------------------------------------------
#  Writing doubles as text
# ---------------------------------------------------------------------------

# Scratch space, in .bss: the text (400 bytes, its digits written from 376
# bytes in backwards and an exponent after them; the longest, a %f of the
# largest double with 40 decimals, is 351 bytes), the number being
# converted in 32-bit pieces one to a cell, the lowest first (48 cells:
# the largest double times 10^40, or the smallest times 10^364, takes
# fewer than 1300 bits), and six cells of state: the address the text
# starts at, the number of pieces, the number of digits put so far, the
# number of digits after the point, the address the text ends at and the
# exponent of the last f>str_e.  They are shared: the text one of these
# words leaves is valid until the next call of any of them.
#__float_reserve [*] -> [*]
word __float_reserve
end
immediate compile-only
__float_reserve

#__f_text [*] -> [* | addr]
# The text buffer.
:asm __f_text [*] -> [* | addr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 656
}
;

#__f_limbs [*] -> [* | addr]
# The pieces of the number being converted.
:asm __f_limbs [*] -> [* | addr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rax, [gs:8]
.tls2:
    add rax, 1056
}
;

#__f_state [*] -> [* | addr]
# The start of the text, the number of pieces, the digit count, the digits
# after the point, the end of the text and the last exponent.
:asm __f_state [*] -> [* | addr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls3
    mov rax, [gs:8]
.tls3:
    add rax, 608
}
;

#__f_n@ [*] -> [* | n]
# The number of pieces the number has.
inline word __f_n@ __f_state 8 + @ end

#__f_n! [* | n] -> [*]
# Sets the number of pieces.
inline word __f_n! __f_state 8 + swap ! end

#__f_limb@ [* | i] -> [* | piece]
# Piece i of the number (0 past its top).
word __f_limb@
    dup __f_n@ < if 8 * __f_limbs + @ else drop 0 end
end

#__f_limb! [*, i | piece] -> [*]
# Sets piece i of the number.
word __f_limb! swap 8 * __f_limbs + swap ! end

#__f_mul [* | k] -> [*]
# Multiplies the number by k (below 2^31).
word __f_mul
    0 0 with k carry i in
        while i @ __f_n@ < do
            i @ __f_limb@ k @ * carry @ +
            carry over 32 shr !
            i @ swap 4294967295 band __f_limb!
            i i @ 1 + !
        end
        carry @ if __f_n@ carry @ __f_limb! __f_n@ 1 + __f_n! end
    end
end

#__f_mul10 [* | s] -> [*]
# Multiplies the number by 10^s (s >= 0).
word __f_mul10
    while dup 9 >= do 1000000000 __f_mul 9 - end
    1 swap for 10 * end
    dup 1 > if __f_mul else drop end
end

#__f_shl [* | s] -> [*]
# Shifts the number left by s bits.
word __f_shl
    dup 5 shr swap 31 band 0 0
    with q b carry i in
        b @ if
            while i @ __f_n@ < do
                i @ __f_limb@ b @ shl carry @ bor
                carry over 32 shr !
                i @ swap 4294967295 band __f_limb!
                i i @ 1 + !
            end
            carry @ if __f_n@ carry @ __f_limb! __f_n@ 1 + __f_n! end
        end
        q @ if
            # whole pieces up by q, zeros under them
            __f_n@
            while dup 0 > do
                1 - dup q @ + over __f_limb@ __f_limb!
            end
            drop
            q @ for r@ 1 - 0 __f_limb! end
            __f_n@ q @ + __f_n!
        end
    end
end

#__f_bit [* | i] -> [* | bit]
# Bit i of the number.
word __f_bit
    dup 5 shr __f_limb@ swap 31 band shr 1 band
end

#__f_below [* | i] -> [* | flag]
# Nonzero when a bit of the number under bit i is set.
word __f_below
    dup 5 shr swap 31 band
    with j b in
        j @ __f_limb@ 1 b @ shl 1 - band
        j @ __f_n@ min
        for r@ 1 - __f_limb@ bor end
    end
end

#__f_shr [* | k] -> [*]
# Shifts the number right by k bits (the bits shifted out are lost).
word __f_shr
    dup 5 shr swap 31 band 0 0
    with q b i m in
        q @ __f_n@ >= if 0 __f_n! ret end
        m __f_n@ q @ - !
        while i @ m @ < do
            i @
            i @ q @ + __f_limb@ b @ shr
            i @ q @ + 1 + __f_limb@ 32 b @ - shl bor 4294967295 band
            __f_limb!
            i i @ 1 + !
        end
        m @ __f_n!
    end
end

#__f_inc [*] -> [*]
# Adds 1 to the number.
word __f_inc
    0
    begin
        dup __f_n@ == if
            dup 1 __f_limb! 1 + __f_n! ret
        end
        dup __f_limb@ 1 +
        dup 4294967296 < if __f_limb! ret end
        drop dup 0 __f_limb! 1 +
    again
end

#__f_shr_round [*, k | sticky] -> [*]
# Divides the number by 2^k (k > 0), rounding to the nearest and a tie to
# the even neighbour; sticky is nonzero when the number stands for a value
# a little above it (bits already cut off below).
word __f_shr_round
    with k sticky in
        # the bit under the cut, and whether anything below that one is set
        k @ 1 - __f_bit
        k @ 1 - __f_below sticky @ or
        k @ __f_shr
        swap if
            0 __f_limb@ 1 band or if __f_inc end
        else
            drop
        end
    end
end

#__f_trim [*] -> [*]
# Drops the zero pieces at the top of the number.
word __f_trim
    begin
        __f_n@ dup 0 == if drop ret end
        1 - dup __f_limb@ if drop ret end
        __f_n!
    again
end

#__f_divk [* | k] -> [* | rem]
# Divides the number by k (1 to 2^32 - 1), leaving the remainder.
word __f_divk
    >r 0 __f_n@
    while dup 0 > do
        1 - swap 32 shl over __f_limb@ bor
        r@ u/mod
        2 pick swap __f_limb!
        swap
    end
    drop rdrop
end

#__f_div10 [* | t:int] -> [* | sticky]
# Divides the number by 10^t (t >= 0), rounding down: nonzero when the
# remainder was.
word __f_div10
    0 swap
    while dup 9 >= do 1000000000 __f_divk rot bor swap 9 - end
    1 swap for 10 * end
    dup 1 > if __f_divk bor else drop end
end

#__f_div10_round [* | t] -> [*]
# Divides the number by 10^t (t > 0), rounding to the nearest and a tie to
# the even neighbour.
word __f_div10_round
    1 - __f_div10 10 __f_divk
    with sticky d in
        d @ 5 > d @ 5 == sticky @ 0 __f_limb@ 1 band or and or if __f_inc end
    end
end

#__f_load [* | x] -> [* | e]
# Sets the number to the mantissa of |x| (finite): |x| is the number times
# 2^e.
word __f_load
    dup 52 shr 2047 band swap 4503599627370495 band
    with be m in
        be @ if m @ 4503599627370496 bor be @ 1075 - else m @ -1074 end
        swap dup 4294967295 band 0 swap __f_limb!
        32 shr 1 swap __f_limb!
        2 __f_n!
    end
end

#__f_scaled [*, x:float | s:int] -> [*]
# Sets the number to |x| * 10^s rounded to an integer (to the nearest, a tie
# to the even one).
word __f_scaled
    swap as int __f_load
    with s e in
        s @ 0 >= if
            s @ __f_mul10
            e @ 0 >= if e @ __f_shl else e @ neg 0 __f_shr_round end
        else
            e @ 0 >= if
                e @ __f_shl s @ neg __f_div10_round
            else
                s @ neg __f_div10 e @ neg swap __f_shr_round
            end
        end
    end
end

#__f_pow5 [* | n:int] -> [* | p:int]
# 5^n for an n from 0 to 27 (the powers one cell holds).
:asm __f_pow5 [* | n:int:rcx] -> [* | p:int:rax] {
    lea rax, [rel .powers]
    mov rax, [rax + rcx*8]
    jmp .end
.powers:
    dq 1, 5, 25, 125
    dq 625, 3125, 15625, 78125
    dq 390625, 1953125, 9765625, 48828125
    dq 244140625, 1220703125, 6103515625, 30517578125
    dq 152587890625, 762939453125, 3814697265625, 19073486328125
    dq 95367431640625, 476837158203125, 2384185791015625, 11920928955078125
    dq 59604644775390625, 298023223876953125, 1490116119384765625, 7450580596923828125
.end:
}
;

#__f_dec [*, x, s:int | pow5:int] -> [*, d:int | rest:int]
# |x| * 10^s for an s from -27 to 27 (pow5 is 5^|s|), exactly: d is it
# rounded down, rest what is cut off: 0 nothing, 1 below a half, 2 a half,
# 3 more; -1 when d would not be below 2^63.
:asm __f_dec [*, x:rax, s:int:r8 | pow5:int:r9] -> [*, d:int:rax | rest:int:r10] {
    ; |x| = r11 * 2^rcx
    mov rcx, rax
    shr rcx, 52
    mov r11, 4503599627370495
    and r11, rax
    and ecx, 2047
    jz .small
    bts r11, 52
    dec ecx
.small:
    sub rcx, 1074
    add rcx, r8                    ; (10^s is 5^s * 2^s)
    test r8, r8
    js .divided
    ; the mantissa times 5^s, then the shift
    mov rax, r11
    mul r9
    test rcx, rcx
    js .down
    ; up: an integer
    test rdx, rdx
    jnz .large
    test rax, rax
    jz .exact
    bsr r9, rax
    add r9, rcx
    cmp r9, 62
    ja .large
    shl rax, cl
.exact:
    xor r10d, r10d
    jmp .done
.down:
    neg rcx
    cmp rcx, 127
    ja .tiny
    ; the bit under the cut, and those below it
    xor r10d, r10d
    cmp ecx, 64
    ja .high
    je .word
    mov r8, rax
    shrd rax, rdx, cl
    shr rdx, cl
    jnz .large
    neg ecx
    shl r8, cl                     ; what is cut off, at the top of a cell
    jmp .rest
.word:
    mov r8, rax
    mov rax, rdx
    jmp .rest
.high:
    mov r8, rdx
    neg ecx
    shl r8, cl
    neg ecx
    test rax, rax
    setnz r10b
    or r8, r10                     ; (its last bit is free: not 64 are cut)
    mov rax, rdx
    shr rax, cl
.rest:
    ; r8 against a half
    test rax, rax
    js .large
    xor r10d, r10d
    test r8, r8
    jz .done
    mov r10d, 1
    jns .done
    add r8, r8
    mov r10d, 2
    jz .done
    mov r10d, 3
    jmp .done
.tiny:
    ; below 2^-10 (the product is below 2^117)
    or rdx, rax
    xor eax, eax
    xor r10d, r10d
    test rdx, rdx
    setnz r10b
    jmp .done
.divided:
    ; the mantissa, shifted up or not, by 5^-s, then a shift down
    xor edx, edx
    mov rax, r11
    xor r8d, r8d
    test rcx, rcx
    js .by
    cmp rcx, 63
    ja .large
    mov r10, rcx
    shld rdx, rax, cl
    shl rax, cl
.by:
    cmp rdx, r9
    jae .large
    div r9
    test rax, rax
    js .large
    test rcx, rcx
    js .and_down
    ; the remainder against a half of 5^-s (which is odd: no tie)
    xor r10d, r10d
    test rdx, rdx
    jz .done
    add rdx, rdx
    mov r10d, 1
    cmp rdx, r9
    jb .done
    mov r10d, 3
    jmp .done
.and_down:
    neg rcx
    cmp rcx, 63
    ja .under
    mov r8, rax
    shr rax, cl
    neg ecx
    shl r8, cl
    test rdx, rdx
    setnz dl
    movzx edx, dl
    or r8, rdx                     ; (its last bit is free)
    jmp .rest
.under:
    ; below a half: the quotient is below 2^53
    or rdx, rax
    xor eax, eax
    xor r10d, r10d
    test rdx, rdx
    setnz r10b
    jmp .done
.large:
    mov r10, -1
.done:
}
;

#__f_near [*, x | s:int] -> [* | d:int]
# |x| * 10^s rounded to an integer (to the nearest, a tie to the even
# one), or -1 when s or the integer is too large for __f_dec.
word __f_near
    dup 27 + 54 u> if 2drop -1 ret end
    dup abs __f_pow5 __f_dec
    dup 2 < if 0 < if drop -1 end ret end
    2 == if dup 1 band + else 1 + end
end

#__f_digits [*, state:ptr, d:int | frac:int] -> [*]
# __f_render for the number d.
:asm __f_digits [*, state:ptr:rdi, d:int:rax | frac:int:rcx] -> [*] {
    ; rsi the place, from the last digit on toward the front, rax what is left
    ; of d, r9 the factor that divides by 10 (the product's high half >> 3)
    mov rsi, [rdi]
    xor r8d, r8d                   ; the digits put
    mov r9, 0xcccccccccccccccd
.digit:
    cmp r8, rcx
    jne .no_point
    test rcx, rcx
    jz .no_point
    dec rsi
    mov byte [rsi], '.'
.no_point:
    mov r10, rax
    mul r9
    shr rdx, 3                     ; divided by 10
    lea r11, [rdx + rdx*4]
    add r11, r11
    sub r10, r11
    add r10d, 48
    dec rsi
    mov [rsi], r10b
    inc r8
    mov rax, rdx
    test rax, rax
    jnz .digit
    cmp r8, rcx
    jle .digit
    mov [rdi], rsi
    mov [rdi + 16], r8
    mov [rdi + 24], rcx
}
;

#__f_put_scaled [*, x:float, s:int | frac:int] -> [*]
# Puts |x| * 10^s, rounded to an integer, as the text, with a point before
# the last frac digits.
word __f_put_scaled
    let x s frac in
        x s __f_near let d in
            d 0 < if
                x s __f_scaled
                frac __f_render
            else
                __f_state d frac __f_digits
            end
        end
    end
end

#__f_put [* | byte] -> [*]
# Puts a byte before the text.
word __f_put
    __f_state @ 1 - dup __f_state swap ! swap u8!
end

#__f_append [* | byte] -> [*]
# Puts a byte after the text.
word __f_append
    __f_state 32 + @ swap u8! __f_state 32 + 1 +!
end

#__f_digit [* | d] -> [*]
# Puts a digit before the text, the point first when as many digits as go
# after it are there.
word __f_digit
    __f_state 16 + @ __f_state 24 + @ == __f_state 24 + @ 0 > and if 46 __f_put end
    48 + __f_put
    __f_state 16 + dup @ 1 + !
end

#__f_begin [*] -> [*]
# An empty text.
word __f_begin
    __f_text 376 + dup __f_state swap ! __f_state 32 + swap !
end

#__f_render [* | frac] -> [*]
# Puts the number's digits as the text, with a point before the last frac
# of them (none for 0), and at least one digit before the point.
word __f_render
    __f_state 24 + swap !
    __f_state 16 + 0 !
    begin
        __f_trim
        __f_n@ 0 == if break end
        __f_div1e9
        9 for dup 10 % __f_digit 10 / end
        drop
    again
    while __f_state 16 + @ __f_state 24 + @ 1 + < do 0 __f_digit end
    # the leading zeros, down to one before the point
    while
        __f_state 16 + @ __f_state 24 + @ 1 + > __f_state @ u8@ 48 == and
    do
        __f_state dup @ 1 + !
        __f_state 16 + dup @ 1 - !
    end
end

#__f_div1e9 [*] -> [* | rem]
# Divides the number by 10^9, leaving the remainder.
word __f_div1e9 1000000000 __f_divk end

#__f_special [* | x] -> [* | flag]
# For an infinity or a NaN, puts "inf" or "nan" as the text: 1; else 0.
word __f_special
    as int dup 52 shr 2047 band 2047 != if drop 0 ret end
    # bytes, not a string literal, so that compile-time code can call it
    4503599627370495 band if
        110 __f_put 97 __f_put 110 __f_put
    else
        102 __f_put 110 __f_put 105 __f_put
    end
    1
end

#__f_text_of [* | x] -> [*, addr | len]
# The text, with a '-' before it when x's sign bit is set.
word __f_text_of
    0 < if 45 __f_put end
    __f_state @ __f_state 32 + @ over -
end

#__f_fixed [*, xf:float | prec] -> [*, addr | len]
# f>str_f's text, prec from 0 to 40 (to 43 for one of f>str_g's, below 1).
word __f_fixed
    let x p in
        __f_begin
        x __f_special not if x p p __f_put_scaled end
        x __f_text_of
    end
end

#f>str_f [*, xf:float | prec] -> [*, tmp addr | len]
# The double as C's printf("%.*f") writes it: prec digits after the point
# (0 to 40; none and no point for 0), rounded to the nearest from the exact
# binary value (a tie to even), every digit of a large number, and inf or
# nan (a - before any of them when the sign bit is set).  The text is in a
# static buffer that the next of these words overwrites.
word f>str_f 0 max 40 min __f_fixed end

#f>str [* | xf:float] -> [*, tmp addr | len]
# f>str_f with 6 digits after the point, as C's printf("%f").
word f>str 6 f>str_f end

#__f_log10_est [* | x] -> [* | e]
# About log10(|x|) for a finite nonzero x, rounded down: the exponent of
# its leading decimal digit, or one more or less.
word __f_log10_est
    as int dup 52 shr 2047 band
    dup if
        nip 1023 -
    else
        # below the normal range: from the top bit of the mantissa
        drop 4503599627370495 band -1075
        while over 0 > do swap 1 shr swap 1 + end
        nip
    end
    78913 * 18 sar
end

#__f_append_exp [* | e:int] -> [*]
# Puts the exponent after the text: e, a sign and at least two digits.
word __f_append_exp
    101 __f_append
    dup 0 < if 45 else 43 end __f_append
    abs
    dup 100 >= if dup 100 / 48 + __f_append 100 % end
    dup 10 / 48 + __f_append 10 % 48 + __f_append
end

#f>str_e [*, xf:float | prec] -> [*, tmp addr | len]
# The double as C's printf("%.*e") writes it: one digit, then prec (0 to
# 40) after the point, then e and the exponent (a sign and at least two
# digits), rounded to the nearest (a tie to even); inf or nan as f>str_f.
word f>str_e
    0 max 40 min
    with x p in
        __f_begin
        x @ __f_special not if
            x @ 0 f== if 0 else x @ __f_log10_est end
            with e in
                begin
                    __f_begin
                    x @ p @ e @ - p @ __f_put_scaled
                    __f_state 16 + @ p @ 1 + > if
                        e e @ 1 + ! continue
                    end
                    __f_state @ u8@ 48 == x @ 0 f!= and if
                        e e @ 1 - ! continue
                    end
                    break
                again
                __f_state 40 + e @ !
                e @ __f_append_exp
            end
        end
        x @ __f_text_of
    end
end

#__f_strip [*, addr, len | upto] -> [*, addr | len]
# Drops the zeros at the end of the text's first upto bytes after its
# point, and the point when nothing is left after it, moving the rest of
# the text down.
word __f_strip
    with a n k in
        a @ k @ 46 index_of_byte 0 < if a @ n @ ret end
        k @
        while dup 1 - a @ + u8@ 48 == do 1 - end
        dup 1 - a @ + u8@ 46 == if 1 - end
        with j in
            a @ j @ + a @ k @ + n @ k @ - memmove
            a @ n @ k @ j @ - -
        end
    end
end

#f>str_g [*, xf:float | prec] -> [*, tmp addr | len]
# The double as C's printf("%.*g") writes it: prec significant digits (1
# when 0; up to 40), in f>str_f's form when the exponent is at least -4
# and below prec, else in f>str_e's, without the zeros at the end of the
# fraction (nor a point with nothing after it).
word f>str_g
    dup 0 == if drop 1 end 40 min
    with x p in
        x @ fnan? x @ finf? or if x @ 0 f>str_f ret end
        x @ p @ 1 - f>str_e
        __f_state 40 + @
        with e in
            e @ -4 >= e @ p @ < and if
                2drop x @ p @ 1 - e @ - __f_fixed dup
            else
                2dup 101 last_index_of_byte
            end
            __f_strip
        end
    end
end

#__f_short_at [*, x:int, p:int | e:int] -> [*, d:int, e:int | flag:flag]
# |x|, not 0, rounded to p digits after the first as f>str_e does it: the
# digits as an integer, the decimal exponent (e: that or a smaller one near
# it), and whether they read back as |x|; -1 for one that __f_near or __fp_near does not
# take.
word __f_short_at
    let x p e in
        10 p for 10 * end let above in
            begin
                x p e - __f_near let d in
                    d 0 < if 0 e -1 ret end
                    d above >= if e 1 + e! continue end
                    d 10 * above < if e 1 - e! continue end
                    x 0x7fffffffffffffff band x!
                    d e p - __fp_near let bits in
                        bits 0 < if 0 e -1 ret end
                        bits x == if d e 1 ret end
                    end
                    # (a power of 2 has a nearer neighbour below than above:
                    # the next number up may do)
                    x 4503599627370495 band if 0 e 0 ret end
                    d 1 + e d 1 + e p - __fp_near x == ret
                end
            again
        end
    end
end

#__f_shortest [* | x] -> [*, d:int, p:int | e:int]
# The fewest digits with which x reads back, as an integer, how many come
# after the first, and the decimal exponent; p is -1 when __f_short_at
# cannot tell.
word __f_shortest
    dup as int 0x7fffffffffffffff band 0 == if drop 0 0 0 ret end
    dup __f_log10_est 0 0 0 16
    let x e d de lo hi in
        # (more digits are never worse, and 16 after the first do)
        while lo hi <= do
            lo hi + 2 / let p in
                x p e __f_short_at let dp ep ok in
                    ok 0 < if 0 -1 0 ret end
                    ok if dp d! ep de! p 1 - hi! else p 1 + lo! end
                end
            end
        end
        d lo de
    end
end

#__f_short_slow [* | x:float] -> [*]
# The text of f>str_short for a number above 0 that __f_shortest does not
# take (whose exponent is past the ones written without it).
word __f_short_slow
    let x in
        x as int 4503599627370495 band if
            # (as in __f_shortest)
            0 16 let lo hi in
                while lo hi < do
                    lo hi + 2 / let p in
                        x p f>str_e str>float drop x f== if p hi! else p 1 + lo! end
                    end
                end
                x lo f>str_e 2drop
            end
            ret
        end
        0
        begin
            x over f>str_e str>float drop x f== if break end
            # (the next number up, as in __f_short_at)
            __f_state 40 + @ let e in
                __f_begin
                x over e - __f_scaled __f_inc
                dup __f_render
                e __f_append_exp
            end
            x __f_text_of str>float drop x f== if break end
            1 +
        again
        drop
    end
end

#f>str_short [* | xf:float] -> [*, tmp addr | len]
# The shortest text that reads back as the same double, as Python's repr
# writes it: fixed, with at least one digit after the point, for a
# decimal exponent from -4 to 15 (0.0001, 0.1, 100.0), else with an
# exponent (1e-05, 1e+16); inf, -inf or nan.  The text is in the static
# buffer of f>str_f.
word f>str_short
    dup fnan? over finf? or if 6 f>str_g ret end
    dup __f_shortest
    let x d p e in
        p 0 < if
            x fabs __f_short_slow
        else
            __f_begin
            e -4 < e 15 > or if
                __f_state d p __f_digits
                e __f_append_exp
            elif p e > if
                __f_state d p e - __f_digits
            else
                e p - for d 10 * d! end
                __f_state d 0 __f_digits
                46 __f_append 48 __f_append
            end
        end
        x __f_text_of
    end
end

#fput [* | xf:float] -> [*]
# Prints a double as printf's %f does (see f>str).
word fput f>str write_buf end

#fputln [* | xf:float] -> [*]
# Prints a double as printf's %f does (see f>str), then a newline.
word fputln f>str 2dup + 10 u8! 1 + write_buf end

# ---------------------------------------------------------------------------
#  Reading doubles from text
# ---------------------------------------------------------------------------
#
# The digits make a big integer M and the power of ten a big integer D (or
# a factor of M); the quotient of M by D, scaled to 55 bits, is found
# exactly, and what is left rounds it, half to even.  Big integers are a
# count of 32-bit pieces and the pieces, one to a cell, the lowest first;
# M and D have 128 pieces each in .bss (800 digits and a power of ten down
# to 10^-1124 take fewer than 3800 bits), shared like the text above.

#__float_parse_reserve [*] -> [*]
word __float_parse_reserve
end
immediate compile-only
__float_parse_reserve

#__fp_m [*] -> [* | b]
# The big integer M.
:asm __fp_m [*] -> [* | b:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls4
    mov rax, [gs:8]
.tls4:
    add rax, 1440
}
;

#__fp_d [*] -> [* | b]
# The big integer D.
:asm __fp_d [*] -> [* | b:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls5
    mov rax, [gs:8]
.tls5:
    add rax, 2472
}
;

#__fp_limb [*, b | i] -> [* | addr]
# The address of piece i.
inline word __fp_limb 1 + 8 * + end

#__fp_trim [* | b] -> [*]
# No zero pieces at the top.
word __fp_trim
    with b in
        while b @ @ 0 > if b @ b @ @ 1 - __fp_limb @ 0 == else 0 end do
            b @ -1 +!
        end
    end
end

#__fp_set [*, b | v] -> [*]
# b = v (below 2^32).
word __fp_set
    with b v in
        b @ 1 !
        b @ 0 __fp_limb v @ !
        b @ __fp_trim
    end
end

#__fp_mul_add [*, b, m | a:int] -> [*]
# b = b * m + a (m and a below 2^31).
word __fp_mul_add
    0
    with b m carry i in
        while i @ b @ @ < do
            b @ i @ __fp_limb dup @ m @ * carry @ +
            dup 32 shr carry swap !
            0xffffffff band !
            i 1 +!
        end
        carry @ 0 != if
            b @ b @ @ __fp_limb carry @ !
            b @ 1 +!
        end
    end
end

#__fp_shl [*, b | k] -> [*]
# b = b * 2^k.
word __fp_shl
    with b k in
        b @ __fp_trim
        b @ @ 0 == if ret end
        k @ 32 % 0 0
        with bits carry i in
            bits @ 0 > if
                while i @ b @ @ < do
                    b @ i @ __fp_limb dup @ bits @ shl carry @ bor
                    dup 32 shr carry swap !
                    0xffffffff band !
                    i 1 +!
                end
                carry @ 0 != if
                    b @ b @ @ __fp_limb carry @ !
                    b @ 1 +!
                end
            end
        end
        k @ 32 /
        with w in
            w @ 0 > if
                b @ @
                with i in
                    while i @ 0 > do
                        i -1 +!
                        b @ i @ w @ + __fp_limb b @ i @ __fp_limb @ !
                    end
                end
                w @ for b @ r@ 1 - __fp_limb 0 ! end
                b @ w @ +!
            end
        end
    end
end

#__fp_bits [* | b] -> [* | n]
# The length of b in bits.
word __fp_bits
    dup __fp_trim
    with b in
        b @ @ 0 == if 0 ret end
        b @ @ 1 - 32 *
        b @ b @ @ 1 - __fp_limb @
        while dup 0 > do 1 shr swap 1 + swap end
        drop
    end
end

#__fp_cmp [*, a | b] -> [* | order]
# -1, 0 or 1: a compared with b.
word __fp_cmp
    over __fp_trim dup __fp_trim
    with a b in
        a @ @ b @ @ < if -1 ret end
        a @ @ b @ @ > if 1 ret end
        a @ @
        with i in
            while i @ 0 > do
                i -1 +!
                a @ i @ __fp_limb @ b @ i @ __fp_limb @
                2dup < if 2drop -1 ret end
                > if 1 ret end
            end
        end
        0
    end
end

#__fp_sub [*, a | b] -> [*]
# a = a - b (b not above a).
word __fp_sub
    0 0
    with a b borrow i in
        while i @ a @ @ < do
            a @ i @ __fp_limb @
            i @ b @ @ < if b @ i @ __fp_limb @ else 0 end -
            borrow @ -
            dup 0 < if
                1 32 shl + borrow 1 !
            else
                borrow 0 !
            end
            a @ i @ __fp_limb swap !
            i 1 +!
        end
        a @ __fp_trim
    end
end

#__fp_double [*, negative, digits | exp10] -> [* | bits]
# The double nearest to M * 10^exp10, where M has digits significant
# digits, with the sign.
word __fp_double
    0x7ff0000000000000
    with minus nsig x inf in
        __fp_m __fp_bits 0 == if
            0
        elif nsig @ x @ + 310 > if
            inf @
        elif nsig @ x @ + -324 < if
            0
        else
            __fp_d 1 __fp_set
            x @ 0 > if x @ for __fp_m 10 0 __fp_mul_add end end
            x @ 0 < if x @ neg for __fp_d 10 0 __fp_mul_add end end
            54 __fp_m __fp_bits __fp_d __fp_bits - -
            0 0
            with k q sticky in
                k @ 0 > if __fp_m k @ __fp_shl else __fp_d k @ neg __fp_shl end
                __fp_d 54 __fp_shl
                55 for
                    q q @ 2 * !
                    __fp_m __fp_d __fp_cmp 0 >= if
                        __fp_m __fp_d __fp_sub
                        q 1 +!
                    end
                    __fp_m 1 __fp_shl
                end
                sticky __fp_m __fp_bits 0 != !
                q @ 1 54 shl >= if
                    sticky sticky @ q @ 1 band or !
                    q q @ 1 shr !
                    k -1 +!
                end
                # below the normal range: fewer bits
                k @ 1075 - 0 max
                with sh in
                    sh @ 60 > if
                        sticky sticky @ q @ 0 != or !
                        q 0 !
                    else
                        sh @ for
                            sticky sticky @ q @ 1 band or !
                            q q @ 1 shr !
                        end
                    end
                    k k @ sh @ - !
                end
                q @ 1 shr 1076 k @ -
                with m be in
                    q @ 1 band sticky @ m @ 1 band or and if m 1 +! end
                    be @ 2047 >= if
                        inf @
                    else
                        be @ 1 - 52 shl m @ + inf @ min
                    end
                end
            end
        end
        minus @ if 1 63 shl bor end
    end
end

#__fp_word? [*, addr, len, word_addr | word_len] -> [* | flag]
# 1 when the string is the word, ignoring the case of ASCII letters.
word __fp_word?
    with a n w wn in
        n @ wn @ != if 0 ret end
        n @ for
            a @ r@ 1 - + u8@ 32 bor w @ r@ 1 - + u8@ != if 0 ret end
        end
        1
    end
end

#__fp_load [* | n] -> [*]
# The big integer M = n (from 0, below 10^18).
word __fp_load
    __fp_m over 1000000000 / __fp_set
    __fp_m 1000000000 rot 1000000000 % __fp_mul_add
end

#__fp_scaled [*, w:int, e:int | pow5:int] -> [* | bits:int]
# The double nearest to w * 10^e (a tie to the even one) for a w that is
# not 0 and an e from -27 to 27 (pow5 is 5^|e|): exactly, as w * 5^e fits
# two cells, and a quotient by 5^-e has 63 bits and its remainder.
:asm __fp_scaled [*, w:int:rax, e:int:r8 | pow5:int:r9] -> [* | bits:int:rax] {
    test r8, r8
    js .divided
    mul r9
    xor r10d, r10d                 ; nonzero: something below the bits kept
    test rdx, rdx
    jz .bits
    bsr rcx, rdx
    inc ecx                        ; the bits above one cell
    mov r10, rax
    shrd rax, rdx, cl
    add r8, rcx
    neg ecx
    test ecx, 63
    jz .bits                       ; (64: all of the low cell)
    shl r10, cl
    jmp .bits
.divided:
    bsr rcx, rax
    xor ecx, 63
    shl rax, cl
    sub r8, rcx
    bsr rcx, r9
    xor ecx, 63
    shl r9, cl
    lea r8, [r8 + rcx - 63]
    mov rdx, rax
    shr rdx, 1
    shl rax, 63
    div r9
    mov r10, rdx
.bits:
    ; rax * 2^r8: its highest bit to the top, 53 bits kept
    bsr rcx, rax
    xor ecx, 63
    shl rax, cl
    sub r8, rcx
    mov rdx, rax
    shr rax, 11
    and edx, 2047
    cmp edx, 1024
    jb .kept
    ja .up
    test r10, r10
    jnz .up
    test al, 1
    jz .kept
.up:
    inc rax                        ; (2^53: the next exponent, below)
.kept:
    add r8, 1085                   ; the exponent's field, less one
    shl r8, 52
    add rax, r8
}
;

#__fp_near [*, w:int | e:int] -> [* | bits:int]
# The double nearest to w * 10^e, or -1 when e is not from -27 to 27.
word __fp_near
    over 0 == if 2drop 0 ret end
    dup abs 22 <= if over 53 shr 0 == else 0 end if
        # w and 5^|e| are doubles, so one division or product rounds right;
        # 2^e is added to the exponent
        dup 4503599627370496 * -rot
        dup abs __f_pow5 int>float
        swap 0 < if swap int>float swap f/ else swap int>float f* end
        as int + ret
    end
    dup 27 + 54 u> if 2drop -1 ret end
    dup abs __f_pow5 __fp_scaled
end

#__fp_scan [*, p:ptr | n:int] -> [*, w:int, e:int | minus:int]
# Reads a decimal number of up to 19 digits (zeros before them aside): its
# digits as an integer, the power of ten and whether it has a '-'; minus is
# -1 for any other text.
word __fp_scan
    dup 0 <= if 2drop 0 0 -1 ret end
    over + 0 0 0 0 0 0 0
    # (nsig: the digits from the first that is not 0 on; at an exponent, its
    # value.  start: where the digits start.  point: whether there was one;
    # at an exponent, whether it has a '-'.)
    let p end_ w e minus nsig point start c in
        p u8@ '-' == if 1 minus! end
        p u8@ dup '-' == swap '+' == or if p 1 + p! end
        p start!
        while p end_ < do
            p u8@ '0' - c!
            p 1 + p!
            c 10 u< if
                e point - e!
                w 10 * c + w!
                w nsig bor if nsig 1 + nsig! end
                nsig 19 > if 0 0 -1 ret end
            elif c '.' '0' - == point 0 == and if
                1 point!
            elif c 32 bor 'e' '0' - == if
                # an exponent, after a digit
                p 1 - start - point <= p end_ >= or if 0 0 -1 ret end
                0 nsig!
                p u8@ '-' == point!
                p u8@ dup '-' == swap '+' == or if p 1 + p! end
                p end_ >= if 0 0 -1 ret end
                while p end_ < do
                    p u8@ '0' - c!
                    p 1 + p!
                    c 10 u>= if 0 0 -1 ret end
                    nsig 10 * c + nsig!
                    nsig 100000 >= if 0 0 -1 ret end
                end
                point if nsig neg nsig! end
                w e nsig + minus ret
            else
                0 0 -1 ret
            end
        end
        p start - point <= if 0 0 -1 ret end
        w e minus
    end
end
wrapping

#str>float [*, addr | len] -> [*, xf:float | ok]
# The double nearest to the decimal number in the string (strtod's form:
# an optional sign, digits with an optional point, an optional exponent
# e or E with an optional sign; or inf, infinity or nan, in either case),
# rounded correctly, half to even; ok is 1.  Anything else, a space
# included, leaves 0 0.  Past 800 significant digits the rest only round.
word str>float
    # most: up to 19 digits, and a power of ten from -27 to 27
    2dup __fp_scan let w e minus in
        minus 0 >= if
            w e __fp_near let bits in
                bits 0 >= if nip drop bits minus if 1 63 shl bor end as float 1 ret end
            end
        end
    end
    0 0
    with p n i minus in
        n @ 0 == if 0.0 0 ret end
        p @ u8@ dup 45 == swap 43 == or if
            minus p @ u8@ 45 == ! i 1 !
        end
        p @ i @ + n @ i @ -
        with s sn in
            s @ sn @ "inf" __fp_word? s @ sn @ "infinity" __fp_word? or if
                minus @ if 0xfff0000000000000 as float else F_INF end 1 ret
            end
            s @ sn @ "nan" __fp_word? if minus @ if 0xfff8000000000000 as float else F_NAN end 1 ret end
        end
        # (up to 18 digits are kept in small, more in the big integer M)
        0 0 0 0 0 0 0 0 0 0
        with point inexp eneg ev edig ndig nsig scale trunc small in
            while i @ n @ < do
                p @ i @ + u8@
                with c in
                    c @ 48 >= c @ 57 <= and if
                        c @ 48 -
                        with d in
                            inexp @ if
                                ev @ 100000 < if ev ev @ 10 * d @ + ! end
                                edig 1 +!
                            else
                                ndig 1 +!
                                nsig @ 800 < if
                                    nsig @ 0 > d @ 0 != or if nsig 1 +! end
                                    nsig @ 18 <= if
                                        small small @ 10 * d @ + !
                                    else
                                        nsig @ 19 == if small @ __fp_load end
                                        __fp_m 10 d @ __fp_mul_add
                                    end
                                    point @ if scale -1 +! end
                                else
                                    point @ not if scale 1 +! end
                                    d @ 0 != if trunc 1 ! end
                                end
                            end
                        end
                    elif c @ 46 == point @ not and inexp @ not and if
                        point 1 !
                    elif c @ 32 bor 101 == inexp @ not and ndig @ 0 > and if
                        inexp 1 !
                        i @ 1 + n @ < if
                            p @ i @ + 1 + u8@
                            dup 45 == over 43 == or if
                                eneg swap 45 == ! i 1 +!
                            else
                                drop
                            end
                        end
                    else
                        0.0 0 ret
                    end
                end
                i 1 +!
            end
            ndig @ 0 == inexp @ edig @ 0 == and or if 0.0 0 ret end
            trunc @ if
                __fp_m 10 1 __fp_mul_add
                scale -1 +!
                nsig 1 +!
            end
            scale @ eneg @ if ev @ neg else ev @ end +
            nsig @ 18 <= if
                small @ __fp_load
            end
            minus @ nsig @ rot __fp_double as float
            1
        end
    end
end
