# encoding - hexadecimal, base32, base64, percent-encoding and LEB128
#
#   "hi!" to_hex 2dup puts str_free                # 686921
#   "aGkh" base64_decode drop 2dup puts str_free    # hi!
#   "a b&c" url_encode 2dup puts str_free          # a%20b%26c
#   64 strbuf_new 300 strbuf_append_uleb           # the bytes ac 02
#
# The words that make a string return a new one: free it with str_free.
# The decoders return ok 0 for text that is not in their form, with the
# string holding what was decoded before the error.

import stdlib.sl
import strbuf.sl
import hma.sl
import blk.sl

# The string written at a (a block of halloc's with room for a byte more) up to
# end.  What a large block has over is given back.
[*, own a:ptr | end:ptr] -> [*, own addr:ptr | len:int]
word __enc_made
    dup 0 u8!
    over - let a n in
        n blk_big? if a n 1 + hrealloc a! end
        a n
    end
end

# Writes the len bytes at src as 2*len lowercase hexadecimal digits at dst
# and leaves that string.
[*, src:ptr:rsi, len:int:rcx | dst:ptr:rdi] -> [*, dst2:ptr:r9 | hex_len:int:r8]
:asm hex_encode {
    ; rsi and rdi the places, rcx the bytes left (less 16 in the loop): 16
    ; bytes at a time, split into nibbles; xmm4 '0', xmm5 15, xmm6 9, xmm7 39
    mov r9, rdi
    lea r8, [rcx + rcx]
    sub rcx, 16
    jl .tail
    mov eax, 0x0f0f0f0f
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x09090909
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0x27272727
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    mov eax, 0x30303030
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
.block:
    movdqu xmm0, [rsi]
    movdqa xmm1, xmm0
    psrlw xmm0, 4
    pand xmm0, xmm5                ; the high nibbles
    pand xmm1, xmm5                ; the low ones
    movdqa xmm2, xmm0
    punpcklbw xmm0, xmm1
    punpckhbw xmm2, xmm1
    movdqa xmm1, xmm0
    movdqa xmm3, xmm2
    pcmpgtb xmm1, xmm6             ; over 9: 39 more ('a' - '0' - 10)
    pcmpgtb xmm3, xmm6
    pand xmm1, xmm7
    pand xmm3, xmm7
    paddb xmm0, xmm4
    paddb xmm2, xmm4
    paddb xmm0, xmm1
    paddb xmm2, xmm3
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm2
    add rsi, 16
    add rdi, 32
    sub rcx, 16
    jge .block
.tail:
    add rcx, 16
    jle .done
.loop:
    movzx eax, byte [rsi]
    mov edx, eax
    shr eax, 4             ; high nibble
    and edx, 15            ; low nibble
    cmp eax, 10
    jb .high_digit
    add eax, 39            ; 'a' - '0' - 10
.high_digit:
    add eax, 48
    mov [rdi], al
    cmp edx, 10
    jb .low_digit
    add edx, 39
.low_digit:
    add edx, 48
    mov [rdi + 1], dl
    inc rsi
    add rdi, 2
    dec rcx
    jnz .loop
.done:
}
;

