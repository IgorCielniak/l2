# web/spans - how far a text goes before a byte of another kind: what html.sl, http_head.sl
# and others here look for in every text.  A program has no use for it alone.
#
# The words read no byte beyond the text, but for some in the same 16 or the same page.

import ../stdlib.sl

# How many bytes at the start of the text are in the set: bit c of the 128 in low and high
# says that c is (none from 128 on is).
[*, text:ptr:rdi, len:int:rcx, low:int:rsi | high:int:rdx] -> [* | n:int:rax]
:asm _span {
    xor eax, eax
    test rcx, rcx
    jle .done
.next:
    movzx r8d, byte [rdi + rax]
    test r8b, r8b
    js .done
    mov r9, rsi
    test r8b, 64
    cmovnz r9, rdx
    bt r9, r8              ; (of r8 the low 6 bits count)
    jnc .done
    inc rax
    cmp rax, rcx
    jb .next
.done:
}
;

# How many bytes at the start of the text are letters or -, as most names of headers have.
[*, text:ptr:rdi | len:int:rcx] -> [* | n:int:rax]
:asm _span_letters {
    ; 16 at a time: xmm1 holds 32s, xmm2 what makes 'a' -128, xmm3 what 'z' is then, xmm4 -s; r9d a
    ; bit for each that is neither
    xor eax, eax
    test rcx, rcx
    jle .done
    mov edx, 0x20202020
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    mov edx, 0x1f1f1f1f
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x99999999
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
    mov edx, 0x2d2d2d2d
    movd xmm4, edx
    pshufd xmm4, xmm4, 0
.block:
    lea r8, [rdi + rax]
    mov rdx, rcx
    sub rdx, rax
    cmp rdx, 16
    jae .load
    mov r9d, r8d
    and r9d, 4095
    cmp r9d, 4080
    ja .done               ; (the next page may not be there: what is left is not looked at)
.load:
    movdqu xmm0, [r8]
    movdqa xmm5, xmm0
    por xmm5, xmm1
    paddb xmm5, xmm2
    pcmpgtb xmm5, xmm3
    pcmpeqb xmm0, xmm4
    pandn xmm0, xmm5       ; no -, and more than z
    pmovmskb r9d, xmm0
    test r9d, r9d
    jnz .found
    add rax, 16
    cmp rax, rcx
    jb .block
    mov rax, rcx
    jmp .done
.found:
    bsf r9d, r9d
    add rax, r9
    cmp rax, rcx
    cmova rax, rcx
.done:
}
;

# How many bytes at the start of the text are no control characters, but for tabs.
[*, text:ptr:rdi | len:int:rcx] -> [* | n:int:rax]
:asm _span_value {
    ; 16 at a time: xmm1 holds 31s, xmm2 tabs, xmm3 127s; r9d a bit for each that ends it
    xor eax, eax
    test rcx, rcx
    jle .done
    mov edx, 0x1f1f1f1f
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    mov edx, 0x09090909
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x7f7f7f7f
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
.block:
    lea r8, [rdi + rax]
    mov rdx, rcx
    sub rdx, rax
    cmp rdx, 16
    jae .load
    mov r9d, r8d
    and r9d, 4095
    cmp r9d, 4080
    ja .byte               ; (the next page may not be there)
.load:
    movdqu xmm0, [r8]
    movdqa xmm4, xmm0
    pminub xmm4, xmm1
    pcmpeqb xmm4, xmm0     ; at most 31,
    movdqa xmm5, xmm0
    pcmpeqb xmm5, xmm2
    pandn xmm5, xmm4       ; and no tab
    pcmpeqb xmm0, xmm3
    por xmm5, xmm0
    pmovmskb r9d, xmm5
    test r9d, r9d
    jnz .found
    add rax, 16
    cmp rax, rcx
    jb .block
    mov rax, rcx
    jmp .done
.found:
    bsf r9d, r9d
    add rax, r9
    cmp rax, rcx
    cmova rax, rcx
    jmp .done
.byte:
    movzx edx, byte [rdi + rax]
    cmp edx, 127
    je .done
    cmp edx, 9
    je .one
    cmp edx, 32
    jb .done
.one:
    inc rax
    cmp rax, rcx
    jb .byte
.done:
}
;

# Copies the text, its & < > " and ' as names of characters, as far as there is room: where the
# copy ends, and how many bytes are left (0: that was all).  `limit` is 24 bytes before the end
# of the room.
[*, to:ptr:rdi, text:ptr:rsi, len:int:rcx | limit:ptr:rdx] -> [*, end_:ptr:rdi | left:int:rcx]
:asm _escape_into {
    ; 16 at a time: xmm1 holds 1s, xmm2 0x27s (& with its bit 0), xmm3 2s, xmm4 0x3es (< with
    ; its bit 1), xmm5 0x22s
    test rcx, rcx
    jle .none
    mov eax, 0x01010101
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    mov eax, 0x27272727
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
    movdqa xmm3, xmm1
    paddb xmm3, xmm1
    mov eax, 0x3e3e3e3e
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    mov eax, 0x22222222
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
.block:
    cmp rdi, rdx
    ja .done
    cmp rcx, 16
    jae .load
    mov eax, esi
    and eax, 4095
    cmp eax, 4080
    ja .byte               ; (the next page may not be there)
.load:
    movdqu xmm0, [rsi]
    movdqu [rdi], xmm0
    movdqa xmm6, xmm0
    por xmm6, xmm1
    pcmpeqb xmm6, xmm2
    movdqa xmm7, xmm0
    por xmm7, xmm3
    pcmpeqb xmm7, xmm4
    por xmm6, xmm7
    pcmpeqb xmm0, xmm5
    por xmm6, xmm0
    pmovmskb eax, xmm6
    test eax, eax
    jnz .special
    cmp rcx, 16
    jbe .rest
    add rsi, 16
    add rdi, 16
    sub rcx, 16
    jmp .block
.rest:
    add rdi, rcx
.none:
    xor ecx, ecx
    jmp .done
.special:
    bsf eax, eax
    cmp rax, rcx
    jae .rest
    add rsi, rax
    add rdi, rax
    sub rcx, rax
    movzx eax, byte [rsi]
.name:
    ; (at most 15 bytes behind the limit, and 8 are written)
    cmp eax, 0x3c
    je .less
    cmp eax, 0x3e
    je .more
    cmp eax, 0x26
    je .and
    cmp eax, 0x22
    je .quote
    mov rax, 0x3b39332326       ; &#39;
    mov r8d, 5
    jmp .put
.less:
    mov eax, 0x3b746c26         ; &lt;
    mov r8d, 4
    jmp .put
.more:
    mov eax, 0x3b746726         ; &gt;
    mov r8d, 4
    jmp .put
.and:
    mov rax, 0x3b706d6126       ; &amp;
    mov r8d, 5
    jmp .put
.quote:
    mov rax, 0x3b746f757126     ; &quot;
    mov r8d, 6
.put:
    mov [rdi], rax
    add rdi, r8
    inc rsi
    dec rcx
    jnz .block
    jmp .done
.byte:
    movzx eax, byte [rsi]
    mov r8d, eax
    or r8d, 1
    cmp r8d, 0x27
    je .name
    mov r8d, eax
    or r8d, 2
    cmp r8d, 0x3e
    je .name
    cmp eax, 0x22
    je .name
    mov [rdi], al
    inc rdi
    inc rsi
    dec rcx
    jnz .block
.done:
}
;
