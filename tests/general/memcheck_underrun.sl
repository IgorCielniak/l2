import ../../stdlib/stdlib.sl
import ../../stdlib/sma.sl

# --check-memory: a write before a block's start (an salloc block here),
# found at its free.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

[*, addr:ptr:rax | byte:any:rcx] -> [*]
:asm put-byte { mov [rax], cl } ;

# The byte before the block, and the 3rd before it.
[* | addr:ptr] -> [*]
word poke dup 1 - 1 put-byte 3 - 2 put-byte end noinline

word main
    24 salloc
    dup poke
    dup 23 + 9 u8!                     # its last byte: in bounds
    sfree
    "freed" puts
    0
end
