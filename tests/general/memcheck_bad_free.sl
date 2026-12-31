import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl
import ../../stdlib/sma.sl
import ../../stdlib/blk.sl

# --check-memory: a free of an address that is no block's start, and a
# block freed by another allocator's free, are reported and do nothing
# (sfree takes any address, as sma.sl says: nothing is reported for it).

word main
    48 halloc
    dup 8 + hfree                        # inside the block
    dup 8 + sfree                        # sfree: not reported
    32 salloc
    dup hfree                            # salloc's block, hfree'd
    sfree
    300000 blk_alloc
    dup 100 blk_free                     # a mapping freed as a small block
    300000 blk_free
    dup 48 free                          # as a mapping: it would take the page away
    hfree
    8192 alloc
    dup 8 + 8192 free                    # inside the mapping
    8192 free
    halloc_count puti cr                 # 0
    0
end
