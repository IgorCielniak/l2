# compress - DEFLATE decompression: raw, zlib and gzip
#
#   data len gunzip            # addr len ok: the bytes of a .gz file
#   if ... str_free else 2drop end
#
# inflate decodes raw DEFLATE data (RFC 1951), zlib_decompress the zlib
# format around it (RFC 1950, its Adler-32 checked), gunzip gzip's (RFC
# 1952: members one after another, each one's CRC-32 and size checked).
# Each gives a new string (free it with str_free) and 1, or 0 0 0 for data
# that is cut short, malformed or fails its check.

import stdlib.sl
import hma.sl
import strbuf.sl
import hash.sl
import arr.sl

# The decoder's state (cells): [0] the input, [8] its length, [16] the
# next byte, [24] bits read but not used, [32] how many, [40] the output
# (a strbuf), [48] nonzero after an error; then the literal/length code
# (counts at 64, symbols at 192), the distance code (counts at 2496,
# symbols at 2624), code lengths (2864) and offsets (5424).  Then two
# tables of 1024 numbers of 16 bits, the literal/length code's (5560) and the
# distance code's (7608): for the next 10 bits the symbol they start with
# times 16, plus its length, or 0 when it is longer (or none).

const __INF_SIZE 9656
const __INF_LTAB 5560
const __INF_DTAB 7608
const __INF_LCOUNT 64
const __INF_LSYM 192
const __INF_DCOUNT 2496
const __INF_DSYM 2624
const __INF_LENS 2864
const __INF_OFFS 5424

#__inf_bits [*, s:ptr | n:int] -> [* | value:int]
# The next n bits (n <= 32), the first one lowest; 0 and the error set
# when the input runs out.
:asm __inf_bits [*, s:ptr:rdi | n:int:r8] -> [* | value:int:rax] {
    mov rax, [rdi + 24]
    mov rcx, [rdi + 32]
    mov rsi, [rdi + 16]
.byte:
    cmp rcx, r8
    jge .take
    cmp rsi, [rdi + 8]
    jge .out
    mov rdx, [rdi]
    movzx edx, byte [rdx + rsi]
    shl rdx, cl
    or rax, rdx
    inc rsi
    add rcx, 8
    jmp .byte
.out:
    mov qword [rdi + 48], 1
    mov [rdi + 24], rax
    xor eax, eax
    jmp .done
.take:
    sub rcx, r8
    mov rdx, rax
    xchg rcx, r8
    shr rdx, cl
    mov [rdi + 24], rdx
    shl rdx, cl
    xor rax, rdx
    mov rcx, r8
.done:
    mov [rdi + 32], rcx
    mov [rdi + 16], rsi
}
;

#__inf_build [*, s:ptr, counts:ptr, syms:ptr, lens:ptr | n:int] -> [* | left:int]
# Builds a canonical Huffman code from n code lengths: 0 for a complete
# code, more than 0 for an incomplete one, less for an over-subscribed one.
word __inf_build
    let s counts syms lens n in
        counts 128 memzero
        n upto lens swap cells + @ cells counts + 1 +! end
        counts @ n == if 0 ret end
        1
        1 16 range
            swap 1 shl swap cells counts + @ -
            ?ret
        end
        s __INF_OFFS +
        let left offs in
            offs 8 + 0 !
            1 15 range
                dup cells offs + @ over cells counts + @ +
                swap 1 + cells offs + swap !
            end
            n upto
                dup cells lens + @
                dup if
                    cells offs +
                    dup @ swap 1 +!
                    cells syms + swap !
                else 2drop end
            end
            left
        end
    end
end

