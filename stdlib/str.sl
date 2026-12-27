# str - string utilities
#
#   "key = value" "=" index_of                # 4
#   "a,b,,c" 44 split_char                    # a string list: a b "" c
#   dup 1 strlist_get puts  strlist_free      # b
#   "a-b-c" "-" "+" replace                   # a new string: a+b+c
#   2dup puts str_free
#   "0x1F" parse_int                          # 31 1 (value, ok)
#   255 int>hex puts                          # ff
#   "héllo" utf8_count                        # 5 code points (6 bytes)
#   "héllo"
#   while dup 0 > do utf8_next puti cr end 2drop    # each code point
#
# Strings are addr len pairs.  The words that build a string (str_copy,
# str_cat, to_upper, to_lower, replace, join) return a new one,
# NUL-terminated: free it with str_free.  split, split_char, trim and the
# search words give parts of their input.  int>str, int>hex and int>base
# write to a static buffer that the next of these calls overwrites (copy
# the result with str_copy to keep it).
#
# A string list is a dynamic array (dyn_arr.sl) holding each string's
# address and length: strlist_new, strlist_push, strlist_len,
# strlist_get, strlist_free (which frees the list, not the strings).
#
# mem.sl (imported by stdlib.sl) has strlen, streq, strcmp and
# index_of_byte.

import stdlib.sl
import strbuf.sl
import dyn_arr.sl
import quot.sl

# ---------------------------------------------------------------------------
#  Bytes
# ---------------------------------------------------------------------------

#is_space? [* | byte:byte] -> [* | flag:flag]
# 1 for ASCII white space: space, tab, newline, vertical tab, form feed,
# carriage return.
word is_space?
    dup 32 == swap 9 - 5 u< or
end

#is_digit? [* | byte:byte] -> [* | flag:flag]
# 1 for an ASCII digit 0-9, else 0.
word is_digit? 48 - 10 u< end

#is_upper? [* | byte:byte] -> [* | flag:flag]
# 1 for an ASCII uppercase letter A-Z, else 0.
word is_upper? 65 - 26 u< end

#is_lower? [* | byte:byte] -> [* | flag:flag]
# 1 for an ASCII lowercase letter a-z, else 0.
word is_lower? 97 - 26 u< end

#is_alpha? [* | byte:byte] -> [* | flag:flag]
# An ASCII letter.
word is_alpha? dup is_upper? swap is_lower? or end

#is_alnum? [* | byte:byte] -> [* | flag:flag]
# 1 for an ASCII letter or digit, else 0.
word is_alnum? dup is_alpha? swap is_digit? or end

#is_hex_digit? [* | byte:byte] -> [* | flag:flag]
# 1 for 0-9, a-f or A-F, else 0.
word is_hex_digit? dup is_digit? swap 32 bor 97 - 6 u< or end

#char_upper [* | byte:byte] -> [* | byte:byte]
# An ASCII lowercase letter in upper case; other bytes as they are.
word char_upper dup is_lower? if 32 - end end

#char_lower [* | byte:byte] -> [* | byte:byte]
# An ASCII uppercase letter in lower case; other bytes as they are.
word char_lower dup is_upper? if 32 + end end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#starts_with? [*, addr:ptr, len:int, prefix_addr:ptr | prefix_len:int] -> [* | flag:flag]
# 1 when the string begins with prefix, else 0.
word starts_with?
    dup 3 pick > if 2drop 2drop 0 ret end
    >r nip r> memeq
end

#ends_with? [*, addr:ptr, len:int, suffix_addr:ptr | suffix_len:int] -> [* | flag:flag]
# 1 when the string ends with suffix, else 0.
word ends_with?
    with s n p m in
        m @ n @ > if 0 else s @ n @ + m @ - p @ m @ memeq end
    end
end

#ltrim [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The string without its leading white space (see is_space?).
word ltrim
    while dup if over u8@ is_space? else 0 end do
        1 - swap 1 + swap
    end
end

#rtrim [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The string without its trailing white space.
word rtrim
    while dup if 2dup + 1 - u8@ is_space? else 0 end do
        1 -
    end
end

#trim [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The string without white space at either end.
word trim
    ltrim rtrim
end

#__str_find [*, s:ptr, n:int, sub:ptr, m:int | start:int] -> [* | index:int]
# The index of the first occurrence of the m bytes at sub (two at least) at
# start or after it, or -1; start is 0 to n - m.  Sixteen places at a time:
# those whose first and last bytes are sub's are compared whole.
:asm __str_find [*, s:ptr:rdi, n:int:rcx, sub:ptr:rsi, m:int:rdx | start:int:rax] -> [* | index:int:rax] {
    mov r8, rdi
    mov r10, rdi
    add r10, rcx
    sub r10, rdx           ; the last place
    add rdi, rax           ; the places looked at
    movzx eax, byte [rsi]
    lea rcx, [rdi + 15]
    cmp rcx, r10
    ja .few
    movzx ecx, byte [rsi + rdx - 1]
    movd xmm1, eax
    movd xmm2, ecx
    punpcklbw xmm1, xmm1
    punpcklbw xmm2, xmm2
    punpcklwd xmm1, xmm1
    punpcklwd xmm2, xmm2
    pshufd xmm1, xmm1, 0
    pshufd xmm2, xmm2, 0
.block:
    movdqu xmm0, [rdi]
    movdqu xmm3, [rdi + rdx - 1]
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm3, xmm2
    pand xmm0, xmm3
    pmovmskb r9d, xmm0
    test r9d, r9d
    jnz .places
.next:
    add rdi, 16
    lea rax, [rdi + 15]
    cmp rax, r10
    jbe .block
    cmp rdi, r10
    ja .none
    lea rdi, [r10 - 15]    ; the last sixteen, some of them seen before
    jmp .block
.few:
    ; fewer than sixteen places: those with the first byte, one by one
    mov rcx, r10
    sub rcx, rdi
    xor r9d, r9d
.few_next:
    cmp byte [rdi + rcx], al
    jne .few_not
    bts r9d, ecx
.few_not:
    dec rcx
    jns .few_next
    test r9d, r9d
    jz .none
.places:
    bsf r11d, r9d
    add r11, rdi
    mov ecx, 8
    cmp rdx, 8
    jb .bytes
.cells:
    mov rax, [r11 + rcx - 8]
    cmp rax, [rsi + rcx - 8]
    jne .not
    add rcx, 8
    cmp rcx, rdx
    jb .cells
    mov rax, [r11 + rdx - 8]
    cmp rax, [rsi + rdx - 8]
    jne .not
.found:
    mov rax, r11
    sub rax, r8
    jmp .done
.bytes:
    mov rcx, rdx
.byte:
    movzx eax, byte [r11 + rcx - 1]
    cmp al, [rsi + rcx - 1]
    jne .not
    dec rcx
    jnz .byte
    jmp .found
.not:
    lea eax, [r9 - 1]
    and r9d, eax           ; the next place
    jnz .places
    jmp .next
.none:
    mov rax, -1
.done:
}
;

