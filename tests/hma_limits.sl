import stdlib.sl
import hma.sl

# hma at its limits: a heap started with hinit while blocks of the first
# one live leaves the static region to them, also after it empties and
# shuts down; try_hrealloc to a size below 0 or too large fails and keeps the
# block; try_halloc of a size too large (it would overflow) gives -12.

word fail0 dup 0 < if drop 0 end end

word main
    100 halloc dup 7777 !               # in the first heap's static region
    0 hinit                              # a heap of its own
    100 halloc hfree                     # emptied: shut down
    100 halloc dup 1234 !
    over over == puti 32 putc            # 0: not the first heap's block
    drop @ puti cr                       # 7777
    100 halloc dup -5 try_hrealloc as int puti 32 putc     # 0
    dup 8 - @ puti 32 putc               # 121: the block as it was
    dup 9223372036854775807 try_hrealloc as int puti 32 putc   # 0
    hfree
    9223372036854775807 try_halloc fail0 puti 32 putc      # 0
    4611686018427387905 try_halloc fail0 puti cr           # 0
    hshutdown                                    # the heap halloc started
    0
end