# Writes the bytes the len hexadecimal digits at src stand for (either
# case) at dst: n bytes, and ok 1; ok 0 for an odd len or a byte that is
# not a digit (n then counts the bytes written before it).
[*, src:ptr:rsi, len:int:rcx | dst:ptr:rdi] -> [*, dst2:ptr:r9, n:int:r8 | ok:bool:rax]
:asm hex_decode {
    mov r9, rdi
    mov r10, rcx
    sub rcx, 16
    jl .tail
    mov eax, 0x30303030
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    mov eax, 0x09090909
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x20202020
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0x61616161
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    mov eax, 0x05050505
    movd xmm8, eax
    pshufd xmm8, xmm8, 0
    mov eax, 0x0a0a0a0a
    movd xmm9, eax
    pshufd xmm9, xmm9, 0
    mov eax, 0x00ff00ff
    movd xmm10, eax
    pshufd xmm10, xmm10, 0
.block:
    movdqu xmm0, [rsi]
    movdqa xmm1, xmm0
    psubb xmm0, xmm4               ; as a digit
    por xmm1, xmm6
    psubb xmm1, xmm7               ; as a letter
    movdqa xmm2, xmm0
    pminub xmm2, xmm5
    pcmpeqb xmm2, xmm0             ; 9 or less: a digit
    movdqa xmm3, xmm1
    pminub xmm3, xmm8
    pcmpeqb xmm3, xmm1             ; 5 or less: a letter
    paddb xmm1, xmm9
    pand xmm0, xmm2
    pand xmm1, xmm3
    por xmm2, xmm3
    pmovmskb eax, xmm2
    cmp eax, 65535
    jne .tail                      ; a byte that is none: found below
    por xmm0, xmm1                 ; the digits' values
    movdqa xmm1, xmm0
    psllw xmm0, 4
    psrlw xmm1, 8
    por xmm0, xmm1
    pand xmm0, xmm10
    packuswb xmm0, xmm0
    movq [rdi], xmm0
    add rsi, 16
    add rdi, 8
    sub rcx, 16
    jge .block
.tail:
    add rcx, 14
    jl .end
.loop:
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + 1]
    lea r8d, [rax - 48]
    cmp r8d, 10
    jb .high
    or eax, 32
    lea r8d, [rax - 97]
    cmp r8d, 6
    jae .bad
    add r8d, 10
.high:
    shl r8d, 4
    lea eax, [rdx - 48]
    cmp eax, 10
    jb .low
    or edx, 32
    lea eax, [rdx - 97]
    cmp eax, 6
    jae .bad
    add eax, 10
.low:
    or eax, r8d
    mov [rdi], al
    add rsi, 2
    inc rdi
    sub rcx, 2
    jge .loop
.end:
    mov rax, r10
    not eax
    and eax, 1                     ; an even count
    jmp .done
.bad:
    xor eax, eax
.done:
    mov r8, rdi
    sub r8, r9
}
;

# The bytes as lowercase hexadecimal digits, a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word to_hex
    dup 2 * 1 + 1 max halloc let to in to hex_encode over + __enc_made end
end

# The bytes the hexadecimal digits stand for, a new string (to be freed when
# ok is 0 too: it has the bytes before the fault).
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word from_hex
    dup 2 / 1 + 1 max halloc hex_decode let ok in over + __enc_made ok end
end

