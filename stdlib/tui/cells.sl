# tui/cells - what tui.sl and vt.sl do with many cells at a time
#
# A cell is a code point, or with its bit 31 set a cluster's number, in the low
# half (0: the right half of a wide character), and an attribute in the high one.
# Not for programs: the words are these two files' own.

import ../stdlib.sl

# n cells set to one value.
[*, p:ptr:rdi, n:int:rcx | cell:int:rax] -> [*]
:asm _cells! {
    test rcx, rcx
    jle .done
    movq xmm0, rax
    punpcklqdq xmm0, xmm0
    test rcx, 1
    jz .even
    mov [rdi], rax
    add rdi, 8
.even:
    shr rcx, 1
    jz .done
    test rcx, 1
    jz .four
    movdqu [rdi], xmm0
    add rdi, 16
.four:
    shr rcx, 1
    jz .done
.loop:
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm0
    add rdi, 32
    dec rcx
    jnz .loop
.done:
}
;

# All of the n cells, one or-ed with the other.
[*, cells_:ptr:rdi | n:int:rcx] -> [* | bits:int:rax]
:asm _cells_or {
    pxor xmm0, xmm0
    sub rcx, 4
    jl .rest
.four:
    movdqu xmm1, [rdi]
    movdqu xmm2, [rdi + 16]
    por xmm0, xmm1
    por xmm0, xmm2
    add rdi, 32
    sub rcx, 4
    jge .four
.rest:
    movdqa xmm1, xmm0
    punpckhqdq xmm1, xmm1
    por xmm0, xmm1
    movq rax, xmm0
    add rcx, 4
    jz .done
.one:
    or rax, [rdi]
    add rdi, 8
    dec rcx
    jnz .one
.done:
}
;

# How many of the n cells come before the first with another attribute.
[*, cells_:ptr:rdi, n:int:rcx | attr:int:rdx] -> [* | k:int:rax]
:asm _cells_same_attr {
    xor eax, eax
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
.four:
    lea r8, [rax + 4]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rdi + rax * 8]
    movdqu xmm1, [rdi + rax * 8 + 16]
    shufps xmm0, xmm1, 0xdd     ; (the high halves)
    pcmpeqd xmm0, xmm3
    movmskps r9d, xmm0
    cmp r9d, 15
    jne .one
    mov rax, r8
    jmp .four
.one:
    cmp rax, rcx
    jge .done
    cmp [rdi + rax * 8 + 4], edx
    jne .done
    inc rax
    jmp .one
.done:
}
;

# How many of the n cells come before the first that is not the same in both.
[*, a:ptr:rdi, b:ptr:rsi | n:int:rcx] -> [* | k:int:rax]
:asm _cells_same {
    xor eax, eax
.four:
    lea r8, [rax + 4]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rdi + rax * 8]
    movdqu xmm1, [rdi + rax * 8 + 16]
    movdqu xmm2, [rsi + rax * 8]
    movdqu xmm3, [rsi + rax * 8 + 16]
    pcmpeqd xmm0, xmm2
    pcmpeqd xmm1, xmm3
    pand xmm0, xmm1
    pmovmskb r9d, xmm0
    cmp r9d, 0xffff
    jne .one
    mov rax, r8
    jmp .four
.one:
    cmp rax, rcx
    jge .done
    mov r8, [rdi + rax * 8]
    cmp r8, [rsi + rax * 8]
    jne .done
    inc rax
    jmp .one
.done:
}
;

# The n printable ASCII characters at from as cells of an attribute (which is in the
# high half).
[*, to:ptr:rdi, from:ptr:rsi, n:int:rcx | attr:int:rdx] -> [*]
:asm _cells_ascii {
    movq xmm3, rdx
    punpcklqdq xmm3, xmm3
    pxor xmm4, xmm4
    sub rcx, 8
    jl .rest
.eight:
    movq xmm0, [rsi]
    punpcklbw xmm0, xmm4
    movdqa xmm1, xmm0
    punpcklwd xmm0, xmm4
    punpckhwd xmm1, xmm4
    movdqa xmm2, xmm0
    punpckldq xmm0, xmm4
    punpckhdq xmm2, xmm4
    por xmm0, xmm3
    por xmm2, xmm3
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm2
    movdqa xmm2, xmm1
    punpckldq xmm1, xmm4
    punpckhdq xmm2, xmm4
    por xmm1, xmm3
    por xmm2, xmm3
    movdqu [rdi + 32], xmm1
    movdqu [rdi + 48], xmm2
    add rsi, 8
    add rdi, 64
    sub rcx, 8
    jge .eight
.rest:
    add rcx, 8
    jz .done
.one:
    movzx eax, byte [rsi]
    or rax, rdx
    mov [rdi], rax
    inc rsi
    add rdi, 8
    dec rcx
    jnz .one
.done:
}
;

