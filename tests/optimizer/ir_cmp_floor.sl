import stdlib.sl

# A comparison of x & -2^k with a value whose low k bits are known to be 0
# compares x itself in the SSA form (-O3): >= and < either side, unsigned,
# negative values, in a select; a value with fewer low bits known to be 0
# (or <=, >) keeps the mask.

[*, int | n:int] -> [* | f:bool]
word ge8 8 * swap -8 band swap >= end noinline

[*, int | n:int] -> [* | f:bool]
word lt8 8 * swap -8 band swap < end noinline

[*, int | n:int] -> [* | f:bool]
word gt_left 2 * swap -2 band > end noinline

[*, int | n:int] -> [* | f:bool]
word ult 16 * swap -16 band swap u< end noinline

#pick [*, any | n:int] -> [* | v:any]
word pick8 2dup 8 * swap -8 band swap >= if drop else nip end end noinline

# fewer zeros than the mask clears: as it was
[*, int | n:int] -> [* | f:bool]
word ge4 4 * swap -8 band swap >= end noinline

# a first fit over a list of [size|flag, next] blocks: the masked size
# goes when its test reads the header itself (the load then the test's)
[*, list:ptr | n:int] -> [* | block:any]
word first_fit
    8 * swap
    begin
        dup 0 == if nip break end
        dup @ -2 band 2 pick >= if nip break end
        8 + @
    again
end noinline

# <= : as it was
[*, int | n:int] -> [* | f:bool]
word le8 8 * swap -8 band swap <= end noinline

word main
    15 2 ge8 puti 16 2 ge8 puti 17 2 ge8 puti -5 -1 ge8 puti -9 -1 ge8 puti cr
    15 2 lt8 puti 16 2 lt8 puti 17 2 lt8 puti -5 -1 lt8 puti -9 -1 lt8 puti cr
    5 3 gt_left puti 6 3 gt_left puti 7 3 gt_left puti cr
    -1 5 ult puti 79 5 ult puti 80 5 ult puti 95 5 ult puti cr
    15 2 pick8 puti 32 putc 16 2 pick8 puti cr
    13 3 ge4 puti 12 3 ge4 puti 8 2 ge4 puti cr
    15 1 le8 puti 7 1 le8 puti 16 2 le8 puti cr
    48 alloc
    dup 17 ! dup 8 + over 16 + ! dup 16 + 24 ! dup 24 + over 32 + ! dup 32 + 41 ! dup 40 + 0 !
    dup dup 2 first_fit swap - puti 32 putc dup dup 3 first_fit swap - puti 32 putc
    dup dup 5 first_fit swap - puti 32 putc dup 6 first_fit puti cr
    48 free
    0
end
