import stdlib.sl

# An operation on a cell's load nothing else reads, made just before it:
# in the SSA form (-O3) it reads the memory itself (add, sub of the cell,
# and, or, xor, mul); a cell less the value is not (sub's first operand).

#ops [*, p | x] -> [* | v]
word ops
    over @ +
    over 8 + @ -
    over 16 + @ band
    over 24 + @ bor
    over 32 + @ bxor
    over 40 + @ *
    nip
end noinline

# the cell first: a load and a sub
#cell_less [*, p | x] -> [* | v]
word cell_less over @ swap - nip end noinline

# the address from the operand's own value
#self [* | p] -> [* | v]
word self dup @ + end noinline

word main
    48 alloc
    dup 100 !  dup 8 + 7 !  dup 16 + 255 !  dup 24 + 256 !  dup 32 + 3 !  dup 40 + -2 !
    dup 5 ops puti 32 putc
    dup 30 cell_less puti 32 putc
    dup self over - puti cr
    48 free
    0
end