# Writes the len bytes at src in base64 at dst, with the URL alphabet and
# no padding when url is nonzero; the address after the text.
[*, dst:ptr:rdi, src:ptr:rsi, len:int:rcx | url:int:r8] -> [* | end:ptr:rax]
:asm __b64_put {
    ; what to add to 62 and 63 for their digits
    mov r9d, -19                   ; '+' - 62
    mov r10d, -16                  ; '/' - 63
    test r8, r8
    jz .alphabet
    mov r9d, -17                   ; '-' - 62
    mov r10d, 32                   ; '_' - 63
.alphabet:
    sub rcx, 13
    jl .tail
    ; 12 bytes a turn (the last load reads one more), 16 digits
    mov eax, 0x0000003f
    movd xmm8, eax
    pshufd xmm8, xmm8, 0
    mov eax, 0x00003f00
    movd xmm9, eax
    pshufd xmm9, xmm9, 0
    mov eax, 0x003f0000
    movd xmm10, eax
    pshufd xmm10, xmm10, 0
    mov eax, 0x3f000000
    movd xmm11, eax
    pshufd xmm11, xmm11, 0
    mov eax, 0x19191919
    movd xmm12, eax
    pshufd xmm12, xmm12, 0
    mov eax, 0x33333333
    movd xmm13, eax
    pshufd xmm13, xmm13, 0
    mov eax, 0x41414141
    movd xmm14, eax
    pshufd xmm14, xmm14, 0
    mov eax, 0x3d3d3d3d
    movd xmm15, eax
    pshufd xmm15, xmm15, 0
    mov eax, 0x06060606
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0xb5b5b5b5
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
.block:
    mov eax, [rsi]
    mov edx, [rsi + 3]
    bswap eax
    bswap edx
    movd xmm0, eax
    movd xmm1, edx
    mov eax, [rsi + 6]
    mov edx, [rsi + 9]
    bswap eax
    bswap edx
    movd xmm2, eax
    movd xmm3, edx
    punpckldq xmm0, xmm1
    punpckldq xmm2, xmm3
    punpcklqdq xmm0, xmm2          ; four times 24 bits, each in the top of 32
    movdqa xmm1, xmm0
    movdqa xmm2, xmm0
    movdqa xmm3, xmm0
    psrld xmm0, 26
    psrld xmm1, 12
    pslld xmm2, 2
    pslld xmm3, 16
    pand xmm1, xmm9
    pand xmm2, xmm10
    pand xmm3, xmm11
    por xmm0, xmm1
    por xmm2, xmm3
    por xmm0, xmm2                 ; the 16 values
    movdqa xmm1, xmm0
    movdqa xmm2, xmm0
    movdqa xmm3, xmm0
    pcmpgtb xmm1, xmm12            ; over 25: 'a' - 'Z' - 1 more
    pcmpgtb xmm2, xmm13            ; over 51: 75 less
    pcmpgtb xmm3, xmm15            ; over 61: 62 and 63 apart
    pand xmm1, xmm6
    pand xmm2, xmm7
    pmovmskb eax, xmm3
    paddb xmm1, xmm2
    paddb xmm1, xmm14
    paddb xmm1, xmm0
    movdqu [rdi], xmm1
    test eax, eax
    jnz .marks
.next:
    add rsi, 12
    add rdi, 16
    sub rcx, 12
    jge .block
    jmp .tail
.marks:
    ; the digits of 62 and 63 in the 16 (58 and 59 there): one at a time
    bsf edx, eax
    movzx r11d, byte [rdi + rdx]
    lea r8d, [r9 + 62]
    cmp r11d, 58
    je .mark
    lea r8d, [r10 + 63]
.mark:
    mov [rdi + rdx], r8b
    lea edx, [rax - 1]
    and eax, edx
    jnz .marks
    jmp .next
.tail:
    add rcx, 13
.three:
    ; three bytes, or the last one or two with zeros after them
    test rcx, rcx
    jle .done
    movzx eax, byte [rsi]
    shl eax, 16
    cmp rcx, 1
    je .have
    movzx edx, byte [rsi + 1]
    shl edx, 8
    or eax, edx
    cmp rcx, 2
    je .have
    movzx edx, byte [rsi + 2]
    or eax, edx
.have:
    add rsi, 3
    ; its digits, the last first
    mov r11d, 3
.digit:
    mov edx, eax
    and edx, 63
    shr eax, 6
    lea r8d, [rdx + 65]
    cmp edx, 26
    jb .put
    lea r8d, [rdx + 71]
    cmp edx, 52
    jb .put
    lea r8d, [rdx - 4]
    cmp edx, 62
    jb .put
    lea r8d, [rdx + r9]
    je .put
    lea r8d, [rdx + r10]
.put:
    mov [rdi + r11], r8b
    dec r11d
    jns .digit
    add rdi, 4
    sub rcx, 3
    jge .three
    ; one or two bytes were none: their digits padding, or not there
    cmp r10d, 32
    je .cut
    mov byte [rdi - 1], '='
    cmp rcx, -1
    je .done
    mov byte [rdi - 2], '='
    jmp .done
.cut:
    add rdi, rcx
.done:
    mov rax, rdi
}
;

# The bytes in base64, with = padding unless url (no padding then).
[*, addr:ptr, len:int | url:int] -> [*, addr:ptr | len:int]
word __b64_encode
    let a n url in
        n 2 + 3 / 4 * 1 + 1 max halloc
        dup a n url __b64_put __enc_made
    end
end

# The bytes in base64 (RFC 4648: A-Z a-z 0-9 + /, padded with =), a new
# string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word base64_encode 0 __b64_encode end

# The bytes in base64 with the URL alphabet (- and _ for + and /) and no
# padding, a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word base64url_encode 1 __b64_encode end

