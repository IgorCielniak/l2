import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a write one byte past a block's end is found when the
# block is freed, and reported with the allocation's and the free's call
# chains; the program then exits with 1.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

#put-byte [*, addr:ptr | byte] -> [*]
:asm put-byte [*, addr:ptr:rax | byte:rcx] -> [*] { mov [rax], cl } ;

#fill [*, addr | n] -> [*]
# n bytes of 7 from addr.
word fill
    let p n in
        n for i in p i + 7 put-byte end
    end
end

#make [*] -> [* | addr]
word make 16 halloc dup 0 u8! end noinline

word main
    make
    dup 17 fill
    dup hfree
    "done" puts
    drop 0
end
