import stdlib.sl
import mem.sl
import gvars.sl

# words in the SSA form (-O3) that change a cell or a byte in memory in
# place: a load, an op and a store to the same address made one
# instruction (add/sub/and/or/xor of a constant or a value)

global counter

#bump [* | p] -> [*]
word bump 16 + dup @ 1 + ! end noinline

#field_ops [*, p | x] -> [*]
word field_ops
    with p x in
        p @ 8 + dup @ x @ - !
        p @ 16 + dup @ x @ bxor !
        p @ 24 + dup @ 255 band !
        p @ 32 + dup @ x @ bor !
        p @ dup @ x @ 3 * + !
    end
end noinline

#byte_ops [*, p | x] -> [*]
word byte_ops
    with p x in
        p @ 3 + dup c@ 5 + c!
        p @ 4 + dup c@ x @ - c!
        p @ 5 + dup c@ 15 band c!
    end
end noinline

#indexed [*, p, i | k] -> [*]
word indexed
    with p i k in
        p @ i @ 8 * + dup @ k @ + !
    end
end noinline

# a loop counting into a global, the sum of its steps into a field
#count [*, p | n] -> [*]
word count
    with p n in
        0 while dup n @ < do
            counter @ 1 + counter swap !
            p @ 40 + dup @ 2 pick + !
            1 +
        end drop
    end
end noinline

# the loaded value read again: no fold
#twice [* | p] -> [* | old]
word twice dup @ dup 1 + rot swap ! end noinline

word show
    with p in
        0 while dup 6 < do
            p @ over 8 * + @ puti cr
            1 +
        end drop
    end
end

word main
    48 alloc
    dup 48 0 memset
    dup 100 ! dup 8 + 50 ! dup 16 + 12 ! dup 24 + 1000 ! dup 32 + 6 !
    dup bump dup bump dup 7 field_ops dup show
    dup 9 byte_ops
    dup 2 -4 indexed dup 5 30 indexed dup show
    dup 10 count dup show counter @ puti cr
    dup twice puti cr dup @ puti cr
    48 free
    0
end