# Writes the bytes the base64 text stands for at dst (which has room for 4
# bytes more); the address after them, and ok as base64_decode's.
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*, end:ptr:rdi | ok:bool:rax]
:asm __b64_get {
    sub rcx, 16
    jl .tail
    ; 16 digits a turn, 12 bytes
    mov eax, 0x41414141
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x19191919
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0x20202020
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    mov eax, 0x1a1a1a1a
    movd xmm8, eax
    pshufd xmm8, xmm8, 0
    mov eax, 0x30303030
    movd xmm9, eax
    pshufd xmm9, xmm9, 0
    mov eax, 0x09090909
    movd xmm10, eax
    pshufd xmm10, xmm10, 0
    mov eax, 0x34343434
    movd xmm11, eax
    pshufd xmm11, xmm11, 0
    mov eax, 0x00ff00ff
    movd xmm12, eax
    pshufd xmm12, xmm12, 0
    mov eax, 0x00011000
    movd xmm13, eax
    pshufd xmm13, xmm13, 0
.block:
    movdqu xmm0, [rsi]
    movdqa xmm1, xmm0
    psubb xmm1, xmm5
    movdqa xmm2, xmm1
    pminub xmm2, xmm6
    pcmpeqb xmm2, xmm1             ; A-Z
    pand xmm1, xmm2
    movdqa xmm3, xmm0
    psubb xmm3, xmm5
    psubb xmm3, xmm7
    movdqa xmm4, xmm3
    pminub xmm4, xmm6
    pcmpeqb xmm4, xmm3             ; a-z
    paddb xmm3, xmm8
    pand xmm3, xmm4
    por xmm1, xmm3
    por xmm2, xmm4
    movdqa xmm3, xmm0
    psubb xmm3, xmm9
    movdqa xmm4, xmm3
    pminub xmm4, xmm10
    pcmpeqb xmm4, xmm3             ; 0-9
    paddb xmm3, xmm11
    pand xmm3, xmm4
    por xmm1, xmm3
    por xmm2, xmm4
    pmovmskb eax, xmm2
    xor eax, 65535
    jnz .marks
.values:
    movdqa xmm0, xmm1              ; the pairs of values: 12 bits in a word
    pand xmm0, xmm12
    psllw xmm0, 6
    psrlw xmm1, 8
    por xmm0, xmm1
    pmaddwd xmm0, xmm13            ; the pairs of those: 24 bits
    movq rax, xmm0
    psrldq xmm0, 8
    bswap rax                      ; (the second in the low half)
    mov rdx, rax
    shr rdx, 40
    shr eax, 8
    mov [rdi], edx
    mov [rdi + 3], eax
    movq rax, xmm0
    bswap rax
    mov rdx, rax
    shr rdx, 40
    shr eax, 8
    mov [rdi + 6], edx
    mov [rdi + 9], eax
    add rsi, 16
    add rdi, 12
    sub rcx, 16
    jge .block
    jmp .tail
.marks:
    ; + - / and _ among the 16 (any other: the end, found below)
    sub rsp, 16
    movdqu [rsp], xmm1
.mark:
    bsf edx, eax
    movzx r8d, byte [rsi + rdx]
    mov r9d, 62
    cmp r8d, '+'
    je .is_mark
    cmp r8d, '-'
    je .is_mark
    inc r9d
    cmp r8d, '/'
    je .is_mark
    cmp r8d, '_'
    jne .other
.is_mark:
    mov [rsp + rdx], r9b
    lea edx, [rax - 1]
    and eax, edx
    jnz .mark
    movdqu xmm1, [rsp]
    add rsp, 16
    jmp .values
.other:
    add rsp, 16
.tail:
    ; a digit a turn: r8 the bits read, r9d how many are not written yet
    add rcx, 16
    xor r8d, r8d
    xor r9d, r9d
.digit:
    dec rcx
    js .end
    movzx eax, byte [rsi]
    inc rsi
    lea edx, [rax - 65]
    cmp edx, 26
    jb .value
    lea edx, [rax - 71]
    cmp eax, 97
    jb .not_small
    cmp eax, 122
    jbe .value
.not_small:
    lea edx, [rax + 4]
    lea r10d, [rax - 48]
    cmp r10d, 10
    jb .value
    mov edx, 62
    cmp eax, '+'
    je .value
    cmp eax, '-'
    je .value
    inc edx
    cmp eax, '/'
    je .value
    cmp eax, '_'
    je .value
    ; a padding: nothing but padding after it
    cmp eax, '='
    jne .bad
.padding:
    dec rcx
    js .end
    inc rsi
    cmp byte [rsi - 1], '='
    je .padding
.bad:
    xor eax, eax
    jmp .done
.value:
    shl r8d, 6
    or r8d, edx
    add r9d, 6
    cmp r9d, 8
    jb .digit
    sub r9d, 8
    mov r10, rcx
    mov ecx, r9d
    mov eax, r8d
    shr eax, cl
    mov rcx, r10
    mov [rdi], al
    inc rdi
    jmp .digit
.end:
    xor eax, eax
    cmp r9d, 6                     ; a lone digit: 6 bits of nothing
    setb al
.done:
}
;

