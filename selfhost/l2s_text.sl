# Of l2s.sl, the compiler: texts put together and compared, numbers written, paths,
# environment variables and files read.

# ---- Texts compared and looked through

# (not inlined: a call on one way of its `if` makes the SSA form build
# each word inlining it again for each copy, l2s 25% slower to compile)
[*, a:ptr:rsi, n:int:rcx, b:ptr:rdi | m:int:rdx] -> [* | same:bool:rax]
:asm s= {
    xor eax, eax
    cmp rcx, rdx
    jne .done
    cmp rcx, 8
    jl .short
.cells:                     ; a cell at a time from the end, the last one at the start
    mov r8, [rsi + rdx - 8]
    cmp r8, [rdi + rdx - 8]
    jne .done
    sub rdx, 8
    cmp rdx, 8
    jg .cells
    mov r8, [rsi]
    cmp r8, [rdi]
    sete al
    jmp .done
.short:
    cmp rcx, 4
    jl .bytes
    mov r8d, [rsi]
    cmp r8d, [rdi]
    jne .done
    mov r8d, [rsi + rdx - 4]
    cmp r8d, [rdi + rdx - 4]
    sete al
    jmp .done
.bytes:                     ; the first, the last and the middle one of 1 to 3
    test rcx, rcx
    jle .same
    movzx r8d, byte [rsi]
    cmp r8b, [rdi]
    jne .done
    movzx r8d, byte [rsi + rdx - 1]
    cmp r8b, [rdi + rdx - 1]
    jne .done
    shr rdx, 1
    movzx r8d, byte [rsi + rdx]
    cmp r8b, [rdi + rdx]
    jne .done
.same:
    mov eax, 1
.done:
}
;

[*, ptr | int] -> [* | bool]
word tok= tok @ tok-len @ s= end

# Text 1 sorts before text 2 (by bytes).
[*, a1:ptr, n1:int, a2:ptr | n2:int] -> [* | bool]
word text<
    0
    let a1 n1 a2 n2 i in
        while i n1 < i n2 < and do
            a1 i + u8@ a2 i + u8@
            over over != if
                < ret
            end
            drop drop
            1 i+!
        end
        n1 n2 <
    end
end

# addr starts with pa.
[*, addr:ptr, n:int, pa:ptr | pn:int] -> [* | bool]
word starts?
    let a n pa pn in
        n pn >= and-if a pn pa pn s= end
    end
end

# The text starts with p.
[*, addr:ptr, n:int, p-addr:ptr | p-n:int] -> [* | bool]
word text-starts?
    let a n pa pn in
        pn n > if
            0 ret
        end
        a pn pa pn s=
    end
end

# Whether the text has the byte.
[*, addr:ptr, n:int | byte:int] -> [* | bool]
word has-byte?
    let a n b in
        0 n for a n r@ - + u8@ b == or end
    end
end

# 0 past the end.
[*, addr:ptr, n:int | i:int] -> [* | byte:int]
word byte-at
    let a n i in
        i n < i 0 >= and if a i + u8@ else 0 end
    end
end

# The first c at i or after (-1: none).
[*, addr:ptr, n:int, i:int | c:int] -> [* | pos:int]
word find-byte
    let a n i c in
        a i + n i - c index_of_byte
        dup 0 >= if i + end
    end
end

# Where the byte c first is in the text (-1: nowhere).
[*, a:any:rsi, n:int:rcx | c:any:rdx] -> [* | i:int:rax]
:asm oa-chr {
    xor eax, eax
.next:
    cmp rax, rcx
    jae .none
    cmp [rsi + rax], dl
    je .done
    inc rax
    jmp .next
.none:
    mov rax, -1
.done:
} ;

[*, set-addr:ptr, set-n:int | byte:int] -> [* | bool]
word byte-in?
    let sa sn b in
        sn for
            sa sn + r@ - u8@ b == if
                1 ret
            end
        end
        0
    end
end

# A byte of the text is in the set.
[*, addr:ptr, n:int, set-addr:ptr | set-n:int] -> [* | bool]
word any-of?
    let a n sa sn in
        n for
            sa sn a n + r@ - u8@ byte-in? if
                1 ret
            end
        end
        0
    end
end

# Where the text first has the other in it (-1: nowhere).
# (The assembly and the sources are searched so: 16 places at a time for
# the two bytes it starts with, the rest compared where they are.  The 17
# bytes read are the text's: 16 places are left, and the other is 2 or more.)
[*, addr:ptr:rsi, n:int:rcx, sa:any:r8 | sn:any:r9] -> [* | index:int:rax]
:asm text-find {
    mov rdi, rsi
    sub rcx, r9            ; the last place it can be at
    jl .none
    test r9, r9
    jle .found
    movzx edx, byte [r8]
    cmp r9, 2
    jb .scan
    cmp rcx, 15
    jl .scan
    imul edx, edx, 0x01010101
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    movzx edx, byte [r8 + 1]
    imul edx, edx, 0x01010101
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
.block:
    movdqu xmm0, [rsi]
    movdqu xmm3, [rsi + 1]
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm3, xmm2
    pand xmm0, xmm3
    pmovmskb edx, xmm0
    test edx, edx
    jnz .places
.next_block:
    add rsi, 16
    sub rcx, 16
    cmp rcx, 15
    jge .block
    movzx edx, byte [r8]
    test rcx, rcx
    jns .scan
    jmp .none
.places:
    bsf eax, edx
    add rax, rsi
    mov r10d, 2
.tail:
    cmp r10, r9
    jae .at
    movzx r11d, byte [rax + r10]
    cmp r11b, [r8 + r10]
    jne .not_there
    inc r10
    jmp .tail
.at:
    mov rsi, rax
    jmp .found
.not_there:
    lea eax, [rdx - 1]
    and edx, eax
    jnz .places
    jmp .next_block
.scan:
    cmp [rsi], dl
    jne .next
    mov r10d, 1
.rest:
    cmp r10, r9
    jae .found
    movzx r11d, byte [rsi + r10]
    cmp r11b, [r8 + r10]
    jne .next
    inc r10
    jmp .rest
.next:
    inc rsi
    dec rcx
    jns .scan
.none:
    mov rax, -1
    jmp .done
.found:
    mov rax, rsi
    sub rax, rdi
.done:
}
;

