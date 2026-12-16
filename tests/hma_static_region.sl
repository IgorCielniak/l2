import stdlib.sl
import hma.sl

# The heap's first region (up to 1 MiB) is a static one in .bss: a loop
# allocating and freeing everything each round (the heap shut down at
# each round's end) maps and unmaps nothing.  Bigger regions, and those
# the heap grows by while the static one is in use, are mappings.

#in_static [* | p] -> [* | flag]
word in_static __hma_static - dup 0 >= swap 1048576 < and end

word main
    16 halloc dup in_static puti 32 putc
    hfree __h_init_flag@ puti 32 putc __h_static_used@ puti cr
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
    dup 1999999 + 7 c! hfree
    __h_static_used@ puti cr
    hfree __h_static_used@ puti 32 putc __h_regions@ puti cr
    # the static region given back (empty) while a mapping is in use, then
    # taken again when the heap grows
    16 halloc 2000000 halloc
    swap hfree __h_static_used@ puti 32 putc
    8000 halloc dup in_static puti 32 putc __h_static_used@ puti cr
    hfree hfree
    # hinit with a heap in use: its blocks (in the static region) stay as
    # they are, the new heap a mapping
    100 halloc dup 12345 !
    4096 hinit
    100 halloc dup 777 ! dup in_static puti 32 putc
    dup @ puti 32 putc swap @ puti cr
    hfree                           # the new heap shuts down (unmapped)
    0
end
