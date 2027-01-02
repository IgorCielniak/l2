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
import blk.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/is.sl

# ---------------------------------------------------------------------------
#  Bytes
# ---------------------------------------------------------------------------

# 1 for ASCII white space: space, tab, newline, vertical tab, form feed,
# carriage return.
[* | byte:int] -> [* | bool]
word is_space?
    dup 32 == swap 9 - 5 u< or
end

# 1 for an ASCII digit 0-9, else 0.
[* | byte:int] -> [* | bool]
word is_digit? 48 - 10 u< end

# 1 for an ASCII uppercase letter A-Z, else 0.
[* | byte:int] -> [* | bool]
word is_upper? 65 - 26 u< end

# 1 for an ASCII lowercase letter a-z, else 0.
[* | byte:int] -> [* | bool]
word is_lower? 97 - 26 u< end

# An ASCII letter.
[* | byte:int] -> [* | bool]
word is_alpha? dup is_upper? swap is_lower? or end

# 1 for an ASCII letter or digit, else 0.
[* | byte:int] -> [* | bool]
word is_alnum? dup is_alpha? swap is_digit? or end

# 1 for 0-9, a-f or A-F, else 0.
[* | byte:int] -> [* | bool]
word is_hex_digit? dup is_digit? swap 32 bor 97 - 6 u< or end

# An ASCII lowercase letter in upper case; other bytes as they are.
[* | byte:int] -> [* | byte:int]
word char_upper dup is_lower? if 32 - end end

# An ASCII uppercase letter in lower case; other bytes as they are.
[* | byte:int] -> [* | byte:int]
word char_lower dup is_upper? if 32 + end end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

# 1 when the string begins with prefix, else 0.
[*, addr:ptr, len:int, prefix_addr:ptr | prefix_len:int] -> [* | bool]
word starts_with?
    dup 3 pick > if 2drop 2drop 0 ret end
    >r nip r> memeq
end

# 1 when the string ends with suffix, else 0.
[*, addr:ptr, len:int, suffix_addr:ptr | suffix_len:int] -> [* | bool]
word ends_with?
    let s n p m in
        m n > if 0 else s n + m - p m memeq end
    end
end

# The string without its leading white space (see is_space?).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word ltrim
    while dup and-if over u8@ is_space? end do
        1 - swap 1 + swap
    end
end

# The string without its trailing white space.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word rtrim
    while dup and-if 2dup + 1 - u8@ is_space? end do
        1 -
    end
end

# The string without white space at either end.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word trim
    ltrim rtrim
end

# The index of the first occurrence of the m bytes at sub (two at least) at
# start or after it, or -1; start is 0 to n - m.  Sixteen places at a time:
# those whose first and last bytes are sub's are compared whole.
[*, s:ptr:rdi, n:int:rcx, sub:ptr:rsi, m:int:rdx | start:int:rax] -> [* | index:int:rax]
:asm __str_find {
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

# The index of the first occurrence of sub at or after start, or -1.  An
# empty sub is found at start itself (when start is within the string).
[*, addr:ptr, len:int, sub_addr:ptr, sub_len:int | start:int] -> [* | index:int]
word index_of_from
    let s n sub m start in
        start 0 < start n > or if -1 ret end
        m 0 == if start ret end
        n m - start < if -1 ret end
        m 1 == if
            s start + n start - sub u8@ index_of_byte
            dup 0 >= if start + end ret
        end
        s n sub m start __str_find
    end
end

# The index of the first occurrence of sub, or -1 (0 for an empty sub).
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | index:int]
word index_of 0 index_of_from end

# The index of the last occurrence of sub, or -1 (len for an empty sub).
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | index:int]
word last_index_of
    let s n sub m in
        m n > if -1 ret end
        m 0 == if n ret end
        # the places from the last on: those of sub's first byte
        n m - 1 + n 4 * 1024 +
        let at left in
            begin
                s at sub u8@ last_index_of_byte at!
                at 0 < if -1 ret end
                s at + sub m memeq if at ret end
                # (many places that begin like it: the time would be n times m)
                m left-!
                left 0 < if s at m + 1 - sub m __str_last_mirrored ret end
            again
        end
    end
end

# last_index_of in time that goes with the length: the first place in the mirrored text.
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | index:int]
word __str_last_mirrored
    let s n sub m in
        m n > if -1 ret end
        n blk_alloc m blk_alloc let a b in
            n for i in a i + s n i - 1 - + u8@ u8! end
            m for i in b i + sub m i - 1 - + u8@ u8! end
            a n b m index_of let i in
                a n blk_free b m blk_free
                i 0 < if -1 else n m - i - end
            end
        end
    end
end

# 1 when sub occurs in the string (an empty sub always does), else 0.
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | bool]
word contains? index_of 0 >= end

# The number of occurrences of the byte in the string.
[*, addr:ptr:rsi, len:int:rcx | byte:int:rax] -> [* | n:int:rdx]
:asm count_byte {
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
    sub rcx, 64
    jl .sixteen
.blocks:
    movdqu xmm0, [rsi]
    movdqu xmm4, [rsi + 16]
    movdqu xmm5, [rsi + 32]
    movdqu xmm6, [rsi + 48]
    pcmpeqb xmm0, xmm1     ; -1 for each
    pcmpeqb xmm4, xmm1
    pcmpeqb xmm5, xmm1
    pcmpeqb xmm6, xmm1
    paddb xmm0, xmm4
    paddb xmm5, xmm6
    paddb xmm0, xmm5
    pxor xmm4, xmm4
    psubb xmm4, xmm0
    psadbw xmm4, xmm3
    paddq xmm2, xmm4
    add rsi, 64
    sub rcx, 64
    jge .blocks
.sixteen:
    add rcx, 48
    jl .sum
.block:
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1
    pxor xmm4, xmm4
    psubb xmm4, xmm0
    psadbw xmm4, xmm3
    paddq xmm2, xmm4
    add rsi, 16
    sub rcx, 16
    jge .block
.sum:
    add rcx, 16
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

# The number of non-overlapping occurrences of sub (0 for an empty sub).
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | n:int]
word count_of
    0 0 let s n sub m count_ pos in
        m 0 == if 0 ret end
        m 1 == if s n sub u8@ count_byte ret end
        begin
            s n sub m pos index_of_from
            dup 0 < if drop count_ ret end
            m + pos!
            1 count_+!
        again
    end
end

