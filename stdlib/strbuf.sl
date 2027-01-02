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

# The address of the contents; it changes when the buffer grows.
[* | sb:ptr] -> [* | addr:ptr in sb]
word strbuf_data @ end

# The number of bytes in the buffer.
[* | sb:ptr] -> [* | len:int]
word strbuf_len 8 + @ end

# The number of bytes the buffer holds before it has to grow.
[* | sb:ptr] -> [* | cap:int]
word strbuf_cap 16 + @ end

# As strbuf_new, its memory from the allocator A (blk.sl; 0 is strbuf_new's
# own): the buffer keeps it for its growth and strbuf_free.
[*, capacity:int | A:ptr] -> [* | own sb:ptr]
word strbuf_new_in
    swap 16 max swap
    let cap a in
        a 32 a_alloc
        dup 0 == if "strbuf: out of memory" die end
        a cap a_alloc
        dup 0 == if "strbuf: out of memory" die end
        over swap !
        dup 8 + 0 !
        dup 16 + cap !
        dup 24 + a !
    end
end
must-use

# A new, empty buffer with room for `capacity` bytes (at least 16).
[* | capacity:int] -> [* | own sb:ptr]
word strbuf_new
    16 max
    let cap in
        32 halloc
        dup 0 == if "strbuf: out of memory" die end
        cap blk_alloc
        dup 0 == if "strbuf: out of memory" die end
        over swap !
        dup 8 + 0 !
        dup 16 + cap !
        dup 24 + 0 !
    end
end
must-use

# The allocator the buffer's memory comes from (0: blk.sl's).
[* | sb:ptr] -> [* | A:ptr]
word strbuf_allocator 24 + @ end

# Frees the buffer and its contents.
[* | own sb:ptr] -> [*]
word strbuf_free
    dup 24 + @ 0 == if
        dup strbuf_data over strbuf_cap blk_free
        hfree ret
    end
    dup strbuf_allocator over dup strbuf_data swap strbuf_cap a_free
    dup strbuf_allocator swap 32 a_free
end

# The contents as a string of their own, NUL-terminated (the terminator is
# not counted in len); the buffer itself is freed.  Free the string with
# str_free.
[* | own sb:ptr] -> [*, own addr:ptr | len:int]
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

# Frees a string from strbuf_detach (or a word built on it).
[*, own addr:ptr | len:int] -> [*]
word str_free
    drop hfree
end allocator heap

# The string whose address and length are at p: what a struct's `field NAME
# str` is read with.
[* | p:ptr] -> [* | s:str]
inline word str@ let p in p @ p 8 + @ end end

[*, p:ptr | s:str] -> [*]
inline word str! let p s:str in p s.ptr ! p 8 + s.len ! end end

# Empties the buffer, keeping its memory.
[* | sb:ptr] -> [* | sb:ptr]
word strbuf_reset
    dup 8 + 0 !
end

# The contents so far (not NUL-terminated).
[* | sb:ptr] -> [*, addr:ptr in sb | len:int]
word strbuf_str
    dup strbuf_data swap strbuf_len
end

# Makes room for `extra` more bytes.  When the memory cannot be had, the
# program ends with "strbuf: out of memory" (a buffer that did not grow
# would be written past its end).
[*, sb:ptr | extra:int] -> [* | sb:ptr]
word strbuf_reserve
    let sb extra in
        sb strbuf_len extra +
        dup sb strbuf_cap > if
            dup 0 < if "strbuf: out of memory" die end
            sb strbuf_cap 2 * max
            let cap in
                sb strbuf_allocator sb strbuf_data sb strbuf_cap cap a_realloc
                dup 0 == if "strbuf: out of memory" die end
                sb swap !
                sb 16 + cap !
            end
        else
            drop
        end
        sb
    end
end

# Appends the byte when the buffer has room for it.
[*, sb:ptr | byte:int] -> [* | done:bool]
word __sb_put_char
    over 8 + @ 2 pick 16 + @ >= if 2drop 0 ret end
    over dup @ swap 8 + @ + swap u8!
    8 + 1 +!
    1
end

# Appends the len bytes at addr (which may be inside the buffer), growing
# the buffer as needed.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word strbuf_append
    let sb src n in
        sb 8 + @ n + sb 16 + @ <= n 0 >= and if
            sb @ sb 8 + @ + src n memcpy 2drop
            sb 8 + n +!
            sb ret
        end
        # (a source inside the buffer is where the buffer is after it grew; two
        # calls, so that -W memory sees that src is only read)
        src sb strbuf_data - sb n strbuf_reserve drop let off in
            sb strbuf_data sb strbuf_len +
            off sb strbuf_len u< if sb strbuf_data off + n memcpy else src n memcpy end
            2drop
        end
        sb
        dup 8 + over strbuf_len n + !
    end
end

# Appends one byte, growing the buffer as needed.
[*, sb:ptr | byte:int] -> [* | sb:ptr]
word strbuf_append_char
    2dup __sb_put_char if drop ret end
    swap 1 strbuf_reserve
    dup rot __sb_put_char drop
end

# Appends a non-negative n in decimal.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_digits
    let sb n in
        # (room for the most digits a cell has; then written in their place)
        sb 8 + @ 20 + sb 16 + @ > if sb 20 strbuf_reserve drop end
        sb 8 + sb @ sb 8 + @ + n 10 0 uint>buf sb @ - !
        sb
    end
