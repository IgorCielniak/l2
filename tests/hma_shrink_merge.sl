import stdlib.sl
import hma.sl

# hrealloc shrinking a block in place frees its rest: that rest is merged
# with a free block after it (it was put on the free list beside it, the
# two too small apart for a block that fits in both, which mapped a region
# of its own).

#nregions [*] -> [* | n]
word nregions 0 __h_regions@ while dup 0 != do swap 1 + swap __h_region_next@ end drop end

word main
    16 halloc                     # keeps the heap
    1000000 halloc                # most of the first region
    16 hrealloc                   # shrunk in place: its rest free, next to the free end
    1040000 halloc dup 0 != puti 32 putc nregions puti cr
    hfree hfree hfree
    0
end