#index_of_from [*, addr:ptr, len:int, sub_addr:ptr, sub_len:int | start:int] -> [* | index:int]
# The index of the first occurrence of sub at or after start, or -1.  An
# empty sub is found at start itself (when start is within the string).
word index_of_from
    with s n sub m start in
        start @ 0 < start @ n @ > or if -1 ret end
        m @ 0 == if start @ ret end
        n @ m @ - start @ < if -1 ret end
        m @ 1 == if
            s @ start @ + n @ start @ - sub @ u8@ index_of_byte
            dup 0 >= if start @ + end ret
        end
        s @ n @ sub @ m @ start @ __str_find
    end
end

#index_of [*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | index:int]
# The index of the first occurrence of sub, or -1 (0 for an empty sub).
word index_of 0 index_of_from end

#last_index_of [*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | index:int]
# The index of the last occurrence of sub, or -1 (len for an empty sub).
word last_index_of
    with s n sub m in
        m @ n @ > if -1 ret end
        m @ 0 == if n @ ret end
        # the places from the last on: those of sub's first byte
        n @ m @ - 1 +
        begin
            s @ swap sub @ u8@ last_index_of_byte
            ?ret
            s @ over + sub @ m @ memeq if ret end
        again
    end
end

#contains? [*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | flag:flag]
# 1 when sub occurs in the string (an empty sub always does), else 0.
word contains? index_of 0 >= end

#count_byte [*, addr:ptr, len:int | byte:byte] -> [* | n:int]
# The number of occurrences of the byte in the string.
:asm count_byte [*, addr:ptr:rsi, len:int:rcx | byte:byte:rax] -> [* | n:int:rdx] {
    xor edx, edx
    cmp rax, 255
    ja .done               ; not a byte value: none
    cmp rcx, 16
    jl .bytes
    movd xmm1, eax         ; the byte, sixteen times
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
    pxor xmm2, xmm2        ; the two halves' counts
    pxor xmm3, xmm3
.blocks:
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1     ; -1 for each
    pxor xmm4, xmm4
    psubb xmm4, xmm0
    psadbw xmm4, xmm3
    paddq xmm2, xmm4
    add rsi, 16
    sub rcx, 16
    cmp rcx, 16
    jge .blocks
    movhlps xmm3, xmm2
    paddq xmm2, xmm3
    movq rdx, xmm2
.bytes:
    test rcx, rcx
    jle .done
.byte:
    xor edi, edi
    cmp al, [rsi]
    sete dil
    add rdx, rdi
    inc rsi
    dec rcx
    jnz .byte
.done:
}
;

#count_of [*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | n:int]
# The number of non-overlapping occurrences of sub (0 for an empty sub).
word count_of
    0 0 with s n sub m count pos in
        m @ 0 == if 0 ret end
        begin
            s @ n @ sub @ m @ pos @ index_of_from
            dup 0 < if drop count @ ret end
            m @ + pos swap !
            count count @ 1 + !
        again
    end
end

# ---------------------------------------------------------------------------
#  String lists, splitting and joining
# ---------------------------------------------------------------------------

#strlist_new [*] -> [* | own sl:ptr]
# An empty string list.
word strlist_new 16 da_new end
must-use

#strlist_push [*, own sl:ptr, addr:ptr | len:int] -> [* | own sl:ptr]
# Adds a string at the end (the list may move: use the one returned).
word strlist_push >r da_push r> da_push end

#strlist_len [* | sl:ptr] -> [* | n:int]
# The number of strings in the list.
word strlist_len da_len 2 / end

#strlist_get [*, sl:ptr | i:int] -> [*, addr:ptr | len:int]
# String i, from 0.
word strlist_get 2 * 2dup da_get -rot 1 + da_get end

#strlist_free [* | sl:ptr] -> [*]
# Frees the list (the strings it points to are not freed).
word strlist_free da_free end

#split [*, addr:ptr, len:int, sep_addr:ptr | sep_len:int] -> [* | own sl:ptr]
# The parts of the string between occurrences of sep, as a string list of
# parts of the string itself.  Empty parts are kept ("a,,b" gives a, "",
# b); an empty sep gives the whole string as the only part.
word split
    0 with s n sep m pos in
        strlist_new
        m @ 0 == if s @ n @ strlist_push ret end
        begin
            s @ n @ sep @ m @ pos @ index_of_from
            dup 0 < if
                drop s @ pos @ + n @ pos @ - strlist_push ret
            end
            >r s @ pos @ + r@ pos @ - strlist_push
            r> m @ + pos swap !
        again
    end
end

#split_char [*, addr:ptr, len:int | byte:byte] -> [* | own sl:ptr]
# The parts of the string between occurrences of the byte (see split).
word split_char
    0 with s n c pos in
        strlist_new
        begin
            s @ pos @ + n @ pos @ - c @ index_of_byte
            dup 0 < if
                drop s @ pos @ + n @ pos @ - strlist_push ret
            end
            >r s @ pos @ + r@ strlist_push
            r> pos @ + 1 + pos swap !
        again
    end
end