end

# Appends n in decimal.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_int
    # (the most negative number is its own negation: its digits as an
    # unsigned one)
    dup 0 < if swap 45 strbuf_append_char swap neg end
    strbuf_append_digits
end
wrapping

# Appends the unsigned n in decimal.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_uint
    let sb n in
        sb 128 strbuf_reserve
        dup strbuf_data over strbuf_len + n 10 0 uint>buf
        over strbuf_data - over 8 + swap !
    end
end

# Appends the unsigned n in lowercase hexadecimal, without 0x.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_hex
    let sb n in
        sb 128 strbuf_reserve
        dup strbuf_data over strbuf_len + n 16 0 uint>buf
        over strbuf_data - over 8 + swap !
    end
end

# Appends n / 10^d, n unsigned, for a d over 19: 10^d is over any n, so all digits are
# after the point.
[*, sb:ptr, n:int | d:int] -> [* | sb:ptr]
word __strbuf_small
    let n d in
        "0." strbuf_append dup strbuf_len d + 20 - '0' strbuf_pad_to 32 strbuf_reserve
        dup strbuf_data over strbuf_len + n 10 20 uint>buf
        over strbuf_data - over 8 + swap !
    end
end

# Appends n / 10^decimals with that many digits after the point (n is a
# count of 10^-decimals units: 12345 2 gives 123.45, -5 3 gives -0.005).
[*, sb:ptr, n:int | decimals:int] -> [* | sb:ptr]
word strbuf_append_fixed
    let sb n d in
        n 0 < if sb 45 strbuf_append_char drop end
        d 19 > if sb n abs d __strbuf_small ret end
        1 d for 10 * end
        let p in
            sb n abs p u/ strbuf_append_uint drop
            d 0 > if
                sb 46 strbuf_append_char
                128 strbuf_reserve
                dup strbuf_data over strbuf_len + n abs p u% 10 d uint>buf
                over strbuf_data - over 8 + swap !
                drop
            end
            sb
        end
    end
end wrapping

# Appends the low nbytes (1 to 8) bytes of x, the lowest first.
[*, sb:ptr, x:any | nbytes:int] -> [* | sb:ptr]
word strbuf_append_le
    let sb x k in
        sb 8 strbuf_reserve
        dup strbuf_data over strbuf_len + x !
        dup 8 + over strbuf_len k 8 min + !
    end
end

# How many of the len bytes at addr come before the first one a quoted
# string escapes: a double quote, a backslash or a control byte (below 32).
[*, addr:ptr:rdi | len:int:rcx] -> [* | n:int:rax]
:asm _plain_len {
    ; 16 bytes at a time: xmm1 holds 31s, xmm2 '"'s, xmm3 '\'s; r9d a bit for
    ; each byte that is at most 31 or one of the two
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

# Writes the low n (0 to 8) bytes of x at dst, the highest first, and 8 bytes in all.
[*, dst:ptr:rdi, x:int:rax | n:int:rcx] -> [*]
:asm __be_put {
    neg ecx
    lea ecx, [rcx*8 + 64]
    shl rax, cl
    bswap rax
    mov [rdi], rax
}
;

# Appends the low nbytes (1 to 8) bytes of x, the highest first.
[*, sb:ptr, x:int | nbytes:int] -> [* | sb:ptr]
word strbuf_append_be
    let sb x k in
        k 0 max 8 min k!
        sb 8 strbuf_reserve
        dup strbuf_data over strbuf_len + x k __be_put
        dup 8 + over strbuf_len k + !
    end
end

# Appends n zero bytes.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word strbuf_append_zeros
    let sb n in
        sb n 0 max strbuf_reserve
        dup strbuf_data over strbuf_len + n 0 max memzero
        dup 8 + over strbuf_len n 0 max + !
    end
end

# Appends n copies of the byte (none for an n of 0 or less).
[*, sb:ptr, n:int | byte:int] -> [* | sb:ptr]
word _strbuf_fill
    let n c in
        n 0 <= if ret end
        n strbuf_reserve
        dup strbuf_data over strbuf_len + n c memset_bytes
        dup 8 + over strbuf_len n + !
    end
end

# Appends copies of the byte until the buffer holds len bytes (nothing
# when it holds that many already).
[*, sb:ptr, len:int | byte:int] -> [* | sb:ptr]
word strbuf_pad_to
    let n c in dup strbuf_len n swap - c _strbuf_fill end
end

# Keeps the first len bytes (all of them when it holds fewer).
[*, sb:ptr | len:int] -> [* | sb:ptr]
word strbuf_truncate
    over strbuf_len min 0 max over 8 + swap !
end

# Inserts the bytes at index pos (0 to the length; past it, at the end).  They must not
# lie in the buffer itself.
[*, sb:ptr, pos:int, addr:ptr | len:int] -> [* | sb:ptr]
word strbuf_insert
    let sb pos a n in
        pos 0 max sb strbuf_len min pos!
        sb n strbuf_reserve drop
        sb strbuf_data pos + dup n + swap sb strbuf_len pos - memmove
        sb strbuf_data pos + a n memcpy 2drop
        sb 8 + sb strbuf_len n + !
        sb
    end
end
