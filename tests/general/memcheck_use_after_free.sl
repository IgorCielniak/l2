import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a freed block is filled with 0xfd and kept in the
# quarantine; a write into it afterwards is found at exit (here) or when
# it leaves the quarantine.  (The write is memcpy's, which
# --check-memory=full does not check as it happens: the report is the same
# there.)

#stale [*] -> [* | addr]
# A block, freed: a pointer into it kept (its 9th byte).
word stale 32 halloc dup hfree 8 + end noinline

word main
    stale
    "ABCDEFGH" memcpy 2drop             # bytes 8 to 15 of the freed block
    "end of main" puts
    0
end