# The text has sa sn in it.
[*, addr:ptr, n:int, sa:ptr | sn:int] -> [* | bool]
word has-text? text-find 0 >= end

# The bytes, lowercased, are the string.
[*, addr:ptr, n:int, str-addr:ptr | str-n:int] -> [* | bool]
word lc-is?
    let a n sa sn in
        n sn != if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@ char_lower sa i + u8@ != if 0 ret end
                1 i+!
            end
        end
        1
    end
end

# The '\n's in the text (16 bytes at a time).
[*, addr:ptr:rsi | n:int:rcx] -> [* | count:int:rax]
:asm count-lines {
    xor eax, eax
    sub rcx, 16
    jl .tail
    mov edx, 0x0a0a0a0a
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    pxor xmm3, xmm3
    pxor xmm4, xmm4        ; the count, in its two halves
.block:
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1     ; (-1 for each)
    pxor xmm2, xmm2
    psubb xmm2, xmm0
    psadbw xmm2, xmm3
    paddq xmm4, xmm2
    add rsi, 16
    sub rcx, 16
    jge .block
    movq rax, xmm4
    psrldq xmm4, 8
    movq rdx, xmm4
    add rax, rdx
.tail:
    add rcx, 16
    jle .done
.byte:
    cmp byte [rsi], 10
    jne .no
    inc rax
.no:
    inc rsi
    dec rcx
    jnz .byte
.done:
}
;

# The end of the line at addr (its newline, or end).
[*, addr:ptr:rsi | end:ptr:rdi] -> [* | eol:ptr:rsi]
:asm line-end {
    mov edx, 0x0a0a0a0a
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
.block:                     ; 16 bytes at a time while there are as many
    lea rdx, [rsi + 16]
    cmp rdx, rdi
    ja .bytes
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    mov rsi, rdx
    jmp .block
.found:
    bsf eax, eax
    add rsi, rax
    jmp .done
.bytes:
    cmp rsi, rdi
    jae .done
    cmp byte [rsi], 10
    je .done
    inc rsi
    jmp .bytes
.done:
}
;

[* | c:int] -> [* | bool]
word c-space?
    is? [32 | 9..13]
end

# A letter, digit or _ (ASCII).
[* | c:int] -> [* | bool]
word c-word?
    dup is_alnum? swap '_' == or
end

# A letter or _.
[* | c:int] -> [* | bool]
word c-alpha?
    dup is_alnum? over is_digit? not and swap '_' == or
end

# A byte of a parameter's name.
[* | c:int] -> [* | bool]
word name-byte?
    let c in
        c is_alnum? c '_' == or c 0x7f > or
    end
end

[* | c:int] -> [* | bool]
word ws? is? [32 | 9] end

[* | int] -> [* | bool]
word c-digit? is? ['0'..'9'] end

# Without the blanks around it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word trim-blanks
    let a n in
        while n 0 > and-if a u8@ 32 <= end do
            1 a+! -1 n+!
        end
        while n 0 > and-if a n + 1 - u8@ 32 <= end do
            -1 n+!
        end
        a n
    end
end

# Without white space around it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-trim
    let a n in
        while n 0 > and-if a u8@ c-space? end do
            1 a+! -1 n+!
        end
        while n 0 > and-if a n + 1 - u8@ c-space? end do
            -1 n+!
        end
        a n
    end
end

# Without the white space around it.
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word rp-trim
    let a n in
        while n 0 > and-if a u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ is? [' ' | '\t' | '\r' | '\n'] end do -1 n+! end
        a n
    end
end

# Without the white space around.
[*, start:ptr | end:ptr] -> [*, start:ptr | end:ptr]
word trim-span
    let s e in
        while s e < and-if s u8@ 33 < end do
            1 s+!
        end
        while e s > and-if e 1 - u8@ 33 < end do
            -1 e+!
        end
        s e
    end
end

# The length of the UTF-8 character there.
[* | addr:ptr] -> [* | n:int]
word utf8-len
    u8@
    let c in
        c 0xc0 < if
            1 ret
        end
        c 0xe0 < if
            2 ret
        end
        c 0xf0 < if
            3 ret
        end
        4
    end
end

# The text of the file as it was read.
[* | file:File] -> [* | raw:FileRaw]
inline word file-raw files - File.size / FileRaw.size * file-raws + as FileRaw end

[*, file:File, start:ptr | stop:ptr] -> [*]
word file-raw-is let f start stop in f file-raw let r:FileRaw in start r.start! stop r.end! 0 r.seen_line! 0 r.seen! end end end

[* | file:File] -> [*]
word file-raw-none 0 0 file-raw-is end

# The code points.
[*, addr:ptr | n:int] -> [* | count:int]
word cp-count
    0
    let a n c in
        while n 0 > do
            a utf8-len n min
            let k in
                k a+!
                n k - n!
                1 c+!
            end
        end
        c
    end
