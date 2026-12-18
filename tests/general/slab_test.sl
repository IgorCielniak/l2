# slab.sl: alignment, reuse of freed blocks of a class, slab_size and
# slab_realloc across classes, slab_reset.
import stdlib.sl
import arr.sl
import slab.sl
word main
    0 2000 upto
        dup 7 * 1 +
        with i n in
            n @ slab_alloc
            dup n @ 65 memset_bytes
            dup 15 band rot bor swap
            i @ 3 % 0 == if slab_free else drop end
        end
    end
    puti cr
    24 slab_alloc dup slab_size puti 32 putc dup 1000 slab_realloc dup slab_size puti 32 putc
    5000 slab_realloc dup slab_size puti 32 putc dup 2000000000 slab_realloc dup slab_size puti 32 putc slab_free cr
    24 slab_alloc 24 slab_alloc 2dup != puti slab_free 24 slab_alloc 2dup == puti cr
    2drop
    # slab_reset gives everything back (hshutdown hma's region under it);
    # slab works again after it
    slab_reset hshutdown
    40 slab_alloc dup 40 66 memset_bytes dup c@ puti cr slab_free
    5000 slab_alloc dup slab_size puti cr slab_free
    slab_reset hshutdown
    0
end
