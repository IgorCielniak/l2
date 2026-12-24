import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory=full: every @, !, c@, c! and +! that reaches a block's
# guards or a freed block is reported where it happens (once a block),
# with the word that made it (in the program: the block's first error
# only).

#reader [* | addr] -> [* | x]
word reader 16 + @ 1 + end noinline

word main
    16 halloc
    dup reader drop                      # 8 bytes past the end
    dup 15 + c@ drop                     # its last byte: fine
    hfree
    32 halloc
    dup hfree
    dup 3 + 7 c!                         # after the free
    drop
    24 halloc
    dup 1 - c@ drop                      # the byte before it
    hfree
    "done" puts
    0
end
