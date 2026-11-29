import stdlib.sl
import sma.sl

# Blocks are freed and resized without touching the caller's values (the
# last free used to drop one of them, and a free of an unknown pointer left
# two behind).
word main
    111 222
    1234 sfree                   # not ours: nothing happens
    "unknown: " write_buf depth puti cr
    5678 8 srealloc puti cr      # not ours: 0
    32 salloc 64 salloc
    swap sfree                   # free the first: blocks_defrag runs
    "after sfree 1: " write_buf depth puti cr
    100 srealloc
    "after srealloc: " write_buf depth puti cr
    sfree                        # the last one
    "after sfree 2: " write_buf depth puti cr
    puti cr puti cr
    0
end
