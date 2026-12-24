# encoding - hexadecimal, base64, percent-encoding and LEB128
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

#hex_encode [*, src_addr:ptr, len:int | dst_addr:ptr] -> [*, dst_addr:ptr | hex_len:int]
# Writes the len bytes at src as 2*len lowercase hexadecimal digits at dst
# and leaves that string.
:asm hex_encode [*, src:ptr:rsi, len:int:rcx | dst:ptr:rdi] -> [*, dst2:r9 | hex_len:int:r8] {
    mov r9, rdi
    lea r8, [rcx + rcx]
    test rcx, rcx
    jz .done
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

#hex_decode [*, src_addr:ptr, len:int | dst_addr:ptr] -> [*, dst_addr:ptr, n:int | ok:flag]
# Writes the bytes the len hexadecimal digits at src stand for (either
# case) at dst: n bytes, and ok 1; ok 0 for an odd len or a byte that is
# not a digit (n then counts the bytes written before it).
word hex_decode
    0 with s n d k in
        while k @ 2 * 1 + n @ < do
            s @ k @ 2 * + c@ hex_digit_value s @ k @ 2 * + 1 + c@ hex_digit_value
            2dup bor 0 < if 2drop d @ k @ 0 ret end
            swap 4 shl bor d @ k @ + swap c!
            k 1 +!
        end
        d @ k @ n @ 1 band 0 ==
    end
end

#to_hex [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The bytes as lowercase hexadecimal digits, a new string.
word to_hex
    dup 2 * 1 + strbuf_new
    let a n sb in
        a n sb strbuf_data hex_encode nip
        sb 8 + swap !
        sb strbuf_detach
    end
end

#from_hex [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# The bytes the hexadecimal digits stand for, a new string.
word from_hex
    dup 2 / 1 + strbuf_new
    let a n sb in
        a n sb strbuf_data hex_decode
        let k ok in
            drop sb 8 + k !
            sb strbuf_detach ok
        end
    end
end

#__b64_char [*, v:int | url:int] -> [* | byte:byte]
# The base64 digit of 0 .. 63, of the URL alphabet when url is nonzero.
word __b64_char
    swap
    dup 26 < if 65 + nip ret end
    dup 52 < if 71 + nip ret end
    dup 62 < if 4 - nip ret end
    62 == if if 45 else 43 end else if 95 else 47 end end
end

#__b64_val [* | byte:byte] -> [* | v:int]
# The value of a base64 digit of either alphabet, or -1.
word __b64_val
    dup 65 >= over 90 <= and if 65 - ret end
    dup 97 >= over 122 <= and if 71 - ret end
    dup 48 >= over 57 <= and if 4 + ret end
    dup 43 == over 45 == or if drop 62 ret end
    dup 47 == over 95 == or if drop 63 ret end
    drop -1
end

#__b64_encode [*, addr:ptr, len:int | url:int] -> [*, addr:ptr | len:int]
# The bytes in base64, with = padding unless url (no padding then).
word __b64_encode
    let a n url in
        n 4 * 3 / 4 + strbuf_new 0
        with sb i in
            while i @ 3 + n <= do
                a i @ + dup c@ 16 shl over 1 + c@ 8 shl bor swap 2 + c@ bor
                let v in
                    4 for
                        sb @ v r@ 1 - 6 * shr 63 band url __b64_char strbuf_append_char drop
                    end
                end
                i 3 +!
            end
            n i @ - dup 0 > if
                a i @ + c@ 16 shl
                over 2 == if a i @ + 1 + c@ 8 shl bor end
                let rest v in
                    rest 1 + for
                        sb @ v 18 rest 1 + r@ - 6 * - shr 63 band url __b64_char strbuf_append_char drop
                    end
                    url not if
                        3 rest - for sb @ 61 strbuf_append_char drop end
                    end
                end
            else
                drop
            end
            sb @ strbuf_detach
        end
    end
end

#base64_encode [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The bytes in base64 (RFC 4648: A-Z a-z 0-9 + /, padded with =), a new
# string.
word base64_encode 0 __b64_encode end

#base64url_encode [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The bytes in base64 with the URL alphabet (- and _ for + and /) and no
# padding, a new string.
word base64url_encode 1 __b64_encode end

#base64_decode [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# The bytes the base64 text stands for (either alphabet, with or without
# = padding), a new string.  ok is 0 for a byte outside the alphabet, a
# padding in the middle or a lone digit at the end.
word base64_decode
    let a n in
        n 3 * 4 / 3 + strbuf_new 0 0 0 1
        with sb acc bits i ok in
            while i @ n < do
                a i @ + c@
                dup 61 == if
                    # padding: only at the end
                    drop
                    while i @ n < if a i @ + c@ 61 == else 0 end do i 1 +! end
                    i @ n < if ok 0 ! end
                    break
                end
                __b64_val dup 0 < if drop ok 0 ! break end
                acc @ 6 shl bor acc swap !
                bits 6 +!
                bits @ 8 >= if
                    bits -8 +!
                    sb @ acc @ bits @ shr 255 band strbuf_append_char drop
                end
                i 1 +!
            end
            bits @ 6 >= if ok 0 ! end
            sb @ strbuf_detach ok @
        end
    end
end

#url_encode [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The bytes percent-encoded (RFC 3986): letters, digits and - . _ ~ as
# they are, every other byte as %XX (upper case), a new string.
word url_encode
    let a n in
        n 3 * 1 + strbuf_new
        n for
            a n r@ - + c@
            dup 48 >= over 57 <= and
            over 32 bor dup 97 >= swap 122 <= and or
            over 45 == or over 46 == or over 95 == or over 126 == or if
                strbuf_append_char
            else
                >r 37 strbuf_append_char
                r@ 4 shr hex_char dup 96 > if 32 - end strbuf_append_char
                r> 15 band hex_char dup 96 > if 32 - end strbuf_append_char
            end
        end
        strbuf_detach
    end
end

#url_decode [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# The text with each %XX read as the byte it stands for, a new string (a
# + stays a +); ok is 0 for a % without two hex digits after it.
word url_decode
    let a n in
        n 1 + strbuf_new 0 1
        with sb i ok in
            while i @ n < do
                a i @ + c@
                dup 37 == if
                    drop
                    i @ 2 + n < if
                        a i @ + 1 + c@ hex_digit_value a i @ + 2 + c@ hex_digit_value
                        2dup bor 0 < if 2drop ok 0 ! break end
                        swap 4 shl bor sb @ swap strbuf_append_char drop
                        i 3 +!
                    else
                        ok 0 ! break
                    end
                else
                    sb @ swap strbuf_append_char drop
                    i 1 +!
                end
            end
            sb @ strbuf_detach ok @
        end
    end
end

#strbuf_append_uleb [*, sb:ptr | n:int] -> [* | sb:ptr]
# Appends n as unsigned LEB128 (7 bits a byte, the lowest first).
word strbuf_append_uleb
    begin
        dup 127 u> if
            dup 127 band 128 bor rot swap strbuf_append_char swap 7 shr
        else
            strbuf_append_char ret
        end
    again
end

#strbuf_append_sleb [*, sb:ptr | n:int] -> [* | sb:ptr]
# Appends n as signed LEB128.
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

#uleb_decode [*, addr:ptr | len:int] -> [*, value:int | size:int]
# The unsigned LEB128 number at the start of the bytes and how many bytes
# it takes; size 0 when the bytes end inside it or it needs more than 64
# bits.
word uleb_decode
    0 0 0
    with a n v shift i in
        while i @ n @ < do
            a @ i @ + c@
            shift @ 63 > if drop 0 0 ret end
            dup 127 band shift @ shl v @ bor v swap !
            shift 7 +!
            i 1 +!
            128 band 0 == if v @ i @ ret end
        end
        0 0
    end
end
wrapping

#sleb_decode [*, addr:ptr | len:int] -> [*, value:int | size:int]
# The signed LEB128 number at the start of the bytes and how many bytes it
# takes; size 0 when the bytes end inside it.
word sleb_decode
    0 0 0
    with a n v shift i in
        while i @ n @ < do
            a @ i @ + c@
            shift @ 63 > if drop 0 0 ret end
            dup 127 band shift @ shl v @ bor v swap !
            shift 7 +!
            i 1 +!
            dup 128 band 0 == if
                64 band shift @ 64 < and if v @ -1 shift @ shl bor v swap ! end
                v @ i @ ret
            end
            drop
        end
        0 0
    end
end
wrapping
