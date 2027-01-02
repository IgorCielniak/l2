# blk - blocks of memory that grow: small ones from hma, large ones mapped
#
#   100 blk_alloc ... 100 blk_free          # from halloc
#   1000000 blk_alloc ... 1000000 blk_free  # its own mapping
#
# A block of up to BLK_BIG bytes is halloc's, a larger one an anonymous
# mapping (alloc's) that blk_realloc grows with mremap, without copying.  Which
# of the two a block is follows from its size, so the size is given again to
# blk_free and blk_realloc (as alloc's free takes it).  The containers (dyn_arr,
# hashmap, pq, deque, strbuf) take their memory from these.
#
# An allocator is a record of three quotations (24 bytes), what a container
# made by its `_new_in` word (`da_new_in`, `hm_new_in`, `pq_new_in`,
# `dq_new_in`, `strbuf_new_in`) takes its memory from, in place of the
# default (0, the blk_ words):
#
#   [A + 0]   alloc    [* | size:int] -> [* | ptr]
#   [A + 8]   free     [*, ptr | size:int] -> [*]           (nothing, when the memory is
#                                                        given back all at once)
#   [A + 16]  realloc  [*, ptr, old:int | new:int] -> [* | ptr:ptr]  (the first bytes kept)
#
# Made by allocator_new, allocator_hma, arena_allocator, pool_allocator and
# slab_allocator; freed with allocator_free (the container first).  The
# memory alloc gives need not be zeroed.

import stdlib.sl
import hma.sl
import core/mem.sl
import lang/quot.sl

# The size above which a block is a mapping of its own.
const BLK_BIG 262144

# 1 when a block of size bytes is a mapping of its own.
[* | size:int] -> [* | bool]
word blk_big? BLK_BIG > end

ifdef __L2_CHECK_MEMORY
# (--check-memory: a block is one of memcheck.sl's; at compile time, where
# memcheck.sl is off, a plain one)

# A block of size bytes, its contents undefined (zeroed when it is a mapping).
[* | size:int] -> [* | own ptr]
word blk_alloc
    _mc_on? not if dup blk_big? if map_alloc else halloc end ret end
    dup blk_big? if
        dup 3 &try_alloc &map_free "blk_alloc" _mc_alloc
        dup 0 == if drop "blk_alloc" _oom_die 0 ret end
    else
        dup 1 &_mc_hma_get &_mc_hma_put "blk_alloc" _mc_alloc
        dup 0 == if drop halloc ret end
    end
    nip
end noinline allocator blocks
must-use

# A block of size bytes, zeroed.
[* | size:int] -> [* | own ptr]
word blk_alloc0
    dup blk_alloc dup rot memzero
end allocator blocks
must-use

# Frees a block from blk_alloc, blk_alloc0 or blk_realloc, given its size.
[*, own ptr | size:int] -> [*]
word blk_free
    _mc_on? not if dup blk_big? if map_free else drop hfree end ret end
    blk_big? if 3 else 1 end "blk_free" _mc_free drop
end noinline allocator blocks

# The block made new bytes (old is its size now), its first bytes kept; the
# old block is gone.
[*, own ptr, old:int | new:int] -> [* | own ptr:ptr]
word blk_realloc
    let p old new in
        new blk_alloc
        dup p old new min memcpy 2drop
        p old blk_free
    end
end allocator blocks
must-use
elsedef
# A block of size bytes, its contents undefined (zeroed when it is a mapping).
[* | size:int] -> [* | own ptr]
word blk_alloc
    dup blk_big? if map_alloc else halloc end
end allocator blocks
must-use

# A block of size bytes, zeroed.
[* | size:int] -> [* | own ptr]
word blk_alloc0
    dup blk_big? if map_alloc ret end
    dup halloc dup rot memzero
end allocator blocks
must-use

# Frees a block from blk_alloc, blk_alloc0 or blk_realloc, given its size.
[*, own ptr | size:int] -> [*]
word blk_free
    dup blk_big? if map_free else drop hfree end
end allocator blocks

# The block made new bytes (old is its size now), its first bytes kept; the
# old block is gone.  Two mappings are resized in place when they can be.
[*, own ptr, old:int | new:int] -> [* | own ptr:ptr]
word blk_realloc
    let p old new in
        old blk_big? new blk_big? and if
            p old new map_realloc ret
        end
        old blk_big? not new blk_big? not and if
            p new hrealloc ret
        end
        new blk_alloc
        dup p old new min memcpy 2drop
        p old blk_free
    end
end allocator blocks
must-use
endif

# A zeroed block for a table that used entries (of any order, as a hash map's) are put in
# at once, out of cap slots, to free with blk_free.  Of a mapping the kernel is asked for
# all the pages together when each will get an entry: one at a time they take most of the
# time that filling it does.
[*, size:int, used:int | cap:int] -> [* | own ptr]
word _blk_alloc_table
    swap 8 * <= let size filled in
        size blk_alloc0
        filled size blk_big? and if dup size 23 syscall.madvise drop end    # MADV_POPULATE_WRITE
    end
end allocator blocks
must-use

# An allocator of the three quotations: alloc_q,
# free_q and
# realloc_q (see above); free it
# with allocator_free.
[*, alloc_q:(size:int -> ptr), free_q:(ptr size:int -> ) | realloc_q:(ptr old:int new:int -> ptr:ptr)] -> [* | own A:ptr]
word allocator_new
    24 halloc
    let a f r h in
        h a !
        h 8 + f !
        h 16 + r !
        h
    end
end
must-use

# Frees the record and the quotations in it (a static quotation: nothing).
[* | own A:ptr] -> [*]
word allocator_free
    dup @ qfree dup 8 + @ qfree dup 16 + @ qfree hfree
end

# An allocator of the blk_ words: what a container with no allocator uses (hma,
# a mapping of its own over BLK_BIG bytes).
[*] -> [* | own A:ptr]
word allocator_hma
    q( blk_alloc ) q( blk_free ) q( blk_realloc ) allocator_new
end

# An allocator's quotation called (each a word of its own, not inlined, as mem.sl's
# __redirect_alloc: the words that use one keep to registers at -O3, and what they take of
# the stacks without an allocator is known: stackdepth.sl).
[*, size:int | q:Quot] -> [* | ptr]
word __a_call_alloc qcall end noinline
[*, ptr, size:int | q:Quot] -> [*]
word __a_call_free qcall end noinline
[*, ptr, old:int, new:int | q:Quot] -> [* | ptr:ptr]
word __a_call_realloc qcall end noinline

# size bytes from the allocator A (0: blk_alloc).
[*, A:ptr | size:int] -> [* | own ptr]
word a_alloc
    over if swap @ __a_call_alloc else nip blk_alloc end
end

# size zeroed bytes from the allocator A.
[*, A:ptr | size:int] -> [* | own ptr]
word a_alloc0
    over 0 == if nip blk_alloc0 ret end
    dup >r a_alloc dup r> memzero
end

# Gives a block from a_alloc back (its size given again).
[*, A:ptr, own ptr | size:int] -> [*]
word a_free
    2 pick if rot 8 + @ __a_call_free else rot drop blk_free end
end allocator any

# The block made new bytes (old is its size now), its first bytes kept.
[*, A:ptr, own ptr, old:int | new:int] -> [* | own ptr:ptr]
word a_realloc
    let a p o n in
        a if
            p o n a 16 + @ __a_call_realloc
        else
            p o n blk_realloc
        end
    end
end
must-use
