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

# A big of n limbs, all 0, with the sign given.
[*, n:int | neg:bool] -> [* | big:ptr]
word __big_new
    let n neg in
        n 8 * 16 + halloc
        dup neg !
        dup 8 + n !
        dup 16 + n 8 * memzero
    end
end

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
    xor r9d, r9d                   ; the limb's number
    xor r10d, r10d                 ; the carry
.limb:
    cmp r9, rcx
    jge .top
    mov rax, [rsi + r9*8]
    add rax, r10
    cmp r9, r8
    jge .put
    add rax, [rdx + r9*8]
.put:
    xor r10d, r10d
    lea r11, [rax - 1000000000]
    cmp rax, 1000000000
    setae r10b
    cmovae rax, r11
    mov [rdi + r9*8], rax
    inc r9
    jmp .limb
.top:
    mov [rdi + r9*8], r10
}
;

# The la limbs at r: the limbs at b taken from those at a (not less).
[*, r:ptr:rdi, a:ptr:rsi, la:int:rcx, b:ptr:rdx | lb:int:r8] -> [*]
:asm __big_sub_row {
    xor r9d, r9d                   ; the limb's number
    xor r10d, r10d                 ; the borrow
.limb:
    cmp r9, rcx
    jge .done
    mov rax, [rsi + r9*8]
    sub rax, r10
    cmp r9, r8
    jge .put
    sub rax, [rdx + r9*8]
.put:
    xor r10d, r10d
    lea r11, [rax + 1000000000]
    test rax, rax
    sets r10b
    cmovs rax, r11
    mov [rdi + r9*8], rax
    inc r9
    jmp .limb
.done:
}
;

