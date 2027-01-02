# bigint - integers of any size
#
#   "123456789012345678901234567890" big_parse drop     # a
#   dup big_mul                                         # a*a
#   dup big_to_str puts str_free big_free ...
#
# (str_free: strbuf.sl)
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
import core/mem.sl
import lang/short_circuit.sl
import lang/is.sl

const __BIG_BASE 1000000000

# A big of n limbs, which are still to be written, with the sign given.
[*, n:int | neg:bool] -> [* | big:ptr]
word __big_room
    let n neg in
        n 8 * 16 + halloc
        dup neg !
        dup 8 + n !
    end
end

# The same, all its limbs 0.
[*, n:int | neg:bool] -> [* | big:ptr]
word __big_new __big_room dup 16 + over 8 + @ 8 * memzero end

# Its zero limbs at the top dropped (zero not negative).
[* | big:ptr] -> [* | big:ptr]
word __big_norm
    dup 8 + @
    let b n in
        while n 0 > and-if b 16 + n 1 - 8 * + @ 0 == end do
            -1 n+!
        end
        b 8 + n !
        n 0 == if b 0 ! end
        b
    end
end

# Limb i, or 0 past the top one.
[*, big:ptr | i:int] -> [* | limb:int]
word __big_at
    over 8 + @ over > if 8 * + 16 + @ else 2drop 0 end
end

# -1, 0 or 1 as |a| is less than, equal to or more than |b|.
[*, a:ptr | b:ptr] -> [* | c:int]
word __big_cmp_mag
    let a b in
        a 8 + @ b 8 + @ != if
            a 8 + @ b 8 + @ < if -1 else 1 end ret
        end
        a 8 + @
        let i in
            while i 0 > do
                -1 i+!
                a 16 + i 8 * + @ b 16 + i 8 * + @
                let x y in
                    x y != if x y < if -1 else 1 end ret end
                end
            end
        end
        0
    end
end

# The la + 1 limbs at r: the limbs at a and at b added (la >= lb).
[*, r:ptr:rdi, a:ptr:rsi, la:int:rcx, b:ptr:rdx | lb:int:r8] -> [*]
:asm __big_add_row {
    sub rcx, r8                    ; the limbs that only a has
    xor r9d, r9d                   ; the limb's number
    mov r10, -1                    ; the carry less 1
    jmp .both
.limb:
    mov rax, [rsi + r9*8]
    add rax, [rdx + r9*8]
    sub rax, 999999999
    add rax, r10
    mov r10, rax                   ; below 0: no carry, and 10^9 too many taken
    sar r10, 63
    mov r11, r10
    and r11d, 1000000000
    add rax, r11
    mov [rdi + r9*8], rax
    inc r9
.both:
    cmp r9, r8
    jl .limb
    add rcx, r9
    jmp .one
.next:
    mov rax, [rsi + r9*8]
    sub rax, 999999999
    add rax, r10
    mov r10, rax
    sar r10, 63
    mov r11, r10
    and r11d, 1000000000
    add rax, r11
    mov [rdi + r9*8], rax
    inc r9
.one:
    cmp r9, rcx
    jl .next
    inc r10
    mov [rdi + r9*8], r10
}
;

# The la limbs at r: the limbs at b taken from those at a (not less).
[*, r:ptr:rdi, a:ptr:rsi, la:int:rcx, b:ptr:rdx | lb:int:r8] -> [*]
:asm __big_sub_row {
    sub rcx, r8                    ; the limbs that only a has
    xor r9d, r9d                   ; the limb's number
    xor r10d, r10d                 ; -1 when one is borrowed
    jmp .both
.limb:
    mov rax, [rsi + r9*8]
    sub rax, [rdx + r9*8]
    add rax, r10
    mov r10, rax
    sar r10, 63
    mov r11, r10
    and r11d, 1000000000
    add rax, r11
    mov [rdi + r9*8], rax
    inc r9
.both:
    cmp r9, r8
    jl .limb
    add rcx, r9
    jmp .one
.next:
    mov rax, [rsi + r9*8]
    add rax, r10
    mov r10, rax
    sar r10, 63
    mov r11, r10
    and r11d, 1000000000
    add rax, r11
    mov [rdi + r9*8], rax
    inc r9
.one:
    cmp r9, rcx
    jl .next
}
;

# The n + 1 limbs at dst: src's n limbs times x.
[*, dst:ptr:rdi, src:ptr:rsi, n:int:rcx | x:int:r8] -> [*]
:asm __big_mul_row {
    ; each product in two parts by itself, the remainder of 10^9 and the quotient, so that
    ; a limb waits for the one before it only for the quotient's place in the sum
    xor r9d, r9d                   ; the carry
    mov r10, 0x44b82fa09b5a53      ; (a division by 10^9: >> 9, times this >> 75)
    test rcx, rcx
    jle .top
.limb:
    mov r11, [rsi]
    imul r11, r8
    mov rax, r11
    shr rax, 9
    mul r10
    shr rdx, 11
    imul rax, rdx, 1000000000
    sub r11, rax
    add r11, r9
    lea rax, [r11 - 1000000000]
    mov r9, rdx
    cmp r11, 1000000000
    cmovae r11, rax
    sbb r9, -1                     ; (one more where it was as much)
    mov [rdi], r11
    add rsi, 8
    add rdi, 8
    dec rcx
    jnz .limb
.top:
    mov [rdi], r9
}
;

