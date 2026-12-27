# slab - a fast allocator for many small blocks, freed without a size
#
#   24 slab_alloc ... slab_free
#
# A block of up to 1008 bytes comes from a free list of its size class
# (16-byte steps, its header included) or is cut from a chunk of 1 MiB;
# freeing puts it back on its list (the chunks are kept until slab_reset).  A
# larger block, up to 1 GiB, is a power of two of bytes from hma.sl's
# halloc, also kept on a list of its class when freed; a larger one still
# is halloc's and goes back to it.  Blocks are 16-byte aligned and not
# zeroed.  The lists are the program's (one set): once threads run,
# slab_alloc, slab_free and slab_reset take a lock.
#
# The cell before a block holds its class (0: halloc's own, its size in
# the cell before that).  slab_reset gives back everything slab holds.

import stdlib.sl
import hma.sl
import blk.sl

#__slab_reserve [*] -> [*]
word __slab_reserve
    "alignb 8\nslab_state: resq 5" ct-output-append-bss
end
immediate compile-only
__slab_reserve

#__slab_state [*] -> [* | addr:ptr]
# The class lists (an array of 136 cells, made at the first call), the
# chunk's next free byte, its end, and the list of what slab got from
# halloc (its chunks and its blocks of a power of two, each linked
# through its first cell); then the lock (core.sl's _tls_lock).
:asm __slab_state [*] -> [* | addr:ptr:rax] { lea rax, [rel slab_state] }
;

#__slab_log2up [* | n:int] -> [* | k:int]
# The least k with 2^k >= n (n > 1).
:asm __slab_log2up [* | n:int:rax] -> [* | k:int:rax] {
    dec rax
    bsr rax, rax
    inc rax
}
;

#__slab_track [* | q:ptr] -> [* | q:ptr]
# Puts q, a block from halloc, on the list slab_reset gives back.
word __slab_track
    __slab_state 24 + @ over swap !
    __slab_state 24 + over !
end

#__slab_pop [* | c:int] -> [* | p:ptr]
# A block from class c's list, or 0.
word __slab_pop
    cells __slab_state @ +
    dup @ dup if tuck @ ! else nip end
end

#slab_alloc [* | n:int] -> [* | own p:ptr]
# n bytes (n >= 0), 16-byte aligned; 0 when the memory cannot be had.
word slab_alloc
ifdef __L2_HEAP_PROFILE
    dup 5 _hp_count
endif
    _threads_on? if __slab_alloc_locked else __slab_alloc end
end noinline
must-use

# (the entry points a test and a jump: the locked calls words of their
# own, so that a caller's code holds no copy of them)
#__slab_alloc_locked [* | n:int] -> [* | p:ptr]
word __slab_alloc_locked __slab_state 32 + dup >r _tls_lock __slab_alloc r> _tls_unlock end noinline

#__slab_alloc [* | n:int] -> [* | p:ptr]
# slab_alloc without the lock.
word __slab_alloc
    __slab_state @ 0 == if
        136 cells dup halloc dup rot memzero __slab_state swap !
    end
    dup 1008 > over 1073741824 <= and if
        __slab_log2up 100 +
        let c in
            c __slab_pop dup if ret end
            drop
            1 c 100 - shl 16 + halloc
            dup 0 == if ret end
            __slab_track
            dup 8 + c !
            16 +
        end
        ret
    end
    dup 1008 <= if
        15 + 4 shr 1 +
        let c in
            c __slab_pop dup if ret end
            drop
            __slab_state 8 + @ c 16 * + __slab_state 16 + @ > if
                1048608 halloc
                dup 0 == if ret end
                __slab_track
                dup 1048608 + __slab_state 16 + swap !
                23 + -16 band __slab_state 8 + swap !
            end
            __slab_state 8 + @
            dup 8 + c !
            dup c 16 * + __slab_state 8 + swap !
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

#slab_size [* | p:ptr] -> [* | n:int]
# How many bytes the block can hold (at least what was asked for).
word slab_size
    dup 8 - @
    dup 0 == if drop 16 - @ ret end
    nip dup 100 >= if 100 - 1 swap shl else 16 * 16 - end
end

#slab_free [* | p:ptr] -> [*]
# Gives the block back (0 is ignored).
word slab_free
    _threads_on? if __slab_free_locked else __slab_free end
end noinline

#__slab_free_locked [* | p:ptr] -> [*]
word __slab_free_locked __slab_state 32 + dup >r _tls_lock __slab_free r> _tls_unlock end noinline

#__slab_free [* | p:ptr] -> [*]
# slab_free without the lock.
word __slab_free
    dup 0 == if drop ret end
    dup 8 - @
    dup 0 == if drop 16 - hfree ret end
    cells __slab_state @ +
    let p list in
        p list @ !
        list p !
    end
end

#slab_reset [*] -> [*]
# Gives back all of slab's memory: its chunks, its blocks of up to 1 GiB
# (in use or free) and its lists.  Every such block is invalid after it;
# a block over 1 GiB is halloc's and stays until slab_free gives it back.
# slab_alloc starts again from nothing.
word slab_reset
    _threads_on? if __slab_reset_locked else __slab_reset end
end noinline

#__slab_reset_locked [*] -> [*]
word __slab_reset_locked __slab_state 32 + dup >r _tls_lock __slab_reset r> _tls_unlock end noinline

#__slab_reset [*] -> [*]
# slab_reset without the lock.
word __slab_reset
    __slab_state @ 0 == if ret end
    __slab_state 24 + @
    while dup do dup @ swap hfree end drop
    __slab_state @ hfree
    __slab_state 0 !
    __slab_state 8 + 0 !
    __slab_state 16 + 0 !
    __slab_state 24 + 0 !
end

#slab_realloc [*, own p:ptr | n:int] -> [* | own p':ptr]
# The block made n bytes (p itself when it has the room; slab_alloc for
# a p of 0), its bytes kept.
word slab_realloc
    over 0 == if nip slab_alloc ret end
    over slab_size
    let p n cap in
        n cap <= if p ret end
        n slab_alloc
        dup 0 == if ret end
        dup p cap memmove
        p slab_free
    end
end
must-use

#slab_allocator [*] -> [* | own A:ptr]
# An allocator (blk.sl) of slab's blocks, for a container's `_new_in` word: a
# free puts the block back on its list, a growth is slab_realloc.  Free the
# record with allocator_free.
word slab_allocator
    q( slab_alloc ) q( drop slab_free ) q( nip slab_realloc ) allocator_new
end
