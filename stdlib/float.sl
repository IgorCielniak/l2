# L2 Floating Point Library (Double Precision)

import stdlib.sl
import lang/short_circuit.sl
import lang/is.sl

# Arithmetic

# x1 + x2 for doubles.
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | float:xmm1]
:asm f+ { addsd xmm1, xmm0 } ;

# x1 - x2 for doubles.
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | float:xmm1]
:asm f- { subsd xmm1, xmm0 } ;

# x1 * x2 for doubles.
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | float:xmm1]
:asm f* { mulsd xmm1, xmm0 } ;

# x1 / x2 for doubles.
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | float:xmm1]
:asm f/ { divsd xmm1, xmm0 } ;

# -x for a double (its sign bit flipped).
[* | x:float:xmm0] -> [* | float:xmm0]
:asm fneg {
    mov rax, 0x8000000000000000
    movq xmm1, rax
    xorpd xmm0, xmm1
} ;

# Comparison

# 1 if the double x1 == x2, else 0 (0 for a NaN).
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | bool:rax]
:asm f== {
    ucomisd xmm0, xmm1
    mov rax, 0
    mov rcx, 0
    setz al
    setnp cl               ; unordered (a NaN) sets ZF and PF
    and rax, rcx
} ;

# 1 if the double x1 < x2, else 0 (0 for a NaN).
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | bool:rax]
:asm f< {
    ucomisd xmm0, xmm1
    mov rax, 0
    seta al               ; Above (a > b) -> b < a
} ;

# 1 if the double x1 > x2, else 0 (0 for a NaN).
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | bool:rax]
:asm f> {
    ucomisd xmm1, xmm0
    mov rax, 0
    seta al               ; b > a
} ;

# Conversion

# The integer x as a double (rounded when it needs more than 53 bits).
[* | n:int:rax] -> [* | x:float:xmm0]
:asm int>float {
    xorps xmm0, xmm0    ; (cvtsi2sd alone waits for what xmm0 held)
    cvtsi2sd xmm0, rax
} ;

# The double truncated toward zero to an integer (a NaN, or a value past the
# range of an integer, gives -2^63).
[* | float:xmm0] -> [* | n:int:rax]
:asm float>int { cvttsd2si rax, xmm0 } ;

# 1 if the double x1 <= x2, else 0 (0 for a NaN).
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | bool:rax]
:asm f<= {
    ucomisd xmm0, xmm1
    mov rax, 0
    setae al              ; x2 >= x1, not unordered
} ;

# 1 if the double x1 >= x2, else 0 (0 for a NaN).
[*, x1:float:xmm1 | x2:float:xmm0] -> [* | bool:rax]
:asm f>= {
    ucomisd xmm1, xmm0
    mov rax, 0
    setae al              ; x1 >= x2, not unordered
} ;

# 1 if the double x1 != x2, else 0 (1 for a NaN).
[*, x1:float | x2:float] -> [* | bool]
word f!= f== 0 == end

# 1 when x is a NaN.
[* | x:any] -> [* | bool]
word fnan? as int 1 shl 0xffe0000000000000 u> end wrapping

# 1 when x is infinite (either sign).
[* | x:any] -> [* | bool]
word finf? as int 1 shl 0xffe0000000000000 == end wrapping

# Constants (the bits of the doubles)

const F_INF 0x7ff0000000000000
const F_NAN 0x7ff8000000000000
const F_PI 0x400921fb54442d18
const F_E 0x4005bf0a8b145769

# Rounding and other operations

# x without its sign.
[* | x:float:rax] -> [* | y:float:rax]
:asm fabs { btr rax, 63 } ;

# The square root of x (NaN for x < 0).
[* | x:float:xmm0] -> [* | root:float:xmm0]
:asm fsqrt { sqrtsd xmm0, xmm0 } ;

