import stdlib.sl
import hma.sl

# The heap's first region (up to 1 MiB) is a static one in .bss: a loop
# allocating and freeing everything each round (the heap shut down at
# each round's end) maps and unmaps nothing.  Bigger regions, and those
# the heap grows by while the static one is in use, are mappings.

[* | p:ptr] -> [* | bool]
word in_static _hma_static - dup 0 >= swap 1048576 < and end

word main
    16 halloc dup in_static puti 32 putc
    hfree _h_init_flag@ puti 32 putc _h_static_used@ puti cr
    # a round of allocations then frees, again and again: same blocks
    0
    1000 for
        100 halloc 200 halloc
        over in_static over in_static and
        rot hfree swap hfree
        +
    end
    puti cr
    # a block bigger than the static region: a mapping of its own
    16 halloc
    2000000 halloc dup in_static puti 32 putc
    dup 1999999 + 7 u8! hfree
    _h_static_used@ puti cr
    hfree _h_static_used@ puti 32 putc _h_regions@ as int puti cr
    # the static region given back (empty) while a mapping is in use, then
    # taken again when the heap grows
    1000 halloc 2000000 halloc
    swap hfree _h_static_used@ puti 32 putc
    8000 halloc dup in_static puti 32 putc _h_static_used@ puti cr
    hfree hfree
    # hinit with a heap in use: its blocks (in the static region) stay as
    # they are, the new heap a mapping
    100 halloc dup 12345 !
    4096 hinit
    100 halloc dup 777 ! dup in_static puti 32 putc
    dup @ puti 32 putc swap @ puti cr
    hfree                           # the new heap shuts down (unmapped)
    # small blocks freed are kept, 256 KiB of them at most, and freed for good
    # before the heap grows: all of the region is there for a large one again
    1000 halloc
    20000 cells alloc let p in
        20000 for i in 24 halloc p i cells + swap ! end
        20000 for i in p i cells + @ hfree end
        p 20000 cells free
    end
    _h_regions@ 1000000 halloc swap _h_regions@ == puti 32 putc   # 1
    hfree hfree halloc_count puti cr                # 0
    0
end