end

# Where code point i starts.
[*, addr:ptr, n:int | i:int] -> [* | offset:int]
word cp-offset
    0
    let a n i off in
        i for
            off n < if
                a off + utf8-len off+!
            end
        end
        off n min
    end
end

table osa-rows 0x4000000
# The optimal-string-alignment distance of the
# two (a swap of neighbours counts 1), limit + 1 once it is known to be
# more.
[*, a:ptr, n:int, b:ptr, m:int | limit:int] -> [* | distance:any]
word osa
    let a n b m lim in
        n m - dup 0 < if 0 swap - end lim > if
            lim 1 + ret
        end
        osa-rows osa-rows 0x8000 + osa-rows 0x10000 + -1
        let p2 p cr res in
            m 1 + for
                m 1 + r@ -
                let j in
                    p j 8 * + j !
                end
            end
            1
            let i in
                while i n <= res 0 < and do
                    cr i !
                    i
                    let best in
                        1
                        let j in
                            while j m <= do
                                a i + 1 - u8@ b j + 1 - u8@ == if 0 else 1 end
                                let cost in
                                    p j 8 * + @ 1 +
                                    cr j 1 - 8 * + @ 1 + min
                                    p j 1 - 8 * + @ cost + min
                                    i 1 > j 1 > and if
                                        a i + 1 - u8@ b j + 2 - u8@ ==
                                        a i + 2 - u8@ b j + 1 - u8@ == and if
                                            p2 j 2 - 8 * + @ 1 + min
                                        end
                                    end
                                    dup cr j 8 * + swap !
                                    best min best!
                                end
                                1 j+!
                            end
                        end
                        best lim > if
                            lim 1 + res!
                        end
                    end
                    p2 p cr
                    let t0 t1 t2 in
                        t1 p2! t2 p! t0 cr!
                    end
                    1 i+!
                end
            end
            res 0 < if
                p m 8 * + @
            else
                res
            end
        end
    end
end

# ---- Hashes

# FNV-1a over the bytes.
[*, h:int, a:ptr | n:int] -> [* | h:int]
word fnv-bytes
    let a n in
        n for
            a n + r@ - u8@ bxor 0x100000001b3 *
        end
    end
end
wrapping

# FNV-1a over the bytes from h and from h2 (63 bits each), in one loop:
# the two chains of multiplies run side by side.
[*, addr:ptr:rsi, n:int:rcx, h:int:r8 | h2:a:r9] -> [*, h:int:r8 | h2:a:r9]
:asm bc-fnv2 {
    mov rdx, 1099511628211
    test rcx, rcx
    jle .done
.loop:
    movzx eax, byte [rsi]
    xor r8, rax
    imul r8, rdx
    xor r9, rax
    imul r9, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
    mov rax, 0x7fffffffffffffff
    and r8, rax
    and r9, rax
}
;

[*, addr:ptr | n:int] -> [* | h:int]
word dce-hash
    1469598103
    let a n h in
        n for
            h a n + r@ - u8@ bxor 1099511628211 * h!
        end
        h
    end
end
wrapping

# ---- Text being made (ct-tb, as a stack: a part starts where the text is)

[* | int] -> [*]
word tb-byte
    ct-tb ct-tb-n @ + swap u8!
    ct-tb-n ct-tb-n @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word tb-append
    let a n in
        a ct-tb ct-tb-n @ + n copy-bytes
        ct-tb-n ct-tb-n @ n + !
    end
end

# The number in decimal, as unsigned below 2^63.
[* | n:int] -> [*]
word tb-udec
    dup 9 > if
        dup 10 / tb-udec
    end
    10 % '0' + tb-byte
end

# The number in decimal, appended.
[* | n:any] -> [*]
word tb-dec
    # (the most negative number has no positive one)
    dup 1 63 shl == if
        drop "-9223372036854775808" tb-append ret
    end
    dup 0 < if
        '-' tb-byte 0 swap -
    end
    tb-udec
end

# The decimal digits' value.
[*, addr:ptr | n:int] -> [* | value:int]
word dec-of
    0
    let a n v in
        n for
            v 10 * a n r@ - + u8@ '0' - + v!
        end
        v
    end
end

# The text from start on, as a string record (the text is
# taken back).
[* | start:int] -> [* | rec:StrRec]
word tb-take
    let s in
        ct-tb s + ct-tb-n @ s - ct-str
        ct-tb-n s !
    end
end

# As %+d.
[* | n:int] -> [*]
word tb-sdec
    dup 0 >= if "+" tb-append end tb-dec
end

# A signed integer (a sign only when negative).
[* | n:int] -> [*]
word tb-idec
    dup 0x8000000000000000 == if drop "-9223372036854775808" tb-append ret end
    dup 0 < if '-' tb-byte 0 swap - end tb-dec
end

# Spaces to pad k characters to w columns.
[*, k:int | w:int] -> [*]
word tb-pad
    let k w in
        w k - 0 max for ' ' tb-byte end
    end
end

[* | n:int] -> [* | digits:int]
word dec-width
    1 swap
    while dup 9 > do
        10 / swap 1 + swap
    end
    drop
end

# Of its decimal form (a - counting).
[* | n:int] -> [* | digits:int]
word dec-len
    dup 0 < if 0 swap - dec-width 1 + else dec-width end
end

# A lowercase hexadecimal digit's value (-1: none).
[* | c:int] -> [* | value:int]
word hex-digit
    dup is? ['0'..'9'] if '0' - ret end
    dup is? ['a'..'f'] if 'a' - 10 + ret end
    drop -1