#lines [*, addr:ptr | len:int] -> [* | own sl:ptr]
# The lines of a text, as a string list of parts of it (free it with
# strlist_free): split at each newline, where a final newline ends the
# last line and does not start another ("" has no lines).  A carriage
# return before a newline stays in its line.
word lines
    with s n in
        n @ 0 == if strlist_new ret end
        s @ n @ + 1 - u8@ 10 == if n n @ 1 - ! end
        s @ n @ 10 split_char
    end
end

#join [*, sl:ptr, sep_addr:ptr | sep_len:int] -> [*, own addr:ptr | len:int]
# The strings of the list with sep between them, as a new string.
word join
    with sl sep m in
        64 strbuf_new
        sl @ strlist_len for
            sl @ strlist_len r@ -
            dup 0 > if swap sep @ m @ strbuf_append swap end
            sl @ swap strlist_get strbuf_append
        end
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  New strings
# ---------------------------------------------------------------------------

#str_copy [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string (NUL-terminated); free it with str_free.
word str_copy
    0 max
    let a n in
        n 1 + halloc a n memcpy
        2dup + 0 u8!
    end
end

#str_cat [*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]
# A new string: the first followed by the second (free it with str_free).
word str_cat
    let a an b bn in
        an 0 max an! bn 0 max bn!
        an bn + 1 + halloc
        dup a an memcpy 2drop
        dup an + b bn memcpy + 0 u8!
        an bn +
    end
end

#__ascii_flip [*, addr:ptr, len:int | first:byte] -> [*]
# Turns the letters first to first + 25 ('A' or 'a') to the other case, in
# place.
:asm __ascii_flip [*, addr:ptr:rdi, len:int:rcx | first:byte:rax] -> [*] {
    ; 16 bytes at a time, then one by one (rdi the place, rcx the bytes left)
    cmp rcx, 16
    jl .bytes
    ; a byte moved so that first is the least signed one is a letter when it
    ; is one of the 26 least
    mov edx, 128
    sub edx, eax
    movd xmm1, edx
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
    mov edx, 0x9a9a9a9a    ; -128 + 26
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x20202020
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
.blocks:
    movdqu xmm0, [rdi]
    movdqa xmm4, xmm0
    paddb xmm4, xmm1
    movdqa xmm5, xmm2
    pcmpgtb xmm5, xmm4
    pand xmm5, xmm3
    pxor xmm0, xmm5
    movdqu [rdi], xmm0
    add rdi, 16
    sub rcx, 16
    cmp rcx, 16
    jge .blocks
.bytes:
    test rcx, rcx
    jle .done
.byte:
    movzx edx, byte [rdi]
    sub edx, eax
    cmp edx, 26
    jae .next
    xor byte [rdi], 32
.next:
    inc rdi
    dec rcx
    jnz .byte
.done:
}
;

#to_upper! [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# Turns the ASCII letters of the string to upper case, in place.
word to_upper! 2dup 'a' __ascii_flip end

#to_lower! [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# Turns the ASCII letters of the string to lower case, in place.
word to_lower! 2dup 'A' __ascii_flip end

#to_upper [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string with its ASCII letters in upper case.
word to_upper str_copy to_upper! end

#to_lower [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A copy of the string with its ASCII letters in lower case (free it with
# str_free).
word to_lower str_copy to_lower! end

#replace [*, addr:ptr, len:int, old_addr:ptr, old_len:int, new_addr:ptr | new_len:int] -> [*, own addr:ptr | len:int]
# A copy of the string with every (non-overlapping) occurrence of old
# replaced by new; an empty old replaces nothing.
word replace
    0 with s n old m new k pos in
        n @ 16 + strbuf_new
        m @ 0 > if
            begin
                s @ n @ old @ m @ pos @ index_of_from
                dup 0 < if drop break end
                >r s @ pos @ + r@ pos @ - strbuf_append
                new @ k @ strbuf_append
                r> m @ + pos swap !
            again
        end
        s @ pos @ + n @ pos @ - strbuf_append
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Numbers
# ---------------------------------------------------------------------------

#digit_value [*, byte:byte | base:int] -> [* | value:int]
# The value of a digit in base (2 to 36: 0-9, then the letters, either
# case), or -1 for a byte that is no digit of that base.
word digit_value
    swap __digit_value dup rot < not if drop -1 end
end

#__digit_value [* | byte:byte] -> [* | value:int]
# 0-9 for digits, 10-35 for letters (either case), 99 for anything else.
word __digit_value
    dup is_digit? if 48 - ret end
    dup is_alpha? if 32 bor 87 - ret end
    drop 99
end

#parse_base [*, addr:ptr, len:int | base:int] -> [*, value:int | ok:flag]
# An unsigned number written in base 2 to 36 (letters in either case for
# digits past 9).  ok is 0 (and value 0) when the string is empty, holds
# anything but digits, or the number does not fit in 64 bits.
:asm parse_base [*, addr:ptr:rsi, len:int:rcx | base:int:r8] -> [*, value:int:rax | ok:flag:rdi] {
    ; rax the value, r9d the digit; edi stays 0 up to .ok
    xor eax, eax
    xor edi, edi
    test rcx, rcx
    jz .done
    lea rdx, [r8 - 2]
    cmp rdx, 34            ; base 2 to 36
    ja .done
    test rcx, rcx
    jl .ok
.next:
    movzx edx, byte [rsi]
    lea r9d, [rdx - 48]
    cmp r9d, 10
    jb .digit
    or edx, 32
    lea r9d, [rdx - 97]
    cmp r9d, 26
    jae .bad
    add r9d, 10
.digit:
    cmp r9, r8
    jae .bad
    mul r8                 ; value * base + digit must fit in 64 bits
    jc .bad
    add rax, r9
    jc .bad
    inc rsi
    dec rcx
    jnz .next
.ok:
    mov edi, 1
    jmp .done
.bad:
    xor eax, eax
.done:
}
;

#__base_prefix [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | base:int]
# Reads a 0x, 0b or 0o prefix (either case) followed by at least one more
# byte: the rest of the string and its base, else the string and 10.
word __base_prefix
    dup 2 > if over u8@ 48 == if
        over 1 + u8@ 32 bor
        dup 120 == if
            drop 16
        elif dup 98 == if
            drop 2
        elif dup 111 == if
            drop 8
        else
            drop 0
        end
        dup if >r 2 - swap 2 + swap r> ret end
        drop
    end end
    10