# ---------------------------------------------------------------------------
#  String lists, splitting and joining
# ---------------------------------------------------------------------------

# An empty string list.
[*] -> [* | own sl:List(str)]
word strlist_new 16 da_new end
must-use

# Adds a string at the end (the list may move: use the one returned).
[*, own sl:List(str), addr:ptr | len:int] -> [* | own sl:List(str)]
word strlist_push
    rot as List(any)
    dup da_len 2 + over da_cap > if _da_grow end
    let p n sl in
        sl da_data sl da_len 8 * + dup p ! 8 + n !
        sl da_len 2 + sl swap !
        sl as List(str)
    end
end

# The number of strings in the list.
[* | sl:List(str)] -> [* | n:int]
word strlist_len as List(any) da_len 2 / end

# String i, from 0.
[*, sl:List(str) | i:int] -> [* | text:str]
word strlist_get
    swap as List(any) swap
ifdef __L2_CHECK_MEMORY
    over da_len 2 / 2dup u< not if 2dup "strlist_get" _mc_index end drop
    16 * swap da_data + dup @ swap 8 + @
elsedef
    2 * 2dup da_get -rot 1 + da_get
endif
end

# Frees the list (the strings it points to are not freed).
[* | own sl:List(str)] -> [*]
word strlist_free da_free end

# The parts of the string between occurrences of sep, as a string list of
# parts of the string itself.  Empty parts are kept ("a,,b" gives a, "",
# b); an empty sep gives the whole string as the only part.
[*, addr:ptr, len:int, sep_addr:ptr | sep_len:int] -> [* | own sl:List(str)]
word split
    0 let s n sep m pos in
        strlist_new
        m 0 == if s n strlist_push ret end
        begin
            s n sep m pos index_of_from
            dup 0 < if
                drop s pos + n pos - strlist_push ret
            end
            >r s pos + r@ pos - strlist_push
            r> m + pos!
        again
    end
end

# The parts of the string between occurrences of the byte (see split).
[*, addr:ptr, len:int | byte:int] -> [* | own sl:List(str)]
word split_char
    0 let s n c pos in
        strlist_new
        begin
            s pos + n pos - c index_of_byte
            dup 0 < if
                drop s pos + n pos - strlist_push ret
            end
            >r s pos + r@ strlist_push
            r> pos + 1 + pos!
        again
    end
end

# The lines of a text, as a string list of parts of it (free it with
# strlist_free): split at each newline, where a final newline ends the
# last line and does not start another ("" has no lines).  A carriage
# return before a newline stays in its line.
[*, addr:ptr | len:int] -> [* | own sl:List(str)]
word lines
    let s n in
        n 0 == if strlist_new ret end
        s n + 1 - u8@ 10 == if -1 n+! end
        s n 10 split_char
    end
end

# The strings of the list with sep between them, as a new string.
[*, sl:List(str), sep_addr:ptr | sep_len:int] -> [*, own addr:ptr | len:int]
word join
    0 max
    let sl sep m in
        # (the whole length first: one allocation)
        sl strlist_len let n in
            n 1 - 0 max m *
            n for i in sl i strlist_get nip 0 max + end
            dup 1 + halloc dup let to in
                n for i in
                    i if to sep m memcpy drop m + to! end
                    sl i strlist_get 0 max let a k in to a k memcpy 2drop k to+! end
                end
                to 0 u8!
            end
            swap
        end
    end
end

# ---------------------------------------------------------------------------
#  New strings
# ---------------------------------------------------------------------------

# A copy of the string (NUL-terminated); free it with str_free.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word str_copy
    0 max
    let a n in
        n 1 + halloc a n memcpy
        2dup + 0 u8!
    end
end

# A new string: the first followed by the second (free it with str_free).
[*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]
word str_cat
    let a an b bn in
        an 0 max an! bn 0 max bn!
        an bn + 1 + halloc
        dup a an memcpy 2drop
        dup an + b bn memcpy + 0 u8!
        an bn +
    end
end

