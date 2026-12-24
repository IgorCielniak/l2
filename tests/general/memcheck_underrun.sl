import ../../stdlib/stdlib.sl
import ../../stdlib/sma.sl

# --check-memory: a write before a block's start (an salloc block here),
# found at its free.
# (The writes out of bounds are memset_bytes's, which --check-memory=full
# does not check as it happens: the report is the same there.)

#poke [* | addr] -> [*]
# The byte before the block, and the 3rd before it.
word poke dup 1 - 1 1 memset_bytes 3 - 1 2 memset_bytes end noinline

word main
    24 salloc
    dup poke
    dup 23 + 9 c!                      # its last byte: in bounds
    sfree
    "freed" puts
    0
end
