import stdlib.sl
import hma.sl

# hma at its limits: a heap started with hinit while blocks of the first
# one live leaves the static region to them, also after it empties and
# shuts down; hrealloc to a size below 0 or too large fails and keeps the
# block; halloc of a size too large (it would overflow) gives 0.

word main
    100 halloc dup 7777 !               # in the first heap's static region
    0 hinit                              # a heap of its own
    100 halloc hfree                     # emptied: shut down
    100 halloc dup 1234 !
    over over == puti 32 putc            # 0: not the first heap's block
    drop @ puti cr                       # 7777
    100 halloc dup -5 hrealloc puti 32 putc     # 0
    dup 8 - @ puti 32 putc               # 121: the block as it was
    dup 9223372036854775807 hrealloc puti 32 putc   # 0
    hfree
    9223372036854775807 halloc puti 32 putc      # 0
    4611686018427387905 halloc puti cr           # 0
    hshutdown                                    # the heap halloc started
    0
end
