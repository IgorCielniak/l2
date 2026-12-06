# L2 Floating Point Library (Double Precision)

import stdlib.sl

# Arithmetic

#f+ [*, x1 | x2] -> [* | x3]
# x1 + x2 for doubles.
:asm f+ {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    addsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f- [*, x1 | x2] -> [* | x3]
# x1 - x2 for doubles.
:asm f- {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    subsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f* [*, x1 | x2] -> [* | x3]
# x1 * x2 for doubles.
:asm f* {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    mulsd xmm1, xmm0
    movq [r12], xmm1
} ;

#f/ [*, x1 | x2] -> [* | x3]
# x1 / x2 for doubles.
:asm f/ {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    divsd xmm1, xmm0
    movq [r12], xmm1
} ;

#fneg [* | x] -> [* | -x]
# -x for a double (its sign bit flipped).
:asm fneg {
    movq xmm0, [r12]
    mov rax, 0x8000000000000000
    movq xmm1, rax
    xorpd xmm0, xmm1
    movq [r12], xmm0
} ;

# Comparison

#f== [*, x1 | x2] -> [* | flag]
# 1 if the double x1 == x2, else 0 (0 for a NaN).
:asm f== {
    movq xmm0, [r12]
    add r12, 8
    movq xmm1, [r12]
    ucomisd xmm0, xmm1
    mov rax, 0
    mov rcx, 0
    setz al
    setnp cl               ; unordered (a NaN) sets ZF and PF
    and rax, rcx
    mov [r12], rax
} ;

#f< [*, x1 | x2] -> [* | flag]
# 1 if the double x1 < x2, else 0 (0 for a NaN).
:asm f< {
    movq xmm0, [r12]      ; a
    add r12, 8
    movq xmm1, [r12]      ; b
    ucomisd xmm0, xmm1
    mov rax, 0
    seta al               ; Above (a > b) -> b < a
    mov [r12], rax
} ;

#f> [*, x1 | x2] -> [* | flag]
# 1 if the double x1 > x2, else 0 (0 for a NaN).
:asm f> {
    movq xmm0, [r12]      ; a
    add r12, 8
    movq xmm1, [r12]      ; b
    ucomisd xmm1, xmm0
    mov rax, 0
    seta al               ; b > a
    mov [r12], rax
} ;

# Conversion

#int>float [* | x] -> [* | xf]
# The integer x as a double (rounded when it needs more than 53 bits).
:asm int>float {
    cvtsi2sd xmm0, qword [r12]
    movq [r12], xmm0
} ;

#float>int [* | xf] -> [* | x]
# The double truncated toward zero to an integer.
:asm float>int {
    cvttsd2si rax, [r12]
    mov [r12], rax
} ;

# Output

# Scratch space for f>str, in .bss: the text, built from its end backwards
# (336 bytes: the longest is a sign, 309 digits, the point, 6 decimals and
# fputln's newline); the number being converted, in 32-bit pieces one to a
# cell, the lowest first (40 cells: the largest double times 10^6 takes
# 1044 bits); and three cells of state: the address the text starts at, the
# number of pieces and the number of digits put so far.
#__float_reserve [*] -> [*]
word __float_reserve
    "float_text_buf: resb 336" ct-output-append-bss
    "float_limbs: resb 320" ct-output-append-bss
    "float_state: resb 24" ct-output-append-bss
end
immediate compile-only
__float_reserve

#__f_text [*] -> [* | addr]
# The text buffer; the text ends 328 bytes in.
:asm __f_text {
    lea rax, [rel float_text_buf]
    sub r12, 8
    mov [r12], rax
}
;

#__f_limbs [*] -> [* | addr]
# The pieces of the number being converted.
:asm __f_limbs {
    lea rax, [rel float_limbs]
    sub r12, 8
    mov [r12], rax
}
;

#__f_state [*] -> [* | addr]
# The start of the text, the number of pieces and the digit count.
:asm __f_state {
    lea rax, [rel float_state]
    sub r12, 8
    mov [r12], rax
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

#__f_shr_round [* | k] -> [*]
# Divides the number by 2^k (k > 0), rounding to the nearest and a tie to
# the even neighbour, as printf does.
word __f_shr_round
    with k in
        # the bit under the cut, and whether any bit below that one is set
        k @ 1 - __f_bit
        k @ 1 - __f_below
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

#__f_div1e9 [*] -> [* | rem]
# Divides the number by 10^9, leaving the remainder.
word __f_div1e9
    0 __f_n@
    while dup 0 > do
        1 - swap 32 shl over __f_limb@ bor
        1000000000 u/mod
        2 pick swap __f_limb!
        swap
    end
    drop
end

#__f_put [* | byte] -> [*]
# Puts a byte before the text.
word __f_put
    __f_state @ 1 - dup __f_state swap ! swap c!
end

#__f_digit [* | d] -> [*]
# Puts a digit before the text, the point first when 6 digits are there.
word __f_digit
    __f_state 16 + @ 6 == if 46 __f_put end
    48 + __f_put
    __f_state 16 + dup @ 1 + !
end

#f>str [* | xf] -> [*, addr | len]
# The double as C's printf("%f") writes it: 6 digits after the point,
# rounded to the nearest (a tie to even) from the exact binary value, every
# digit of a large number, and inf or nan (a - before any of them when the
# sign bit is set).  The text is in a static buffer that the next f>str,
# fput or fputln overwrites.
word f>str
    __f_state __f_text 328 + !
    __f_state 16 + 0 !
    with x in
        x @ 52 shr 2047 band
        x @ 4503599627370495 band
        with e m in
            e @ 2047 == if
                # "nan" or "inf", from the end (bytes, not a string
                # literal, so that compile-time code can call it too)
                m @ if
                    110 __f_put 97 __f_put 110 __f_put
                else
                    102 __f_put 110 __f_put 105 __f_put
                end
            else
                # the double is mant * 2^exp; the digits are those of
                # mant * 10^6 * 2^exp, rounded to an integer
                e @ if
                    m @ 4503599627370496 bor e @ 1075 -
                else
                    m @ -1074
                end
                swap dup 4294967295 band 0 swap __f_limb!
                32 shr 1 swap __f_limb!
                2 __f_n!
                1000000 __f_mul
                dup 0 >= if __f_shl else neg __f_shr_round end
                begin
                    __f_trim
                    __f_n@ 0 == if break end
                    __f_div1e9
                    9 for dup 10 % __f_digit 10 / end
                    drop
                again
                while __f_state 16 + @ 7 < do 0 __f_digit end
                # the leading zeros of the top piece, down to one before
                # the point
                while
                    __f_state 16 + @ 7 > __f_state @ c@ 48 == and
                do
                    __f_state dup @ 1 + !
                    __f_state 16 + dup @ 1 - !
                end
            end
        end
        x @ 0 < if 45 __f_put end
    end
    __f_state @ __f_text 328 + over -
end

#fput [* | xf] -> [*]
# Prints a double as printf's %f does (see f>str).
word fput f>str write_buf end

#fputln [* | xf] -> [*]
# Prints a double as printf's %f does (see f>str), then a newline.
word fputln f>str 2dup + 10 c! 1 + write_buf end
