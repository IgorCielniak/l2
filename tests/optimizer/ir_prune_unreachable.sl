import stdlib.sl

# A loop that a constant argument never enters is no code at -O3: the block
# around it reads the cell written before it as the value written.

# Swaps each of the n cells at a with the one before it, from the last.
[*, a:ptr | n:int] -> [*]
word mix
    let a n in
        n 1 -
        while dup 0 > do
            a over 8 * + a 2 pick 1 - 8 * + cells_swap
            1 -
        end
        drop
    end
end

word main
    32 alloc
    let a in
        a 7 !
        a 1 mix
        a 0 mix
        a @ puti cr
        a 8 + 8 ! a 16 + 9 !
        a 3 mix
        3 for a 3 r@ - 8 * + @ puti 32 putc end cr
        a 32 free
    end
    0
end