end

# A hex digit (lowercase).
[* | n:int] -> [* | c:int]
word et-hex
    dup 10 < if '0' + else 'a' + 10 - end
end

# As hex.
[* | value:int] -> [*]
word tb-hex
    dup 15 > if
        dup 4 shr tb-hex
    end
    15 band hex_char tb-byte
end

[* | n:int] -> [*]
word tb-hexd dup 10 < if '0' + else 87 + end tb-byte end

# n as 4 hexadecimal digits.
[* | n:int] -> [*]
word tb-hex4
    4 for
        dup r@ 1 - 4 * shr 15 band
        dup 10 < if
            '0' +
        else
            87 +
        end
        tb-byte
    end
    drop
end

# The bytes' hash, in hex.
[*, addr:ptr | n:int] -> [*]
word tb-hash
    let a n in
        a n 0x4bf29ce484222325 0x1234567890abcdef n + bc-fnv2
        swap tb-hex 'x' tb-byte tb-hex
    end
end

# In single quotes for sh.
[*, addr:ptr | n:int] -> [*]
word tb-quote
    let a n in
        "'" tb-append
        n for
            a n + r@ - u8@
            dup '\'' == if
                drop "'\\''" tb-append
            else
                tb-byte
            end
        end
        "'" tb-append
    end
end

# In single quotes for sh, a space before it.
[*, addr:ptr | n:int] -> [*]
word tb-quoted " " tb-append tb-quote end

# Python's repr() of the text.
[*, addr:ptr | n:int] -> [*]
word tb-py-str
    let a n in
        a n "'" has-text? a n "\"" has-text? not and if 34 else 39 end
        0
        let q i in
            q tb-byte
            while i n < do
                a i + u8@
                let c in
                    c 92 == if
                        92 tb-byte 92 tb-byte
                    elif c q == if
                        92 tb-byte q tb-byte
                    elif c 10 == if
                        92 tb-byte 'n' tb-byte
                    elif c 13 == if
                        92 tb-byte 'r' tb-byte
                    elif c 9 == if
                        92 tb-byte 't' tb-byte
                    elif c 0 == if
                        # (a NUL in a string is shown as FF)
                        255 tb-byte
                    elif c 32 < c 127 == or if
                        92 tb-byte 'x' tb-byte c 4 shr tb-hexd c 15 band tb-hexd
                    else
                        c tb-byte
                    end
                end
                1 i+!
            end
            q tb-byte
        end
    end
end

# A byte below 128 of a JSON string.
[* | c:int] -> [*]
word tb-json-byte
    let c in
        c '"' == if
            "\\\"" tb-append ret
        end
        c '\\' == if
            "\\\\" tb-append ret
        end
        c '\n' == if
            "\\n" tb-append ret
        end
        c '\r' == if
            "\\r" tb-append ret
        end
        c '\t' == if
            "\\t" tb-append ret
        end
        c 8 == if
            "\\b" tb-append ret
        end
        c 12 == if
            "\\f" tb-append ret
        end
        c 32 < if
            "\\u" tb-append c tb-hex4 ret
        end
        c tb-byte
    end
end

# The text as a JSON string (other characters than ASCII as
# \uXXXX, in two halves past U+FFFF).
[*, addr:ptr | n:int] -> [*]
word tb-json
    let a n in
        '"' tb-byte
        0
        let i in
            while i n < do
                a i + u8@
                dup 0x80 < if
                    tb-json-byte
                    1 i+!
                else
                    # (its code point: the lead byte's bits, six of each next)
                    dup 0xe0 < if
                        31 band 2
                    else
                        dup 0xf0 < if
                            15 band 3
                        else
                            7 band 4
                        end
                    end
                    1
                    let cp len j in
                        while j len < and-if i j + n < end do
                            cp 6 shl a i j + + u8@ 63 band bor cp!
                            1 j+!
                        end
                        cp 0x10000 >= if
                            -0x10000 cp+!
                            "\\u" tb-append cp 10 shr 0xd800 + tb-hex4
                            "\\u" tb-append cp 1023 band 0xdc00 + tb-hex4
                        else
                            "\\u" tb-append cp tb-hex4
                        end
                        j i+!
                    end
                end
            end
        end
        '"' tb-byte
    end
end

# The text, made in the text buffer from start, as a JSON string.
[* | start:int] -> [*]
word tb-json-made
    let s in
        s tb-take str-text tb-json
    end
end

# "db" the bytes.
[*, addr:ptr | n:int] -> [*]
word put-db-bytes
    "db " put
    let a n in
        n for
            a n + r@ - u8@ put-dec
            r@ 1 > if
                ", " put
            end
        end
    end
    nl
end

# "db" the bytes and 0.
[*, addr:ptr | n:int] -> [*]
word put-db-bytes0
    "db " put
    let a n in
        n for
            a n + r@ - u8@ put-dec ", " put
        end
    end
    "0" say
end

# "[info] " a n a2 n2 on a line of stdout.
[*, a:ptr, n:int, a2:ptr | n2:int] -> [*]
word info-line
    # (--build's output is the script's own)
    opt-build @ if 2drop 2drop ret end
    ct-tb-n @
    let a n a2 n2 s in
        "[info] " tb-append a n tb-append a2 n2 tb-append '\n' tb-byte
        1 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# A finite non-zero double's exact decimal digits (no leading or