# The n + 1 limbs at dst: src's n limbs times x added (dst's top one is
# replaced).
[*, dst:ptr:rdi, src:ptr:rsi, n:int:rcx | x:int:r8] -> [*]
:asm __big_mul_row {
    ; rcx the limbs left; dst + src * x + carry of a limb is r11, whose
    ; quotient by 10^9 is the next carry and whose remainder is put
    xor r9d, r9d                   ; the carry
    mov r10, 0x44b82fa09b5a53      ; (a division by 10^9: >> 9, times this >> 75)
    test rcx, rcx
    jle .top
.limb:
    mov r11, [rsi]
    imul r11, r8
    add r11, [rdi]
    add r11, r9
    mov rax, r11
    shr rax, 9
    mul r10
    shr rdx, 11
    mov r9, rdx
    imul rdx, rdx, 1000000000
    sub r11, rdx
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
.product:
    mov rax, [r10]
    imul rax, [r11]
    add r10, 8
    sub r11, 8
    add rbp, rax
    dec rdx
    jnz .product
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

# v's n limbs times x taken from u's: what is still to take from u's next one.
[*, u:ptr:rdi, v:ptr:rsi, n:int:rcx | x:int:r8] -> [* | more:int:r9]
:asm __big_mulsub_row {
    ; as __big_mul_row, the product (in r11) taken from the limb at u
    xor r9d, r9d                   ; the carry (with the borrow)
    mov r10, 0x44b82fa09b5a53
    test rcx, rcx
    jle .done
.limb:
    mov r11, [rsi]
    imul r11, r8
    add r11, r9
    mov rax, r11
    shr rax, 9
    mul r10
    shr rdx, 11
    mov r9, rdx
    imul rdx, rdx, 1000000000
    sub r11, rdx
    mov rax, [rdi]
    sub rax, r11
    sbb rdx, rdx                   ; (-1 where it was less, without a jump)
    sub r9, rdx
    and edx, 1000000000
    add rax, rdx
    mov [rdi], rax
    add rsi, 8
    add rdi, 8
    dec rcx
    jnz .limb
.done:
}
;

# |a| + |b|, with the sign given.
[*, a:ptr, b:ptr | neg:bool] -> [* | big:ptr]
word __big_add_mag
    let a b neg in
        a 8 + @ b 8 + @ < if b a neg __big_add_mag ret end
        a 8 + @ 1 + neg __big_new
        dup 16 + a 16 + a 8 + @ b 16 + b 8 + @ __big_add_row
        __big_norm
    end
end

# |a| - |b| (|a| >= |b|), with the sign given.
[*, a:ptr, b:ptr | neg:bool] -> [* | big:ptr]
word __big_sub_mag
    let a b neg in
        a 8 + @ neg __big_new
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
const __BIG_HALVES 40

# Adds the product of the la limbs at a and the lb limbs at b (la >= lb) to
# the limbs at r: la + lb + 1 of them, all 0 before (the last one 0 after
# too).
[*, r:ptr, a:ptr, la:int, b:ptr | lb:int] -> [*]
word __big_mul_limbs
    let r a la b lb in
        lb __BIG_HALVES < if
            lb 0 > if r a la b lb __big_mul_columns end
            ret
        end
        la 1 + 2 / lb >= if r a la b lb __big_mul_parts ret end
        r a la b lb __big_mul_halves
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
            sb b h b h cells + lb h - __big_add_row
            mid h 2 * 3 + cells memzero
            mid sa h 1 + sb h 1 + __big_mul_limbs
            mid mid h 2 * 2 + r h 2 * __big_sub_row
            mid mid h 2 * 2 + r h 2 * cells + la lb + h 2 * - __big_sub_row
            r h cells + dup la lb + h - mid h 2 * 2 + la lb + h - min __big_add_row
        end
        sa hfree
    end
end

[*, a:ptr | b:ptr] -> [* | own big:ptr]
word big_mul
    2dup 8 + @ swap 8 + @ > if swap end
    let a b in
        a 8 + @ b 8 + @
        let la lb in
            la lb + 1 + a @ b @ != __big_new
            let r in
                lb if r 16 + a 16 + la b 16 + lb __big_mul_limbs end
                r __big_norm
            end
        end
    end
end

# |a| divided by d (0 < d < 10^9): the quotient (not negative) and the
# remainder.
[*, a:ptr | d:int] -> [*, q:ptr | rem:int]
word __big_divmod_small
    let a d in
        a 8 + @ dup 0 __big_new 0
        let n q rem in
            while n 0 > do
                -1 n+!
                rem __BIG_BASE * a 16 + n 8 * + @ +
                dup d / q 16 + n 8 * + swap !
                d % rem!
            end
            q __big_norm rem
        end
    end
end

# dst's n+1 limbs: src's n limbs times d (d < 10^9).
[*, src:ptr, n:int, dst:ptr | d:int] -> [*]
word __big_scale
    let src n dst d in
        dst n 1 + 8 * memzero
        dst src n d __big_mul_row
    end
end

# |a| divided by |b| (b of 2 limbs or more, |a| >= |b|): the quotient and
# the remainder, neither negative (Knuth's algorithm D).
[*, a:ptr | b:ptr] -> [*, q:ptr | r:ptr]
word __big_divmod_mag
    let a b in
        b 8 + @ a 8 + @
        let n la in
            # (scaled so the divisor's top limb is at least half the base)
            __BIG_BASE b 16 + n 1 - 8 * + @ 1 + /
            la 1 + 8 * halloc n 1 + 8 * halloc la n - 1 + 0 __big_new
            let d u v q in
                a 16 + la u d __big_scale
                b 16 + n v d __big_scale
                v n 1 - 8 * + @ v n 2 - 8 * + @ la n - 1 +
                let vt vs j in
                    while j 0 > do
                        -1 j+!
                        u j n + 8 * + @ __BIG_BASE * u j n + 1 - 8 * + @ +
                        dup vt / swap vt %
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
                            u j n + 8 * + @ swap -
                            dup 0 < if
                                # (one too many: the divisor added back)
                                -1 qh+!
                                0 0
                                let t c2 k in
                                    while k n < do
                                        u k j + 8 * + @ v k 8 * + @ + c2 +
                                        dup __BIG_BASE >= if __BIG_BASE - 1 c2! else 0 c2! end
                                        u k j + 8 * + swap !
                                        1 k+!
                                    end
                                    u j n + 8 * + t c2 + !
                                end
                            else
                                u j n + 8 * + swap !
                            end
                            q 16 + j 8 * + qh !
                        end
                    end
                end
                # (the remainder: what is left of u, scaled back)
                n 0 __big_new
                let r in
                    r 16 + u n 8 * memcpy 2drop
                    r __big_norm d __big_divmod_small drop
                    r big_free
                end
                u hfree v hfree
                q __big_norm swap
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
        1 big_from_int b big_copy
        let r_ x in
            while e 0 > do
                e 1 band if r_ x big_mul r_ big_free r_! end
                e 1 shr e!
                e 0 > if x x big_mul x big_free x! end
            end
            x big_free r_
        end
    end
end