#__inf_table [*, counts:ptr, syms:ptr | table:ptr] -> [*]
# Fills the table of 1024 for a code.
:asm __inf_table [*, counts:ptr:rsi, syms:ptr:rdx | table:ptr:rdi] -> [*] {
    push rbx
    push r14
    xor eax, eax
    xor ecx, ecx
.zero:
    mov [rdi + rcx], rax
    add ecx, 8
    cmp ecx, 2048
    jb .zero
    mov ecx, 1                     ; the length
    xor r8d, r8d                   ; the code
.length:
    add r8d, r8d
    mov r9, [rsi + rcx*8]          ; how many codes have it
.code:
    test r9, r9
    jz .longer
    dec r9
    ; the code's bits turned round, as the input has the first one lowest
    mov eax, r8d
    xor r10d, r10d
    mov r11d, ecx
.bit:
    shr eax, 1
    adc r10d, r10d
    dec r11d
    jnz .bit
    mov rbx, [rdx]
    add rdx, 8
    shl ebx, 4
    or ebx, ecx
    mov r14d, 1
    shl r14d, cl
.put:
    cmp r10d, 1024                 ; (a code of too many would go past it)
    jae .put_on
    mov [rdi + r10*2], bx
    add r10d, r14d
    jmp .put
.put_on:
    inc r8d
    jmp .code
.longer:
    inc ecx
    cmp ecx, 10
    jbe .length
    pop r14
    pop rbx
}
;

#__inf_decode [*, s:ptr, counts:ptr | syms:ptr] -> [* | symbol:int]
# The next symbol of a code, read bit by bit; -1 for a code that is not
# in it (or input that ran out).
:asm __inf_decode [*, s:ptr:rdi, counts:ptr:rsi | syms:ptr:rdx] -> [* | symbol:int:rax] {
    push rbx
    push rbp
    push r14
    push r15
    xor r8d, r8d                   ; the code so far
    xor r9d, r9d                   ; the first code of the length
    xor r10d, r10d                 ; its symbol's index
    mov r11d, 1                    ; the length
    mov rbx, [rdi + 24]
    mov r14, [rdi + 32]
    mov r15, [rdi + 16]
.bit:
    test r14, r14
    jnz .have
    cmp r15, [rdi + 8]
    jge .out
    mov rbp, [rdi]
    movzx ebx, byte [rbp + r15]
    inc r15
    mov r14d, 8
.have:
    mov eax, ebx
    and eax, 1
    or r8, rax
    shr rbx, 1
    dec r14
    mov rcx, [rsi + r11*8]
    mov rax, r8
    sub rax, r9
    cmp rax, rcx
    jl .found
    add r10, rcx
    add r9, rcx
    add r9, r9
    add r8, r8
    inc r11d
    cmp r11d, 16
    jb .bit
    jmp .none
.out:
    mov qword [rdi + 48], 1
.none:
    mov rax, -1
    jmp .done
.found:
    add rax, r10
    mov rax, [rdx + rax*8]
.done:
    mov [rdi + 24], rbx
    mov [rdi + 32], r14
    mov [rdi + 16], r15
    pop r15
    pop r14
    pop rbp
    pop rbx
}
;

