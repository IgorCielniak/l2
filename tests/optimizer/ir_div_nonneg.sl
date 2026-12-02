import stdlib.sl

# Division and remainder by a constant of a dividend known to be 0 or more
# in the SSA form (-O3): no rounding toward 0 to make (a mask with a sign
# bit clear, a byte, a comparison, a shift right, a remainder of one, a
# value every way in passes one, a for loop's count and it less 1); a
# dividend that may be less than 0 keeps it (a loop's value its way in
# does not test).

#masked [* | x] -> [*, q | r]
word masked 2147483647 band dup 1000000 / swap 1000000 % end noinline

#pow2 [* | x] -> [*, q | r]
word pow2 1023 band dup 16 / swap 16 % end noinline

#byte [* | p] -> [* | v]
word byte c@ 7 % end noinline

#shifted [* | x] -> [* | v]
word shifted 3 shr 9 / end noinline

#rem_of_rem [* | x] -> [* | v]
word rem_of_rem 255 band 100 % 7 / end noinline

#joined [*, x | f] -> [* | v]
word joined if 255 band else 15 band end 10 % end noinline

#counts [* | n] -> [* | s]
word counts 0 swap for r@ 7 % + r@ 1 - 4 / + end end noinline

#walk [* | x] -> [* | s]
word walk
    0 swap
    while dup -20 > do
        dup 7 % rot + swap
        1 -
    end
    drop
end noinline

# may be less than 0: as it was
#signed [*, x | y] -> [* | v]
word signed bor 8 / end noinline

word main
    -1 masked puti 32 putc puti 32 putc 123456789 masked puti 32 putc puti cr
    -1 pow2 puti 32 putc puti 32 putc 77 pow2 puti 32 putc puti cr
    "zebra" drop byte puti 32 putc -1 shifted puti 32 putc 99999 shifted puti cr
    -1 rem_of_rem puti 32 putc 1000 1 joined puti 32 putc 1000 0 joined puti cr
    30 counts puti 32 putc 0 counts puti 32 putc -3 counts puti 32 putc 5 walk puti 32 putc -3 walk puti cr
    -64 1 signed puti 32 putc -63 0 signed puti 32 putc 64 0 signed puti cr
    0
end