end

#parse_int [*, addr:ptr | len:int] -> [*, value:int | ok:flag]
# An integer: an optional sign, then decimal digits, or 0x and hex digits,
# 0b and binary digits, or 0o and octal digits.  A decimal number must fit
# the signed 64-bit range; the others may use all 64 bits
# (0xffffffffffffffff is -1).  ok is 0 (and value 0) for anything else.
word parse_int
    0 with s n negative in
        n @ 0 > if
            s @ u8@ 45 == s @ u8@ 43 == or if
                s @ u8@ 45 == negative swap !
                s s @ 1 + ! n n @ 1 - !
            end
        end
        s @ n @ __base_prefix
        with base in
            base @ parse_base
            not if drop 0 0 ret end
            base @ 10 == if
                negative @ if
                    dup 1 63 shl u> if drop 0 0 ret end
                    neg
                else
                    dup 0 < if drop 0 0 ret end
                end
            else
                negative @ if neg end
            end
            1
        end
    end
end
wrapping

#parse_hex [*, addr:ptr | len:int] -> [*, value:int | ok:flag]
# Hexadecimal digits, with or without 0x in front, up to 64 bits.
word parse_hex
    dup 2 > if over u8@ 48 == if over 1 + u8@ 32 bor 120 == if
        2 - swap 2 + swap
    end end end
    16 parse_base
end

# The buffer int>base writes to, in .bss.
#__str_reserve [*] -> [*]
word __str_reserve
end
immediate compile-only
__str_reserve

#__str_num_buf [*] -> [* | addr:ptr]
# The static 72-byte buffer int>str, int>hex and int>base write to.
:asm __str_num_buf [*] -> [* | addr:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 96
}
;

#int>base [*, n:int | base:int] -> [*, tmp addr:ptr | len:int]
# n as an unsigned number in base 2 to 36 (lowercase letters), in a static
# buffer that the next int>str, int>hex or int>base call overwrites; ""
# for another base.
word int>base
    with n base in
        base @ 2 < base @ 36 > or if __str_num_buf 0 ret end
        __str_num_buf dup n @ base @ 0 uint>buf over -
    end
end

#int>hex [* | n:int] -> [*, tmp addr:ptr | len:int]
# n in hexadecimal (unsigned, lowercase, no prefix), as int>base.
word int>hex 16 int>base end

#int>str [* | n:int] -> [*, tmp addr:ptr | len:int]
# n in signed decimal, as int>base.
word int>str
    __str_num_buf swap                  # buf n
    dup 0 < if
        over 45 u8! neg over 1 +
    else
        over
    end
    swap 10 0 uint>buf over -
end
wrapping

# ---------------------------------------------------------------------------
#  UTF-8
# ---------------------------------------------------------------------------

#utf8_decode [*, addr:ptr | len:int] -> [*, cp:int | size:int]
# The code point the bytes start with and the number of bytes it takes.
# A byte that does not start a well-formed sequence (a continuation byte,
# an overlong form, a surrogate, a value past U+10FFFF, a sequence cut
# short) gives U+FFFD (65533) and size 1; no bytes give -1 and 0.
word utf8_decode
    dup 0 == if drop drop -1 0 ret end
    over u8@ dup 128 < if nip nip 1 ret end
    let a n c in
        # (a continuation byte, or a start only of overlong forms)
        c 0xc2 < if 65533 1 ret end
        c 0xe0 < if
            n 2 < if 65533 1 ret end
            a 1 + u8@ 0xc0 band 0x80 != if 65533 1 ret end
            c 31 band 6 shl a 1 + u8@ 63 band bor 2 ret
        end
        c 0xf0 < if
            n 3 < if 65533 1 ret end
            a 1 + u8@ 0xc0 band 0x80 != a 2 + u8@ 0xc0 band 0x80 != or if 65533 1 ret end
            c 15 band 12 shl a 1 + u8@ 63 band 6 shl bor a 2 + u8@ 63 band bor c!
            # an overlong form or a surrogate
            c 0x800 < c 0xd800 - 0x800 u< or if 65533 1 ret end
            c 3 ret
        end
        c 0xf8 >= n 4 < or if 65533 1 ret end
        a 1 + u8@ 0xc0 band 0x80 != a 2 + u8@ 0xc0 band 0x80 != or a 3 + u8@ 0xc0 band 0x80 != or if 65533 1 ret end
        c 7 band 18 shl a 1 + u8@ 63 band 12 shl bor a 2 + u8@ 63 band 6 shl bor a 3 + u8@ 63 band bor c!
        # an overlong form, or past U+10FFFF
        c 0x10000 - 0x100000 u>= if 65533 1 ret end
        c 4
    end
end

#utf8_next [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | cp:int]
# Decodes the first code point (see utf8_decode) and steps past it: the
# rest of the string and the code point.
word utf8_next
    2dup utf8_decode
    with cp size in
        swap size @ + swap size @ -
        cp @
    end
end

#utf8_count [*, addr:ptr | len:int] -> [* | n:int]
# The number of code points (each malformed byte counts as one).
word utf8_count
    0 -rot
    while dup 0 > do
        # eight ASCII bytes are eight code points
        dup 8 >= if over @ 0x8080808080808080 band 0 == else 0 end if
            8 - swap 8 + swap rot 8 + -rot
        else
            utf8_next drop rot 1 + -rot
        end
    end
    2drop
end

#utf8_valid? [*, addr:ptr | len:int] -> [* | flag:flag]
# 1 when the bytes are well-formed UTF-8.
word utf8_valid?
    while dup 0 > do
        dup 8 >= if over @ 0x8080808080808080 band 0 == else 0 end if
            8 - swap 8 + swap
        else
            2dup utf8_decode
            with cp size in
                cp @ 65533 == size @ 1 == and if 2drop 0 ret end
                swap size @ + swap size @ -
            end
        end
    end
    2drop 1
