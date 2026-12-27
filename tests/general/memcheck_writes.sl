import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory=full: what memset_bytes, memcpy and memmove write out of a block or
# into a freed one is told as it is written, with the word that did it, and not
# once more when the block is freed or the program ends.

#stale [*] -> [* | addr]
# A block, freed: a pointer into it kept (its 9th byte).
word stale 32 halloc let b in b hfree b 8 + end end noinline

#past [*] -> [*]
# One byte past the end; the block is freed after that.
word past 16 halloc let b in b 17 7 memset_bytes b hfree "past" puts end end noinline

#before [*] -> [*]
# From 4 bytes before the start.
word before 16 halloc let b in b 4 - "ABCDEFGH" memmove b hfree "before" puts end end noinline

#after [*] -> [*]
# Into a freed block.
word after stale "ABCDEFGH" memcpy 2drop "after" puts end noinline

word main
    past before after
    "end of main" puts
    0
end
