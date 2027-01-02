# bitset - a fixed-size set of small integers, one bit each
#
#   1000 bitset_new          # room for 0 .. 999
#   42 bitset_add
#   dup 42 bitset_contains? ...   # 1
#   dup bitset_count ...     # 1
#   bitset_free
#
# Layout: [bs + 0] the number of bits, [bs + 8] the bits, 64 to a cell
# (bit i is bit i % 64 of cell i / 64).  Indexes outside 0 .. n - 1 are
# ignored by the setters and read as 0.

import stdlib.sl
import hma.sl
import arr.sl
import math.sl
import lang/quot.sl

# A set of the numbers 0 .. n - 1, all clear (free it with bitset_free).
[* | n:int] -> [* | own bs:ptr]
word bitset_new
    0 max dup 63 + 64 / 1 + cells halloc
    dup 2 pick 63 + 64 / 1 + cells memzero
    dup rot !
end
must-use

[* | own bs:ptr] -> [*]
word bitset_free hfree end

# The number of bits (the n it was made with).
[* | bs:ptr] -> [* | n:int]
word bitset_len @ end

[* | bs:ptr] -> [* | cells:int]
word __bitset_cells @ 63 + 64 / end

# The cell holding bit i and the bit's mask.
[*, bs:ptr | i:int] -> [*, cell_addr:ptr | mask:int]
word __bitset_at
    dup 6 shr 1 + cells rot + swap 63 band 1 swap shl
end

[*, bs:ptr | i:int] -> [* | bool]
word __bitset_in? swap @ u< end

# Adds i.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_add
    2dup __bitset_in? if over swap __bitset_at over @ bor ! else drop end
end

# Removes i.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_remove
    2dup __bitset_in? if over swap __bitset_at bnot over @ band ! else drop end
end

# Adds i when it is not there, else removes it.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_toggle
    2dup __bitset_in? if over swap __bitset_at over @ bxor ! else drop end
end

# 1 when i is in the set.
[*, bs:ptr | i:int] -> [* | bool]
word bitset_contains?
    2dup __bitset_in? if __bitset_at swap @ band 0 != else 2drop 0 end
end

# How many numbers are in the set.
[* | bs:ptr:rdi] -> [* | n:int:rax]
:asm bitset_count {
    ; two cells at a time: the bits of each two, four and eight added up side by
    ; side, then those of the eight bytes (xmm5)
    mov rcx, [rdi]
    add rcx, 63
    shr rcx, 6
    pxor xmm5, xmm5
    pxor xmm6, xmm6
    mov eax, 0x55555555
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
    mov eax, 0x33333333
    movd xmm3, eax
    pshufd xmm3, xmm3, 0
    mov eax, 0x0f0f0f0f
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
.two:
    add rdi, 16
    sub rcx, 2
    jl .rest
    movdqu xmm0, [rdi - 8]
.add:
    movdqa xmm1, xmm0
    psrlq xmm1, 1
    pand xmm1, xmm2
    psubb xmm0, xmm1
    movdqa xmm1, xmm0
    psrlq xmm1, 2
    pand xmm0, xmm3
    pand xmm1, xmm3
    paddb xmm0, xmm1
    movdqa xmm1, xmm0
    psrlq xmm1, 4
    paddb xmm0, xmm1
    pand xmm0, xmm4
    psadbw xmm0, xmm6
    paddq xmm5, xmm0
    jmp .two
.rest:
    cmp rcx, -1
    jne .done
    movq xmm0, [rdi - 8]           ; (the last cell of an odd number)
    jmp .add
.done:
    pshufd xmm0, xmm5, 0xee
    paddq xmm0, xmm5
    movq rax, xmm0
}
;

# Removes every number.
[* | bs:ptr] -> [* | bs:ptr]
word bitset_clear_all
    dup 8 + over __bitset_cells cells memzero
end