# How many printable ASCII characters the n bytes start with.
[*, from:ptr:rsi | n:int:rcx] -> [* | k:int:rax]
:asm _cells_ascii_len {
    xor eax, eax
    mov r8, 0x1f1f1f1f1f1f1f1f
    movq xmm5, r8
    punpcklqdq xmm5, xmm5
    mov r8, 0x7f7f7f7f7f7f7f7f
    movq xmm6, r8
    punpcklqdq xmm6, xmm6
.more:
    lea r8, [rax + 16]
    cmp r8, rcx
    jg .eight
    movdqu xmm0, [rsi + rax]
    movdqa xmm1, xmm0
    pcmpgtb xmm1, xmm5          ; (signed: 128 and up are below 32)
    movdqa xmm2, xmm6
    pcmpgtb xmm2, xmm0
    pand xmm1, xmm2
    pmovmskb r9d, xmm1
    xor r9d, 0xffff
    jnz .found
    mov rax, r8
    jmp .more
.eight:
    lea r8, [rax + 8]
    cmp r8, rcx
    jg .one
    movq xmm0, [rsi + rax]
    movdqa xmm1, xmm0
    pcmpgtb xmm1, xmm5
    movdqa xmm2, xmm6
    pcmpgtb xmm2, xmm0
    pand xmm1, xmm2
    pmovmskb r9d, xmm1
    xor r9d, 0xff
    jnz .found
    mov rax, r8
.one:
    cmp rax, rcx
    jge .done
    movzx r8d, byte [rsi + rax]
    sub r8d, 32
    cmp r8d, 94
    ja .done
    inc rax
    jmp .one
.found:
    bsf r9d, r9d
    add rax, r9
.done:
}
;

# The characters of n cells as UTF-8 (4 bytes each at most; nothing for the right
# half of a wide one), up to a cluster or a number that is no character: the cells
# it took, and the end.
[*, to:ptr:rdi, cells_:ptr:rsi | n:int:rcx] -> [*, k:int:rax | end:ptr:rdi]
:asm _cells_utf8 {
    xor eax, eax
    mov edx, 0xffffff80
    movd xmm5, edx
    pshufd xmm5, xmm5, 0
    pxor xmm6, xmm6
.next:
    lea r8, [rax + 8]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rsi + rax * 8]
    movdqu xmm1, [rsi + rax * 8 + 16]
    shufps xmm0, xmm1, 0x88     ; (the low halves)
    movdqu xmm1, [rsi + rax * 8 + 32]
    movdqu xmm2, [rsi + rax * 8 + 48]
    shufps xmm1, xmm2, 0x88
    movdqa xmm2, xmm0
    por xmm2, xmm1
    pand xmm2, xmm5
    pcmpeqd xmm2, xmm6
    packssdw xmm0, xmm1
    packuswb xmm0, xmm0
    movdqa xmm1, xmm0
    pcmpeqb xmm1, xmm6
    pandn xmm1, xmm2            ; (all ASCII, and no 0)
    pmovmskb edx, xmm1
    cmp edx, 0xffff
    jne .one
    movq [rdi], xmm0
    add rdi, 8
    mov rax, r8
    jmp .next
.one:
    cmp rax, rcx
    jge .done
    mov edx, [rsi + rax * 8]
    cmp edx, 128
    jae .more
    mov [rdi], dl
    cmp edx, 1
    sbb rdi, -1                 ; (a 0 takes no byte)
    inc rax
    test al, 7
    jnz .one
    jmp .next
.more:
    test edx, edx
    js .done
    mov r9d, edx
    and r9d, 63
    or r9d, 128                 ; the last byte
    cmp edx, 0x800
    jae .three
    shr edx, 6
    or edx, 0xc0
    mov [rdi], dl
    mov [rdi + 1], r9b
    add rdi, 2
    inc rax
    jmp .one
.three:
    lea r10d, [rdx - 0xd800]
    cmp r10d, 0x800
    jb .done                    ; (no character)
    mov r10d, edx
    shr r10d, 6
    and r10d, 63
    or r10d, 128
    cmp edx, 0x10000
    jae .long
    shr edx, 12
    or edx, 0xe0
    mov [rdi], dl
    mov [rdi + 1], r10b
    mov [rdi + 2], r9b
    add rdi, 3
    inc rax
    jmp .one
.long:
    cmp edx, 0x10ffff
    ja .done
    mov r11d, edx
    shr r11d, 12
    and r11d, 63
    or r11d, 128
    shr edx, 18
    or edx, 0xf0
    mov [rdi], dl
    mov [rdi + 1], r11b
    mov [rdi + 2], r10b
    mov [rdi + 3], r9b
    add rdi, 4
    inc rax
    jmp .one
.done:
}
;