end

#utf8_encode [*, buf:ptr | cp:int] -> [* | n:int]
# Writes the code point as UTF-8 at buf (up to 4 bytes) and gives the
# number of bytes; a value that is no code point (negative, a surrogate,
# past U+10FFFF) is written as U+FFFD.
word utf8_encode
    with buf cp in
        cp @ 0 < cp @ 1114111 > or cp @ 55296 >= cp @ 57343 <= and or if
            cp 65533 !
        end
        cp @ 128 < if buf @ cp @ u8! 1 ret end
        cp @ 2048 < if
            buf @ cp @ 6 shr 192 bor u8!
            buf @ 1 + cp @ 63 band 128 bor u8!
            2 ret
        end
        cp @ 65536 < if
            buf @ cp @ 12 shr 224 bor u8!
            buf @ 1 + cp @ 6 shr 63 band 128 bor u8!
            buf @ 2 + cp @ 63 band 128 bor u8!
            3 ret
        end
        buf @ cp @ 18 shr 240 bor u8!
        buf @ 1 + cp @ 12 shr 63 band 128 bor u8!
        buf @ 2 + cp @ 6 shr 63 band 128 bor u8!
        buf @ 3 + cp @ 63 band 128 bor u8!
        4
    end
end

#strbuf_append_utf8 [*, sb:ptr | cp:int] -> [* | sb:ptr]
# Appends the code point as UTF-8.
word strbuf_append_utf8
    with sb cp in
        sb @ 4 strbuf_reserve
        dup strbuf_data over strbuf_len + cp @ utf8_encode
        over strbuf_len + over 8 + swap !
    end
end

# ---------------------------------------------------------------------------
#  Glob patterns
# ---------------------------------------------------------------------------

#__str_glob_class [*, c, p:ptr, pn:int | i:int] -> [*, matched:flag | next:int]
# Matches the byte c against the class at p[i] ("[abc]", "[a-z]", "[!x]"
# or "[^x]"):
# whether it matched, and the index after the class (i itself when the
# class has no "]").
word __str_glob_class
    with c p pn i in
        i @ 1 + 0 0
        with j ng m in
            j @ pn @ < if p @ j @ + u8@ dup '!' == swap '^' == or if 1 ng swap ! j @ 1 + j swap ! end end
            j @
            with start in
                begin
                    j @ pn @ >= if 0 i @ ret end
                    p @ j @ + u8@ ']' == j @ start @ > and if break end
                    j @ 2 + pn @ < if
                        p @ j @ + 1 + u8@ '-' == p @ j @ + 2 + u8@ ']' != and
                    else
                        0
                    end
                    if
                        c @ p @ j @ + u8@ >= c @ p @ j @ + 2 + u8@ <= and if 1 m swap ! end
                        j @ 3 + j swap !
                    else
                        c @ p @ j @ + u8@ == if 1 m swap ! end
                        j @ 1 + j swap !
                    end
                again
                m @ ng @ if not end j @ 1 +
            end
        end
    end
end

#glob_match? [*, addr:ptr, len:int, pattern_addr:ptr | pattern_len:int] -> [* | flag:flag]
# 1 when the whole string matches the glob pattern: * matches any run of
# bytes, ? any one byte, [abc] [a-z] a byte of the class, [!abc] (or
# [^abc]) a byte not in it; any other byte matches itself, as fnmatch's.
word glob_match?
    with s sn p pn in
        0 0 -1 0
        with si pi star mark in
            begin
                si @ sn @ >= if break end
                pi @ pn @ < if p @ pi @ + u8@ else 0 end
                with pc in
                    pi @ pn @ < pc @ '*' == and if
                        pi @ star swap ! si @ mark swap ! pi @ 1 + pi swap !
                    else
                        0
                        pi @ pn @ < if
                            pc @ '?' == if
                                drop 1 pi @ 1 + pi swap !
                            else
                                pc @ '[' == if
                                    s @ si @ + u8@ p @ pn @ pi @ __str_glob_class
                                    dup pi @ == if
                                        2drop
                                        s @ si @ + u8@ '[' == if drop 1 pi @ 1 + pi swap ! end
                                    else
                                        swap if pi swap ! drop 1 else drop end
                                    end
                                else
                                    s @ si @ + u8@ pc @ == if drop 1 pi @ 1 + pi swap ! end
                                end
                            end
                        end
                        if
                            si @ 1 + si swap !
                        else
                            star @ 0 < if 0 ret end
                            star @ 1 + pi swap ! mark @ 1 + dup mark swap ! si swap !
                        end
                    end
                end
            again
            begin
                pi @ pn @ < if p @ pi @ + u8@ '*' == else 0 end
                not if break end
                pi @ 1 + pi swap !
            again
            pi @ pn @ ==
        end
    end
end

# ---------------------------------------------------------------------------
#  More text helpers
# ---------------------------------------------------------------------------
#str_cut [*, addr:ptr, len:int | byte:byte] -> [*, head_addr:ptr, head_len:int, tail_addr:ptr, tail_len:int | found:flag]
# The string split at the first occurrence of the byte: the part before it,
# the part after it, and 1; without one, the whole string, an empty tail
# at its end, and 0.
word str_cut
    with a n c in
        a @ n @ c @ index_of_byte
        dup 0 < if
            drop a @ n @ a @ n @ + 0 0
        else
            with i in a @ i @ a @ i @ + 1 + n @ i @ - 1 - 1 end
        end
    end
end

#strip_prefix [*, addr:ptr, len:int, prefix_addr:ptr | prefix_len:int] -> [*, addr:ptr, len:int | found:flag]
# The string without the prefix, and 1, when it starts with it; else the
# string and 0.
word strip_prefix
    with a n p pn in
        a @ n @ p @ pn @ starts_with? if
            a @ pn @ + n @ pn @ - 1
        else
            a @ n @ 0
        end
    end
end

#strip_suffix [*, addr:ptr, len:int, suffix_addr:ptr | suffix_len:int] -> [*, addr:ptr, len:int | found:flag]
# The string without the suffix, and 1, when it ends with it; else the
# string and 0.
word strip_suffix
    with a n p pn in
        a @ n @ p @ pn @ ends_with? if
            a @ n @ pn @ - 1
        else
            a @ n @ 0
        end
    end
