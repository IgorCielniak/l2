import stdlib.sl

# A loop of one block that loads a byte (cell) and stores it, both
# addresses going up a byte (cell) a round, becomes rep movsb (movsq) under
# -O3, in the same order: two pointers moved by 8 (a while loop counting
# down), cells at base + 8 (n - count), bytes, a pointer moved by 8 to an
# indexed cell; overlapping ways (the destination a cell above the
# source: its first cell spread over them; a cell below: moved down).  A
# value stored to base + 8 (n - count): rep stos.  Kept as loops: going
# down (descending addresses), the value read for more than the store, a
# small known count.

#copy_cells [*, dst, src | n] -> [*]
word copy_cells
    while dup 0 > do
        over @ 3 pick swap !
        swap 8 + swap rot 8 + -rot 1 -
    end
    drop 2drop
end noinline

#copy_indexed [*, dst, src | n] -> [*]
word copy_indexed
    with dst src n in
        n @ for dst @ n @ r@ - 8 * + src @ n @ r@ - 8 * + @ ! end
    end
end noinline

#copy_bytes [*, dst, src | n] -> [*]
word copy_bytes
    with dst src n in
        n @ for dst @ n @ r@ - + src @ n @ r@ - + c@ c! end
    end
end noinline

# going down: the last cell first
#copy_down [*, dst, src | n] -> [*]
word copy_down
    with dst src n in
        n @ for dst @ r@ 1 - 8 * + src @ r@ 1 - 8 * + @ ! end
    end
end noinline

# the value summed as well
#copy_sum [*, dst, src | n] -> [* | s]
word copy_sum
    0 with dst src n s in
        n @ for src @ n @ r@ - 8 * + @ dup s @ + s swap ! dst @ n @ r@ - 8 * + swap ! end
        s @
    end
end noinline

# the source a pointer moved by 8, the destination indexed
#copy_mixed [*, dst, src | n] -> [*]
word copy_mixed
    with dst src n in
        n @ for dst @ n @ r@ - 8 * + src @ @ ! src src @ 8 + ! end
    end
end noinline

#fill_indexed [*, p, n | v] -> [*]
word fill_indexed
    with p n v in
        n @ for p @ n @ r@ - 8 * + v @ ! end
    end
end noinline

#copy3 [*, dst | src] -> [*]
word copy3
    with dst src in
        3 for dst @ 3 r@ - 8 * + src @ 3 r@ - 8 * + @ ! end
    end
end noinline

#fill [* | p] -> [*]
word fill 16 for dup r@ 1 - 8 * + r@ 11 * ! end drop end noinline

#show [* | p] -> [*]
word show 16 for dup 16 r@ - 8 * + @ puti 32 putc end drop cr end noinline

word main
    128 alloc 128 alloc
    with a b in
        a @ fill b @ fill
        b @ 16 + a @ 10 copy_cells b @ show
        b @ fill b @ b @ 8 + 12 copy_indexed b @ show
        b @ fill b @ 8 + b @ 12 copy_cells b @ show
        b @ fill b @ 16 + a @ 5 copy_down b @ show
        b @ fill b @ 8 + b @ 9 copy_down b @ show
        b @ fill b @ 3 + a @ 40 copy_bytes b @ show
        b @ fill b @ a @ 7 copy_sum puti cr b @ show
        b @ fill b @ 24 + a @ copy3 b @ show
        b @ fill b @ 40 + a @ 8 + 9 copy_mixed b @ show
        b @ fill b @ 16 + 11 -5 fill_indexed b @ show
        b @ fill b @ a @ 0 copy_cells b @ show
        a @ 128 free b @ 128 free
    end
    0
end