# trailing zeros; a heap buffer) and where its point is: the value is
# 0.DIGITS times 10 to point.
[* | bits:int] -> [*, digits:ptr, n:int | point:int]
word vb-digits
    dup 52 shr 0x7ff band swap 0xfffffffffffff band
    let ex fr in
        # (the value: m times 2 to e2)
        ex 0 == if fr -1074 else fr 1 52 shl bor ex 1075 - end
        let m e2 in
            # (m times 2^e2, or m times 5^-e2 over 10^-e2, in base 1e9
            # limbs, the lowest first)
            200 8 * halloc 0
            let lim nl in
                lim m 1000000000 % !
                lim 8 + m 1000000000 / 1000000000 % !
                lim 16 + m 1000000000 / 1000000000 / !
                3 nl!
                e2 0 >= if 2 e2 else 5 0 e2 - end
                let f times in
                    times for
                        0
                        let carry in
                            0
                            let i in
                                while i nl < do
                                    lim i 8 * + dup @ f * carry +
                                    let a v in
                                        a v 1000000000 % !
                                        v 1000000000 / carry!
                                    end
                                    1 i+!
                                end
                            end
                            carry if lim nl 8 * + carry ! 1 nl+! end
                        end
                    end
                end
                while nl 1 > and-if lim nl 1 - 8 * + @ 0 == end do -1 nl+! end
                # (the digits: the top limb's, then 9 of each)
                nl 9 * 16 + halloc 0
                let d nd in
                    lim nl 1 - 8 * + @
                    let top in
                        top 0 == if
                            d '0' u8! 1 nd!
                        else
                            20 halloc 0
                            let t nt in
                                while top 0 > do t nt + top 10 % '0' + u8! 1 nt+! top 10 / top! end
                                nt for d nd + t r@ 1 - + u8@ u8! 1 nd+! end
                                t hfree
                            end
                        end
                    end
                    nl 1 - for
                        lim r@ 1 - 8 * + @
                        9 for
                            dup r@ 1 - for 10 / end 10 %
                            '0' + d nd + swap u8! 1 nd+!
                        end
                        drop
                    end
                    lim hfree
                    # (the point: past the integer's digits, or that many
                    # places in from the right)
                    e2 0 >= if nd else nd e2 + end
                    let pt in
                        while nd 1 > and-if d nd 1 - + u8@ '0' == end do -1 nd+! end
                        d nd pt
                    end
                end
            end
        end
    end
end

# The digits rounded to p of them (half to even, by the exact rest): a
# new buffer, and its point.
[*, digits:ptr, n:int, point:int | p:int] -> [*, digits:ptr, n:int | point:int]
word vb-round
    let d n pt p in
        p 2 + halloc
        let r in
            n p <= if
                r d n memmove r n pt ret
            end
            r d p memmove
            # (up: the rest over a half, or a half and the last digit odd)
            d p + u8@ '5' >
            d p + u8@ '5' == if
                n p 1 + > or-if d p 1 - + u8@ '0' - 1 band end or
            end
            if
                p
                let i in
                    begin
                        i 0 == if
                            # (all nines: 1 and one more place)
                            r '1' u8! p 1 > if r 1 + p 1 - '0' fill-bytes end
                            r p pt 1 + ret
                        end
                        r i 1 - + dup u8@ '9' == if '0' u8! -1 i+! else dup u8@ 1 + u8! break end
                    again
                end
            end
            p
            let k in
                while k 1 > and-if r k 1 - + u8@ '0' == end do -1 k+! end
                r k pt
            end
        end
    end
end

# ---- Texts kept: in the pool, as C strings

[* | byte:int] -> [*]
word pool-byte
    pool-free @ swap u8!
    pool-free pool-free @ 1 + !
end

[*, addr:ptr | n:int] -> [*]
word pool-append
    let a n in
        n for
            a n + r@ - u8@ pool-byte
        end
    end
end

# The code point's bytes in UTF-8.
[* | v:int] -> [*]
word pool-code-point
    let v in
        v 0x80 < if v pool-byte ret end
        v 0x800 < if v 6 shr 0xc0 bor pool-byte 1
        elif v 0x10000 < if v 12 shr 0xe0 bor pool-byte 2
        else v 18 shr 0xf0 bor pool-byte 3 end
        for v r@ 1 - 6 * shr 63 band 0x80 bor pool-byte end
    end
end

# Into the pool.
[*, addr:ptr | n:int] -> [*]
word pool-str pool-append end

# A copy with a NUL after it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-string
    pool-free @
    let a n start in
        a n pool-append 0 pool-byte
        start n
    end
end

# The text from start on, as a C string of the pool (the text taken back).
[* | start:int] -> [* | path:ptr]
word tb-cstr
    let s in
        pool-free @
        ct-tb s + ct-tb-n @ s - pool-append 0 pool-byte
        ct-tb-n s !
    end
end

# A C string of the bytes.
[*, a:ptr | n:int] -> [* | p:ptr]
word c-copy
    let a n in
        n 1 + ct-alloc
        let p in
            a p n copy-bytes
            p n + 0 u8!
            p
        end
    end
end