end

#strcasecmp [*, a:ptr, alen:int, b:ptr | blen:int] -> [* | n:int]
# strcmp ignoring the case of ASCII letters: negative, 0 or positive.
:asm strcasecmp [*, a:ptr:rsi, alen:int:rcx, b:ptr:rdi | blen:int:rdx] -> [* | n:int:rax] {
    ; r9 the place, eax and r10d the two bytes, as small letters when they differ
    mov r8, rcx
    cmp rdx, rcx
    cmovl r8, rdx          ; the shorter length
    test r8, r8
    jle .lengths
    xor r9d, r9d
.next:
    movzx eax, byte [rsi + r9]
    movzx r10d, byte [rdi + r9]
    cmp eax, r10d
    je .same
    lea r11d, [rax - 65]
    cmp r11d, 26
    lea r11d, [rax + 32]
    cmovb eax, r11d
    lea r11d, [r10 - 65]
    cmp r11d, 26
    lea r11d, [r10 + 32]
    cmovb r10d, r11d
    sub rax, r10
    jnz .done
.same:
    inc r9
    cmp r9, r8
    jb .next
.lengths:
    mov rax, rcx
    sub rax, rdx
.done:
}
;

#streq_ci [*, a:ptr, alen:int, b:ptr | blen:int] -> [* | flag:flag]
# 1 when the strings are equal ignoring the case of ASCII letters.
word streq_ci
    2 pick over != if 2drop 2drop 0 ret end
    strcasecmp 0 ==
end

#contains_ci? [*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | flag:flag]
# 1 when sub occurs in the string ignoring the case of ASCII letters (an
# empty sub always does), else 0.
word contains_ci?
    let s:str sub:str in
        s.len sub.len - 1 + 0 max for i in
            s.ptr i + sub.len sub streq_ci if 1 ret end
        end
        0
    end
end

#__str_ws [*, p:ptr, end:ptr | space:flag] -> [* | p:ptr]
# The first byte at p or after it that is white space (is_space?), for a
# space of 1, or is not, for 0; end when there is none.
:asm __str_ws [*, p:ptr:rsi, end:ptr:rdx | space:flag:rdi] -> [* | q:ptr:rsi] {
    ; eax the byte, ecx whether it is white space (9 to 13, or 32)
.next:
    cmp rsi, rdx
    jae .done
    movzx eax, byte [rsi]
    xor ecx, ecx
    lea r8d, [rax - 9]
    cmp r8d, 5
    setb cl
    cmp eax, 32
    sete al
    or cl, al
    cmp ecx, edi
    je .done
    inc rsi
    jmp .next
.done:
}
;

#split_ws [*, addr:ptr | len:int] -> [* | own sl:ptr]
# The fields of the string between runs of white space (is_space?), none
# empty, as a string list of parts of it (free it with strlist_free).
word split_ws
    over +                              # a end
    strlist_new
    with a end_ sl in
        begin
            a @ end_ @ 0 __str_ws dup end_ @ >= if drop break end
            dup end_ @ 1 __str_ws       # a field's start and end
            dup a swap !
            over - sl @ -rot strlist_push sl swap !
        again
        sl @
    end
end

#edit_distance [*, a:ptr, alen:int, b:ptr, blen:int | limit:int] -> [* | distance:int]
# The number of one-byte insertions, deletions, changes and swaps of
# neighbours that turn a into b (the optimal string alignment distance),
# or limit + 1 once it is known to be more than limit.
word edit_distance
    with a n b m lim in
        n @ m @ - abs lim @ > if lim @ 1 + ret end
        m @ 1 + 24 * halloc
        dup dup m @ 1 + 8 * + dup m @ 1 + 8 * + -1
        with buf p2 p cr res in
            m @ 1 + upto p @ swap dup cell! end
            1
            with i in
                while i @ n @ <= res @ 0 < and do
                    cr @ 0 i @ cell!
                    i @
                    with best in
                        1
                        with j in
                            while j @ m @ <= do
                                a @ i @ + 1 - u8@ b @ j @ + 1 - u8@ != 
                                with cost in
                                    p @ j @ cell@ 1 +
                                    cr @ j @ 1 - cell@ 1 + min
                                    p @ j @ 1 - cell@ cost @ + min
                                    i @ 1 > j @ 1 > and if
                                        a @ i @ + 1 - u8@ b @ j @ + 2 - u8@ ==
                                        a @ i @ + 2 - u8@ b @ j @ + 1 - u8@ == and if
                                            p2 @ j @ 2 - cell@ 1 + min
                                        end
                                    end
                                    dup cr @ j @ rot cell!
                                    best @ min best swap !
                                end
                                j 1 +!
                            end
                        end
                        best @ lim @ > if res lim @ 1 + ! end
                    end
                    p2 @ p @ cr @
                    with t0 t1 t2 in
                        p2 t1 @ ! p t2 @ ! cr t0 @ !
                    end
                    i 1 +!
                end
            end
            res @ 0 < if p @ m @ cell@ else res @ end
            buf @ hfree
        end
    end
end

#__name_end? [* | byte:byte] -> [* | flag:flag]
# Not in a name of nearest_in's text.
word __name_end? dup is_space? swap "[](),|=" rot index_of_byte 0 >= or end

#nearest_in [*, name:ptr, name_len:int, names:ptr | names_len:int] -> [*, addr:ptr | len:int]
# The name in the text that is nearest to a mistyped one, a part of the text:
# at most a third of its length away (1 to 3, see edit_distance), "" when none
# is, two are as near or it has under 3 bytes.  Between names are white space and any of [](),|= (so
# a usage text will do).
word nearest_in
    2 pick 3 / 1 max 3 min 1 + "" 0
    let a n ta tn best ba bn tie in
        n 3 < if "" ret end
        while tn 0 > do
            0 while dup tn < if ta over + u8@ __name_end? not else 0 end do 1 + end
            let k in
                k if
                    a n ta k best edit_distance
                    let d in
                        d best < if d best! ta ba! k bn! 0 tie!
                        elif d best == bn 0 != and if ta k ba bn streq not if 1 tie! end end
                    end
                end
                k 1 + tn min dup ta + ta! tn swap - tn!
            end
        end
        tie if "" else ba bn end
    end
