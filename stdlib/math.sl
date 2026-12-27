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

#signum [* | x:int] -> [* | sign:int]
# -1, 0 or 1.
word signum
    dup 0 > swap 0 < -
end

#cmp [*, a:int | b:int] -> [* | n:int]
# -1 when a < b, 0 when they are equal, 1 when a > b (signed).
word cmp
    2dup < if 2drop -1 else > end
end

#align_up [*, x | n:int] -> [* | x]
# x rounded up to a multiple of n, a power of two.
word align_up
    1 - swap over + swap bnot band
end

#align_down [*, x | n:int] -> [* | x]
# x rounded down to a multiple of n, a power of two.
word align_down
    neg band
end

#div_ceil [*, a:int | b:int] -> [* | q:int]
# a / b rounded up, for a >= 0 and b > 0.
word div_ceil
    swap over + 1 - swap /
end

#floordiv [*, a:int | b:int] -> [* | q:int]
# a / b rounded down (toward minus infinity), not toward 0 as `/`.
word floordiv
    with a b in
        a @ b @ /
        # a remainder whose sign differs from b's: one less
        a @ b @ % dup 0 != swap 0 < b @ 0 < != and if 1 - end
    end
end

#floormod [*, a:int | b:int] -> [* | r:int]
# The remainder of floordiv: 0 or with b's sign.
word floormod
    with a b in
        a @ b @ % dup 0 != over 0 < b @ 0 < != and if b @ + end
    end
end

#ipow [*, base:int | exp:int] -> [* | power:int]
# base to the power exp, wrapping like *.  A negative exp gives the integer
# part of 1 / base^-exp: 0, except for the bases 1 and -1.
word ipow
    with b e in
        e @ 0 < if
            b @ 1 == if
                1
            else
                b @ -1 == if
                    e @ 1 band if -1 else 1 end
                else
                    0
                end
            end
        else
            1
            while e @ 0 > do
                e @ 1 band if b @ * end
                b b @ dup * !
                e e @ 1 shr !
            end
        end
    end
end
wrapping

#gcd [*, a:int | b:int] -> [* | g:int]
# The greatest common divisor of |a| and |b| (gcd 0 0 is 0).  The result is
# unsigned: gcd of INT_MIN and 0 is 2^63.
:asm gcd [*, a:int:rax | b:int:rcx] -> [* | g:int:rax] {
    mov rdx, rax
    neg rdx
    cmovns rax, rdx        ; |a| (INT_MIN stays 2^63)
    mov rdx, rcx
    neg rdx
    cmovns rcx, rdx        ; |b|
.loop:
    test rcx, rcx
    jz .done
    xor edx, edx
    div rcx
    mov rax, rcx
    mov rcx, rdx
    jmp .loop
.done:
}
;

#lcm [*, a:int | b:int] -> [* | l:int]
# The least common multiple of |a| and |b| (0 when either is 0), wrapping
# when it does not fit.
word lcm
    with a b in
        a @ b @ gcd dup 0 == if
            drop 0
        else
            a @ abs swap u/ b @ abs *
        end
    end
end
wrapping

#isqrt [* | n:int] -> [* | root:int]
# The integer square root of unsigned n: the largest r with r*r <= n.
:asm isqrt [* | n:int:r8] -> [* | root:int:rsi] {
    xor esi, esi
    test r8, r8
    jz .done               ; isqrt 0 is 0
    bsr rcx, r8
    shr ecx, 1
    inc ecx
    mov esi, 1
    shl rsi, cl            ; a first guess above the root: 2^(floor(log2 n)/2 + 1)
.loop:
    mov rax, r8
    xor edx, edx
    div rsi
    add rax, rsi
    shr rax, 1             ; Newton: (x + n/x) / 2
    cmp rax, rsi
    jae .found             ; stops falling at the root
    mov rsi, rax
    jmp .loop
.found:
.done:
}
;

# ── Saturating arithmetic: results clamped to the range ────────

#sat+ [*, a:int | b:int] -> [* | c:int]
# a + b clamped to INT_MIN .. INT_MAX.
:asm sat+ [*, a:int:rcx | b:int:rax] -> [* | r:int:rcx] {
    mov rdx, rcx
    add rcx, rax
    jno .ok
    sar rdx, 63            ; -1 when a < 0
    mov rcx, 0x7fffffffffffffff
    xor rcx, rdx           ; INT_MAX, or INT_MIN when a < 0
.ok:
}
;

#sat- [*, a:int | b:int] -> [* | c:int]
# a - b clamped to INT_MIN .. INT_MAX.
:asm sat- [*, a:int:rcx | b:int:rax] -> [* | r:int:rcx] {
    mov rdx, rcx
    sub rcx, rax
    jno .ok
    sar rdx, 63            ; -1 when a < 0
    mov rcx, 0x7fffffffffffffff
    xor rcx, rdx
.ok:
}
;