# The bytes the base64 text stands for (either alphabet, with or without
# = padding), a new string.  ok is 0 for a byte outside the alphabet, a
# padding in the middle or of more than two, or a lone digit at the end (the
# string, what came before it, is to be freed then too).
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word base64_decode
    let a n in
        n 3 * 4 / 8 + 1 max halloc
        dup a n __b64_get
        let ok in
            n 3 >= and-if a n + 3 - u8@ '=' == end if 0 ok! end
            __enc_made ok
        end
    end
end

# Writes the bytes percent-encoded at dst; the address after them.
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [* | end:ptr:rax]
:asm __url_put {
    ; the bytes that stay, as bits: - . 0-9, and A-Z _ a-z ~
    mov r8, 0x03ff600000000000
    mov r9, 0x47fffffe87fffffe
    test rcx, rcx
    jle .done
.byte:
    movzx eax, byte [rsi]
    inc rsi
    mov r10, r8
    test eax, 0xc0
    jz .test
    mov r10, r9
    test al, al
    js .escape
.test:
    bt r10, rax
    jnc .escape
    mov [rdi], al
    inc rdi
    dec rcx
    jnz .byte
    jmp .done
.escape:
    mov edx, eax
    shr eax, 4
    and edx, 15
    mov byte [rdi], '%'
    lea r10d, [rax + 55]
    add eax, 48
    cmp eax, 58
    cmovae eax, r10d
    lea r10d, [rdx + 55]
    add edx, 48
    cmp edx, 58
    cmovae edx, r10d
    mov [rdi + 1], al
    mov [rdi + 2], dl
    add rdi, 3
    dec rcx
    jnz .byte
.done:
    mov rax, rdi
}
;

# Writes the bytes in base32 at dst; the address after them.
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [* | end:ptr:rax]
:asm __b32_put {
    test rcx, rcx
    jle .done
.five:
    ; five bytes (zeros for those past the end): 40 bits in rax
    cmp rcx, 5
    jl .last
    mov eax, [rsi]
    bswap eax
    shl rax, 8
    movzx edx, byte [rsi + 4]
    or rax, rdx
.have:
    ; 5 of them in the low bits of each byte: halves of 20, of 10, of 5
    mov rdx, rax
    and eax, 0xfffff
    shr rdx, 20
    shl rdx, 32
    or rax, rdx
    mov r8, 0x000003ff000003ff
    mov rdx, rax
    and rax, r8
    shr rdx, 10
    and rdx, r8
    shl rdx, 16
    or rax, rdx
    mov r8, 0x001f001f001f001f
    mov rdx, rax
    and rax, r8
    shr rdx, 5
    and rdx, r8
    shl rdx, 8
    or rax, rdx
    ; their letters: 65 more, and from 26 on 41 less
    mov rdx, 0x6666666666666666
    add rdx, rax
    shr rdx, 7
    mov r8, 0x0101010101010101
    and rdx, r8
    imul rdx, rdx, 41
    mov r8, 0x4141414141414141
    add rax, r8
    sub rax, rdx
    bswap rax
    mov [rdi], rax
    add rsi, 5
    add rdi, 8
    sub rcx, 5
    jg .five
    jz .done
    ; 1 to 4 bytes were none: 1, 3, 4 or 6 letters of nothing
    neg rcx
    lea rax, [rcx + rcx*2]
    shr rax, 1
    neg rax
.pads:
    mov byte [rdi + rax], '='
    inc rax
    jnz .pads
    jmp .done
.last:
    xor eax, eax
    xor edx, edx
.byte:
    shl rax, 8
    cmp rdx, rcx
    jge .none
    movzx r8d, byte [rsi + rdx]
    or rax, r8
.none:
    inc edx
    cmp edx, 5
    jb .byte
    jmp .have
.done:
    mov rax, rdi
}
;

