import stdlib.sl

# An operation on a cell's load nothing else reads, made just before it:
# in the SSA form (-O3) it reads the memory itself (add, sub of the cell,
# and, or, xor, mul; a cell times a constant: imul d, [cell], k); a cell
# less the value is not (sub's first operand).  A branch on a cell or a
# byte loaded for it alone compares the memory with 0 (cmp qword [m], 0;
# cmp byte [m], 0).

[*, p:ptr | int] -> [* | v:int]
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
[*, p:ptr | int] -> [* | v:any]
word cell_less over @ swap - nip end noinline

# cells times constants, compared (a table's load against its room)
[* | p:ptr] -> [* | f:bool]
word scaled dup @ 10 * swap 8 + @ 7 * < end noinline

[* | p:ptr] -> [* | v:int]
word scaled_sum dup @ -3 * swap 16 + @ 1000 * + end noinline

# the load made before other work its operation waits on: moved down to
# it (a slot's address: the table's base read, the index scaled, added);
# not past a store to memory
[*, t:ptr | i:int] -> [* | a:any]
word slot swap 16 + @ swap 5 shl + end noinline

[* | p:ptr] -> [* | v:any]
word past_store dup @ over 8 + 9 ! swap 8 + @ + end noinline

# branches on a loaded cell, a byte at an index, a cell read after too
[*, p:ptr | i:int] -> [* | v:int]
word tests
    over @ if 1 else 2 end
    2 pick 2 pick + u8@ if 10 + else 20 + end
    2 pick 8 + @ dup if 100 * + else drop 300 + end
    nip nip
end noinline

# the address from the operand's own value
[* | p:ptr] -> [* | v:any]
word self dup @ + end noinline

word main
    48 alloc
    dup 100 !  dup 8 + 7 !  dup 16 + 255 !  dup 24 + 256 !  dup 32 + 3 !  dup 40 + -2 !
    dup 5 ops puti 32 putc
    dup 30 cell_less puti 32 putc
    dup self over - puti 32 putc
    dup scaled puti 32 putc dup 8 + 200 ! dup scaled puti 32 putc dup scaled_sum puti cr
    dup 3 slot puti 32 putc dup past_store puti 32 putc dup 8 + @ puti cr
    dup 0 tests puti 32 putc dup 42 tests puti 32 putc dup 0 ! dup 8 + 0 ! dup 1 tests puti 32 putc dup 0 tests puti cr
    48 free
    0
end
