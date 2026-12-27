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
#   [A + 0]   alloc    [* | size] -> [* | ptr]
#   [A + 8]   free     [*, ptr | size] -> [*]           (nothing, when the memory is
#                                                        given back all at once)
#   [A + 16]  realloc  [*, ptr, old | new] -> [* | ptr']  (the first bytes kept)
#
# Made by allocator_new, allocator_hma, arena_allocator, pool_allocator and
# slab_allocator; freed with allocator_free (the container first).  The
# memory alloc gives need not be zeroed.

import stdlib.sl
import hma.sl
import mem.sl
import quot.sl

# The size above which a block is a mapping of its own.
const BLK_BIG 262144

#blk_big? [* | size:int] -> [* | flag:flag]
# 1 when a block of size bytes is a mapping of its own.
word blk_big? BLK_BIG > end

ifdef __L2_CHECK_MEMORY
# (--check-memory: a block is one of memcheck.sl's; at compile time, where
# memcheck.sl is off, a plain one)

#blk_alloc [* | size:int] -> [* | own ptr:ptr]
# A block of size bytes, its contents undefined (zeroed when it is a mapping).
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
end noinline
must-use

#blk_alloc0 [* | size:int] -> [* | own ptr:ptr]
# A block of size bytes, zeroed.
word blk_alloc0
    dup blk_alloc dup rot memzero
end
must-use

#blk_free [*, ptr:ptr | size:int] -> [*]
# Frees a block from blk_alloc, blk_alloc0 or blk_realloc, given its size.
word blk_free
    _mc_on? not if dup blk_big? if map_free else drop hfree end ret end
    blk_big? if 3 else 1 end "blk_free" _mc_free drop
end noinline

#blk_realloc [*, own ptr:ptr, old:int | new:int] -> [* | own ptr':ptr]
# The block made new bytes (old is its size now), its first bytes kept; the
# old block is gone.
word blk_realloc
    with p old new in
        new @ blk_alloc
        dup p @ old @ new @ min memcpy 2drop
        p @ old @ blk_free
    end
end
must-use
elsedef
#blk_alloc [* | size:int] -> [* | own ptr:ptr]
# A block of size bytes, its contents undefined (zeroed when it is a mapping).
word blk_alloc
    dup blk_big? if map_alloc else halloc end
end
must-use

#blk_alloc0 [* | size:int] -> [* | own ptr:ptr]
# A block of size bytes, zeroed.
word blk_alloc0
    dup blk_big? if map_alloc ret end
    dup halloc dup rot memzero
end
must-use

#blk_free [*, ptr:ptr | size:int] -> [*]
# Frees a block from blk_alloc, blk_alloc0 or blk_realloc, given its size.
word blk_free
    dup blk_big? if map_free else drop hfree end
end

#blk_realloc [*, own ptr:ptr, old:int | new:int] -> [* | own ptr':ptr]
# The block made new bytes (old is its size now), its first bytes kept; the
# old block is gone.  Two mappings are resized in place when they can be.
word blk_realloc
    with p old new in
        old @ blk_big? new @ blk_big? and if
            p @ old @ new @ map_realloc ret
        end
        old @ blk_big? not new @ blk_big? not and if
            p @ new @ hrealloc ret
        end
        new @ blk_alloc
        dup p @ old @ new @ min memcpy 2drop
        p @ old @ blk_free
    end
end
must-use
endif

#allocator_new [*, alloc_q:Quot, free_q:Quot | realloc_q:Quot] -> [* | own A:ptr]
# An allocator of the three quotations: alloc_q [* | size:int] -> [* | ptr:ptr],
# free_q [*, ptr:ptr | size:int] -> [*] and
# realloc_q [*, ptr:ptr, old:int | new:int] -> [* | ptr':ptr] (see above); free it
# with allocator_free.
word allocator_new
    24 halloc
    with a f r h in
        h @ a @ !
        h @ 8 + f @ !
        h @ 16 + r @ !
        h @
    end
end
must-use

#allocator_free [* | A:ptr] -> [*]
# Frees the record and the quotations in it (a static quotation: nothing).
word allocator_free
    dup @ qfree dup 8 + @ qfree dup 16 + @ qfree hfree
end

#allocator_hma [*] -> [* | own A:ptr]
# An allocator of the blk_ words: what a container with no allocator uses (hma,
# a mapping of its own over BLK_BIG bytes).
word allocator_hma
    q( blk_alloc ) q( blk_free ) q( blk_realloc ) allocator_new
end

#__a_call_alloc [*, size:int | q:Quot] -> [* | ptr:ptr]
# An allocator's quotation called (each a word of its own, not inlined, as mem.sl's
# __redirect_alloc: the words that use one keep to registers at -O3, and what they take of
# the stacks without an allocator is known: stackdepth.sl).
word __a_call_alloc qcall end noinline
#__a_call_free [*, ptr:ptr, size:int | q:Quot] -> [*]
word __a_call_free qcall end noinline
#__a_call_realloc [*, ptr:ptr, old:int, new:int | q:Quot] -> [* | ptr':ptr]
word __a_call_realloc qcall end noinline

#a_alloc [*, A:ptr | size:int] -> [* | own ptr:ptr]
# size bytes from the allocator A (0: blk_alloc).
word a_alloc
    over if swap @ __a_call_alloc else nip blk_alloc end
end

#a_alloc0 [*, A:ptr | size:int] -> [* | own ptr:ptr]
# size zeroed bytes from the allocator A.
word a_alloc0
    over 0 == if nip blk_alloc0 ret end
    dup >r a_alloc dup r> memzero
end

#a_free [*, A:ptr, ptr:ptr | size:int] -> [*]
# Gives a block from a_alloc back (its size given again).
word a_free
    2 pick if rot 8 + @ __a_call_free else rot drop blk_free end
end

#a_realloc [*, A:ptr, own ptr:ptr, old:int | new:int] -> [* | own ptr':ptr]
# The block made new bytes (old is its size now), its first bytes kept.
word a_realloc
    with a p o n in
        a @ if
            p @ o @ n @ a @ 16 + @ __a_call_realloc
        else
            p @ o @ n @ blk_realloc
        end
    end
end
must-use
