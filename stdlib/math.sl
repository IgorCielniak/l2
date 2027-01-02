# math - integer math: powers, gcd / lcm, square roots, saturating and
# checked arithmetic, bit counts
#
#   2 10 ipow puti cr              # 1024
#   12 18 gcd puti cr              # 6
#   4 6 lcm puti cr                # 12
#   99 isqrt puti cr               # 9
#   INT_MAX 1 sat+ puti cr         # 9223372036854775807: clamped, no wrap
#   INT_MAX 1 checked+ puti cr puti cr    # 1 (overflow), then the wrapped sum
#   0xf0 popcount puti cr          # 4
#   1 clz puti cr  8 ctz puti cr   # 63 3
#   13 8 align_up puti cr          # 16
#   -7 2 floordiv puti cr          # -4 (rounded down, not toward 0)
#   3 5 cmp puti cr                # -1
#
# abs, min, max and clamp are in core.sl, the unsigned compares and
# divisions (u< u/ u% um* ...) too.  Words whose comment says "unsigned"
# read their cells as 0 .. 2^64-1.
#
# The bit counts use bsr / bsf (any x86-64), not lzcnt / tzcnt / popcnt.

import stdlib.sl

const INT_MAX 9223372036854775807
const INT_MIN -9223372036854775808

# -1, 0 or 1.
[* | int] -> [* | sign:int]
word signum
    dup 0 > swap 0 < -
end

# -1 when a < b, 0 when they are equal, 1 when a > b (signed).
[*, a:int | b:int] -> [* | n:int]
word cmp
    2dup < if 2drop -1 else > end
end

# x rounded up to a multiple of n, a power of two.
[*, x:int | n:int] -> [* | x:int]
word align_up
    1 - swap over + swap bnot band
end

# x rounded down to a multiple of n, a power of two.
[*, x:int | n:int] -> [* | x:int]
word align_down
    neg band
end

# a / b rounded up, for a >= 0 and b > 0.
[*, a:int | b:int] -> [* | q:int]
word div_ceil
    # (a + b - 1 may not fit)
    over 0 > if swap 1 - swap / 1 + else / end
end

# a / b rounded down (toward minus infinity), not toward 0 as `/`.
[*, a:int | b:int] -> [* | q:int]
word floordiv
    let a b in
        a b /
        # a remainder whose sign differs from b's: one less
        a b % dup 0 != swap 0 < b 0 < != and if 1 - end
    end
end

# The remainder of floordiv: 0 or with b's sign.
[*, a:int | b:int] -> [* | r:int]
word floormod
    let a b in
        a b % dup 0 != over 0 < b 0 < != and if b + end
    end
end

# base to the power exp, wrapping like *.  A negative exp gives the integer
# part of 1 / base^-exp: 0, except for the bases 1 and -1.
[*, base:int | exp:int] -> [* | power:int]
word ipow
    let b e in
        e 0 < if
            b 1 == if
                1
            else
                b -1 == if
                    e 1 band if -1 else 1 end
                else
                    0
                end
            end
        else
            1
            while e 0 > do
                e 1 band if b * end
                b dup * b!
                e 1 shr e!
            end
        end
    end
end
wrapping

# The greatest common divisor of |a| and |b| (gcd 0 0 is 0).  The result is
# unsigned: gcd of INT_MIN and 0 is 2^63.
[*, a:int:rax | b:int:rcx] -> [* | g:int:rax]
:asm gcd {
    mov rdx, rax
    neg rdx
    cmovns rax, rdx        ; |a| (INT_MIN stays 2^63)
    mov rdx, rcx
    neg rdx
    cmovns rcx, rdx        ; |b|
    test rax, rax
    jz .other
    test rcx, rcx
    jz .done
    ; the twos both have set apart; then, both odd, the less of the two and their
    ; difference without its twos, until there is none
    mov rdx, rcx
    mov r10, rax
    or r10, rcx
    bsf rcx, rax
    shr rax, cl
.loop:
    bsf rcx, rdx
    shr rdx, cl
    mov r9, rax
    sub r9, rdx
    mov r8, rdx
    sub r8, rax
    cmovb rax, rdx
    cmovb r8, r9
    mov rdx, r8
    jnz .loop
    bsf rcx, r10
    shl rax, cl
    jmp .done
.other:
    mov rax, rcx
.done:
}
;