# The la + lb limbs at r: the product of a's la limbs and b's lb (both 1 or more).
[*, r:ptr:rdi, a:ptr:rsi, la:int:rcx, b:ptr:rdx | lb:int:r8] -> [*]
:asm __big_mul_columns {
    ; a limb of the result at a time (its number is rbx): the sum of a[i] b[k - i],
    ; 16 products fit 64 bits, divided by 10^9 then
    push rbx
    push rbp
    push r14
    push r15
    mov r15, rdx                   ; b
    xor ebx, ebx
    xor r9d, r9d                   ; the carry
.column:
    mov rax, rbx                   ; the first i
    sub rax, r8
    xor edx, edx
    inc rax
    cmovs rax, rdx
    lea r10, [rsi + rax * 8]
    mov rdx, rbx
    sub rdx, rax
    lea r11, [r15 + rdx * 8]
    lea r14, [rcx - 1]             ; how many
    cmp rbx, r14
    cmovl r14, rbx
    sub r14, rax
    inc r14
    mov rbp, r9                    ; the sum
    xor r9d, r9d
.part:
    mov edx, 16
    cmp r14, rdx
    cmovl rdx, r14
    sub r14, rdx
    sub rdx, 4
    jl .few
.four:
    mov rax, [r10]
    imul rax, [r11]
    add rbp, rax
    mov rax, [r10 + 8]
    imul rax, [r11 - 8]
    add rbp, rax
    mov rax, [r10 + 16]
    imul rax, [r11 - 16]
    add rbp, rax
    mov rax, [r10 + 24]
    imul rax, [r11 - 24]
    add rbp, rax
    add r10, 32
    sub r11, 32
    sub rdx, 4
    jge .four
.few:
    add rdx, 4
    jz .sum
.product:
    mov rax, [r10]
    imul rax, [r11]
    add r10, 8
    sub r11, 8
    add rbp, rax
    dec rdx
    jnz .product
.sum:
    mov rax, rbp
    shr rax, 9
    mov rdx, 0x44b82fa09b5a53      ; (as in __big_mul_row)
    mul rdx
    shr rdx, 11
    add r9, rdx
    imul rdx, rdx, 1000000000
    sub rbp, rdx
    test r14, r14
    jnz .part
    mov [rdi + rbx * 8], rbp
    inc rbx
    lea rax, [rcx + r8 - 1]
    cmp rbx, rax
    jl .column
    mov [rdi + rbx * 8], r9
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# The 2n limbs at r: the square of a's n limbs (1 or more, up to some hundred).
[*, r:ptr:rdi, a:ptr:rsi | n:int:rcx] -> [*]
:asm __big_square_columns {
    ; as __big_mul_columns, each product of two different limbs made once and counted twice
    push rbx
    push rbp
    push r14
    push r15
    xor ebx, ebx
    xor r9d, r9d                   ; the carry
.column:
    mov rbp, r9                    ; the sum
    xor r9d, r9d
    mov rax, rbx                   ; the first i
    sub rax, rcx
    xor edx, edx
    inc rax
    cmovs rax, rdx
    lea r10, [rsi + rax * 8]
    mov rdx, rbx
    sub rdx, rax
    lea r11, [rsi + rdx * 8]
    lea r14, [rbx + 1]             ; how many products
    shr r14, 1
    sub r14, rax
    test ebx, 1
    jnz .part
    mov rax, [rsi + rbx * 4]       ; the limb in the middle with itself
    imul rax, rax
    add rbp, rax
.part:
    mov edx, 8
    cmp r14, rdx
    cmovl rdx, r14
    sub r14, rdx
    jz .last
.go:
    xor r15d, r15d
    sub rdx, 4
    jl .few
.four:
    mov rax, [r10]
    imul rax, [r11]
    add r15, rax
    mov rax, [r10 + 8]
    imul rax, [r11 - 8]
    add r15, rax
    mov rax, [r10 + 16]
    imul rax, [r11 - 16]
    add r15, rax
    mov rax, [r10 + 24]
    imul rax, [r11 - 24]
    add r15, rax
    add r10, 32
    sub r11, 32
    sub rdx, 4
    jge .four
.few:
    add rdx, 4
    jz .sum
.product:
    mov rax, [r10]
    imul rax, [r11]
    add r10, 8
    sub r11, 8
    add r15, rax
    dec rdx
    jnz .product
.sum:
    lea rbp, [rbp + r15*2]
.reduce:
    mov rax, rbp
    shr rax, 9
    mov rdx, 0x44b82fa09b5a53      ; (as in __big_mul_row)
    mul rdx
    shr rdx, 11
    add r9, rdx
    imul rdx, rdx, 1000000000
    sub rbp, rdx
    test r14, r14
    jnz .part
    mov [rdi + rbx * 8], rbp
    inc rbx
    lea rax, [rcx + rcx - 1]
    cmp rbx, rax
    jl .column
    mov [rdi + rbx * 8], r9
    jmp .done
.last:
    test rdx, rdx
    jnz .go
    jmp .reduce
.done:
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

# v's n limbs times x taken from u's: what is still to take from u's next one.
[*, u:ptr:rdi, v:ptr:rsi, n:int:rcx | x:int:r8] -> [* | more:int:r9]
:asm __big_mulsub_row {
    ; as __big_mul_row, each limb of the product (in r11) taken from the one at u
    push rbx
    xor r9d, r9d                   ; the carry
    xor ebx, ebx                   ; -1 when one is borrowed
    mov r10, 0x44b82fa09b5a53
    test rcx, rcx
    jle .done
.limb:
    mov r11, [rsi]
    imul r11, r8
    mov rax, r11
    shr rax, 9
    mul r10
    shr rdx, 11
    imul rax, rdx, 1000000000
    sub r11, rax
    add r11, r9
    lea rax, [r11 - 1000000000]
    mov r9, rdx
    cmp r11, 1000000000
    cmovae r11, rax
    sbb r9, -1
    mov rax, [rdi]
    sub rax, r11
    add rax, rbx
    mov rbx, rax
    sar rbx, 63
    mov edx, ebx
    and edx, 1000000000
    add rax, rdx
    mov [rdi], rax
    add rsi, 8
    add rdi, 8
    dec rcx
    jnz .limb
    sub r9, rbx
.done:
    pop rbx
}
;

# |a| + |b|, with the sign given.
[*, a:ptr, b:ptr | neg:bool] -> [* | big:ptr]
word __big_add_mag
    let a b neg in
        a 8 + @ b 8 + @ < if b a neg __big_add_mag ret end
        a 8 + @ 1 + neg __big_room
        dup 16 + a 16 + a 8 + @ b 16 + b 8 + @ __big_add_row
        __big_norm
    end
end

# |a| - |b| (|a| >= |b|), with the sign given.
[*, a:ptr, b:ptr | neg:bool] -> [* | big:ptr]
word __big_sub_mag
    let a b neg in
        a 8 + @ neg __big_room
        dup 16 + a 16 + a 8 + @ b 16 + b 8 + @ __big_sub_row
        __big_norm
    end
end

# a + b, b taken with the sign given.
[*, a:ptr, b:ptr | bneg:bool] -> [* | big:ptr]
word __big_addsg
    let a b bn in
        a @ bn == if a b a @ __big_add_mag ret end
        a b __big_cmp_mag 0 >= if
            a b a @ __big_sub_mag
        else
            b a bn __big_sub_mag
        end
    end
end

[* | own big:ptr] -> [*]
word big_free
    dup if hfree else drop end
end

[* | big:ptr] -> [* | own big:ptr]
word big_copy
    dup 8 + @ 8 * 16 +
    let a sz in
        sz halloc dup a sz memcpy 2drop
    end
end
must-use

[* | n:int] -> [* | own big:ptr]
word big_from_int
    let n in
        3 n 0 < __big_new 0
        let r i in
            while n 0 != do
                n __BIG_BASE % dup 0 < if 0 swap - end
                r 16 + i 8 * + swap !
                n __BIG_BASE / n!
                1 i+!
            end
            r __big_norm
        end
    end
end

# Its value, when it fits in a cell (ok 1); 0 0 when it does not.
[* | big:ptr] -> [*, n:int | ok:bool]
word big_to_int
    let b in
        b 8 + @ 0
        let i acc in
            while i 0 > do
                -1 i+!
                b 16 + i 8 * + @
                let limb in
                    # (counted below zero, where a cell reaches further)
                    acc -9223372036 < if 0 0 ret end
                    acc __BIG_BASE *
                    dup -9223372036854775807 1 - limb + < if drop 0 0 ret end
                    limb - acc!
                end
            end
            b @ if
                acc 1
            else
                acc -9223372036854775807 1 - == if 0 0 else 0 acc - 1 end
            end
        end
    end
end

# The value of the len decimal digits at addr (9 at most), or -1 when one of
# them is none.
[*, addr:ptr:rsi | len:int:rcx] -> [* | n:int:rax]
:asm __big_digits {
    ; eax the value, edx the digit
    xor eax, eax
.next:
    movzx edx, byte [rsi]
    sub edx, 48
    cmp edx, 10
    jae .bad
    lea eax, [rax + rax*4]
    lea eax, [rdx + rax*2]
    inc rsi
    dec rcx
    jnz .next
    jmp .done
.bad:
    mov rax, -1
.done:
}
;

# The decimal text (a sign, then digits) as a big; 0 0 when it is not one.
[*, addr:ptr | len:int] -> [*, own big:ptr | ok:bool]
word big_parse
    0 let a n neg in
        n 0 > and-if a u8@ is? [45 | 43] end if
            a u8@ 45 == neg!
            1 a+! -1 n+!
        end
        n 0 <= if 0 0 ret end
        n 8 + 9 / neg __big_new dup 16 +
        let r limb in
            # (9 digits a limb, from the end)
            while n 0 > do
                n 9 min
                let k in
                    a n + k - k __big_digits
                    dup 0 < if drop r hfree 0 0 ret end
                    limb swap !
                    8 limb+!
                    n k - n!
                end
            end
            r __big_norm 1
        end
    end
end
# Its decimal text, as a new string.
[* | big:ptr] -> [*, own addr:ptr | len:int]
word big_to_str
    dup 8 + @
    let b n in
        n 0 == if 1 halloc dup 48 u8! 1 ret end
        b 16 + n 1 - 8 * + @ 0
        let top td in
            top
            while dup 0 > do 10 / 1 td+! end
            drop
            b @ td + n 1 - 9 * +
            dup halloc over 0
            let len p at i in
                while i n < do
                    b 16 + i 8 * + @
                    i n 1 - == if td else 9 end
                    let v k in
                        at k - at!
                        p at + v 10 k uint>buf drop
                    end
                    1 i+!
                end
                b @ if p 45 u8! end
                p len
            end
        end
    end
end

# -1, 0 or 1.
[* | big:ptr] -> [* | sign:int]
word big_sign
    dup 8 + @ 0 == if drop 0 elif @ if -1 else 1 end
end

[* | big:ptr] -> [* | bool]
word big_zero?
    8 + @ 0 ==
end

# -1, 0 or 1 as a is less than, equal to or more than b.
[*, a:ptr | b:ptr] -> [* | c:int]
word big_cmp
    let a b in
        a @ b @ != if a @ if -1 else 1 end ret end
        a b __big_cmp_mag a @ if 0 swap - end
    end
end

[* | big:ptr] -> [* | own big:ptr]
word big_neg
    big_copy dup 8 + @ if dup dup @ not ! end
end

[* | big:ptr] -> [* | own big:ptr]
word big_abs
    big_copy dup 0 !
end

[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_add
    dup @ __big_addsg
end

[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_sub
    dup @ not __big_addsg
end

# Below this many limbs in the shorter one, a product is made limb by limb.
const __BIG_HALVES 56
# From this many on by a transform (up to 12 million: then a coefficient there could be P or more).
const __BIG_FAR 500

# Adds the product of the la limbs at a and the lb limbs at b (la >= lb) to
# the limbs at r: la + lb + 1 of them, all 0 before (the last one 0 after
# too).
[*, r:ptr, a:ptr, la:int, b:ptr | lb:int] -> [*]
word __big_mul_limbs
    let r a la b lb in
        lb __BIG_HALVES < if
            lb 1 == if
                r a la b @ __big_mul_row
            elif lb 0 > if
                a b == la lb == and if r a la __big_square_columns else r a la b lb __big_mul_columns end
            end
            ret
        end
        lb __BIG_FAR >= lb 12000000 < and if r a la b lb __big_mul_far ret end
        la 1 + 2 / lb >= if r a la b lb __big_mul_parts ret end
        r a la b lb __big_mul_halves
    end
end

# ---- Products of long numbers, by a transform
#
# Two limbs are three digits of base 10^6, the coefficients of a polynomial, and the product
# is one of polynomials modulo x^N - 1 and the prime P = 2^64 - 2^32 + 1, which is more than
# any coefficient of it.  N is L 2^k with L from 5 to 8: x^2h - w^2 is x^h - w times x^h + w, so
# k times over a polynomial becomes its two remainders, until each part has L coefficients;
# parts are multiplied one by one, and the way is gone back.
#
# In the words below r8 or [rsp] is a factor below P.  A product below 2^128 is taken modulo P so:
# 2^64 is 2^32 - 1 and 2^96 is -1; the carry of a subtraction or an addition is made up by
# 2^32 - 1, which sbb makes of it.

# The n numbers at dst: those at src times x (all below P).
[*, dst:ptr:rdi, src:ptr:rsi, n:int:rcx | x:int:r8] -> [*]
:asm __big_far_scale {
.next:
    mov rax, [rsi]
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    mov [rdi], rax
    add rsi, 8
    add rdi, 8
    dec rcx
    jnz .next
}
;

# The factors for 2^k parts at w, 2^(k - 1) of them: w[0] is 1, and w[2i] and w[2i + 1] are
# the roots of w[i] and -w[i].  (roots: room for 33 cells)
[*, w:ptr, k:int | roots:ptr] -> [*]
word __big_far_factors
    let w k roots in
        # (roots[i]: -1 is its 2^(i - 1)th power)
        roots 256 + 1753635133440165772 !
        30 for i in roots 31 i - cells + let at in at at 8 + 1 at 8 + @ __big_far_scale end end
        w 1 !
        k 1 - for i in w 1 i shl cells + w 1 i shl roots i 2 + cells + @ __big_far_scale end
    end
end

# The parts at x, of 2 half coefficients each, from number i on, taken apart into two each.
[*, x:ptr:rdi, half:int:rsi, parts:int:r9, i:int:rcx | w:ptr:rdx] -> [*]
:asm __big_far_split {
    push rbx
    lea rbx, [rdx + rcx*8]
    shl rsi, 3
.part:
    mov r8, [rbx]
    add rbx, 8
    lea rcx, [rdi + rsi]
.next:
    mov rax, [rdi + rsi]
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    mov r11, [rdi]
    mov rdx, r11
    sub rdx, rax
    sbb r10d, r10d
    sub rdx, r10
    mov [rdi + rsi], rdx
    add r11, rax
    sbb r10d, r10d
    add r11, r10
    mov [rdi], r11
    add rdi, 8
    cmp rdi, rcx
    jb .next
    add rdi, rsi
    dec r9
    jnz .part
    pop rbx
}
;

# __big_far_split gone back, each coefficient twice what it was.
[*, x:ptr:rdi, half:int:rsi, parts:int:r9, i:int:r8 | w:ptr:rdx] -> [*]
:asm __big_far_join {
    push rbx
    push rbp
    mov rbx, rdx
    mov rbp, r8
    shl rsi, 3
.part:
    ; 1 / w[i] is -w[j], the bits of j below its highest one the other way round
    mov r8, -1
    shl r8, 32                     ; (P - 1)
    test rbp, rbp
    jz .go
    bsr rcx, rbp
    mov eax, 1
    shl rax, cl
    dec rax
    xor rax, rbp
    mov r8, [rbx + rax*8]
.go:
    inc rbp
    lea rcx, [rdi + rsi]
.next:
    mov rax, [rdi + rsi]
    mov r11, [rdi]
    mov rdx, 0xffffffff00000001
    sub rdx, rax
    sub rax, r11
    sbb r10d, r10d
    sub rax, r10
    sub r11, rdx
    sbb r10d, r10d
    sub r11, r10
    mov [rdi], r11
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    mov [rdi + rsi], rax
    add rdi, 8
    cmp rdi, rcx
    jb .next
    add rdi, rsi
    dec r9
    jnz .part
    pop rbp
    pop rbx
}
;

# The parts of len coefficients at x, modulo x^len - c and then x^len + c for each c at w:
# count such pairs, each part times the one at y and 1 / scale.
[*, x:ptr:rdi, y:ptr:rsi, len:int:rcx, w:ptr:r10, count:int:r11 | scale:int:r9] -> [*]
:asm __big_far_parts {
    ; [rsp] x^len's c times the scale, [rsp + 8] .. : y's part times that, [rsp + 8 + 8 len] ..:
    ; y's part times the scale, [rsp + 128] ..: the product, [rsp + 192] what is kept
    push rbx
    push r14
    push r15
    sub rsp, 216
    mov [rsp + 192], r9
    mov [rsp + 208], r10
    add r11, r11
    mov [rsp + 200], r11           ; the parts left
.part:
    mov r8, [rsp + 192]
    mov rbx, [rsp + 208]
    mov rax, [rbx]
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    test byte [rsp + 200], 1
    jz .c
    add qword [rsp + 208], 8       ; the second of the pair: -c
    mov rdx, 0xffffffff00000001
    sub rdx, rax
    mov rax, rdx
.c:
    mov r9, rax
    lea r14, [rsp + rcx*8]
    xor ebx, ebx
.factor:
    mov rax, [rsi + rbx*8]
    mov r8, [rsp + 192]
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    mov [r14 + rbx*8], rax
    mov rax, [rsi + rbx*8]
    mov r8, r9
    mul r8
    mov r10, rdx
    shr r10, 32
    sub rax, r10
    sbb r10d, r10d
    sub rax, r10
    mov edx, edx
    inc rdx
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub rax, rdx
    sbb r10d, r10d
    sub rax, r10
    mov [rsp + rbx*8], rax
    inc rbx
    cmp rbx, rcx
    jb .factor
    ; number rbx of the product: x's i times the factor at len + rbx - i
    xor ebx, ebx
.sum:
    lea r15, [r14 + rbx*8]
    xor r8d, r8d
    xor r9d, r9d
    xor r10d, r10d
    xor r11d, r11d
.product:
    mov rax, [rdi + r11*8]
    mul qword [r15]
    add r8, rax
    adc r9, rdx
    adc r10, 0
    sub r15, 8
    inc r11
    cmp r11, rcx
    jb .product
    ; 2^128 is -2^32: what is above 2^96 is taken away
    mov eax, r9d
    shrd r9, r10, 32
    sub r8, r9
    sbb r10d, r10d
    sub r8, r10
    lea rdx, [rax + 1]
    mov r10, rdx
    shl r10, 32
    sub rdx, r10
    sub r8, rdx
    sbb r10d, r10d
    sub r8, r10
    mov [rsp + rbx*8 + 128], r8
    inc rbx
    cmp rbx, rcx
    jb .sum
    xor ebx, ebx
.put:
    mov rax, [rsp + rbx*8 + 128]
    mov [rdi + rbx*8], rax
    inc rbx
    cmp rbx, rcx
    jb .put
    lea rdi, [rdi + rcx*8]
    lea rsi, [rsi + rcx*8]
    dec qword [rsp + 200]
    jnz .part
    add rsp, 216
    pop r15
    pop r14
    pop rbx
}
;

# The n limbs at a as digits of base 10^6 at x, three for two limbs.
[*, x:ptr:rdi, a:ptr:rsi | n:int:rcx] -> [*]
:asm __big_far_digits {
    mov r9d, 1125899907            ; (/ 10^6: times this >> 50)
    mov r10d, 274877907            ; (/ 1000: times this >> 38)
.next:
    mov rax, [rsi]
    xor edx, edx
    dec rcx
    jz .two
    mov rdx, [rsi + 8]
.two:
    mov r8, rax
    imul r8, r9
    shr r8, 50
    imul r11, r8, 1000000
    sub rax, r11
    mov [rdi], rax
    mov rax, rdx
    imul rax, r10
    shr rax, 38
    mov [rdi + 16], rax
    imul rax, rax, 1000
    sub rdx, rax
    imul rdx, rdx, 1000
    add rdx, r8
    mov [rdi + 8], rdx
    add rsi, 16
    add rdi, 24
    dec rcx
    jg .next
}
;

# The limbs at r, 2 pairs of them: the value of the coefficients at x, three for each pair.
[*, r:ptr:rdi, x:ptr:rsi | pairs:int:rcx] -> [*]
:asm __big_far_limbs {
    mov r8, 0x8637bd05af6c69b6     ; (/ 10^6: >> 6, times this >> 77)
    xor r9d, r9d                   ; the carry
.next:
    xor r11d, r11d
.digit:
    add r9, [rsi + r11]
    mov rax, r9
    shr rax, 6
    mul r8
    shr rdx, 13
    imul rax, rdx, 1000000
    sub r9, rax
    mov [rsi + r11], r9
    mov r9, rdx
    add r11d, 8
    cmp r11d, 24
    jb .digit
    mov rax, [rsi + 8]
    imul rdx, rax, 274877907       ; (/ 1000)
    shr rdx, 38
    imul r10, rdx, 1000
    sub rax, r10
    imul rax, rax, 1000000
    add rax, [rsi]
    mov [rdi], rax
    imul rax, [rsi + 16], 1000
    add rax, rdx
    mov [rdi + 8], rax
    add rsi, 24
    add rdi, 16
    dec rcx
    jnz .next
}
;

# The la limbs at a as the n coefficients at x.
[*, x:ptr, a:ptr, la:int | n:int] -> [*]
word __big_far_read
    let x a la n in
        x a la __big_far_digits
        la 1 + 2 / 3 * let used in x used cells + n used - cells memzero end
    end
end

# The n coefficients at x, part i, taken apart down to parts of len.
[*, x:ptr, n:int, i:int, w:ptr | len:int] -> [*]
word __big_far_down
    let x n i w len in
        n 2 / 1 let half parts in
            # (long ones one half after the other, so that each stays in the cache)
            n 16384 > if
                x half 1 i w __big_far_split
                x half i 2 * w len __big_far_down
                x half cells + half i 2 * 1 + w len __big_far_down ret
            end
            while half len >= do
                x half parts i parts * w __big_far_split
                half 2 / half! parts 2 * parts!
            end
        end
    end
end

# __big_far_down gone back.
[*, x:ptr, n:int, i:int, w:ptr | len:int] -> [*]
word __big_far_up
    let x n i w len in
        n 16384 > if
            n 2 / let half in
                x half i 2 * w len __big_far_up
                x half cells + half i 2 * 1 + w len __big_far_up
                x half 1 i w __big_far_join
            end
            ret
        end
        len n len 2 * / let half parts in
            while parts 0 > do
                x half parts i parts * w __big_far_join
                half 2 * half! parts 2 / parts!
            end
        end
    end
end

# __big_mul_limbs for long ones.
[*, r:ptr, a:ptr, la:int, b:ptr | lb:int] -> [*]
word __big_mul_far
    2 pick over + 1 + 2 / 1 let r a la b lb pairs k in
        while 8 k shl pairs 3 * < do 1 k+! end
        pairs 3 * 1 k shl 1 - + k shr dup k shl
        a b == la lb == and let len n square in
            n square if 1 else 2 end * 1 k 1 - shl + cells halloc let x in
                square if x else x n cells + end let y in
                    y n cells + let w in
                        w k x __big_far_factors
                        x a la n __big_far_read x n 0 w len __big_far_down
                        square not if y b lb n __big_far_read y n 0 w len __big_far_down end
                        # (2^k's inverse is -2^(96 - k))
                        x y len w 1 k 1 - shl 1 4294967296 - 1 64 k - shl - 1 32 k - shl + __big_far_parts
                        x n 0 w len __big_far_up
                        r x pairs __big_far_limbs
                    end
                end
                x hfree
            end
        end
    end
end

# __big_mul_limbs when a has about twice b's limbs or more: a in parts of lb
# limbs, one product after another.
[*, r:ptr, a:ptr, la:int, b:ptr | lb:int] -> [*]
word __big_mul_parts
    dup 16 * 8 + halloc 0
    let r a la b lb t n in
        while la 0 > do
            lb la min n!
            t n lb + 1 + cells memzero
            t b lb a n __big_mul_limbs
            # (at r: the top of the part before, lb limbs, 0 above it)
            r t n lb + r lb __big_add_row
            n cells r+! n cells a+! la n - la!
        end
        t hfree
    end
end

# __big_mul_limbs by Karatsuba's three products of half the size: with
# a = a1 B + a0 and b = b1 B + b0, a1 b0 + a0 b1 is
# (a0 + a1) (b0 + b1) - a0 b0 - a1 b1.
[*, r:ptr, a:ptr, la:int, b:ptr | lb:int] -> [*]
word __big_mul_halves
    2 pick 1 + 2 / dup 4 * 5 + cells halloc
    let r a la b lb h sa in
        sa h 1 + cells + dup h 1 + cells +
        let sb mid in
            r a h b h __big_mul_limbs
            r h 2 * cells + a h cells + la h - b h cells + lb h - __big_mul_limbs
            sa a h a h cells + la h - __big_add_row
            # (a square's are the same)
            a b == la lb == and if sa sb! else sb b h b h cells + lb h - __big_add_row end
            mid h 2 * 3 + cells memzero
            mid sa h 1 + sb h 1 + __big_mul_limbs
            mid mid h 2 * 2 + r h 2 * __big_sub_row
            mid mid h 2 * 2 + r h 2 * cells + la lb + h 2 * - __big_sub_row
            r h cells + dup la lb + h - mid h 2 * 2 + la lb + h - min __big_add_row
        end
        sa hfree
    end
end

# How many of its lowest limbs are 0 (as in a power of ten).
[* | big:ptr] -> [* | n:int]
word __big_low_zeros
    let b in
        b 8 + @ 0 while 2dup > and-if dup 8 * b + 16 + @ 0 == end do 1 + end nip
    end
end

[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_mul
    2dup __big_low_zeros swap __big_low_zeros let a b zb za in
        a 8 + @ b 8 + @ + 1 + a @ b @ != __big_new
        a 8 + @ za - b 8 + @ zb - let r la lb in
            la 0 > lb 0 > and if
                r 16 + za zb + cells + a 16 + za cells + la b 16 + zb cells + lb
                la lb < if 2swap end __big_mul_limbs
            end
            r __big_norm
        end
    end
end

# The n limbs at a divided by d (0 < d < 10^9): the n limbs of the quotient at q, and the
# remainder.
[*, q:ptr:rdi, a:ptr:rsi, n:int:rcx | d:int:r8] -> [* | rem:int:r9]
:asm __big_div_row {
    ; a double times 1 / d gives each limb of the quotient, or one beside it
    xor r9d, r9d
    mov eax, 1
    pxor xmm1, xmm1
    cvtsi2sd xmm1, rax
    pxor xmm0, xmm0
    cvtsi2sd xmm0, r8
    divsd xmm1, xmm0
    jmp .check
.limb:
    imul r9, r9, 1000000000
    add r9, [rsi + rcx*8]
    pxor xmm0, xmm0
    cvtsi2sd xmm0, r9
    mulsd xmm0, xmm1
    cvttsd2si rax, xmm0
    mov rdx, rax
    imul rdx, r8
    sub r9, rdx
    mov rdx, r9                    ; one too many
    sar rdx, 63
    add rax, rdx
    and rdx, r8
    add r9, rdx
    cmp r9, r8
    jl .put
    sub r9, r8                     ; one too few
    inc rax
.put:
    mov [rdi + rcx*8], rax
.check:
    dec rcx
    jns .limb
}
;

# 1 / d as a double, for __big_guess.
[* | d:int:rcx] -> [* | inverse:any:xmm0]
:asm __big_inverse {
    mov eax, 1
    pxor xmm0, xmm0
    cvtsi2sd xmm0, rax
    pxor xmm1, xmm1
    cvtsi2sd xmm1, rcx
    divsd xmm0, xmm1
}
;

# high * 10^9 + low divided by d (the quotient at most about 10^9), and the remainder.
[*, high:int:r9, low:int:r10, d:int:r8 | inverse:any:xmm1] -> [*, q:int:rax | rem:int:r9]
:asm __big_guess {
    imul r9, r9, 1000000000
    add r9, r10
    pxor xmm0, xmm0
    cvtsi2sd xmm0, r9
    mulsd xmm0, xmm1
    cvttsd2si rax, xmm0
    mov rdx, rax
    imul rdx, r8
    sub r9, rdx
    mov rdx, r9
    sar rdx, 63
    add rax, rdx
    and rdx, r8
    add r9, rdx
    cmp r9, r8
    jl .done
    sub r9, r8
    inc rax
.done:
}
;

# |a| divided by d (0 < d < 10^9): the quotient (not negative) and the
# remainder.
[*, a:ptr | d:int] -> [*, q:ptr | rem:int]
word __big_divmod_small
    let a d in
        a 8 + @ let n in
            n 0 __big_new let q in
                q 16 + a 16 + n d __big_div_row
                q __big_norm swap
            end
        end
    end
end

# The n + m limbs at u divided by the n at v (n 2 or more, v's top limb at least half the
# base, u's top n limbs less than v) limb by limb (Knuth's algorithm D): the m limbs
# of the quotient at q, the remainder in u's first n limbs, 0 above these.
[*, q:ptr, u:ptr, v:ptr, n:int | m:int] -> [*]
word __big_div_rows
    let q u v n j in
        v n 1 - 8 * + @ v n 2 - 8 * + @ over __big_inverse let vt vs inverse in
            while j 0 > do
                -1 j+!
                u j n + 8 * + @ u j n + 1 - 8 * + @ vt inverse __big_guess
                let qh rh in
                    # (the quotient limb guessed from the top limbs,
                    # at most 2 too large, mostly made right here)
                    begin
                        qh __BIG_BASE >=
                        qh vs * rh __BIG_BASE * u j n + 2 - 8 * + @ + > or
                        if
                            -1 qh+! vt rh+!
                            rh __BIG_BASE >= if break end
                        else
                            break
                        end
                    again
                    u j 8 * + v n qh __big_mulsub_row
                    u j n + 8 * + @ > if
                        # (one too many: the divisor added back)
                        -1 qh+!
                        u j 8 * + dup n v n __big_add_row
                    end
                    u j n + 8 * + 0 !
                    q j 8 * + qh !
                end
            end
        end
    end
end

# Below this many limbs a quotient is made limb by limb.
const __BIG_QUOTIENT 8

# __big_div_rows for an m up to n, a long quotient in two halves, each by the product of
# a half and the divisor (Burnikel and Ziegler's way).
[*, q:ptr, u:ptr, v:ptr, n:int | m:int] -> [*]
word __big_div_halves
    let q u v n m in
        m __BIG_QUOTIENT < if q u v n m __big_div_rows ret end
        m n == if
            m 2 / let low in
                q low cells + u low cells + v n m low - __big_div_halves
                q u v n low __big_div_halves
            end
            ret
        end
        # the top 2m limbs by the divisor's top m: the quotient, or a little more
        n m - let low in
            u n cells + v low cells + let top vtop in
                0 m
                while dup 0 > do
                    1 - dup cells top + @ over cells vtop + @ - dup if rot drop swap break end drop
                end
                drop 0 < if
                    q u low cells + vtop m m __big_div_halves
                else
                    # (the same: all nines, and the divisor's top part is left over)
                    m for i in q i cells + __BIG_BASE 1 - ! end
                    top m cells memzero
                    u low cells + dup m vtop m __big_add_row
                end
            end
            # less the quotient times the rest of the divisor
            n 1 + cells dup halloc dup rot memzero let t in
                m low >= if t q m v low __big_mul_limbs else t v low q m __big_mul_limbs end
                u u n 1 + t n __big_sub_row
                t hfree
            end
            # (below 0, the limb above is all nines: at most 2 too many)
            while u n cells + @ 500000000 > do
                u u n 1 + v n __big_add_row
                u n 1 + cells + 0 !
                q while dup @ 0 == do dup __BIG_BASE 1 - ! 8 + end -1 +!
            end
        end
    end
end

# |a| divided by |b| (b of 2 limbs or more, |a| >= |b|): the quotient and
# the remainder, neither negative.
[*, a:ptr | b:ptr] -> [*, q:ptr | r:ptr]
word __big_divmod_mag
    let a b in
        b 8 + @ a 8 + @
        let n la in
            # (scaled so the divisor's top limb is at least half the base)
            __BIG_BASE b 16 + n 1 - 8 * + @ 1 + /
            la 1 + 8 * halloc n 1 + 8 * halloc la n - 1 + 0 __big_new
            let d u v q in
                u a 16 + la d __big_mul_row
                v b 16 + n d __big_mul_row
                # (n limbs of the quotient at a time at most, the top ones first)
                la n - 1 + let left in
                    while left 0 > do
                        left n > if left 1 - n % 1 + else left end let m in
                            left m - left!
                            q 16 + left cells + u left cells + v n m __big_div_halves
                        end
                    end
                end
                # (the remainder: what is left of u, scaled back)
                n 0 __big_new
                let r in
                    r 16 + u n 8 * memcpy 2drop
                    r __big_norm d 1 > if dup d __big_divmod_small drop swap big_free end
                    u hfree v hfree
                    q __big_norm swap
                end
            end
        end
    end
end

# The same of a b whose lowest z limbs are 0: these of a are the remainder's.
[*, a:ptr, b:ptr | z:int] -> [*, q:ptr | r:ptr]
word __big_divmod_low
    let a b z in
        a 8 + @ z - 0 __big_room b 8 + @ z - 0 __big_room let ta tb in
            ta 16 + a 16 + z cells + ta 8 + @ cells memcpy 2drop
            tb 16 + b 16 + z cells + tb 8 + @ cells memcpy 2drop
            tb 8 + @ 1 == if ta tb 16 + @ __big_divmod_small big_from_int else ta tb __big_divmod_mag end
            let q high in
                high 8 + @ z + 0 __big_room let r in
                    r 16 + a 16 + z cells memcpy 2drop
                    r 16 + z cells + high 16 + high 8 + @ cells memcpy 2drop
                    high big_free ta big_free tb big_free
                    q r __big_norm
                end
            end
        end
    end
end

# a divided by b, Python's way: q floored, r = a - q*b with b's sign;
# 0 0 when b is zero.
[*, a:ptr | b:ptr] -> [*, own q:ptr | own r:ptr]
word big_divmod
    let a b in
        b 8 + @ 0 == if 0 0 ret end
        a b __big_cmp_mag 0 < if
            0 0 __big_new a big_copy
        elif b 16 + @ 0 == if
            a b dup __big_low_zeros __big_divmod_low
        elif b 8 + @ 1 == if
            a b 16 + @ __big_divmod_small big_from_int
        else
            a b __big_divmod_mag
        end
        let q r_ in
            q 8 + @ if q a @ b @ != ! end
            r_ 8 + @ if r_ a @ ! end
            r_ 8 + @ 0 != a @ b @ != and if
                # (truncated: one less, the remainder taken to b's side)
                1 big_from_int
                let one in
                    q one big_sub q big_free q!
                    r_ b big_add r_ big_free r_!
                    one big_free
                end
            end
            q r_
        end
    end
end

# a divided by b, floored; 0 when b is zero.
[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_div
    big_divmod big_free
end

# a less b times a divided by b, floored (b's sign); 0 when b is zero.
[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_mod
    big_divmod swap big_free
end

# big to the power e (e >= 0).
[*, big:ptr | e:int] -> [* | big:ptr]
word big_pow
    let b e in
        e 0 <= if 1 big_from_int ret end
        # (from the exponent's highest bit down: the products are by b itself)
        1 62 shl
        while dup e band 0 == do 1 shr end
        1 shr b big_copy let bit r_ in
            while bit do
                r_ r_ big_mul r_ big_free r_!
                e bit band if r_ b big_mul r_ big_free r_! end
                bit 1 shr bit!
            end
            r_
        end
    end
end
