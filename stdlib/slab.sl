# slab - a fast allocator for many small blocks, freed without a size
#
#   24 slab_alloc ... slab_free
#
# A block of up to 1008 bytes comes from a free list of its size class
# (16-byte steps, its header included) or is cut from a chunk of 1 MiB;
# freeing puts it back on its list (the chunks are never given back).  A
# larger block, up to 1 GiB, is a power of two of bytes from hma.sl's
# halloc, also kept on a list of its class when freed; a larger one still
# is halloc's and goes back to it.  Blocks are 16-byte aligned and not
# zeroed.  The lists are the program's (one set, no lock): a program with
# threads takes a lock around these words.
#
# The cell before a block holds its class (0: halloc's own, its size in
# the cell before that).

import stdlib.sl
import hma.sl

#__slab_reserve [*] -> [*]
word __slab_reserve
    "slab_state: resq 3" ct-output-append-bss
end
immediate compile-only
__slab_reserve

#__slab_state [*] -> [* | addr]
# The class lists (an array of 136 cells, made at the first call), the
# chunk's next free byte and its end.
:asm __slab_state {
    lea rax, [rel slab_state]
    sub r12, 8
    mov [r12], rax
}
;

#__slab_log2up [* | n] -> [* | k]
# The least k with 2^k >= n (n > 1).
:asm __slab_log2up {
    mov rax, [r12]
    dec rax
    bsr rax, rax
    inc rax
    mov [r12], rax
}
;

#__slab_pop [* | c] -> [* | p]
# A block from class c's list, or 0.
word __slab_pop
    cells __slab_state @ +
    dup @ dup if tuck @ ! else nip end
end

#slab_alloc [* | n] -> [* | p]
# n bytes (n >= 0), 16-byte aligned; 0 when the memory cannot be had.
word slab_alloc
    __slab_state @ 0 == if
        136 cells dup halloc dup rot memzero __slab_state swap !
    end
    dup 1008 > over 1073741824 <= and if
        __slab_log2up 100 +
        with c in
            c @ __slab_pop dup if ret end
            drop
            1 c @ 100 - shl 16 + halloc
            dup 0 == if ret end
            dup 8 + c @ !
            16 +
        end
        ret
    end
    dup 1008 <= if
        15 + 4 shr 1 +
        with c in
            c @ __slab_pop dup if ret end
            drop
            __slab_state 8 + @ c @ 16 * + __slab_state 16 + @ > if
                1048592 halloc
                dup 0 == if ret end
                dup 1048592 + __slab_state 16 + swap !
                15 + -16 band __slab_state 8 + swap !
            end
            __slab_state 8 + @
            dup 8 + c @ !
            dup c @ 16 * + __slab_state 8 + swap !
            16 +
        end
        ret
    end
    dup 16 + halloc
    dup 0 == if nip ret end
    dup rot !
    dup 8 + 0 !
    16 +
end

#slab_size [* | p] -> [* | n]
# How many bytes the block can hold (at least what was asked for).
word slab_size
    dup 8 - @
    dup 0 == if drop 16 - @ ret end
    nip dup 100 >= if 100 - 1 swap shl else 16 * 16 - end
end

#slab_free [* | p] -> [*]
# Gives the block back (0 is ignored).
word slab_free
    dup 0 == if drop ret end
    dup 8 - @
    dup 0 == if drop 16 - hfree ret end
    cells __slab_state @ +
    with p list in
        p @ list @ @ !
        list @ p @ !
    end
end

#slab_realloc [*, p | n] -> [* | p']
# The block made n bytes (p itself when it has the room; slab_alloc for
# a p of 0), its bytes kept.
word slab_realloc
    over 0 == if nip slab_alloc ret end
    over slab_size
    with p n cap in
        n @ cap @ <= if p @ ret end
        n @ slab_alloc
        dup 0 == if ret end
        dup p @ cap @ memmove
        p @ slab_free
    end
end
