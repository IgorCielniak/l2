import stdlib.sl

# A for loop's count read by the loads and stores it walks (r@ 1 -: the
# count after this round, which the loop tests): in the SSA form (-O3)
# they take the count before it (one less in their displacement) and the
# count is made last, the test reading its flags.

#sum_bytes [*, buf | n] -> [* | s]
word sum_bytes 0 swap for over r@ 1 - + u8@ + end nip end noinline

#sum_cells [*, buf | n] -> [* | s]
word sum_cells 0 swap for over r@ 1 - 8 * + @ + end nip end noinline

# cells written with their index's square
#fill [*, buf | n] -> [*]
word fill for dup r@ 1 - 8 * + r@ 1 - dup * ! end drop end noinline

# the count also stored (not only an address): as it was
#fill_index [*, buf | n] -> [*]
word fill_index for dup r@ 1 - + r@ 1 - u8! end drop end noinline

word main
    64 alloc
    dup 8 fill dup 8 sum_cells puti 32 putc
    dup 64 fill_index dup 64 sum_bytes puti 32 putc
    dup 0 sum_bytes puti 32 putc
    dup 3 + 1 sum_bytes puti cr
    64 free
    0
end