# The least common multiple of |a| and |b| (0 when either is 0), wrapping
# when it does not fit.
[*, a:int | b:int] -> [* | l:int]
word lcm
    let a b in
        a b gcd dup 0 == if
            drop 0
        else
            a abs swap u/ b abs *
        end
    end
end
wrapping

# The integer square root of unsigned n: the largest r with r*r <= n.
[* | n:int:r8] -> [* | root:int:rsi]
:asm isqrt {
    ; the root of n as a float (of a large n: of half of it, doubled), then put right
    ; by 1 when it was rounded
    mov rax, r8
    test rax, rax
    js .large
    cvtsi2sd xmm0, rax
    jmp .root
.large:
    shr rax, 1
    mov rdx, r8
    and edx, 1
    or rax, rdx
    cvtsi2sd xmm0, rax
    addsd xmm0, xmm0
.root:
    sqrtsd xmm0, xmm0
    cvttsd2si rsi, xmm0
    mov eax, 0xffffffff
    cmp rsi, rax
    cmova rsi, rax
    mov rax, rsi
    imul rax, rax
    cmp rax, r8
    jbe .not_over
    dec rsi
    jmp .done
.not_over:
    ; (the next root's square is 2 root + 1 more)
    sub r8, rax
    lea rax, [rsi + rsi]
    cmp r8, rax
    jbe .done
    inc rsi
.done:
}
;

# ── Saturating arithmetic: results clamped to the range ────────

# a + b clamped to INT_MIN .. INT_MAX.
[*, a:int:rcx | b:int:rax] -> [* | r:int:rcx]
:asm sat+ {
    mov rdx, rcx
    add rcx, rax
    jno .ok
    sar rdx, 63            ; -1 when a < 0
    mov rcx, 0x7fffffffffffffff
    xor rcx, rdx           ; INT_MAX, or INT_MIN when a < 0
.ok:
}
;

# a - b clamped to INT_MIN .. INT_MAX.
[*, a:int:rcx | b:int:rax] -> [* | r:int:rcx]
:asm sat- {
    mov rdx, rcx
    sub rcx, rax
    jno .ok
    sar rdx, 63            ; -1 when a < 0
    mov rcx, 0x7fffffffffffffff
    xor rcx, rdx
.ok:
}
;

# a * b clamped to INT_MIN .. INT_MAX.
[*, a:int:rcx | b:int:rax] -> [* | c:int:rcx]
:asm sat* {
    mov rdx, rcx
    imul rcx, rax
    jno .ok
    xor rdx, rax
    sar rdx, 63            ; -1 when the product is negative
    mov rcx, 0x7fffffffffffffff
    xor rcx, rdx
.ok:
}
;

# Unsigned a + b, at most 2^64-1 (-1).
[*, a:int:rcx | b:int:rax] -> [* | r:int:rax]
:asm usat+ {
    add rax, rcx
    jnc .ok
    mov rax, -1
.ok:
}
;

# Unsigned a - b, at least 0.
[*, a:int:rcx | b:int:rax] -> [* | c:int:rcx]
:asm usat- {
    sub rcx, rax
    jnc .ok
    xor ecx, ecx
.ok:
}
;

# Unsigned a * b, at most 2^64-1 (-1).
[*, a:int:rcx | b:int:rax] -> [* | r:int:rax]
:asm usat* {
    mul rcx
    jno .ok
    mov rax, -1
.ok:
}
;

# ── Checked arithmetic: the wrapped result and an overflow flag ─

# a + b (wrapped) and 1 when the signed sum overflowed, else 0.
[*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:bool:rax]
:asm checked+ {
    add rcx, rax
    seto al
    movzx eax, al
}
;

# a - b (wrapped) and 1 when the signed difference overflowed, else 0.
[*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:bool:rax]
:asm checked- {
    sub rcx, rax
    seto al
    movzx eax, al
}
;

# a * b (wrapped) and 1 when the signed product overflowed, else 0.
[*, a:int | b:int] -> [*, c:int | overflow:bool]
:asm checked* {
    mov rcx, [r12 + 8]
    imul rcx, [r12]
    seto al
    movzx eax, al
    mov [r12 + 8], rcx
    mov [r12], rax
}
;

# Unsigned a + b (wrapped) and 1 when it carried out of 64 bits.
[*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:bool:rax]
:asm uchecked+ {
    add rcx, rax
    setc al
    movzx eax, al
}
;

# Unsigned a - b (wrapped) and 1 when b was larger than a.
[*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:bool:rax]
:asm uchecked- {
    sub rcx, rax
    setc al
    movzx eax, al
}
;

# Unsigned a * b (wrapped) and 1 when the product needs more than 64 bits.
[*, a:int | b:int] -> [*, c:int | overflow:bool]
:asm uchecked* {
    mov rax, [r12]
    mul qword [r12 + 8]
    seto cl
    movzx ecx, cl
    mov [r12 + 8], rax
    mov [r12], rcx
}
;

# ── Bits ──────────────────────────────────────────────────────

# The number of 1 bits.
[* | int:rax] -> [* | n:int:rax]
:asm popcount {
    mov rdx, rax
    shr rdx, 1
    mov rcx, 0x5555555555555555
    and rdx, rcx
    sub rax, rdx           ; 2-bit counts
    mov rcx, 0x3333333333333333
    mov rdx, rax
    shr rdx, 2
    and rax, rcx
    and rdx, rcx
    add rax, rdx           ; 4-bit counts
    mov rdx, rax
    shr rdx, 4
    add rax, rdx
    mov rcx, 0x0f0f0f0f0f0f0f0f
    and rax, rcx           ; byte counts
    mov rcx, 0x0101010101010101
    imul rax, rcx
    shr rax, 56            ; their sum, in the top byte
}
;

# The number of 0 bits above the highest 1 bit: 64 for 0.
[* | int:rdx] -> [* | n:int:rax]
:asm clz {
    bsr rax, rdx
    mov ecx, 127
    cmovz eax, ecx         ; x = 0: 127 xor 63 is 64
    xor eax, 63
}
;

# The number of 0 bits below the lowest 1 bit: 64 for 0.
[* | int:rdx] -> [* | n:int:rax]
:asm ctz {
    bsf rax, rdx
    mov ecx, 64
    cmovz eax, ecx
}
;

# The position of the highest 1 bit of unsigned x (floor of log2 x), -1
# for 0.
[* | x:int:rdx] -> [* | n:int:rax]
:asm ilog2 {
    bsr rax, rdx
    mov rcx, -1
    cmovz rax, rcx
}
;

# 1 when unsigned x is a power of two (exactly one bit set).
[* | x:int] -> [* | bool]
word is_pow2?
    dup 0 != swap dup 1 - band 0 == and
end
wrapping

# The smallest power of two >= unsigned x (1 for 0); 0 when that is 2^64.
[* | x:int:rdx] -> [* | p:int:rax]
:asm next_pow2 {
    mov eax, 1
    cmp rdx, 1
    jbe .done
    dec rdx
    bsr rcx, rdx
    inc ecx
    cmp ecx, 64
    je .too_big
    shl rax, cl
    jmp .done
.too_big:
    xor eax, eax
.done:
}
;

# a / b rounded to the nearest integer, halves away from zero.
[*, a:int | b:int] -> [* | q:int]
word div_round
    let a b in
        a b /
        # (|a % b| against what is left of |b|: twice the remainder may not fit)
        a b % abs dup b abs swap - u>= if
            a 0 < b 0 < != if 1 - else 1 + end
        end
    end
end
wrapping

# The SplitMix64 finalizer: a bijection that spreads every bit of x over
# all of y (for hashing integers and seeding generators).
[* | x:int] -> [* | y:int]
word mix64
    dup 30 shr bxor 0xbf58476d1ce4e5b9 *
    dup 27 shr bxor 0x94d049bb133111eb *
    dup 31 shr bxor
end
wrapping
