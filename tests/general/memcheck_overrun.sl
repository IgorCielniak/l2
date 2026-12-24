import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a write one byte past a block's end is found when the
# block is freed, and reported with the allocation's and the free's call
# chains; the program then exits with 1.
# (The writes out of bounds are memset_bytes's, which --check-memory=full
# does not check as it happens: the report is the same there.)

#fill [*, addr | n] -> [*]
# n bytes of 7 from addr.
word fill
    let p n in
        p n 7 memset_bytes
    end
end

#make [*] -> [* | addr]
word make 16 halloc dup 0 c! end noinline

word main
    make
    dup 17 fill
    dup hfree
    "done" puts
    drop 0
end