#sat* [*, a:int | b:int] -> [* | c:int]
# a * b clamped to INT_MIN .. INT_MAX.
:asm sat* [*, a:int:rcx | b:int:rax] -> [* | c:int:rcx] {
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

#usat+ [*, a:int | b:int] -> [* | c:int]
# Unsigned a + b, at most 2^64-1 (-1).
:asm usat+ [*, a:int:rcx | b:int:rax] -> [* | r:int:rax] {
    add rax, rcx
    jnc .ok
    mov rax, -1
.ok:
}
;

#usat- [*, a:int | b:int] -> [* | c:int]
# Unsigned a - b, at least 0.
:asm usat- [*, a:int:rcx | b:int:rax] -> [* | c:int:rcx] {
    sub rcx, rax
    jnc .ok
    xor ecx, ecx
.ok:
}
;

#usat* [*, a:int | b:int] -> [* | c:int]
# Unsigned a * b, at most 2^64-1 (-1).
:asm usat* [*, a:int:rcx | b:int:rax] -> [* | r:int:rax] {
    mul rcx
    jno .ok
    mov rax, -1
.ok:
}
;

# ── Checked arithmetic: the wrapped result and an overflow flag ─

#checked+ [*, a:int | b:int] -> [*, c:int | overflow:flag]
# a + b (wrapped) and 1 when the signed sum overflowed, else 0.
:asm checked+ [*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:flag:rax] {
    add rcx, rax
    seto al
    movzx eax, al
}
;

#checked- [*, a:int | b:int] -> [*, c:int | overflow:flag]
# a - b (wrapped) and 1 when the signed difference overflowed, else 0.
:asm checked- [*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:flag:rax] {
    sub rcx, rax
    seto al
    movzx eax, al
}
;

#checked* [*, a:int | b:int] -> [*, c:int | overflow:flag]
# a * b (wrapped) and 1 when the signed product overflowed, else 0.
:asm checked* {
    mov rcx, [r12 + 8]
    imul rcx, [r12]
    seto al
    movzx eax, al
    mov [r12 + 8], rcx
    mov [r12], rax
}
;

#uchecked+ [*, a:int | b:int] -> [*, c:int | overflow:flag]
# Unsigned a + b (wrapped) and 1 when it carried out of 64 bits.
:asm uchecked+ [*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:flag:rax] {
    add rcx, rax
    setc al
    movzx eax, al
}
;

#uchecked- [*, a:int | b:int] -> [*, c:int | overflow:flag]
# Unsigned a - b (wrapped) and 1 when b was larger than a.
:asm uchecked- [*, a:int:rcx | b:int:rax] -> [*, r:int:rcx | overflow:flag:rax] {
    sub rcx, rax
    setc al
    movzx eax, al
}
;

#uchecked* [*, a:int | b:int] -> [*, c:int | overflow:flag]
# Unsigned a * b (wrapped) and 1 when the product needs more than 64 bits.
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

#popcount [* | x:int] -> [* | n:int]
# The number of 1 bits.
:asm popcount [* | x:int:rax] -> [* | n:int:rax] {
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

#clz [* | x:int] -> [* | n:int]
# The number of 0 bits above the highest 1 bit: 64 for 0.
:asm clz [* | x:int:rdx] -> [* | n:int:rax] {
    bsr rax, rdx
    mov ecx, 127
    cmovz eax, ecx         ; x = 0: 127 xor 63 is 64
    xor eax, 63
}
;

#ctz [* | x:int] -> [* | n:int]
# The number of 0 bits below the lowest 1 bit: 64 for 0.
:asm ctz [* | x:int:rdx] -> [* | n:int:rax] {
    bsf rax, rdx
    mov ecx, 64
    cmovz eax, ecx
}
;

#ilog2 [* | x:int] -> [* | n:int]
# The position of the highest 1 bit of unsigned x (floor of log2 x), -1
# for 0.
:asm ilog2 [* | x:int:rdx] -> [* | n:int:rax] {
    bsr rax, rdx
    mov rcx, -1
    cmovz rax, rcx
}
;

#is_pow2? [* | x:int] -> [* | flag:flag]
# 1 when unsigned x is a power of two (exactly one bit set).
word is_pow2?
    dup 0 != swap dup 1 - band 0 == and
end
wrapping

#next_pow2 [* | x:int] -> [* | p:int]
# The smallest power of two >= unsigned x (1 for 0); 0 when that is 2^64.
:asm next_pow2 [* | x:int:rdx] -> [* | p:int:rax] {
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

#div_round [*, a:int | b:int] -> [* | q:int]
# a / b rounded to the nearest integer, halves away from zero.
word div_round
    with a b in
        a @ b @ /
        a @ b @ % abs 2 * b @ abs >= if
            a @ 0 < b @ 0 < != if 1 - else 1 + end
        end
    end
end

#mix64 [* | x] -> [* | y:int]
# The SplitMix64 finalizer: a bijection that spreads every bit of x over
# all of y (for hashing integers and seeding generators).
word mix64
    dup 30 shr bxor 0xbf58476d1ce4e5b9 *
    dup 27 shr bxor 0x94d049bb133111eb *
    dup 31 shr bxor
end
wrapping
