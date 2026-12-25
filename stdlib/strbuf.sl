# strbuf - a growable string buffer
#
# Build a string piece by piece, then read it back with strbuf_str:
#
#   64 strbuf_new
#   "count: " strbuf_append 42 strbuf_append_int 10 strbuf_append_char
#   dup strbuf_str write_buf
#   strbuf_free
#
# strbuf_detach hands the contents over as a string of its own (and frees
# the rest of the buffer); such strings, and those the str, fmt, fs and
# process libraries return, are freed with str_free.
#
# The append words leave the buffer on the stack, so calls chain.  The
# buffer grows as needed (to at least twice its size), so the address
# strbuf_str returns is valid only until the next append.
#
# Layout (32 bytes, heap allocated; the data is a blk.sl block, a mapping of
# its own over BLK_BIG bytes):
#   [sb + 0]   data address
#   [sb + 8]   length
#   [sb + 16]  capacity
#   [sb + 24]  allocator the memory comes from (0: blk.sl's)

import stdlib.sl
import hma.sl
import blk.sl

#strbuf_data [* | sb:ptr] -> [* | addr:ptr]
# The address of the contents; it changes when the buffer grows.
word strbuf_data @ end

#strbuf_len [* | sb:ptr] -> [* | len:int]
# The number of bytes in the buffer.
word strbuf_len 8 + @ end

#strbuf_cap [* | sb:ptr] -> [* | cap:int]
# The number of bytes the buffer holds before it has to grow.
word strbuf_cap 16 + @ end

#strbuf_new_in [*, capacity:int | A:ptr] -> [* | sb:ptr]
# As strbuf_new, its memory from the allocator A (blk.sl; 0 is strbuf_new's
# own): the buffer keeps it for its growth and strbuf_free.
word strbuf_new_in
    swap 16 max swap
    with cap a in
        a @ 32 a_alloc
        dup 0 == if "strbuf: out of memory" die end
        a @ cap @ a_alloc
        dup 0 == if "strbuf: out of memory" die end
        over swap !
        dup 8 + 0 !
        dup 16 + cap @ !
        dup 24 + a @ !
    end
end
must-use

#strbuf_new [* | capacity:int] -> [* | sb:ptr]
# A new, empty buffer with room for `capacity` bytes (at least 16).
word strbuf_new
    16 max
    with cap in
        32 halloc
        dup 0 == if "strbuf: out of memory" die end
        cap @ blk_alloc
        dup 0 == if "strbuf: out of memory" die end
        over swap !
        dup 8 + 0 !
        dup 16 + cap @ !
        dup 24 + 0 !
    end
end
must-use

#strbuf_allocator [* | sb:ptr] -> [* | A:ptr]
# The allocator the buffer's memory comes from (0: blk.sl's).
word strbuf_allocator 24 + @ end

#strbuf_free [* | sb:ptr] -> [*]
# Frees the buffer and its contents.
word strbuf_free
    dup 24 + @ 0 == if
        dup strbuf_data over strbuf_cap blk_free
        hfree ret
    end
    dup strbuf_allocator over dup strbuf_data swap strbuf_cap a_free
    dup strbuf_allocator swap 32 a_free
end

#strbuf_detach [* | sb:ptr] -> [*, addr:ptr | len:int]
# The contents as a string of their own, NUL-terminated (the terminator is
# not counted in len); the buffer itself is freed.  Free the string with
# str_free.
word strbuf_detach
    0 strbuf_append_char
    dup strbuf_cap blk_big? over strbuf_allocator or if
        # a mapping of its own, or an allocator's block: the string is copied
        # to a block str_free takes
        dup strbuf_len dup halloc
        dup 3 pick strbuf_data 3 pick memcpy 2drop
        2 pick strbuf_free rot drop
        swap 1 - ret
    end
    dup strbuf_data over strbuf_len 1 -
    rot hfree
end

#str_free [*, addr:ptr | len:int] -> [*]
# Frees a string from strbuf_detach (or a word built on it).
word str_free
    drop hfree
end

#strbuf_reset [* | sb:ptr] -> [* | sb:ptr]
# Empties the buffer, keeping its memory.
word strbuf_reset
    dup 8 + 0 !
end

#strbuf_str [* | sb:ptr] -> [*, addr:ptr | len:int]
# The contents so far (not NUL-terminated).
word strbuf_str
    dup strbuf_data swap strbuf_len
end

#strbuf_reserve [*, sb:ptr | extra:int] -> [* | sb:ptr]
# Makes room for `extra` more bytes.  When the memory cannot be had, the
# program ends with "strbuf: out of memory" (a buffer that did not grow
# would be written past its end).
word strbuf_reserve
    with sb extra in
        sb @ strbuf_len extra @ +
        dup sb @ strbuf_cap > if
            dup 0 < if "strbuf: out of memory" die end
            sb @ strbuf_cap 2 * max
            with cap in
                sb @ strbuf_allocator sb @ strbuf_data sb @ strbuf_cap cap @ a_realloc
                dup 0 == if "strbuf: out of memory" die end
                sb @ swap !
                sb @ 16 + cap @ !
            end
        else
            drop
        end
        sb @
    end
