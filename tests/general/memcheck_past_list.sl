import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: the callers are found past a word that writes list
# literals before it allocates.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

#put-byte [*, addr:ptr | byte] -> [*]
:asm put-byte [*, addr:ptr:rax | byte:rcx] -> [*] { mov [rax], cl } ;

#make [*] -> [* | addr]
word make [ 1 2 3 ] 8 + @ puti cr 16 halloc dup 0 u8! end noinline

word main
    make
    dup 16 + 7 put-byte
    dup hfree
    drop 0
end