#__inf_run [* | s:ptr] -> [* | r:int]
# Decodes a block's symbols with the codes in s: 1 at its end, 0 for an error,
# 2 when the output needs more room (at least 300 bytes).
:asm __inf_run [* | s:ptr:rdx] -> [* | r:int:rax] {
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    ; rbx the bits read, r9 how many, rsi and r8 the input, rdi and r10 the
    ; output's place and the last one a symbol may start at, r12 its start
    mov rbx, [rdx + 24]
    mov r9, [rdx + 32]
    mov r8, [rdx]
    mov rsi, r8
    add rsi, [rdx + 16]
    add r8, [rdx + 8]
    mov rax, [rdx + 40]
    mov r12, [rax]
    mov rdi, r12
    add rdi, [rax + 8]
    mov r10, r12
    add r10, [rax + 16]
    sub r10, 300
.symbol:
    cmp rdi, r10
    ja .room
    cmp r9d, 48                    ; (a symbol with its distance takes 48 bits)
    jae .literal
    lea rax, [rsi + 8]
    cmp rax, r8
    ja .last_bytes
    mov rax, [rsi]
    mov ecx, r9d
    shl rax, cl
    or rbx, rax
    mov eax, 63
    sub eax, r9d
    shr eax, 3
    add rsi, rax
    lea r9d, [r9 + rax*8]
    ; (the bits past them are not counted)
    mov ecx, r9d
    mov rax, -1
    shl rax, cl
    not rax
    and rbx, rax
    jmp .literal
.last_bytes:
    cmp rsi, r8
    jae .literal
    movzx eax, byte [rsi]
    mov ecx, r9d
    shl rax, cl
    or rbx, rax
    inc rsi
    add r9d, 8
    cmp r9d, 48
    jb .last_bytes
.literal:
    mov eax, ebx
    and eax, 1023
    movzx eax, word [rdx + rax*2 + 5560]
    test eax, eax
    jz .long_literal
    mov ecx, eax
    and ecx, 15
    cmp ecx, r9d
    ja .bad
    shr rbx, cl
    sub r9d, ecx
    shr eax, 4
.got_literal:
    cmp eax, 256
    jae .length
    mov [rdi], al
    inc rdi
    jmp .symbol
.length:
    je .end
    sub eax, 257
    cmp eax, 28
    ja .bad
    je .longest
    cmp eax, 8
    jae .length_bits
    lea r14d, [rax + 3]
    jmp .distance
.longest:
    mov r14d, 258
    jmp .distance
.length_bits:
    lea ecx, [rax - 4]
    shr ecx, 2
    and eax, 3
    add eax, 4
    shl eax, cl
    add eax, 3
    cmp ecx, r9d
    ja .bad
    mov r14, -1
    shl r14, cl
    not r14
    and r14d, ebx
    shr rbx, cl
    sub r9d, ecx
    add r14d, eax
.distance:
    mov eax, ebx
    and eax, 1023
    movzx eax, word [rdx + rax*2 + 7608]
    test eax, eax
    jz .long_distance
    mov ecx, eax
    and ecx, 15
    cmp ecx, r9d
    ja .bad
    shr rbx, cl
    sub r9d, ecx
    shr eax, 4
.got_distance:
    cmp eax, 29
    ja .bad
    cmp eax, 4
    jae .distance_bits
    lea r15d, [rax + 1]
    jmp .copy
.distance_bits:
    lea ecx, [rax - 2]
    shr ecx, 1
    and eax, 1
    add eax, 2
    shl eax, cl
    inc eax
    cmp ecx, r9d
    ja .bad
    mov r15, -1
    shl r15, cl
    not r15
    and r15d, ebx
    shr rbx, cl
    sub r9d, ecx
    add r15d, eax
.copy:
    mov rax, rdi
    sub rax, r12
    cmp r15, rax
    ja .bad
    mov rax, rdi
    sub rax, r15                   ; from there
    add r14, rdi                   ; to here
    cmp r15d, 8
    jb .copy_byte
    ; 8 bytes at a time (up to 7 too many: there is room)
.copy_cell:
    mov rcx, [rax]
    mov [rdi], rcx
    add rax, 8
    add rdi, 8
    cmp rdi, r14
    jb .copy_cell
    mov rdi, r14
    jmp .symbol
.copy_byte:
    movzx ecx, byte [rax]
    mov [rdi], cl
    inc rax
    inc rdi
    cmp rdi, r14
    jb .copy_byte
    jmp .symbol
.long_literal:
    xor r15d, r15d                 ; its counts and symbols
    lea rbp, [rdx + 64]
    jmp .long
.long_distance:
    mov r15d, 1
    lea rbp, [rdx + 2496]
.long:
    ; a code not in the table, by the counts of the lengths as in __inf_decode
    push rsi
    push rdi
    push r8
    push r10
    xor r8d, r8d                   ; the code so far
    xor edi, edi                   ; the first code of the length
    xor r10d, r10d                 ; its symbol's index
    xor esi, esi                   ; the length
.long_bit:
    inc esi
    cmp esi, 15
    ja .long_bad
    test r9d, r9d
    jz .long_bad
    dec r9d
    mov eax, ebx
    and eax, 1
    or r8, rax
    shr rbx, 1
    mov rcx, [rbp + rsi*8]
    mov rax, r8
    sub rax, rdi
    cmp rax, rcx
    jl .long_found
    add r10, rcx
    add rdi, rcx
    add rdi, rdi
    add r8, r8
    jmp .long_bit
.long_found:
    add rax, r10
    mov rax, [rbp + rax*8 + 128]   ; (the symbols follow the counts)
    pop r10
    pop r8
    pop rdi
    pop rsi
    test r15d, r15d
    jz .got_literal
    jmp .got_distance
.long_bad:
    pop r10
    pop r8
    pop rdi
    pop rsi
.bad:
    xor eax, eax
    jmp .out
.room:
    mov eax, 2
    jmp .out
.end:
    mov eax, 1
.out:
    ; the whole bytes not used go back
    mov ecx, r9d
    shr ecx, 3
    sub rsi, rcx
    and r9d, 7
    mov ecx, r9d
    mov r14, -1
    shl r14, cl
    not r14
    and rbx, r14
    mov [rdx + 24], rbx
    mov [rdx + 32], r9
    sub rsi, [rdx]
    mov [rdx + 16], rsi
    mov rcx, [rdx + 40]
    sub rdi, r12
    mov [rcx + 8], rdi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
}
;