end

#did_you_mean [*, name:ptr, name_len:int, names:ptr | names_len:int] -> [*, own addr:ptr | len:int]
# " (did you mean NAME?)" for the end of a message about an unknown name (an
# option's up to its =), as a new string (free it with str_free); "" when
# nearest_in has none.
word did_you_mean
    let a n na nn in
        a n '=' index_of_byte dup 0 < if drop n end
        let k in a k na nn nearest_in end
        dup if " (did you mean " 2swap str_cat let t tn in t tn "?)" str_cat t tn str_free end
        else str_copy end
    end
end

#str_repeat [*, addr:ptr, len:int | n:int] -> [*, own addr:ptr | len:int]
# The string n times over, as a new string (free it with str_free).
word str_repeat
    with a k n in
        k @ n @ 0 max * 1 + strbuf_new
        n @ for a @ k @ strbuf_append end
        strbuf_detach
    end
end

#pad_left [*, addr:ptr, len:int, width:int | byte:byte] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free): the string with copies of the
# byte before it up to width bytes (a longer string as it is).
word pad_left
    with a n w c in
        w @ n @ max 1 + strbuf_new
        w @ 0 max n @ - c @ _strbuf_fill
        a @ n @ strbuf_append strbuf_detach
    end
end

#pad_right [*, addr:ptr, len:int, width:int | byte:byte] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free): the string with copies of the
# byte after it up to width bytes.
word pad_right
    with a n w c in
        w @ n @ max 1 + strbuf_new
        a @ n @ strbuf_append
        w @ 0 max n @ - c @ _strbuf_fill
        strbuf_detach
    end
end

#__str_line [*, addr:ptr, len:int | i:int] -> [* | n:int]
# The length of the line starting at index i, without its newline.
word __str_line
    with a n i in
        a @ i @ + n @ i @ - 10 index_of_byte dup 0 < if drop n @ i @ - end
    end
end

#__str_blank? [*, addr:ptr | len:int] -> [* | flag:flag]
# 1 when the bytes are only spaces, tabs and carriage returns (or none).
word __str_blank?
    for
        dup u8@ dup 32 == over 9 == or swap 13 == or not if drop 0 ret end
        1 +
    end
    drop 1
end

#indent [*, addr:ptr, len:int | n:int] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free): n spaces before each line that is
# not blank (only spaces, tabs and carriage returns), as Python's
# textwrap.indent.
word indent
    with a len k in
        len @ 2 * 16 + strbuf_new 0
        with sb i in
            while i @ len @ < do
                a @ len @ i @ __str_line
                with ln in
                    a @ i @ + ln @ __str_blank? not if sb @ k @ 32 _strbuf_fill drop end
                    # the line and its newline (when it has one)
                    sb @ a @ i @ + ln @ i @ + 1 + len @ min i @ - strbuf_append drop
                    i i @ ln @ + 1 + !
                end
            end
            sb @ strbuf_detach
        end
    end
end

#dedent [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free), as Python's textwrap.dedent: the
# spaces and tabs all lines that are not blank begin with taken away, and
# lines of only spaces and tabs emptied.
word dedent
    with a n in
        # the margin: the longest run of spaces and tabs every line that is
        # not blank starts with
        0 -1 0
        with m mn i in
            while i @ n @ < do
                a @ n @ i @ __str_line
                with ln in
                    0 while dup ln @ < if a @ i @ + over + u8@ dup 32 == swap 9 == or else 0 end do 1 + end
                    with k in
                        k @ ln @ < if
                            mn @ 0 < if
                                m a @ i @ + ! mn k @ !
                            else
                                0
                                while dup mn @ < over k @ < and if
                                    m @ over + u8@ a @ i @ + 2 pick + u8@ ==
                                else 0 end do 1 + end
                                mn swap !
                            end
                        end
                    end
                    i i @ ln @ + 1 + !
                end
            end
            mn @ 0 max mn swap !
            n @ 1 + strbuf_new
            i 0 !
            with sb in
                while i @ n @ < do
                    a @ n @ i @ __str_line
                    with ln in
                        0 while dup ln @ < if a @ i @ + over + u8@ dup 32 == swap 9 == or else 0 end do 1 + end
                        ln @ < if
                            sb @ a @ i @ + mn @ + ln @ mn @ - strbuf_append drop
                        end
                        i @ ln @ + n @ < if sb @ 10 strbuf_append_char drop end
                        i i @ ln @ + 1 + !
                    end
                end
                sb @ strbuf_detach
            end
        end
    end
end

#__str_esc_byte [*, sb:ptr | byte:byte] -> [* | sb:ptr]
# Appends the byte, escaped as in a C string when it needs to be.
word __str_esc_byte
    with c in
        c @ match
            [10] => "\\n" strbuf_append
            [9] => "\\t" strbuf_append
            [13] => "\\r" strbuf_append
            [0] => "\\0" strbuf_append
            [34] => "\\\"" strbuf_append
            [92] => "\\\\" strbuf_append
            [_] =>
                c @ 32 < c @ 127 == or if
                    "\\x" strbuf_append
                    c @ 4 shr hex_char strbuf_append_char
                    c @ 15 band hex_char strbuf_append_char
                else
                    c @ strbuf_append_char
                end
        end
    end
end

#str_escape [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# A new string (free it with str_free): the string as the inside of a C
# string literal, \n \t \r \0 \" \\ for those bytes and \xHH for the
# other control bytes (bytes from 128 on stay as they are).
word str_escape
    with a n in
        n @ 2 * 1 + strbuf_new
        # the bytes that stay, a run at a time
        0
        while dup n @ < do
            # (of 64 at most: 127 is a control byte here too, and looked for
            # in the run)
            a @ over + n @ 2 pick - 64 min 2dup _plain_len
            nip 2dup 127 index_of_byte dup 0 >= if nip else drop end
            nip over +
            with i j in
                a @ i @ + j @ i @ - strbuf_append
                j @ n @ < if a @ j @ + u8@ __str_esc_byte end
                j @ 1 +
            end
        end
        drop
        strbuf_detach
    end
