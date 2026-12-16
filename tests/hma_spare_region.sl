import stdlib.sl
import hma.sl

# A mapped region emptied while the heap lives is kept as the spare, which
# the heap's next growth takes: a large block allocated and freed in a loop
# gets the same region each round (one mapping, not one a round), a larger
# one a mapping of its own (the smaller region then unmapped), and
# hshutdown unmaps the spare.

#nregions [*] -> [* | n]
word nregions 0 __h_regions@ while dup 0 != do swap 1 + swap __h_region_next@ end drop end

word main
    16 halloc                             # keeps the heap
    2000000 halloc dup 7 !                # a mapped region
    dup hfree
    __h_spare@ 0 != puti 32 putc nregions puti 32 putc
    1 10 for
        2000000 halloc dup 1 ! dup hfree
        2 pick == band
    end
    puti 32 putc                          # the same block each round
    drop
    100 halloc 200000 halloc              # the static region has room
    nregions puti 32 putc
    hfree hfree
    5000000 halloc __h_spare@ 0 != puti 32 putc   # the spare too small: kept
    hfree
    __h_spare@ __h_region_size@ 5000000 > puti cr     # the larger kept
    hfree                                 # the heap shuts down
    __h_spare@ puti 32 putc __h_regions@ puti cr
    0
end