#__inf_codes [* | s:ptr] -> [* | ok:flag]
# Decodes a block's symbols up to its end, with the codes built in s.
word __inf_codes
    let s in
        s __INF_LCOUNT + s __INF_LSYM + s __INF_LTAB + __inf_table
        s __INF_DCOUNT + s __INF_DSYM + s __INF_DTAB + __inf_table
        begin
            s __inf_run
            dup 2 != if ret end
            drop
            s 40 + @ 600 strbuf_reserve drop
        again
    end
end

#__inf_fixed [* | s:ptr] -> [* | ok:flag]
# A block with the fixed codes.
word __inf_fixed
    let s in
        s __INF_LENS +
        let lens in
            288 upto
                dup 144 < if 8
                elif dup 256 < if 9
                elif dup 280 < if 7
                else 8 end
                swap cells lens + swap !
            end
            s s __INF_LCOUNT + s __INF_LSYM + lens 288 __inf_build drop
            30 upto cells lens + 5 ! end
            s s __INF_DCOUNT + s __INF_DSYM + lens 30 __inf_build drop
        end
        s __inf_codes
    end
end

#__inf_order [* | i:int] -> [* | n:int]
# Which code length the i-th code-length code gives: 16 17 18 0 8 7 9 6
# 10 5 11 4 12 3 13 2 14 1 15.
word __inf_order
    dup 3 < if 16 + ret end
    dup 3 == if drop 0 ret end
    4 - dup 1 band if 1 - 1 shr 7 swap - else 1 shr 8 + end
end

#__inf_check [*, left:int, counts:ptr | n:int] -> [* | ok:flag]
# Whether a code built for a block may be used: a complete one, or an
# incomplete one of a single code.
word __inf_check
    let left counts n in
        left 0 == if 1 ret end
        left 0 < if 0 ret end
        counts @ counts 8 + @ + n ==
    end
end

#__inf_dynamic [* | s:ptr] -> [* | ok:flag]
# A block with codes of its own.
word __inf_dynamic
    let s in
        s 5 __inf_bits 257 + s 5 __inf_bits 1 + s 4 __inf_bits 4 +
        s __INF_LENS +
        let nlen ndist ncode lens in
            nlen 286 > ndist 30 > or if 0 ret end
            19 upto
                dup ncode < if s 3 __inf_bits else 0 end
                swap __inf_order cells lens + swap !
            end
            s s __INF_LCOUNT + s __INF_LSYM + lens 19 __inf_build if 0 ret end
            0
            with index in
                while index @ nlen ndist + < do
                    s 48 + @ if 0 ret end
                    s s __INF_LCOUNT + s __INF_LSYM + __inf_decode
                    dup 0 < if drop 0 ret end
                    dup 16 < if
                        index @ cells lens + swap ! index 1 +!
                    else
                        dup 16 == if
                            drop index @ 0 == if 0 ret end
                            index @ 1 - cells lens + @ s 2 __inf_bits 3 +
                        elif 17 == if
                            0 s 3 __inf_bits 3 +
                        else
                            0 s 7 __inf_bits 11 +
                        end
                        let len rep in
                            index @ rep + nlen ndist + > if 0 ret end
                            rep upto drop lens index @ cells + len ! index 1 +! end
                        end
                    end
                end
            end
            lens 256 cells + @ 0 == if 0 ret end
            s s __INF_LCOUNT + s __INF_LSYM + lens nlen __inf_build
            s __INF_LCOUNT + nlen __inf_check not if 0 ret end
            s s __INF_DCOUNT + s __INF_DSYM + lens nlen cells + ndist __inf_build
            s __INF_DCOUNT + ndist __inf_check not if 0 ret end
            s __inf_codes
        end
    end