# The smallest number in the set at or above from, or -1.
[*, bs:ptr:rdi | from:int:rsi] -> [* | i:int:rax]
:asm bitset_next {
    xor eax, eax
    test rsi, rsi
    cmovs rsi, rax
    mov rdx, [rdi]
    cmp rsi, rdx
    jge .none
    ; the bits of its cell from it on, then the cells after it
    mov rcx, rsi
    shr rcx, 6
    lea rdi, [rdi + rcx*8 + 8]
    mov rax, [rdi]
    mov rcx, rsi
    shr rax, cl
    test rax, rax
    jnz .found
    and rsi, -64
.next:
    add rsi, 64
    cmp rsi, rdx
    jge .none
    add rdi, 8
    mov rax, [rdi]
    test rax, rax
    jz .next
.found:
    bsf rax, rax
    add rax, rsi
    jmp .done
.none:
    mov rax, -1
.done:
}
;

# How many cells both have.
[*, a:ptr | b:ptr] -> [* | n:int]
word __bitset_shared __bitset_cells swap __bitset_cells min end

# The first n cells of a, each with the bits of b's too: two at a time, from the last on.
[*, a:ptr:rdi, b:ptr:rsi | n:int:rcx] -> [* | a:ptr:rdi]
:asm __bitset_or {
    jmp .check
.two:
    movdqu xmm0, [rdi + rcx*8 + 8]
    movdqu xmm1, [rsi + rcx*8 + 8]
    por xmm0, xmm1
    movdqu [rdi + rcx*8 + 8], xmm0
.check:
    sub rcx, 2
    jge .two
    cmp rcx, -1
    jne .done
    movq xmm0, [rdi + 8]           ; (the first cell of an odd number)
    movq xmm1, [rsi + 8]
    por xmm0, xmm1
    movq [rdi + 8], xmm0
.done:
}
;

# As __bitset_or, each cell with the bits it has with b's.
[*, a:ptr:rdi, b:ptr:rsi | n:int:rcx] -> [* | a:ptr:rdi]
:asm __bitset_and {
    jmp .check
.two:
    movdqu xmm0, [rdi + rcx*8 + 8]
    movdqu xmm1, [rsi + rcx*8 + 8]
    pand xmm0, xmm1
    movdqu [rdi + rcx*8 + 8], xmm0
.check:
    sub rcx, 2
    jge .two
    cmp rcx, -1
    jne .done
    movq xmm0, [rdi + 8]           ; (the first cell of an odd number)
    movq xmm1, [rsi + 8]
    pand xmm0, xmm1
    movq [rdi + 8], xmm0
.done:
}
;

# As __bitset_or, each cell without the bits of b's.
[*, a:ptr:rdi, b:ptr:rsi | n:int:rcx] -> [* | a:ptr:rdi]
:asm __bitset_andnot {
    jmp .check
.two:
    movdqu xmm0, [rdi + rcx*8 + 8]
    movdqu xmm1, [rsi + rcx*8 + 8]
    pandn xmm1, xmm0
    movdqa xmm0, xmm1
    movdqu [rdi + rcx*8 + 8], xmm0
.check:
    sub rcx, 2
    jge .two
    cmp rcx, -1
    jne .done
    movq xmm0, [rdi + 8]           ; (the first cell of an odd number)
    movq xmm1, [rsi + 8]
    pandn xmm1, xmm0
    movdqa xmm0, xmm1
    movq [rdi + 8], xmm0
.done:
}
;

# Clears the bits of the last cell that are past the set's numbers: a larger set may have put some there.
[* | bs:ptr] -> [*]
word __bitset_trim
    dup @ 63 band dup if 1 swap shl 1 - over __bitset_cells cells rot + swap over @ band ! else 2drop end
end

# Clears a's cells past those of b, which is smaller.
[*, a:ptr | b:ptr] -> [*]
word __bitset_cut
    let a b in
        b __bitset_cells let n in a n 1 + cells + a __bitset_cells n - cells memzero end
    end
end

# Adds every number of b to a, but for those a has no room for.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_union
    over @ over @ < if 2dup __bitset_shared __bitset_or dup __bitset_trim ret end
    2dup __bitset_shared __bitset_or
end

# Keeps in a only the numbers b has too.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_intersect
    over @ over @ > if 2dup __bitset_cut end
    2dup __bitset_shared __bitset_and
end

# Removes from a every number of b.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_subtract 2dup __bitset_shared __bitset_andnot end