[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word c-copy-n dup >r c-copy r> end

# ---- Paths and files

[*, path-addr:ptr | path-len:int] -> [*, dir-addr:ptr | dir-len:int]
word dir-of over swap dir-length end

# The length of the directory part, with its /.
[*, path-addr:ptr | path-len:int] -> [* | n:int]
word dir-length
    let a n in
        n
        begin
            dup 0 == if
                break
            end
            dup 1 - a + u8@ '/' == if
                break
            end
            1 -
        again
    end
end

# An absolute path without its . and .. parts and doubled /.
[* | str:StrRec] -> [* | str:StrRec]
word norm-path
    str-text ct-tb-n @
    let a n s in
        0
        let i in
            while i n < do
                # (a part: from i to the next /)
                while i n < and-if a i + u8@ '/' == end do 1 i+! end
                i
                while i n < and-if a i + u8@ '/' != end do 1 i+! end
                i over -
                let ps pn in
                    pn 0 == a ps + pn "." s= or if
                    elif a ps + pn ".." s= if
                        # (back to the / before the last part)
                        while ct-tb-n @ s > and-if ct-tb ct-tb-n @ + 1 - u8@ '/' != end do
                            ct-tb-n ct-tb-n @ 1 - !
                        end
                        ct-tb-n @ s > if ct-tb-n ct-tb-n @ 1 - ! end
                    else
                        '/' tb-byte a ps + pn tb-append
                    end
                end
            end
        end
        ct-tb-n @ s == if '/' tb-byte end
        s tb-take
    end
end

# The file's path, absolute.
[* | file:File] -> [* | str:StrRec]
word file-abs-path
    let f:File in
        # (source a program.parsed handler added: its name)
        f pg-added if f.path@ f.path_len@ ct-str ret end
        ct-tb-n @
        let s in
            f.path@ u8@ '/' != if
                s ct-tb + 4096 syscall.getcwd 0 > if
                    s ct-tb +
                    0
                    let p m in
                        while p m + u8@ 0 != do
                            1 m+!
                        end
                        ct-tb-n s m + !
                        '/' tb-byte
                    end
                end
            end
            f.path@ f.path_len@ tb-append
            # (without its . and .. parts)
            s tb-take norm-path
        end
    end
end

# A name ending in .sl: a source's, whatever is in the file.
[*, a:ptr | n:int] -> [* | bool]
word im-source-name?
    let a n in n 3 >= and-if a n + 3 - 3 ".sl" s= end end
end

# The two C-string paths name the same file (its device and inode).
[*, path:ptr | path2:ptr] -> [* | bool]
word rp-same-file?
    Stat.size ct-alloc Stat.size ct-alloc
    let p q sp:Stat sq:Stat in
        p sp syscall.newstat 0 != if 0 ret end
        q sq syscall.newstat 0 != if 0 ret end
        sp.dev@ sq.dev@ == sp.ino@ sq.ino@ == and
    end
end

# Nothing of worth is lost when JSON is written to the path: no file is
# there, no regular one, an empty one, or one that starts with a {.
[* | path:ptr] -> [* | bool]
word json-file?
    pool-free @ Stat.size ct-alloc
    let p b st:Stat in
        p st syscall.newstat 0 != if 1 ret end
        st.mode@ 0xf000 band 0x8000 != st.size@ 0 == or if 1 ret end
        p 0 0 syscall.open
        let fd in
            fd 0 < if 1 ret end
            fd b 1 syscall.read
            fd syscall.close drop
            1 != b u8@ '{' == or
        end
    end
end

# A path made absolute (the working directory before it)
# and without its . and .. parts, as realpath gives it (links not followed).
[*, addr:ptr | n:int] -> [* | str:StrRec]
word abs-path-str
    Text.size ct-alloc
    let a n r:Text in
        a r.at! n r.len!
        # (a File's first two fields)
        r as File file-abs-path
    end
end

# The path of a name in a directory (a C
# string).
[*, dir-path:ptr, name-addr:ptr | name-n:int] -> [* | path:ptr]
word path-in
    let d a n in
        d strlen
        let dn in
            dn n + 2 + ct-alloc
            let p in
                d p dn copy-bytes
                p dn + '/' u8!
                a p dn + 1 + n copy-bytes
                p dn + 1 + n + 0 u8!
                p
            end
        end
    end
end

# The real path of the file (its links followed, as realpath gives it),
# in ct-tb's room past ct-tb-n (used before ct-tb grows again); n' 0 when
# it cannot be opened.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word real-path-of
    ct-tb-n @
    let a n s in
        a n tb-append 0 tb-byte
        ct-tb s + 0x200000 0 syscall.open
        let fd in
            ct-tb-n s !
            fd 0 < if 0 0 ret end
            "/proc/self/fd/" tb-append fd tb-dec 0 tb-byte
            ct-tb s + ct-tb s + 8192 + 4096 syscall.readlink
            fd syscall.close drop
            ct-tb-n s !
            dup 0 > if ct-tb s + 8192 + swap else drop 0 0 end
        end
    end
end

# A path's last part.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word file-base
    let a n in
        n
        while dup 0 > and-if a over + 1 - u8@ '/' != end do 1 - end
        let k in a k + n k - end
    end
end

# "[error] failed to remove PATH: REASON", exit 1.
[*, path:ptr | err:int] -> [*]
word clean-fail
    ecap-end
    ct-tb-n @
    let p e s in
        "[error] failed to remove " tb-append p dup strlen tb-append ": " tb-append
        0 e - errno-text tb-append '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        1 exit
    end
end

# The names in the directory (strings), but . and ..
[* | path:ptr] -> [* | list:CtList]
word dir-names
    list-make
    let p l in
        p 0x10000 0 syscall.open
        dup 0 < if p swap clean-fail end
        32768 ct-alloc
        let fd buf in
            begin
                fd buf 32768 syscall.getdents64
                dup 0 < if p swap clean-fail end
                dup 0 == if drop break end
                0
                let got off in
                    while off got < do
                        buf off +
                        let d:DirEntry in
                            d.name.addr dup strlen
                            let na nn in
                                na nn "." s= na nn ".." s= or not if
                                    l 1 na nn ct-str list-push
                                end
                            end
                            d.size@ off+!
                        end
                    end
                end
            again
            fd syscall.close drop
        end
        l
    end
end

# The directories of the path made (the output's directory).
[* | path:ptr] -> [*]
word oa-mkdirs
    dup strlen pool-free @
    let pa pn start in
        pn for
            pa pn r@ - + u8@ '/' == pn r@ - 0 > and if
                pa pn r@ - pool-append 0 pool-byte
                start 0x1ed syscall.mkdir drop
                pool-free start !
            end
        end
    end
end

# A file's text (0 0: it cannot be read).
[* | path:ptr] -> [*, addr:ptr | n:int]
word file-read
    let p in
        p 0 0 syscall.open
        dup 0 < if drop 0 0 ret end
        bc-on @ if 'f' p bc-note-c end
        dup statbuf syscall.fstat drop
        statbuf Stat.size@ dup 1 + ct-alloc 0
        let fd size buf got in
            while got size < do
                fd buf got + size got - syscall.read
                dup 1 < if drop got size! else got+! end
            end
            fd syscall.close drop
            buf got
        end
    end
end

# n bytes read (all of them).
[*, fd:int, addr:ptr | n:int] -> [* | bool]
word read-full
    let fd a n in
        while n 0 > do
            fd a n syscall.read
            dup 0 <= if
                drop 0 ret
            end
            let got in
                got a+! n got - n!
            end
        end
        1
    end
end

# The environment's value of the name (a C string; 0: none).
[*, a:ptr | n:int] -> [* | value:ptr]
word oa-getenv
    let a n in
        envp
        begin
            dup @ dup 0 == if nip ret end
            dup a n env-named? if nip n + 1 + ret end
            drop 8 +
        again
    end
end

# The variable (NAME=value) is named by the n bytes at a
# (its bytes read up to the first that differs: a variable shorter than
# the name may end the stack's memory).
[*, var:ptr, a:ptr | n:int] -> [* | bool]
word env-named?
    let v a n in
        0
        while dup n < do
            v over + u8@ a 2 pick + u8@ != if drop 0 ret end
            1 +
        end
        v swap + u8@ '=' ==
    end
end

# The length of NAME in `NAME:TYPE`, what stands after `global`.
[*, addr:ptr | n:int] -> [* | n:int]
word typed-name-len
    let a n in
        a n ':' index_of_byte dup 0 <= if drop n end
    end
end

# The value of the environment variable named a n (a C
# string), 0 when it is not set.
[*, a:ptr | n:int] -> [* | addr:ptr]
word env-value getenv if drop else 2drop 0 end end

# The variable as a flag: 1 (1, true, yes, on), 0 (0, false, no, off, in any
# case), -1 (unset, or another value).
[*, a:ptr | n:int] -> [* | bool]
word rp-env-flag
    oa-getenv
    dup 0 == if drop -1 ret end
    dup strlen
    ct-tb-n @
    let a n s in
        n for a n + r@ - u8@ dup is? ['A'..'Z'] if 32 + end tb-byte end
        ct-tb s + n
        let la ll in
            ct-tb-n s !
            la ll "1" s= la ll "true" s= or la ll "yes" s= or la ll "on" s= or if 1 ret end
            la ll "0" s= la ll "false" s= or la ll "no" s= or la ll "off" s= or if 0 ret end
        end
        -1
    end
end

# Colours, decided by: L2_FORCE_COLOR, CLICOLOR_FORCE, NO_COLOR, CLICOLOR,
# then whether fd is a terminal.
[* | fd:Fd] -> [* | bool]
word color-on?
    let fd in
        "L2_FORCE_COLOR" rp-env-flag dup 0 >= if 1 == ret end drop
        "CLICOLOR_FORCE" rp-env-flag 1 == if 1 ret end
        "NO_COLOR" oa-getenv if 0 ret end
        "CLICOLOR" rp-env-flag 0 == if 0 ret end
        fd isatty
    end
end

# The l2s executable (a C string) that runs l2s again (--watch's builds,
# the REPL's), whose commit --version prints and whose identity the build
# cache keeps: l2s's own (libl2s's, in a host, the tree's).
[*] -> [* | path:ptr]
word l2s-exe "/proc/self/exe" drop end

# The time, in nanoseconds.
[*] -> [* | ns:any]
word now-ns
    asm-scr dup 0 swap syscall.clock_gettime drop
    dup @ 1000000000 * swap 8 + @ +
end

# The descriptor --watch gave the build (L2S_WATCH_FD), where it tells the
# files it embeds; -1: none (or another file has the number by now).
[*] -> [* | fd:int]
word watch-fd
    "L2S_WATCH_FD" oa-getenv dup 0 == if drop -1 ret end
    dup strlen dec-of
    let fd in
        fd statbuf syscall.fstat 0 < if -1 ret end
        # (a file with no name: the memfd)
        statbuf Stat.mode@ 0xf000 band 0x8000 == statbuf Stat.nlink@ 0 == and if fd else -1 end
    end
end

# A file the linker takes (.o, .a, or a .so).
[*, addr:ptr | n:int] -> [* | bool]
word link-file?
    let a n in
        n 2 > if
            a n + 2 - 2 ".o" s= a n + 2 - 2 ".a" s= or if
                1 ret
            end
        end
        a n ".so" has-text?
    end
end

# The file is in the directory.
[*, dir:ptr, dn:int, file:ptr | fn:int] -> [* | bool]
word lib-there?
    pool-free @
    let d dn f fn start in
        d dn pool-append "/" pool-append f fn pool-append 0 pool-byte
        start file-there?
        pool-free start !
    end
end

# -l's file (libNAME.so for a plain name) is in an -L directory or one of
# the system's library directories.
[*, addr:ptr | n:int] -> [* | bool]
word lib-installed?
    let a n in
        a n "/" has-text? if
            pool-free @ a n c-string drop file-there? swap pool-free swap ! ret
        end
        a n ".so" has-text? a n ".a" has-text? or not
        # (:FILE: the file itself)
        a u8@ ':' == if drop 0 1 a+! -1 n+! end
        pool-free @
        let plain start in
            plain if "lib" pool-append a n pool-append ".so" pool-append else a n pool-append end
            start pool-free @ start -
            let f fn in
                0 1
                let hit i in
                    while i argc < hit 0 == and do
                        argv i 8 * + @ dup strlen
                        let b bn in
                            b bn "-L" s= i 1 + argc < and if
                                argv i 1 + 8 * + @ dup strlen f fn lib-there? hit!
                            elif b bn "-L" starts_with? bn 2 > and if
                                b 2 + bn 2 - f fn lib-there? hit!
                            end
                        end
                        1 i+!
                    end
                    hit 0 == if "/lib64" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib64" f fn lib-there? hit! end
                    hit 0 == if "/lib" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib" f fn lib-there? hit! end
                    hit 0 == if "/usr/local/lib" f fn lib-there? hit! end
                    hit 0 == if "/lib/x86_64-linux-gnu" f fn lib-there? hit! end
                    hit 0 == if "/usr/lib/x86_64-linux-gnu" f fn lib-there? hit! end
                    pool-free start !
                    hit
                end
            end
        end
    end
end

# -l with alternatives, NAME|NAME2|... (a library whose file name differs
# by version, as OpenSSL's libssl.so.3 and libssl.so.4): the first one
# installed, else the first.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word lib-choose
    let a n in
        a n '|' oa-chr dup 0 < if drop a n ret end
        a swap a n
        let fa fk p m in
            begin
                p m '|' oa-chr dup 0 < if drop m end
                let k in
                    p k lib-installed? if p k ret end
                    k m >= if fa fk ret end
                    k 1 + p+! m k - 1 - m!
                end
            again
        end
    end
end

# -l's argument, as ld gets it (alternatives: the first installed; :FILE, as
# FILE with .so or .a in it: the file of that name).
[*, addr:ptr | n:int] -> [*]
word tb-lib
    lib-choose
    let a n in
        # (:FILE, the exact file name, as ld's)
        a u8@ ':' == if
            " -l:" tb-append a 1 + n 1 - tb-quote ret
        end
        a n "/" has-text? if
            a n tb-quoted ret
        end
        a n ".so" has-text? a n ".a" has-text? or if
            " -l:" tb-append a n tb-quote ret
        end
        " -l" tb-append a n tb-quote
    end
end

# ---- Records sorted

# The n records of size bytes at recs sorted, stably (a merge sort; le the records' order, by address).
[*, recs:ptr, n:int, size:int | le:ptr(x:any y:any -> bool)] -> [*]
word np-msort
    let recs n size le in
        n 2 < if ret end
        n size * halloc
        recs 1
        let tmp src w in
            while w n < do
                0
                let lo in
                    while lo n < do
                        lo w + n min lo w 2 * + n min
                        let mid hi in
                            lo mid lo
                            let i j k in
                                while k hi < do
                                    j hi >= or-if
                                        i mid < and-if
                                            src i size * + src j size * + le call
                                        end
                                    end
                                    if
                                        tmp k size * + src i size * + size memcpy 2drop 1 i+!
                                    else
                                        tmp k size * + src j size * + size memcpy 2drop 1 j+!
                                    end
                                    1 k+!
                                end
                            end
                        end
                        w 2 * lo+!
                    end
                end
                # (the merged run back where the next merge reads it)
                src tmp n size * memcpy 2drop
                w 2 * w!
            end
            tmp hfree
        end
    end
end

# ---- Bytes kept in a buffer that grows

# A buffer (oa-buf).
struct OaBuf
    field a ptr         # its bytes
    field n int         # how many are used
    field cap int       # its room
end

# Room for need more bytes (and 8 to spare) in the buffer at
# var, which doubles as it grows.
[*, var:OaBuf | need:int] -> [*]
word oa-room
    let v:OaBuf need in
        v.n@ need + 8 + v.cap@ > if
            v.cap@ 2 * v.n@ need + 64 + max
            let cap in
                v.a@ cap hrealloc
                dup 0 == if "out of memory" l2s-die end
                v.a!
                cap v.cap!
            end
        end
    end
end

# The buffer at var freed.
[* | var:OaBuf] -> [*]
word oa-unbuf
    let v:OaBuf in
        v.a@ if v.a@ hfree end
        0 v.a! 0 v.n! 0 v.cap!
    end
end

# The bytes appended to the buffer at var.
[*, var:OaBuf, a:ptr | n:int] -> [*]
word oa-put
    let v:OaBuf a n in
        v n oa-room
        v.a@ v.n@ + a n memcpy 2drop
        n v.n+!
    end
end

[* | s:ptr] -> [* | n:int]
word c-strlen
    dup
    while dup u8@ 0 != do 1 + end
    swap -
end

[* | int] -> [* | bool]
word c-isdigit dup '0' >= swap '9' <= and end
[* | int] -> [* | bool]
word c-isalpha 32 bor dup 'a' >= swap 'z' <= and end
[* | int] -> [* | bool]
word c-isalnum dup c-isdigit swap c-isalpha or end