# The bytes in base32 (RFC 4648): A to Z and 2 to 7, 5 bits each, with = up
# to a multiple of 8 characters, a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word base32_encode
    let a n in
        n 4 + 5 / 8 * 1 + 1 max halloc
        dup a n __b32_put __enc_made
    end
end

# Writes the bytes the base32 text stands for at dst; the address after them, and
# ok as base32_decode's.
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*, end:ptr:rdi | ok:bool:rax]
:asm __b32_get {
    ; r8d the bits read, r9d how many are not written yet
    add rcx, rsi                   ; the end of the text
    xor r8d, r8d
    xor r9d, r9d
    mov eax, 0x20202020
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    mov eax, 0x61616161
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x19191919
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
    mov eax, 0x32323232
    movd xmm7, eax
    pshufd xmm7, xmm7, 0
    mov eax, 0x05050505
    movd xmm8, eax
    pshufd xmm8, xmm8, 0
    mov eax, 0x1a1a1a1a
    movd xmm9, eax
    pshufd xmm9, xmm9, 0
.next:
    test r9d, r9d
    jnz .one
.eight:
    ; eight letters at once, when all of them are
    lea rax, [rsi + 8]
    cmp rax, rcx
    ja .one
    movq xmm0, [rsi]
    movdqa xmm1, xmm0
    por xmm0, xmm4
    psubb xmm0, xmm5               ; as a letter
    psubb xmm1, xmm7               ; as a digit
    movdqa xmm2, xmm0
    pminub xmm2, xmm6
    pcmpeqb xmm2, xmm0             ; 25 or less: a letter
    movdqa xmm3, xmm1
    pminub xmm3, xmm8
    pcmpeqb xmm3, xmm1             ; 5 or less: a digit
    paddb xmm1, xmm9
    pand xmm0, xmm2
    pand xmm1, xmm3
    por xmm2, xmm3
    por xmm0, xmm1
    pmovmskb eax, xmm2
    cmp al, 255
    jne .one
    ; 5 bits of each byte, put together: pairs of 5, of 10, of 20
    movq rax, xmm0
    bswap rax
    mov r10, 0x001f001f001f001f
    mov rdx, rax
    and rax, r10
    shr rdx, 8
    and rdx, r10
    shl rdx, 5
    or rax, rdx
    mov r10, 0x000003ff000003ff
    mov rdx, rax
    and rax, r10
    shr rdx, 16
    and rdx, r10
    shl rdx, 10
    or rax, rdx
    mov rdx, rax
    shr rdx, 32
    shl rdx, 20
    mov eax, eax
    or rax, rdx
    mov [rdi + 4], al
    shr rax, 8
    bswap eax
    mov [rdi], eax
    add rsi, 8
    add rdi, 5
    jmp .eight
.one:
    cmp rsi, rcx
    jae .end
    movzx eax, byte [rsi]
    inc rsi
    cmp eax, ' '
    je .one
    cmp eax, '='
    je .one
    lea edx, [rax - 24]
    sub eax, 50
    cmp eax, 6
    jb .value
    lea edx, [rax + 50]
    or edx, 32
    sub edx, 97
    cmp edx, 26
    jae .bad
.value:
    shl r8d, 5
    or r8d, edx
    add r9d, 5
    cmp r9d, 8
    jb .one
    sub r9d, 8
    mov r10, rcx
    mov ecx, r9d
    mov eax, r8d
    shr eax, cl
    mov rcx, r10
    mov [rdi], al
    inc rdi
    jmp .next
.end:
    mov eax, 1
    jmp .done
.bad:
    xor eax, eax
.done:
}
;

