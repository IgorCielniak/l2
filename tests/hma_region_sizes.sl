import stdlib.sl
import hma.sl

# Blocks whose size with the block's 16 bytes is a whole number of pages
# get a region big enough for them (such a halloc returned 0), and a region
# in the middle of the list unlinks from both of its neighbours.

# Writes the last byte of the n bytes at p.
[*, p:ptr | n:int] -> [* | p:ptr]
word fill_end over + 1 - 7 u8! end

word main
    16 halloc                       # keeps the heap alive
    2097136 halloc dup 0 != puti 32 putc dup 2097136 fill_end drop
    4080 halloc dup 0 != puti 32 putc dup 4080 fill_end drop
    1048560 halloc dup 0 != puti cr dup 1048560 fill_end drop
    # regions: the 1048560 block's, the 2097136 block's, the first (the
    # other two blocks): free the middle one first
    rot hfree hfree hfree
    3 4 + puti cr
    8 halloc dup 0 != puti cr hfree
    hfree                           # the heap shuts down
    _h_regions@ as int puti cr
    0
end
