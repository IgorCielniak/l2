import ../../stdlib/stdlib.sl
import ../../stdlib/sma.sl

# --check-memory: a write before a block's start (an salloc block here),
# found at its free.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

#put-byte [*, addr:ptr | byte] -> [*]
:asm put-byte [*, addr:ptr:rax | byte:rcx] -> [*] { mov [rax], cl } ;

#poke [* | addr] -> [*]
# The byte before the block, and the 3rd before it.
word poke dup 1 - 1 put-byte 3 - 2 put-byte end noinline

word main
    24 salloc
    dup poke
    dup 23 + 9 c!                      # its last byte: in bounds
    sfree
    "freed" puts
    0
end