# The bytes of a text in base32, a new string: small letters are read too, and
# blanks and = are passed over, as people type keys.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word base32_decode
    let a n in
        n 5 * 8 / 1 + 1 max halloc
        dup a n __b32_get
        let ok in __enc_made ok end
    end
end

# The bytes percent-encoded (RFC 3986): letters, digits and - . _ ~ as
# they are, every other byte as %XX (upper case), a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word url_encode
    let a n in
        n 3 * 1 + 1 max halloc
        dup a n __url_put __enc_made
    end
end

# Writes the text at dst with each %XX read as its byte; the address after
# it, and ok 0 for a % without two hex digits after it (the end then).
[*, dst:ptr:rdi, src:ptr:rsi | len:int:rcx] -> [*, end:ptr:rdi | ok:bool:rax]
:asm __url_get {
    ; rsi and rdi the places, eax the byte (r8d its high digit after a '%')
    add rcx, rsi                   ; the end of the text
.byte:
    cmp rsi, rcx
    jge .end
    movzx eax, byte [rsi]
    inc rsi
    cmp eax, '%'
    je .escaped
.put:
    mov [rdi], al
    inc rdi
    jmp .byte
.escaped:
    lea rax, [rsi + 2]
    cmp rax, rcx
    jg .bad
    movzx eax, byte [rsi]
    movzx edx, byte [rsi + 1]
    add rsi, 2
    lea r8d, [rax - 48]
    cmp r8d, 10
    jb .high
    or eax, 32
    lea r8d, [rax - 97]
    cmp r8d, 6
    jae .bad
    add r8d, 10
.high:
    shl r8d, 4
    lea eax, [rdx - 48]
    cmp eax, 10
    jb .low
    or edx, 32
    lea eax, [rdx - 97]
    cmp eax, 6
    jae .bad
    add eax, 10
.low:
    or eax, r8d
    jmp .put
.end:
    mov eax, 1
    jmp .done
.bad:
    xor eax, eax
.done:
}
;

# The text with each %XX read as the byte it stands for, a new string (a
# + stays a +); ok is 0 for a % without two hex digits after it (the string
# is to be freed then too).
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word url_decode
    let a n in
        n 1 + 1 max halloc
        dup a n __url_get
        let ok in __enc_made ok end
    end
end

# Appends n as unsigned LEB128 (7 bits a byte, the lowest first).
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_uleb
    begin
        dup 127 u> if
            dup 127 band 128 bor rot swap strbuf_append_char swap 7 shr
        else
            strbuf_append_char ret
        end
    again
end

# Appends n as signed LEB128.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_sleb
    begin
        dup 127 band over 7 sar
        let v byte rest in
            rest 0 == byte 64 band 0 == and
            rest -1 == byte 64 band 0 != and or if
                byte strbuf_append_char ret
            end
            byte 128 bor strbuf_append_char rest
        end
    again
end

# The unsigned LEB128 number at the start of the bytes and how many bytes
# it takes; size 0 when the bytes end inside it or it needs more than 64
# bits.
[*, addr:ptr | len:int] -> [*, value:int | size:int]
word uleb_decode
    10 min
    0 0
    let a n v i in
        while i n < do
            a i + u8@
            dup 127 band i 7 * shl v bor v!
            1 i+!
            128 < if
                # (the tenth byte has one bit of the 64)
                i 10 == if a 9 + u8@ 1 > if 0 0 ret end end
                v i ret
            end
        end
        0 0
    end
end
wrapping

# The signed LEB128 number at the start of the bytes and how many bytes it
# takes; size 0 when the bytes end inside it or it needs more than 64 bits.
[*, addr:ptr | len:int] -> [*, value:int | size:int]
word sleb_decode
    10 min
    0 0 0
    let a n v shift i in
        while i n < do
            a i + u8@
            dup 127 band shift shl v bor v!
            7 shift+!
            1 i+!
            dup 128 band 0 == if
                # (the tenth byte has the sign: seven bits the same)
                i 10 == if dup 0 == swap 127 == or if v i else 0 0 end ret end
                64 band if v -1 shift shl bor v! end
                v i ret
            end
            drop
        end
        0 0
    end
end
wrapping
