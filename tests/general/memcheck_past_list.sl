import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: the callers are found past a word that writes list
# literals before it allocates.

#make [*] -> [* | addr]
word make [ 1 2 3 ] 8 + @ puti cr 16 halloc dup 0 c! end noinline

word main
    make
    dup 16 + 1 7 memset_bytes
    dup hfree
    drop 0
end