end

#__sb_put [*, sb:ptr, addr:ptr | len:int] -> [* | done:flag]
# Appends the bytes when the buffer has room for them.
:asm __sb_put [*, sb:ptr:rdi, addr:ptr:rsi | len:int:rcx] -> [* | done:flag:rax] {
    mov rdx, [rdi + 8]
    lea r8, [rdx + rcx]
    xor eax, eax
    test rcx, rcx
    js .done
    cmp r8, [rdi + 16]
    jg .done
    mov [rdi + 8], r8
    add rdx, [rdi]
    inc eax
    cmp rcx, 16
    jb .short
    ; 16 bytes at a time, the last ones again with some before them
    movdqu xmm1, [rsi + rcx - 16]
    lea r9, [rdx + rcx - 16]
.block:
    movdqu xmm0, [rsi]
    movdqu [rdx], xmm0
    add rsi, 16
    add rdx, 16
    cmp rdx, r9
    jb .block
    movdqu [r9], xmm1
    jmp .done
.short:
    cmp ecx, 8
    jb .few
    mov r8, [rsi]
    mov r9, [rsi + rcx - 8]
    mov [rdx], r8
    mov [rdx + rcx - 8], r9
    jmp .done
.few:
    test ecx, ecx
    jz .done
    cmp ecx, 4
    jb .byte
    mov r8d, [rsi]
    mov r9d, [rsi + rcx - 4]
    mov [rdx], r8d
    mov [rdx + rcx - 4], r9d
    jmp .done
.byte:
    movzx r8d, byte [rsi]
    mov [rdx], r8b
    inc rsi
    inc rdx
    dec ecx
    jnz .byte
.done:
}
;

#__sb_put_char [*, sb:ptr | byte:byte] -> [* | done:flag]
# Appends the byte when the buffer has room for it.
:asm __sb_put_char [*, sb:ptr:rdi | byte:byte:rsi] -> [* | done:flag:rax] {
    mov rdx, [rdi + 8]
    xor eax, eax
    cmp rdx, [rdi + 16]
    jge .done
    mov rcx, [rdi]
    mov [rcx + rdx], sil
    inc qword [rdi + 8]
    inc eax
.done:
}
;

#strbuf_append [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# Appends the len bytes at addr (which may be inside the buffer), growing
# the buffer as needed.
word strbuf_append
    let sb src n in
ifndef __L2_CHECK_MEMORY
        # (else memcpy below checks the source)
        sb src n __sb_put if sb ret end
endif
        sb strbuf_data
        sb n strbuf_reserve
        # a source inside the buffer follows it when it moved
        over sb strbuf_data != if
            src 2 pick - dup sb strbuf_len u< if sb strbuf_data + src! else drop end
        end
        nip
        dup strbuf_data over strbuf_len + src n memcpy 2drop
        dup 8 + over strbuf_len n + !
    end
end

#strbuf_append_char [*, sb:ptr | byte:byte] -> [* | sb:ptr]
# Appends one byte, growing the buffer as needed.
word strbuf_append_char
    2dup __sb_put_char if drop ret end
    swap 1 strbuf_reserve
    dup rot __sb_put_char drop
end

# Appends a non-negative n in decimal.
#strbuf_append_digits [*, sb:ptr | n] -> [* | sb:ptr]
word strbuf_append_digits
    # room for the digits all at once, then written in their place
    dup _dec_len
    with n d in
        d @ strbuf_reserve
        dup strbuf_data over strbuf_len + n @ 10 0 uint>buf drop
        dup 8 + over strbuf_len d @ + !
    end
end

#strbuf_append_int [*, sb:ptr | n] -> [* | sb:ptr]
# Appends n in decimal.
word strbuf_append_int
    # (the most negative number is its own negation: its digits as an
    # unsigned one)
    dup 0 < if swap 45 strbuf_append_char swap neg end
    strbuf_append_digits
end
wrapping

#strbuf_append_uint [*, sb:ptr | n] -> [* | sb:ptr]
# Appends the unsigned n in decimal.
word strbuf_append_uint
    with sb n in
        sb @ 128 strbuf_reserve
        dup strbuf_data over strbuf_len + n @ 10 0 uint>buf
        over strbuf_data - over 8 + swap !
    end
end

#strbuf_append_hex [*, sb:ptr | n] -> [* | sb:ptr]
# Appends the unsigned n in lowercase hexadecimal, without 0x.
word strbuf_append_hex
    with sb n in
        sb @ 128 strbuf_reserve
        dup strbuf_data over strbuf_len + n @ 16 0 uint>buf
        over strbuf_data - over 8 + swap !
    end
end