end

#_str_code_point [*, addr:ptr | len:int] -> [*, cp:int | used:int]
# The code point {H...} there, and its bytes (0: none is there).
word _str_code_point
    let a n in
        n 3 < if 0 0 ret end
        a u8@ '{' != if 0 0 ret end
        0 1
        let v k in
            while k n < k 7 < and if a k + u8@ hex_digit_value 0 >= else 0 end do
                v 4 shl a k + u8@ hex_digit_value bor v! k 1 + k!
            end
            k 1 > k n < and if a k + u8@ '}' == else 0 end
            v 0x10ffff <= and v 11 shr 27 != and if v k 1 + ret end
        end
        0 0
    end
end

#str_unescape [*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:flag]
# A new string (free it with str_free) with the C escapes of the string
# read: \n \t \r \0 \a \b \f \v \e \\ \" \', \xHH and \u{H...} (a code point,
# UTF-8); ok is 0 (and the string what was read before it) at a backslash
# followed by anything else, or ending the string.
word str_unescape
    with a n in
        n @ 1 + strbuf_new 0 1
        with sb i ok in
            while i @ n @ < ok @ and do
                # the bytes before the next backslash, a run at a time
                a @ i @ + n @ i @ - 2dup 92 index_of_byte
                dup if
                    dup 0 < if drop else nip end
                    dup i swap +! sb @ -rot strbuf_append drop
                else
                    2drop drop i @ 1 + n @ >= if
                        ok 0 !
                    else
                        a @ i @ + 1 + u8@ match
                            ['n'] => 10 ['t'] => 9 ['r'] => 13 ['0'] => 0
                            ['a'] => 7 ['b'] => 8 ['f'] => 12 ['v'] => 11
                            ['e'] => 27 ['\\'] => 92 ['"'] => 34 ['\''] => 39
                            ['x'] =>
                                i @ 3 + n @ < if
                                    a @ i @ + 2 + u8@ hex_digit_value 4 shl
                                    a @ i @ + 3 + u8@ hex_digit_value bor
                                    a @ i @ + 2 + u8@ hex_digit_value 0 <
                                    a @ i @ + 3 + u8@ hex_digit_value 0 < or if drop -1 else i 2 +! end
                                else
                                    -1
                                end
                            ['u'] =>
                                a @ i @ + 2 + n @ i @ - 2 - _str_code_point let cp k in
                                    k if sb @ cp strbuf_append_utf8 drop k 2 + i swap +! continue end
                                end
                                -1
                            [_] => -1
                        end
                        dup 0 < if drop ok 0 ! else sb @ swap strbuf_append_char drop i 2 +! end
                    end
                end
            end
            sb @ strbuf_detach ok @
        end
    end
end

#utf8_offset [*, addr:ptr, len:int | i:int] -> [* | offset:int]
# The byte offset of code point i of the UTF-8 string (counting from 0),
# or len when it has fewer.
word utf8_offset
    with a n k in
        0
        while dup n @ < k @ 0 > and do
            1 +
            while dup n @ < if a @ over + u8@ 192 band 128 == else 0 end do 1 + end
            k -1 +!
        end
    end
end

#utf8_truncate [*, addr:ptr, len:int | max:int] -> [*, addr:ptr | len:int]
# The longest start of the UTF-8 string no longer than max bytes that
# does not cut a code point in two.
word utf8_truncate
    with a n m in
        a @
        n @ m @ 0 max <= if n @ ret end
        m @ 0 max
        while dup 0 > if a @ over + u8@ 192 band 128 == else 0 end do 1 - end
    end
end

#strlist_index_of [*, sl:ptr, addr:ptr | len:int] -> [* | index:int]
# The index of the first string of the list equal to the string, or -1.
word strlist_index_of
    with sl a n in
        sl @ strlist_len upto
            sl @ over strlist_get a @ n @ streq if ret end
            drop
        end
        -1
    end
end

#strlist_foreach [*] -> [*]
# `sl strlist_foreach ... end` runs the body once per string of the list
# sl, first to last, with addr len on top of the stack (see da_foreach for
# the loop and `NAME in`, which names the index).
word strlist_foreach
    "strlist_len" "strlist_get" _fw-each-block
end
immediate
compile-only
#_sl-register [*] -> [*]
word _sl-register "strlist_foreach" ct-parser-register-block-opener end
immediate
compile-only
_sl-register

#strlist_contains? [*, sl:ptr, addr:ptr | len:int] -> [* | flag:flag]
# 1 when the list holds the string.
word strlist_contains? strlist_index_of 0 >= end

ifndef L2_NO_OLD_NAMES
#strlist_has? [*, sl:ptr, addr:ptr | len:int] -> [* | flag:flag]
# strlist_contains?, by its older name.
word strlist_has? strlist_contains? end
endif

#strlist_each [*, sl:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*, ..., text:str] -> [*, ...] with each string of the
# list, first to last, on top of the caller's stack.
word strlist_each
    with sl fn in
        sl @ strlist_len upto sl @ swap strlist_get fn @ qcall end
    end
end

#strlist_extend [*, own sl:ptr | other:ptr] -> [* | own sl:ptr]
# Adds the strings of the list other at the end of sl (the list may move:
# use the one returned).
word strlist_extend
    with o in
        o @ strlist_len upto >r o @ r> strlist_get strlist_push end
    end
end

#_strlist_cmp [*, p:ptr | q:ptr] -> [* | n:int]
# strcmp of the strings at two entries of a string list.
word _strlist_cmp
    swap dup @ swap 8 + @ rot dup @ swap 8 + @ strcmp
end

#strlist_sort [* | sl:ptr] -> [* | sl:ptr]
# Sorts the list's strings in place by strcmp (stable).
word strlist_sort
    dup da_data over strlist_len 16 q( _strlist_cmp ) sort_records
end