end

#__inf_stored [* | s:ptr] -> [* | ok:flag]
# A block stored as it is.
word __inf_stored
    let s in
        s 24 + 0 ! s 32 + 0 !
        s 16 + @ 4 + s 8 + @ > if 0 ret end
        s @ s 16 + @ +
        let p in
            p u16@ p 2 + u16@ 65535 bxor != if 0 ret end
            p u16@
            let n in
                s 16 + @ 4 + n + s 8 + @ > if 0 ret end
                s 40 + @ p 4 + n strbuf_append drop
                s 16 + n 4 + +!
            end
            1
        end
    end
end

#__inflate [*, addr:ptr | len:int] -> [*, out_addr:ptr, out_len:int, used:int | ok:flag]
# Raw DEFLATE data decoded: the output (a new string; 0 0 when not ok)
# and how many input bytes it took (the last one whole).
word __inflate
    let a n in
        __INF_SIZE halloc dup __INF_SIZE memzero
        let s in
            s a ! s 8 + n !
            n 3 * 64 + strbuf_new s 40 + swap !
            begin
                s 1 __inf_bits s 2 __inf_bits
                let last type in
                    type 0 == if s __inf_stored
                    elif type 1 == if s __inf_fixed
                    elif type 2 == if s __inf_dynamic
                    else 0 end
                    s 48 + @ not and
                    not if
                        s 40 + @ strbuf_free s hfree 0 0 0 0 ret
                    end
                    last if break end
                end
            again
            s 40 + @ strbuf_detach s 16 + @ 1
            s hfree
        end
    end
end

#inflate [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# Raw DEFLATE data decoded, as a new string (free it with str_free); 0 0 0
# for data that is cut short or malformed.
word inflate
    __inflate nip
end

#zlib_decompress [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# zlib data (a two-byte header, DEFLATE data, the Adler-32 of the output)
# decoded, as inflate; data with a preset dictionary is refused.
word zlib_decompress
    let a n in
        n 6 < if 0 0 0 ret end
        a c@ a 1 + c@
        let cmf flg in
            cmf 15 band 8 != cmf 4 shr 7 > or
            cmf 8 shl flg + 31 % 0 != or flg 32 band or if 0 0 0 ret end
        end
        a 2 + n 2 - __inflate not if 2drop drop 0 0 0 ret end
        let oa on used in
            used 2 + 4 + n > if oa on str_free 0 0 0 ret end
            a used 2 + + be32@ oa on adler32 != if oa on str_free 0 0 0 ret end
            oa on 1
        end
    end
end

#__gz_member [*, sb:ptr, addr:ptr | len:int] -> [* | used:int]
# Decodes one gzip member onto sb: the bytes it took, or 0 when it is not
# a whole member or fails its checks.
word __gz_member
    let sb a n in
        n 18 < if 0 ret end
        a c@ 31 != a 1 + c@ 139 != or a 2 + c@ 8 != or if 0 ret end
        a 3 + c@ 10
        with flg i in
            flg @ 4 band if
                i @ 2 + n > if 0 ret end
                a i @ + u16@ 2 + i swap +!
            end
            flg @ 8 band if
                i @ n > if 0 ret end
                a i @ + n i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 16 band if
                i @ n > if 0 ret end
                a i @ + n i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 2 band if i 2 +! end
            i @ n > if 0 ret end
            a i @ + n i @ - __inflate not if 2drop drop 0 ret end
            let oa on used in
                i used +!
                i @ 8 + n > if oa on str_free 0 ret end
                a i @ + u32@ oa on crc32 !=
                a i @ + 4 + u32@ on 4294967295 band != or if oa on str_free 0 ret end
                sb oa on strbuf_append drop
                oa on str_free
                i @ 8 +
            end
        end
    end
end

#gunzip [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# gzip data (one member or more, one after another) decoded, as inflate.
word gunzip
    let a n in
        n 2 * 64 + strbuf_new 0
        with sb i in
            begin
                sb @ a i @ + n i @ - __gz_member
                dup 0 == if drop sb @ strbuf_free 0 0 0 ret end
                i swap +!
                i @ n >= if break end
            again
            sb @ strbuf_detach 1
        end
    end
end