# The smaller of x1 and x2; when one is a NaN, the other.
[*, a:float:xmm1 | b:float:xmm0] -> [* | m:float:xmm1]
:asm fmin {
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

# The larger of x1 and x2; when one is a NaN, the other.
[*, a:float:xmm1 | b:float:xmm0] -> [* | m:float:xmm1]
:asm fmax {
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

# The largest integral double not above x.
[* | x:float] -> [* | y:float]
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

# The smallest integral double not below x.
[* | x:float] -> [* | y:float]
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

# x without its fraction (rounded toward zero).
[* | x:float] -> [* | y:float]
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

# x rounded to the nearest integral double, a half away from zero (C's
# round).
[* | x:float] -> [* | y:float]
word fround
    dup ftrunc
    let x t in
        x t f- fabs 0x3fe0000000000000 f>= if
            t x 0 < if 0xbff0000000000000 else 0x3ff0000000000000 end f+
        else
            t
        end
    end
end

# The remainder of x1 / x2 with x1's sign, exactly (C's fmod).
[*, x1:float | x2:float] -> [* | r:float]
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

# Python's divmod on doubles: q is x1 / x2 rounded down (a whole number),
# and r the remainder, 0 or with x2's sign (a zero r has x2's sign).  Both
# are worked out from fmod as Python does, so they agree with each other:
# 1.0 0.1 gives 9.0 and 0.09999999999999995 (1.0 0.1 f/ ffloor is 10.0).
# A 0.0 x2 gives nan twice.
[*, x1:float | x2:float] -> [*, q:float | r:float]
word ffloordivmod
    let x y in
        x y fmod
        x over f- y f/
        let m d in
            m 0.0 f== if
                y 0 < if -0.0 else 0.0 end m!             # copysign(0, y)
            else
                y 0.0 f< m 0.0 f< != if
                    m y f+ m!
                    d 1.0 f- d!
                end
            end
            d 0.0 f== if
                x y f/ 0 < if -0.0 else 0.0 end           # copysign(0, x / y)
            else
                d ffloor
                d over f- 0.5 f> if 1.0 f+ end
            end
            m
        end
    end
end

# x1 / x2 rounded down, as Python's // on doubles (see ffloordivmod).
[*, x1:float | x2:float] -> [* | q:float]
word ffloordiv ffloordivmod drop end

# The remainder of ffloordiv: 0 or with x2's sign, as Python's % on
# doubles (fmod's has x1's sign).
[*, float | float] -> [* | r:float]
word ffloormod ffloordivmod nip end

# Exponentials, logarithms and trigonometry (the x87 unit's, in 80-bit
# precision, rounded once to a double)

# The sine of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
[* | x:float] -> [* | y:float]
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

# The cosine of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
[* | x:float] -> [* | y:float]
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

# The tangent of x (radians; NaN when |x| >= 2^63).  The x87 unit
# reduces x by a 66-bit pi: the result loses digits as |x| grows past
# about 10^6 (5 of them at 10^16).
[* | x:float] -> [* | y:float]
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

# The angle of the point (x, y) from the x axis, -pi to pi.
[*, y:float | x:float] -> [* | angle:float]
:asm fatan2 {
    fld qword [r12 + 8]       ; y
    fld qword [r12]           ; x
    fpatan                    ; atan(y / x), in the right quadrant
    add r12, 8
    fstp qword [r12]
} ;

# The arctangent of x, -pi/2 to pi/2.
[* | x:float] -> [* | angle:float]
word fatan 0x3ff0000000000000 fatan2 end

# e^x for a finite x (0 or infinity when out of range).
[* | x:any] -> [* | y:any]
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

# e^x.
[* | x:float] -> [* | y:float]
word fexp
    dup fnan? if ret end
    dup F_INF == if ret end
    dup 0xfff0000000000000 == if drop 0 ret end
    __f_exp
end

# x^y for a finite x > 0 and a finite y (0 or infinity when out of range).
[*, x:any | y:any] -> [* | z:any]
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

# The natural logarithm of x (-infinity for 0, NaN below 0).
[* | x:float] -> [* | y:float]
:asm flog {
    fldln2
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

# The base-2 logarithm of x.
[* | x:float] -> [* | y:float]
:asm flog2 {
    fld1
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

# The base-10 logarithm of x.
[* | x:float] -> [* | y:float]
:asm flog10 {
    fldlg2
    fld qword [r12]
    fyl2x
    fstp qword [r12]
} ;

# 1 when x is an integral double.
[* | x:float] -> [* | bool]
word __f_int? dup ftrunc f== end

# x^n by squaring, in the x87 unit's 64 bits and its range of exponents: one rounding
# for the double at the end, for an n that is not large.
[*, x:any | n:int] -> [* | y:any]
:asm __f_ipow {
    mov rax, [r12]
    mov rcx, rax
    neg rcx
    cmovs rcx, rax            ; |n|
    fld qword [r12 + 8]
    fld1                      ; r x
.next:
    test cl, 1
    jz .even
    fmul st0, st1
.even:
    shr rcx, 1
    jz .power
    fxch
    fmul st0, st0
    fxch
    jmp .next
.power:
    fstp st1
    test rax, rax
    jns .done
    fld1
    fdivrp st1, st0           ; 1 / r
.done:
    add r12, 8
    fstp qword [r12]
} ;

# x raised to the power y (C's pow for the common cases: an integral y of
# any x, 1 for y = 0, NaN for a negative x and a fractional y).
[*, x:float | y:float] -> [* | z:float]
word fpow
    let x y in
        y __f_int? y fabs 0x4090000000000000 f<= and if x y float>int __f_ipow ret end
        x 0 f> x F_INF f< and y fabs F_INF f< and if x y __f_powpos ret end
        x fnan? y fnan? or if F_NAN ret end
        y finf? if
            # (0 or infinity, by whether |x| is below 1)
            x fabs 0x3ff0000000000000 f== if 0x3ff0000000000000 ret end
            x fabs 0x3ff0000000000000 f< y 0 < == if F_INF else 0 end ret
        end
        0 let minus in
            y __f_int? if
                # (of a large y the logarithm is the exacter way: the sign apart; from 2^53 on y is even)
                x 0 < if y float>int 1 band minus! x fabs x! end
            end
            x 0 f== if y 0 < if F_INF else 0 end
            elif x 0 < if F_NAN ret
            elif x F_INF == if y 0 < if 0 else F_INF end
            else x y __f_powpos end
            minus if fneg end
        end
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
# starts at, the number of pieces, the number of digits put, one that is
# free, the address the text ends at and the exponent of the last f>str_e.  They are shared: the text one of these
# words leaves is valid until the next call of any of them.
[*] -> [*]
word __float_reserve
end
immediate compile-only
__float_reserve

# The text buffer.
[*] -> [* | addr:ptr:rax]
:asm __f_text {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 656
}
;

# The pieces of the number being converted.
[*] -> [* | addr:ptr:rax]
:asm __f_limbs {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rax, [gs:8]
.tls2:
    add rax, 1056
}
;

# The start of the text, the number of pieces, the digit count, a free cell,
# the end of the text and the last exponent.
[*] -> [* | addr:ptr:rax]
:asm __f_state {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls3
    mov rax, [gs:8]
.tls3:
    add rax, 608
}
;

# The number of pieces the number has.
[*] -> [* | n:int]
inline word __f_n@ __f_state 8 + @ end

# Sets the number of pieces.
[* | n:int] -> [*]
inline word __f_n! __f_state 8 + swap ! end

# Piece i of the number (0 past its top).
[* | i:int] -> [* | piece:any]
word __f_limb@
    dup __f_n@ < if 8 * __f_limbs + @ else drop 0 end
end

# Sets piece i of the number.
[*, i:int | piece:any] -> [*]
word __f_limb! swap 8 * __f_limbs + swap ! end

# Multiplies the number by k (below 2^31).
[* | k:int] -> [*]
word __f_mul
    0 0 let k carry i in
        while i __f_n@ < do
            i __f_limb@ k * carry +
            &carry over 32 shr !
            i swap 4294967295 band __f_limb!
            1 i+!
        end
        carry if __f_n@ carry __f_limb! __f_n@ 1 + __f_n! end
    end
end

# Multiplies the number by 10^s (s >= 0).
[* | s:any] -> [*]
word __f_mul10
    while dup 9 >= do 1000000000 __f_mul 9 - end
    1 swap for 10 * end
    dup 1 > if __f_mul else drop end
end

# Shifts the number left by s bits.
[* | s:int] -> [*]
word __f_shl
    dup 5 shr swap 31 band 0 0
    let q b carry i in
        b if
            while i __f_n@ < do
                i __f_limb@ b shl carry bor
                &carry over 32 shr !
                i swap 4294967295 band __f_limb!
                1 i+!
            end
            carry if __f_n@ carry __f_limb! __f_n@ 1 + __f_n! end
        end
        q if
            # whole pieces up by q, zeros under them
            __f_n@
            while dup 0 > do
                1 - dup q + over __f_limb@ __f_limb!
            end
            drop
            q for r@ 1 - 0 __f_limb! end
            __f_n@ q + __f_n!
        end
    end
end

# Bit i of the number.
[* | i:int] -> [* | bit:int]
word __f_bit
    dup 5 shr __f_limb@ swap 31 band shr 1 band
end

# Nonzero when a bit of the number under bit i is set.
[* | i:int] -> [* | bool]
word __f_below
    dup 5 shr swap 31 band
    let j b in
        j __f_limb@ 1 b shl 1 - band
        j __f_n@ min
        for r@ 1 - __f_limb@ bor end
    end
end

# Shifts the number right by k bits (the bits shifted out are lost).
[* | k:int] -> [*]
word __f_shr
    dup 5 shr swap 31 band 0 0
    let q b i m in
        q __f_n@ >= if 0 __f_n! ret end
        __f_n@ q - m!
        while i m < do
            i
            i q + __f_limb@ b shr
            i q + 1 + __f_limb@ 32 b - shl bor 4294967295 band
            __f_limb!
            1 i+!
        end
        m __f_n!
    end
end

# Adds 1 to the number.
[*] -> [*]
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

# Divides the number by 2^k (k > 0), rounding to the nearest and a tie to
# the even neighbour; sticky is nonzero when the number stands for a value
# a little above it (bits already cut off below).
[*, k:int | sticky:any] -> [*]
word __f_shr_round
    let k sticky in
        # the bit under the cut, and whether anything below that one is set
        k 1 - __f_bit
        k 1 - __f_below sticky or
        k __f_shr
        swap if
            0 __f_limb@ 1 band or if __f_inc end
        else
            drop
        end
    end
end

# Drops the zero pieces at the top of the number.
[*] -> [*]
word __f_trim
    begin
        __f_n@ dup 0 == if drop ret end
        1 - dup __f_limb@ if drop ret end
        __f_n!
    again
end

# Divides the number by k (1 to 2^32 - 1), leaving the remainder.
[* | k:any] -> [* | rem:int]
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

# Divides the number by 10^t (t >= 0), rounding down: nonzero when the
# remainder was.
[* | t:int] -> [* | sticky:int]
word __f_div10
    0 swap
    while dup 9 >= do 1000000000 __f_divk rot bor swap 9 - end
    1 swap for 10 * end
    dup 1 > if __f_divk bor else drop end
end

# Divides the number by 10^t (t > 0), rounding to the nearest and a tie to
# the even neighbour.
[* | t:int] -> [*]
word __f_div10_round
    1 - __f_div10 10 __f_divk
    let sticky d in
        d 5 > d 5 == sticky 0 __f_limb@ 1 band or and or if __f_inc end
    end
end

# Sets the number to the mantissa of |x| (finite): |x| is the number times
# 2^e.
[* | x:int] -> [* | e:int]
word __f_load
    dup 52 shr 2047 band swap 4503599627370495 band
    let be m in
        be if m 4503599627370496 bor be 1075 - else m -1074 end
        swap dup 4294967295 band 0 swap __f_limb!
        32 shr 1 swap __f_limb!
        2 __f_n!
    end
end

# Sets the number to |x| * 10^s rounded to an integer (to the nearest, a tie
# to the even one).
[*, x:float | s:int] -> [*]
word __f_scaled
    swap as int __f_load
    let s e in
        s 0 >= if
            s __f_mul10
            e 0 >= if e __f_shl else e neg 0 __f_shr_round end
        else
            e 0 >= if
                e __f_shl s neg __f_div10_round
            else
                s neg __f_div10 e neg swap __f_shr_round
            end
        end
    end
end

# 5^n for an n from 0 to 27 (the powers one cell holds).
[* | n:int:rcx] -> [* | p:int:rax]
:asm __f_pow5 {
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

# |x| * 10^s for an s from -27 to 27 (pow5 is 5^|s|), exactly: d is it
# rounded down, rest what is cut off: 0 nothing, 1 below a half, 2 a half,
# 3 more; -1 when d would not be below 2^63.
[*, x:any:rax, s:int:r8 | pow5:int:r9] -> [*, d:int:rax | rest:int:r10]
:asm __f_dec {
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

# The highest 128 bits of 10^(28n - 336) * 5^r (n from 0 to 24, five: that 5^r, r
# up to 27): less than 3 below it in the last place, and exact for a product from
# 10^0 to 10^55.
[*, n:int:rcx | five:int:r8] -> [*, high:int:rax | low:int:rdx]
:asm __f_pow10_high {
    shl ecx, 4
    lea r10, [rel .powers]
    add r10, rcx
    bsr rcx, r8
    xor ecx, 63
    shl r8, cl
    mov rax, [r10 + 8]
    mul r8
    mov r9, rax
    mov r11, rdx
    mov rax, [r10]
    mul r8
    add rax, r11
    adc rdx, 0
    js .done
    add r9, r9                     ; its highest bit to the top
    adc rax, rax
    adc rdx, rdx
.done:
    xchg rax, rdx
    jmp .end
.powers:
    dq 0xe3e27a444d8d98b7, 0xfd1b1b2308169b25, 0xe61acf033d1a45df, 0x6fb92487298e33bd
    dq 0xe858ad248f5c22c9, 0xd1b3400f8f9cff68, 0xea9c227723ee8bcb, 0x465e15a979c1cadc
    dq 0xece53cec4a314ebd, 0xa4f8bf5635246428, 0xef340a98172aace4, 0x86fb897116c87c34
    dq 0xf18899b1bc3f8ca1, 0xdc44e6c3cb279ac1, 0xf3e2f893dec3f126, 0x5a89dba3c3efccfa
    dq 0xf64335bcf065d37d, 0x4d4617b5ff4a16d5, 0xf8a95fcf88747d94, 0x75a44c6397ce912a
    dq 0xfb158592be068d2e, 0xeed6e2f0f0d56712, 0xfd87b5f28300ca0d, 0x8bca9d6e188853fc
    dq 0x8000000000000000, 0x0000000000000000, 0x813f3978f8940984, 0x4000000000000000
    dq 0x82818f1281ed449f, 0xbff8f10e7a8921a4, 0x83c7088e1aab65db, 0x792667c6da79e0fa
    dq 0x850fadc09923329e, 0x03e2cf6bc604ddb0, 0x865b86925b9bc5c2, 0x0b8a2392ba45a9b2
    dq 0x87aa9aff79042286, 0x90fb44d2f05d0842, 0x88fcf317f22241e2, 0x441fece3bdf81f03
    dq 0x8a5296ffe33cc92f, 0x82bd6b70d99aaa6f, 0x8bab8eefb6409c1a, 0x1ad089b6c2f7548e
    dq 0x8d07e33455637eb2, 0xdb0b487b6423e1e8, 0x8e679c2f5e44ff8f, 0x570f09eaa7ea7648
    dq 0x8fcac257558ee4e6, 0x213a4f0aa5e8a7b1
.end:
}
;

# 10^s as __f_pow10_high gives it, for an s from -336 to 363.
[* | s:int] -> [*, high:int | low:int]
word __f_pow10 336 + dup 28 u/ swap 28 u% __f_pow5 __f_pow10_high end

# |x| * 10^s rounded to an integer (to the nearest), for an s past those of __f_dec:
# high and low are __f_pow10's.  Below 0 when the integer is 2^63 or more, or when
# what is cut off is too near to a half to tell.
[*, x:any:rax, s:int:r8, high:int:r9 | low:int:r10] -> [* | d:int:rdx]
:asm __f_near_high {
    ; |x| = r11 * 2^(rcx - 1086), the highest bit of r11 set
    mov rcx, rax
    shr rcx, 52
    mov r11, 4503599627370495
    and r11, rax
    xor edx, edx
    and ecx, 2047
    jz .small
    bts r11, 52
    shl r11, 11
    jmp .product
.small:
    test r11, r11
    jz .done
    bsr rcx, r11
    xor ecx, 63
    shl r11, cl
    neg rcx
    add rcx, 12
.product:
    imul r8, r8, 1741647           ; (the exponent of 2 of 10^s)
    sar r8, 19
    add rcx, r8
    mov rax, r11
    mul r10
    mov r10, rdx
    mov rax, r11
    mul r9
    add rax, r10
    adc rdx, 0
    ; the product is rdx * 2^(rcx - 1085), rax below it, which is less than 4 too low
    sub rcx, 1084
    neg rcx
    js .unknown                    ; (rcx: the place of the bit under the cut)
    cmp rcx, 63
    ja .none
    dec rax
    cmp rax, -4
    jae .unknown
    shr rdx, cl
    shr rdx, 1
    adc rdx, 0
    jmp .done
.none:
    xor edx, edx
    jmp .done
.unknown:
    mov rdx, -1
.done:
}
;

# |x| * 10^s rounded to an integer (to the nearest, a tie to the even
# one), or below 0 when the integer is 2^63 or more (or for what only the whole number can
# tell).
[*, x:any | s:int] -> [* | d:int]
word __f_near
    dup 27 + 54 u> if
        dup 336 + 699 u> if 2drop -1 ret end
        dup __f_pow10 __f_near_high ret
    end
    dup abs __f_pow5 __f_dec
    dup 2 < if 0 < if drop -1 end ret end
    2 == if dup 1 band + else 1 + end
end

# Puts d as the text, with a point before the last frac digits of it (none
# for 0), and at least one digit before the point.
[*, state:ptr:rdi, d:int:rax | frac:int:rcx] -> [*]
:asm __f_digits {
    ; rsi the place, from the last digit on toward the front, rax what is left of d; two
    ; digits a turn: d / 100 is the high half of (d >> 2) * r9 >> 2
    mov rsi, [rdi]
    mov r8, rsi
    mov r9, 0x28F5C28F5C28F5C3
.pair:
    cmp rax, 100
    jb .last
    mov r10, rax
    shr rax, 2
    mul r9
    shr rdx, 2
    imul rax, rdx, 100
    sub r10, rax
    imul eax, r10d, 103
    shr eax, 10                    ; the first of the two
    lea r11d, [rax + rax*4]
    add r11d, r11d
    sub r10d, r11d
    shl r10d, 8
    lea eax, [r10 + rax + 0x3030]
    sub rsi, 2
    mov [rsi], ax
    mov rax, rdx
    jmp .pair
.last:
    cmp eax, 10
    jb .one
    imul edx, eax, 103
    shr edx, 10
    lea r11d, [rdx + rdx*4]
    add r11d, r11d
    sub eax, r11d
    add eax, 48
    dec rsi
    mov [rsi], al
    mov eax, edx
.one:
    add eax, 48
    dec rsi
    mov [rsi], al
    sub r8, rsi                    ; the digits put
    test rcx, rcx
    jz .whole
.zeros:
    cmp r8, rcx
    jg .point
    dec rsi
    mov byte [rsi], '0'
    inc r8
    jmp .zeros
.point:
    ; the digits before the point one place on
    mov rdx, r8
    sub rdx, rcx
    dec rsi
    xor r10d, r10d
.move:
    mov al, [rsi + r10 + 1]
    mov [rsi + r10], al
    inc r10
    cmp r10, rdx
    jl .move
    mov byte [rsi + r10], '.'
.whole:
    mov [rdi], rsi
    mov [rdi + 16], r8
}
;

# Puts |x| * 10^s, s from 1 to 18, rounded to an integer, as the text, with a point before
# its last s digits, by x's whole part and the rest: 1, or 0 when x is 2^63 or more.
[*, x:float | s:int] -> [* | done:bool]
word __f_put_parts
    1 let x s above in
        x fabs x!
        x float>int let whole in
            whole 0 < if 0 ret end
            s for above 10 * above! end
            x whole int>float f- s __f_near let d in
                d above == if 0 d! 1 whole+! end
                # (a 1 before d for its zeros, which the point then takes the place of)
                __f_state dup d above + 0 __f_digits
                dup @ '.' u8!
                whole 0 __f_digits
                __f_state 16 + s +!
            end
        end
        1
    end
end

# Puts |x| * 10^s, rounded to an integer, as the text, with a point before
# the last frac digits.
[*, x:float, s:int | frac:int] -> [*]
word __f_put_scaled
    let x s frac in
        x s __f_near let d in
            d 0 < if
                s frac == s 1 - 18 u< and and-if x s __f_put_parts end if ret end
                x s __f_scaled
                frac __f_render
            else
                __f_state d frac __f_digits
            end
        end
    end
end

# Puts a byte before the text.
[* | byte:int] -> [*]
word __f_put
    __f_state @ 1 - dup __f_state swap ! swap u8!
end

# Puts a byte after the text.
[* | byte:int] -> [*]
word __f_append
    __f_state 32 + @ swap u8! __f_state 32 + 1 +!
end

# An empty text.
[*] -> [*]
word __f_begin
    __f_text 376 + dup __f_state swap ! __f_state 32 + swap !
end

# Puts the number's digits as the text, with a point before the last frac
# of them (none for 0), and at least one digit before the point.
[* | frac:int] -> [*]
word __f_render
    __f_state @ dup let frac last_ p in
        begin
            __f_trim
            __f_n@ 0 == if break end
            -9 p+!
            p 1000000000 __f_divk 10 9 uint>buf drop
        again
        while last_ p - frac <= do -1 p+! p '0' u8! end
        # the leading zeros, down to one before the point
        while last_ p - 1 - frac > and-if p u8@ '0' == end do 1 p+! end
        __f_state 16 + last_ p - !
        frac if
            p 1 - p last_ p - frac - memmove
            -1 p+!
            last_ frac - 1 - '.' u8!
        end
        __f_state p !
    end
end

# For an infinity or a NaN, puts "inf" or "nan" as the text: 1; else 0.
[* | any] -> [* | bool]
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

# The text, with a '-' before it when x's sign bit is set.
[* | float] -> [*, addr:ptr | len:int]
word __f_text_of
    0 < if 45 __f_put end
    __f_state @ __f_state 32 + @ over -
end

# f>str_f's text, prec from 0 to 40 (to 43 for one of f>str_g's, below 1).
[*, xf:float | prec:int] -> [*, addr:ptr | len:int]
word __f_fixed
    let x p in
        __f_begin
        x __f_special not if x p p __f_put_scaled end
        x __f_text_of
    end
end

# The double as C's printf("%.*f") writes it: prec digits after the point
# (0 to 40; none and no point for 0), rounded to the nearest from the exact
# binary value (a tie to even), every digit of a large number, and inf or
# nan (a - before any of them when the sign bit is set).  The text is in a
# static buffer that the next of these words overwrites.
[*, xf:float | prec:int] -> [*, tmp addr:ptr | len:int]
word f>str_f 0 max 40 min __f_fixed end

# f>str_f with 6 digits after the point, as C's printf("%f").
[* | xf:float] -> [*, tmp addr:ptr | len:int]
word f>str 6 f>str_f end

# About log10(|x|) for a finite nonzero x, rounded down: the exponent of
# its leading decimal digit, or one more or less.
[* | x:float] -> [* | e:int]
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

# Puts the exponent after the text: e, a sign and at least two digits.
[* | e:int] -> [*]
word __f_append_exp
    101 __f_append
    dup 0 < if 45 else 43 end __f_append
    abs
    dup 100 >= if dup 100 / 48 + __f_append 100 % end
    dup 10 / 48 + __f_append 10 % 48 + __f_append
end

# The double as C's printf("%.*e") writes it: one digit, then prec (0 to
# 40) after the point, then e and the exponent (a sign and at least two
# digits), rounded to the nearest (a tie to even); inf or nan as f>str_f.
[*, xf:float | prec:int] -> [*, tmp addr:ptr | len:int]
word f>str_e
    0 max 40 min
    let x p in
        __f_begin
        x __f_special not if
            x 0 f== if 0 else x __f_log10_est end
            let e in
                begin
                    __f_begin
                    x p e - p __f_put_scaled
                    __f_state 16 + @ p 1 + > if
                        1 e+! continue
                    end
                    __f_state @ u8@ 48 == x 0 f!= and if
                        -1 e+! continue
                    end
                    break
                again
                __f_state 40 + e !
                e __f_append_exp
            end
        end
        x __f_text_of
    end
end

# Drops the zeros at the end of the text's first upto bytes after its
# point, and the point when nothing is left after it, moving the rest of
# the text down.
[*, addr:ptr, len:int | upto:int] -> [*, addr:ptr | len:int]
word __f_strip
    let a n k in
        a k 46 index_of_byte 0 < if a n ret end
        k
        while dup 1 - a + u8@ 48 == do 1 - end
        dup 1 - a + u8@ 46 == if 1 - end
        let j in
            a j + a k + n k - memmove
            a n k j - -
        end
    end
end

# The double as C's printf("%.*g") writes it: prec significant digits (1
# when 0; up to 40), in f>str_f's form when the exponent is at least -4
# and below prec, else in f>str_e's, without the zeros at the end of the
# fraction (nor a point with nothing after it).
[*, xf:float | prec:any] -> [*, tmp addr:ptr | len:int]
word f>str_g
    dup 0 == if drop 1 end 40 min
    let x p in
        x fnan? x finf? or if x 0 f>str_f ret end
        x p 1 - f>str_e
        __f_state 40 + @
        let e in
            e -4 >= e p < and if
                2drop x p 1 - e - __f_fixed dup
            else
                2dup 101 last_index_of_byte
            end
            __f_strip
        end
    end
end

# The number with the fewest digits between the two halfway marks around c4 / 4 * 2^q, and
# of these the nearest to it: d * 10^(k + up).  c4 is a double's mantissa times 4, closer
# 1 for a power of 2 (whose lower neighbour is half as far), k the exponent of ten
# of the distance between the marks, shift what brings c4 times 10^-k (high and low,
# __f_pow10's) to quarters of 10^k, five 0 for an exact 10^-k, 5^k for a k from 1
# to 23, else 2^62.  d is -1 when 10^-k is not known well enough to tell.
[*, c4:int:rdi, closer:bool:rsi, shift:int:rcx, high:int:r9, low:int:r10 | five:int:r11] -> [*, d:int:rax | up:int:rcx]
:asm __f_between {
    push rbx
    push rbp
    push r14
    push r15
    lea rsi, [rdi + rsi - 2]
.quarters:
    ; rsi (the lower mark, the number, then the upper mark) times the power, rounded
    ; down, its last bit set when something is cut off
    mov rax, rsi
    shl rax, cl
    mul r10
    mov r8, rax
    mov rbx, rdx
    mov rax, rsi
    shl rax, cl
    mul r9
    add rax, rbx
    adc rdx, 0
    test r11, r11
    jnz .inexact
    or rax, r8
    jz .have
    or rdx, 1
    jmp .have
.inexact:
    ; (less than 2 too low in rax)
    cmp rax, -2
    jae .close
    or rdx, 1
.have:
    mov r14, r15
    mov r15, rbp
    mov rbp, rdx
    lea rax, [rdi + 2]
    cmp rsi, rdi
    mov rsi, rdi
    cmove rsi, rax
    jbe .quarters
    ; r14 the lower mark, r15 the number, r9 the upper mark
    mov r9, rbp
    ; the marks themselves read back as the number when its mantissa is even
    shr edi, 2
    and edi, 1
    add r14, rdi
    sub r9, rdi
    ; r8 the number / 40, 10^(k + 1): that or the next one may do
    mov rax, r15
    shr rax, 3
    mov rdx, 0xcccccccccccccccd
    mul rdx
    mov r8, rdx
    shr r8, 2
    mov ecx, 1
    lea rax, [r8 + r8*4]
    shl rax, 3
    cmp r14, rax
    jbe .strip
    inc r8
    add rax, 40
    cmp rax, r9
    jbe .strip
    ; else the nearer of its two neighbours at 10^k that is between the marks
    xor ecx, ecx
    mov r8, r15
    shr r8, 2
    lea rax, [r8*4]
    cmp r14, rax
    ja .above
    add rax, 4
    cmp rax, r9
    ja .strip
    sub rax, 2
    cmp r15, rax
    jb .strip
    ja .above
    test r8b, 1
    jz .strip
.above:
    inc r8
.strip:
    ; without the zeros at its end
    mov r10, 0xcccccccccccccccd
    mov r11, 0x1999999999999999
.zero:
    mov rax, r8
    imul rax, r10
    ror rax, 1
    cmp rax, r11
    ja .found
    mov r8, rax
    inc ecx
    jmp .zero
.found:
    mov rax, r8
    jmp .end
.close:
    mov rbx, rdx
    mov rax, rsi
    xor edx, edx
    div r11
    test rdx, rdx
    lea rdx, [rbx + 1]             ; (the next integer itself)
    jz .have
    mov rax, -1
    xor ecx, ecx
.end:
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# The fewest digits with which |x| reads back, as an integer, and the power of ten it is
# to be multiplied by; d is below 0 when that is not known.
[* | x:float] -> [*, d:int | k:int]
word __f_shortest
    as int dup 52 shr 2047 band swap 4503599627370495 band let be m in
        be m bor 0 == if 0 0 ret end
        m 0 == be 1 > and let closer in
            be if m 4503599627370496 bor m! else 1 be! end
            # (k is log10 of 2^q, or of 3/4 of it, rounded down)
            be 1075 - 1262611 * closer 524031 * - 22 sar let k in
                m 4 * closer
                be 1074 - 0 k - 1741647 * 19 sar +
                0 k - __f_pow10
                k 55 + 55 u<= if 0 elif k 1 - 22 u<= if k __f_pow5 else 4611686018427387904 end
                __f_between k +
            end
        end
    end
end

# The text of f>str_short for a number above 0 that __f_shortest cannot tell
# (whose exponent is past the ones written without it).
[* | float] -> [*]
word __f_short_slow
    let x in
        x as int 4503599627370495 band if
            # (more digits are never worse, and 16 after the first do)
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
            # (a power of 2 has a nearer neighbour below than above: the next number up
            # may do)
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

# The shortest text that reads back as the same double, as Python's repr
# writes it: fixed, with at least one digit after the point, for a
# decimal exponent from -4 to 15 (0.0001, 0.1, 100.0), else with an
# exponent (1e-05, 1e+16); inf, -inf or nan.  The text is in the static
# buffer of f>str_f.
[* | xf:float] -> [*, tmp addr:ptr | len:int]
word f>str_short
    dup fnan? over finf? or if 6 f>str_g ret end
    dup __f_shortest
    let x d k in
        d 0 < if
            x fabs __f_short_slow
        else
            __f_begin
            d 10 _digits_len 1 - let p in
                k p + let e in
                    e -4 < e 15 > or if
                        __f_state d p __f_digits
                        e __f_append_exp
                    elif k 0 < if
                        __f_state d 0 k - __f_digits
                    else
                        k for d 10 * d! end
                        __f_state d 0 __f_digits
                        46 __f_append 48 __f_append
                    end
                end
            end
        end
        x __f_text_of
    end
end

# Prints a double as printf's %f does (see f>str).
[* | xf:float] -> [*]
word fput f>str write_buf end

# Prints a double as printf's %f does (see f>str), then a newline.
[* | xf:float] -> [*]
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

[*] -> [*]
word __float_parse_reserve
end
immediate compile-only
__float_parse_reserve

# The big integer M.
[*] -> [* | b:any:rax]
:asm __fp_m {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls4
    mov rax, [gs:8]
.tls4:
    add rax, 1440
}
;

# The big integer D.
[*] -> [* | b:any:rax]
:asm __fp_d {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls5
    mov rax, [gs:8]
.tls5:
    add rax, 2472
}
;

# The address of piece i.
[*, b:ptr | i:int] -> [* | addr:ptr]
inline word __fp_limb 1 + 8 * + end

# No zero pieces at the top.
[* | b:ptr] -> [*]
word __fp_trim
    let b in
        while b @ 0 > and-if b b @ 1 - __fp_limb @ 0 == end do
            b -1 +!
        end
    end
end

# b = v (below 2^32).
[*, b:ptr | v:any] -> [*]
word __fp_set
    let b v in
        b 1 !
        b 0 __fp_limb v !
        b __fp_trim
    end
end

# b = b * m + a (m and a below 2^31).
[*, b:ptr, m:int | a:int] -> [*]
word __fp_mul_add
    0
    let b m carry i in
        while i b @ < do
            b i __fp_limb dup @ m * carry +
            dup 32 shr carry!
            0xffffffff band !
            1 i+!
        end
        carry 0 != if
            b b @ __fp_limb carry !
            b 1 +!
        end
    end
end

# b = b * 2^k.
[*, b:ptr | k:int] -> [*]
word __fp_shl
    let b k in
        b __fp_trim
        b @ 0 == if ret end
        k 32 % 0 0
        let bits carry i in
            bits 0 > if
                while i b @ < do
                    b i __fp_limb dup @ bits shl carry bor
                    dup 32 shr carry!
                    0xffffffff band !
                    1 i+!
                end
                carry 0 != if
                    b b @ __fp_limb carry !
                    b 1 +!
                end
            end
        end
        k 32 /
        let w in
            w 0 > if
                b @
                let i in
                    while i 0 > do
                        -1 i+!
                        b i w + __fp_limb b i __fp_limb @ !
                    end
                end
                w for b r@ 1 - __fp_limb 0 ! end
                b w +!
            end
        end
    end
end

# The length of b in bits.
[* | b:ptr] -> [* | n:int]
word __fp_bits
    dup __fp_trim
    let b in
        b @ 0 == if 0 ret end
        b @ 1 - 32 *
        b b @ 1 - __fp_limb @
        while dup 0 > do 1 shr swap 1 + swap end
        drop
    end
end

# -1, 0 or 1: a compared with b.
[*, a:ptr | b:ptr] -> [* | order:int]
word __fp_cmp
    over __fp_trim dup __fp_trim
    let a b in
        a @ b @ < if -1 ret end
        a @ b @ > if 1 ret end
        a @
        let i in
            while i 0 > do
                -1 i+!
                a i __fp_limb @ b i __fp_limb @
                2dup < if 2drop -1 ret end
                > if 1 ret end
            end
        end
        0
    end
end

# a = a - b (b not above a).
[*, a:ptr | b:ptr] -> [*]
word __fp_sub
    0 0
    let a b borrow i in
        while i a @ < do
            a i __fp_limb @
            i b @ < if b i __fp_limb @ else 0 end -
            borrow -
            dup 0 < if
                1 32 shl + 1 borrow!
            else
                0 borrow!
            end
            a i __fp_limb swap !
            1 i+!
        end
        a __fp_trim
    end
end

# The double nearest to M * 10^exp10, where M has digits significant
# digits, with the sign.
[*, negative:any, digits:int | exp10:int] -> [* | bits:int]
word __fp_double
    0x7ff0000000000000
    let minus nsig x inf in
        __fp_m __fp_bits 0 == if
            0
        elif nsig x + 310 > if
            inf
        elif nsig x + -324 < if
            0
        else
            __fp_d 1 __fp_set
            x 0 > if x for __fp_m 10 0 __fp_mul_add end end
            x 0 < if x neg for __fp_d 10 0 __fp_mul_add end end
            54 __fp_m __fp_bits __fp_d __fp_bits - -
            0 0
            let k q sticky in
                k 0 > if __fp_m k __fp_shl else __fp_d k neg __fp_shl end
                __fp_d 54 __fp_shl
                55 for
                    q 2 * q!
                    __fp_m __fp_d __fp_cmp 0 >= if
                        __fp_m __fp_d __fp_sub
                        1 q+!
                    end
                    __fp_m 1 __fp_shl
                end
                __fp_m __fp_bits 0 != sticky!
                q 1 54 shl >= if
                    sticky q 1 band or sticky!
                    q 1 shr q!
                    -1 k+!
                end
                # below the normal range: fewer bits
                k 1075 - 0 max
                let sh in
                    sh 60 > if
                        sticky q 0 != or sticky!
                        0 q!
                    else
                        sh for
                            sticky q 1 band or sticky!
                            q 1 shr q!
                        end
                    end
                    k sh - k!
                end
                q 1 shr 1076 k -
                let m be in
                    q 1 band sticky m 1 band or and if 1 m+! end
                    be 2047 >= if
                        inf
                    else
                        be 1 - 52 shl m + inf min
                    end
                end
            end
        end
        minus if 1 63 shl bor end
    end
end

# 1 when the string is the word, ignoring the case of ASCII letters.
[*, addr:ptr, len:int, word_addr:ptr | word_len:int] -> [* | bool]
word __fp_word?
    let a n w wn in
        n wn != if 0 ret end
        n for
            a r@ 1 - + u8@ 32 bor w r@ 1 - + u8@ != if 0 ret end
        end
        1
    end
end

# The big integer M = n (from 0, below 10^18).
[* | n:int] -> [*]
word __fp_load
    __fp_m over 1000000000 / __fp_set
    __fp_m 1000000000 rot 1000000000 % __fp_mul_add
end

# The double nearest to w * 10^e (a tie to the even one) for a w that is
# not 0 and an e from -27 to 27 (pow5 is 5^|e|): exactly, as w * 5^e fits
# two cells, and a quotient by 5^-e has 63 bits and its remainder.
[*, w:int:rax, e:int:r8 | pow5:int:r9] -> [* | bits:int:rax]
:asm __fp_scaled {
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

# The double nearest to w * 10^e for a w that is not 0 and an e past those of
# __fp_scaled: high and low are __f_pow10's.  -1 when what is cut off is too near to a
# half to tell, or for a number far below the normal range.
[*, w:int:rax, e:int:r8, high:int:r9 | low:int:r10] -> [* | bits:int:rdx]
:asm __fp_scaled_high {
    bsr rcx, rax
    xor ecx, 63
    shl rax, cl
    mov r11, rax
    imul r8, r8, 1741647           ; (the exponent of 2 of 10^e)
    sar r8, 19
    sub r8, rcx
    mul r10
    mov r10, rdx
    mov rax, r11
    mul r9
    add rax, r10
    adc rdx, 0
    js .top
    add rax, rax
    adc rdx, rdx
    dec r8
.top:
    ; the number is rdx * 2^(r8 + 1), rax below it, which is less than 8 too low
    dec rax
    cmp rax, -8
    jae .unknown
    mov ecx, 11                    ; 53 bits kept, fewer below the normal range
    add r8, 1086                   ; the exponent's field, less one
    jns .normal
    sub rcx, r8
    xor r8d, r8d
    cmp rcx, 63
    ja .unknown
.normal:
    shr rdx, cl
    adc rdx, 0                     ; (2^53: the next exponent, below)
    cmp r8, 2046
    jae .infinite
    shl r8, 52
    add rdx, r8
    jmp .done
.infinite:
    mov rdx, 0x7ff0000000000000
    jmp .done
.unknown:
    mov rdx, -1
.done:
}
;

# The double nearest to w * 10^e, or -1 when these words cannot tell.
[*, w:int | e:int] -> [* | bits:int]
word __fp_near
    over 0 == if 2drop 0 ret end
    dup abs 22 <= and-if over 53 shr 0 == end if
        # w and 5^|e| are doubles, so one division or product rounds right;
        # 2^e is added to the exponent
        dup 4503599627370496 * -rot
        dup abs __f_pow5 int>float
        swap 0 < if swap int>float swap f/ else swap int>float f* end
        as int + ret
    end
    dup 27 + 54 u> if
        dup 336 + 699 u> if 2drop -1 ret end
        dup __f_pow10 __fp_scaled_high ret
    end
    dup abs __f_pow5 __fp_scaled
end

# Reads a decimal number: its first 19 digits (zeros before them aside) as an integer,
# the power of ten, and 1 for a '-', 2 more when it has more digits than these; flags
# is -1 for any other text, or an exponent of 100000 or more.
[*, p:ptr:rsi | n:int:rcx] -> [*, w:int:rax, e:int:r8 | flags:int:r9]
:asm __fp_scan {
    lea rdi, [rsi + rcx]
    test rcx, rcx
    jle .bad
    xor eax, eax
    xor r8d, r8d
    xor r9d, r9d
    movzx edx, byte [rsi]
    cmp edx, '+'
    je .signed
    cmp edx, '-'
    jne .unsigned
    inc r9d
.signed:
    inc rsi
.unsigned:
    mov r10, rsi
.whole:
    cmp rsi, rdi
    jae .whole_end
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jae .whole_end
    lea rax, [rax + rax*4]
    lea rax, [rdx + rax*2]
    inc rsi
    jmp .whole
.whole_end:
    mov rcx, rsi
    sub rcx, r10                   ; the digits
    cmp rsi, rdi
    jae .digits
    cmp edx, '.' - 48
    jne .digits
    inc rsi
    mov r8, rsi
.part:
    cmp rsi, rdi
    jae .part_end
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jae .part_end
    lea rax, [rax + rax*4]
    lea rax, [rdx + rax*2]
    inc rsi
    jmp .part
.part_end:
    sub r8, rsi                    ; (less the digits after the point)
    sub rcx, r8
.digits:
    test rcx, rcx
    jz .bad
    cmp rcx, 19
    ja .many
.exponent:
    cmp rsi, rdi
    jae .done
    movzx edx, byte [rsi]
    or edx, 32
    cmp edx, 'e'
    jne .bad
    inc rsi
    cmp rsi, rdi
    jae .bad
    xor r11d, r11d
    movzx ecx, byte [rsi]
    cmp ecx, '-'
    je .exponent_signed
    cmp ecx, '+'
    jne .power
.exponent_signed:
    inc rsi
    cmp rsi, rdi
    jae .bad
.power:
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jae .bad
    lea r11, [r11 + r11*4]
    lea r11, [rdx + r11*2]
    cmp r11, 100000
    jae .bad
    inc rsi
    cmp rsi, rdi
    jb .power
    cmp ecx, '-'
    jne .add
    neg r11
.add:
    add r8, r11
    jmp .done
.many:
    ; the zeros before the first digit do not count
    movzx edx, byte [r10]
    cmp edx, '.'
    je .next
    cmp edx, '0'
    jne .first
    dec rcx
    jz .exponent
.next:
    inc r10
    jmp .many
.first:
    sub rcx, 19
    jbe .exponent
    ; the first 19 once more
    add r8, rcx
    or r9d, 2
    xor eax, eax
    mov ecx, 19
.again:
    movzx edx, byte [r10]
    inc r10
    sub edx, 48
    js .again                      ; (the point)
    lea rax, [rax + rax*4]
    lea rax, [rdx + rax*2]
    dec ecx
    jnz .again
    jmp .exponent
.bad:
    xor eax, eax
    xor r8d, r8d
    mov r9, -1
.done:
}
;

# The double nearest to the decimal number in the string (strtod's form:
# an optional sign, digits with an optional point, an optional exponent
# e or E with an optional sign; or inf, infinity or nan, in either case),
# rounded correctly, half to even; ok is 1.  Anything else, a space
# included, leaves 0 0.  Past 800 significant digits the rest only round.
[*, addr:ptr | len:int] -> [*, xf:float | ok:bool]
word str>float
    # most: from the first 19 digits
    2dup __fp_scan let w e flags in
        flags 0 >= if
            w e __fp_near let bits in
                # (with more digits it is above w and below w + 1)
                flags 2 band if w 1 + e __fp_near bits != if -1 bits! end end
                bits 0 >= if nip drop bits flags 1 band 63 shl bor as float 1 ret end
            end
        end
    end
    0 0
    let p n i minus in
        n 0 == if 0.0 0 ret end
        p u8@ is? [45 | 43] if
            p u8@ 45 == minus! 1 i!
        end
        p i + n i -
        let s sn in
            s sn "inf" __fp_word? s sn "infinity" __fp_word? or if
                minus if 0xfff0000000000000 as float else F_INF end 1 ret
            end
            s sn "nan" __fp_word? if minus if 0xfff8000000000000 as float else F_NAN end 1 ret end
        end
        # (up to 18 digits are kept in small, more in the big integer M)
        0 0 0 0 0 0 0 0 0 0
        let point inexp eneg ev edig ndig nsig scale trunc small in
            while i n < do
                p i + u8@
                let c in
                    c is? [48..57] if
                        c 48 -
                        let d in
                            inexp if
                                ev 100000 < if ev 10 * d + ev! end
                                1 edig+!
                            else
                                1 ndig+!
                                nsig 800 < if
                                    nsig 0 > d 0 != or if 1 nsig+! end
                                    nsig 18 <= if
                                        small 10 * d + small!
                                    else
                                        nsig 19 == if small __fp_load end
                                        __fp_m 10 d __fp_mul_add
                                    end
                                    point if -1 scale+! end
                                else
                                    point not if 1 scale+! end
                                    d 0 != if 1 trunc! end
                                end
                            end
                        end
                    elif c 46 == point not and inexp not and if
                        1 point!
                    elif c 32 bor 101 == inexp not and ndig 0 > and if
                        1 inexp!
                        i 1 + n < if
                            p i + 1 + u8@
                            dup is? [45 | 43] if
                                &eneg swap 45 == ! 1 i+!
                            else
                                drop
                            end
                        end
                    else
                        0.0 0 ret
                    end
                end
                1 i+!
            end
            ndig 0 == inexp edig 0 == and or if 0.0 0 ret end
            trunc if
                __fp_m 10 1 __fp_mul_add
                -1 scale+!
                1 nsig+!
            end
            scale eneg if ev neg else ev end +
            nsig 18 <= if
                small __fp_load
            end
            minus nsig rot __fp_double as float
            1
        end
    end
end