# Turns the letters first to first + 25 ('A' or 'a') to the other case, in
# place.
[*, addr:ptr:rdi, len:int:rcx | first:int:rax] -> [*]
:asm __ascii_flip {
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

# Turns the ASCII letters of the string to upper case, in place.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word to_upper! 2dup 'a' __ascii_flip end

# Turns the ASCII letters of the string to lower case, in place.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word to_lower! 2dup 'A' __ascii_flip end

# A copy of the string with its ASCII letters in upper case.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word to_upper str_copy to_upper! end

# A copy of the string with its ASCII letters in lower case (free it with
# str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word to_lower str_copy to_lower! end

# A copy of the string with every (non-overlapping) occurrence of old
# replaced by new; an empty old replaces nothing.
[*, addr:ptr, len:int, old_addr:ptr, old_len:int, new_addr:ptr | new_len:int] -> [*, own addr:ptr | len:int]
word replace
    let s n old m new k in
        # (how many there are first: one allocation)
        s n old m count_of let count in
            count 0 == if s n str_copy ret end
            n k m - count * + dup 1 + halloc dup let to in
                count for
                    s n old m index_of let at in
                        to s at memcpy + new k memcpy + to!
                        at m + s+! n at - m - n!
                    end
                end
                to s n memcpy + 0 u8!
            end
            swap
        end
    end
end

# ---------------------------------------------------------------------------
#  Numbers
# ---------------------------------------------------------------------------

# The value of a digit in base (2 to 36: 0-9, then the letters, either
# case), or -1 for a byte that is no digit of that base.
[*, byte:int | base:int] -> [* | value:int]
word digit_value
    swap __digit_value dup rot < not if drop -1 end
end

# 0-9 for digits, 10-35 for letters (either case), 99 for anything else.
[* | byte:int] -> [* | value:int]
word __digit_value
    dup is_digit? if 48 - ret end
    dup is_alpha? if 32 bor 87 - ret end
    drop 99
end

# An unsigned number written in base 2 to 36 (letters in either case for
# digits past 9).  ok is 0 (and value 0) when the string is empty, holds
# anything but digits, or the number does not fit in 64 bits.
[*, addr:ptr:rsi, len:int:rcx | base:int:r8] -> [*, value:int:rax | ok:bool:rdi]
:asm parse_base {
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

# Reads a 0x, 0b or 0o prefix (either case) followed by at least one more
# byte: the rest of the string and its base, else the string and 10.
[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | base:int]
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

# An integer: an optional sign, then decimal digits, or 0x and hex digits,
# 0b and binary digits, or 0o and octal digits.  A decimal number must fit
# the signed 64-bit range; the others may use all 64 bits
# (0xffffffffffffffff is -1).  ok is 0 (and value 0) for anything else.
[*, addr:ptr | len:int] -> [*, value:int | ok:bool]
word parse_int
    0 let s n negative in
        n 0 > if
            s u8@ 45 == s u8@ 43 == or if
                s u8@ 45 == negative!
                1 s+! -1 n+!
            end
        end
        s n __base_prefix
        let base in
            base parse_base
            not if drop 0 0 ret end
            base 10 == if
                negative if
                    dup 1 63 shl u> if drop 0 0 ret end
                    neg
                else
                    dup 0 < if drop 0 0 ret end
                end
            else
                negative if neg end
            end
            1
        end
    end
end
wrapping

# Hexadecimal digits, with or without 0x in front, up to 64 bits.
[*, addr:ptr | len:int] -> [*, value:int | ok:bool]
word parse_hex
    dup 2 > if over u8@ 48 == if over 1 + u8@ 32 bor 120 == if
        2 - swap 2 + swap
    end end end
    16 parse_base
end

# The buffer int>base writes to, in .bss.
[*] -> [*]
word __str_reserve
end
immediate compile-only
__str_reserve

# The static 72-byte buffer int>str, int>hex and int>base write to.
[*] -> [* | addr:ptr:rax]
:asm __str_num_buf {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 96
}
;

# n as an unsigned number in base 2 to 36 (lowercase letters), in a static
# buffer that the next int>str, int>hex or int>base call overwrites; ""
# for another base.
[*, n:int | base:int] -> [*, tmp addr:ptr | len:int]
word int>base
    let n base in
        base 2 < base 36 > or if __str_num_buf 0 ret end
        __str_num_buf dup n base 0 uint>buf over -
    end
end

# n in hexadecimal (unsigned, lowercase, no prefix), as int>base.
[* | n:int] -> [*, tmp addr:ptr | len:int]
word int>hex 16 int>base end

# n in signed decimal, as int>base.
[* | n:int] -> [*, tmp addr:ptr | len:int]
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

# The code point the bytes start with and the number of bytes it takes.
# A byte that does not start a well-formed sequence (a continuation byte,
# an overlong form, a surrogate, a value past U+10FFFF, a sequence cut
# short) gives U+FFFD (65533) and size 1; no bytes give -1 and 0.
[*, addr:ptr:rsi | len:int:rcx] -> [*, cp:int:rax | size:int:rdx]
:asm utf8_decode {
    mov rax, -1
    xor edx, edx
    test rcx, rcx
    jz .done
    movzx eax, byte [rsi]
    inc edx
    cmp eax, 128
    jb .done
    ; the four bytes from there, zeros for those that are not in the string
    cmp rcx, 4
    jl .short
    mov edi, [rsi]
.have:
    mov ecx, edi
    cmp eax, 0xe0
    jae .three
    ; (a byte that only follows, or a start only of overlong forms, is below 0xc2)
    cmp eax, 0xc2
    jb .bad
    and ecx, 0xc000
    cmp ecx, 0x8000
    jne .bad
    and eax, 31
    shl eax, 6
    shr edi, 8
    and edi, 63
    or eax, edi
    inc edx
    jmp .done
.three:
    cmp eax, 0xf0
    jae .four
    and ecx, 0xc0c000
    cmp ecx, 0x808000
    jne .bad
    mov ecx, edi
    and ecx, 0x200f
    jz .bad                        ; an overlong form
    cmp ecx, 0x200d
    je .bad                        ; a surrogate
    and eax, 15
    bswap edi                      ; the bytes, the last in bits 8 to 15
    mov ecx, edi
    shr edi, 8
    and edi, 63
    shr ecx, 10
    and ecx, 0xfc0
    or edi, ecx
    shl eax, 12
    or eax, edi
    mov edx, 3
    jmp .done
.four:
    and ecx, 0xc0c0c000
    cmp ecx, 0x80808000
    jne .bad
    bswap edi
    mov eax, edi
    and eax, 63
    mov ecx, edi
    shr ecx, 2
    and ecx, 0xfc0
    or eax, ecx
    mov ecx, edi
    shr ecx, 4
    and ecx, 0x3f000
    or eax, ecx
    shr edi, 6
    and edi, 0x3c0000
    or eax, edi
    lea ecx, [rax - 0x10000]
    cmp ecx, 0x100000
    jae .bad                       ; an overlong form, or past U+10FFFF
    mov edx, 4
    jmp .done
.short:
    mov edi, eax
    cmp rcx, 2
    jl .have
    movzx r8d, byte [rsi + 1]
    shl r8d, 8
    or edi, r8d
    cmp rcx, 3
    jl .have
    movzx r8d, byte [rsi + 2]
    shl r8d, 16
    or edi, r8d
    jmp .have
.bad:
    mov eax, 65533
.done:
}
;

# Decodes the first code point (see utf8_decode) and steps past it: the
# rest of the string and the code point.
[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | cp:int]
word utf8_next
    2dup utf8_decode
    let cp size in
        swap size + swap size -
        cp
    end
end

# How many bytes are well-formed UTF-8 before the first that does not start a
# sequence of its own (see utf8_decode), and how many code points they are.
[*, addr:ptr:rsi | len:int:rcx] -> [*, bytes:int:rax | points:int:rdx]
:asm __utf8_good {
    mov r8, rsi
    add rcx, rsi                   ; the end
    xor edx, edx
.next:
    lea rax, [rsi + 16]
    cmp rax, rcx
    ja .few
    movdqu xmm0, [rsi]
    pmovmskb eax, xmm0
    test eax, eax
    jnz .some
    add rsi, 16                    ; (sixteen of ASCII)
    add rdx, 16
    jmp .next
.some:
    bsf eax, eax
    add rsi, rax
    add rdx, rax
.high:
    ; a byte past ASCII: the four from there, zeros for those past the end
    mov rax, rcx
    sub rax, rsi
    cmp rax, 4
    jl .short
    mov edi, [rsi]
.have:
    movzx eax, dil
    mov r9d, edi
    cmp eax, 0xe0
    jae .three
    cmp eax, 0xc2
    jb .done
    and r9d, 0xc000
    cmp r9d, 0x8000
    jne .done
    add rsi, 2
    jmp .one
.three:
    cmp eax, 0xf0
    jae .four
    and r9d, 0xc0c000
    cmp r9d, 0x808000
    jne .done
    and edi, 0x200f
    jz .done                       ; an overlong form
    cmp edi, 0x200d
    je .done                       ; a surrogate
    add rsi, 3
    jmp .one
.four:
    and r9d, 0xc0c0c000
    cmp r9d, 0x80808000
    jne .done
    bswap edi
    shr edi, 20
    sub edi, 0xf09                 ; 0xf0 0x90 is the least, 0xf4 0x8f the most
    cmp edi, 0x3f
    ja .done
    add rsi, 4
.one:
    inc rdx
    cmp rsi, rcx
    jae .done
    cmp byte [rsi], 0
    jl .high
    jmp .next
.few:
    cmp rsi, rcx
    jae .done
    cmp byte [rsi], 0
    jl .high
    inc rsi
    inc rdx
    jmp .few
.short:
    movzx edi, byte [rsi]
    cmp eax, 2
    jl .have
    movzx r9d, byte [rsi + 1]
    shl r9d, 8
    or edi, r9d
    cmp eax, 3
    jl .have
    movzx r9d, byte [rsi + 2]
    shl r9d, 16
    or edi, r9d
    jmp .have
.done:
    mov rax, rsi
    sub rax, r8
}
;

# The number of code points (each malformed byte counts as one).
[*, addr:ptr | len:int] -> [* | n:int]
word utf8_count
    0 let p n count in
        while n 0 > do
            p n __utf8_good count+!
            dup p+! n swap - n!
            n if 1 count+! 1 p+! -1 n+! end
        end
        count
    end
end

# 1 when the bytes are well-formed UTF-8.
[*, addr:ptr | len:int] -> [* | bool]
word utf8_valid?
    0 max dup -rot __utf8_good drop ==
end

# How many of the bytes are whole characters of UTF-8, when more is to come: up to three at
# the end may be the beginning of one.  -1: what is there cannot become UTF-8 any more.
[*, addr:ptr | len:int] -> [* | n:int]
word utf8_whole
    0 let p len n in
        p len __utf8_good drop n!
        n len < if
            # (a mistake, or not all of it is there yet)
            p n + u8@ len n - let b left in
                b match [0xc2..0xdf] => 2 [0xe0..0xef] => 3 [0xf0..0xf4] => 4 [_] => 0 end left <= if -1 ret end
                left 2 >= if
                    p n + 1 + u8@ let c in
                        c b match [0xe0] => 0xa0 [0xf0] => 0x90 [_] => 0x80 end <
                        c b match [0xed] => 0x9f [0xf4] => 0x8f [_] => 0xbf end > or if -1 ret end
                    end
                end
                left 3 == and-if p n + 2 + u8@ 0xc0 band 0x80 != end if -1 ret end
            end
        end
        n
    end
end

# Writes the code point as UTF-8 at buf (up to 4 bytes) and gives the
# number of bytes; a value that is no code point (negative, a surrogate,
# past U+10FFFF) is written as U+FFFD.
[*, buf:ptr | cp:int] -> [* | n:int]
word utf8_encode
    let buf cp in
        cp 0 < cp 1114111 > or cp is? [55296..57343] or if
            65533 cp!
        end
        cp 128 < if buf cp u8! 1 ret end
        cp 2048 < if
            buf cp 6 shr 192 bor u8!
            buf 1 + cp 63 band 128 bor u8!
            2 ret
        end
        cp 65536 < if
            buf cp 12 shr 224 bor u8!
            buf 1 + cp 6 shr 63 band 128 bor u8!
            buf 2 + cp 63 band 128 bor u8!
            3 ret
        end
        buf cp 18 shr 240 bor u8!
        buf 1 + cp 12 shr 63 band 128 bor u8!
        buf 2 + cp 6 shr 63 band 128 bor u8!
        buf 3 + cp 63 band 128 bor u8!
        4
    end
end

# Appends the code point as UTF-8.
[*, sb:ptr | cp:int] -> [* | sb:ptr]
word strbuf_append_utf8
    let sb cp in
        sb 4 strbuf_reserve
        dup strbuf_data over strbuf_len + cp utf8_encode
        over strbuf_len + over 8 + swap !
    end
end

# ---------------------------------------------------------------------------
#  Glob patterns
# ---------------------------------------------------------------------------

# Matches the byte c against the class at p[i] ("[abc]", "[a-z]", "[!x]"
# or "[^x]"):
# whether it matched, and the index after the class (i itself when the
# class has no "]").
[*, c:int, p:ptr, pn:int | i:int] -> [*, matched:bool | next:int]
word __str_glob_class
    let c p pn i in
        i 1 + 0 0
        let j ng m in
            j pn < if p j + u8@ is? ['!' | '^'] if 1 ng! 1 j+! end end
            j
            let start in
                begin
                    j pn >= if 0 i ret end
                    p j + u8@ ']' == j start > and if break end
                    j 2 + pn < and-if
                        p j + 1 + u8@ '-' == p j + 2 + u8@ ']' != and
                    end
                    if
                        c p j + u8@ >= c p j + 2 + u8@ <= and if 1 m! end
                        3 j+!
                    else
                        c p j + u8@ == if 1 m! end
                        1 j+!
                    end
                again
                m ng if not end j 1 +
            end
        end
    end
end

# 1 when the whole string matches the glob pattern: * matches any run of
# bytes, ? any one byte, [abc] [a-z] a byte of the class, [!abc] (or
# [^abc]) a byte not in it; any other byte matches itself, as fnmatch's.
[*, addr:ptr, len:int, pattern_addr:ptr | pattern_len:int] -> [* | bool]
word glob_match?
    let s sn p pn in
        0 0 -1 0 pn
        let si pi star mark open in
            begin
                si sn >= if break end
                pi pn < if p pi + u8@ else 0 end
                let pc in
                    pi pn < pc '*' == and if
                        pi star! si mark! 1 pi+!
                    else
                        0
                        pi pn < if
                            pc '?' == if
                                drop 1 1 pi+!
                            else
                                pc '[' == pi open < and if
                                    s si + u8@ p pn pi __str_glob_class
                                    dup pi == if
                                        # (no ] comes: none for those after it either)
                                        2drop pi open!
                                        s si + u8@ '[' == if drop 1 1 pi+! end
                                    else
                                        swap if pi! drop 1 else drop end
                                    end
                                else
                                    s si + u8@ pc == if drop 1 1 pi+! end
                                end
                            end
                        end
                        if
                            1 si+!
                        else
                            star 0 < if 0 ret end
                            star 1 + pi! 1 mark+!
                            pi pn == if 1 ret end
                            # (on to the next place of the byte after the *)
                            p pi + u8@ is? ['*' | '?' | '['] not if
                                s mark + sn mark - p pi + u8@ index_of_byte
                                dup 0 < if drop 0 ret end mark+!
                            end
                            mark si!
                        end
                    end
                end
            again
            begin
                pi pn < and-if p pi + u8@ '*' == end
                not if break end
                1 pi+!
            again
            pi pn ==
        end
    end
end

# ---------------------------------------------------------------------------
#  More text helpers
# ---------------------------------------------------------------------------
# The string split at the first occurrence of the byte: the part before it,
# the part after it, and 1; without one, the whole string, an empty tail
# at its end, and 0.
[*, addr:ptr, len:int | byte:int] -> [*, head_addr:ptr, head_len:int, tail_addr:ptr, tail_len:int | found:bool]
word str_cut
    let a n c in
        a n c index_of_byte
        dup 0 < if
            drop a n a n + 0 0
        else
            let i in a i a i + 1 + n i - 1 - 1 end
        end
    end
end

# The string without the prefix, and 1, when it starts with it; else the
# string and 0.
[*, addr:ptr, len:int, prefix_addr:ptr | prefix_len:int] -> [*, addr:ptr, len:int | found:bool]
word strip_prefix
    let a n p pn in
        a n p pn starts_with? if
            a pn + n pn - 1
        else
            a n 0
        end
    end
end

# The string without the suffix, and 1, when it ends with it; else the
# string and 0.
[*, addr:ptr, len:int, suffix_addr:ptr | suffix_len:int] -> [*, addr:ptr, len:int | found:bool]
word strip_suffix
    let a n p pn in
        a n p pn ends_with? if
            a n pn - 1
        else
            a n 0
        end
    end
end

# strcmp ignoring the case of ASCII letters: negative, 0 or positive.
[*, a:ptr:rsi, alen:int:rcx, b:ptr:rdi | blen:int:rdx] -> [* | n:int:rax]
:asm strcasecmp {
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

# 1 when the strings are equal ignoring the case of ASCII letters.
[*, a:ptr, alen:int, b:ptr | blen:int] -> [* | bool]
word streq_ci
    2 pick over != if 2drop 2drop 0 ret end
    strcasecmp 0 ==
end

# 1 when sub occurs in the string ignoring the case of ASCII letters (an
# empty sub always does), else 0.
[*, addr:ptr, len:int, sub_addr:ptr | sub_len:int] -> [* | bool]
word contains_ci?
    dup 0 == if 2drop 2drop 1 ret end
    2 pick over < if 2drop 2drop 0 ret end
    __str_in_ci?
end

# contains_ci? of a sub that is not empty nor longer than the string.  Sixteen places at
# a time: those whose first and last bytes are sub's are compared whole.
[*, s:ptr:rdi, n:int:rcx, sub:ptr:rsi | m:int:rdx] -> [* | bool:rax]
:asm __str_in_ci? {
    push rbx
    lea r10, [rdi + rcx]
    sub r10, rdx                   ; the last place
    ; the first and the last byte, small, and the bit that makes a letter small (0 for
    ; another byte)
    movzx r8d, byte [rsi]
    mov eax, r8d
    or eax, 32
    lea r9d, [rax - 97]
    xor r11d, r11d
    cmp r9d, 26
    jae .first
    mov r8d, eax
    mov r11d, 32
.first:
    lea rax, [rdi + 15]
    cmp rax, r10
    ja .few
    movd xmm1, r8d
    movd xmm3, r11d
    movzx r8d, byte [rsi + rdx - 1]
    mov eax, r8d
    or eax, 32
    lea r9d, [rax - 97]
    xor r11d, r11d
    cmp r9d, 26
    jae .last
    mov r8d, eax
    mov r11d, 32
.last:
    movd xmm2, r8d
    movd xmm4, r11d
    punpcklbw xmm1, xmm1
    punpcklbw xmm2, xmm2
    punpcklbw xmm3, xmm3
    punpcklbw xmm4, xmm4
    punpcklwd xmm1, xmm1
    punpcklwd xmm2, xmm2
    punpcklwd xmm3, xmm3
    punpcklwd xmm4, xmm4
    pshufd xmm1, xmm1, 0
    pshufd xmm2, xmm2, 0
    pshufd xmm3, xmm3, 0
    pshufd xmm4, xmm4, 0
.block:
    movdqu xmm0, [rdi]
    movdqu xmm5, [rdi + rdx - 1]
    por xmm0, xmm3
    por xmm5, xmm4
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm5, xmm2
    pand xmm0, xmm5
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
    lea rdi, [r10 - 15]            ; the last sixteen, some of them seen before
    jmp .block
.few:
    ; fewer than sixteen places: those with the first byte, one by one
    mov rcx, r10
    sub rcx, rdi
    xor r9d, r9d
.few_next:
    movzx eax, byte [rdi + rcx]
    or eax, r11d
    cmp eax, r8d
    jne .few_not
    bts r9d, ecx
.few_not:
    dec rcx
    jns .few_next
    test r9d, r9d
    jz .none
.places:
    bsf r8d, r9d
    add r8, rdi
    mov rcx, rdx
.byte:
    movzx eax, byte [r8 + rcx - 1]
    movzx ebx, byte [rsi + rcx - 1]
    cmp eax, ebx
    je .same
    ; (the two cases of one letter)
    xor ebx, eax
    cmp ebx, 32
    jne .not
    or eax, ebx
    sub eax, 97
    cmp eax, 26
    jae .not
.same:
    dec rcx
    jnz .byte
    mov eax, 1
    jmp .done
.not:
    lea eax, [r9 - 1]
    and r9d, eax                   ; the next place
    jnz .places
    jmp .next
.none:
    xor eax, eax
.done:
    pop rbx
}
;

# The next field between p and end: its first byte and the white space (is_space?) after
# it; end twice when there is none.
[*, p:ptr:rsi | end:ptr:rdx] -> [*, start:ptr:rdi | stop:ptr:rsi]
:asm __str_field {
    mov r8, 0x100003e00            ; the bits of 9 to 13 and 32
    jmp .skip
.space:
    inc rsi
.skip:
    cmp rsi, rdx
    jae .none
    movzx eax, byte [rsi]
    cmp eax, 32
    ja .start
    bt r8, rax
    jc .space
.start:
    mov rdi, rsi
.byte:
    inc rsi
    cmp rsi, rdx
    jae .done
    movzx eax, byte [rsi]
    cmp eax, 32
    ja .byte
    bt r8, rax
    jnc .byte
    jmp .done
.none:
    mov rdi, rsi
.done:
}
;

# The fields of the string between runs of white space (is_space?), none
# empty, as a string list of parts of it (free it with strlist_free).
[*, addr:ptr | len:int] -> [* | own sl:List(str)]
word split_ws
    over +                              # a end
    strlist_new
    let a end_ sl in
        begin
            a end_ __str_field dup a! over -
            dup 0 == if 2drop break end
            sl -rot strlist_push sl!
        again
        sl
    end
end

# The number of one-byte insertions, deletions, changes and swaps of
# neighbours that turn a into b (the optimal string alignment distance),
# or limit + 1 once it is known to be more than limit.
[*, a:ptr, alen:int, b:ptr, blen:int | limit:int] -> [* | distance:int]
word edit_distance
    let a n b m lim in
        n m - abs lim > if lim 1 + ret end
        m 1 + 24 * halloc
        dup dup m 1 + 8 * + dup m 1 + 8 * + -1
        let buf p2 p cr res in
            m 1 + for j in j p swap dup cell! end
            1
            let i in
                while i n <= res 0 < and do
                    cr 0 i cell!
                    i
                    let best in
                        1
                        let j in
                            while j m <= do
                                a i + 1 - u8@ b j + 1 - u8@ !=
                                let cost in
                                    p j cell@ 1 +
                                    cr j 1 - cell@ 1 + min
                                    p j 1 - cell@ cost + min
                                    i 1 > j 1 > and if
                                        a i + 1 - u8@ b j + 2 - u8@ ==
                                        a i + 2 - u8@ b j + 1 - u8@ == and if
                                            p2 j 2 - cell@ 1 + min
                                        end
                                    end
                                    dup cr j rot cell!
                                    best min best!
                                end
                                1 j+!
                            end
                        end
                        best lim > if lim 1 + res! end
                    end
                    p2 p cr
                    let t0 t1 t2 in
                        t1 p2! t2 p! t0 cr!
                    end
                    1 i+!
                end
            end
            res 0 < if p m cell@ lim 1 + min else res end
            buf hfree
        end
    end
end

# Not in a name of nearest_in's text.
[* | byte:int] -> [* | bool]
word __name_end? dup is_space? swap "[](),|=" rot index_of_byte 0 >= or end

# The name in the text that is nearest to a mistyped one, a part of the text:
# at most a third of its length away (1 to 3, see edit_distance), "" when none
# is, two are as near or it has under 3 bytes.  Between names are white space and any of [](),|= (so
# a usage text will do).
[*, name:ptr, name_len:int, names:ptr | names_len:int] -> [*, addr:ptr | len:int]
word nearest_in
    2 pick 3 / 1 max 3 min 1 + "" 0
    let a n ta tn best ba bn tie in
        n 3 < if "" ret end
        while tn 0 > do
            0 while dup tn < and-if ta over + u8@ __name_end? not end do 1 + end
            let k in
                k if
                    a n ta k best edit_distance
                    let d in
                        d best < if d best! ta ba! k bn! 0 tie!
                        elif d best == bn 0 != and if ta k ba bn streq not if 1 tie! end end
                    end
                end
                k 1 + tn min dup ta+! tn swap - tn!
            end
        end
        tie if "" else ba bn end
    end
end

# " (did you mean NAME?)" for the end of a message about an unknown name (an
# option's up to its =), as a new string (free it with str_free); "" when
# nearest_in has none.
[*, name:ptr, name_len:int, names:ptr | names_len:int] -> [*, own addr:ptr | len:int]
word did_you_mean
    let a n na nn in
        a n '=' index_of_byte dup 0 < if drop n end
        let k in a k na nn nearest_in end
        dup if " (did you mean " 2swap str_cat let t tn in t tn "?)" str_cat t tn str_free end
        else str_copy end
    end
end

# The string n times over, as a new string (free it with str_free).
[*, addr:ptr, len:int | n:int] -> [*, own addr:ptr | len:int]
word str_repeat
    let a k n in
        k 0 max k! k n 0 max * let all_ in
            all_ 1 + halloc let to in
                # (one copy, then what there is once more, until it is all)
                all_ if to a k memcpy 2drop end
                while k all_ < do
                    to k + to all_ k - k min memcpy 2drop
                    k 2 * k!
                end
                to all_ + 0 u8!
                to all_
            end
        end
    end
end

# A new string (free it with str_free): the string with copies of the
# byte before it up to width bytes (a longer string as it is).
[*, addr:ptr, len:int, width:int | byte:int] -> [*, own addr:ptr | len:int]
word pad_left
    let a n w c in
        n 0 max n! w n max w!
        w 1 + halloc let to in
            to w n - c memset_bytes
            to w + n - a n memcpy + 0 u8!
            to w
        end
    end
end

# A new string (free it with str_free): the string with copies of the
# byte after it up to width bytes.
[*, addr:ptr, len:int, width:int | byte:int] -> [*, own addr:ptr | len:int]
word pad_right
    let a n w c in
        n 0 max n! w n max w!
        w 1 + halloc let to in
            to a n memcpy + w n - c memset_bytes
            to w + 0 u8!
            to w
        end
    end
end

# The length of the line starting at index i, without its newline.
[*, addr:ptr, len:int | i:int] -> [* | n:int]
word __str_line
    let a n i in
        a i + n i - 10 index_of_byte dup 0 < if drop n i - end
    end
end

# 1 when the bytes are only spaces, tabs and carriage returns (or none).
[*, addr:ptr | len:int] -> [* | bool]
word __str_blank?
    for
        dup u8@ is? [32 | 9 | 13] not if drop 0 ret end
        1 +
    end
    drop 1
end

# A new string (free it with str_free): n spaces before each line that is
# not blank (only spaces, tabs and carriage returns), as Python's
# textwrap.indent.
[*, addr:ptr, len:int | n:int] -> [*, own addr:ptr | len:int]
word indent
    let a len k in
        len 2 * 16 + strbuf_new 0
        let sb i in
            while i len < do
                a len i __str_line
                let ln in
                    a i + ln __str_blank? not if sb k 32 _strbuf_fill drop end
                    # the line and its newline (when it has one)
                    sb a i + ln i + 1 + len min i - strbuf_append drop
                    ln 1 + i+!
                end
            end
            sb strbuf_detach
        end
    end
end

# A new string (free it with str_free), as Python's textwrap.dedent: the
# spaces and tabs all lines that are not blank begin with taken away, and
# lines of only spaces and tabs emptied.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word dedent
    let a n in
        # the margin: the longest run of spaces and tabs every line that is
        # not blank starts with
        0 -1 0
        let m mn i in
            while i n < do
                a n i __str_line
                let ln in
                    0 while dup ln < and-if a i + over + u8@ is? [32 | 9] end do 1 + end
                    let k in
                        k ln < if
                            mn 0 < if
                                a i + m! k mn!
                            else
                                0
                                while dup mn < over k < and and-if
                                    m over + u8@ a i + 2 pick + u8@ ==
                                end do 1 + end
                                mn!
                            end
                        end
                    end
                    ln 1 + i+!
                end
            end
            mn 0 max mn!
            n 1 + strbuf_new
            0 i!
            let sb in
                while i n < do
                    a n i __str_line
                    let ln in
                        0 while dup ln < and-if a i + over + u8@ is? [32 | 9] end do 1 + end
                        ln < if
                            sb a i + mn + ln mn - strbuf_append drop
                        end
                        i ln + n < if sb 10 strbuf_append_char drop end
                        ln 1 + i+!
                    end
                end
                sb strbuf_detach
            end
        end
    end
end

# Appends the byte, escaped as in a C string when it needs to be.
[*, sb:ptr | byte:int] -> [* | sb:ptr]
word __str_esc_byte
    let c in
        c match
            [10] => "\\n" strbuf_append
            [9] => "\\t" strbuf_append
            [13] => "\\r" strbuf_append
            [0] => "\\0" strbuf_append
            [34] => "\\\"" strbuf_append
            [92] => "\\\\" strbuf_append
            [_] =>
                c 32 < c 127 == or if
                    "\\x" strbuf_append
                    c 4 shr hex_char strbuf_append_char
                    c 15 band hex_char strbuf_append_char
                else
                    c strbuf_append_char
                end
        end
    end
end

# A new string (free it with str_free): the string as the inside of a C
# string literal, \n \t \r \0 \" \\ for those bytes and \xHH for the
# other control bytes (bytes from 128 on stay as they are).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word str_escape
    let a n in
        n 2 * 1 + strbuf_new
        # the bytes that stay, a run at a time
        0
        while dup n < do
            # (of 64 at most: 127 is a control byte here too, and looked for
            # in the run)
            a over + n 2 pick - 64 min 2dup _plain_len
            nip 2dup 127 index_of_byte dup 0 >= if nip else drop end
            nip over +
            let i j in
                a i + j i - strbuf_append
                j n < if a j + u8@ __str_esc_byte end
                j 1 +
            end
        end
        drop
        strbuf_detach
    end
end

# The code point {H...} there, and its bytes (0: none is there).
[*, addr:ptr | len:int] -> [*, cp:int | used:int]
word _str_code_point
    let a n in
        n 3 < if 0 0 ret end
        a u8@ '{' != if 0 0 ret end
        0 1
        let v k in
            while k n < k 7 < and and-if a k + u8@ hex_digit_value 0 >= end do
                v 4 shl a k + u8@ hex_digit_value bor v! 1 k+!
            end
            k 1 > k n < and and-if a k + u8@ '}' == end
            v 0x10ffff <= and v 11 shr 27 != and if v k 1 + ret end
        end
        0 0
    end
end

# A new string (free it with str_free) with the C escapes of the string
# read: \n \t \r \0 \a \b \f \v \e \\ \" \', \xHH and \u{H...} (a code point,
# UTF-8); ok is 0 (and the string what was read before it) at a backslash
# followed by anything else, or ending the string.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word str_unescape
    let a n in
        n 1 + strbuf_new 0 1
        let sb i ok in
            while i n < ok and do
                # the bytes before the next backslash, a run at a time
                a i + n i - 2dup 92 index_of_byte
                dup if
                    dup 0 < if drop else nip end
                    dup i+! sb -rot strbuf_append drop
                else
                    2drop drop i 1 + n >= if
                        0 ok!
                    else
                        a i + 1 + u8@ match
                            ['n'] => 10 ['t'] => 9 ['r'] => 13 ['0'] => 0
                            ['a'] => 7 ['b'] => 8 ['f'] => 12 ['v'] => 11
                            ['e'] => 27 ['\\'] => 92 ['"'] => 34 ['\''] => 39
                            ['x'] =>
                                i 3 + n < if
                                    a i + 2 + u8@ hex_digit_value 4 shl
                                    a i + 3 + u8@ hex_digit_value bor
                                    a i + 2 + u8@ hex_digit_value 0 <
                                    a i + 3 + u8@ hex_digit_value 0 < or if drop -1 else 2 i+! end
                                else
                                    -1
                                end
                            ['u'] =>
                                a i + 2 + n i - 2 - _str_code_point let cp k in
                                    k if sb cp strbuf_append_utf8 drop k 2 + i+! continue end
                                end
                                -1
                            [_] => -1
                        end
                        dup 0 < if drop 0 ok! else sb swap strbuf_append_char drop 2 i+! end
                    end
                end
            end
            sb strbuf_detach ok
        end
    end
end

# The byte offset of code point i of the UTF-8 string (counting from 0),
# or len when it has fewer.
[*, addr:ptr, len:int | i:int] -> [* | offset:int]
word utf8_offset
    over 0 <= over 0 <= or if drop 2drop 0 ret end
    __utf8_offset
end

# utf8_offset of an i of 1 or more in a string that is not empty: where the i-th
# byte after the first is that does not go on with a code point, sixteen at a time.
[*, addr:ptr:rsi, len:int:rcx | i:int:rdx] -> [* | offset:int:rax]
:asm __utf8_offset {
    mov eax, 0xbfbfbfbf            ; (10xxxxxx: as a number with a sign at most this)
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    pxor xmm2, xmm2
    mov eax, 1
.block:
    lea r8, [rax + 16]
    cmp r8, rcx
    jg .byte
    movdqu xmm0, [rsi + rax]
    pcmpgtb xmm0, xmm1
    pxor xmm3, xmm3
    psubb xmm3, xmm0
    psadbw xmm3, xmm2              ; how many start a code point
    movd r9d, xmm3
    psrldq xmm3, 8
    movd r10d, xmm3
    add r9, r10
    cmp r9, rdx
    jge .byte                      ; it is among these
    sub rdx, r9
    mov rax, r8
    jmp .block
.byte:
    cmp rax, rcx
    jge .done
    cmp byte [rsi + rax], -65
    jle .on
    dec rdx
    jz .done
.on:
    inc rax
    jmp .byte
.done:
}
;

# The longest start of the UTF-8 string no longer than max bytes that
# does not cut a code point in two.
[*, addr:ptr, len:int | max:int] -> [*, addr:ptr | len:int]
word utf8_truncate
    let a n m in
        a
        n m 0 max <= if n ret end
        m 0 max
        while dup 0 > and-if a over + u8@ 192 band 128 == end do 1 - end
    end
end

# The index of the first string of the list equal to the string, or -1.
[*, sl:List(str), addr:ptr | len:int] -> [* | index:int]
word strlist_index_of
    let sl a n in
        sl strlist_len for j in
            j sl over strlist_get a n streq if ret end
            drop
        end
        -1
    end
end

each-with List(str) strlist_len strlist_get

# 1 when the list holds the string.
[*, sl:List(str), addr:ptr | len:int] -> [* | bool]
word strlist_contains? strlist_index_of 0 >= end

# Adds the strings of the list other at the end of sl (the list may move:
# use the one returned).
[*, own sl:List(str) | other:List(str)] -> [* | own sl:List(str)]
word strlist_extend
    let o in
        o strlist_len for j in j >r o r> strlist_get strlist_push end
    end
end

# strcmp of the strings at two entries of a string list.
[*, p:ptr | q:ptr] -> [* | n:int]
word _strlist_cmp
    swap dup @ swap 8 + @ rot dup @ swap 8 + @ strcmp
end

# Sorting a list: each string has a record of 24 bytes, its first eight bytes
# as a number that compares as they do, and its address and length.  Most
# strings differ in the number, so few are read again.

# The first eight bytes as such a number (0 for those the string lacks).
[*, addr:ptr:rsi | len:int:rcx] -> [* | key:int:rax]
:asm __str_key {
    cmp rcx, 8
    jb .short
    mov rax, [rsi]
    jmp .loaded
.short:
    xor eax, eax
    test rcx, rcx
    jz .loaded
.byte:
    dec rcx
    shl rax, 8
    movzx edx, byte [rsi + rcx]
    or rax, rdx
    test rcx, rcx
    jnz .byte
.loaded:
    bswap rax
    btc rax, 63            ; (it is compared with a sign)
}
;

# 1 when record y goes before the record of key, a and n.
[*, y:ptr, key:int, a:ptr | n:int] -> [* | bool]
inline word __str_before?
    let y key a n in
        y @ key == if y 8 + @ y 16 + @ a n strcmp 0 < else y @ key < end
    end
end

# Record p copied to q.
[*, p:ptr | q:ptr] -> [*]
inline word __str_move
    let p q in
        q p @ ! q 8 + p 8 + @ ! q 16 + p 16 + @ !
    end
end

# The records from p up to end_ sorted in place, each put before the larger
# ones.
[*, p:ptr | end:ptr] -> [*]
word __str_sort_few
    over 24 + dup let p end_ i j in
        while i end_ < do
            i @ i 8 + @ i 16 + @ let key a n in
                i j!
                while
                    j p > and-if
                        j 24 - @ key == if a n j 16 - @ j 8 - @ strcmp 0 < else key j 24 - @ < end
                    end
                do
                    -24 j+!
                    j dup 24 + __str_move
                end
                j key ! j 8 + a ! j 16 + n !
            end
            24 i+!
        end
    end
end

# The sorted records from p up to mid and from mid up to end_, put in order
# at out.
[*, p:ptr, mid:ptr, end:ptr | out:ptr] -> [*]
word __str_merge
    2 pick let p mid end_ out q in
        # (else they are in order as they stand)
        mid end_ < and-if mid mid 24 - @ mid 16 - @ mid 8 - @ __str_before? end if
            while p mid < q end_ < and do
                q p @ p 8 + @ p 16 + @ __str_before? if
                    q out __str_move 24 q+!
                else
                    p out __str_move 24 p+!
                end
                24 out+!
            end
        end
        out p mid p - memcpy drop
        mid p - + q end_ q - memcpy 2drop
    end
end

const __STR_RUN 192                         # records sorted in place: 8

# Sorts the list's strings in place by strcmp (stable).
[* | sl:List(str)] -> [* | sl:List(str)]
word strlist_sort
    dup strlist_len over as List(any) da_data over 24 * let n cells_ size in
        n 2 < if ret end
        size 2 * blk_alloc dup dup size + let room src dst in
            src n for i in
                cells_ i 16 * + dup @ swap 8 + @ let a k in
                    dup a k __str_key ! dup 8 + a ! dup 16 + k !
                end
                24 +
            end
            drop
            0 while dup size < do
                dup src + over __STR_RUN + size min src + __str_sort_few
                __STR_RUN +
            end
            drop
            __STR_RUN while dup size < do
                0 while dup size < do
                    let w at in
                        src at + src at w + size min + src at w 2 * + size min + dst at + __str_merge
                        w at w 2 * +
                    end
                end
                drop
                src dst src! dst!
                2 *
            end
            drop
            src n for i in
                dup 8 + @ over 16 + @ let a k in
                    cells_ i 16 * + dup a ! 8 + k !
                end
                24 +
            end
            drop
            room size 2 * blk_free
        end
    end
end

# The text up to the first byte c, and what comes after it: all of it and ""
# when there is no c.  Both are parts of s.
#   "name=value" '=' cut_char                  # "name" "value"
[*, s:str | c:int] -> [*, before:str | after:str]
word cut_char
    let s:str c in
        s c index_of_byte let i in
            i 0 < if s "" else s.ptr i s.ptr i + 1 + s.len i - 1 - end
        end
    end
end