#strbuf_append_fixed [*, sb:ptr, n:int | decimals:int] -> [* | sb:ptr]
# Appends n / 10^decimals with that many digits after the point (n is a
# count of 10^-decimals units: 12345 2 gives 123.45, -5 3 gives -0.005).
word strbuf_append_fixed
    with sb n d in
        n @ 0 < if sb @ 45 strbuf_append_char drop end
        1 d @ for 10 * end
        with p in
            sb @ n @ abs p @ u/ strbuf_append_uint drop
            d @ 0 > if
                sb @ 46 strbuf_append_char
                128 strbuf_reserve
                dup strbuf_data over strbuf_len + n @ abs p @ u% 10 d @ uint>buf
                over strbuf_data - over 8 + swap !
                drop
            end
            sb @
        end
    end
end

#strbuf_append_le [*, sb:ptr, x | nbytes:int] -> [* | sb:ptr]
# Appends the low nbytes (1 to 8) bytes of x, the lowest first.
word strbuf_append_le
    with sb x k in
        sb @ 8 strbuf_reserve
        dup strbuf_data over strbuf_len + x @ !
        dup 8 + over strbuf_len k @ 8 min + !
    end
end

#_plain_len [*, addr:ptr | len:int] -> [* | n:int]
# How many of the len bytes at addr come before the first one a quoted
# string escapes: a double quote, a backslash or a control byte (below 32).
:asm _plain_len [*, addr:ptr:rdi | len:int:rcx] -> [* | n:int:rax] {
    xor eax, eax           ; the bytes looked at
    test rcx, rcx
    jle .done
    mov edx, 0x1f1f1f1f
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    mov edx, 0x22222222
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x5c5c5c5c
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
.block:
    lea r8, [rdi + rax]
    mov rdx, rcx
    sub rdx, rax
    cmp rdx, 16
    jae .load
    ; fewer than sixteen left: the block may go past them, but not into
    ; the next page
    mov r9d, r8d
    and r9d, 4095
    cmp r9d, 4080
    ja .byte
.load:
    movdqu xmm0, [r8]
    movdqa xmm4, xmm0
    pminub xmm4, xmm1
    pcmpeqb xmm4, xmm0     ; at most 31
    movdqa xmm5, xmm0
    pcmpeqb xmm5, xmm2
    por xmm4, xmm5
    pcmpeqb xmm0, xmm3
    por xmm4, xmm0
    pmovmskb r9d, xmm4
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
    cmp edx, 32
    jb .done
    cmp edx, 34
    je .done
    cmp edx, 92
    je .done
    inc rax
    cmp rax, rcx
    jb .byte
.done:
}
;

#strbuf_append_be [*, sb:ptr, x | nbytes:int] -> [* | sb:ptr]
# Appends the low nbytes (1 to 8) bytes of x, the highest first.
word strbuf_append_be
    with sb x k in
        sb @ k @ for x @ r@ 1 - 8 * shr 255 band strbuf_append_char end
    end
end

#strbuf_append_zeros [*, sb:ptr | n:int] -> [* | sb:ptr]
# Appends n zero bytes.
word strbuf_append_zeros
    with sb n in
        sb @ n @ 0 max strbuf_reserve
        dup strbuf_data over strbuf_len + n @ 0 max memzero
        dup 8 + over strbuf_len n @ 0 max + !
    end
end

#_strbuf_fill [*, sb:ptr, n:int | byte:byte] -> [* | sb:ptr]
# Appends n copies of the byte (none for an n of 0 or less).
word _strbuf_fill
    with n c in
        n @ 0 <= if ret end
        n @ strbuf_reserve
        dup strbuf_data over strbuf_len + n @ c @ memset_bytes
        dup 8 + over strbuf_len n @ + !
    end
end

#strbuf_pad_to [*, sb:ptr, len:int | byte:byte] -> [* | sb:ptr]
# Appends copies of the byte until the buffer holds len bytes (nothing
# when it holds that many already).
word strbuf_pad_to
    with n c in dup strbuf_len n @ swap - c @ _strbuf_fill end
end

#strbuf_truncate [*, sb:ptr | len:int] -> [* | sb:ptr]
# Keeps the first len bytes (all of them when it holds fewer).
word strbuf_truncate
    over strbuf_len min 0 max over 8 + swap !
end

#strbuf_insert [*, sb:ptr, pos:int, addr:ptr | len:int] -> [* | sb:ptr]
# Inserts the bytes at index pos (0 to the length; past it, at the end).
word strbuf_insert
    with sb pos a n in
        pos @ 0 max sb @ strbuf_len min pos swap !
        sb @ n @ strbuf_reserve drop
        sb @ strbuf_data pos @ + dup n @ + swap sb @ strbuf_len pos @ - memmove
        sb @ strbuf_data pos @ + a @ n @ memcpy 2drop
        sb @ 8 + sb @ strbuf_len n @ + !
        sb @
    end
end
