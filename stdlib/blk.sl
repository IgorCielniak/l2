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

import stdlib.sl
import hma.sl
import mem.sl

# The size above which a block is a mapping of its own.
const BLK_BIG 262144

#blk_big? [* | size] -> [* | flag]
# 1 when a block of size bytes is a mapping of its own.
word blk_big? BLK_BIG > end

#blk_alloc [* | size] -> [* | ptr]
# A block of size bytes, its contents undefined (zeroed when it is a mapping).
word blk_alloc
    dup blk_big? if alloc else halloc end
end

#blk_alloc0 [* | size] -> [* | ptr]
# A block of size bytes, zeroed.
word blk_alloc0
    dup blk_big? if alloc ret end
    dup halloc dup rot memzero
end

#blk_free [*, ptr | size] -> [*]
# Frees a block from blk_alloc, blk_alloc0 or blk_realloc, given its size.
word blk_free
    dup blk_big? if free else drop hfree end
end

#blk_realloc [*, ptr, old | new] -> [* | ptr']
# The block made new bytes (old is its size now), its first bytes kept; the
# old block is gone.  Two mappings are resized in place when they can be.
word blk_realloc
    with p old new in
        old @ blk_big? new @ blk_big? and if
            p @ old @ new @ realloc ret
        end
        old @ blk_big? not new @ blk_big? not and if
            p @ new @ hrealloc ret
        end
        new @ blk_alloc
        dup p @ old @ new @ min memcpy 2drop
        p @ old @ blk_free
    end
end
