import stdlib.sl

# A multiplication (or a division or remainder by a constant) of the same
# operands made on ways of their own (no way through one of them to
# another), under -O3 made once above them all: a row times the width
# under a test of each column, a quotient on both ways of a test, in a
# loop's body; not with a call on a way between (the value would be kept
# across it), and not of the test the block above ends with; not a
# division by -1 (the least number would trap on the way that made none).

# three cells of a row, each read when its column is in the grid
[*, g:ptr, int | y:int] -> [* | s:any]
word row3
    let g x y in
        0
        x 1 - 0 >= x 1 - 5 < and if g y 5 * x 1 - + 8 * + @ + end
        x 0 >= x 5 < and if g y 5 * x + 8 * + @ + end
        x 1 + 0 >= x 1 + 5 < and if g y 5 * x 1 + + 8 * + @ + end
    end
end noinline

# the quotient on both ways
[* | int] -> [* | v:int]
word split
    dup 0 < if dup 7 / neg 1000 * swap 7 % + else dup 7 / 100 * swap 7 % - end
end noinline
wrapping

# in a loop's body, on both ways of a test of the count
[*, a:int | n:int] -> [* | s:any]
word looped
    0 swap for
        over r@ 3 band 0 == if r@ * 3 + else r@ * 5 - end +
    end
    nip
end noinline

# x / -1 on two ways, a third without it: called with the least number
[*, int | s:int] -> [* | v:int]
word negs
    dup 0 > if drop -1 / 1 + elif dup 0 < if drop -1 / 2 + else drop 7 + end
end noinline

[* | int] -> [* | y:int]
word bump 3 + end noinline

# a call on one way before the product: made on each way still
[*, p:ptr, a:int | b:int] -> [* | v:any]
word called
    rot >r
    over 0 > if r@ over bump ! 2dup * 7 + else r@ 0 ! 2dup * 3 - end
    nip nip r> @ +
end noinline

# the product of the test itself (a flag) and a value, on both ways
[*, p:ptr, a:int | b:int] -> [* | v:any]
word of_test
    rot >r
    over over < dup if over * r@ 1 ! 1 + else over * r@ 2 ! 2 + end
    nip nip r> @ +
end noinline

word main
    200 alloc
    25 for dup r@ 1 - 8 * + r@ 3 * ! end
    dup 0 0 row3 puti 32 putc dup 2 1 row3 puti 32 putc dup 4 4 row3 puti 32 putc dup 5 2 row3 puti 32 putc dup -1 3 row3 puti cr
    200 free
    -100 split puti 32 putc 100 split puti 32 putc 0 split puti 32 putc -9223372036854775807 split puti cr
    7 9 looped puti 32 putc -3 1 looped puti 32 putc 5 0 looped puti cr
    -9223372036854775807 1 - 0 negs puti 32 putc 5 1 negs puti 32 putc 5 -1 negs puti cr
    8 alloc
    dup 3 4 called puti 32 putc dup -3 4 called puti cr
    dup 3 4 of_test puti 32 putc dup 4 3 of_test puti cr
    8 free
    0
end
